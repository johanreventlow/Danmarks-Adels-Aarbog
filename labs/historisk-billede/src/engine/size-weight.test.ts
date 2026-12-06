import { describe, expect, it } from 'vitest';
import { LINES_ACROSS_FULL, LINES_ACROSS_TONE, sizeWeight } from './methods/line-renderer';

describe('sizeWeight (tonefald ved få linjer på tværs)', () => {
  it('giver ren tone under nedre grænse og fuldt mønster over øvre', () => {
    expect(sizeWeight(LINES_ACROSS_TONE * 9 - 1, 9)).toBe(0);
    expect(sizeWeight(LINES_ACROSS_FULL * 9 + 1, 9)).toBe(1);
  });

  it('blander jævnt imellem', () => {
    const mid = sizeWeight(((LINES_ACROSS_TONE + LINES_ACROSS_FULL) / 2) * 9, 9);
    expect(mid).toBeGreaterThan(0.4);
    expect(mid).toBeLessThan(0.6);
  });

  it('en 64 px miniature ved DPR 2 og 9 px linjeafstand vises som tone', () => {
    expect(sizeWeight(128, 9)).toBe(0);
  });
});
