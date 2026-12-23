import { describe, expect, it } from 'vitest';
import { DEFAULT_PASSPHRASE, DEFAULT_PASSWORD, generateRequest, passphraseFromReply, passwordFromReply, toggleSet } from './generator-options';

describe('generator options', () => {
  it('takes what the app reports and keeps the rest', () => {
    expect(passwordFromReply({ length: 32, symbols: false }, DEFAULT_PASSWORD)).toEqual({ ...DEFAULT_PASSWORD, length: 32, symbols: false });
    expect(passphraseFromReply({ length: 8, separator: '.' }, DEFAULT_PASSPHRASE)).toEqual({ ...DEFAULT_PASSPHRASE, words: 8, separator: '.' });
  });

  it('asks with the saved options until it has its own, then sends them', () => {
    expect(generateRequest('password')).toEqual({ command: 'generate', field: undefined });
    expect(generateRequest('passphrase')).toEqual({ command: 'generate', field: 'passphrase' });
    const password = { ...DEFAULT_PASSWORD, length: 12, digits: false };
    expect(generateRequest('password', { password })).toMatchObject({ length: 12, digits: false, uppercase: true, minSpecial: 1 });
    expect(generateRequest('passphrase', { password, passphrase: { ...DEFAULT_PASSPHRASE, words: 4 } })).toEqual({
      command: 'generate', field: 'passphrase', length: 4, separator: '-', capitalize: false, includeNumber: false,
    });
  });

  it('never turns off the last character set', () => {
    const onlyDigits = { ...DEFAULT_PASSWORD, uppercase: false, lowercase: false, symbols: false };
    expect(toggleSet(onlyDigits, 'digits')).toBe(onlyDigits);
    expect(toggleSet(onlyDigits, 'symbols').symbols).toBe(true);
    expect(toggleSet(DEFAULT_PASSWORD, 'symbols').symbols).toBe(false);
  });
});
