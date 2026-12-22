// Kortvalg til maplibregl.Map: DAA-stilen (papir + Protomaps-fliser), interaktivitet og kildeangivelse.
// Ren funktion uden DOM, så den kan testes uden maplibre-gl.
import { daaKortStil, protomapsKilde, standardKortStil } from '@daa/map-style';
import type { StyleSpecification } from 'maplibre-gl';

// Kortets knapper på dansk (#820, lav 14); uden dem læser en skærmlæser »Zoom in« og »Map« op.
const KORT_TEKSTER: Record<string, string> = {
  'Map.Title': 'Kort', 'NavigationControl.ZoomIn': 'Zoom ind', 'NavigationControl.ZoomOut': 'Zoom ud',
  'FullscreenControl.Enter': 'Vis i fuld skærm', 'FullscreenControl.Exit': 'Luk fuld skærm',
  'AttributionControl.ToggleAttribution': 'Vis eller skjul kildeangivelse', 'AttributionControl.MapFeedback': 'Giv besked om fejl på kortet',
  'Popup.Close': 'Luk',
};

export function kortValg(
  mode: 'mini' | 'explorer',
  noegle: string | undefined,
  origin: string,
  stil: 'daa' | 'standard' = 'daa',
): { style: StyleSpecification; interactive: boolean; attributionControl: { compact: boolean }; locale: Record<string, string> } {
  const kortStil = stil === 'standard' ? standardKortStil : daaKortStil;
  return {
    style: kortStil({
      kilde: protomapsKilde(noegle),
      glyphs: origin + '/kortfiler/glyphs-v1/{fontstack}/{range}.pbf',
    }),
    locale: KORT_TEKSTER,
    interactive: mode === 'explorer',
    // Store kort: kildeangivelsen skal blive synlig (compact klapper sammen ved første træk).
    attributionControl: { compact: mode === 'mini' },
  };
}
