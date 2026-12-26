import { describe, expect, it } from 'vitest';
import { shortHost, viewFor, vaultState } from './popup';

describe('viewFor', () => {
  it('lists the page logins, without sign-in-with ones', () => {
    const view = viewFor({
      ok: true,
      host: 'github.com',
      rows: [
        { id: 'a', name: 'GitHub', detail: 'jane' },
        { id: 'b', name: 'GitHub via Google', provider: 'google' },
      ],
    });
    expect(view).toEqual({ kind: 'list', host: 'github.com', rows: [{ id: 'a', name: 'GitHub', detail: 'jane' }] });
  });
  it('is empty without logins or on a page the extension does not run on', () => {
    expect(viewFor({ ok: true, host: 'example.com', rows: [] })).toEqual({ kind: 'empty', host: 'example.com' });
    expect(viewFor({ ok: true, host: null, rows: [] })).toEqual({ kind: 'empty', host: null });
  });
  it('knows a locked vault', () => {
    expect(viewFor({ ok: false, code: 'vault_locked', host: 'github.com' })).toEqual({ kind: 'locked', host: 'github.com' });
  });
  it('explains an unreachable app', () => {
    const view = viewFor({ ok: false, code: 'app_not_running' });
    expect(view.kind).toBe('problem');
    expect(view.kind === 'problem' && view.message).toMatch(/isn't running/);
  });
  it('shows the app error otherwise', () => {
    expect(viewFor({ ok: false, error: 'Unknown client.' })).toEqual({ kind: 'problem', message: 'Unknown client.' });
    expect(viewFor(undefined).kind).toBe('problem');
  });
});

describe('shortHost', () => {
  it('drops www.', () => {
    expect(shortHost('www.github.com')).toBe('github.com');
    expect(shortHost('gist.github.com')).toBe('gist.github.com');
  });
});

describe('vaultState', () => {
  it('follows what the app answered', () => {
    expect(vaultState({ kind: 'locked', host: null })).toBe('locked');
    expect(vaultState({ kind: 'list', host: 'a.example', rows: [] })).toBe('unlocked');
    expect(vaultState({ kind: 'empty', host: null })).toBe('unlocked');
    expect(vaultState({ kind: 'loading' })).toBeNull();
    expect(vaultState({ kind: 'problem', message: 'x' })).toBeNull();
  });
});
