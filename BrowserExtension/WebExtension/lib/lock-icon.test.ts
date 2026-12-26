import { describe, expect, it } from 'vitest';
import { greyOut } from './lock-icon';

describe('greyOut', () => {
  it('turns colour into one grey and fades it, keeping clear pixels clear', () => {
    const px = greyOut(new Uint8ClampedArray([201, 38, 45, 255, 0, 0, 0, 0]));
    expect(px[0]).toBe(px[1]);
    expect(px[1]).toBe(px[2]);
    expect(px[3]).toBe(204);
    expect(px[7]).toBe(0);
  });

  it('keeps white light and black dark', () => {
    const px = greyOut(new Uint8ClampedArray([255, 255, 255, 255, 0, 0, 0, 255]));
    expect(px[0]).toBeGreaterThan(200);
    expect(px[4]).toBeLessThan(80);
  });
});
