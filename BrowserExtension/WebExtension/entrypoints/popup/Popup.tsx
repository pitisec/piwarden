import { createSignal, For, onCleanup, onMount, Show } from 'solid-js';
import { browser } from 'wxt/browser';
import { t } from '../../lib/i18n';
import { shortHost, vaultState, viewFor, type MatchAnswer, type View } from '../../lib/popup';
import {
  CHARACTER_SETS,
  DEFAULT_PASSPHRASE,
  DEFAULT_PASSWORD,
  generateRequest,
  LENGTH,
  MINIMUM,
  passphraseFromReply,
  passwordFromReply,
  toggleSet,
  WORDS,
  type Kind,
  type PassphraseOpts,
  type PasswordOpts,
} from '../../lib/generator-options';
import type { Reply, Row } from '../../lib/protocol';
import { AppMark } from '../content/AppMark';

type Tab = 'site' | 'generator';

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

  /** ⌥-click on a login's name: the app opens it in its vault window, to edit it. */
  async function show(row: Row) {
    const reply = await ask<Reply>({ popup: 'show', row: row.id });
    if (reply?.ok) window.close();
    else flash(reply?.error || t('popup.showFailed'));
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
          <SiteView view={view()} open={open()} setOpen={setOpen} fill={fill} show={show} copy={copy} busy={busy()} unlock={unlock} />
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
  show: (row: Row) => void;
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
                <span class="text" title={t('popup.openHint')} onClick={(event) => event.altKey && props.show(row)}>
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

/** A fresh password or passphrase from the app's generator, with every option the app's Generator has. Changes are
 *  saved in the app, so the menu bar, the in-page generator and the app show the same settings. */
function Generator(props: { ask: <T>(m: Record<string, unknown>) => Promise<T | undefined>; flash: (text: string) => void }) {
  const [kind, setKind] = createSignal<Kind>('password');
  const [value, setValue] = createSignal('');
  const [error, setError] = createSignal('');
  const [password, setPassword] = createSignal<PasswordOpts | null>(null); // null until the app reports its own
  const [passphrase, setPassphrase] = createSignal<PassphraseOpts | null>(null);
  let mine = 0;
  let timer: ReturnType<typeof setTimeout> | undefined;

  async function generate() {
    const asking = ++mine;
    const request = generateRequest(kind(), { password: password() ?? undefined, passphrase: passphrase() ?? undefined });
    const reply = await props.ask<Reply>({ popup: 'generate', request });
    if (asking !== mine) return;
    if (!reply?.ok || !reply.value) {
      setError(reply?.error || t('unavailable'));
      return;
    }
    setError('');
    setValue(reply.value);
    if (kind() === 'password') setPassword(passwordFromReply(reply, password() ?? DEFAULT_PASSWORD));
    else setPassphrase(passphraseFromReply(reply, passphrase() ?? DEFAULT_PASSPHRASE));
  }

  onMount(() => void generate());
  onCleanup(() => clearTimeout(timer));

  /** Option changes (a slider drag especially) settle into one request. */
  const regenerate = () => {
    clearTimeout(timer);
    timer = setTimeout(() => void generate(), 160);
  };
  const patchPassword = (next: PasswordOpts) => {
    setPassword(next);
    regenerate();
  };
  const patchPassphrase = (patch: Partial<PassphraseOpts>) => {
    setPassphrase((p) => ({ ...(p ?? DEFAULT_PASSPHRASE), ...patch }));
    regenerate();
  };

  const switchKind = (next: Kind) => {
    if (next === kind()) return;
    setKind(next);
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
      <div class="actions">
        <button onClick={() => void generate()}>{t('gen.anotherOne')}</button>
        <button class="primary" disabled={!value()} onClick={() => void copy()}>
          {t('popup.copy')}
        </button>
      </div>

      <Show when={kind() === 'password' && password()}>
        {(p) => (
          <div class="options">
            <Amount
              label={t('gen.length')}
              value={p().length}
              range={LENGTH}
              onChange={(length) => patchPassword({ ...p(), length })}
            />
            <div class="option">
              <span class="label">{t('gen.include')}</span>
              <div class="chips">
                <For each={CHARACTER_SETS}>
                  {([set, title]) => (
                    <button class="chip" aria-pressed={p()[set]} onClick={() => patchPassword(toggleSet(p(), set))}>
                      {title}
                    </button>
                  )}
                </For>
              </div>
            </div>
            <div class="minimums">
              <Count
                label={t('gen.minNumbers')}
                aria={t('gen.minimumNumbers')}
                value={p().minNumbers}
                disabled={!p().digits}
                onChange={(minNumbers) => patchPassword({ ...p(), minNumbers })}
              />
              <Count
                label={t('gen.minSpecial')}
                aria={t('gen.minimumSpecial')}
                value={p().minSpecial}
                disabled={!p().symbols}
                onChange={(minSpecial) => patchPassword({ ...p(), minSpecial })}
              />
            </div>
            <Switch
              label={t('gen.avoidAmbiguousAria')}
              on={p().avoidAmbiguous}
              onChange={(avoidAmbiguous) => patchPassword({ ...p(), avoidAmbiguous })}
            />
          </div>
        )}
      </Show>

      <Show when={kind() === 'passphrase' && passphrase()}>
        {(w) => (
          <div class="options">
            <Amount label={t('gen.wordCount')} value={w().words} range={WORDS} onChange={(words) => patchPassphrase({ words })} />
            <label class="option inline">
              <span class="label">{t('gen.wordSeparator')}</span>
              <input
                class="separator"
                type="text"
                maxlength={3}
                value={w().separator}
                onInput={(e) => patchPassphrase({ separator: e.currentTarget.value.slice(0, 3) })}
              />
            </label>
            <Switch label={t('gen.capitalize')} on={w().capitalize} onChange={(capitalize) => patchPassphrase({ capitalize })} />
            <Switch label={t('gen.includeNumber')} on={w().includeNumber} onChange={(includeNumber) => patchPassphrase({ includeNumber })} />
          </div>
        )}
      </Show>
    </div>
  );
}

/** Length or word count: a slider with the number and −/+ beside it. */
function Amount(props: { label: string; value: number; range: { min: number; max: number }; onChange: (n: number) => void }) {
  const clamp = (n: number) => Math.min(props.range.max, Math.max(props.range.min, n));
  return (
    <div class="option">
      <span class="label">{props.label}</span>
      <div class="amount">
        <input
          type="range"
          min={props.range.min}
          max={props.range.max}
          value={props.value}
          aria-label={props.label}
          onInput={(e) => props.onChange(Number(e.currentTarget.value))}
        />
        <Stepper label={props.label} value={props.value} min={props.range.min} max={props.range.max} onChange={(n) => props.onChange(clamp(n))} />
      </div>
    </div>
  );
}

/** Minimum numbers / special characters (0–9), dimmed while that set is off. */
function Count(props: { label: string; aria: string; value: number; disabled: boolean; onChange: (n: number) => void }) {
  return (
    <div class="option count" data-disabled={props.disabled}>
      <span class="label">{props.label}</span>
      <Stepper label={props.aria} value={props.value} min={MINIMUM.min} max={MINIMUM.max} disabled={props.disabled} onChange={props.onChange} />
    </div>
  );
}

function Stepper(props: { label: string; value: number; min: number; max: number; disabled?: boolean; onChange: (n: number) => void }) {
  return (
    <div class="stepper" role="group" aria-label={props.label}>
      <button aria-label={t('gen.decrease', props.label)} disabled={props.disabled || props.value <= props.min} onClick={() => props.onChange(props.value - 1)}>
        −
      </button>
      <span aria-live="polite">{props.value}</span>
      <button aria-label={t('gen.increase', props.label)} disabled={props.disabled || props.value >= props.max} onClick={() => props.onChange(props.value + 1)}>
        +
      </button>
    </div>
  );
}

function Switch(props: { label: string; on: boolean; onChange: (on: boolean) => void }) {
  return (
    <div class="option inline">
      <span class="label">{props.label}</span>
      <button class="switch" role="switch" aria-checked={props.on} aria-label={props.label} onClick={() => props.onChange(!props.on)} />
    </div>
  );
}
