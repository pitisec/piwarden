import { describe, expect, it } from 'vitest';
import { b64url, clientDataJSON, fromB64url, isConditionalCreate, makeCredential, secureOrigin, toAsk } from './webauthn';

const bytes = (...n: number[]) => new Uint8Array(n);

describe('base64url', () => {
  it('round-trips without padding', () => {
    expect(b64url(bytes(0xfb, 0xff))).toBe('-_8');
    expect([...fromB64url('-_8')]).toEqual([0xfb, 0xff]);
    expect([...fromB64url(b64url(bytes(1, 2, 3, 4)))]).toEqual([1, 2, 3, 4]);
    expect(b64url(bytes(9, 1, 2).subarray(1))).toBe(b64url(bytes(1, 2)));
  });
});

describe('isConditionalCreate', () => {
  it('only takes a conditional WebAuthn create', () => {
    const publicKey = {} as PublicKeyCredentialCreationOptions;
    expect(isConditionalCreate({ mediation: 'conditional', publicKey } as CredentialCreationOptions)).toBe(true);
    expect(isConditionalCreate({ publicKey })).toBe(false);
    expect(isConditionalCreate({ mediation: 'conditional' } as CredentialCreationOptions)).toBe(false);
    expect(isConditionalCreate(undefined)).toBe(false);
  });
});

describe('toAsk', () => {
  const options = (): PublicKeyCredentialCreationOptions => ({
    rp: { id: 'shop.example', name: 'Shop' },
    user: { id: bytes(1, 2, 3), name: 'me@shop.example', displayName: 'Me' },
    challenge: bytes(7, 7, 7).buffer,
    pubKeyCredParams: [{ type: 'public-key', alg: -8 }, { type: 'public-key', alg: -7 }],
    excludeCredentials: [{ type: 'public-key', id: bytes(9) }],
    extensions: { credProps: true },
  });

  it('carries what the app needs, base64url', () => {
    expect(toAsk(options())).toEqual({
      rpId: 'shop.example', rpName: 'Shop', userName: 'me@shop.example', displayName: 'Me',
      userHandle: 'AQID', challenge: 'BwcH', algorithms: [-8, -7], excluded: ['CQ'], credProps: true,
    });
  });

  it('leaves the relying party to the page address when the site names none', () => {
    const o = options();
    o.rp = { name: 'Shop' };
    expect(toAsk(o)?.rpId).toBeUndefined();
  });

  it('refuses a request without a challenge or user id', () => {
    expect(toAsk({ ...options(), challenge: 'nope' as unknown as BufferSource })).toBeNull();
    expect(toAsk({ ...options(), user: { name: 'x', displayName: 'x' } as PublicKeyCredentialUserEntity })).toBeNull();
  });
});

describe('secureOrigin', () => {
  it('allows https and localhost only', () => {
    expect(secureOrigin('https://shop.example/welcome?x=1')).toBe('https://shop.example');
    expect(secureOrigin('http://localhost:3000/welcome.html')).toBe('http://localhost:3000');
    expect(secureOrigin('http://shop.example/')).toBeNull();
    expect(secureOrigin('file:///tmp/x.html')).toBeNull();
    expect(secureOrigin('nope')).toBeNull();
  });
});

describe('clientDataJSON', () => {
  it('is a create for the given origin', () => {
    expect(JSON.parse(clientDataJSON('BwcH', 'https://shop.example'))).toEqual({
      type: 'webauthn.create', challenge: 'BwcH', origin: 'https://shop.example', crossOrigin: false,
    });
  });
});

describe('makeCredential', () => {
  const answer = { ok: true as const, clientDataJSON: 'e30', credentialId: 'AQID', attestationObject: 'oA', authenticatorData: 'BQY', publicKey: 'MDk' };

  it('reads like the browser credential the page expects', () => {
    const cred = makeCredential(answer, true, {} as typeof globalThis);
    expect(cred.id).toBe('AQID');
    expect([...new Uint8Array(cred.rawId)]).toEqual([1, 2, 3]);
    expect(cred.type).toBe('public-key');
    const response = cred.response as AuthenticatorAttestationResponse;
    expect(new TextDecoder().decode(response.clientDataJSON)).toBe('{}');
    expect([...new Uint8Array(response.getAuthenticatorData())]).toEqual([5, 6]);
    expect(response.getPublicKeyAlgorithm()).toBe(-7);
    expect(cred.getClientExtensionResults()).toEqual({ credProps: { rk: true } });
    expect((cred as unknown as { toJSON(): { rawId: string } }).toJSON().rawId).toBe('AQID');
  });

  it('takes the page prototypes so instanceof holds', () => {
    class PublicKeyCredential {}
    class AuthenticatorAttestationResponse {}
    const cred = makeCredential(answer, false, { PublicKeyCredential, AuthenticatorAttestationResponse } as unknown as typeof globalThis);
    expect(cred instanceof PublicKeyCredential).toBe(true);
    expect(cred.response instanceof AuthenticatorAttestationResponse).toBe(true);
    expect(cred.getClientExtensionResults()).toEqual({});
  });
});
