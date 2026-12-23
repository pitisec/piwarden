// The content script's half of a page's automatic passkey upgrade (see lib/webauthn.ts): passes what the page script
// posted on to the background, which builds the client data for the frame's real address and asks the app, and posts
// the answer back. Top frame only, like the page script.
import { browser } from 'wxt/browser';
import { PAGE_ANSWER, PAGE_ASK, type PasskeyAsk } from './webauthn';

export function relayPasskeys(): void {
  if (window !== window.top) return;
  window.addEventListener('message', (event: MessageEvent) => {
    const data = event.data as { type?: string; id?: unknown; ask?: PasskeyAsk } | null;
    if (event.source !== window || data?.type !== PAGE_ASK || typeof data.id !== 'string' || !data.ask) return;
    const { id, ask } = data;
    void Promise.resolve(browser.runtime.sendMessage({ passkey: ask }))
      .catch(() => ({ ok: false }))
      .then((answer) => window.postMessage({ type: PAGE_ANSWER, id, answer: answer ?? { ok: false } }, window.location.origin));
  });
}
