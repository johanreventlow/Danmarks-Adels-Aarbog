import { layers, namedFlavor } from '@protomaps/basemaps';
import type { LayerSpecification, StyleSpecification, SymbolLayerSpecification } from '@maplibre/maplibre-gl-style-spec';
import { KORT_SKRIFTER, REDAKTOER_FARVER } from './farver';
import { kirkerOgHerregaarde } from './navnelag';
import { daaKortStil, type KortStilValg } from './stil';

const KILDE = 'protomaps';

function skalerTekststoerrelse(udtryk: unknown, faktor: number): unknown {
  if (typeof udtryk === 'number') return udtryk * faktor;
  if (Array.isArray(udtryk)) {
    // Behold zoomkurven yderst og skalér kun dens udgangsværdier.
    if (udtryk[0] === 'interpolate' || udtryk[0] === 'step') {
      return udtryk.map((del, i) =>
        i >= (udtryk[0] === 'interpolate' ? 4 : 2) && i % 2 === 0
          ? skalerTekststoerrelse(del, faktor)
          : del,
      );
    }
    return ['*', udtryk, faktor];
  }
  return udtryk;
}

export function standardKortStil({ kilde, glyphs }: KortStilValg): StyleSpecification {
  if (!kilde) return daaKortStil({ kilde, glyphs });

  const farver = REDAKTOER_FARVER;
  const grundlag = layers(KILDE, { ...namedFlavor('light'), ...farver }, { lang: 'da' });
  // Under bynavnene: det øverste symbollag vinder ved sammenstød, og landsbyens navn skal stå før kirkens.
  grundlag.splice(grundlag.findIndex((lag) => lag.id === 'places_subplace'), 0, kirkerOgHerregaarde({
    kilde: KILDE, skrift: KORT_SKRIFTER.normal, farve: farver.tekst, glorie: farver.glorie, minzoom: 13,
  }));

  const kortlag = grundlag.flatMap((lag): LayerSpecification[] => {
    if (lag.type === 'fill' && lag.id === 'buildings') {
      return [
        { ...lag, paint: { ...lag.paint, 'fill-opacity': 0.85 } },
        {
          id: 'bygning_omrids',
          type: 'line',
          source: KILDE,
          'source-layer': 'buildings',
          filter: lag.filter,
          // Først ved enkeltbygninger: sammenlagte bygningsflader ved lavere zoom bliver ellers grå »mos« over byerne.
          minzoom: 14,
          paint: { 'line-color': farver.bygningsomrids, 'line-width': 0.7 },
        },
      ];
    }
    if (lag.type === 'line' && /^roads_.*_casing(?:_|$)/.test(lag.id)) {
      return [{ ...lag, paint: { ...lag.paint, 'line-color': farver.vejkant } }];
    }
    if (lag.type !== 'symbol') return [lag];

    // Fjern også skriftoverstyringer i format-udtryk, så de arver lagets DAA-skrift.
    const layout = JSON.parse(JSON.stringify(lag.layout ?? {}), (key, value) =>
      key === 'icon-image' || key === 'text-font' ? undefined : value,
    ) as NonNullable<SymbolLayerSpecification['layout']>;
    const tekststoerrelse = layout['text-size'];
    if (tekststoerrelse !== undefined) {
      layout['text-size'] = skalerTekststoerrelse(tekststoerrelse, 1.2) as typeof tekststoerrelse;
    }
    return [{
      ...lag,
      ...(lag.id === 'places_subplace' ? { minzoom: 12 } : {}),
      layout: { ...layout, 'text-font': [...KORT_SKRIFTER.normal] },
      paint: { ...lag.paint, 'text-color': farver.tekst, 'text-halo-color': farver.glorie, 'text-halo-width': 1.5 },
    }];
  });

  return { version: 8, glyphs, sources: { [KILDE]: kilde }, layers: kortlag };
}
