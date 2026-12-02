import { describe, expect, it } from 'vitest';
import { validateStyleMin } from '@maplibre/maplibre-gl-style-spec';
import type { FillLayerSpecification, LineLayerSpecification, StyleSpecification } from '@maplibre/maplibre-gl-style-spec';
import { daaKortStil, protomapsKilde, KORT_SKRIFTER, TRAE_MOENSTER, PAPIR } from '../index';

const stil = daaKortStil({ kilde: protomapsKilde('k'), glyphs: 'https://x/kortfiler/glyphs-v1/{fontstack}/{range}.pbf' });
const ids = stil.layers.map((l) => l.id);
const lag = (id: string) => {
  const l = stil.layers.find((x) => x.id === id);
  if (!l) throw new Error('lag mangler: ' + id);
  return l as FillLayerSpecification;
};

// Samler alle strenge, der optræder som text-font-værdi i symbol-lagenes layout, også inde i
// format-sektioner og literal-udtryk.
function alleSkrifter(s: StyleSpecification): Set<string> {
  const ud = new Set<string>();
  // En text-font-værdi er enten et ordinært skriftnavne-array eller et udtryk (case m.m.) med
  // literal-arrays inden i. Kun skriftnavnene tælles, ikke udtrykkets operatorer.
  const literaler = (v: unknown): void => {
    if (!Array.isArray(v)) return;
    if (v[0] === 'literal' && Array.isArray(v[1])) v[1].forEach((f) => typeof f === 'string' && ud.add(f));
    else v.forEach(literaler);
  };
  const saml = (v: unknown): void => {
    if (Array.isArray(v) && v.length > 0 && v.every((x) => typeof x === 'string')) v.forEach((f) => ud.add(f as string));
    else literaler(v);
  };
  const gaa = (v: unknown) => {
    if (Array.isArray(v)) v.forEach(gaa);
    else if (v && typeof v === 'object') {
      for (const [k, w] of Object.entries(v)) {
        if (k === 'text-font') saml(w);
        else gaa(w);
      }
    }
  };
  for (const l of s.layers) if (l.type === 'symbol') gaa(l.layout);
  return ud;
}

describe('daaKortStil', () => {
  it('er en gyldig MapLibre-stil', () => expect(validateStyleMin(stil)).toEqual([]));
  it('fjerner moderne støj', () => {
    for (const id of ['pois', 'buildings', 'roads_shields', 'address_label', 'roads_oneway', 'boundaries', 'places_subplace', 'roads_other'])
      expect(ids).not.toContain(id);
    expect(ids.some((i) => i.startsWith('roads_tunnels_'))).toBe(false);
  });
  it('administrative zoner tegnes ikke', () =>
    expect(JSON.stringify(lag('landuse_park').filter)).not.toMatch(/military|nature_reserve|national_park|protected_area|naval_base|airfield/));
  it('havet er baggrund; vandlinjer ligger under landfladen', () => {
    expect(JSON.stringify(lag('water').filter)).toContain('ocean');
    const vl = ids.filter((i) => i.startsWith('vandlinje_'));
    expect(vl).toHaveLength(6);
    vl.forEach((i) => expect(ids.indexOf(i)).toBeLessThan(ids.indexOf('earth')));
  });
  it('søomrids kun om søer', () => expect(JSON.stringify(lag('kyst_soe').filter)).toMatch(/lake.*reservoir.*pond/));
  it('veje er tynde streger: ingen kantlinjer, og højst 3,5 px selv på gadeniveau', () => {
    expect(ids.some((i) => /^roads_.*casing/.test(i))).toBe(false);
    const veje = stil.layers.filter((l) => /^roads_(bridges_)?(highway|major|minor|link|rail)$/.test(l.id));
    expect(veje.length).toBeGreaterThanOrEqual(5);
    for (const l of veje) {
      const w = (l as LineLayerSpecification).paint?.['line-width'] as unknown[];
      const tal = w.slice(3).filter((_, i) => i % 2 === 1) as number[];
      expect(Math.max(...tal)).toBeLessThanOrEqual(3.5);
    }
  });
  it('skov som mønster fra zoom 8; byflade fra zoom 10', () => {
    expect(lag('skov_traer').minzoom).toBe(8);
    expect(lag('skov_traer').paint?.['fill-pattern']).toBe(TRAE_MOENSTER.navn);
    expect(lag('byflade').minzoom).toBe(10);
  });
  it('eneste fill-pattern er træmønstret', () => {
    const moenstre = new Set<unknown>();
    for (const l of stil.layers) {
      const p = (l as { paint?: Record<string, unknown> }).paint?.['fill-pattern'];
      if (p !== undefined) moenstre.add(p);
    }
    expect([...moenstre]).toEqual([TRAE_MOENSTER.navn]);
  });
  it('al tekst bruger DAA-skrifterne, også inde i format-udtryk', () => {
    const tilladte = new Set<string>(Object.values(KORT_SKRIFTER).flat());
    for (const f of alleSkrifter(stil)) expect(tilladte.has(f)).toBe(true);
    expect(alleSkrifter(stil).size).toBeGreaterThan(0);
  });
  it('ingen sprite og ingen ikoner', () => {
    expect(stil.sprite).toBeUndefined();
    for (const l of stil.layers) if (l.type === 'symbol') expect(l.layout?.['icon-image']).toBeUndefined();
  });
  it('glyphs-URL sendes uændret igennem', () => expect(stil.glyphs).toBe('https://x/kortfiler/glyphs-v1/{fontstack}/{range}.pbf'));
  it('kilden er protomaps', () => expect(stil.sources.protomaps).toMatchObject({ type: 'vector' }));
  it('uden kilde: kun papirflade, ingen sources, stadig gyldig', () => {
    const tom = daaKortStil({ kilde: null, glyphs: 'https://x/{fontstack}/{range}.pbf' });
    expect(tom.sources).toEqual({});
    expect(tom.layers.map((l) => l.type)).toEqual(['background']);
    expect(JSON.stringify(tom.layers[0])).toContain(PAPIR);
    expect(validateStyleMin(tom)).toEqual([]);
  });
});

describe('TRAE_MOENSTER', () => {
  it('er en 16×16-SVG rastreret til 32 px', () => {
    expect(TRAE_MOENSTER.svg).toContain('viewBox="0 0 16 16"');
    expect(TRAE_MOENSTER.svg).toContain('width="32" height="32"');
    expect(TRAE_MOENSTER.pixelRatio).toBe(2);
  });
});
