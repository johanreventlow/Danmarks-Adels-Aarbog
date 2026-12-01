// DAA-kortstil: Protomaps' basemaps-lag i 1700-tals-papirstil. Ren data, ingen DOM/maplibre-gl.
import { layers, namedFlavor } from '@protomaps/basemaps';
import type { Flavor } from '@protomaps/basemaps';
import type { LayerSpecification, StyleSpecification, VectorSourceSpecification } from '@maplibre/maplibre-gl-style-spec';
import { KORT_BLAEK, KORT_FARVER, KORT_SEPIA, KORT_SKRIFTER, PAPIR } from './farver';
import { TRAE_MOENSTER } from './moenster';

const KILDE = 'protomaps';

// Moderne støj, der ikke hører hjemme på et kort i 1700-tals-stil.
const FJERN =
  /^(pois|address_label|roads_oneway|roads_shields|buildings|landuse_(hospital|school|industrial|zoo|aerodrome|runway|pier|pedestrian)|roads_(runway|taxiway|pier|tunnels_.*|minor_service.*|other|labels_minor|labels_major|bridges_(other|minor|link).*)|places_subplace)$/;

const linje = (id: string, kildelag: string, paint: Record<string, unknown>, filter?: unknown[]) =>
  ({ id, type: 'line', source: KILDE, 'source-layer': kildelag, ...(filter ? { filter } : {}), paint }) as LayerSpecification;

const TILLADTE = new Set<string>(Object.values(KORT_SKRIFTER).flat());

// Basemaps hardkoder »Noto Sans Devanagari Regular v1« i format-sektionernes text-font (et
// case-udtryk med literal-arrays). Alle skriftnavne, der ikke er DAA-skrifter, bliver den
// almindelige DAA-skrift; alt andet i udtrykket (også andre `text-font`-ord) rører vi ikke.
function ensretSkrift(v: unknown, iFont = false): unknown {
  if (Array.isArray(v)) {
    if (iFont && v[0] === 'literal' && Array.isArray(v[1])) {
      return ['literal', v[1].map((f) => (typeof f === 'string' && !TILLADTE.has(f) ? KORT_SKRIFTER.normal[0] : f))];
    }
    return v.map((x) => ensretSkrift(x, iFont));
  }
  if (v && typeof v === 'object') {
    return Object.fromEntries(Object.entries(v).map(([k, w]) => [k, ensretSkrift(w, iFont || k === 'text-font')]));
  }
  return v;
}

export interface KortStilValg {
  kilde: VectorSourceSpecification | null;
  glyphs: string;
}

export function daaKortStil({ kilde, glyphs }: KortStilValg): StyleSpecification {
  if (!kilde) {
    return { version: 8, glyphs, sources: {}, layers: [{ id: 'papir', type: 'background', paint: { 'background-color': PAPIR } }] };
  }
  const flavor = { ...namedFlavor('light'), ...KORT_FARVER } as Flavor;
  let L: LayerSpecification[] = layers(KILDE, flavor, { lang: 'da' }).filter((l) => !FJERN.test(l.id));

  L = L.map((l) => {
    if (l.type !== 'symbol') return l;
    const layout = ensretSkrift({ ...l.layout }) as Record<string, unknown>;
    delete layout['icon-image'];
    layout['text-font'] = KORT_SKRIFTER.kursiv;
    if (l.id === 'places_region' || l.id === 'places_country') {
      layout['text-font'] = KORT_SKRIFTER.normal;
      layout['text-transform'] = 'uppercase';
      layout['text-letter-spacing'] = 0.25;
    }
    return { ...l, layout, paint: { ...l.paint, ...(/^water_/.test(l.id) ? { 'text-color': KORT_SEPIA } : {}) } } as LayerSpecification;
  });

  // Havet er baggrund (vandfladen tegner ikke ocean).
  L = L.map((l) => (l.id === 'water' && 'filter' in l ? ({ ...l, filter: ['all', l.filter, ['!=', 'kind', 'ocean']] } as LayerSpecification) : l));
  // Administrative zoner (skydeområder, fredninger, nationalparker) tegnes ikke.
  L = L.map((l) =>
    l.id === 'landuse_park'
      ? ({ ...l, filter: ['in', 'kind', 'park', 'cemetery', 'forest', 'golf_course', 'wood', 'scrub', 'grassland', 'grass', 'sand'] } as LayerSpecification)
      : l,
  );
  // Moderne kommune-/regionsgrænser tegnes ikke.
  L = L.filter((l) => l.id !== 'boundaries');

  // Byer som en svagt mørkere, blækindrammet flade fra zoom 10.
  const pi = L.findIndex((l) => l.id === 'landuse_park');
  L.splice(pi, 0, {
    id: 'byflade',
    type: 'fill',
    minzoom: 10,
    source: KILDE,
    'source-layer': 'landuse',
    filter: ['in', ['get', 'kind'], ['literal', ['residential', 'commercial', 'retail']]],
    paint: { 'fill-color': '#e9dec7', 'fill-outline-color': 'rgba(61,56,47,0.45)', 'fill-opacity': ['interpolate', ['linear'], ['zoom'], 10, 0.4, 12, 1] },
  } as LayerSpecification);

  // Vandlinjer (graveret kyst-effekt) under landfladen.
  const ei = L.findIndex((l) => l.id === 'earth');
  L.splice(
    ei,
    0,
    ...[
      { b: 0.5, o: 3, a: 0.6 },
      { b: 0.4, o: 6, a: 0.4 },
      { b: 0.35, o: 10, a: 0.22 },
    ].flatMap((v, i) =>
      [1, -1].map((s) =>
        linje(`vandlinje_${i}_${s}`, 'earth', { 'line-color': KORT_SEPIA, 'line-width': v.b, 'line-opacity': v.a, 'line-offset': s * v.o }),
      ),
    ),
  );

  // Skovmønster og kystlinjer lige over vandfladen.
  const wi = L.findIndex((l) => l.id === 'water') + 1;
  L.splice(
    wi,
    0,
    {
      id: 'skov_traer',
      type: 'fill',
      minzoom: 7,
      source: KILDE,
      'source-layer': 'landuse',
      filter: ['in', ['get', 'kind'], ['literal', ['forest', 'wood']]],
      paint: { 'fill-pattern': TRAE_MOENSTER.navn, 'fill-opacity': 0.9 },
    } as LayerSpecification,
    linje('kyst_land', 'earth', { 'line-color': KORT_BLAEK, 'line-width': 1.1 }),
    linje('kyst_soe', 'water', { 'line-color': KORT_BLAEK, 'line-width': 0.8 }, ['in', ['get', 'kind_detail'], ['literal', ['lake', 'reservoir', 'pond']]]),
  );

  return { version: 8, glyphs, sources: { [KILDE]: kilde }, layers: L };
}
