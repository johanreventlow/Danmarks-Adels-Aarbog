import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { color } from '@daa/theme';
import { PAPIR } from '../farver';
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
// Alle måder at hente en modul på: `import … from`, `export … from`, side-effekt-`import '…'`, `import(…)` og `require(…)`.
const importerFraKode = (kode: string): string[] => {
  const moenstre = [
    /^\s*(?:import|export)\b[^;]*?\bfrom\s+['"]([^'"]+)['"]/gms,
    /^\s*import\s+['"]([^'"]+)['"]/gm,
    /\bimport\s*\(\s*['"]([^'"]+)['"]/g,
    /\brequire\s*\(\s*['"]([^'"]+)['"]/g,
  ];
  return moenstre.flatMap((m) => [...kode.matchAll(m)].map((x) => x[1]));
};
const importer = (fil: string): string[] => importerFraKode(readFileSync(join(src, fil), 'utf8'));

const LAG: SeglLag[] = ['foedsel', 'vielse', 'doed', 'begravelse', 'gods'];

describe('importvagten', () => {
  it('fanger alle former for modulindhentning', () => {
    const kode = "import './a';\nconst b = await import('./b');\nconst c = require('./c');\nimport { x } from './d';\nexport * from './e';";
    expect(importerFraKode(kode).sort()).toEqual(['./a', './b', './c', './d', './e']);
  });
});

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

  it('samlet er større og har heltalsstørrelse', () => {
    expect(Number.isInteger(SEGL_SAMLET_PX)).toBe(true);
    expect(SEGL_SAMLET_PX).toBeGreaterThan(SEGL_PX);
  });

  it('samlet har guldkant på den ydre cirkel (inkMuted som grå, bordeaux som hul)', () => {
    const ydre = (v: (typeof SEGL_VARIANTER)[number]) => seglSvg('samlet', v).match(/<circle[^>]*>/)![0];
    expect(ydre('fuld')).toContain(`stroke="${color.gold}"`);
    expect(ydre('fuld')).toContain(`fill="${color.bordeaux}"`);
    expect(ydre('hul')).toContain(`stroke="${color.bordeaux}"`);
    expect(ydre('hul')).toContain(`fill="${PAPIR}"`);
    expect(ydre('graa')).toContain(`stroke="${color.inkMuted}"`);
    expect(ydre('graa')).toContain(`fill="${color.inkMuted}"`);
    expect(ydre('graa-hul')).toContain(`stroke="${color.inkMuted}"`);
    expect(ydre('graa-hul')).toContain(`fill="${PAPIR}"`);
    // den hule variant har sin guldring som anden cirkel
    expect(seglSvg('samlet', 'hul').match(/<circle[^>]*>/g)![1]).toContain(`stroke="${color.gold}"`);
  });

  it('hule og grå varianter har de rigtige farver på det enkelte segl', () => {
    const cirkel = (v: (typeof SEGL_VARIANTER)[number]) => seglSvg('doed', v).match(/<circle[^>]*>/)![0];
    expect(cirkel('hul')).toContain(`fill="${PAPIR}"`);
    expect(cirkel('hul')).toContain(`stroke="${color.bordeaux}"`);
    expect(cirkel('graa')).toContain(`fill="${color.inkMuted}"`);
    expect(cirkel('graa')).toContain(`stroke="${PAPIR}"`);
    expect(cirkel('graa-hul')).toContain(`fill="${PAPIR}"`);
    expect(cirkel('graa-hul')).toContain(`stroke="${color.inkMuted}"`);
  });

  it('ingen flydende-komma-støj i tallene', () => {
    for (const art of SEGL_ARTER) for (const v of SEGL_VARIANTER) expect(seglSvg(art, v)).not.toMatch(/\d\.\d{3,}/);
    for (const lag of LAG) expect(minitegnSvg(lag)).not.toMatch(/\d\.\d{3,}/);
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
