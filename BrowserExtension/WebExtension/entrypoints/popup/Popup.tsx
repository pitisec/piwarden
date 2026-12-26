import { createSignal, For, onCleanup, onMount, Show } from 'solid-js';
import { browser } from 'wxt/browser';
import { t } from '../../lib/i18n';
import { shortHost, vaultState, viewFor, type MatchAnswer, type View } from '../../lib/popup';
import type { Reply, Request, Row } from '../../lib/protocol';
import { AppMark } from '../content/AppMark';

type Tab = 'site' | 'generator';
type Kind = 'password' | 'passphrase';

/** The toolbar popup: the active tab's logins (fill, copy through the app) and the generator, like Bitwarden's. */
export default function Popup() {
  const [tabId, setTabId] = createSignal<number | undefined>();
  const [view, setView] = createSignal<View>({ kind: 'loading' });
  const [tab, setTab] = createSignal<Tab>('site');
  const [open, setOpen] = createSignal<string | null>(null); // the row whose copy menu is open
  const [note, setNote] = createSignal('');
  let noteTimer: ReturnType<typeof setTimeout> | undefined;
  let poll: ReturnType<typeof setInterval> | undefined;

  const ask = <T,>(message: Record<string, unknown>) =>
    browser.runtime.sendMessage({ ...message, tabId: tabId() }).catch(() => undefined) as Promise<T | undefined>;

  const flash = (text: string) => {
    setNote(text);
    clearTimeout(noteTimer);
    noteTimer = setTimeout(() => setNote(''), 1600);
  };

  const [busy, setBusy] = createSignal(false); // waiting for Touch ID or the app's unlock

  async function load(popup = 'match') {
    const next = viewFor(await ask<MatchAnswer>({ popup }));
    setView(next);
    // While locked, look again now and then: the list appears once the vault opens in the app.
    clearInterval(poll);
    if (next.kind === 'locked') poll = setInterval(() => void load(), 1500);
  }

  onMount(async () => {
    const [active] = await browser.tabs.query({ active: true, currentWindow: true });
    setTabId(active?.id);
    await load();
  });
  onCleanup(() => {
    clearInterval(poll);
    clearTimeout(noteTimer);
  });

  async function unlock() {
    setBusy(true);
    await load('unlock');
    setBusy(false);
  }

  async function fill(row: Row) {
    await ask({ popup: 'fill', row: row.id });
    window.close();
  }

  async function copy(row: Row, field: 'username' | 'password' | 'totp') {
    setOpen(null);
    const reply = await ask<Reply>({ popup: 'copy', row: row.id, field });
    flash(reply?.ok ? t('popup.copied') : reply?.error || t('popup.copyFailed'));
  }

  const host = () => {
    const v = view();
    return v.kind === 'list' || v.kind === 'empty' || v.kind === 'locked' ? v.host : null;
  };

  return (
    <div class="popup" onKeyDown={(e) => e.key === 'Escape' && open() && (e.preventDefault(), setOpen(null))}>
      <header>
        <AppMark size={20} />
        <span class="title">{t('extName')}</span>
        <Show when={host()}>{(h) => <span class="host">{shortHost(h())}</span>}</Show>
        <Show when={vaultState(view())}>
          {(state) => (
            <span class={`state ${state()}`} role="status">
              <LockGlyph open={state() === 'unlocked'} />
              {state() === 'unlocked' ? t('popup.unlocked') : t('popup.lockedShort')}
            </span>
          )}
        </Show>
        <Show when={vaultState(view()) === 'unlocked'}>
          <button class="icon" aria-label={t('popup.lock')} title={t('popup.lock')} onClick={() => void load('lock')}>
            <LockGlyph open={false} />
          </button>
        </Show>
      </header>

      <main>
        <Show when={tab() === 'site'} fallback={<Generator ask={ask} flash={flash} />}>
          <SiteView view={view()} open={open()} setOpen={setOpen} fill={fill} copy={copy} busy={busy()} unlock={unlock} />
        </Show>
      </main>

      <div class="note" role="status" aria-live="polite">
        {note()}
      </div>

      <nav class="tabs" role="tablist">
        <button role="tab" aria-selected={tab() === 'site'} onClick={() => setTab('site')}>
          {t('popup.thisSite')}
        </button>
        <button role="tab" aria-selected={tab() === 'generator'} onClick={() => setTab('generator')}>
          {t('popup.generator')}
        </button>
      </nav>
    </div>
  );
}

function SiteView(props: {
  view: View;
  open: string | null;
  setOpen: (id: string | null) => void;
  fill: (row: Row) => void;
  copy: (row: Row, field: 'username' | 'password' | 'totp') => void;
  unlock: () => void;
  busy: boolean;
}) {
  const v = () => props.view;
  return (
    <>
      <Show when={v().kind === 'loading'}>
        <p class="empty">{t('overlay.lookingForLogins')}</p>
      </Show>
      <Show when={v().kind === 'locked'}>
        <div class="empty">
          <p>{t('popup.locked')}</p>
          <button class="primary" disabled={props.busy} onClick={() => props.unlock()}>
            {props.busy ? t('popup.unlocking') : t('popup.unlock')}
          </button>
        </div>
      </Show>
      <Show when={v().kind === 'empty'}>
        <p class="empty">{(v() as { host: string | null }).host ? t('overlay.noLogins') : t('popup.noPage')}</p>
      </Show>
      <Show when={v().kind === 'problem'}>
        <p class="empty error">{(v() as { message: string }).message}</p>
      </Show>
      <Show when={v().kind === 'list'}>
        <ul class="rows">
          <For each={(v() as { rows: Row[] }).rows}>
            {(row) => (
              <li class="row">
                <span class="avatar" aria-hidden="true">
                  <Show when={row.icon} fallback={<span class="letter">{row.name.trim().charAt(0)}</span>}>
                    {(icon) => <img src={`data:image/png;base64,${icon()}`} alt="" draggable={false} />}
                  </Show>
                </span>
                <span class="text">
                  <span class="name">{row.name}</span>
                  <Show when={row.detail}>
                    <span class="detail">{row.detail}</span>
                  </Show>
                </span>
                <button class="primary small" aria-label={t('popup.fillLabel', row.name)} onClick={() => props.fill(row)}>
                  {t('popup.fill')}
                </button>
                <button
                  class="more"
                  aria-label={t('popup.more', row.name)}
                  aria-expanded={props.open === row.id}
                  onClick={() => props.setOpen(props.open === row.id ? null : row.id)}
                >
                  ⋯
                </button>
                <Show when={props.open === row.id}>
                  <div class="menu" role="menu">
                    <button role="menuitem" onClick={() => props.copy(row, 'username')} disabled={!row.detail}>
                      {t('ctx.copyUsername')}
                    </button>
                    <button role="menuitem" onClick={() => props.copy(row, 'password')}>
                      {t('ctx.copyPassword')}
                    </button>
                    <Show when={row.totpPeriod}>
                      <button role="menuitem" onClick={() => props.copy(row, 'totp')}>
                        {t('ctx.copyTotp')}
                      </button>
                    </Show>
                  </div>
                </Show>
              </li>
            )}
          </For>
        </ul>
      </Show>
    </>
  );
}

/** A padlock, closed or open, in the text colour (the header's vault state and Lock button). */
function LockGlyph(props: { open: boolean }) {
  return (
    <svg class="glyph" width="12" height="12" viewBox="0 0 12 12" aria-hidden="true">
      <path
        d={props.open ? 'M3.5 5.5V3.75a2.5 2.5 0 0 1 4.9-.7' : 'M3.5 5.5V3.75a2.5 2.5 0 0 1 5 0V5.5'}
        fill="none"
        stroke="currentColor"
        stroke-width="1.4"
        stroke-linecap="round"
      />
      <rect x="2" y="5.25" width="8" height="5.75" rx="1.4" fill="currentColor" />
    </svg>
  );
}

/** A fresh password or passphrase from the app's generator, with its saved options. */
function Generator(props: { ask: <T>(m: Record<string, unknown>) => Promise<T | undefined>; flash: (text: string) => void }) {
  const [kind, setKind] = createSignal<Kind>('password');
  const [value, setValue] = createSignal('');
  const [length, setLength] = createSignal<number | undefined>();
  const [error, setError] = createSignal('');
  let mine = 0;
  let timer: ReturnType<typeof setTimeout> | undefined;

  async function generate(withLength = false) {
    const asking = ++mine;
    const request: Request = { command: 'generate', field: kind() === 'passphrase' ? 'passphrase' : undefined };
    if (withLength && length() != null) request.length = length();
    const reply = await props.ask<Reply>({ popup: 'generate', request });
    if (asking !== mine) return;
    if (!reply?.ok || !reply.value) {
      setError(reply?.error || t('unavailable'));
      return;
    }
    setError('');
    setValue(reply.value);
    if (reply.length != null) setLength(reply.length);
  }

  onMount(() => void generate());
  onCleanup(() => clearTimeout(timer));

  const switchKind = (next: Kind) => {
    if (next === kind()) return;
    setKind(next);
    setLength(undefined);
    void generate();
  };

  async function copy() {
    try {
      await navigator.clipboard.writeText(value());
      props.flash(t('popup.copied'));
    } catch {
      props.flash(t('popup.copyFailed'));
    }
  }

  const range = () => (kind() === 'password' ? { min: 8, max: 64 } : { min: 3, max: 12 });

  return (
    <div class="generator">
      <div class="segmented" role="radiogroup" aria-label={t('gen.kind')}>
        <button role="radio" aria-checked={kind() === 'password'} onClick={() => switchKind('password')}>
          {t('gen.password')}
        </button>
        <button role="radio" aria-checked={kind() === 'passphrase'} onClick={() => switchKind('passphrase')}>
          {t('gen.passphrase')}
        </button>
      </div>
      <Show when={!error()} fallback={<p class="empty error">{error()}</p>}>
        <output class="value" aria-live="polite">
          {value() || t('gen.generating')}
        </output>
      </Show>
      <Show when={length() != null}>
        <label class="length">
          <span>{kind() === 'password' ? t('popup.length') : t('popup.words')}</span>
          <input
            type="range"
            min={range().min}
            max={range().max}
            value={length()}
            onInput={(e) => {
              setLength(Number(e.currentTarget.value));
              clearTimeout(timer);
              timer = setTimeout(() => void generate(true), 160);
            }}
          />
          <span class="count">{length()}</span>
        </label>
      </Show>
      <div class="actions">
        <button onClick={() => void generate(true)}>{t('gen.anotherOne')}</button>
        <button class="primary" disabled={!value()} onClick={() => void copy()}>
          {t('popup.copy')}
        </button>
      </div>
    </div>
  );
}
