// Registrerer skovens træmønster som kortbillede, første gang stilen beder om det (styleimagemissing).
import { TRAE_MOENSTER } from '@daa/map-style';
import type maplibregl from 'maplibre-gl';

type KortMedBilleder = Pick<maplibregl.Map, 'on' | 'off' | 'hasImage' | 'addImage'>;

export function registrerTraeMoenster(map: KortMedBilleder): () => void {
  let img: HTMLImageElement | null = null;
  let annulleret = false;

  const paaManglende = (e: { id: string }) => {
    if (e.id !== TRAE_MOENSTER.navn || img || map.hasImage(TRAE_MOENSTER.navn)) return;
    const billede = new Image();
    img = billede;
    billede.onload = () => {
      if (annulleret) return;
      img = null;
      if (!map.hasImage(TRAE_MOENSTER.navn)) {
        map.addImage(TRAE_MOENSTER.navn, billede, { pixelRatio: TRAE_MOENSTER.pixelRatio });
      }
    };
    billede.onerror = () => { img = null; };
    billede.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(TRAE_MOENSTER.svg);
  };

  map.on('styleimagemissing', paaManglende);
  return () => {
    annulleret = true;
    map.off('styleimagemissing', paaManglende);
    if (img) { img.onload = null; img.onerror = null; img = null; }
  };
}
