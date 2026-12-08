// Kortvalg til maplibregl.Map: DAA-stilen (papir + Protomaps-fliser), interaktivitet og kildeangivelse.
// Ren funktion uden DOM, så den kan testes uden maplibre-gl.
import { daaKortStil, protomapsKilde, standardKortStil } from '@daa/map-style';
import type { StyleSpecification } from 'maplibre-gl';

export function kortValg(
  mode: 'mini' | 'explorer',
  noegle: string | undefined,
  origin: string,
  stil: 'daa' | 'standard' = 'daa',
): { style: StyleSpecification; interactive: boolean; attributionControl: { compact: boolean } } {
  const kortStil = stil === 'standard' ? standardKortStil : daaKortStil;
  return {
    style: kortStil({
      kilde: protomapsKilde(noegle),
      glyphs: origin + '/kortfiler/glyphs-v1/{fontstack}/{range}.pbf',
    }),
    interactive: mode === 'explorer',
    // Store kort: kildeangivelsen skal blive synlig (compact klapper sammen ved første træk).
    attributionControl: { compact: mode === 'mini' },
  };
}
