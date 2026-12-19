import type { CircleLayerSpecification } from '@maplibre/maplibre-gl-style-spec';

/** Lag- og kilde-id for den bløde skygge under usikre kortpunkter (#627). */
export const SKYGGE_ID = 'kort-skygger';

// Værdierne er projektejerens fra afprøvning med skydere på preview 18.–19/12 (#627). Skyderne ligger i git-historikken
// (web/src/components/SloerProeve.tsx) og kan hentes frem igen med en revert; brugerindstillinger: #733.

/** Slørets radius i skærmpixel ved zoom 13 og 17; imellem vokser det jævnt, udenfor holder det sig. Seglet er 26 px. */
export const SKYGGE_PX_Z13 = 80;
export const SKYGGE_PX_Z17 = 120;

/** Klynger dannes til og med denne zoom (før 14, så 12; PE 18/12: 11). */
export const KLYNGE_MAX_ZOOM = 11;

/** Segl tættere end dette på skærmen lægges i klynge (seglet er 26 px; før 50). */
export const KLYNGE_RADIUS_PX = 30;

/**
 * Sløret vises fra denne zoom (PE 19/12: 10). Det er ét trin før klyngerne opløses, så ved zoom 10–11 kan et svagt slør
 * stå under en klynge; projektejeren har valgt det efter øjemål.
 */
export const SKYGGE_MIN_ZOOM = 10;

/**
 * Blødt slør under punkter, der er usikre eller er et område (#627). Størrelsen følger skærmen, ikke landskabet:
 * sløret siger »her er vi usikre«, ikke hvor bredt. Ren JSON, så mobilens WebView kan få laget indlejret som tekst.
 */
export function skyggeLag(farve: string): CircleLayerSpecification {
  return {
    id: SKYGGE_ID,
    type: 'circle',
    source: SKYGGE_ID,
    minzoom: SKYGGE_MIN_ZOOM,
    paint: {
      'circle-color': farve,
      'circle-radius': ['interpolate', ['linear'], ['zoom'], 13, SKYGGE_PX_Z13, 17, SKYGGE_PX_Z17],
      'circle-blur': 0.8,
      'circle-opacity': 0.25,
    },
  };
}
