export type MediaTier = 'thumb' | 'medium' | 'large';

export function hexEncode(bytes: Uint8Array): string {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('');
}

// Kildeformater, der kan bære gennemsigtighed (alfakanal). JPEG kan ikke, så et våbenskjold i PNG
// mistede sin gennemsigtige baggrund ved genkodningen. Billeder fra disse formater genkodes til
// WebP (har alfakanal og er stadig komprimeret); alt andet (fotos, HEIC) forbliver JPEG.
const GENNEMSIGTIG_KILDE_MIME = new Set(['image/png', 'image/webp', 'image/gif']);
const GENNEMSIGTIG_KILDE_ENDELSE = /\.(png|webp|gif)$/i;

export type MaalMime = 'image/jpeg' | 'image/webp';

// Vælger genkodningsformatet ud fra kildens mime-type, med filnavnets endelse som reserve (en
// billedvælger angiver ikke altid mime-typen).
export function maalMime(kildeMime: string | null | undefined, filnavn?: string | null): MaalMime {
  const mime = (kildeMime ?? '').toLowerCase();
  if (GENNEMSIGTIG_KILDE_MIME.has(mime)) return 'image/webp';
  if (!mime && filnavn && GENNEMSIGTIG_KILDE_ENDELSE.test(filnavn)) return 'image/webp';
  return 'image/jpeg';
}

// Filendelse til lagerstien ud fra den mime-type, billedet faktisk blev kodet som.
export function filendelse(mime: string): 'jpg' | 'webp' | 'png' {
  if (mime === 'image/webp') return 'webp';
  if (mime === 'image/png') return 'png';
  return 'jpg';
}

export function buildShaStoragePaths(sha: string, endelse: string = 'jpg'): Record<MediaTier, string> {
  const base = `redaktor/${sha.slice(0, 2)}/${sha}`;
  return {
    thumb: `${base}-thumb.${endelse}`,
    medium: `${base}-medium.${endelse}`,
    large: `${base}-large.${endelse}`,
  };
}
