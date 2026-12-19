// Effektiv koordinat for et sted (kort spor 2): stedets eget punkt, ellers forælderens EGET punkt
// (præcis ét led op, aldrig bedsteforælderen) mærket lånt. Land og region giver aldrig et punkt
// og låner aldrig — heller ikke hvis de skulle have koordinater.
import { erOmraade, REDAKTOER_RADIUS_M, skyggeRadiusM } from './skygge';
import type { RawPlace } from './types';

export type EffektivKoordinat = {
  lat: number;
  lon: number;
  navn: string; // det oprindelige steds navn (ikke långiverens)
  type: string | null; // det oprindelige steds type
  omtrentlig: boolean; // hult segl: koord_sikkerhed = 'omtrentlig', lånt, eller et område (bydel/by/sogn/herred/amt), hvor det præcise sted er ukendt (PE 17/12)
  laantFra: string | null; // långiverens navn; null når punktet er stedets eget
  skyggeM: number | null; // skyggeradius i meter (#627): områder altid; ellers kun lånte og omtrentlige uden QID
};

const UDEN_PUNKT = new Set(['land', 'region']);

const harPunkt = (p: RawPlace): p is RawPlace & { lat: number; lon: number } => p.lat != null && p.lon != null;

export function effektivKoordinat(placeId: string, steder: Map<string, RawPlace>): EffektivKoordinat | null {
  const sted = steder.get(String(placeId));
  if (!sted) return null;
  const type = sted.type ?? null;
  if (type && UDEN_PUNKT.has(type)) return null;

  if (harPunkt(sted)) {
    return {
      lat: sted.lat,
      lon: sted.lon,
      navn: sted.navn ?? '',
      type,
      omtrentlig: sted.koord_sikkerhed === 'omtrentlig' || erOmraade(type),
      laantFra: null,
      skyggeM: erOmraade(type) ? skyggeRadiusM(type)
        : sted.koord_sikkerhed !== 'omtrentlig' || sted.wikidata_qid ? null
        : sted.koord_kilde === 'redaktoer' ? REDAKTOER_RADIUS_M : skyggeRadiusM(type),
    };
  }

  if (sted.parent_id == null) return null;
  const foraelder = steder.get(String(sted.parent_id));
  if (!foraelder || foraelder === sted) return null;
  if (foraelder.type && UDEN_PUNKT.has(foraelder.type)) return null;
  if (!harPunkt(foraelder)) return null; // ét led: forælderens eget punkt, ikke bedsteforælderens
  return {
    lat: foraelder.lat,
    lon: foraelder.lon,
    navn: sted.navn ?? '',
    type,
    omtrentlig: true,
    laantFra: foraelder.navn ?? '',
    skyggeM: skyggeRadiusM(foraelder.type),
  };
}
