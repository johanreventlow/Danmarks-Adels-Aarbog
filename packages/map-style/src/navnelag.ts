import { layers, namedFlavor } from '@protomaps/basemaps';
import type { SymbolLayerSpecification } from '@maplibre/maplibre-gl-style-spec';

// Genbrug Protomaps' danske navneudtryk, inklusive fallback for alternative navne.
const pois = layers('protomaps', namedFlavor('light'), { lang: 'da' })
  .find((lag) => lag.id === 'pois' && lag.type === 'symbol');
const navneudtryk = pois?.type === 'symbol' ? pois.layout?.['text-field'] : undefined;
// Fjern fontvalg i format-sektionerne, så de arver lagets DAA-skrift.
const tekstfelt = JSON.parse(JSON.stringify(navneudtryk ?? ['coalesce', ['get', 'name:da'], ['get', 'name']]),
  (key, value) => key === 'text-font' ? undefined : value,
) as NonNullable<SymbolLayerSpecification['layout']>['text-field'];

export function kirkerOgHerregaarde({ kilde, skrift, farve, glorie, minzoom }: {
  kilde: string;
  skrift: readonly string[];
  farve: string;
  glorie: string;
  minzoom: number;
}): SymbolLayerSpecification {
  return {
    id: 'kirker_og_herregaarde',
    type: 'symbol',
    source: kilde,
    'source-layer': 'pois',
    minzoom,
    // Flisernes egen min_zoom pr. navn følges, så små kirker ikke fylder kortet ved zoom 13.
    filter: ['all',
      ['in', ['get', 'kind'], ['literal', ['place_of_worship', 'castle', 'manor', 'ruins']]],
      ['>=', ['zoom'], ['coalesce', ['get', 'min_zoom'], 0]],
    ],
    layout: {
      'text-field': tekstfelt,
      'text-font': [...skrift],
      'text-size': ['interpolate', ['linear'], ['zoom'], 13, 11, 18, 16],
    },
    paint: { 'text-color': farve, 'text-halo-color': glorie, 'text-halo-width': 1.5 },
  };
}
