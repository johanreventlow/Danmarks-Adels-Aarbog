import type { KortStedEgenskaber } from '@daa/core';

type Bbox = [number, number, number, number];
/** Det rolige overblik over alle slægter: tal pr. landsdel langt ude, derefter få store klynger (kun godser, når kunGodser). */
export type KortOverblik = { kunGodser: boolean; landsdele: { id: string; navn: string; lat: number; lon: number; antal: number }[] };
/** Kortets våben (højst fire): plads n svarer til stedernes flag v<n>. uri null = slægten har intet billede, og bogstavet står i stedet. */
export type KortVaaben = { navn: string; uri: string | null };
export const MAKS_VAABEN = 4;
type Placering = { lat: number; lon: number; noejagtighedM: number | null };

export type TilKort =
  | { t: 'steder'; v: number; visTal: boolean; forklaring: boolean;
    skygger: { lat: number; lon: number }[]; skyggeForklaring: boolean; overblik: KortOverblik | null;
    steder: (KortStedEgenskaber & { lat: number; lon: number } & Partial<Record<`v${number}`, boolean>>)[] }
  | { t: 'vaaben'; vaaben: KortVaaben[] }
  | { t: 'valgt'; noegle: string | null }
  | { t: 'placering'; her: Placering | null }
  | { t: 'padding'; bund: number }
  | { t: 'flyvTil'; lat: number; lon: number; zoom?: number }
  | { t: 'visUdsnit'; bbox: Bbox; bund?: number; minZoom?: number }
  | { t: 'gendan'; center: [number, number]; zoom: number };

export type FraKort =
  | { t: 'klar' }
  | { t: 'stedTryk'; noegle: string }
  | { t: 'klyngeTryk'; noegler: string[] }
  | { t: 'landsdelTryk'; id: string }
  | { t: 'udsnit'; bbox: Bbox; center: [number, number]; zoom: number; bruger: boolean };

export const DANMARK_BBOX: Bbox = [8, 54.5, 15.2, 57.8];
export const KLYNGE_LOFT_ZOOM = 15;

function erTalraekke(v: unknown, laengde: 2): v is [number, number];
function erTalraekke(v: unknown, laengde: 4): v is Bbox;
function erTalraekke(v: unknown, laengde: number): boolean {
  return Array.isArray(v) && v.length === laengde && v.every(Number.isFinite);
}

export function laesFraKort(data: string): FraKort | null {
  let ra: unknown;
  try {
    ra = JSON.parse(data);
  } catch {
    return null;
  }
  if (!ra || typeof ra !== 'object' || Array.isArray(ra)) return null;

  const { t, id, noegle, noegler, bbox, center, zoom, bruger } = ra as Record<string, unknown>;
  switch (t) {
    case 'klar':
      return { t };
    case 'stedTryk':
      return typeof noegle === 'string' ? { t, noegle } : null;
    case 'klyngeTryk':
      return Array.isArray(noegler) && noegler.every((n) => typeof n === 'string') ? { t, noegler } : null;
    case 'landsdelTryk':
      return typeof id === 'string' ? { t, id } : null;
    case 'udsnit':
      return erTalraekke(bbox, 4) && erTalraekke(center, 2) && typeof zoom === 'number' && Number.isFinite(zoom)
        && typeof bruger === 'boolean'
        ? { t, bbox, center, zoom, bruger }
        : null;
    default:
      return null;
  }
}

export function kodTilKort(besked: TilKort): string {
  return JSON.stringify(besked);
}
