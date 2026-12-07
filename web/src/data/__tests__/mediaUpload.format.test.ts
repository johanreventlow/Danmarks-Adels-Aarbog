// buildVariants' formatvalg: en kilde med mulig gennemsigtighed (PNG) skal genkodes til WebP, ikke
// JPEG (som udfylder gennemsigtige områder med farve). Testmiljøet (node) har hverken
// createImageBitmap eller canvas, så begge erstattes af en falsk, der leverer en blob af den ønskede
// type — eller PNG, når "browseren" ikke kan kode WebP (HTML-standardens reserve).
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('../../supabase', () => ({ supabase: {} }));

import { buildVariants } from '../mediaUpload';

let kanKodeWebp = true;
const oenskedeTyper: string[] = [];

beforeEach(() => {
  kanKodeWebp = true;
  oenskedeTyper.length = 0;
  vi.stubGlobal('createImageBitmap', vi.fn(async () => ({ width: 3000, height: 2000, close: vi.fn() })));
  vi.stubGlobal('document', {
    createElement: (tag: string) => {
      if (tag !== 'canvas') throw new Error(`Uventet element: ${tag}`);
      return {
        width: 0,
        height: 0,
        getContext: () => ({ drawImage: vi.fn() }),
        toBlob: (cb: (b: Blob | null) => void, type: string) => {
          oenskedeTyper.push(type);
          const faktisk = type === 'image/webp' && !kanKodeWebp ? 'image/png' : type;
          cb(new Blob([`bytes-${faktisk}`], { type: faktisk }));
        },
      };
    },
  });
});

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('buildVariants — format', () => {
  it('genkoder et JPEG-foto til JPEG med .jpg-stier', async () => {
    const built = await buildVariants(new File(['x'], 'foto.jpg', { type: 'image/jpeg' }));

    expect(oenskedeTyper).toEqual(['image/jpeg', 'image/jpeg', 'image/jpeg']);
    for (const tier of ['thumb', 'medium', 'large'] as const) {
      expect(built[tier].mimeType).toBe('image/jpeg');
      expect(built[tier].storagePath).toMatch(new RegExp(`-${tier}\\.jpg$`));
    }
  });

  it('genkoder en PNG til WebP med .webp-stier, så gennemsigtigheden bevares', async () => {
    const built = await buildVariants(new File(['x'], 'Reventlow.png', { type: 'image/png' }));

    expect(oenskedeTyper).toEqual(['image/webp', 'image/webp', 'image/webp']);
    for (const tier of ['thumb', 'medium', 'large'] as const) {
      expect(built[tier].mimeType).toBe('image/webp');
      expect(built[tier].storagePath).toMatch(new RegExp(`-${tier}\\.webp$`));
    }
  });

  it('bruger den faktisk kodede type, når browseren falder tilbage til PNG', async () => {
    kanKodeWebp = false;

    const built = await buildVariants(new File(['x'], 'Reventlow.png', { type: 'image/png' }));

    for (const tier of ['thumb', 'medium', 'large'] as const) {
      expect(built[tier].mimeType).toBe('image/png');
      expect(built[tier].storagePath).toMatch(new RegExp(`-${tier}\\.png$`));
    }
  });
});
