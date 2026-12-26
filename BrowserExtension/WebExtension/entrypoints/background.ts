// Relays page requests to the Triwarden app (Safari: the extension's native handler; Chrome and Firefox: the
// bundled `tw` native-messaging host). The app decides everything: what matches, Touch ID, saving.
import { browser, type Browser } from 'wxt/browser';
import { BADGE_COLOR, badgeText } from '../lib/badge';
import { replyErrorMessage } from '../lib/bridge-status';
import { t } from '../lib/i18n';
import { lockedIcon } from '../lib/lock-icon';
import { COMMANDS, type Reply, type Request } from '../lib/protocol';
import { clientDataJSON, secureOrigin, b64url, type PasskeyAsk } from '../lib/webauthn';
import { arrive, idpSite, isProvider, providerFromUrl, stage, take, visit, type Attempt } from '../lib/sign-in-with';

const HOST = 'io.github.sinhong2011.triwarden';

/**
 * Tabs with a login waiting to be saved → the address of the frame that typed it. The page's save card asks the app
 * only in these tabs (not on every page load), and asks for that address, so a login typed in another site's iframe
 * or before a redirect (login.example.com → example.com) is still found. Session storage outlives the service
 * worker; a browser without it falls back to memory.
 */
const SAVES = 'saveTabs';
let savesInMemory: Record<string, string> = {};
async function saveTabs(): Promise<Record<string, string>> {
  try {
    return ((await browser.storage.session.get(SAVES))[SAVES] as Record<string, string> | undefined) ?? {};
  } catch {
    return savesInMemory;
  }
}
async function setSaveTab(tab: number, url: string | null): Promise<void> {
  const tabs = { ...(await saveTabs()) };
  if (url) tabs[tab] = url;
  else delete tabs[tab];
  savesInMemory = tabs;
  try {
    await browser.storage.session.set({ [SAVES]: tabs });
  } catch {
    // Kept in memory only.
  }
}

/** The top frame's address. Asked of the page itself: the `tabs` permission (every tab's address) is not needed. */
const pageUrl = async (tabId: number): Promise<string | undefined> => {
  try {
    const url = await browser.tabs.sendMessage(tabId, { ask: 'url' }, { frameId: 0 });
    return typeof url === 'string' && /^https?:/.test(url) ? url : undefined;
  } catch {
    return undefined; // no content script here (browser pages, the web store, a tab still loading)
  }
};

/**
 * Sign-in-with attempts (see lib/sign-in-with.ts): a button click, the provider page, the return. Session storage like
 * the saves above; changes are queued so two frames asking at once cannot both take the same attempt.
 */
const ATTEMPTS = 'signIns';
let attemptsInMemory: Attempt[] = [];
let queue: Promise<unknown> = Promise.resolve();
const queued = <T>(job: () => Promise<T>): Promise<T> => {
  const run = queue.then(job);
  queue = run.catch(() => {});
  return run;
};
async function attempts(): Promise<Attempt[]> {
  try {
    return ((await browser.storage.session.get(ATTEMPTS))[ATTEMPTS] as Attempt[] | undefined) ?? [];
  } catch {
    return attemptsInMemory;
  }
}
async function setAttempts(list: Attempt[]): Promise<void> {
  attemptsInMemory = list;
  try {
    await browser.storage.session.set({ [ATTEMPTS]: list });
  } catch {
    // Kept in memory only.
  }
}
const hostOf = (url?: string): string | null => {
  try {
    return url && /^https?:/.test(url) ? new URL(url).hostname : null;
  } catch {
    return null;
  }
};

/** Every address here is the browser's (sender.url, or the top frame's own answer), never a value the page sent. */
function handleSignIn(message: { signIn?: string; provider?: unknown; email?: unknown }, sender: Browser.runtime.MessageSender): Promise<unknown> {
  const tab = sender.tab?.id;
  const top = sender.frameId === 0;
  return queued(async () => {
    const now = Date.now();
    const list = await attempts();
    if (message.signIn === 'stage' && isProvider(message.provider) && tab != null) {
      const site = hostOf(top ? sender.url : await pageUrl(tab));
      if (site) await setAttempts(stage(list, site, message.provider, now));
    } else if (message.signIn === 'visit' && sender.url) {
      const page = new URL(sender.url);
      const flow = idpSite(page);
      const provider = flow?.provider ?? providerFromUrl(page);
      const email = typeof message.email === 'string' && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(message.email) ? message.email.slice(0, 254) : undefined;
      if (provider) await setAttempts(visit(list, flow?.site, provider, email, now));
    } else if (message.signIn === 'arrive' && top) {
      const host = hostOf(sender.url);
      if (host && list.length) await setAttempts(arrive(list, host, now));
    } else if (message.signIn === 'take' && top) {
      const host = hostOf(sender.url);
      const [hit, rest] = host ? take(list, host, now, (message as { fresh?: unknown }).fresh === true) : [undefined, list];
      if (hit) await setAttempts(rest);
      return hit ? { provider: hit.provider, email: hit.email } : null;
    }
    return null;
  });
}

export default defineBackground(() => {
  // Right-click menu, like the password managers': Triwarden > Autofill login / Copy username / Copy password / Copy
  // verification code > one entry per login of the page's site. Chrome has no "menu is about to show" event, so the
  // entries are built ahead for the active tab (when it changes or finishes loading) from a names-only `match`: no
  // Touch ID until an entry is picked. Safari has no context menus API.
  if (browser.contextMenus) setUpContextMenu();

  // The fill shortcut: Chromium/Firefox open the vault overlay. Safari leaves pick/fill to system AutoFill.
  browser.commands.onCommand.addListener(async (command, tab) => {
    if (command !== 'fill-login') return;
    if (import.meta.env.BROWSER === 'safari') return;
    const id = tab?.id ?? (await browser.tabs.query({ active: true, currentWindow: true }))[0]?.id;
    if (id != null) await browser.tabs.sendMessage(id, { trigger: 'fill' }).catch(() => {});
  });

  browser.tabs.onRemoved.addListener((tab) => void setSaveTab(tab, null));

  browser.runtime.onMessage.addListener((message, sender, sendResponse) => {
    const tab = sender.tab?.id;
    // The save card: is a login waiting in this tab? Answers the address it was typed on, or null.
    if (message?.ask === 'saves' && tab != null) {
      void saveTabs().then((tabs) => sendResponse(tabs[tab] ?? null));
      return true;
    }
    // A page's automatic passkey upgrade, from the top frame's content script (lib/passkey-relay.ts).
    if (message?.passkey && tab != null && sender.frameId === 0) {
      void createPasskey(message.passkey as PasskeyAsk, sender.url).then(sendResponse, () => sendResponse({ ok: false }));
      return true;
    }
    // The toolbar popup: an extension page (no tab of its own) acting on the active tab it names.
    if (message?.popup && !sender.tab && sender.id === browser.runtime.id) {
      void handlePopup(message).then(sendResponse, (error: unknown) =>
        sendResponse({ ok: false, error: String((error as Error)?.message ?? error) }),
      );
      return true;
    }
    if (message?.signIn && tab != null) {
      void handleSignIn(message, sender).then(sendResponse, () => sendResponse(null));
      return true;
    }
    if (!message || !COMMANDS.has(message.command) || !sender.tab || tab == null) return false;
    // The page URL comes from the browser, not from the page, so a frame can't claim another site.
    const own = sender.url ?? sender.tab.url;
    void (async () => {
      // The save card asks about the login of this tab, where it was typed (which this browser recorded).
      let url = message.command === 'pending' ? ((await saveTabs())[tab] ?? own) : own;
      // Returning from a provider usually lands on a callback address carrying a one-time code: only the site goes on.
      if (message.command === 'save' && message.provider && url) url = `${new URL(url).origin}/`;
      const reply = (await Promise.resolve(browser.runtime.sendNativeMessage(HOST, { ...message, url }))) as
        | Reply
        | undefined;
      sendResponse(reply ?? { ok: false, error: t('noAnswer') });
      if (message.command === 'save' && reply?.value === 'pending' && own) {
        // A login now waits to be saved: the tab's top frame shows the card, whichever frame typed it.
        await setSaveTab(tab, own);
        browser.tabs.sendMessage(tab, { trigger: 'saves' }, { frameId: 0 }).catch(() => {});
      } else if (message.command === 'pending' && !message.query && reply?.ok && !reply.rows?.length) {
        await setSaveTab(tab, null); // nothing waits any more (answered here or in the app)
      }
    })()
      .catch((error: unknown) =>
        sendResponse({ ok: false, error: String((error as Error)?.message ?? error) }),
      );
    return true; // async response
  });
});

/**
 * A page's automatic passkey upgrade (lib/webauthn.ts). The client data is built here, for the address the browser
 * reports for the frame, never taken from the page; the app checks the rest and answers with the new credential.
 */
async function createPasskey(ask: PasskeyAsk, url: string | undefined): Promise<unknown> {
  const origin = url ? secureOrigin(url) : null;
  const text = (v: unknown) => typeof v === 'string';
  const list = (v: unknown, item: (x: unknown) => boolean) => Array.isArray(v) && v.length <= 64 && v.every(item);
  if (!origin || !url || !ask || !text(ask.userName) || !text(ask.userHandle) || !text(ask.challenge)
    || !list(ask.algorithms, Number.isInteger) || !list(ask.excluded, text)) return { ok: false };
  const clientData = new TextEncoder().encode(clientDataJSON(ask.challenge, origin));
  const hash = await crypto.subtle.digest('SHA-256', clientData);
  const reply = (await Promise.resolve(
    browser.runtime.sendNativeMessage(HOST, {
      command: 'passkey',
      url,
      rpId: text(ask.rpId) ? ask.rpId : new URL(url).hostname,
      rpName: text(ask.rpName) ? ask.rpName : undefined,
      username: ask.userName,
      displayName: text(ask.displayName) ? ask.displayName : undefined,
      userHandle: ask.userHandle,
      clientDataHash: b64url(hash),
      algorithms: ask.algorithms,
      excluded: ask.excluded,
    }),
  )) as (Reply & { credentialId?: string; attestationObject?: string; authenticatorData?: string; publicKey?: string }) | undefined;
  if (!reply?.ok || !reply.credentialId || !reply.attestationObject || !reply.authenticatorData || !reply.publicKey) return { ok: false };
  return {
    ok: true,
    clientDataJSON: b64url(clientData),
    credentialId: reply.credentialId,
    attestationObject: reply.attestationObject,
    authenticatorData: reply.authenticatorData,
    publicKey: reply.publicKey,
  };
}

type Login = { id: string; label: string; totp: boolean };

type PopupMessage = { popup: string; tabId?: number; row?: string; field?: string; request?: Request };

/**
 * The toolbar popup's requests, for the tab it was opened over. The page address comes from that tab's own top frame
 * (as for the right-click menu), never from the popup. Fill goes to the page like the right-click Autofill; copying is
 * the app's, so no secret passes through the extension.
 */
async function handlePopup(message: PopupMessage): Promise<unknown> {
  const native = (request: Record<string, unknown>) =>
    Promise.resolve(browser.runtime.sendNativeMessage(HOST, request)) as Promise<Reply | undefined>;
  const tabId = message.tabId;
  const url = tabId != null ? await pageUrl(tabId) : undefined;
  switch (message.popup) {
    case 'match': {
      if (!url) {
        // No page to match (a browser page, a new tab): the vault's state still shows.
        const state = await native({ command: 'vault' });
        if (state?.ok) void showLocked(state.value === 'locked');
        return state?.value === 'locked' ? { ok: false, code: 'vault_locked', host: null } : { ok: true, rows: [], host: null };
      }
      const reply = await native({ command: 'match', url, silent: true });
      noteState(reply);
      if (reply?.ok && tabId != null) void showCount(tabId, (reply.rows ?? []).filter((r) => !r.provider).length);
      return { ...(reply ?? { ok: false }), host: hostOf(url) };
    }
    case 'unlock': {
      // Touch ID from the app (or its unlock window when Touch ID is off), then the page's logins.
      const state = await native({ command: 'vault', field: 'unlock' });
      if (!state?.ok && url) {
        // An app without the `vault` command: bring its unlock forward, as a click on a locked field does.
        return { ...((await native({ command: 'match', url, foreground: true, reveal: true })) ?? { ok: false }), host: hostOf(url) };
      }
      return handlePopup({ ...message, popup: 'match' });
    }
    case 'lock': {
      const state = await native({ command: 'vault', field: 'lock' });
      if (state?.ok) {
        void showLocked(true);
        if (tabId != null) void showCount(tabId, 0);
      }
      return handlePopup({ ...message, popup: 'match' });
    }
    case 'fill':
      if (tabId == null || !message.row) return { ok: false };
      await browser.tabs.sendMessage(tabId, { trigger: 'fill', row: message.row }).catch(() => {});
      return { ok: true };
    case 'show':
      // ⌥-click on a login: the app opens it in its vault window.
      if (!message.row) return { ok: false };
      return (await native({ command: 'show', query: message.row, url })) ?? { ok: false };
    case 'copy':
      if (!message.row || !message.field) return { ok: false };
      return (await native({ command: 'copy', query: message.row, field: message.field, url })) ?? { ok: false };
    case 'generate':
      return (await native({ ...message.request, command: 'generate' })) ?? { ok: false };
    default:
      return { ok: false };
  }
}

/**
 * The toolbar icon counts the page's saved logins, from the same names-only `match` as the right-click menu. Nothing
 * while the vault is locked, on a page without logins, or where the extension does not run. Per tab, so switching tabs
 * shows each one's own count.
 */
/** A `match` (or `vault`) answer says whether the vault is open: the toolbar icon follows it. */
function noteState(reply: Reply | undefined) {
  if (reply?.code === 'vault_locked' || reply?.value === 'locked') void showLocked(true);
  else if (reply?.ok) void showLocked(false);
}

/**
 * The toolbar icon while the vault is locked: grey, with a padlock (lib/lock-icon.ts), for every tab. The plain icon
 * comes back once the app answers with the vault open.
 */
let lockShown: boolean | undefined;
async function showLocked(locked: boolean) {
  const action = browser.action;
  if (!action?.setIcon || lockShown === locked) return;
  lockShown = locked;
  try {
    const imageData = locked ? await lockedIcon(browser.runtime.getURL('/icon-96.png')) : null;
    if (lockShown !== locked) return; // the state changed while drawing
    if (imageData) await action.setIcon({ imageData });
    else await action.setIcon({ path: { 48: '/icon-48.png', 96: '/icon-96.png', 128: '/icon-128.png' } });
  } catch {
    lockShown = undefined;
  }
}

async function showCount(tabId: number, count: number) {
  const action = browser.action;
  if (!action?.setBadgeText) return;
  try {
    await action.setBadgeBackgroundColor({ tabId, color: BADGE_COLOR });
    await action.setBadgeTextColor?.({ tabId, color: '#FFFFFF' });
    await action.setBadgeText({ tabId, text: badgeText(count) });
  } catch {
    // The tab closed meanwhile.
  }
}

const actionDefs = [
  { id: 'fill', titleKey: 'ctx.autofill', field: undefined, needsCode: false },
  { id: 'username', titleKey: 'ctx.copyUsername', field: 'username', needsCode: false },
  { id: 'password', titleKey: 'ctx.copyPassword', field: 'password', needsCode: false },
  { id: 'totp', titleKey: 'ctx.copyTotp', field: 'totp', needsCode: true },
] as const;

function setUpContextMenu() {
  let generation = 0;
  let timer: ReturnType<typeof setTimeout> | undefined;

  const label = (row: { name: string; detail?: string }) => {
    const text = row.detail ? `${row.name} (${row.detail})` : row.name;
    return text.replace(/&/g, '&&'); // a lone & marks a keyboard mnemonic in menu titles
  };

  async function rebuild(tabId: number) {
    const mine = ++generation;
    const url = await pageUrl(tabId);
    if (mine !== generation) return;
    let logins: Login[] = [];
    let problem = '';
    if (url) {
      try {
        const reply = (await browser.runtime.sendNativeMessage(HOST, { command: 'match', url, silent: true, activeTab: true })) as Reply | undefined;
        noteState(reply);
        if (reply?.ok) logins = (reply.rows ?? []).filter((r) => !r.provider).map((r) => ({ id: r.id, label: label(r), totp: !!r.totpPeriod }));
        else problem = replyErrorMessage(reply);
      } catch (error) {
        problem = String((error as Error)?.message ?? error);
      }
    }
    if (mine !== generation) return;
    void showCount(tabId, problem ? 0 : logins.length);
    if (!url) void browser.runtime.sendNativeMessage(HOST, { command: 'vault' }).then((s) => noteState(s as Reply | undefined), () => {});
    await browser.contextMenus.removeAll();
    if (mine !== generation || !url) return; // nothing to offer on pages we do not run on

    browser.contextMenus.create({ id: 'root', title: t('extName'), contexts: ['all'] });
    const empty = (parentId: string, title: string) =>
      browser.contextMenus.create({ id: `${parentId}:none`, parentId, title, enabled: false, contexts: ['all'] });
    if (problem || !logins.length) {
      empty('root', problem ? problem.slice(0, 60) : t('overlay.noLoginsShort'));
      return;
    }
    for (const action of actionDefs) {
      const rows = action.needsCode ? logins.filter((l) => l.totp) : logins;
      browser.contextMenus.create({ id: action.id, parentId: 'root', title: t(action.titleKey), contexts: ['all'] });
      if (!rows.length) empty(action.id, t('overlay.noLoginHasCode'));
      for (const login of rows) {
        browser.contextMenus.create({ id: `${action.id}:${login.id}`, parentId: action.id, title: login.label, contexts: ['all'] });
      }
    }
  }

  const schedule = () => {
    clearTimeout(timer);
    timer = setTimeout(async () => {
      const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
      if (tab?.id != null) void rebuild(tab.id);
    }, 250);
  };
  browser.tabs.onActivated.addListener(schedule);
  browser.tabs.onUpdated.addListener((_id, change, tab) => {
    if (change.status === 'complete' && tab.active) schedule();
  });
  // Back in the browser after unlocking (or locking) in the app: the count follows.
  browser.windows?.onFocusChanged.addListener((id) => {
    if (id !== browser.windows.WINDOW_ID_NONE) schedule();
  });
  browser.runtime.onInstalled.addListener(schedule);
  browser.runtime.onStartup.addListener(schedule);

  browser.contextMenus.onClicked.addListener((info, tab) => {
    const [actionId, ...rest] = String(info.menuItemId).split(':');
    const loginId = rest.join(':');
    const action = actionDefs.find((a) => a.id === actionId);
    if (!action || !loginId || loginId === 'none' || tab?.id == null) return;
    if (!action.field) {
      // On a field only its own frame answers; elsewhere every frame hears it and the one with a form fills.
      const frameId = info.editable ? (info as { frameId?: number }).frameId : undefined;
      browser.tabs
        .sendMessage(tab.id, { trigger: 'fill', row: loginId }, frameId != null ? { frameId } : undefined)
        .catch(() => {});
      return;
    }
    // Copying is the app's job: the value goes to the clipboard from there and never passes through the extension.
    const url = info.pageUrl ?? tab.url;
    void Promise.resolve(browser.runtime.sendNativeMessage(HOST, { command: 'copy', query: loginId, field: action.field, url })).catch(
      () => {},
    );
  });
}
