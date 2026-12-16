import type { CircleLayerSpecification } from '@maplibre/maplibre-gl-style-spec';

/** Lag- og kilde-id for den bløde skygge under usikre kortpunkter (#627). */
export const SKYGGE_ID = 'kort-skygger';

/**
 * Blød skygge (cirkel i meter via r22 pr. feature) under punkter, hvis placering er usikker.
 * Ren JSON, så mobilens WebView kan få laget indlejret som tekst.
 */
export function skyggeLag(farve: string): CircleLayerSpecification {
  return {
    id: SKYGGE_ID,
    type: 'circle',
    source: SKYGGE_ID,
    minzoom: 8,
    paint: {
      'circle-color': farve,
      'circle-radius': ['interpolate', ['exponential', 2], ['zoom'], 0, 0, 22, ['get', 'r22']],
      'circle-blur': 0.5,
      'circle-opacity': ['interpolate', ['linear'], ['zoom'], 12, 0.25, 15, 0],
    },
  };
}
