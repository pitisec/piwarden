import { bridgeDownMessage, isBridgeDown } from './bridge-status';
import { t } from './i18n';
import type { Reply, Row } from './protocol';

/** What the toolbar popup shows for the active tab, from the app's names-only `match` (see background.ts). */
export type View =
  | { kind: 'loading' }
  | { kind: 'list'; host: string; rows: Row[] }
  | { kind: 'empty'; host: string | null }
  | { kind: 'locked'; host: string | null }
  | { kind: 'problem'; message: string };

/** The background's popup `match` answer: the app's reply plus the page's host (null where the extension doesn't run). */
export type MatchAnswer = (Reply & { host?: string | null }) | undefined;

export function viewFor(answer: MatchAnswer): View {
  if (!answer) return { kind: 'problem', message: t('noAnswer') };
  const host = answer.host ?? null;
  if (!answer.ok) {
    if (answer.code === 'vault_locked') return { kind: 'locked', host };
    if (isBridgeDown(answer)) return { kind: 'problem', message: bridgeDownMessage(answer) };
    return { kind: 'problem', message: answer.error || t('unavailable') };
  }
  // "Sign in with Google" logins have no password to fill: the page's own button signs in.
  const rows = (answer.rows ?? []).filter((row) => !row.provider);
  return host && rows.length ? { kind: 'list', host, rows } : { kind: 'empty', host };
}

/** The vault's state for the popup's header: known once the app answered (a list, or nothing for the page). */
export function vaultState(view: View): 'unlocked' | 'locked' | null {
  if (view.kind === 'locked') return 'locked';
  return view.kind === 'list' || view.kind === 'empty' ? 'unlocked' : null;
}

/** "www.github.com" → "github.com", for the header. */
export const shortHost = (host: string): string => (host.startsWith('www.') ? host.slice(4) : host);
