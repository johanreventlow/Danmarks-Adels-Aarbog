import { describe, expect, it } from 'vitest';
import { validateStyleMin } from '@maplibre/maplibre-gl-style-spec';
import type { FillLayerSpecification, LineLayerSpecification, StyleSpecification } from '@maplibre/maplibre-gl-style-spec';
import { kirkerOgHerregaarde, daaKortStil, protomapsKilde, KORT_SKRIFTER, TRAE_MOENSTRE, PAPIR } from '../index';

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
    for (const id of ['pois', 'roads_shields', 'address_label', 'roads_oneway', 'boundaries'])
      expect(ids).not.toContain(id);
    expect(ids.some((i) => i.startsWith('roads_tunnels_'))).toBe(false);
  });
  it('tegner bygninger med papirtone og blækomrids fra zoom 14', () => {
    expect(stil.layers.find((l) => l.id === 'buildings')).toMatchObject({
      type: 'fill', minzoom: 14, paint: { 'fill-color': '#e3d7bd' },
    });
    expect(stil.layers.find((l) => l.id === 'bygning_omrids')).toMatchObject({
      type: 'line', 'source-layer': 'buildings', minzoom: 14,
      paint: { 'line-width': 0.6, 'line-opacity': ['interpolate', ['linear'], ['zoom'], 14, 0.3, 15, 0.8] },
    });
  });
  it('viser stiplede markveje fra zoom 14 og tynde serviceveje fra zoom 13', () => {
    expect(stil.layers.find((l) => l.id === 'roads_other')).toMatchObject({
      type: 'line', minzoom: 14, paint: { 'line-dasharray': [3, 2], 'line-width': 0.6 },
    });
    expect(stil.layers.find((l) => l.id === 'roads_minor_service')).toMatchObject({
      type: 'line', minzoom: 13, paint: { 'line-width': 0.6 },
    });
  });
  it('viser kursiverede bydelsnavne, kirker og herregårde fra zoom 13', () => {
    for (const id of ['places_subplace', 'kirker_og_herregaarde']) {
      expect(stil.layers.find((l) => l.id === id)).toMatchObject({
        type: 'symbol', minzoom: 13, layout: { 'text-font': KORT_SKRIFTER.kursiv },
      });
    }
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
    expect(lag('byflade').minzoom).toBe(10);
  });
  it('skov_traer vælger mønster efter zoom', () => {
    expect(lag('skov_traer').paint?.['fill-pattern']).toEqual(
      ['step', ['zoom'], 'traer-z8', 9, 'traer-z9', 10, 'traer-z10', 11, 'traer-z11', 12, 'traer-z12', 13, 'traer-z13'],
    );
  });
  it('stilens fill-pattern bruger kun de registrerede træmønstre', () => {
    const moenstre = new Set<unknown>();
    for (const l of stil.layers) {
      const p = (l as { paint?: Record<string, unknown> }).paint?.['fill-pattern'];
      if (Array.isArray(p) && p[0] === 'step') {
        p.slice(2).forEach((v, i) => { if (i % 2 === 0) moenstre.add(v); });
      } else if (p !== undefined) {
        moenstre.add(p);
      }
    }
    expect([...moenstre]).toEqual(TRAE_MOENSTRE.map((m) => m.navn));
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

describe('TRAE_MOENSTRE', () => {
  it('har ét mønster pr. helt zoomtrin z8–z13 med ca. 1,3× vækst pr. trin', () => {
    expect(TRAE_MOENSTRE.map((m) => m.zoom)).toEqual([8, 9, 10, 11, 12, 13]);
    expect(TRAE_MOENSTRE.map((m) => m.navn)).toEqual(['traer-z8', 'traer-z9', 'traer-z10', 'traer-z11', 'traer-z12', 'traer-z13']);
    expect(TRAE_MOENSTRE.map((m) => 128 / m.pixelRatio)).toEqual([16, 21, 27, 35, 46, 59]);
  });

  it('rastrerer det samme 16×16-koordinatsystem til 128×128 px', () => {
    for (const m of TRAE_MOENSTRE) {
      expect(m.svg).toContain('viewBox="0 0 16 16"');
      expect(m.svg).toContain('width="128" height="128"');
    }
  });
});

it('bygger et ikonfrit navnelag for kirker, herregårde og ruiner', () => {
  const lag = kirkerOgHerregaarde({
    kilde: 'testfliser', skrift: KORT_SKRIFTER.kursiv, farve: '#432', glorie: PAPIR, minzoom: 13,
  });
  expect(lag).toMatchObject({
    type: 'symbol', source: 'testfliser', 'source-layer': 'pois', minzoom: 13,
    // Flisernes egen min_zoom pr. navn følges, så små kirker ikke fylder kortet ved zoom 13.
    filter: ['all',
      ['in', ['get', 'kind'], ['literal', ['place_of_worship', 'castle', 'manor', 'ruins']]],
      ['>=', ['zoom'], ['coalesce', ['get', 'min_zoom'], 0]],
    ],
    layout: {
      'text-font': KORT_SKRIFTER.kursiv,
      'text-size': ['interpolate', ['linear'], ['zoom'], 13, 11, 18, 16],
    },
    paint: { 'text-color': '#432', 'text-halo-color': PAPIR },
  });
  if (lag.type !== 'symbol') throw new Error('Navnelaget skal være et symbollag');
  expect(lag.layout?.['icon-image']).toBeUndefined();
  const navneudtryk = JSON.stringify(lag.layout?.['text-field']);
  expect(navneudtryk).toContain('"name:da"');
  expect(navneudtryk).toContain('"name"');
  expect(navneudtryk).not.toContain('text-font');
});

it('kirkenavne ligger under bynavnene, så landsbynavnet vinder ved sammenstød', () => {
  expect(ids.indexOf('kirker_og_herregaarde')).toBeGreaterThan(-1);
  expect(ids.indexOf('kirker_og_herregaarde')).toBeLessThan(ids.indexOf('places_subplace'));
  expect(ids.indexOf('kirker_og_herregaarde')).toBeLessThan(ids.indexOf('places_locality'));
});

it('kun markveje, stier og ridestier tegnes stiplet, og først fra zoom 14', () => {
  const sti = lag('roads_other') as unknown as LineLayerSpecification;
  expect(sti.minzoom).toBe(14);
  expect(JSON.stringify(sti.filter)).toMatch(/track.*path.*bridleway/);
  expect(JSON.stringify(sti.filter)).not.toMatch(/footway|cycleway/);
});
