import type { GeneratorOptions, Request } from './protocol';

// The generator's options, the same ones the app keeps (`generator` / `passphraseGenerator` prefs). The app answers
// every `generate` with the options it used, and saves the ones a request sends, so the in-page generator, the toolbar
// popup, the menu bar and the app's Generator all share one set.

export type Kind = 'password' | 'passphrase';

export type PasswordOpts = {
  length: number;
  uppercase: boolean;
  lowercase: boolean;
  digits: boolean;
  symbols: boolean;
  avoidAmbiguous: boolean;
  minNumbers: number;
  minSpecial: number;
};

export type PassphraseOpts = {
  words: number;
  separator: string;
  capitalize: boolean;
  includeNumber: boolean;
};

export const DEFAULT_PASSWORD: PasswordOpts = {
  length: 20,
  uppercase: true,
  lowercase: true,
  digits: true,
  symbols: true,
  avoidAmbiguous: true,
  minNumbers: 1,
  minSpecial: 1,
};

export const DEFAULT_PASSPHRASE: PassphraseOpts = {
  words: 6,
  separator: '-',
  capitalize: false,
  includeNumber: false,
};

/** The app's limits (PasswordGenerator.lengthRange, PassphraseGenerator.wordRange) and the minimum steppers. */
export const LENGTH = { min: 5, max: 128 } as const;
export const WORDS = { min: 3, max: 20 } as const;
export const MINIMUM = { min: 0, max: 9 } as const;

export type CharacterSet = 'uppercase' | 'lowercase' | 'digits' | 'symbols';
export const CHARACTER_SETS: readonly [CharacterSet, string][] = [
  ['uppercase', 'A-Z'],
  ['lowercase', 'a-z'],
  ['digits', '0-9'],
  ['symbols', '!@#$'],
];

/** The options the app reports with a value, over what was shown before. */
export function passwordFromReply(reply: GeneratorOptions, current: PasswordOpts): PasswordOpts {
  return {
    length: reply.length ?? current.length,
    uppercase: reply.uppercase ?? current.uppercase,
    lowercase: reply.lowercase ?? current.lowercase,
    digits: reply.digits ?? current.digits,
    symbols: reply.symbols ?? current.symbols,
    avoidAmbiguous: reply.avoidAmbiguous ?? current.avoidAmbiguous,
    minNumbers: reply.minNumbers ?? current.minNumbers,
    minSpecial: reply.minSpecial ?? current.minSpecial,
  };
}

export function passphraseFromReply(reply: GeneratorOptions, current: PassphraseOpts): PassphraseOpts {
  return {
    words: reply.length ?? current.words,
    separator: reply.separator ?? current.separator,
    capitalize: reply.capitalize ?? current.capitalize,
    includeNumber: reply.includeNumber ?? current.includeNumber,
  };
}

/**
 * A `generate` request. With options (once the app has told us its own), they go along and the app saves them; without,
 * the app uses what it has saved.
 */
export function generateRequest(kind: Kind, options?: { password?: PasswordOpts; passphrase?: PassphraseOpts }): Request {
  const request: Request = { command: 'generate', field: kind === 'passphrase' ? 'passphrase' : undefined };
  const p = options?.password;
  const w = options?.passphrase;
  if (kind === 'password' && p) {
    Object.assign(request, {
      length: p.length,
      uppercase: p.uppercase,
      lowercase: p.lowercase,
      digits: p.digits,
      symbols: p.symbols,
      avoidAmbiguous: p.avoidAmbiguous,
      minNumbers: p.minNumbers,
      minSpecial: p.minSpecial,
    });
  } else if (kind === 'passphrase' && w) {
    Object.assign(request, { length: w.words, separator: w.separator, capitalize: w.capitalize, includeNumber: w.includeNumber });
  }
  return request;
}

/** Turns one character set on or off, but never the last one: a password needs at least one kind of character. */
export function toggleSet(options: PasswordOpts, set: CharacterSet): PasswordOpts {
  const on = !options[set];
  if (!on && CHARACTER_SETS.filter(([key]) => options[key]).length <= 1) return options;
  return { ...options, [set]: on };
}
