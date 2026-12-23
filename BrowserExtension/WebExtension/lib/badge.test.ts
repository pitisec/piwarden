import { describe, expect, it } from 'vitest';
import { badgeText } from './badge';

describe('badgeText', () => {
  it('shows nothing without logins', () => {
    expect(badgeText(0)).toBe('');
    expect(badgeText(-1)).toBe('');
  });
  it('shows the count', () => {
    expect(badgeText(1)).toBe('1');
    expect(badgeText(99)).toBe('99');
  });
  it('caps long counts so they fit the icon', () => {
    expect(badgeText(100)).toBe('99+');
  });
});
