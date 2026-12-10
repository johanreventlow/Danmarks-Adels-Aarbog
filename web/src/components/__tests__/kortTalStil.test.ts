import { expression } from '@maplibre/maplibre-gl-style-spec';
import { describe, expect, it } from 'vitest';
import { talStil } from '../kortTalStil';

const FARVER = { bordeaux: '#7a1f2b', inkMuted: '#8a8478' };
const spec = {
  type: 'color', 'property-type': 'data-driven', expression: { interpolated: false, parameters: ['zoom', 'feature'] },
} as never;

function evaluer(udtryk: unknown, art: string, variant: string): string {
  const r = expression.createPropertyExpression(udtryk as never, spec);
  if (r.result !== 'success') throw new Error('ugyldigt udtryk');
  const farve = (r.value as { evaluate: (g: unknown, f: unknown) => { r: number; g: number; b: number; a: number } })
    .evaluate({ zoom: 0 }, { type: 1, properties: { art, variant } });
  const { r: rr, g, b, a } = farve;
  return `${Math.round(rr * 255)},${Math.round(g * 255)},${Math.round(b * 255)},${Math.round(a * 100) / 100}`;
}

const HVID = '255,255,255,1';

describe('talStil', () => {
  const { farve, halo } = talStil(FARVER);

  it('samlet + fuld og samlet + graa: hvidt tal uden halo', () => {
    for (const variant of ['fuld', 'graa']) {
      expect(evaluer(farve, 'samlet', variant)).toBe(HVID);
      expect(evaluer(halo, 'samlet', variant)).toBe('0,0,0,0');
    }
  });

  it('samlet + hul og samlet + graa-hul: ikke hvidt (papirbund), med papirhalo', () => {
    expect(evaluer(farve, 'samlet', 'hul')).toBe('122,31,43,1');
    expect(evaluer(farve, 'samlet', 'graa-hul')).toBe('138,132,120,1');
    for (const variant of ['hul', 'graa-hul']) expect(evaluer(halo, 'samlet', variant)).not.toBe('0,0,0,0');
  });

  it('enkeltsegl: bordeaux, grå steder inkMuted, altid papirhalo', () => {
    expect(evaluer(farve, 'foedsel', 'fuld')).toBe('122,31,43,1');
    expect(evaluer(farve, 'foedsel', 'graa')).toBe('138,132,120,1');
    expect(evaluer(halo, 'foedsel', 'fuld')).not.toBe('0,0,0,0');
  });
});
