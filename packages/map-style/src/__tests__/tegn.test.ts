import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { color } from '@daa/theme';
import { describe, expect, it } from 'vitest';
import {
  MINITEGN_PX,
  SEGL_ARTER,
  SEGL_PX,
  SEGL_SAMLET_PX,
  SEGL_VARIANTER,
  minitegnId,
  minitegnSvg,
  seglId,
  seglSvg,
  svgDataUrl,
  type SeglLag,
} from '../tegn';

const src = join(dirname(fileURLToPath(import.meta.url)), '..');
const importer = (fil: string): string[] =>
  [...readFileSync(join(src, fil), 'utf8').matchAll(/^\s*(?:import|export)\b[^;]*?from\s+['"]([^'"]+)['"]/gms)].map((m) => m[1]);

const LAG: SeglLag[] = ['foedsel', 'vielse', 'doed', 'begravelse', 'gods'];

describe('segl', () => {
  it('id-navne', () => {
    expect(seglId('doed', 'hul')).toBe('segl-doed-hul');
    expect(minitegnId('gods')).toBe('minitegn-gods');
  });

  it('alle arter x varianter giver komplette svg-er', () => {
    for (const art of SEGL_ARTER) {
      for (const v of SEGL_VARIANTER) {
        const svg = seglSvg(art, v);
        expect(svg.startsWith('<svg')).toBe(true);
        expect(svg).toContain('width=');
        expect(svg).toContain('height=');
        expect(svg).toContain('viewBox=');
        expect(svg).not.toMatch(/href=|url\(|<image/);
      }
    }
  });

  it('hul-varianterne har ikke bordeaux som fyld på seglets cirkel', () => {
    for (const art of SEGL_ARTER) {
      for (const v of ['hul', 'graa-hul'] as const) {
        const cirkel = seglSvg(art, v).match(/<circle[^>]*>/)![0];
        expect(cirkel).not.toContain(`fill="${color.bordeaux}"`);
      }
    }
  });

  it('fuld har bordeaux fyld, graa har inkMuted', () => {
    expect(seglSvg('doed', 'fuld')).toContain(`fill="${color.bordeaux}"`);
    expect(seglSvg('doed', 'graa')).toContain(`fill="${color.inkMuted}"`);
    expect(seglSvg('doed', 'graa')).toContain('opacity="0.6"');
  });

  it('width/height er dobbelt CSS-størrelse, viewBox i CSS-px', () => {
    for (const art of SEGL_ARTER) {
      const px = art === 'samlet' ? SEGL_SAMLET_PX : SEGL_PX;
      for (const v of SEGL_VARIANTER) {
        const svg = seglSvg(art, v);
        expect(svg).toContain(`width="${px * 2}" height="${px * 2}"`);
        expect(svg).toContain(`viewBox="0 0 ${px} ${px}"`);
      }
    }
  });

  it('samlet er større, har heltalsstørrelse og guldkant', () => {
    expect(Number.isInteger(SEGL_SAMLET_PX)).toBe(true);
    expect(SEGL_SAMLET_PX).toBeGreaterThan(SEGL_PX);
    expect(seglSvg('samlet', 'fuld')).toContain(color.gold);
  });

  it('minitegn findes for alle lag', () => {
    for (const lag of LAG) {
      const svg = minitegnSvg(lag);
      expect(svg.startsWith('<svg')).toBe(true);
      expect(svg).toContain(`width="${MINITEGN_PX * 2}" height="${MINITEGN_PX * 2}"`);
      expect(svg).toContain(`viewBox="0 0 ${MINITEGN_PX} ${MINITEGN_PX}"`);
    }
  });

  it('svgDataUrl', () => {
    const u = svgDataUrl(seglSvg('vielse', 'fuld'));
    expect(u.startsWith('data:image/svg+xml;charset=utf-8,')).toBe(true);
    expect(u).not.toContain('<');
  });

  it('indgangen trækker ikke grundkortbiblioteket med', () => {
    for (const i of importer('tegn.ts')) expect(['@daa/theme', './farver']).toContain(i);
    expect(importer('tegn.ts').length).toBeGreaterThan(0);
    for (const i of importer('farver.ts')) expect(i).toBe('@daa/theme');
  });
});
