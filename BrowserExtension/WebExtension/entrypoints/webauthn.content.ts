// Runs in the page itself (MAIN world): takes a site's automatic passkey upgrade, a conditional
// navigator.credentials.create(), to Triwarden. See lib/webauthn.ts. Every other WebAuthn call is the browser's, and so
// is a conditional create Triwarden doesn't answer. Safari is left out: it asks macOS AutoFill itself.
import { isConditionalCreate, makeCredential, PAGE_ANSWER, PAGE_ASK, toAsk, type PasskeyAnswer } from '../lib/webauthn';

/** The app may write the login to the server first. Past this, the browser answers instead. */
const WAIT_MS = 30_000;

export default defineContentScript({
  matches: ['https://*/*', 'http://localhost/*', 'http://*.localhost/*'],
  runAt: 'document_start',
  world: 'MAIN',
  exclude: ['safari'],

  main() {
    const container = navigator.credentials;
    if (!container?.create) return;
    const original = container.create.bind(container);

    const askTriwarden = (publicKey: PublicKeyCredentialCreationOptions, signal?: AbortSignal | null) =>
      new Promise<PublicKeyCredential | null>((resolve) => {
        const ask = toAsk(publicKey);
        if (!ask || signal?.aborted) return resolve(null);
        const id = crypto.randomUUID();
        const done = (value: PublicKeyCredential | null) => {
          window.removeEventListener('message', onAnswer);
          signal?.removeEventListener('abort', onAbort);
          clearTimeout(timer);
          resolve(value);
        };
        const onAnswer = (event: MessageEvent) => {
          const data = event.data as { type?: string; id?: string; answer?: PasskeyAnswer | { ok: false } } | null;
          if (event.source !== window || data?.type !== PAGE_ANSWER || data.id !== id) return;
          done(data.answer?.ok ? makeCredential(data.answer, ask.credProps, window) : null);
        };
        const onAbort = () => done(null);
        const timer = setTimeout(() => done(null), WAIT_MS);
        window.addEventListener('message', onAnswer);
        signal?.addEventListener('abort', onAbort);
        window.postMessage({ type: PAGE_ASK, id, ask }, window.location.origin);
      });

    container.create = async function create(options?: CredentialCreationOptions): Promise<Credential | null> {
      if (!isConditionalCreate(options)) return original(options);
      const credential = await askTriwarden(options.publicKey, options.signal).catch(() => null);
      if (options.signal?.aborted) throw options.signal.reason ?? new DOMException('The operation was aborted.', 'AbortError');
      return credential ?? original(options);
    };
  },
});
