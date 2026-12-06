import { expect, it } from 'vitest';
import { applyCssFilters } from './methods/css-filter';
import type { CssSettings } from './types';

const neutral: CssSettings = { grayscale: 0, sepia: 0, brightness: 1, contrast: 1, saturate: 1, hueRotate: 0 };

it('bevarer farver og alpha med neutrale Safari-parametre', () => {
  const pixels = new Uint8ClampedArray([10, 110, 240, 83, 255, 0, 0, 0]);
  applyCssFilters(pixels, neutral);
  expect([...pixels]).toEqual([10, 110, 240, 83, 255, 0, 0, 0]);
});

it('anvender CSS-matricerne i rækkefølge uden at ændre alpha', () => {
  const pixels = new Uint8ClampedArray([255, 0, 0, 128]);
  applyCssFilters(pixels, { ...neutral, grayscale: 1, sepia: 1 });
  expect([...pixels]).toEqual([73, 65, 51, 128]);
});
