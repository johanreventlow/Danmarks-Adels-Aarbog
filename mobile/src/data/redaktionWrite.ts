// Oversætter en UI-redigering ("change") til ét RPC-kald mod skrive-laget (Task 3–6).
// Ren build-funktion (buildRpcCall) er netværksfri og unit-testes; submitChange udfører.
// (mediaUpload.ts importeres dynamisk i submitChange, ikke statisk her — den rører native
// device-API'er (billedvælger/filsystem) som ellers ville kræve jest-mocks for HELE denne fil,
// selv i tests der kun øver buildRpcCall's rene logik.)
import { supabase } from '../lib/supabase';
import { GemtUdenSvarFejl, hentMinHandling, medNoegle, nyHandling } from './handling';
import { datoGraenserFor, godsFejlTekst, sammeSomFejlTekst, sletKraeverSletHelt, sletKraeverSletHeltTekst, sletSpaerringFejlTekst, sletSpaerringFraFejl } from '@daa/core';

// felt → fact.faktatype. koen er BEVIDST udeladt: arbejdsværdi på person, ikke et fact.
// daab/begravelse/floruit/naturalisering er del af rygraden og lå allerede i DB (loaderen
// skriver dem fra extraction — se load_daa.R:298-299), men var utilgængelige i redaktions-UI
// før denne udvidelse (dato-analyse fund #5, docs/plan-1939-produktionsklar.md Wave 3).
export const FELT_FAKTATYPE: Record<string, string> = {
  navn: 'navn', foedenavn: 'fødenavn', foedt: 'fødsel', doed: 'død', titel: 'titel', // fødenavn: #401
  daab: 'dåb', begravelse: 'begravelse', floruit: 'floruit', naturalisering: 'naturalisering',
  overhoved: 'overhoved', // præsensliste-anker: 'II linje, 1. gren' (spec 2026-07-22 §4)
  // #558 (spejl af web): lå i prod fra importen, men blev kasseret af evidens-læsningen, fordi de manglede her.
  dekoration: 'dekoration', doedsaarsag: 'dødsårsag', klosterindgang: 'klosterindgang', tilnavn: 'tilnavn', adling: 'adling',
};
const DATE_FELT = new Set(['foedt', 'doed', 'daab', 'begravelse', 'floruit', 'naturalisering']);

// #558: felter, hvis værdi er en tekst (fx ordenens navn), og som KAN have en valgfri dato ved siden af. Teksten går i
// p_vaerdi, datoen i p_date_raw — modsat DATE_FELT, hvor værdien selv er datoen. Tilnavn har ingen dato.
export const TEKST_DATO_FELT = new Set(['dekoration', 'doedsaarsag', 'klosterindgang', 'adling']);
// Flere ordener er separate fakta: en ny dekoration oprettes altid med red_opret_fakta (red_upsert_fakta ville
// overskrive den viste orden). De øvrige fire har højst ét fakta; skærmen tilbyder dem kun, når personen mangler dem.
export const MANGE_FELT = new Set(['dekoration']);
// Rækkefølge og etiketter som web's EKSTRA_FELT_DEFS.
export const EKSTRA_FELT_DEFS: [string, string][] = [
  ['dekoration', 'Orden/dekoration'], ['tilnavn', 'Tilnavn'], ['adling', 'Adling'],
  ['klosterindgang', 'Klosterindgang'], ['doedsaarsag', 'Dødsårsag'],
];

// Datoen ved et tekst-dato-felt (payload.dateRaw). Tom dato sender intet: ved redigering beholder databasen så den
// gamle dato og dens grænser; en uændret dato sendes igen og taber derfor aldrig noget. Teksten bliver aldrig p_date_raw.
function tekstDatoArgs(c: Change): Record<string, unknown> {
  if (!c.felt || !TEKST_DATO_FELT.has(c.felt)) return {};
  const raw = typeof c.payload?.dateRaw === 'string' ? c.payload.dateRaw.trim() : '';
  return raw ? datoArgs(c.felt, raw) : {};
}

// #564: en datotekst sendes med de grænser, core's datoGraenserFor læser (samme læser som web og databasens
// derive_date_info). Forstår læseren ikke teksten (fx »s.å.«), sendes den uden grænser. Uden grænser falder en
// redaktørs dato ud af »på denne dag«, og red_edit_oplysning ville gemme NULL-grænser for en ændret dato.
function datoArgs(felt: string, raw: string): Record<string, unknown> {
  const g = datoGraenserFor(raw, felt);
  if (!g) return { p_date_raw: raw };
  return { p_date_raw: raw, p_date_min: g.min, p_date_max: g.max, p_date_qualifier: g.qualifier };
}

// »Opret person«: fødslens/dødens tekst (p_foedt_raw/p_doed_raw) og, når læseren forstår den, grænserne.
function opretPersonDatoArgs(args: Record<string, unknown>, felt: 'foedt' | 'doed', raw: string): void {
  args[`p_${felt}_raw`] = raw;
  const g = datoGraenserFor(raw, felt);
  if (!g) return;
  args[`p_${felt}_date_min`] = g.min;
  args[`p_${felt}_date_max`] = g.max;
  args[`p_${felt}_date_qualifier`] = g.qualifier;
}

export type Change = {
  art: 'fakta' | 'narrativ' | 'relation' | 'gods' | 'hverv'
     | 'redigerOplysning' | 'sletOplysning' | 'setKonklusion' | 'setPrivat' | 'sletPerson'
     | 'tilfoejOplysning' | 'opretFakta' | 'sletRelation' | 'tilfoejRelation' | 'tilfoejEjerforhold' | 'tilfoejEmbede'
     | 'opretUnion' | 'tilfoejBarn' | 'setFamilieKonfidens' | 'sletFamilieLink'
     | 'setFamilieType' | 'flytBarn'
     | 'sammeSom' | 'fjernSammeSom' // redaktionel identitets-sammenkædning (samme_som)
     | 'ikkeSammeSom' | 'fjernIkkeSammeSom' // persisteret identitets-afvisning (tværudgave §4)
     | 'foraeldrePaastand' | 'vaelgForaeldre' // konkurrerende forældrefamilie-påstande (Problem 2)
     | 'markerForaeldreUkendt' // "forældre ukendt"-markering (docs/reviews/25); fjern = 'tilbagetraekFakta'
     | 'tilbagetraekFakta' // tilbagetræk et fakta-slots konklusion (fjern markering korrekt — review 26 HIGH 2)
     | 'opretPerson' | 'opretEstate' | 'opretKilde' | 'opretOrganisation' | 'fortryd'
     | 'haendelseStatus'
     | 'opretStory' | 'redigerStory' | 'setStoryStatus' | 'sletStory' | 'setStoryKilder'
     | 'setFeedPin' | 'fjernFeedPin'
     | 'uploadMedia' // mediehåndtering Slice 0g — redaktør-upload (portræt/objekt-foto)
     | 'opdaterMedia' | 'genopretMedia' | 'mediaRettigheder' // fase 1 filside
     | 'tilknytMedia' // fase 2 — genbrug eksisterende medie på person/objekt
     | 'fjernMedia' // Slice 0h — blødt fjern (upload_status='fjernet'); unlink går via sletRelation
     | 'erstatMediaFil' | 'udrensMedia' | 'saetPortraet'
     | 'flytFaktaSted' // #775: skift ét faktums sted fra personsiden (red_flyt_fakta_sted; ingen kilde)
     | 'narrativRecord'; // #152: eneste mobile person/DAA-vej ved contract v2
  subjektType: string;
  subjektId: string;
  assertionId?: string;
  factId?: string;
  relationId?: string;
  mediaId?: string;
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
  payload?: Record<string, unknown>;
  recordKey?: string;
  expectedStateSha256?: string;
};

export type RpcCall = { fn: string; args: Record<string, unknown> };

export function buildPersonNarrativeRecordUpsertCall(input: {
  personId: string; sourceId: number; recordKey: string; tekst: string; privat: boolean; expectedStateSha256: string;
}): RpcCall | null {
  const personId = parsePostgresBigintId(input.personId);
  if (personId == null || !Number.isSafeInteger(input.sourceId) || input.sourceId <= 0
      || !input.recordKey.trim() || !input.expectedStateSha256.trim()) return null;
  return { fn: 'red_upsert_person_narrative_record', args: {
    p_person_id: personId, p_source_id: input.sourceId, p_record_key: input.recordKey,
    p_tekst: input.tekst, p_privat: input.privat, p_expected_state_sha256: input.expectedStateSha256,
  } };
}

function parsePostgresBigintId(value: unknown): number | string | null {
  const raw = typeof value === 'number' ? String(value) : typeof value === 'string' ? value.trim() : '';
  if (!/^[1-9][0-9]*$/.test(raw) || raw.length > 19 || (raw.length === 19 && raw > '9223372036854775807')) return null;
  const id = Number(raw);
  return Number.isSafeInteger(id) ? id : raw;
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

export function buildRpcCall(c: Change): RpcCall | null {
  const sid = Number(c.subjektId);
  const aid = c.assertionId != null ? Number(c.assertionId) : null;
  if (c.art === 'narrativRecord') {
    if (c.subjektType !== 'person' || c.recordKey == null || c.expectedStateSha256 == null
        || typeof c.payload?.sourceId !== 'number' || typeof c.vaerdi !== 'string') return null;
    return buildPersonNarrativeRecordUpsertCall({ personId: c.subjektId, sourceId: c.payload.sourceId,
      recordKey: c.recordKey, tekst: c.vaerdi, privat: Boolean(c.payload.privat), expectedStateSha256: c.expectedStateSha256 });
  }
  if (c.art === 'flytFaktaSted') {
    const p = c.payload || {};
    const til = parsePostgresBigintId(p.tilId);
    const ids = Array.isArray(p.factIds) ? p.factIds : null;
    if (til == null || !ids || ids.length === 0 || ids.length > 200) return null;
    const fakta = ids.map(parsePostgresBigintId);
    if (fakta.includes(null)) return null;
    return { fn: 'red_flyt_fakta_sted', args: { p_fact_ids: fakta, p_til: til, p_navneform: p.navneform ?? null, p_detalje: p.detalje ?? null } };
  }
  if (c.art === 'haendelseStatus') {
    if (c.haendelseId == null || !Number.isFinite(c.haendelseId) || !c.status || !['kandidat','interessant','skjult'].includes(c.status)) return null;
    return { fn: 'red_set_haendelse_status', args: { p_haendelse_id: c.haendelseId, p_status: c.status } };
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
    if (c.storyId == null || !Number.isFinite(c.storyId)) return null;
    return { fn: 'red_slet_story', args: { p_story_id: c.storyId } };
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
  if (c.art === 'fortryd') {
    const csId = c.payload?.changeSetId;
    if (csId == null) return null;
    return { fn: 'red_fortryd_change_set',
             args: { p_change_set_id: Number(csId), p_force: Boolean(c.payload?.force) } };
  }
  if (c.art === 'redigerOplysning') {
    if (aid == null) return null;
    const args: Record<string, unknown> = { p_assertion_id: aid, p_vaerdi: c.vaerdi };
    if (c.felt && DATE_FELT.has(c.felt) && c.vaerdi != null) Object.assign(args, datoArgs(c.felt, String(c.vaerdi)));
    Object.assign(args, tekstDatoArgs(c));
    if (c.kildeFritekst != null) args.p_kilde_fritekst = c.kildeFritekst;
    return { fn: 'red_edit_oplysning', args };
  }
  if (c.art === 'sletOplysning') {
    if (aid == null) return null;
    return { fn: 'red_slet_oplysning', args: { p_assertion_id: aid } };
  }
  if (c.art === 'setPrivat') {
    return { fn: 'red_set_privat', args: { p_person_id: sid, p_privat: Boolean(c.payload?.privat) } };
  }
  if (c.art === 'sletPerson') {
    return { fn: 'red_slet_person', args: { p_person_id: sid } };
  }
  // Operation A: tilføj oplysning til EKSISTERENDE fact (fact-målrettet, fact-kardinalitet).
  if (c.art === 'tilfoejOplysning') {
    const fid = c.factId != null ? Number(c.factId) : null;
    if (fid == null) return null;
    const args: Record<string, unknown> = { p_fact_id: fid, p_vaerdi: c.vaerdi };
    if (c.felt && DATE_FELT.has(c.felt) && c.vaerdi != null) Object.assign(args, datoArgs(c.felt, String(c.vaerdi)));
    Object.assign(args, tekstDatoArgs(c));
    if (c.kildeFritekst != null) args.p_kilde_fritekst = c.kildeFritekst;
    return { fn: 'red_tilfoej_oplysning', args };
  }
  // Operation B: opret NYT distinkt fact (fx ny titel).
  if (c.art === 'opretFakta' && c.felt && FELT_FAKTATYPE[c.felt]) {
    const args: Record<string, unknown> = {
      p_subjekt_type: c.subjektType, p_subjekt_id: sid,
      p_faktatype: FELT_FAKTATYPE[c.felt], p_vaerdi: c.vaerdi,
    };
    if (DATE_FELT.has(c.felt) && c.vaerdi != null) Object.assign(args, datoArgs(c.felt, String(c.vaerdi)));
    Object.assign(args, tekstDatoArgs(c));
    if (c.kildeFritekst != null) args.p_kilde_fritekst = c.kildeFritekst;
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
    if (DATE_FELT.has(c.felt) && c.vaerdi != null) Object.assign(args, datoArgs(c.felt, String(c.vaerdi)));
    Object.assign(args, tekstDatoArgs(c));
    if (c.kildeFritekst != null) args.p_kilde_fritekst = c.kildeFritekst;
    return { fn: 'red_upsert_fakta', args };
  }
  // "Forældre ukendt"-markering (docs/reviews/25): find-or-create ét fact pr. person via
  // red_upsert_fakta (re-markering opdaterer grad+kilde på samme slot). Grad = c.vaerdi
  // ('forælder ukendt' | 'ingen forbindelse angivet'); kilde = proveniens. Skriver ALDRIG en kant.
  if (c.art === 'markerForaeldreUkendt') {
    if (!c.vaerdi) return null;
    return { fn: 'red_upsert_fakta', args: {
      p_subjekt_type: 'person', p_subjekt_id: sid,
      p_faktatype: 'forældre_ukendt', p_vaerdi: c.vaerdi,
      p_kilde_fritekst: c.kildeFritekst ?? null } };
  }
  // FJERN markering: tilbagetræk fakta-slottets konklusion (status → 'tilbagetrukket'). IKKE
  // sletOplysning — den re-peger til ældste påstand og genopliver markeringen efter Opdatér (HIGH 2).
  if (c.art === 'tilbagetraekFakta') {
    const raw = (c.factId ?? '').trim();
    const fid = raw === '' ? NaN : Number(raw); // Number('')===0 → afvis tom/blank eksplicit
    if (!Number.isFinite(fid)) return null; // afvis "", "x", NaN — ikke kun null
    return { fn: 'red_tilbagetraek_fakta', args: { p_fact_id: fid } };
  }
  if (c.art === 'narrativ') {
    // Personens legacy-vej skal være eksplicit capability v1. Uden markøren
    // kan en v2-readfejl aldrig degradere til red_upsert_narrativ.
    if (c.subjektType === 'person' && c.payload?.narrativeRecordContractVersion !== 1) return null;
    // p_source_id = null når editoren ikke har en aktiv kilde (aktivSourceId kan være null) —
    // som web: den kildeløse narrativ-række. Et tidligere `?? 1` skrev lydløst teksten ind som
    // kilde 1's narrativ, dvs. til en anden række end den redaktøren redigerede.
    return { fn: 'red_upsert_narrativ', args: {
      p_subjekt_type: c.subjektType, p_subjekt_id: sid, p_tekst: c.vaerdi,
      p_privat: Boolean(c.payload?.privat),
      p_source_id: (c.payload?.sourceId as number | null | undefined) ?? null,
      p_side: (c.payload?.side as string | null | undefined) ?? null } };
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
  if (c.art === 'tilfoejEmbede') {
    // #552: et nyt hverv med kilde og bogens ord (red_tilfoej_embede). Spejler web.
    const p = c.payload || {};
    const person = parsePostgresBigintId(c.subjektId);
    const organisation = parsePostgresBigintId(p.organisationId);
    const kilde = parsePostgresBigintId(p.sourceId);
    const [rolle, periode, side, citat] = [p.rolle, p.periodeRaw, p.sideTrykt, p.citat].map((v) => (typeof v === 'string' ? v.trim() : ''));
    if (person == null || organisation == null || kilde == null || !rolle || !citat) return null;
    return { fn: 'red_tilfoej_embede', args: { p_person_id: person, p_organisation_id: organisation, p_rolle: rolle,
      p_periode_raw: periode || null, p_naevnt_som: p.naevntSom === true, p_source_id: kilde, p_side_trykt: side || null, p_citat: citat } };
  }
  if (c.art === 'sletRelation') {
    const rid = parsePostgresBigintId(c.relationId);
    if (rid == null) return null;
    return { fn: 'red_slet_relation', args: { p_relation_id: rid } };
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
  if (c.art === 'setFamilieKonfidens') { const b = famLinkBase(c); if (!b) return null;
    return { fn: 'red_set_familie_konfidens', args: { ...b, p_konfidens: c.konfidens ?? null } }; }
  if (c.art === 'sletFamilieLink') { const b = famLinkBase(c); if (!b) return null;
    return { fn: 'red_slet_familie_link', args: b }; }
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
    if (c.relationId == null) return null;
    return { fn: 'red_fjern_samme_som', args: { p_relation_id: Number(c.relationId) } };
  }
  if (c.art === 'ikkeSammeSom') {
    const p = c.payload || {};
    if (p.aId == null || p.bId == null) return null;
    return { fn: 'red_ikke_samme_som', args: { p_a: Number(p.aId), p_b: Number(p.bId) } };
  }
  if (c.art === 'fjernIkkeSammeSom') {
    if (c.relationId == null) return null;
    return { fn: 'red_fjern_ikke_samme_som', args: { p_relation_id: Number(c.relationId) } };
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
  if (c.art === 'opretPerson') {
    const p = c.payload || {};
    if (!p.navn) return null;
    const args: Record<string, unknown> = { p_navn: p.navn };
    if (p.koen != null) args.p_koen = p.koen;
    if (p.levende != null) args.p_levende = p.levende;
    if (p.foedtRaw) opretPersonDatoArgs(args, 'foedt', String(p.foedtRaw));
    if (p.doedRaw) opretPersonDatoArgs(args, 'doed', String(p.doedRaw));
    if (p.titelRaw) args.p_titel_raw = p.titelRaw;
    return { fn: 'red_opret_person', args };
  }
  if (c.art === 'opretEstate') {
    const p = c.payload || {};
    if (!p.navn) return null;
    const args: Record<string, unknown> = { p_navn: p.navn };
    if (p.slags) args.p_slags = p.slags;
    if (p.stedId != null) args.p_sted_id = Number(p.stedId);
    return { fn: 'red_opret_estate', args };
  }
  if (c.art === 'opretKilde') {
    const p = c.payload || {};
    if (!p.titel) return null;
    // Tom tekst → null: OpretSheet sender udgave.trim() (kan være ''), og red_opret_kilde gemmer '' ordret.
    // Før review 37 M10 blev tomme felter udeladt (DB-default null); web's UI sender selv `|| null`.
    return { fn: 'red_opret_kilde', args: {
      p_titel: p.titel, p_slags: (p.slags as string | null | undefined) || null,
      p_udgave: (p.udgave as string | null | undefined) || null,
      p_ekstern: Boolean(p.ekstern ?? false),
      p_aar: (p.aar as number | null | undefined) ?? null } };
  }
  if (c.art === 'opretOrganisation') {
    const p = c.payload || {};
    if (!p.navn) return null;
    const args: Record<string, unknown> = { p_navn: p.navn };
    if (p.slags) args.p_slags = p.slags;
    return { fn: 'red_opret_organisation', args };
  }
  // Portræt (p_afbildet_person_id) ELLER objekt-foto (p_objekt_type/p_objekt_id) — aldrig
  // begge (red_upload_media/red_relation håndhæver dette server-side, GDPR-invarianten).
  // p_titel er PÅKRÆVET af RPC'en (intet DEFAULT) — payload skal altid sætte et.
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
    const tilladteMaal = new Set(['person', 'estate', 'coat_of_arms', 'lineage']);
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
  // Blødt fjern (Slice 0h): sætter upload_status='fjernet', rører aldrig Storage-bytes eller
  // relationen. At AFKOBLE et billede fra én person (uden at slette det andre steder) er derimod
  // bare en almindelig 'sletRelation' på den specifikke afbildet-relation (håndteret ovenfor).
  if (c.art === 'fjernMedia') {
    const mediaId = parsePostgresBigintId(c.mediaId);
    if (mediaId == null) return null;
    return { fn: 'red_fjern_media', args: { p_media_id: mediaId } };
  }
  // Fase 4 (M4): URI-referencer bruges kun til klient-upload. RPC'en modtager udelukkende
  // metadata, så hverken localUri eller variantens uri kan lække ind i JSON-argumenterne.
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

// Et skrivekald uden svar må ikke låse forhåndsvisningen. Et senere svar ignoreres. Fristen er over databasens egen
// grænse på 2 minutter, så et svar fra databasen når frem, før vi opgiver. En upload får mere tid.
export const SKRIVE_GRAENSE_MS = 130_000;
export const UPLOAD_GRAENSE_MS = 180_000;
export function medTidsgraense<T>(kald: PromiseLike<T>, graenseMs: number = SKRIVE_GRAENSE_MS): Promise<T> {
  let timer: ReturnType<typeof setTimeout>;
  const graense = new Promise<never>((_, afvis) => { timer = setTimeout(() => afvis(new Error(INTET_SVAR)), graenseMs); });
  return Promise.race([Promise.resolve(kald), graense]).finally(() => clearTimeout(timer));
}

// --- Tabt svar ved oprettelse (#860 R39-02) ---
// Ét skrivekald, der lægger noget nyt i databasen (en post, en oplysning eller en påstand), hver gang det sendes. Hver RPC åbner selv et ændringssæt, så nøglen kan slås op.
// Hverv og ejerforhold er ikke med: databasen afviser selv den samme række to gange. Flertrinskald er ikke med: ét fundet sæt
// siger ikke, at resten nåede frem.
const OPRETTER = new Set<Change['art']>([
  'opretPerson', 'opretEstate', 'opretKilde', 'opretOrganisation', 'opretStory', 'opretFakta', 'tilfoejOplysning',
  'opretUnion', 'tilfoejBarn', 'tilfoejRelation', 'foraeldrePaastand', 'fakta', 'markerForaeldreUkendt', 'redigerOplysning',
]);
// Kalderen skal bruge det nye id. Personens kan læses af opslaget; historier og kilder er ikke poster i historikken.
const KRAEVER_ID = new Set<Change['art']>(['opretPerson', 'opretKilde', 'opretStory']);
const GEMT_UDEN_SVAR = 'Det er gemt, men svaret gik tabt. Luk, og find det på siden i stedet for at oprette det igen.';
const FORRIGE_GEMT = 'Dit forrige forsøg blev gemt, selv om svaret gik tabt. Der er ikke gemt noget nyt nu. Luk, og se efter på siden.';

// Kald (funktion + indhold) → nøglen fra et forsøg uden svar. En ny post har intet id at slå op på, og registret ligger her og
// ikke i arket, fordi redaktøren kan lukke arket og trykke »Opret« igen. Samme indhold genbruger nøglen (web tager en ny): så
// dækker ét opslag alle tidligere forsøg, også et, der først lander senere.
const uafklarede = new Map<string, string>();
export const nulstilUafklarede = () => uafklarede.clear(); // til tests

// Kaldet kan være nået frem: forbindelsen røg (0, også midt i svaret, hvor enhedens fejltekst er en anden end NETFEJL), eller
// gatewayen svarede i stedet for databasen. Databasens egne fejl har altid en kode. Spejler webs erTabt.
function erTabt(error: { code?: string }, status: number | undefined): boolean {
  return !error.code && status != null && (status === 0 || status === 502 || status === 503 || status === 504 || (status >= 520 && status <= 599));
}

/** `null` = ikke gemt. Ellers er kaldet gemt, og `id` er den nye posts, når opslaget entydigt giver den. Kaster, når det er uvist. */
async function findGemt(c: Change, noegle: string): Promise<{ id: number | undefined } | null> {
  const { saet, antal } = await hentMinHandling(noegle);
  // Et fortrudt forsøg er ikke gemt: redaktøren vil have det igen.
  const gaeldende = saet.filter((s) => s.reverteret_af == null);
  if (antal === 0 || (saet.length > 0 && gaeldende.length === 0)) return null;
  const personer = gaeldende.length === 1 ? gaeldende[0].poster.filter((p) => p.type === 'person') : [];
  return { id: c.art === 'opretPerson' && personer.length === 1 ? Number(personer[0].id) : undefined };
}

// dry-run: returnér det planlagte kald (UI viser fn+args). live: udfør via supabase.rpc.
// uploadMedia er særligt: bytes skal lande i Storage FØR RPC'en (Postgres-txn og Storage-upload
// kan ikke dele transaktion, jf. planens to-fase-upload). Sker KUN i LIVE — dry-run rører hverken
// Storage eller basen, ellers ville "Forhåndsvis" efterlade en rigtig fil i den private bucket.
// red_upload_media opretter ALTID rækken som upload_status='kladde' (schema-default); først når
// bytes reelt ligger i Storage (lige udført ovenfor) er det sandt at bekræfte 'klar' — derfor et
// eksplicit andet RPC-kald bagefter, ikke en del af red_upload_media selv.
export async function submitChange(
  c: Change,
  opts: { dryRun: boolean; noegle?: string }, // noegle: når kaldet er en del af en større handling
  deps: { performUpload?: (localUri: string, storagePath: string, mimeType: string) => Promise<void> } = {},
) {
  const call = buildRpcCall(c);
  if (!call) throw new Error(`Kan ikke bygge RPC-kald for art=${c.art} felt=${c.felt}`);
  if (opts.dryRun) return { dryRun: true as const, call };
  if (!supabase) throw new Error('Supabase ikke konfigureret');
  const client = supabase; // narrowing overlever ikke ind i closures nedenfor (Promise.all/map)
  let upload: ((localUri: string, storagePath: string, mimeType: string) => Promise<void>) | null = null;
  const hentUpload = async () => {
    const udfoer = deps.performUpload ?? (await import('../lib/mediaUpload')).performUpload;
    return (localUri: string, storagePath: string, mimeType: string) => medTidsgraense(udfoer(localUri, storagePath, mimeType), UPLOAD_GRAENSE_MS);
  };
  if (c.art === 'erstatMediaFil') {
    const p = c.payload || {};
    if (!p.localUri || !p.storagePath) throw new Error('Mangler lokal fil eller sti til erstatning');
    upload = await hentUpload();
    await upload(String(p.localUri), String(p.storagePath), String(p.mimeType ?? 'application/octet-stream'));
    const varianter = (p.varianter ?? []) as Array<{ uri: string; storagePath: string; mimeType: string }>;
    for (const v of varianter) await upload(v.uri, v.storagePath, v.mimeType);
  }
  if (c.art === 'uploadMedia') {
    const p = c.payload || {};
    if (!p.localUri || !p.storagePath) throw new Error('Mangler lokal fil eller sti til upload');
    upload = await hentUpload();
    await upload(String(p.localUri), String(p.storagePath), String(p.mimeType ?? 'application/octet-stream'));
  }
  const maal = OPRETTER.has(c.art) && call.fn !== 'red_set_koen' ? `${call.fn} ${JSON.stringify(call.args)}` : null;
  const tidligere = maal === null ? undefined : uafklarede.get(maal);
  const noegle = tidligere ?? opts.noegle ?? nyHandling();
  if (tidligere) {
    const fundet = await findGemt(c, tidligere).catch(() => { throw new Error(INTET_SVAR); });
    if (fundet) {
      // Sig det, og send intet: posten kan være ændret eller slettet siden. Nøglen glemmes, så et bevidst nyt tryk virker.
      uafklarede.delete(maal!);
      throw new GemtUdenSvarFejl(FORRIGE_GEMT);
    }
  }
  const svar = await medTidsgraense(medNoegle(client.rpc(call.fn, call.args), noegle))
    .catch((e: unknown) => ({ data: null, error: { message: e instanceof Error ? e.message : String(e), code: undefined }, status: undefined }));
  const { data } = svar;
  if (svar.error) {
    const tabt = erTabt(svar.error, svar.status) || (!svar.error.code && erUafklaret(svar.error.message));
    if (tabt && maal !== null) {
      uafklarede.set(maal, noegle);
      const fundet = await findGemt(c, noegle).catch(() => null);
      if (fundet) {
        // Nøglen bliver stående: et nyt tryk får besked i stedet for en dublet.
        if (KRAEVER_ID.has(c.art) && fundet.id === undefined) throw new GemtUdenSvarFejl(GEMT_UDEN_SVAR);
        uafklarede.delete(maal);
        return { dryRun: false as const, call, result: fundet.id as unknown };
      }
    }
    throw tabt ? new Error(INTET_SVAR) : Object.assign(new Error(svar.error.message), { code: svar.error.code });
  }
  if (maal !== null) uafklarede.delete(maal);
  if (c.art === 'uploadMedia') {
    // Billedstørrelser Slice B2: thumb+medium er selvstændige størrelsestrin (§ media_variant),
    // ikke en del af red_upload_media selv. Bevar 'kladde', indtil alle varianter er uploadet
    // og registreret, så en fejl fortsat kan repareres af det eksisterende resume-flow.
    const varianter = (c.payload?.varianter ?? []) as Array<{
      tier: string; uri: string; storagePath: string; mimeType: string; byteSize: number; bredde: number; hoejde: number;
    }>;
    await Promise.all(varianter.map(async (v) => {
      await upload!(v.uri, v.storagePath, v.mimeType);
      const { error: variantError, status: variantStatus } = await medTidsgraense(medNoegle(client.rpc('red_registrer_media_variant', {
        p_media_id: data, p_tier: v.tier, p_storage_path: v.storagePath,
        p_mime: v.mimeType, p_byte_size: v.byteSize, p_bredde: v.bredde, p_hoejde: v.hoejde,
      }), noegle));
      if (variantError) throw new Error(erTabt(variantError, variantStatus) ? INTET_SVAR : variantError.message);
    }));
    const { error: bekraeftError, status: bekraeftStatus } = await medTidsgraense(medNoegle(client.rpc('red_bekraeft_media_upload', { p_media_id: data }), noegle));
    if (bekraeftError) throw new Error(erTabt(bekraeftError, bekraeftStatus) ? INTET_SVAR : bekraeftError.message);
  }
  return { dryRun: false as const, call, result: data };
}

// Genkender red_fortryd_change_set's B9-divergens-RAISE ("... afvist (brug force)").
// Co-lokaliseret med oversaetFejl (samme rå-besked-klassifikations-mønster). Regex'en pinner
// IKKE mod den levende DB-tekst — kun mod testens hardkodede kopi; drifter schema.sql's
// RAISE-formulering, skal matchen opdateres her manuelt.
export function erFortrydKonflikt(rawMessage: string): boolean {
  return /afvist.*force/i.test(rawMessage);
}

const STED_FEJL: Record<string, string> = {
  PLACE_7B_LAAST: 'Begivenheden er skrevet af en import, der stadig kan fortrydes. Prøv igen senere.',
  PLACE_UKENDT: 'Stedet findes ikke længere. Vælg igen.',
  PLACE_RELATIV: 'Stedet er en relativ henvisning. Vælg et konkret sted.',
  PLACE_NAVNEFORM_RELATIV: 'Navneformen er en relativ henvisning. Angiv en konkret navneform, eller lad feltet stå tomt.',
  PLACE_FAKTA_UKENDT: 'Oplysningen findes ikke længere. Genindlæs personen.',
  PLACE_DETALJE_KONFLIKT: 'Detaljen kan ikke forenes med en eksisterende navneform.',
  PLACE_DETALJE_UDENFOR_ORDLYD: 'Detaljen skal stå i navneformen. Vælg et udsnit af ordlyden.',
  PLACE_FOR_MANGE_FAKTA: 'For mange oplysninger ad gangen.',
};

// Tabt forbindelse. Enhedens fetch er Expos, der kaster »fetch failed: …«; de to andre er RN's og browserens.
const NETFEJL = /fetch failed|Network request failed|Failed to fetch/;
// Spejler webs UAFKLARET: svaret udeblev, så vi ved ikke, om skrivningen nåede frem.
const INTET_SVAR = 'Vi fik intet svar, så vi ved ikke, om ændringen er gemt. Luk, vent et øjeblik, og se efter på siden, før du prøver igen.';

// Udfaldet er ukendt: fristen udløb, eller forbindelsen gik tabt. Modsat en afvisning, som er et svar.
export function erUafklaret(raa: string): boolean {
  return raa === INTET_SVAR || NETFEJL.test(raa);
}

// Læsning og login: intet at gemme. oversaetFejl er skrivningens (den forsigtige, hvis en ny kalder vælger forkert).
export function oversaetLaeseFejl(message: string): string {
  return NETFEJL.test(message) ? 'Ingen forbindelse. Prøv igen.' : oversaetFejl(message);
}

// PostgREST/Postgres-fejl → dansk UI-tekst (spec §9). Fald tilbage til rå besked.
export function oversaetFejl(message: string): string {
  if (NETFEJL.test(message)) return INTET_SVAR;
  // Biografien gemmes mod den tilstand, den blev hentet i; et tidligere gem uden svar kan have ændret den.
  if (message.includes('NARRATIVE_RECORD_STATE_STALE')) return 'Teksten er ændret, siden du hentede den, måske af dit eget gem. Luk, og se efter, før du gemmer igen.';
  // Review 37 R37C2-1 (spejler web): red_fortryd_change_set afviser et sæt, der selv er en fortrydelse.
  if (message.includes('FORTRYD_AF_FORTRYDELSE')) return 'En fortrydelse kan ikke selv fortrydes. Gentag i stedet den oprindelige ændring.';
  // #783: en tekst i sættet er fjernet fra ændringsloggen før en fuld sletning.
  if (message.includes('FORTRYD_RENSET')) return 'Kan ikke fortrydes: en tekst i ændringen er fjernet fra loggen.';
  // #860 R39-56 (spejler web): personen blev spærret mellem forhåndsvisning og klik.
  const spaerring = sletSpaerringFraFejl(message);
  if (spaerring) return sletSpaerringFejlTekst(spaerring);
  // Review 37 P11 (spejler web): den simple sletning afviser en person, der (nu) ikke er offentlig.
  const sletHelt = sletKraeverSletHelt(message);
  if (sletHelt) return sletKraeverSletHeltTekst(sletHelt);
  // Review 37 D5: fakta-, story- og OCR-RPC'erne afviser date_min > date_max (blok 2 og 3).
  if (message.includes('DATO_INTERVAL_OMVENDT')) return 'Datoerne er i forkert rækkefølge: den tidligste dato ligger efter den seneste.';
  // Review 37 D5b (blok 3): kun de kendte dato-kvalifikatorer (exact, before, after, between, about, floruit, …).
  if (message.includes('DATO_KVALIFIKATOR_UGYLDIG')) return 'Ukendt dato-kvalifikator — brug fx about, before, after, between eller floruit.';
  // Review 37 S4 (blok 3): et billede afbilder kun en person, et gods, et våben, en linje, en familie eller et sted.
  if (message.includes('AFBILDET_RETNING_UGYLDIG')) return 'Et billede kan kun afbilde en person, et gods, et våben, en linje, en familie eller et sted.';
  // Billedtypen er en kontrolleret ordliste (vocab 'media_slags', spec 2026-11-25-media-slags-ordliste).
  if (message.includes('MEDIA_SLAGS_UKENDT')) return 'Ukendt billedtype — vælg portræt, våben, segl, medalje, gods eller dokument.';
  // #749: gods-/ejerforholdsfejl (delt med web via @daa/core).
  const godsTekst = godsFejlTekst(message);
  if (godsTekst) return godsTekst;
  const sammeSom = sammeSomFejlTekst(message);
  if (sammeSom) return sammeSom;
  // #775: »Skift sted« — de stedfejl, der kan opstå ved at flytte ét faktum (spejler web's STED_FEJL).
  const stedKode = /\b(PLACE_[A-Z0-9_]+)\b/.exec(message)?.[1];
  if (stedKode && STED_FEJL[stedKode]) return STED_FEJL[stedKode];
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
  // Defensivt fald-tilbage (review10 H2): UI'en skal skjule Fortryd-knappen for allerede
  // fortrudte poster, men hvis en race/forældet liste alligevel rammer DB-guarden direkte.
  if (/allerede fortrudt/i.test(message)) return 'Denne ændring er allerede fortrudt.';
  // #397: Postgres' egne faste tekster (40P01, 55P03, 57014). Hele teksten til sidst i beskeden, evt. efter »…: «.
  // Der loves ikke, at intet er gemt: submitChange kan bestå af flere kald (upload, varianter, bekræftelse).
  if (/(^|: )(deadlock detected$|canceling statement due to lock timeout$|could not obtain lock on )/.test(message)) {
    return 'En anden ændring var i gang samtidig. Prøv igen om lidt. Var du ved at gemme, så genindlæs først og se, hvad der kom med.';
  }
  if (/(^|: )canceling statement due to statement timeout$/.test(message)) {
    return 'Databasen var for længe om at svare. Prøv igen om lidt. Var du ved at gemme, så genindlæs først og se, hvad der kom med.';
  }
  return message;
}
