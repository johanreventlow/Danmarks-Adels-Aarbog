// Registrerer hvert træmønster første gang stilen beder om det (styleimagemissing).
import { TRAE_MOENSTRE } from '@daa/map-style';
import type maplibregl from 'maplibre-gl';

type KortMedBilleder = Pick<maplibregl.Map, 'on' | 'off' | 'hasImage' | 'addImage'>;

export function registrerTraeMoenster(map: KortMedBilleder): () => void {
  const indlaeses = new Map<string, HTMLImageElement>();
  let annulleret = false;

  const paaManglende = (e: { id: string }) => {
    const moenster = TRAE_MOENSTRE.find(({ navn }) => navn === e.id);
    if (!moenster || indlaeses.has(e.id) || map.hasImage(e.id)) return;
    const { navn, svg, pixelRatio } = moenster;
    const billede = new Image();
    indlaeses.set(navn, billede);
    billede.onload = () => {
      if (annulleret) return;
      indlaeses.delete(navn);
      if (!map.hasImage(navn)) {
        map.addImage(navn, billede, { pixelRatio });
      }
    };
    billede.onerror = () => { indlaeses.delete(navn); };
    billede.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  };

  map.on('styleimagemissing', paaManglende);
  return () => {
    annulleret = true;
    map.off('styleimagemissing', paaManglende);
    for (const billede of indlaeses.values()) {
      billede.onload = null;
      billede.onerror = null;
    }
    indlaeses.clear();
  };
}
