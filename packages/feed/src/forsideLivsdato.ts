// Forsidens livsdato-krav (krav 2 og 3 i forside.ts, spec 2026-11-24-forside-minimumskrav-design.md) i en fil uden
// værdi-importer fra @daa/*: forside-filens Vercel-funktion bruger præcis de samme regler til at springe personer over,
// der aldrig kan komme på forsiden (#607 pkt 1c), og Edge-bundtet kan ikke slå workspace-pakkerne op
// (web/src/data/forside/__tests__/edgeImporter.test.ts). forside.ts re-eksporterer alt herfra.
import { LEVENDE_ALDERSGRAENSE } from './levende';
import type { Model } from './types';

export const FORSIDE_MIN_ALDER = 15;
export const FORSIDE_MIN_AAR_DOED = 25;

export type LivsdatoPerson = Pick<Model['persons'][number], 'born' | 'died' | 'foedtSpaend' | 'doedSpaend' | 'doedTekst'>;

// Bogens »† ung«/»† lille«/»spæd« betyder død som barn. Ukendt alder udelukker ikke (mange ældre mangler fødselsår).
const DOED_SOM_BARN = /(^|[^\p{L}])(ung|lille|spæd)([^\p{L}]|$)/iu;

export function blevVoksen(p: LivsdatoPerson): boolean {
  if (p.doedTekst && DOED_SOM_BARN.test(p.doedTekst)) return false;
  // Spændene: web opløser »† s.d.«/»† s.å.« mod fødslen i doedSpaend, mens died forbliver null. Øvre dødsår mod nedre
  // fødselsår, så en usikker dato tæller i hele sin bredde (»† 1706/1720« for en født 1700 er voksen).
  const doed = p.doedSpaend?.[1] ?? p.died;
  const foedt = p.foedtSpaend?.[0] ?? p.born;
  if (foedt != null && doed != null) return doed - foedt >= FORSIDE_MIN_ALDER;
  return true;
}

// Død for mindst 25 år siden. Et dødsspænd (»† 1999/2003«) tæller med sit øvre år. Uden dødsår kræves fødsel så
// længe siden, at personen også var død for 25 år siden (levende-grænsen + 25).
export function doedForLaengeSiden(p: LivsdatoPerson, dagsAar: number): boolean {
  const doedsaar = p.doedSpaend?.[1] ?? p.died;
  if (doedsaar != null) return dagsAar - doedsaar >= FORSIDE_MIN_AAR_DOED;
  return p.born != null && dagsAar - p.born >= LEVENDE_ALDERSGRAENSE + FORSIDE_MIN_AAR_DOED;
}

// Krav 2 og 3 tilsammen: kan personen ud fra sine livsdatoer nogensinde komme på forsiden i `dagsAar`? Begge krav kan
// kun blive opfyldt af flere med tiden (doedForLaengeSiden vokser med dagsAar), så et senere år giver en overmængde.
export function forsideLivsdatoOk(p: LivsdatoPerson, dagsAar: number): boolean {
  return blevVoksen(p) && doedForLaengeSiden(p, dagsAar);
}
