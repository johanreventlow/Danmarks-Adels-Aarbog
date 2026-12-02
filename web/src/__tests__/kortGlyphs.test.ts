// Kortskrift: EB Garamond som MapLibre-glyphs under /kortfiler/glyphs-v1 (se docs/kort-glyphs.md).
// Mappenavnene er de tre fontstack-navne fra KORT_SKRIFTER i @daa/map-style.
import { describe, expect, it } from 'vitest';
import { existsSync, statSync } from 'node:fs';
import { KORT_SKRIFTER } from '@daa/map-style';

const SKRIFTER = Object.values(KORT_SKRIFTER).flat() as string[];
const RANGES = ['0-255.pbf', '8192-8447.pbf'];

describe('kortskrift: glyph-filer', () => {
  for (const navn of SKRIFTER) {
    for (const range of RANGES) {
      it(`${navn}/${range} findes og er ikke tom`, () => {
        const url = new URL(`../../public/kortfiler/glyphs-v1/${navn}/${range}`, import.meta.url);
        expect(existsSync(url)).toBe(true);
        expect(statSync(url).size).toBeGreaterThan(0);
      });
    }
  }
});
