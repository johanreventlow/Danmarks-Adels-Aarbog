// PORTERET fra mobile/src/data/redaktionWrite.ts — hold i sync (web udvider med buildSuggestCall
// + planCall rolle-routing). Delt-pakke-ekstraktion er en follow-up.
// Oversætter en UI-redigering ("change") til ét RPC-kald mod skrive-laget (Task 3–6).
// Ren build-funktion (buildRpcCall) er netværksfri og unit-testes; submitChange udfører.
import { supabase } from '../supabase';
import { datoGraenserFor, godsFejlTekst, sammeSomFejlTekst, normaliserOcrDato, UDEN_NAVN, sletKraeverSletHelt, sletKraeverSletHeltTekst, sletSpaerringFejlTekst, sletSpaerringFraFejl } from '@daa/core';
import { performUpload } from './mediaUpload';
import type { ResizedVariant } from './mediaUpload';
import { MEDIA_FAKTATYPER } from './media';
import type { MediaFaktatype } from './media';
import { MEDIA_AFBILDET_OBJEKT_TYPER } from './mediaKontrakt';
import {
  GemtUdenSvarFejl, INTET_SVAR, UafklaretFejl, hentMinHandling, kraevAktuel, medFrist, medNoegle, nyHandling,
} from './handling';

// felt → fact.faktatype. koen er BEVIDST udeladt: arbejdsværdi på person, ikke et fact.
// daab/begravelse/floruit/naturalisering er del af rygraden og lå allerede i DB (loaderen
// skriver dem fra extraction — se load_daa.R:298-299), men var utilgængelige i redaktions-UI
// før denne udvidelse (dato-analyse fund #5, docs/plan-1939-produktionsklar.md Wave 3).
export const FELT_FAKTATYPE: Record<string, string> = {
  navn: 'navn', foedenavn: 'fødenavn', foedt: 'fødsel', doed: 'død', titel: 'titel', // fødenavn: #401
  daab: 'dåb', begravelse: 'begravelse', floruit: 'floruit', naturalisering: 'naturalisering',
  overhoved: 'overhoved', // præsensliste-anker: 'II linje, 1. gren' (spec 2026-07-22 §4)
  // #558: lå i prod fra importen (dekoration 131, dødsårsag 21, klosterindgang 8, tilnavn 5, adling 4 målt 1/12),
  // men blev kasseret af evidens-læsningen, fordi de manglede her.
  dekoration: 'dekoration', doedsaarsag: 'dødsårsag', klosterindgang: 'klosterindgang', tilnavn: 'tilnavn', adling: 'adling',
  slaegtsnavn: 'slægtsnavn', slaegtsnavn_personligt: 'slægtsnavn_personligt', // det første går til efterkommerne i mandslinjen
};
export const DATE_FELT = new Set(['foedt', 'doed', 'daab', 'begravelse', 'floruit', 'naturalisering']);
// #556: familiens datofakta. Konventionen i prod (476 vielser, 27 skilsmisser målt 2/12) er vaerdi_tekst NULL og datoen i
// date_raw, så værdien sendes som p_date_raw med grænser og p_vaerdi som NULL — ellers ville datoen stå to steder.
export const FAMILIE_DATO_FELT: Record<string, string> = { vielse: 'vielse', skilsmisse: 'skilsmisse' };
const faktatypeAf = (felt: string | undefined) => (felt ? FELT_FAKTATYPE[felt] ?? FAMILIE_DATO_FELT[felt] : undefined);
function familieDatoArgs(c: Change): Record<string, unknown> {
  if (!c.felt || !FAMILIE_DATO_FELT[c.felt]) return {};
  const raw = (c.vaerdi ?? '').trim();
  return raw ? { p_vaerdi: null, ...datoGraenseArgs(raw, c.felt, true) } : { p_vaerdi: null };
}
// #558: felter, hvis værdi er en tekst (fx ordenens navn), og som KAN have en dato ved siden af (hvornår ordenen blev
// givet). Teksten går i vaerdi_tekst, datoen i date_raw — modsat DATE_FELT, hvor værdien selv er datoen.
export const TEKST_DATO_FELT = new Set(['dekoration', 'doedsaarsag', 'klosterindgang', 'adling']);

// Dato-argumenter for et tekst-dato-felt (payload.dateRaw). medGraenser: opret/tilføj-kaldene tager datogrænser, så
// de afledes med samme læser som »Ret læsefejl« — ellers tæller datoen ikke med i fx »på denne dag« (#564).
function tekstDatoArgs(c: Change, medGraenser: boolean): Record<string, unknown> {
  if (!c.felt || !TEKST_DATO_FELT.has(c.felt)) return {};
  const raw = typeof c.payload?.dateRaw === 'string' ? c.payload.dateRaw.trim() : '';
  if (!raw) return {};
  return datoGraenseArgs(raw, c.felt, medGraenser);
}

// Dato-argumenter for et rent datofelt (DATE_FELT: fødsel, død, dåb …), hvor værdien selv er datoteksten. Før #564
// sendtes kun p_date_raw, så 10 redaktør-datoer i prod (målt 1/12) stod uden grænser og faldt ud af »på denne dag«.
// Ved redigering kan datoen stå i sit eget felt (payload.dateRaw): 166 importerede datopåstande i prod (målt 2/12) har en
// værdi, der er mere end datoen (»21. nov. 1943 i Tegernsee«, »Altenhof«), og værdien må ikke blive til datoteksten.
// Et tomt datofelt sender intet, så databasen beholder den gamle dato og dens grænser.
function datoFeltArgs(c: Change, medGraenser: boolean): Record<string, unknown> {
  if (!c.felt || !DATE_FELT.has(c.felt)) return {};
  if (typeof c.payload?.dateRaw === 'string') {
    const raw = c.payload.dateRaw.trim();
    return raw ? datoGraenseArgs(raw, c.felt, medGraenser) : {};
  }
  if (c.vaerdi == null) return {};
  return datoGraenseArgs(c.vaerdi, c.felt, medGraenser);
}

// Fælles: rå tekst + grænser fra samme læser som »Ret læsefejl« (normaliserOcrDato = databasens derive_date_info).
// En dato, læseren ikke forstår (fx »s.å.«, der kræver nabopostens år), får ingen grænser — hellere ingen end gætte.
// floruit-fakta får kvalifikatoren 'floruit' som ved importen: et dokumenteret aktivt spænd, ikke en levetid (invariant 5).
function datoGraenseArgs(raw: string, felt: string, medGraenser: boolean): Record<string, unknown> {
  if (!medGraenser) return { p_date_raw: raw };
  const g = datoGraenserFor(raw, felt);
  if (!g) return { p_date_raw: raw };
  return { p_date_raw: raw, p_date_min: g.min, p_date_max: g.max, p_date_qualifier: g.qualifier };
}

// De grænser, en datotekst sendes med: core's datoGraenserFor (delt med mobilen). Gen-eksporteres her, fordi
// redaktionens »Forstået som …« henter den fra skrivelaget, så det, redaktøren ser, er præcis det, der sendes.
export { datoGraenserFor };

// »Opret person« (#564): fødslens/dødens datotekst (p_foedt_raw/p_doed_raw) og, når læseren forstår den, grænserne
// (p_foedt_date_min/_max/_qualifier hhv. p_doed_…) — samme læser som datoGraenseArgs. En tom tekst sender intet.
function opretPersonDatoArgs(args: Record<string, unknown>, felt: 'foedt' | 'doed', raw: string): void {
  if (!raw) return;
  args[`p_${felt}_raw`] = raw;
  const d = normaliserOcrDato(raw);
  if (!d.understood) return;
  args[`p_${felt}_date_min`] = d.min;
  args[`p_${felt}_date_max`] = d.max;
  args[`p_${felt}_date_qualifier`] = d.qualifier;
}

// Medie-metadata (Task 3): kanoniske engelske date_qualifier-værdier (schema.sql:826, MM-07) —
// afviser alt andet i stedet for at lade en fri tekststreng ramme kolonnen ukontrolleret.
const MEDIA_DATE_QUALIFIERS = new Set(['about', 'before', 'after']);
// Faktatyper der bruger 'vaerdi' som selve den frie datotekst (samme konvention som person-
// DATE_FELT ovenfor, linje 240): p_date_raw defaulter til vaerdi, medmindre payload.dateRaw
// eksplicit overstyrer.
const MEDIA_DATE_FAKTATYPER = new Set(['hentedato', 'datering']);

type VaabenKald =
  | { art: 'saetVaaben'; ejerType: 'slaegt' | 'lineage'; ejerId: string; vaabenId?: string | null }
  | { art: 'saetVaabenmaerke'; vaabenId: string; mediaId?: string | null };

type StedKald = { subjektType: 'place' } & (
  | { art: 'opretSted'; payload: { navn: string; type: string | null; parentId: string | null } }
  | { art: 'retSted'; placeId: string; payload: { navn: string | null; type: string | null; parentId: string | null } }
  | { art: 'sammenlaegSted'; payload: { fraId: string; tilId: string; detalje: string | null; opslag: boolean } }
  | { art: 'flytFaktaSted'; payload: { factIds: string[]; tilId: string; navneform: string | null; detalje: string | null } }
  | { art: 'retNavneformDetalje'; payload: { navneformId: string; detalje: string | null } }
  | { art: 'sletSted'; placeId: string }
);

export type Change = ({
  art: 'fakta' | 'narrativ' | 'relation' | 'gods' | 'hverv'
     | 'redigerOplysning' | 'retLaesefejl' | 'sletOplysning' | 'setKonklusion' | 'setPrivat' | 'setLevende' | 'sletPerson' | 'sletPersonHelt' | 'rensNavnILog' | 'daekKildetekst' | 'kvitterPersonPurgeFil'
     | 'tilfoejOplysning' | 'opretFakta' | 'sletRelation' | 'sletMediaRelationUdenEvidens' | 'tilfoejRelation'
     | 'opretUnion' | 'tilfoejBarn' | 'setFamilieKonfidens' | 'sletFamilieLink'
     | 'setFamilieType' | 'flytBarn'
     | 'tilfoejPartner' // union-redigering (2026-08-01): tilføj en manglende part til en eksisterende union
     | 'sammeSom' | 'fjernSammeSom' // redaktionel identitets-sammenkædning (samme_som)
     | 'ikkeSammeSom' | 'fjernIkkeSammeSom' // persisteret identitets-afvisning (tværudgave §4)
     | 'publicerPersoner' // K2 selektiv publicering — rydder staged for udvalgte person-id'er (§7.20)
     | 'publicerUdgave' // K2 bulk-publicering — rydder staged for hele den valgte kilde
     | 'foraeldrePaastand' | 'vaelgForaeldre' // konkurrerende forældrefamilie-påstande (Problem 2)
     | 'markerForaeldreUkendt' // "forældre ukendt"-markering (docs/reviews/25); fjern = 'tilbagetraekFakta'
     | 'tilbagetraekFakta' // tilbagetræk et fakta-slots konklusion (fjern markering korrekt — review 26 HIGH 2)
     | 'opretKilde' // opret ny source (DAA-udgave) — routes gennem submitChange (dry-run/staging)
     // Godsredigering (#555/#554 trin 2): funktionerne fra #471 (red_opret_estate, red_saet_estate,
     // red_sammenlaeg_estate, red_hoerer_under). Kan aldrig blive forslag (KRAEVER_GYLDIGT_KALD + IKKE_DEGRADERBAR).
     | 'opretEstate' | 'saetEstate' | 'sammenlaegEstate' | 'hoererUnder' | 'tilfoejEjerforhold' | 'retEjerforhold'
    // Person → organisation med kilde og bogens ord (#552). Kan aldrig blive forslag.
    | 'tilfoejEmbede' | 'retEmbede'
    | 'tilfoejNavneform' // en anden skrivemåde af et slægtsnavn, på slægtens rod. Kan aldrig blive forslag.
     | 'opretPerson' // #553: red_opret_person (personen oprettes privat); samme form som mobilens opretPerson
     // Kortredaktøren (#602): red_placer_sted / red_placer_gods. Kan aldrig blive forslag (KRAEVER_GYLDIGT_KALD + IKKE_DEGRADERBAR).
     | 'placerSted' | 'placerGods'
     | 'haendelseStatus'
     | 'opretStory' | 'redigerStory' | 'setStoryStatus' | 'sletStory' | 'setStoryKilder'
     | 'setFeedPin' | 'fjernFeedPin'
     | 'uploadMedia' // mediehåndtering Slice 0g — redaktør-upload (portræt/objekt-foto)
     | 'opdaterMedia' | 'genopretMedia' | 'mediaRettigheder' // fase 1 filside
     | 'mediaFakta' // medie-metadata (Task 3): strukturerede fakta på 'media' som subjekt
     | 'tilknytMedia' // fase 2: genbrug eksisterende medie via red_relation
     | 'fjernMedia' // Slice 0h — blødt fjern (upload_status='fjernet'); unlink går via sletRelation
     | 'erstatMediaFil' // fase 4 (M4): erstat bytes, behold identitet — bytes FØR RPC, hård gate
     | 'udrensMedia' // fase 4 (M11): permanent sletning (kun fra 'fjernet'); result = {stier}
     | 'saetPortraet' // fase 4 (M10): {"primaer":true} på afbildet-relationen; mediaId udeladt = ryd
     | 'fortryd' // issue #144: red_fortryd_change_set — historik-panelets fortryd-knap
     | 'narrativRecord' | 'fortrydNarrativPublicering' // #152: record-keyed person/DAA publication contract
     | 'forslag'; // generisk entitets-feltredigering uden direkte RPC → red_suggest
} | VaabenKald | StedKald) & {
  subjektType: string;
  subjektId: string;
  assertionId?: string;
  /** `redigerOplysning`: den gamle er redaktørens egen og skal afløses. Databasen afgør, om den kan, og svarer `erstattet`. */
  erstatEgen?: boolean;
  factId?: string;
  relationId?: string;
  relationsart?: 'embede' | 'ejerforhold'; // kun til kvitteringens tekst ved sletRelation; sendes aldrig
  mediaId?: string | null;
  haendelseId?: number;
  status?: 'kandidat' | 'interessant' | 'skjult';
  storyId?: number;
  storyStatus?: 'kladde' | 'klar' | 'publiceret' | 'arkiveret';
  kortNoegle?: string;
  handling?: 'pin' | 'skjul';
  kilder?: { sourceId: number; side?: string }[];
  familyId?: string;
  tilFamilyId?: string;
  personId?: string;
  rolle?: string;
  konfidens?: string | null;
  felt?: string;
  vaerdi?: string;
  kildeFritekst?: string;
  // #389: bundet kilde (source.id), bogens trykte side og bogens ord (true) / min vurdering (false) → p_source_id,
  // p_side_trykt, p_bogens_ord. Sendes kun når sat; tom/blank side sendes aldrig (hverken '' eller mellemrum).
  kildeSourceId?: number;
  kildeSideTrykt?: string;
  kildeBogensOrd?: boolean;
  // Kortredaktøren (#602): placerSted (placeId, lat/lon null = fjern punktet, fjernQid) og placerGods (estateId).
  placeId?: string;
  estateId?: string;
  lat?: number | null;
  lon?: number | null;
  sikkerhed?: 'sikker' | 'omtrentlig' | null;
  fjernQid?: boolean;
  // Versionsvagt (#552): placerSted — stedets egne værdier, som formularen så dem. saetEstate har sin i payload.forventet.
  forventet?: { lat: number | null; lon: number | null; sikkerhed: string | null; qid: string | null };
  payload?: Record<string, unknown>;
};

// #389: de tre nye kildeargumenter (trailing, DEFAULT NULL i writerne). Kun satte værdier sendes; en tom side
// (også kun mellemrum) udelades i stedet for at blive sendt som ''.
function tilfoejKildeArgs(c: Change, args: Record<string, unknown>): void {
  if (c.kildeSourceId != null) args.p_source_id = Number(c.kildeSourceId);
  const side = typeof c.kildeSideTrykt === 'string' ? c.kildeSideTrykt.trim() : '';
  if (side !== '') args.p_side_trykt = side;
  if (c.kildeBogensOrd != null) args.p_bogens_ord = Boolean(c.kildeBogensOrd);
}

export type RpcCall = { fn: string; args: Record<string, unknown> };

export type ResumeMediaUploadStep =
  | { kind: 'upload'; file: Blob; storagePath: string }
  | { kind: 'rpc'; fn: 'red_bekraeft_media_upload' | 'red_registrer_media_variant'; args: Record<string, unknown> };

function parsePostgresBigintId(value: unknown): number | string | null {
  const raw = typeof value === 'number' ? String(value) : typeof value === 'string' ? value.trim() : '';
  if (!/^[1-9][0-9]*$/.test(raw) || raw.length > 19 || (raw.length === 19 && raw > '9223372036854775807')) return null;
  const id = Number(raw);
  return Number.isSafeInteger(id) ? id : raw;
}

function somObjekt(value: unknown): Record<string, unknown> {
  return value !== null && typeof value === 'object' ? value as Record<string, unknown> : {};
}

function laesStedSvarId(value: unknown): string {
  const id = parsePostgresBigintId(value);
  if (id == null || (typeof value === 'number' && !Number.isSafeInteger(value))) {
    throw new Error('Ugyldigt svar fra stedredigering.');
  }
  return String(id);
}

function laesAntal(value: unknown): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
    throw new Error('Ugyldigt svar fra stedredigering.');
  }
  return value;
}

export function laesOpretStedSvar(r: unknown): { id: string; ny: boolean } {
  const { id, ny } = somObjekt(r);
  if (typeof ny !== 'boolean') throw new Error('Ugyldigt svar fra stedredigering.');
  return { id: laesStedSvarId(id), ny };
}

export function laesSammenlaegSvar(r: unknown): {
  flyttetFakta: number; flyttetGodser: number; flyttetBoern: number; afstandKm: number | null; opslagAendret: boolean;
} {
  const svar = somObjekt(r);
  const afstandKm = svar.koordinat === null ? null : somObjekt(svar.koordinat).afstand_km;
  if (afstandKm !== null && (typeof afstandKm !== 'number' || !Number.isFinite(afstandKm))) {
    throw new Error('Ugyldigt svar fra stedredigering.');
  }
  return {
    flyttetFakta: laesAntal(svar.flyttet_fakta),
    flyttetGodser: laesAntal(svar.flyttet_godser),
    flyttetBoern: laesAntal(svar.flyttet_boern),
    afstandKm,
    opslagAendret: svar.opslag_aendret === true,
  };
}

export function laesFlytSvar(r: unknown): { flyttet: number; navneformId: string | null; slettetRelativt: string[] } {
  const { flyttet, navneform_id, slettet_relativt } = somObjekt(r);
  if (!Array.isArray(slettet_relativt)) throw new Error('Ugyldigt svar fra stedredigering.');
  return {
    flyttet: laesAntal(flyttet),
    navneformId: navneform_id === null ? null : laesStedSvarId(navneform_id),
    slettetRelativt: slettet_relativt.map(laesStedSvarId),
  };
}

// Ren genoptagelsesplan: samme write-once Storage-stier kan uploades idempotent, mens alle RPC'er
// målrettes den allerede eksisterende kladde. Bekræftelsen gentager bevidst ikke sha256 — guarden
// har allerede kørt, før rækken blev oprettet.
export function buildResumeMediaUploadPlan(
  mediaId: string,
  large: ResizedVariant,
  variants: ResizedVariant[],
): ResumeMediaUploadStep[] {
  const parsedMediaId = parsePostgresBigintId(mediaId);
  if (parsedMediaId == null) throw new Error('Ugyldigt media-id ved genoptagelse.');
  return [
    { kind: 'upload', file: large.file, storagePath: large.storagePath },
    ...variants.flatMap((variant): ResumeMediaUploadStep[] => [
      { kind: 'upload', file: variant.file, storagePath: variant.storagePath },
      { kind: 'rpc', fn: 'red_registrer_media_variant', args: {
        p_media_id: parsedMediaId, p_tier: variant.tier, p_storage_path: variant.storagePath,
        p_mime: variant.mimeType, p_byte_size: variant.byteSize,
        p_bredde: variant.bredde, p_hoejde: variant.hoejde,
      } },
    ]),
    { kind: 'rpc', fn: 'red_bekraeft_media_upload', args: { p_media_id: parsedMediaId } },
  ];
}

export async function resumeMediaUpload(
  mediaId: string,
  large: ResizedVariant,
  variants: ResizedVariant[],
  { noegle, erAktuel }: { noegle: string; erAktuel?: () => boolean },
): Promise<void> {
  for (const step of buildResumeMediaUploadPlan(mediaId, large, variants)) {
    if (step.kind === 'upload') {
      kraevAktuel(erAktuel, harSendt(noegle));
      await performUpload(step.file, step.storagePath);
      continue;
    }
    const svar = await skrivekald(() => supabase.rpc(step.fn, step.args), noegle, erAktuel, harSendt(noegle));
    // Som ved almindelig upload: flere trin, så ét opslag kan ikke afgøre det. »Færdiggør« kan trygt gentages.
    if (svar.tabt) throw new UafklaretFejl(UAFKLARET);
    if (svar.error) throw new Error(svar.error.message);
  }
}

function famLinkBase(c: Change): { p_family_id: number; p_person_id: number; p_rolle: string } | null {
  if (c.familyId == null || c.personId == null || !c.rolle) return null;
  return { p_family_id: Number(c.familyId), p_person_id: Number(c.personId), p_rolle: c.rolle };
}

function storyPayloadArgs(p: Record<string, unknown>): Record<string, unknown> {
  return {
    p_titel: (p.titel as string | null | undefined) ?? null,
    p_haendelse_id: p.haendelseId != null ? Number(p.haendelseId) : null,
    p_fact_id: p.factId != null ? Number(p.factId) : null,
    p_relation_id: p.relationId != null ? Number(p.relationId) : null,
    p_historical_event_id: p.historicalEventId != null ? Number(p.historicalEventId) : null,
    p_date_min: (p.dateMin as string | null | undefined) ?? null,
    p_date_max: (p.dateMax as string | null | undefined) ?? null,
    p_date_qualifier: (p.dateQualifier as string | null | undefined) ?? null,
    p_date_raw: (p.dateRaw as string | null | undefined) ?? null,
    p_privat: Boolean(p.privat),
  };
}

const NARRATIVE_RECORD_ACTIONS = new Set([
  'create_draft', 'save_draft', 'discard_draft', 'publish', 'publish_revision', 'revalidate', 'withdraw', 'withdraw_legacy',
]);

function recordMutationBase(c: Change): { personId: number; sourceId: number; recordKey: string; expectedStateSha256: string } | null {
  const p = c.payload ?? {};
  const sourceId = p.sourceId;
  const recordKey = p.recordKey;
  const expectedStateSha256 = p.expectedStateSha256;
  const personId = Number(c.subjektId);
  if (!Number.isSafeInteger(personId) || personId <= 0
    || typeof sourceId !== 'number' || !Number.isSafeInteger(sourceId) || sourceId <= 0
    || typeof recordKey !== 'string' || recordKey.trim() === ''
    || typeof expectedStateSha256 !== 'string' || expectedStateSha256.trim() === '') return null;
  return { personId, sourceId, recordKey, expectedStateSha256 };
}

function recordText(value: unknown): string | null {
  return typeof value === 'string' && value.trim() !== '' ? value : null;
}

const trimmet = (v: unknown): string => (typeof v === 'string' ? v.trim() : ''); // også linjeskift og hårde mellemrum

export function buildRpcCall(c: Change | VaabenKald): RpcCall | null {
  if (c.art === 'saetVaaben') {
    const ejerId = parsePostgresBigintId(c.ejerId);
    const vaabenId = parsePostgresBigintId(c.vaabenId);
    if (ejerId == null || (c.vaabenId != null && vaabenId == null)) return null;
    return { fn: 'red_saet_vaaben', args: { p_ejer_type: c.ejerType, p_ejer_id: ejerId, p_vaaben_id: vaabenId } };
  }
  if (c.art === 'saetVaabenmaerke') {
    const vaabenId = parsePostgresBigintId(c.vaabenId);
    const mediaId = parsePostgresBigintId(c.mediaId);
    if (vaabenId == null || (c.mediaId != null && mediaId == null)) return null;
    return { fn: 'red_saet_vaabenmaerke', args: { p_vaaben_id: vaabenId, p_media_id: mediaId } };
  }
  const sid = Number(c.subjektId);
  const aid = c.assertionId != null ? Number(c.assertionId) : null;
  if (c.art === 'fortrydNarrativPublicering') {
    const eventId = c.payload?.eventId;
    const expectedStateSha256 = c.payload?.expectedStateSha256;
    if (typeof eventId !== 'string' || eventId.trim() === ''
      || typeof expectedStateSha256 !== 'string' || expectedStateSha256.trim() === '') return null;
    return { fn: 'red_fortryd_person_narrative_publication_event', args: {
      p_event_id: eventId, p_expected_state_sha256: expectedStateSha256,
    } };
  }
  if (c.art === 'narrativRecord') {
    const p = c.payload ?? {};
    const action = p.action;
    if (typeof action !== 'string' || !NARRATIVE_RECORD_ACTIONS.has(action)) return null;
    if (action === 'withdraw_legacy') {
      const legacyPublicationRef = p.legacyPublicationRef;
      const expectedStateSha256 = p.expectedStateSha256;
      const begrundelse = p.begrundelse;
      if (typeof legacyPublicationRef !== 'string' || legacyPublicationRef.trim() === ''
        || typeof expectedStateSha256 !== 'string' || expectedStateSha256.trim() === ''
        || typeof begrundelse !== 'string' || begrundelse.trim() === '') return null;
      return { fn: 'red_tilbagetraek_legacy_narrative', args: {
        p_legacy_publication_ref: legacyPublicationRef,
        p_expected_state_sha256: expectedStateSha256,
        p_begrundelse: begrundelse,
      } };
    }
    const base = recordMutationBase(c);
    if (!base) return null;
    const locatorArgs = {
      p_person_id: base.personId, p_source_id: base.sourceId, p_record_key: base.recordKey,
      p_expected_state_sha256: base.expectedStateSha256,
    };
    if (action === 'create_draft' || action === 'save_draft') {
      const tekst = recordText(p.tekst);
      if (tekst == null || typeof p.privat !== 'boolean') return null;
      return { fn: 'red_upsert_person_narrative_record', args: {
        p_person_id: base.personId, p_source_id: base.sourceId, p_record_key: base.recordKey,
        p_tekst: tekst, p_privat: p.privat, p_expected_state_sha256: base.expectedStateSha256,
      } };
    }
    if (action === 'publish_revision') {
      const tekst = recordText(p.tekst);
      if (tekst == null) return null;
      return { fn: 'red_revider_publiceret_person_narrative_record', args: {
        p_person_id: base.personId, p_source_id: base.sourceId, p_record_key: base.recordKey,
        p_tekst: tekst, p_expected_state_sha256: base.expectedStateSha256,
      } };
    }
    const rpcByAction: Record<string, string> = {
      discard_draft: 'red_kasser_person_narrative_record',
      publish: 'red_publicer_person_narrative_record',
      revalidate: 'red_revalider_person_narrative_record',
      withdraw: 'red_tilbagetraek_person_narrative_record',
    };
    const fn = rpcByAction[action];
    return fn ? { fn, args: locatorArgs } : null;
  }
  if (c.art === 'haendelseStatus') {
    if (c.haendelseId == null || !Number.isFinite(c.haendelseId) || !c.status || !['kandidat','interessant','skjult'].includes(c.status)) return null;
    return { fn: 'red_set_haendelse_status', args: { p_haendelse_id: c.haendelseId, p_status: c.status } };
  }
  if (c.art === 'fortryd') {
    const csId = parsePostgresBigintId(c.payload?.changeSetId);
    if (csId == null) return null;
    return { fn: 'red_fortryd_change_set',
             args: { p_change_set_id: csId, p_force: Boolean(c.payload?.force) } };
  }
  if (c.art === 'opretStory') {
    const p = c.payload || {};
    const tekst = typeof p.tekst === 'string' ? p.tekst.trim() : '';
    if (!tekst) return null;
    return { fn: 'red_opret_story', args: {
      p_subjekt_type: c.subjektType, p_subjekt_id: sid, p_tekst: tekst, ...storyPayloadArgs(p),
    } };
  }
  if (c.art === 'redigerStory') {
    const p = c.payload || {};
    const tekst = typeof p.tekst === 'string' ? p.tekst.trim() : '';
    if (c.storyId == null || !Number.isFinite(c.storyId) || !tekst) return null;
    return { fn: 'red_rediger_story', args: {
      p_story_id: c.storyId, p_tekst: tekst, ...storyPayloadArgs(p),
    } };
  }
  if (c.art === 'setStoryStatus') {
    if (c.storyId == null || !Number.isFinite(c.storyId) || !c.storyStatus
        || !['kladde', 'klar', 'publiceret', 'arkiveret'].includes(c.storyStatus)) return null;
    return { fn: 'red_set_story_status', args: { p_story_id: c.storyId, p_status: c.storyStatus } };
  }
  if (c.art === 'sletStory') {
    const id = parsePostgresBigintId(c.storyId);
    if (id == null) return null;
    return { fn: 'red_slet_story', args: { p_story_id: id } };
  }
  if (c.art === 'setStoryKilder') {
    if (c.storyId == null || !Number.isFinite(c.storyId) || !Array.isArray(c.kilder)) return null;
    if (c.kilder.some((k) => k.sourceId == null || !Number.isFinite(Number(k.sourceId)))) return null;
    return { fn: 'red_set_story_kilder', args: {
      p_story_id: c.storyId,
      p_kilder: c.kilder.map((k) => ({ source_id: Number(k.sourceId), side: k.side ?? null })),
    } };
  }
  if (c.art === 'setFeedPin') {
    if (!c.kortNoegle || c.kortNoegle.trim() === '' || !c.handling
        || !['pin', 'skjul'].includes(c.handling)) return null;
    return { fn: 'red_set_feed_pin', args: { p_kort_noegle: c.kortNoegle, p_handling: c.handling } };
  }
  if (c.art === 'fjernFeedPin') {
    if (!c.kortNoegle || c.kortNoegle.trim() === '') return null;
    return { fn: 'red_fjern_feed_pin', args: { p_kort_noegle: c.kortNoegle } };
  }
  if (c.art === 'setKonklusion') {
    if (aid == null) return null;
    return { fn: 'red_set_konklusion', args: { p_assertion_id: aid } };
  }
  if (c.art === 'redigerOplysning') {
    if (aid == null) return null;
    const args: Record<string, unknown> = { p_assertion_id: aid, p_vaerdi: c.vaerdi };
    // #564: red_edit_oplysning tager grænserne (p_date_min/_max/_qualifier). Databasen bruger dem, når datoteksten er
    // ændret (også ingen grænser: så ved vi ikke bedre), eller når den gamle påstand ingen grænser har; ellers beholder
    // den de gamle (importens grænser kan være udledt af konteksten, fx »s.å.«). Datoteksten tages fra det separate
    // datofelt, når formularen har et (en værdi med sted må ikke blive til datoteksten).
    Object.assign(args, datoFeltArgs(c, true));
    Object.assign(args, tekstDatoArgs(c, true));
    Object.assign(args, familieDatoArgs(c));
    if (c.kildeFritekst != null) args.p_kilde_fritekst = c.kildeFritekst;
    tilfoejKildeArgs(c, args);
    if (c.erstatEgen) args.p_erstat_egen = true;
    return { fn: 'red_edit_oplysning', args };
  }
  if (c.art === 'retLaesefejl') {
    // OCR-rettelse af kildepåstand (decisions 2026-11-20): payload bygges af ocrPaastand.ts' byggOcrPaastand.
    const forventet = c.payload?.forventet;
    const ny = c.payload?.ny;
    if (aid == null || !Number.isSafeInteger(aid) || aid <= 0
      || forventet == null || typeof forventet !== 'object' || Array.isArray(forventet)
      || ny == null || typeof ny !== 'object' || Array.isArray(ny)) return null;
    return { fn: 'red_ret_ocr_paastand', args: { p_assertion_id: aid, p_forventet: forventet, p_ny: ny } };
  }
  if (c.art === 'sletOplysning') {
    const id = parsePostgresBigintId(c.assertionId);
    if (id == null) return null;
    return { fn: 'red_slet_oplysning', args: { p_assertion_id: id } };
  }
  if (c.art === 'setPrivat') {
    return { fn: 'red_set_privat', args: { p_person_id: sid, p_privat: Boolean(c.payload?.privat) } };
  }
  // Review 37 R37P11-2: levende skal være eksplicit sand/falsk — en manglende værdi sendes ikke som »afdød«.
  if (c.art === 'setLevende') {
    if (typeof c.payload?.levende !== 'boolean') return null;
    return { fn: 'red_set_levende', args: { p_person_id: sid, p_levende: c.payload.levende } };
  }
  if (c.art === 'sletPersonHelt') {
    const id = parsePostgresBigintId(c.subjektId);
    const sha = c.payload?.previewSha256;
    if (id == null || typeof sha !== 'string' || !/^[a-f0-9]{64}$/.test(sha)) return null;
    return { fn: 'red_slet_person_helt', args: { p_person_id: id, p_preview_sha256: sha } };
  }
  if (c.art === 'rensNavnILog') {
    const id = parsePostgresBigintId(c.subjektId);
    const steder = c.payload?.steder;
    if (id == null || !Array.isArray(steder) || steder.length < 1 || steder.length > 200 || !steder.every((s) => typeof s === 'string' && s)) return null;
    return { fn: 'red_rens_navn_i_log', args: { p_person_id: id, p_steder: steder } };
  }
  if (c.art === 'daekKildetekst') {
    const id = parsePostgresBigintId(c.subjektId);
    const { personaer, helePoster, fund, previewSha256 } = c.payload ?? {};
    const liste = (x: unknown): x is unknown[] => Array.isArray(x) && x.length <= 50;
    // Svarene »lad den stå« ligger blandt stederne, men er ikke noget, der dækkes, og har deres eget loft.
    const erSvar = (f: unknown) => typeof (f as { staar?: unknown } | null)?.staar === 'string';
    if (id == null || !liste(personaer) || !liste(helePoster) || !Array.isArray(fund)) return null;
    const steder = fund.filter((f) => !erSvar(f));
    if (!liste(steder) || fund.length - steder.length > 500 || personaer.length + helePoster.length + steder.length === 0
      || typeof previewSha256 !== 'string' || !/^[a-f0-9]{64}$/.test(previewSha256)) return null;
    return { fn: 'red_slet_kildetekst', args: { p_person_id: id, p_personaer: personaer, p_hele_poster: helePoster, p_fund: fund, p_preview_sha256: previewSha256 } };
  }
  if (c.art === 'kvitterPersonPurgeFil') {
    const { bucket, sti } = c.payload ?? {};
    if (typeof bucket !== 'string' || !bucket || typeof sti !== 'string' || !sti) return null;
    return { fn: 'red_person_purge_udbakke_kvitter', args: { p_bucket: bucket, p_sti: sti } };
  }
  if (c.art === 'sletPerson') {
    const id = parsePostgresBigintId(c.subjektId);
    if (id == null) return null;
    return { fn: 'red_slet_person', args: { p_person_id: id } };
  }
  // Operation A: tilføj oplysning til EKSISTERENDE fact (fact-målrettet, fact-kardinalitet).
  if (c.art === 'tilfoejOplysning') {
    const fid = c.factId != null ? Number(c.factId) : null;
    if (fid == null) return null;
    const args: Record<string, unknown> = { p_fact_id: fid, p_vaerdi: c.vaerdi };
    Object.assign(args, datoFeltArgs(c, true));
    Object.assign(args, tekstDatoArgs(c, true));
    Object.assign(args, familieDatoArgs(c));
    if (c.kildeFritekst != null) args.p_kilde_fritekst = c.kildeFritekst;
    tilfoejKildeArgs(c, args);
    return { fn: 'red_tilfoej_oplysning', args };
  }
  // Operation B: opret NYT distinkt fact (fx ny titel).
  if (c.art === 'opretFakta' && faktatypeAf(c.felt)) {
    const args: Record<string, unknown> = {
      p_subjekt_type: c.subjektType, p_subjekt_id: sid,
      p_faktatype: faktatypeAf(c.felt), p_vaerdi: c.vaerdi,
    };
    Object.assign(args, datoFeltArgs(c, true));
    Object.assign(args, tekstDatoArgs(c, true));
    Object.assign(args, familieDatoArgs(c));
    if (c.kildeFritekst != null) args.p_kilde_fritekst = c.kildeFritekst;
    tilfoejKildeArgs(c, args);
    return { fn: 'red_opret_fakta', args };
  }
  if (c.art === 'fakta' && c.felt === 'koen') {
    return { fn: 'red_set_koen', args: { p_person_id: sid, p_koen: c.vaerdi } };
  }
  if (c.art === 'fakta' && c.felt && FELT_FAKTATYPE[c.felt]) {
    const args: Record<string, unknown> = {
      p_subjekt_type: c.subjektType, p_subjekt_id: sid,
      p_faktatype: FELT_FAKTATYPE[c.felt], p_vaerdi: c.vaerdi,
    };
    Object.assign(args, datoFeltArgs(c, true));
    Object.assign(args, tekstDatoArgs(c, true));
    if (c.kildeFritekst != null) args.p_kilde_fritekst = c.kildeFritekst;
    tilfoejKildeArgs(c, args);
    return { fn: 'red_upsert_fakta', args };
  }
  // "Forældre ukendt"-markering (docs/reviews/25): find-or-create ét fact pr. person via
  // red_upsert_fakta (re-markering opdaterer grad+kilde på samme slot). Grad = c.vaerdi
  // ('forælder ukendt' | 'ingen forbindelse angivet'); kilde = proveniens. Skriver ALDRIG en kant.
  if (c.art === 'markerForaeldreUkendt') {
    if (!c.vaerdi) return null;
    const args: Record<string, unknown> = {
      p_subjekt_type: 'person', p_subjekt_id: sid,
      p_faktatype: 'forældre_ukendt', p_vaerdi: c.vaerdi,
      p_kilde_fritekst: c.kildeFritekst ?? null };
    tilfoejKildeArgs(c, args);
    return { fn: 'red_upsert_fakta', args };
  }
  // FJERN markering: tilbagetræk fakta-slottets konklusion (status → 'tilbagetrukket'). IKKE
  // sletOplysning — den re-peger til ældste påstand og genopliver markeringen efter Opdatér (HIGH 2).
  if (c.art === 'tilbagetraekFakta') {
    const fid = parsePostgresBigintId(c.factId);
    if (fid == null) return null;
    return { fn: 'red_tilbagetraek_fakta', args: { p_fact_id: fid } };
  }
  if (c.art === 'narrativ') {
    return { fn: 'red_upsert_narrativ', args: {
      p_subjekt_type: c.subjektType, p_subjekt_id: sid, p_tekst: c.vaerdi,
      p_privat: Boolean(c.payload?.privat),
      p_source_id: (c.payload?.sourceId as number | null | undefined) ?? null,
      p_side: (c.payload?.side as string | null | undefined) ?? null } };
  }
  if (c.art === 'opretPerson') {
    // Argumentform som mobilens opretPerson (mobile/src/data/redaktionWrite.ts): kun udfyldte felter sendes. Web sender
    // desuden fødslens og dødens grænser (#564), som mobilen endnu ikke gør.
    const p = c.payload || {};
    const navn = typeof p.navn === 'string' ? p.navn.trim() : '';
    if (!navn) return null;
    const args: Record<string, unknown> = { p_navn: navn };
    if (p.koen != null && p.koen !== '') args.p_koen = p.koen;
    if (p.levende != null) args.p_levende = Boolean(p.levende);
    const tekst = (v: unknown) => (typeof v === 'string' ? v.trim() : '');
    opretPersonDatoArgs(args, 'foedt', tekst(p.foedtRaw));
    opretPersonDatoArgs(args, 'doed', tekst(p.doedRaw));
    if (tekst(p.titelRaw)) args.p_titel_raw = tekst(p.titelRaw);
    return { fn: 'red_opret_person', args };
  }
  if (c.art === 'opretEstate') {
    // Samme form som mobilens opretEstate (sted sættes ikke fra web endnu).
    const p = c.payload || {};
    const navn = typeof p.navn === 'string' ? p.navn.trim() : '';
    if (!navn) return null;
    const args: Record<string, unknown> = { p_navn: navn };
    if (p.slags) args.p_slags = p.slags;
    return { fn: 'red_opret_estate', args };
  }
  if (c.art === 'saetEstate') {
    const id = parsePostgresBigintId(c.subjektId);
    const p = c.payload || {};
    const navn = typeof p.navn === 'string' ? p.navn.trim() : '';
    if (id == null || !navn || navn === UDEN_NAVN) return null; // pladsholderen er ikke et navn
    // Versionsvagten: navn og art sendes altid sammen; tom art = »forventet uden art«.
    const forventet = p.forventet as { navn: string; slags: string | null } | undefined;
    return { fn: 'red_saet_estate', args: { p_estate_id: id, p_navn: navn, p_slags: (p.slags as string | null | undefined) || null,
      ...(forventet ? { p_forventet_navn: forventet.navn, p_forventet_slags: forventet.slags || null } : {}) } };
  }
  if (c.art === 'opretSted' || c.art === 'retSted') {
    const { navn, type, parentId } = c.payload;
    const trimmetNavn = navn?.trim() ?? null;
    const parent = parsePostgresBigintId(parentId);
    if (parentId !== null && parent == null) return null;
    if (c.art === 'opretSted') {
      if (!trimmetNavn) return null;
      return { fn: 'red_opret_sted', args: { p_navn: trimmetNavn, p_type: type, p_parent_id: parent } };
    }
    const id = parsePostgresBigintId(c.placeId);
    if (id == null) return null;
    return { fn: 'red_ret_sted', args: { p_id: id, p_navn: trimmetNavn, p_type: type, p_parent_id: parent } };
  }
  if (c.art === 'sammenlaegSted') {
    const { fraId, tilId, detalje, opslag } = c.payload;
    const fra = parsePostgresBigintId(fraId);
    const til = parsePostgresBigintId(tilId);
    if (fra == null || til == null || fra === til) return null;
    return { fn: 'red_sammenlaeg_sted', args: { p_fra: fra, p_til: til, p_detalje: detalje, p_opslag: opslag } };
  }
  if (c.art === 'flytFaktaSted') {
    const { factIds, tilId, navneform, detalje } = c.payload;
    const til = parsePostgresBigintId(tilId);
    if (til == null || factIds.length === 0 || factIds.length > 200) return null;
    const fakta = factIds.map(parsePostgresBigintId);
    if (fakta.includes(null)) return null;
    return { fn: 'red_flyt_fakta_sted', args: { p_fact_ids: fakta, p_til: til, p_navneform: navneform, p_detalje: detalje } };
  }
  if (c.art === 'retNavneformDetalje') {
    const { navneformId, detalje } = c.payload;
    const id = parsePostgresBigintId(navneformId);
    if (id == null) return null;
    return { fn: 'red_ret_navneform_detalje', args: { p_navneform_id: id, p_detalje: detalje } };
  }
  if (c.art === 'sletSted') {
    const id = parsePostgresBigintId(c.placeId);
    if (id == null) return null;
    return { fn: 'red_slet_sted', args: { p_id: id } };
  }
  if (c.art === 'placerSted') {
    // lat/lon begge null = fjern punktet; 0 er en gyldig koordinat (aldrig `|| null`).
    const id = parsePostgresBigintId(c.placeId);
    if (id == null) return null;
    const lat = c.lat ?? null;
    const lon = c.lon ?? null;
    if ((lat == null) !== (lon == null)) return null;
    if (lat != null && (!Number.isFinite(lat) || !Number.isFinite(lon))) return null;
    if (lat != null && !c.sikkerhed) return null;
    // Versionsvagten: forventes alt tomt, siges det med p_forventet_tom; fire null-værdier ville slå kontrollen fra.
    const f = c.forventet;
    const tom = f != null && f.lat == null && f.lon == null && f.sikkerhed == null && f.qid == null;
    return { fn: 'red_placer_sted', args: { p_place_id: id, p_lat: lat, p_lon: lon, p_sikkerhed: lat == null ? null : c.sikkerhed, p_fjern_qid: c.fjernQid === true,
      ...(f == null ? {} : tom ? { p_forventet_tom: true }
        : { p_forventet_lat: f.lat, p_forventet_lon: f.lon, p_forventet_sikkerhed: f.sikkerhed, p_forventet_qid: f.qid }) } };
  }
  if (c.art === 'placerGods') {
    const id = parsePostgresBigintId(c.estateId);
    if (id == null || c.lat == null || c.lon == null || !Number.isFinite(c.lat) || !Number.isFinite(c.lon) || !c.sikkerhed) return null;
    return { fn: 'red_placer_gods', args: { p_estate_id: id, p_lat: c.lat, p_lon: c.lon, p_sikkerhed: c.sikkerhed } };
  }
  if (c.art === 'sammenlaegEstate') {
    // subjektId = godset der lægges ind (forsvinder fra listen); payload.tilId = godset der beholdes.
    const fra = parsePostgresBigintId(c.subjektId);
    const til = parsePostgresBigintId(c.payload?.tilId);
    if (fra == null || til == null || String(fra) === String(til)) return null;
    return { fn: 'red_sammenlaeg_estate', args: { p_fra: fra, p_til: til } };
  }
  if (c.art === 'hoererUnder') {
    // Gård → majorat med periode; databasen kræver bogens ordlyd (citat) og en kilde (source).
    const p = c.payload || {};
    const gaard = parsePostgresBigintId(p.gaardId);
    const majorat = parsePostgresBigintId(p.majoratId);
    const kilde = parsePostgresBigintId(p.sourceId);
    const citat = typeof p.citat === 'string' ? p.citat.trim() : '';
    if (gaard == null || majorat == null || kilde == null || !citat) return null;
    const periode = typeof p.periodeRaw === 'string' ? p.periodeRaw.trim() : '';
    return { fn: 'red_hoerer_under', args: { p_gaard: gaard, p_majorat: majorat, p_periode_raw: periode || null, p_source_id: kilde, p_citat: citat } };
  }
  if (c.art === 'tilfoejEjerforhold') {
    // Person → gods med rolle, periode, kilde og bogens ord (red_tilfoej_ejerforhold). subjektId = godset.
    const p = c.payload || {};
    const person = parsePostgresBigintId(p.personId);
    const gods = parsePostgresBigintId(c.subjektId);
    const kilde = parsePostgresBigintId(p.sourceId);
    const rolle = typeof p.rolle === 'string' ? p.rolle.trim() : '';
    const citat = typeof p.citat === 'string' ? p.citat.trim() : '';
    if (person == null || gods == null || kilde == null || !rolle || !citat) return null;
    const periode = typeof p.periodeRaw === 'string' ? p.periodeRaw.trim() : '';
    const side = typeof p.sideTrykt === 'string' ? p.sideTrykt.trim() : '';
    return { fn: 'red_tilfoej_ejerforhold', args: { p_person_id: person, p_estate_id: gods, p_rolle: rolle,
      p_periode_raw: periode || null, p_source_id: kilde, p_side_trykt: side || null, p_citat: citat } };
  }
  if (c.art === 'retEjerforhold') {
    const p = c.payload || {};
    const relation = parsePostgresBigintId(c.relationId);
    const [rolle, periode] = [p.rolle, p.periodeRaw].map(trimmet);
    if (relation == null || !rolle) return null;
    return { fn: 'red_ret_ejerforhold', args: { p_relation_id: relation, p_rolle: rolle, p_periode_raw: periode || null } };
  }
  if (c.art === 'tilfoejEmbede') {
    const p = c.payload || {};
    const person = parsePostgresBigintId(c.subjektId);
    const organisation = parsePostgresBigintId(p.organisationId);
    const kilde = parsePostgresBigintId(p.sourceId);
    const [rolle, periode, side, citat] = [p.rolle, p.periodeRaw, p.sideTrykt, p.citat].map(trimmet);
    if (person == null || organisation == null || kilde == null || !rolle || !citat) return null;
    return { fn: 'red_tilfoej_embede', args: { p_person_id: person, p_organisation_id: organisation, p_rolle: rolle, p_periode_raw: periode || null,
      p_naevnt_som: p.naevntSom === true, p_source_id: kilde, p_side_trykt: side || null, p_citat: citat } };
  }
  if (c.art === 'tilfoejNavneform') {
    const form = trimmet(c.vaerdi);
    if (sid == null || !form || c.kildeSourceId == null) return null;
    return { fn: 'red_tilfoej_navneform', args: { p_lineage_id: sid, p_form: form, p_source_id: c.kildeSourceId, p_side_trykt: trimmet(c.kildeSideTrykt) || null } };
  }
  if (c.art === 'retEmbede') {
    // forventet: det, formularen blev åbnet med; databasen afviser, hvis embedet er ændret siden.
    const p = c.payload || {};
    const relation = parsePostgresBigintId(c.relationId);
    const [rolle, periode] = [p.rolle, p.periodeRaw].map(trimmet);
    if (relation == null || !rolle || typeof p.forventet !== 'object' || p.forventet === null) return null;
    return { fn: 'red_ret_embede', args: { p_relation_id: relation, p_rolle: rolle, p_periode_raw: periode || null,
      p_naevnt_som: p.naevntSom === true, p_forventet: p.forventet } };
  }
  if (c.art === 'opretKilde') {
    const p = c.payload || {};
    if (!p.titel) return null;
    return { fn: 'red_opret_kilde', args: {
      p_titel: p.titel, p_slags: (p.slags as string | null | undefined) ?? null,
      p_udgave: (p.udgave as string | null | undefined) ?? null,
      p_ekstern: Boolean(p.ekstern ?? false),
      p_aar: (p.aar as number | null | undefined) ?? null } };
  }
  if (c.art === 'relation' || c.art === 'gods' || c.art === 'hverv') {
    const p = c.payload || {};
    // #749: et gods får kun ejere via red_tilfoej_ejerforhold (kilde + citat).
    if (p.objektType === 'estate') return null;
    return { fn: 'red_relation', args: {
      p_subjekt_type: c.subjektType, p_subjekt_id: sid,
      p_objekt_type: p.objektType, p_objekt_id: p.objektId,
      p_rolle: p.rolle, p_periode_raw: p.periodeRaw ?? null } };
  }
  if (c.art === 'sletRelation') {
    const rid = parsePostgresBigintId(c.relationId);
    if (rid == null) return null;
    return { fn: 'red_slet_relation', args: { p_relation_id: rid } };
  }
  if (c.art === 'sletMediaRelationUdenEvidens') {
    const rid = parsePostgresBigintId(c.relationId);
    if (rid == null) return null;
    return { fn: 'red_slet_medierelation_uden_evidens', args: { p_relation_id: rid } };
  }
  if (c.art === 'tilfoejRelation') {
    const p = c.payload || {};
    if (p.objektType === 'estate') return null; // #749: kun via tilfoejEjerforhold
    return { fn: 'red_tilfoej_relation', args: {
      p_subjekt_id: sid, p_objekt_type: p.objektType, p_objekt_id: Number(p.objektId),
      p_rolle: p.rolle, p_periode_raw: p.periodeRaw ?? null } };
  }
  if (c.art === 'opretUnion') {
    const p = c.payload || {};
    if (p.partnerA == null || p.partnerB == null || !p.type) return null;
    return { fn: 'red_opret_union', args: {
      p_partner_a: Number(p.partnerA), p_partner_b: Number(p.partnerB), p_type: p.type,
      p_ordinal: p.ordinal != null ? Number(p.ordinal) : null } };
  }
  if (c.art === 'tilfoejBarn') {
    const p = c.payload || {};
    if (p.familyId == null || p.barnId == null) return null;
    return { fn: 'red_tilfoej_barn', args: {
      p_family_id: Number(p.familyId), p_barn_id: Number(p.barnId),
      p_rolle: p.rolle || 'barn', p_konfidens: p.konfidens ?? null } };
  }
  if (c.art === 'tilfoejPartner') {
    const p = c.payload || {};
    if (p.familyId == null || p.personId == null) return null;
    return { fn: 'red_tilfoej_partner', args: {
      p_family_id: Number(p.familyId), p_person_id: Number(p.personId),
      p_ordinal: p.ordinal != null ? Number(p.ordinal) : null } };
  }
  if (c.art === 'setFamilieKonfidens') { const b = famLinkBase(c); if (!b) return null;
    return { fn: 'red_set_familie_konfidens', args: { ...b, p_konfidens: c.konfidens ?? null } }; }
  if (c.art === 'sletFamilieLink') {
    const familie = parsePostgresBigintId(c.familyId);
    const person = parsePostgresBigintId(c.personId);
    if (familie == null || person == null || !c.rolle) return null;
    return { fn: 'red_slet_familie_link', args: { p_family_id: familie, p_person_id: person, p_rolle: c.rolle } };
  }
  if (c.art === 'setFamilieType') {
    const familie = parsePostgresBigintId(c.familyId);
    if (familie == null || !c.payload?.type) return null;
    return { fn: 'red_set_familie_type', args: { p_family_id: familie, p_type: c.payload.type } };
  }
  if (c.art === 'sammeSom') {
    const p = c.payload || {};
    if (p.aliasId == null || p.objektId == null) return null;
    return { fn: 'red_samme_som', args: { p_alias_id: Number(p.aliasId), p_objekt_id: Number(p.objektId) } };
  }
  if (c.art === 'fjernSammeSom') {
    const rid = parsePostgresBigintId(c.relationId);
    if (rid == null) return null;
    return { fn: 'red_fjern_samme_som', args: { p_relation_id: rid } };
  }
  if (c.art === 'ikkeSammeSom') {
    const p = c.payload || {};
    if (p.aId == null || p.bId == null) return null;
    return { fn: 'red_ikke_samme_som', args: { p_a: Number(p.aId), p_b: Number(p.bId) } };
  }
  if (c.art === 'fjernIkkeSammeSom') {
    const rid = parsePostgresBigintId(c.relationId);
    if (rid == null) return null;
    return { fn: 'red_fjern_ikke_samme_som', args: { p_relation_id: rid } };
  }
  if (c.art === 'publicerPersoner') {
    const p = c.payload || {};
    const ids = Array.isArray(p.personIds) ? (p.personIds as unknown[]) : null;
    if (!ids || !ids.length || ids.some((id) => id == null || !Number.isFinite(Number(id)))) return null;
    return { fn: 'red_publicer_personer', args: { p_person_ids: ids.map(Number) } };
  }
  if (c.art === 'publicerUdgave') {
    const sourceId = Number(c.subjektId);
    if (!c.subjektId.trim() || !Number.isInteger(sourceId) || sourceId <= 0) return null;
    return { fn: 'red_publicer_udgave', args: { p_source_id: sourceId } };
  }
  if (c.art === 'foraeldrePaastand') { // registrér en udgaves forældrefamilie-påstand (Problem 2)
    const p = c.payload || {};
    if (p.barnId == null || p.familyId == null) return null;
    const args: Record<string, unknown> = { p_barn_id: Number(p.barnId), p_family_id: Number(p.familyId) };
    if (p.sourceId != null) args.p_source_id = Number(p.sourceId);
    if (p.side != null) args.p_side = String(p.side);
    if (p.citat != null) args.p_citat = String(p.citat);
    if (p.kildeFritekst != null) args.p_kilde_fritekst = String(p.kildeFritekst);
    return { fn: 'red_tilfoej_foraeldre_paastand', args };
  }
  if (c.art === 'vaelgForaeldre') { // adjudikér den kanoniske forældrefamilie (Problem 2)
    const p = c.payload || {};
    if (p.assertionId == null) return null;
    const args: Record<string, unknown> = { p_assertion_id: Number(p.assertionId) };
    if (p.konfidens != null) args.p_konfidens = String(p.konfidens);
    return { fn: 'red_vaelg_foraeldre', args };
  }
  if (c.art === 'flytBarn') {
    if (c.familyId == null || c.tilFamilyId == null || c.personId == null || !c.rolle) return null;
    return { fn: 'red_flyt_barn', args: {
      p_fra_family_id: Number(c.familyId), p_til_family_id: Number(c.tilFamilyId),
      p_barn_id: Number(c.personId), p_rolle: c.rolle } };
  }
  // Portræt (p_afbildet_person_id) ELLER objekt-foto (p_objekt_type/p_objekt_id) — aldrig begge
  // (red_upload_media/red_relation håndhæver GDPR-invarianten server-side). p_titel er PÅKRÆVET
  // af RPC'en (intet DEFAULT) — payload skal altid sætte et.
  if (c.art === 'uploadMedia') {
    const p = c.payload || {};
    if (!p.slags || !p.titel || !p.storagePath || !p.mimeType) return null;
    const args: Record<string, unknown> = {
      p_slags: p.slags, p_titel: p.titel, p_storage_path: p.storagePath, p_mime: p.mimeType,
      p_kunstner: p.kunstner ?? null, p_datering: p.datering ?? null,
      p_byte_size: p.byteSize ?? null, p_bredde: p.bredde ?? null, p_hoejde: p.hoejde ?? null,
      p_original_filnavn: p.originalFilnavn ?? null,
      p_rettigheder_status: p.rettighederStatus ?? 'ukendt', p_maa_publiceres: Boolean(p.maaPubliceres),
      p_sha256: p.sha256 ?? null,
    };
    if (p.afbildetPersonId != null) args.p_afbildet_person_id = Number(p.afbildetPersonId);
    else if (p.objektType != null && p.objektId != null) {
      args.p_objekt_type = p.objektType;
      args.p_objekt_id = Number(p.objektId);
    }
    return { fn: 'red_upload_media', args };
  }

  if (c.art === 'tilknytMedia') {
    const mediaId = parsePostgresBigintId(c.mediaId);
    const maalId = parsePostgresBigintId(c.payload?.maalId);
    const maalType = c.payload?.maalType;
    // Review 37 R37B-3: samme mål som red_relation's kanoniske afbildninger (også family/place, fx ved medieflet).
    const tilladteMaal = new Set<string>(['person', ...MEDIA_AFBILDET_OBJEKT_TYPER]);
    if (mediaId == null || maalId == null || typeof maalType !== 'string' || !tilladteMaal.has(maalType)) return null;
    const person = maalType === 'person';
    return { fn: 'red_relation', args: {
      p_subjekt_type: person ? 'person' : 'media',
      p_subjekt_id: person ? maalId : mediaId,
      p_objekt_type: person ? 'media' : maalType,
      p_objekt_id: person ? mediaId : maalId,
      p_rolle: 'afbildet',
      p_periode_raw: null,
    } };
  }

if (c.art === 'opdaterMedia') {
  if (c.mediaId == null) return null;
  const p = c.payload || {};
  const args: Record<string, unknown> = { p_media_id: Number(c.mediaId) };
  const felter: Array<[string, string]> = [
    ['titel', 'p_titel'], ['slags', 'p_slags'], ['kunstner', 'p_kunstner'], ['datering', 'p_datering'],
  ];
  for (const [key, arg] of felter) {
    if (Object.prototype.hasOwnProperty.call(p, key)) args[arg] = p[key];
  }
  return { fn: 'red_opdater_media', args };
}
if (c.art === 'genopretMedia') {
  if (c.mediaId == null) return null;
  return { fn: 'red_genopret_media', args: { p_media_id: Number(c.mediaId) } };
}
if (c.art === 'mediaRettigheder') {
  if (c.mediaId == null) return null;
  const p = c.payload || {};
  if (!p.status) return null;
  const args: Record<string, unknown> = {
    p_media_id: Number(c.mediaId),
    p_status: p.status,
    p_maa_publiceres: Boolean(p.maaPubliceres),
  };
  const dokumentation: Array<[string, string]> = [
    ['licens', 'p_licens'],
    ['kildehenvisning', 'p_kildehenvisning'],
    ['gengivelsestilladelse', 'p_gengivelsestilladelse'],
    ['kildeFritekst', 'p_kilde_fritekst'],
  ];
  for (const [key, arg] of dokumentation) {
    const value = p[key];
    if (typeof value === 'string' && value.trim()) args[arg] = value.trim();
  }
  return { fn: 'red_set_media_rettigheder', args };
}
// Medie-metadata (Task 3): strukturerede fakta på 'media' som subjekt — kildeoplysninger,
// fotograf, kreditlinje, teknik osv. Whitelist mod MEDIA_FAKTATYPER (12 koder): de 3
// rettigheds-koder (licens/kildehenvisning/gengivelsestilladelse) er BEVIDST ikke med — de
// skrives fortsat via red_set_media_rettigheder ovenfor. Fjernelse af et felt går gennem den
// eksisterende 'tilbagetraekFakta'-art (factId fra MediaFaktaVaerdi.factId) — ingen ny kode her.
if (c.art === 'mediaFakta') {
  const mediaId = parsePostgresBigintId(c.mediaId);
  if (mediaId == null) return null;
  const p = c.payload || {};
  const faktatype = p.faktatype as MediaFaktatype | undefined;
  if (!faktatype || !(MEDIA_FAKTATYPER as readonly string[]).includes(faktatype)) return null;
  const vaerdi = typeof p.vaerdi === 'string' ? p.vaerdi.trim() : '';
  if (!vaerdi) return null;
  if (faktatype === 'kilde_url' && !/^https?:\/\//i.test(vaerdi)) return null;
  const dateQualifier = p.dateQualifier as string | null | undefined;
  if (dateQualifier && !MEDIA_DATE_QUALIFIERS.has(dateQualifier)) return null;
  const args: Record<string, unknown> = {
    p_subjekt_type: 'media', p_subjekt_id: mediaId, p_faktatype: faktatype, p_vaerdi: vaerdi,
  };
  const dateMin = p.dateMin as string | null | undefined;
  const dateMax = p.dateMax as string | null | undefined;
  const dateRaw = p.dateRaw as string | null | undefined;
  if (dateMin) args.p_date_min = dateMin;
  if (dateMax) args.p_date_max = dateMax;
  if (dateQualifier) args.p_date_qualifier = dateQualifier;
  if (dateRaw) args.p_date_raw = dateRaw;
  else if (MEDIA_DATE_FAKTATYPER.has(faktatype)) args.p_date_raw = vaerdi;
  // Kildenote (Task 5-fund under wiring): overlayets "Kildenote"-felt sender den via payload —
  // uden dette blev den stille droppet, og HVER gemt fakta fik proveniens "(kilde mangler)"
  // (samme MM-03-degradering som feltet selv findes for at undgå). red_upsert_fakta accepterer
  // p_kilde_fritekst allerede (se markerForaeldreUkendt ovenfor).
  if (p.kildeFritekst != null) args.p_kilde_fritekst = String(p.kildeFritekst);
  return { fn: 'red_upsert_fakta', args };
}
  // Blødt fjern (Slice 0h): sætter upload_status='fjernet', rører aldrig Storage-bytes eller
  // relationen. At AFKOBLE et billede fra én person (uden at slette det andre steder) er derimod
  // bare en almindelig 'sletRelation' på den specifikke afbildet-relation (håndteret ovenfor).
  if (c.art === 'fjernMedia') {
    const mediaId = parsePostgresBigintId(c.mediaId);
    if (mediaId == null) return null;
    return { fn: 'red_fjern_media', args: { p_media_id: mediaId } };
  }
  // Fase 4 (M4): varianter sendes som METADATA (p_varianter); file-blobs må ALDRIG med i args
  // (File JSON-serialiserer til {} — samme fælde som uploadMedia-forslags-gaten beskriver).
  if (c.art === 'erstatMediaFil') {
    const mediaId = parsePostgresBigintId(c.mediaId);
    const p = c.payload || {};
    if (mediaId == null || !p.storagePath || !p.mimeType || !p.sha256) return null;
    const varianter = (p.varianter ?? []) as Array<{
      tier: string; storagePath: string; mimeType: string; byteSize: number; bredde: number; hoejde: number;
    }>;
    return { fn: 'red_erstat_media_fil', args: {
      p_media_id: mediaId,
      p_storage_path: p.storagePath, p_mime: p.mimeType,
      p_byte_size: p.byteSize ?? null, p_bredde: p.bredde ?? null, p_hoejde: p.hoejde ?? null,
      p_sha256: p.sha256,
      p_original_filnavn: p.originalFilnavn ?? null,
      p_varianter: varianter.map((v) => ({
        tier: v.tier, storage_path: v.storagePath, mime: v.mimeType,
        byte_size: v.byteSize, bredde: v.bredde, hoejde: v.hoejde,
      })),
    } };
  }
  if (c.art === 'udrensMedia') {
    const mediaId = parsePostgresBigintId(c.mediaId);
    if (mediaId == null) return null;
    return { fn: 'red_udrens_media', args: { p_media_id: mediaId } };
  }
  if (c.art === 'saetPortraet') {
    const personId = parsePostgresBigintId(c.personId ?? c.subjektId);
    if (personId == null) return null;
    const mediaId = c.mediaId != null ? parsePostgresBigintId(c.mediaId) : null;
    if (c.mediaId != null && mediaId == null) return null;
    return { fn: 'red_saet_portraet', args: { p_person_id: personId, p_media_id: mediaId } };
  }
  return null;
}

// Menneskelæselig forhåndsvisning til dry-run-sheet (matcher prototypens kode-blok-stil).
export function describeCall(call: RpcCall): string {
  return `rpc ${call.fn}\n${JSON.stringify(call.args, null, 2)}`;
}

// Forslag → staging (red_suggest). Routing-fallback: ikke-redaktion, eller redaktion på en
// art uden direkte RPC (fx generisk entitets-feltredigering). Bygger ALTID et gyldigt kald.
export function buildSuggestCall(c: Change): RpcCall {
  const fallbackPayload = c.art === 'haendelseStatus'
    ? { haendelseId: c.haendelseId, status: c.status }
    : c.art === 'tilknytMedia'
      ? { ...(c.payload ?? {}), mediaId: c.mediaId }
      : c.art === 'setStoryStatus' || c.art === 'sletStory'
        ? { storyId: c.storyId, storyStatus: c.storyStatus }
        : c.art === 'setStoryKilder'
          ? { storyId: c.storyId, kilder: c.kilder }
          : c.art === 'setFeedPin'
            ? { kortNoegle: c.kortNoegle, handling: c.handling }
            : c.art === 'fjernFeedPin'
              ? { kortNoegle: c.kortNoegle }
              : c.art === 'saetPortraet'
                ? { personId: c.personId ?? c.subjektId, mediaId: c.mediaId ?? null }
                : c.art === 'saetVaaben'
                  ? { ejerType: c.ejerType, ejerId: c.ejerId, vaabenId: c.vaabenId ?? null }
                  : c.art === 'saetVaabenmaerke'
                    ? { vaabenId: c.vaabenId, mediaId: c.mediaId ?? null }
                    : {};
  const payload = c.art === 'tilknytMedia' || c.payload == null
    ? fallbackPayload
    : c.art === 'opretStory'
      ? { ...c.payload, kilder: c.kilder ?? [] }
      : c.art === 'redigerStory'
        ? { ...c.payload, storyId: c.storyId, kilder: c.kilder ?? [] }
        : c.payload;
  return { fn: 'red_suggest', args: {
    p_art: c.art,
    p_subjekt_type: c.subjektType,
    p_subjekt_id: c.art === 'tilknytMedia'
      ? parsePostgresBigintId(c.mediaId)
      : c.subjektId != null && c.subjektId !== '' ? Number(c.subjektId) : null,
    p_felt: c.felt ?? null,
    p_vaerdi: c.vaerdi ?? null,
    p_kilde_fritekst: c.kildeFritekst ?? null,
    p_payload: payload,
    p_note: null,
  } };
}

// Vælg kald efter rolle: redaktion + kendt art → direkte red_*-RPC; ellers → red_suggest (staging).
// Arter hvor et ufuldstændigt Change ALDRIG må degradere til red_suggest: de beskriver en
// struktur-operation på en konkret række, og et forslag uden mål er ikke en svagere udgave af
// handlingen — det er en tom post der kvitteres som "sendt til staging" (Codex sol, 2026-08-01).
const KRAEVER_GYLDIGT_KALD = new Set(['retLaesefejl', 'tilknytMedia', 'tilfoejPartner', 'narrativRecord', 'fortrydNarrativPublicering', 'sletPersonHelt', 'rensNavnILog', 'daekKildetekst', 'kvitterPersonPurgeFil', 'setLevende',
  'opretEstate', 'saetEstate', 'sammenlaegEstate', 'hoererUnder', 'tilfoejEjerforhold', 'retEjerforhold', 'tilfoejEmbede', 'retEmbede', 'tilfoejNavneform', 'tilfoejRelation', 'relation', 'gods', 'hverv', 'opretPerson', 'saetVaaben', 'saetVaabenmaerke', 'placerSted', 'placerGods',
  'opretSted', 'retSted', 'sammenlaegSted', 'flytFaktaSted', 'retNavneformDetalje', 'sletSted',
  // #552: en sletning uden gyldigt mål må hverken sendes eller blive til et forslag.
  'sletOplysning', 'sletRelation', 'sletMediaRelationUdenEvidens', 'sletPerson', 'sletFamilieLink', 'sletStory', 'fjernMedia',
  'fjernSammeSom', 'fjernIkkeSammeSom', 'fjernFeedPin', 'tilbagetraekFakta', 'fortryd']);

export function planCall(c: Change, role: string | undefined): RpcCall {
  const bygget = buildRpcCall(c);
  if (KRAEVER_GYLDIGT_KALD.has(c.art) && !bygget) {
    throw new Error(c.art === 'tilknytMedia' ? 'Ugyldig medietilknytning.' : 'Ufuldstændig ændring — handlingen blev ikke sendt.');
  }
  if ((c.art === 'sletPersonHelt' || c.art === 'rensNavnILog' || c.art === 'daekKildetekst' || c.art === 'kvitterPersonPurgeFil') && role !== 'redaktion') {
    throw new Error('Fuld personsletning kræver redaktør-rettigheder — kan ikke sendes som forslag.');
  }
  if ((c.art === 'narrativRecord' || c.art === 'fortrydNarrativPublicering') && role !== 'redaktion') {
    throw new Error('Narrativ-publicering kræver redaktør-rettigheder — kan ikke sendes som forslag.');
  }
  const direct = role === 'redaktion' ? bygget : null;
  return direct ?? buildSuggestCall(c);
}

// --- Tabt svar (#552) ---
const SVAR_FRIST_MS = 30_000;

// Positiv liste: arter, hvis kaldere kan undvære RPC'ens svar. Kun de kan meldes gemt uden det.
const KLARER_SIG_UDEN_SVAR = new Set<Change['art']>([
  'redigerOplysning', 'retLaesefejl', 'sletOplysning', 'setKonklusion', 'setPrivat', 'setLevende', 'sletRelation', 'relation',
  'setFamilieKonfidens', 'setFamilieType', 'sletFamilieLink', 'redigerStory', 'setStoryStatus', 'setStoryKilder', 'sletStory',
  'saetEstate', 'placerSted', 'retSted', 'sletSted', 'fjernSammeSom', 'fjernIkkeSammeSom', 'tilbagetraekFakta', 'fortryd',
  'tilfoejEmbede', 'retEmbede', 'retEjerforhold', 'tilfoejNavneform',
]);
// Flere trin: ét fundet change_set siger ikke, at de øvrige trin nåede frem. Der slås ikke op.
const FLERE_TRIN = new Set<Change['art']>(['uploadMedia', 'erstatMediaFil', 'udrensMedia', 'narrativRecord', 'fortrydNarrativPublicering']);
// Personsletningen tolker selv den rå fejl (purgeFejl).
const RAA_FEJL = new Set<Change['art']>(['sletPersonHelt', 'kvitterPersonPurgeFil']);

const GEMT_UDEN_SVAR = 'Ændringen er gemt, men svaret gik tabt. Hent siden igen, før du fortsætter, så den ikke bliver lavet to gange.';
const UAFKLARET = 'Vi fik intet svar, så vi ved ikke, om ændringen er gemt. Hent siden igen, og se efter, før du prøver igen.';

const bekraeftede = new Map<string, number>(); // nøgle → antal skrivekald, databasen har bekræftet
const uafklarede = new Map<string, string>(); // art:subjektId → nøglen fra et forsøg med ukendt udfald

function erTabt(error: { code?: string }, status: number | undefined): boolean {
  if (error.code || status == null) return false;
  return status === 0 || status === 502 || status === 503 || status === 504 || (status >= 520 && status <= 599);
}

/** Har databasen bekræftet et skrivekald med nøglen? Så må et brugerskift ikke love, at intet er gemt. */
export const harSendt = (noegle: string | undefined): boolean => noegle !== undefined && bekraeftede.has(noegle);

/**
 * Ét skrivekald med handlingens nøgle. `tabt` = vi ved ikke, om det nåede frem.
 * Kaldet bygges af kalderen, så paritetstesten stadig kan læse RPC-navnene.
 */
async function skrivekald(byg: () => ReturnType<typeof supabase.rpc>, noegle: string, erAktuel?: () => boolean, sendt = false) {
  kraevAktuel(erAktuel, sendt);
  const svar = await medFrist(medNoegle(byg(), noegle), SVAR_FRIST_MS);
  if (svar === INTET_SVAR || (svar.error && erTabt(svar.error, svar.status))) return { tabt: true as const };
  if (!svar.error) bekraeftede.set(noegle, (bekraeftede.get(noegle) ?? 0) + 1);
  return { tabt: false as const, data: svar.data, error: svar.error };
}

/** Sandt, når databasen har flere sæt med nøglen, end vi allerede har fået bekræftet. */
async function fundetIDatabasen(noegle: string, erAktuel?: () => boolean): Promise<boolean> {
  kraevAktuel(erAktuel, true); // opslaget sker kun efter et sendt skrivekald
  const { antal } = await hentMinHandling(noegle);
  if (antal <= (bekraeftede.get(noegle) ?? 0)) return false;
  bekraeftede.set(noegle, antal);
  return true;
}

/** Den post, en handling gælder: nøglen i uafklarede. */
const maalFor = (c: Change) => `${c.art}:${c.subjektId}`;

function uafklaret(c: Change, noegle: string): UafklaretFejl {
  uafklarede.set(maalFor(c), noegle);
  return new UafklaretFejl(UAFKLARET);
}

/** Returnerer kun, når ændringen er fundet, og kalderen kan undvære svaret. */
async function efterTabtSvar(c: Change, noegle: string, erAktuel?: () => boolean): Promise<void> {
  if (FLERE_TRIN.has(c.art)) throw uafklaret(c, noegle);
  const fundet = await fundetIDatabasen(noegle, erAktuel).catch((e) => {
    kraevAktuel(erAktuel, true);
    console.warn('[redaktion] opslag efter tabt svar fejlede:', e);
    return false;
  });
  if (!fundet) throw uafklaret(c, noegle);
  if (!KLARER_SIG_UDEN_SVAR.has(c.art)) {
    throw new GemtUdenSvarFejl(GEMT_UDEN_SVAR, noegle);
  }
}

/** Ét skrivekald uden om `submitChange` (kvalitetsarket), med samme frist, opslag og fejltyper ved tabt svar. */
export async function etSkrivekald(byg: () => ReturnType<typeof supabase.rpc>, noegle: string) {
  const svar = await skrivekald(byg, noegle);
  if (!svar.tabt) return svar;
  if (await fundetIDatabasen(noegle).catch(() => false)) throw new GemtUdenSvarFejl(GEMT_UDEN_SVAR, noegle);
  throw new UafklaretFejl(UAFKLARET);
}

// En konflikt efter et uafklaret forsøg kan skyldes vores egen ændring: slå den gamle nøgle op.
async function kontrollerForrige(c: Change, besked: string, erAktuel?: () => boolean): Promise<void> {
  const maal = maalFor(c);
  const gammel = uafklarede.get(maal);
  if (!gammel || !/_AENDRET_IMENS/.test(besked)) return;
  if (!await fundetIDatabasen(gammel, erAktuel).catch(() => false)) return;
  uafklarede.delete(maal);
  // Koden bevares, så formularen viser forklaringen, hvor den ellers ville vise konflikten.
  throw Object.assign(new Error('Din forrige ændring blev gemt, selv om svaret gik tabt. Hent igen, og ret derfra.'), { code: 'PT409' });
}

export type SubmitValg = {
  dryRun: boolean;
  role?: string;
  // Én pr. brugerhandling; delskrivninger genbruger den. Et genforsøg efter `UafklaretFejl` skal bruge en ny nøgle,
  // ellers kan det første, sent landede kald få det andet til at ligne gemt.
  noegle?: string;
  erAktuel?: () => boolean; // falsk, når brugeren er skiftet
};
export type SubmitSvar =
  | { dryRun: true; call: RpcCall; direkte: boolean; noegle: string }
  | { dryRun: false; call: RpcCall; direkte: boolean; noegle: string; result: unknown; svarTabt?: true };

// dry-run: returnér det planlagte kald (UI viser fn+args). live: udfør via supabase.rpc.
// uploadMedia er særligt: bytes skal lande i Storage FØR RPC'en (Postgres-txn og Storage-upload
// kan ikke dele transaktion). Sker KUN når kaldet reelt går direkte (direkte===true, dvs. rolle
// redaktion) — falder changen igennem til red_suggest (ikke-redaktion) uploades intet, da
// forslags-laget ikke ejer nogen fil-bytes at pege på.
export async function submitChange(c: Change, opts: SubmitValg): Promise<SubmitSvar> {
  const call = planCall(c, opts.role);
  const direkte = call.fn !== 'red_suggest';
  // Arter der IKKE kan degradere til red_suggest — et forslag ville kvittere som sendt, men lyve.
  // UI'en skjuler typisk knapperne for ikke-redaktion (Redaktion.tsx); denne gate er den robuste,
  // ikke UI-afhængige grænse (fejler tydeligt fremfor at oprette et korrupt forslag m. falsk succes).
  // Søster til KRAEVER_GYLDIGT_KALD i planCall (samme per-art-invariant-mekanik).
  const IKKE_DEGRADERBAR: Record<string, string> = {
    // forslags-laget gemmer kun p_payload som jsonb — en rå File-værdi JSON-serialiserer til '{}'
    uploadMedia: 'Medieupload',
    erstatMediaFil: 'Medieupload', // bærer fil-bytes, samme fælde som uploadMedia
    sletPersonHelt: 'Fuld personsletning',
    rensNavnILog: 'Fjernelse af tekst fra ændringsloggen',
    daekKildetekst: 'Dækning af bogens tekst',
    kvitterPersonPurgeFil: 'Kvittering af filsletning',
    udrensMedia: 'Udrensning', // destruktiv + afhænger af de RETURNEREDE stier (spec §6)
    fortryd: 'Fortryd', // et "fortryd-forslag" er en tom kø-post der kvitteres, mens intet fortrydes
    narrativRecord: 'Narrativ-publicering',
    fortrydNarrativPublicering: 'Narrativ-publicering',
    retLaesefejl: 'Rettelse af læsefejl', // retter en kildepåstand på stedet; ikke et forslag
    // Godsredigering (#555): forslag er uden for POC (#128); en kø-post ville kvittere, mens intet ændres.
    opretEstate: 'Godsredigering', saetEstate: 'Godsredigering', sammenlaegEstate: 'Godsredigering', hoererUnder: 'Godsredigering', tilfoejEjerforhold: 'Godsredigering', retEjerforhold: 'Godsredigering',
    tilfoejEmbede: 'Embederedigering', retEmbede: 'Embederedigering', tilfoejNavneform: 'Skrivemåder af et slægtsnavn',
    placerSted: 'Kortplacering', placerGods: 'Kortplacering', // #602: et forslag ville kvittere, mens intet placeres
    opretSted: 'Stedredigering', retSted: 'Stedredigering', sammenlaegSted: 'Stedredigering',
    flytFaktaSted: 'Stedredigering', retNavneformDetalje: 'Stedredigering', sletSted: 'Stedredigering',
    opretPerson: 'Oprettelse af person', // #553: et forslag ville kvittere, mens ingen person oprettes
  };
  const gateNavn = IKKE_DEGRADERBAR[c.art];
  if (gateNavn && !direkte) {
    throw new Error(`${gateNavn} kræver redaktør-rettigheder — kan ikke sendes som forslag.`);
  }
  const noegle = opts.noegle ?? nyHandling();
  const { erAktuel } = opts;
  if (opts.dryRun) return { dryRun: true, call, direkte, noegle };
  // Sand, når et skrivekald i handlingen er sendt: her eller tidligere med samme nøgle.
  let sendt = harSendt(noegle);
  const upload = async (fil: Blob, sti: string) => {
    kraevAktuel(erAktuel, sendt);
    await performUpload(fil, sti);
  };
  if (c.art === 'erstatMediaFil') {
    // Bytes FØR RPC (idempotent på sha-stier, fase 3). Modsat upload er der ingen bekræft-fase:
    // rækken forbliver 'klar' hele vejen, og RPC'en re-registrerer varianterne selv.
    const p = c.payload || {};
    if (!p.file || !p.storagePath) throw new Error('Mangler fil eller sti til erstatning');
    const varianter = (p.varianter ?? []) as Array<{ file: Blob; storagePath: string }>;
    await upload(p.file as Blob, String(p.storagePath));
    await Promise.all(varianter.map((v) => upload(v.file, v.storagePath)));
  }
  if (c.art === 'uploadMedia') {
    const p = c.payload || {};
    if (!p.file || !p.storagePath) throw new Error('Mangler fil eller sti til upload');
    await upload(p.file as Blob, String(p.storagePath));
  }
  const fejlFra = (e: { message: string; code?: string; details?: string; hint?: string }) =>
    Object.assign(new Error(e.message), { code: e.code, details: e.details, hint: e.hint });
  // Forslag og personsletning har ingen tabt-svar-håndtering; alt andet, redaktøren skriver, slås op ved tabt svar.
  if (!direkte || RAA_FEJL.has(c.art)) {
    kraevAktuel(erAktuel, sendt);
    const kald = supabase.rpc(call.fn, call.args);
    const { data, error } = await (direkte ? medNoegle(kald, noegle) : kald);
    if (error) throw fejlFra(error);
    return { dryRun: false, call, direkte, noegle, result: data };
  }
  const svar = await skrivekald(() => supabase.rpc(call.fn, call.args), noegle, erAktuel, sendt);
  sendt = true;
  if (svar.tabt) {
    await efterTabtSvar(c, noegle, erAktuel);
    uafklarede.delete(maalFor(c));
    return { dryRun: false, call, direkte, noegle, result: undefined, svarTabt: true };
  }
  if (svar.error) {
    await kontrollerForrige(c, svar.error.message, erAktuel);
    throw fejlFra(svar.error);
  }
  const data = svar.data;
  if (c.art === 'uploadMedia') {
    // Billedstørrelser Slice B2: thumb+medium er selvstændige størrelsestrin (media_variant),
    // ikke en del af red_upload_media selv. Rækken forbliver 'kladde', indtil ALLE varianter
    // ligger i Storage og er registreret; ellers kan en variantfejl efterlade en ufuldstændig
    // 'klar'-række, som kladde-resume-flowet ikke kan reparere.
    const trin = async (byg: () => ReturnType<typeof supabase.rpc>) => {
      const s = await skrivekald(byg, noegle, erAktuel, sendt);
      if (s.tabt) throw uafklaret(c, noegle);
      if (s.error) throw new Error(s.error.message);
    };
    const varianter = (c.payload?.varianter ?? []) as Array<{
      tier: string; file: Blob; storagePath: string; mimeType: string; byteSize: number; bredde: number; hoejde: number;
    }>;
    await Promise.all(varianter.map(async (v) => {
      await upload(v.file, v.storagePath);
      await trin(() => supabase.rpc('red_registrer_media_variant', {
        p_media_id: data, p_tier: v.tier, p_storage_path: v.storagePath,
        p_mime: v.mimeType, p_byte_size: v.byteSize, p_bredde: v.bredde, p_hoejde: v.hoejde,
      }));
    }));
    await trin(() => supabase.rpc('red_bekraeft_media_upload', { p_media_id: data }));
  }
  uafklarede.delete(maalFor(c));
  return { dryRun: false, call, direkte, noegle, result: data };
}

// Genkender red_fortryd_change_set's B9-divergens-RAISE ("... afvist (brug force)").
// PORTERET fra mobilens redaktionWrite — hold i sync. Regex'en pinner IKKE mod den levende
// DB-tekst — kun mod testens hardkodede kopi; drifter schema.sql's RAISE-formulering,
// skal matchen opdateres her manuelt.
export function erFortrydKonflikt(rawMessage: string): boolean {
  return /afvist.*force/i.test(rawMessage);
}

/** Ændringen er fortrudt i forvejen (fx af et første forsøg, hvis svar gik tabt). */
export const erAlleredeFortrudt = (besked: string): boolean => /allerede fortrudt/i.test(besked);

/**
 * Fejlteksten for en fortrydelse, brugt af alle fortrydelser. Konflikten (`erFortrydKonflikt`) afgøres af kalderen først.
 * Siger teksten ikke, hvad databasen afviste (`FORTRYD_IKKE_HERFRA`), viser kalderen selv den rå besked ved siden af.
 */
export function fortrydFejlTekst(e: { message: string; code?: string }): string {
  if (erAlleredeFortrudt(e.message)) return 'Ændringen er allerede fortrudt.';
  const kendt = oversaetFejl(e.message);
  if (kendt !== e.message) return kendt;
  if (e.code === '23503') return 'Ændringen kan ikke fortrydes herfra, fordi andet bygger på den.';
  if (e.code === 'P0001') return FORTRYD_IKKE_HERFRA;
  return e.message;
}
export const FORTRYD_IKKE_HERFRA = 'Ændringen kan ikke fortrydes herfra.';

export type NarrativeRecordErrorState =
  | 'stale_state'
  | 'identity_required'
  | 'identity_conflict'
  | 'anchor_required'
  | 'derived_events'
  | 'illegal_transition'
  | 'dedicated_reversal_required'
  | 'legacy_drift'
  | 'person_delete_publication_history'
  | null;

export function narrativeRecordErrorState(message: string): NarrativeRecordErrorState {
  if (/NARRATIVE_RECORD_(STATE_STALE|PRESTATE_HASH_MISMATCH|PUBLICATION_STALE)/.test(message)) return 'stale_state';
  if (/NARRATIVE_RECORD_IDENTITY_REQUIRED/.test(message)) return 'identity_required';
  if (/NARRATIVE_RECORD_(IDENTITY_CONFLICT|IDENTITY_AMBIGUOUS)/.test(message)) return 'identity_conflict';
  if (/NARRATIVE_RECORD_ANCHOR_REQUIRED/.test(message)) return 'anchor_required';
  if (/NARRATIVE_RECORD_DERIVED_EVENTS_PRESENT/.test(message)) return 'derived_events';
  if (/NARRATIVE_RECORD_(TRANSITION_INVALID|PUBLISHED_REQUIRES_REVISION)/.test(message)) return 'illegal_transition';
  if (/NARRATIVE_RECORD_DEDICATED_REVERSAL_REQUIRED/.test(message)) return 'dedicated_reversal_required';
  if (/NARRATIVE_LEGACY_(BASELINE_DRIFT|PUBLICATION_PROJECTION_MISMATCH)/.test(message)) return 'legacy_drift';
  if (/NARRATIVE_PUBLICATION_HISTORY/.test(message)) return 'person_delete_publication_history';
  return null;
}

// red_ret_ocr_paastand's fejlkoder (decisions 2026-11-20). Rækkefølgen betyder intet: ingen kode er præfiks af en anden.
const PAASTAND_FEJL: [string, string][] = [
  ['PAASTAND_ROLLE_FORBUDT', 'Kræver redaktør-rettigheder.'],
  ['PAASTAND_DRIFT', 'Påstanden er ændret siden indlæsning. Genindlæs personen, før du retter.'],
  ['PAASTAND_IKKE_KILDEPAASTAND', 'Kun en importeret kildepåstand kan rettes som læsefejl — redigér din egen oplysning i stedet.'],
  ['PAASTAND_KILDE_DELT', 'Påstanden har flere kilder og kan ikke rettes som én kildes læsefejl.'],
  ['PAASTAND_FAKTATYPE_UGYLDIG', 'Denne slags oplysning kan ikke rettes som læsefejl.'],
  ['PAASTAND_BRUG_KVALITETSARK', 'Personen har et importanker — ret feltet i kvalitetsarket.'],
  ['PAASTAND_VAERDI_UGYLDIG', 'Den nye værdi er ugyldig.'],
  ['PAASTAND_VAERDI_UAENDRET', 'Værdien er uændret — intet at rette.'],
  ['PAASTAND_BINDING_BRYDES', 'Rettelsen ville bryde en bekræftet binding til bogen.'],
];

export type StrukturFejl = { kode: string | null; besked: string; details: string | null; hint: string | null };

export function strukturFejl(e: unknown): StrukturFejl {
  const { message, details, hint } = somObjekt(e);
  const besked = typeof message === 'string' ? message : String(e ?? '');
  const praefiks = /^([A-Z][A-Z0-9_]+): /.exec(besked);
  return {
    kode: praefiks?.[1] ?? null,
    besked: praefiks ? besked.slice(praefiks[0].length) : besked,
    details: typeof details === 'string' ? details : null,
    hint: typeof hint === 'string' ? hint : null,
  };
}

const STED_FEJL: Record<string, string> = {
  PLACE_DUBLET: 'Der findes allerede et sted med samme navn, type og forælder. Læg dem sammen i stedet.',
  PLACE_DETALJE_KONFLIKT: 'Detaljen kan ikke forenes med en eksisterende navneform.',
  PLACE_PLACER_MAAL_FOERST: 'Stedet, der forsvinder, har et punkt eller Wikidata-ID, som målet mangler.',
  PLACE_QID_KONFLIKT: "De to steder har forskellige Wikidata-ID'er. Afklar, hvilket der er rigtigt.",
  PLACE_HAR_HENVISNINGER: 'Stedet bruges et sted, som sammenlægningen ikke kan flytte (fx et mærke).',
  PLACE_EFTERKOMMER: 'Målet ligger under stedet, der skal forsvinde. Vælg et andet mål.',
  PLACE_SAMME: 'Vælg et andet sted end det, der lægges sammen.',
  PLACE_TYPE_KONFLIKT: 'Et sted med samme navn findes med en anden type. Vælg det, eller ret typen.',
  PLACE_DETALJE_INGEN: 'Navneformen har ingen detalje at rette.',
  PLACE_DETALJE_FOR_LANG: 'En detalje må højst have 200 tegn.',
  PLACE_7B_LAAST: 'Stedet, navneformen eller begivenheden er skrevet af en import, der stadig kan fortrydes. Fravælg den og prøv igen, eller vent.',
  PLACE_NAVN_TOMT: 'Stedet skal have et navn.',
  PLACE_TYPE_UGYLDIG: 'Stedtypen er ugyldig. Vælg en type fra listen.',
  PLACE_FORAELDER_UKENDT: 'Forælderen findes ikke længere. Vælg et andet sted som forælder.',
  PLACE_RELATIV: 'Stedet er en relativ henvisning. Vælg et konkret sted.',
  PLACE_PARENT_CYKEL: 'Forælderen ligger under stedet selv. Vælg en anden forælder.',
  PLACE_FORAELDER_DYB: 'Kæden af forældresteder er for lang. Vælg et sted med færre overordnede steder.',
  PLACE_FLERE_KANDIDATER: 'Flere steder har samme navn og forælder. Vælg det relevante sted i listen.',
  PLACE_DETALJE_UDEN_FORM: 'En detalje kræver en navneform.',
  PLACE_UKENDT: 'Stedet findes ikke længere. Genindlæs listen og vælg igen.',
  PLACE_FOR_MANGE_FAKTA: 'Højst 200 begivenheder kan flyttes ad gangen.',
  PLACE_NAVNEFORM_RELATIV: 'Navneformen er en relativ henvisning. Angiv en konkret navneform, eller lad feltet stå tomt.',
  PLACE_FAKTA_UKENDT: 'En eller flere begivenheder findes ikke længere. Genindlæs listen og vælg igen.',
  PLACE_NAVNEFORM_UKENDT: 'Navneformen findes ikke længere. Genindlæs stedets navneformer og vælg igen.',
  PLACE_DETALJE_UDENFOR_ORDLYD: 'Detaljen skal stå i navneformen. Vælg et udsnit af ordlyden.',
  PLACE_DETALJE_TOM: 'Detaljen er tom. Skriv en detalje, eller fjern den.',
  PLACE_NAVNEFORM_LAAST: 'Navneformen er koblet til en begivenhed. Flyt begivenheden til en anden navneform, før du ændrer teksten.',
};

// PostgREST/Postgres-fejl → dansk UI-tekst (spec §9). Fald tilbage til rå besked.
export function oversaetFejl(message: string): string {
  const { kode, besked } = strukturFejl(message);
  if (kode?.startsWith('NAVNEFORM_')) return besked.charAt(0).toUpperCase() + besked.slice(1) + '.'; // databasen forklarer selv
  if (kode?.startsWith('PLACE_') && kode !== 'PLACE_I_BRUG') {
    const forklaring = besked.trim();
    if (STED_FEJL[kode]) return STED_FEJL[kode];
    // En ukendt kode uden forklaring må aldrig give tom tekst.
    if (!forklaring) return 'Handlingen på stedet kunne ikke gennemføres.';
    return forklaring.charAt(0).toUpperCase() + forklaring.slice(1) + (/[.!?…)]$/.test(forklaring) ? '' : '.');
  }
  // #860 R39-56: personen blev spærret mellem forhåndsvisning og klik.
  const spaerring = sletSpaerringFraFejl(message);
  if (spaerring) return sletSpaerringFejlTekst(spaerring);
  switch (narrativeRecordErrorState(message)) {
    case 'stale_state': return 'Narrativet er ændret siden indlæsning. Genindlæs før du fortsætter.';
    case 'identity_required': return 'Kildeposten mangler en accepteret identitetsafgørelse for personen.';
    case 'identity_conflict': return 'Kildepostens accepterede identitet er tvetydig eller i konflikt.';
    case 'anchor_required': return 'Kildeposten mangler et accepteret kildeanker.';
    case 'derived_events': return 'Narrativet kan ikke ændres, fordi afledte hændelser stadig findes.';
    case 'illegal_transition': return 'Denne publiceringstilstand tillader ikke handlingen.';
    case 'dedicated_reversal_required': return 'Denne ændring skal fortrydes gennem den dedikerede publiceringshistorik.';
    case 'legacy_drift': return 'Overgangsbiografien afviger fra sit godkendte grundlag og kan ikke ændres her.';
    case 'person_delete_publication_history': return 'Personen kan ikke slettes, mens der findes narrativ-publiceringshistorik.';
  }
  // Review 37 R37C2-1: red_fortryd_change_set afviser et sæt, der selv er en fortrydelse (HistorikPanel skjuler knappen).
  if (message.includes('FORTRYD_AF_FORTRYDELSE')) return 'En fortrydelse kan ikke selv fortrydes. Gentag i stedet den oprindelige ændring.';
  // #783: en tekst i sættet er fjernet fra ændringsloggen før en fuld sletning.
  if (message.includes('FORTRYD_RENSET')) return 'Kan ikke fortrydes: en tekst i ændringen er fjernet fra loggen.';
  // #746: fortryd af fx en flytning til et sted, der siden er slettet; sletningen skal fortrydes først.
  if (message.includes('FORTRYD_DOED_LINK')) return 'Ændringen kan ikke fortrydes, fordi noget, den peger på, er slettet siden. Fortryd først sletningen.';
  // guard_relation_evidence_delete: fortryd af et tilføjet embede eller ejerforhold ville efterlade rettelsens påstand.
  if (/har evidens og kan ikke slettes direkte/.test(message)) return 'Den er rettet siden. Fortryd rettelsen først, eller fjern den i stedet for at fortryde.';
  if (/^Ukendt assertion\b/.test(message)) return 'Oplysningen findes ikke længere. Hent siden igen.';
  if (message.includes('LEVENDE_UGYLDIG')) return 'Vælg om personen er levende eller afdød.';
  if (message.includes('LEVENDE_UAENDRET')) return 'Personen har allerede den markering. Genindlæs siden for at se den aktuelle tilstand.';
  // Review 37 P11: den simple sletning afviser en person, der (nu) ikke er offentlig.
  const sletHelt = sletKraeverSletHelt(message);
  if (sletHelt) return sletKraeverSletHeltTekst(sletHelt);
  const paastand = PAASTAND_FEJL.find(([kode]) => message.includes(kode));
  if (paastand) return paastand[1];
  // Review 37 D5: fakta-, story- og OCR-RPC'erne afviser date_min > date_max (blok 2 og 3).
  if (message.includes('DATO_INTERVAL_OMVENDT')) return 'Datoerne er i forkert rækkefølge: den tidligste dato ligger efter den seneste.';
  // Review 37 D5b (blok 3): kun de kendte dato-kvalifikatorer (exact, before, after, between, about, floruit, …).
  if (message.includes('DATO_KVALIFIKATOR_UGYLDIG')) return 'Ukendt dato-kvalifikator — brug fx about, before, after, between eller floruit.';
  if (message.includes('VAABEN_EJER_UGYLDIG')) return 'Et våben kan kun høre til slægten eller en linje.';
  if (message.includes('VAABEN_UKENDT')) return 'Våbnet eller ejeren findes ikke.';
  if (message.includes('VAABENMAERKE_IKKE_KOBLET')) return 'Billedet er ikke tilknyttet våbnet — tilknyt det først.';
  // Review 37 S4 (blok 3): et billede afbilder kun en person, et gods, et våben, en linje, en familie eller et sted.
  if (message.includes('AFBILDET_RETNING_UGYLDIG')) return 'Et billede kan kun afbilde en person, et gods, et våben, en linje, en familie eller et sted.';
  // Review 37 S6 (ceremoni 1): red_suggest-lofterne.
  if (message.includes('FORSLAG_FOR_STORT')) return 'Forslaget er for stort — teksten må højst fylde 40.000 tegn (kilde og note 4.000).';
  // Billedtypen er en kontrolleret ordliste (vocab 'media_slags', spec 2026-11-25-media-slags-ordliste).
  if (message.includes('MEDIA_SLAGS_UKENDT')) return 'Ukendt billedtype — vælg portræt, våben, segl, medalje, gods eller dokument.';
  if (message.includes('FORSLAG_UKENDT_SUBJEKTTYPE')) return 'Forslaget gælder en ukendt slags ting og kan ikke gemmes.';
  // Godsfunktionerne (#471) kaster »KODE: forklaring på dansk« — vis forklaringen uden koden.
  const gods = godsFejlTekst(message);
  if (gods) return gods;
  const sammeSom = sammeSomFejlTekst(message);
  if (sammeSom) return sammeSom;
  // Kortredaktøren (#602): en fortrydelse, der ville slette et sted der stadig bruges, afvises ved commit
  // (PLACE_I_BRUG, 23503) — vis forklaringen uden koden.
  const kortFejl = /\b(?:PLACE_I_BRUG|KORTRED_[A-Z0-9_]+): ([^\n]+)/.exec(message);
  if (kortFejl) return kortFejl[1].charAt(0).toUpperCase() + kortFejl[1].slice(1) + (/[.)]$/.test(kortFejl[1]) ? '' : '.');
  if (message.includes('Navn er påkrævet')) return 'Personen skal have et navn.';
  if (/Ugyldigt køn/.test(message)) return 'Vælg køn blandt mand, kvinde eller ukendt.';
  if (/kun redaktion/i.test(message)) return 'Kræver redaktør-rettigheder.';
  if (/medie med samme indhold findes allerede/i.test(message)) return "Billedet findes allerede i biblioteket — brug 'Tilknyt eksisterende' i stedet.";
  if (/allerede tilknyttet dette subjekt/i.test(message)) return 'Mediet er allerede tilknyttet dette subjekt.';
  if (/kan kun erstatte filen på et klart medie/i.test(message)) return 'Filen kan kun erstattes på et klart medie.';
  if (/filen er identisk med den nuværende/i.test(message)) return 'Filen er identisk med den nuværende — ingen ændring.';
  if (/kan kun udrense et fjernet medie/i.test(message)) return 'Mediet skal først fjernes (papirkurven), før det kan udrenses.';
  if (/har tilknytninger og kan ikke udrenses/i.test(message)) return 'Mediet har tilknytninger — fjern dem, før det udrenses.';
  if (/nævnt i narrativer og kan ikke udrenses/i.test(message)) return 'Mediet er nævnt i narrativer — redigér omtalerne ud, før det udrenses.';
  if (/ikke tilknyttet personen/i.test(message)) return 'Mediet er ikke tilknyttet personen — tilknyt det først.';
  if (/har rettighedsdokumentation \(fakta\) og kan ikke udrenses/i.test(message)) return 'Mediet har rettighedsdokumentation — fjern den, før det udrenses.';
  if (/er subjekt for en story og kan ikke udrenses/i.test(message)) return 'Mediet bruges som subjekt for en story — flyt eller slet storyen, før det udrenses.';
  if (/har et tilknyttet narrativ og kan ikke udrenses/i.test(message)) return 'Mediet har et tilknyttet narrativ — slet narrativet, før det udrenses.';
  if (/har noter og kan ikke udrenses/i.test(message)) return 'Mediet har noter — fjern dem, før det udrenses.';
  if (/har forslag i kø og kan ikke udrenses/i.test(message)) return 'Mediet har forslag i kø — afvis eller godkend dem, før det udrenses.';
  if (/kunne ikke udrenses.*tilstanden ændrede sig undervejs/i.test(message)) return 'Mediet kunne ikke udrenses, fordi tilstanden ændrede sig undervejs — prøv igen.';
  if (/media\s+\S+\s+findes ikke/i.test(message)) return 'Mediet findes ikke længere — det er formentlig allerede slettet af en anden redaktør.';
  if (/storage-sti er påkrævet/i.test(message)) return 'Der mangler en storage-sti til filen.';
  if (/sha256 er påkrævet/i.test(message)) return 'Der mangler en sha256-værdi for filen.';
  if (/duplicate key|unique/i.test(message)) return 'Findes allerede.';
  if (/not configured|ikke konfigureret/i.test(message)) return 'Ingen forbindelse til basen.';
  if (/kan kun genoprette et fjernet medie/i.test(message)) return 'Mediet kan kun genoprettes, når det er fjernet.';
  if (/slags kan ikke ryddes/i.test(message)) return 'Slags kan ikke ryddes.';
  if (/afbildet skal gå person.*media|person kan ikke stå på objekt-siden|gdpr-gating/i.test(message)) {
    return 'En person skal stå på subjekt-siden ved billedtilknytning.';
  }
  return message;
}
