import { layers, namedFlavor } from '@protomaps/basemaps';
import type { StyleSpecification } from '@maplibre/maplibre-gl-style-spec';
import { KORT_SKRIFTER } from './farver';
import { daaKortStil, type KortStilValg } from './stil';

export function standardKortStil({ kilde, glyphs }: KortStilValg): StyleSpecification {
  if (!kilde) return daaKortStil({ kilde, glyphs });

  return {
    version: 8,
    glyphs,
    sources: { protomaps: kilde },
    layers: layers('protomaps', namedFlavor('light'), { lang: 'da' }).map((lag) => {
      if (lag.type !== 'symbol') return lag;
      // Fjern også skriftoverstyringer i format-udtryk, så de arver lagets DAA-skrift.
      const layout = JSON.parse(JSON.stringify(lag.layout ?? {}), (key, value) =>
        key === 'icon-image' || key === 'text-font' ? undefined : value,
      ) as typeof lag.layout;
      return { ...lag, layout: { ...layout, 'text-font': [...KORT_SKRIFTER.normal] } };
    }),
  };
}
