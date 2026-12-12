// Registrerer kortets segl og minitegn som MapLibre-billeder (kort spor 4). SVG-erne er tegnet i dobbelt
// opløsning (width/height = 2 × CSS-størrelsen), derfor pixelRatio: 2 — ellers vises de i forkert størrelse.
import type maplibregl from 'maplibre-gl';
import { KORT_LAG } from '@daa/core';
import {
  SEGL_ARTER, SEGL_VARIANTER, minitegnId, minitegnSvg, seglId, seglSvg, svgDataUrl,
} from '@daa/map-style/tegn';

function indlaes(svg: string): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.onload = () => resolve(img);
    img.onerror = () => reject(new Error('Kortbillede kunne ikke indlæses'));
    img.src = svgDataUrl(svg);
  });
}

export async function registrerSeglBilleder(map: maplibregl.Map): Promise<void> {
  const billeder: { id: string; svg: string }[] = [];
  for (const art of SEGL_ARTER) {
    for (const variant of SEGL_VARIANTER) billeder.push({ id: seglId(art, variant), svg: seglSvg(art, variant) });
  }
  for (const lag of KORT_LAG) billeder.push({ id: minitegnId(lag), svg: minitegnSvg(lag) });
  await Promise.all(billeder.filter((b) => !map.hasImage(b.id)).map(async (b) => {
    const img = await indlaes(b.svg);
    if (!map.hasImage(b.id)) map.addImage(b.id, img, { pixelRatio: 2 });
  }));
}
