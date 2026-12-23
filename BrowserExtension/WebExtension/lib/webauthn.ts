// A page's automatic passkey upgrade (WebAuthn conditional create, `mediation: 'conditional'`). Chrome, Brave, Edge and
// Firefox send it to their own password manager and never to macOS AutoFill, so the extension takes it to the app:
// webauthn.content.ts (in the page) → content script → background → app. The app adds the passkey only to the login
// it filled on that site a moment ago; anything else fails, and the page then gets the browser's own answer.
// Pure helpers here, shared by the page script and the background.

/** base64url without padding. */
export function b64url(bytes: ArrayBuffer | ArrayBufferView): string {
  const view = bytes instanceof ArrayBuffer ? new Uint8Array(bytes) : new Uint8Array(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let text = '';
  for (const byte of view) text += String.fromCharCode(byte);
  return btoa(text).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function fromB64url(text: string): Uint8Array<ArrayBuffer> {
  const plain = atob(text.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((text.length + 3) % 4));
  const out = new Uint8Array(plain.length);
  for (let i = 0; i < plain.length; i++) out[i] = plain.charCodeAt(i);
  return out;
}

/** What the page asked for, in a shape that crosses `postMessage` and the extension's messaging. */
export type PasskeyAsk = {
  rpId?: string;
  rpName?: string;
  userName: string;
  displayName?: string;
  /** base64url */
  userHandle: string;
  /** base64url */
  challenge: string;
  algorithms: number[];
  /** base64url credential ids the site already has. */
  excluded: string[];
  /** The page asked for the credProps extension. */
  credProps: boolean;
};

/** The app's new credential plus the client data the background built, all base64url. */
export type PasskeyAnswer = {
  ok: true;
  clientDataJSON: string;
  credentialId: string;
  attestationObject: string;
  authenticatorData: string;
  publicKey: string;
};

const isBuffer = (value: unknown): value is ArrayBuffer | ArrayBufferView =>
  value instanceof ArrayBuffer || ArrayBuffer.isView(value);

/** Only a conditional create (an automatic upgrade) with a WebAuthn request is ours; everything else stays the browser's. */
export function isConditionalCreate(options: unknown): options is CredentialCreationOptions & { publicKey: PublicKeyCredentialCreationOptions } {
  const o = options as CredentialCreationOptions | undefined;
  return (o as { mediation?: string } | undefined)?.mediation === 'conditional' && !!o?.publicKey;
}

/** The page's options as a `PasskeyAsk`, or null when something WebAuthn requires is missing. */
export function toAsk(publicKey: PublicKeyCredentialCreationOptions): PasskeyAsk | null {
  const { rp, user, challenge } = publicKey;
  if (!rp || !user || !isBuffer(challenge) || !isBuffer(user.id) || typeof user.name !== 'string') return null;
  return {
    rpId: typeof rp.id === 'string' && rp.id ? rp.id : undefined,
    rpName: typeof rp.name === 'string' ? rp.name : undefined,
    userName: user.name,
    displayName: typeof user.displayName === 'string' ? user.displayName : undefined,
    userHandle: b64url(user.id),
    challenge: b64url(challenge),
    algorithms: (publicKey.pubKeyCredParams ?? []).filter((p) => p?.type === 'public-key').map((p) => Number(p.alg)),
    excluded: (publicKey.excludeCredentials ?? []).filter((c) => isBuffer(c?.id)).map((c) => b64url(c.id as BufferSource as ArrayBuffer)),
    credProps: !!(publicKey.extensions as { credProps?: boolean } | undefined)?.credProps,
  };
}

/** WebAuthn may only run on https, or on http://localhost while developing. */
export function secureOrigin(url: string): string | null {
  try {
    const { protocol, hostname, origin } = new URL(url);
    if (protocol === 'https:') return origin;
    if (protocol === 'http:' && (hostname === 'localhost' || hostname.endsWith('.localhost'))) return origin;
  } catch {
    // not a URL
  }
  return null;
}

/** The client data the relying party verifies, built by the extension (never by the page) for the frame's origin. */
export function clientDataJSON(challenge: string, origin: string): string {
  return JSON.stringify({ type: 'webauthn.create', challenge, origin, crossOrigin: false });
}

/** The `PublicKeyCredential` the page gets back, shaped like the browser's own (it reads id, rawId, response, …). */
export function makeCredential(answer: PasskeyAnswer, credProps: boolean, scope: typeof globalThis = globalThis): PublicKeyCredential {
  const bytes = (text: string) => fromB64url(text).buffer;
  const clientData = bytes(answer.clientDataJSON);
  const attestation = bytes(answer.attestationObject);
  const authData = bytes(answer.authenticatorData);
  const publicKey = bytes(answer.publicKey);
  const transports = ['hybrid', 'internal'];
  const response = {
    clientDataJSON: clientData,
    attestationObject: attestation,
    getTransports: () => [...transports],
    getAuthenticatorData: () => authData.slice(0),
    getPublicKey: () => publicKey.slice(0),
    getPublicKeyAlgorithm: () => -7,
  };
  const extensions = credProps ? { credProps: { rk: true } } : {};
  const credential = {
    id: answer.credentialId,
    rawId: bytes(answer.credentialId),
    type: 'public-key',
    authenticatorAttachment: 'platform',
    response,
    getClientExtensionResults: () => ({ ...extensions }),
    toJSON: () => ({
      id: answer.credentialId,
      rawId: answer.credentialId,
      type: 'public-key',
      authenticatorAttachment: 'platform',
      clientExtensionResults: { ...extensions },
      response: {
        clientDataJSON: answer.clientDataJSON,
        attestationObject: answer.attestationObject,
        authenticatorData: answer.authenticatorData,
        publicKey: answer.publicKey,
        publicKeyAlgorithm: -7,
        transports: [...transports],
      },
    }),
  };
  // instanceof checks on the page: the browser's prototypes, with our values as own properties in front of them.
  const g = scope as unknown as { PublicKeyCredential?: { prototype: object }; AuthenticatorAttestationResponse?: { prototype: object } };
  if (g.AuthenticatorAttestationResponse) Object.setPrototypeOf(response, g.AuthenticatorAttestationResponse.prototype);
  if (g.PublicKeyCredential) Object.setPrototypeOf(credential, g.PublicKeyCredential.prototype);
  return credential as unknown as PublicKeyCredential;
}

/** Messages between the page script and the content script (`window.postMessage`). */
export const PAGE_ASK = 'triwarden-passkey-ask';
export const PAGE_ANSWER = 'triwarden-passkey-answer';
