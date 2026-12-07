export type StedHit = { navn: string; type: string; omraade: string; lat: number; lon: number };

export class StedsoegFejl extends Error {}

type NominatimHit = { name?: string; display_name: string; category: string; type: string; lat: string; lon: string };

const ETIKETTER: Record<string, string> = {
  'historic/manor': 'herregård',
  'building/manor': 'herregård',
  'amenity/place_of_worship': 'kirke',
  'building/church': 'kirke',
  'place/village': 'landsby',
  'place/hamlet': 'landsby',
  'place/town': 'by',
  'place/city': 'by',
  'place/farm': 'gård',
  'place/isolated_dwelling': 'gård',
};

export function typeEtiket(category: string, type: string): string {
  return ETIKETTER[`${category}/${type}`] ?? type;
}

let sidsteKald = -Infinity;
let koe = Promise.resolve();

export async function soegSted(q: string, {
  naer,
  fetchFn = fetch,
  nu = Date.now,
  vent = (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
}: {
  naer?: [number, number];
  fetchFn?: typeof fetch;
  nu?: () => number;
  vent?: (ms: number) => Promise<void>;
} = {}): Promise<StedHit[]> {
  const tekst = q.trim();
  if (!tekst) return [];

  const url = new URL('https://nominatim.openstreetmap.org/search');
  url.search = new URLSearchParams({
    q: tekst, format: 'jsonv2', countrycodes: 'dk,de,se', limit: '8', 'accept-language': 'da',
  }).toString();
  if (naer) {
    const [lon, lat] = naer;
    url.searchParams.set('viewbox', [lon - 1, lat + 1, lon + 1, lat - 1].join(','));
  }

  const kald = koe.then(async () => {
    const tid = nu();
    const pause = sidsteKald + 1000 - tid;
    if (pause > 0) await vent(pause);
    sidsteKald = pause > 0 ? nu() : tid;

    try {
      const svar = await fetchFn(url);
      if (!svar.ok) throw new Error(String(svar.status));
      const data: NominatimHit[] = await svar.json();
      return data.flatMap((hit) => {
        const lat = Number.parseFloat(hit.lat);
        const lon = Number.parseFloat(hit.lon);
        if (!Number.isFinite(lat) || Math.abs(lat) > 90 || !Number.isFinite(lon) || Math.abs(lon) > 180) return [];
        const [foerste, ...resten] = hit.display_name.split(',').map((led) => led.trim());
        return [{ navn: hit.name?.trim() || foerste, type: typeEtiket(hit.category, hit.type), omraade: resten.join(', '), lat, lon }];
      });
    } catch {
      throw new StedsoegFejl('Søgningen svarer ikke lige nu. Prøv igen om lidt.');
    }
  });
  // En fejl i ét opslag må ikke blokere den næste søgning.
  koe = kald.then(() => {}, () => {});
  return kald;
}
