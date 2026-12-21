// DAA-kortstil: Protomaps' basemaps-lag i 1700-tals-papirstil. Ren data, ingen DOM/maplibre-gl.
import { layers, namedFlavor } from '@protomaps/basemaps';
import type { Flavor } from '@protomaps/basemaps';
import type { LayerSpecification, StyleSpecification, VectorSourceSpecification } from '@maplibre/maplibre-gl-style-spec';
import { KORT_BLAEK, KORT_FARVER, KORT_SEPIA, KORT_SKRIFTER, PAPIR } from './farver';
import { TRAE_MOENSTRE } from './moenster';
import { kirkerOgHerregaarde } from './navnelag';

const KILDE = 'protomaps';

// Moderne støj, der ikke hører hjemme på et kort i 1700-tals-stil.
const FJERN =
  /^(pois|address_label|roads_oneway|roads_shields|landuse_(hospital|school|industrial|zoo|aerodrome|runway|pier|pedestrian)|roads_(runway|taxiway|pier|tunnels_.*|labels_minor|labels_major|bridges_(other|minor|link).*))$/;

const linje = (id: string, kildelag: string, paint: Record<string, unknown>, filter?: unknown[]) =>
  ({ id, type: 'line', source: KILDE, 'source-layer': kildelag, ...(filter ? { filter } : {}), paint }) as LayerSpecification;

const TILLADTE = new Set<string>(Object.values(KORT_SKRIFTER).flat());

// Vejbredder i px pr. zoom (broer bruger samme klasse). Smalle streger, også på gadeniveau.
const bredde = (...stop: number[]) => ['interpolate', ['exponential', 1.6], ['zoom'], ...stop];
const VEJBREDDE: Record<string, number | unknown[]> = {
  roads_highway: bredde(3, 0, 6, 0.9, 12, 1.4, 15, 2.2, 18, 3.5),
  roads_major: bredde(6, 0, 12, 1.1, 15, 1.8, 18, 2.8),
  roads_minor: bredde(11, 0, 12.5, 0.4, 15, 0.9, 18, 1.6),
  roads_link: bredde(13, 0, 13.5, 0.5, 18, 1.4),
  roads_other: 0.6,
  roads_minor_service: 0.6,
  roads_rail: bredde(3, 0, 6, 0.15, 18, 2),
};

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
    return { ...l, ...(l.id === 'places_subplace' ? { minzoom: 13 } : {}), layout, paint: { ...l.paint, ...(/^water_/.test(l.id) ? { 'text-color': KORT_SEPIA } : {}) } } as LayerSpecification;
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

  // Veje som tynde streger, som på gamle kort: kantlinjerne (casing) gør dem til brede bånd tæt på, så de
  // fjernes, og bredden lægges fast pr. vejklasse (PE 2/12 efter preview: »brede beige bånd« på gadeniveau).
  L = L.filter((l) => !/^roads_.*casing/.test(l.id));
  L = L.map((l) => {
    const bredde = VEJBREDDE[l.id.replace(/^roads_bridges_/, 'roads_')];
    if (!bredde || l.type !== 'line') return l;
    const smaavej = l.id === 'roads_other' || l.id === 'roads_minor_service';
    // roads_other rummer også fortove og cykelstier; kun markveje, stier og ridestier hører til et gammelt kort.
    const markvej = l.id === 'roads_other' && 'filter' in l ? { filter: ['all', l.filter, ['in', 'kind_detail', 'track', 'path', 'bridleway']], minzoom: 14 } : {};
    return {
      ...l,
      ...(smaavej ? { minzoom: 13 } : {}),
      ...markvej,
      paint: {
        ...l.paint,
        'line-width': bredde,
        ...(smaavej ? { 'line-color': KORT_BLAEK } : {}),
        ...(l.id === 'roads_other' ? { 'line-dasharray': [3, 2] } : {}),
      },
    } as LayerSpecification;
  });

  L = L.flatMap((l): LayerSpecification[] => {
    if (l.id !== 'buildings' || l.type !== 'fill') return [l];
    return [
      { ...l, minzoom: 14, paint: { ...l.paint, 'fill-color': '#e3d7bd' } },
      {
        id: 'bygning_omrids',
        type: 'line',
        source: KILDE,
        'source-layer': 'buildings',
        filter: l.filter,
        minzoom: 14,
        paint: {
          'line-color': KORT_BLAEK,
          'line-width': 0.6,
          'line-opacity': ['interpolate', ['linear'], ['zoom'], 14, 0.3, 15, 0.8],
        },
      },
    ];
  });
  // Under bynavnene: det øverste symbollag vinder ved sammenstød, og landsbyens navn skal stå før kirkens.
  L.splice(L.findIndex((l) => l.id === 'places_subplace'), 0,
    kirkerOgHerregaarde({ kilde: KILDE, skrift: KORT_SKRIFTER.kursiv, farve: KORT_SEPIA, glorie: PAPIR, minzoom: 13 }));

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
  const [basis, ...zoomtrin] = TRAE_MOENSTRE;
  const wi = L.findIndex((l) => l.id === 'water') + 1;
  L.splice(
    wi,
    0,
    {
      id: 'skov_traer',
      type: 'fill',
      minzoom: 8,
      source: KILDE,
      'source-layer': 'landuse',
      filter: ['in', ['get', 'kind'], ['literal', ['forest', 'wood']]],
      paint: {
        'fill-pattern': ['step', ['zoom'], basis.navn, ...zoomtrin.flatMap(({ zoom, navn }) => [zoom, navn])],
        'fill-opacity': 0.9,
      },
    } as LayerSpecification,
    linje('kyst_land', 'earth', { 'line-color': KORT_BLAEK, 'line-width': 1.1 }),
    linje('kyst_soe', 'water', { 'line-color': KORT_BLAEK, 'line-width': 0.8 }, ['in', ['get', 'kind_detail'], ['literal', ['lake', 'reservoir', 'pond']]]),
  );

  return { version: 8, glyphs, sources: { [KILDE]: kilde }, layers: L };
}
