import type { GeoPoint } from './types';

export function stedEtiket(p: Pick<GeoPoint, 'navn' | 'detalje'>): string {
  return p.detalje?.trim() ? `${p.navn} (${p.detalje})` : p.navn;
}
