import type { CircleLayerSpecification } from '@maplibre/maplibre-gl-style-spec';

/** Lag- og kilde-id for den bløde skygge under usikre kortpunkter (#627). */
export const SKYGGE_ID = 'kort-skygger';

/** Skyggens radius i skærmpixel: et slør knap tre gange så bredt som seglet (26 px); 30 før PE 17/12. */
export const SKYGGE_PX = 36;

/** Klynger dannes til og med denne zoom (projektejeren 17/12: før 14, kvartersniveau; 11, 8, 10 og 11 prøvet, nu 12). */
export const KLYNGE_MAX_ZOOM = 12;

/** Segl tættere end dette på skærmen lægges i klynge (seglet er 26 px; før 50, så 35, PE 17/12: færre, mindre klynger). */
export const KLYNGE_RADIUS_PX = 30;

/** Sløret vises først, hvor klyngerne er opløst, så det aldrig står alene tilbage under en klynge. */
export const SKYGGE_MIN_ZOOM = KLYNGE_MAX_ZOOM + 1;

/**
 * Blødt slør under punkter, der er usikre eller er et område (#627). Fast størrelse på skærmen ved alle zoomniveauer
 * (projektejeren 17/12): sløret siger »her er vi usikre«, ikke hvor bredt; en størrelse i meter forsvandt tæt på og
 * langt ude og lovede en præcision, typegættet ikke har. Fuldt blødt (blur 1), så kanten flyder ud.
 * Ren JSON, så mobilens WebView kan få laget indlejret som tekst.
 */
export function skyggeLag(farve: string): CircleLayerSpecification {
  return {
    id: SKYGGE_ID,
    type: 'circle',
    source: SKYGGE_ID,
    minzoom: SKYGGE_MIN_ZOOM,
    paint: {
      'circle-color': farve,
      'circle-radius': SKYGGE_PX,
      'circle-blur': 1,
      'circle-opacity': 0.45,
    },
  };
}
