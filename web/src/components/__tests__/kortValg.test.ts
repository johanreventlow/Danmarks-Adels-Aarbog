import { describe, expect, it } from 'vitest';
import { kortValg } from '../kortValg';

describe('kortValg', () => {
  it('mini uden nøgle: ikke interaktiv, kompakt kildeangivelse, tom papirflade', () => {
    const v = kortValg('mini', undefined, 'https://a');
    expect(v.interactive).toBe(false);
    expect(v.attributionControl).toEqual({ compact: true });
    expect(v.style.sources).toEqual({});
  });

  it('explorer med nøgle: Protomaps-kilde og glyphs fra egen origin', () => {
    const v = kortValg('explorer', 'k', 'https://a');
    expect(v.interactive).toBe(true);
    expect(v.attributionControl).toEqual({ compact: false });
    const kilde = v.style.sources.protomaps as { url: string };
    expect(kilde.url).toContain('api.protomaps.com');
    expect(v.style.glyphs).toBe('https://a/kortfiler/glyphs-v1/{fontstack}/{range}.pbf');
  });
});

it('vælger stil: standard har Protomaps-POI-laget, kobberstik (standard) har skovmønstret', () => {
  const standard = kortValg('explorer', 'k', 'https://a', 'standard').style.layers.map((lag) => lag.id);
  const daa = kortValg('explorer', 'k', 'https://a').style.layers.map((lag) => lag.id);
  expect(standard).toContain('pois');
  expect(standard).not.toContain('skov_traer');
  expect(daa).toContain('skov_traer');
  expect(daa).not.toContain('pois');
});

it('kortets knapper er på dansk (#820, lav 14)', () => {
  expect(kortValg('explorer', 'n', 'https://a').locale).toMatchObject({ 'Map.Title': 'Kort', 'NavigationControl.ZoomIn': 'Zoom ind' });
});
