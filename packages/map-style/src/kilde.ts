import type { VectorSourceSpecification } from '@maplibre/maplibre-gl-style-spec';

/** Protomaps' vektorfliser. `null` uden nøgle, så kortet kan falde tilbage til en tom papirflade. */
export function protomapsKilde(noegle: string | undefined | null): VectorSourceSpecification | null {
  const n = noegle?.trim();
  if (!n) return null;
  return {
    type: 'vector',
    url: 'https://api.protomaps.com/tiles/v4.json?key=' + encodeURIComponent(n),
    attribution: '<a href="https://protomaps.com">Protomaps</a> © <a href="https://openstreetmap.org/copyright">OpenStreetMap</a>',
  };
}
