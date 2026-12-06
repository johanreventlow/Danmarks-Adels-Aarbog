import { describe, expect, it } from 'vitest';
import { gaussianBlur, sobel } from './prefilter';

describe('Forbehandling', () => {
  const width = 17;
  const height = 11;
  const flat = new Float32Array(width * height).fill(0.375);

  it('bevarer niveauet i et konstant billede, også ved kanten', () => {
    const blurred = gaussianBlur(flat, width, height, 12);
    expect(blurred.every(value => Math.abs(value - 0.375) < 1e-6)).toBe(true);
  });

  it('finder ingen kanter i et konstant billede', () => {
    expect(sobel(flat, width, height).every(value => value === 0)).toBe(true);
  });
});
