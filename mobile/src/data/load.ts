// Port af loadFromSupabase() fra design-HTML (linje 881-960), via supabase-js.
// Producerer mellem-formen db = {persons, unions, parentChild} + aux. buildModel kaldes
// SEPARAT bagefter (i storen) for at udlede parentId/spouse + indekser.
import { supabase, supabaseEnabled, sessionsloesKlient } from '../lib/supabase';
import { hentGeoDatoer, hentGeoDetaljer, hentGeoEjerskaber } from './geoDatoer';
import { buildAux } from './buildAux';
import type { VaabenLag } from './vaabenGenhent';
import { fetchFoedenavne } from './foedenavne';
import { fetchSkilsmisser } from './skilsmisser';
import { byggUdgaveLag, type UdgaveLag } from './udgaveLag';
import {
  boernIder, personVisningsnavn, buildGenCoords, buildParentsUnknown, buildGeo, estateKanonisk, collapseSameAs, buildBioSourceVersions,
  mapPublicBioSourceVersionsV2, selectDefaultPublicBioSourceVersionV2, fmtVisningsAar, parseYear, aarSpaend, oploesRelativDato, getAll, godserPaaKortet, EMPTY_GEO,
  citationRowsTilProveniens, coordinateRowToExtId, COORDINATES_RPC_RAEKKER, COORDINATES_RPC_SAMLET, fetchPublicCoordinates,
  byggLinjeAdelsnavne, byggPostMarkeringer, byggUdgaveModel, slaegtsrodensNavn, kanoniskeFoedenavne, type GenCoord, type ParentsUnknown, type CitationProvenanceRow, type RaaCitationRow, type LinjeAdelsnavne,
  type RawPostMarkering, type RawLineageContext, type RawLineageScheme, type RawLineageSchemeEntry, type RawLineageSchemeEntryLineage,
} from '@daa/core';
import {
  buildHaendelserBy,
  buildLivsdatoBy,
  buildStorieBy,
  type FeedPinInput,
  type HaendelserBy,
  type LivsdatoBy,
  type StorieBy,
} from '@daa/feed';
import { chunks, mapLimited } from './bidder';
import { fetchFeedPins } from './feedPins';
import { kanGaaOver, medGenforsoeg } from './genforsoeg';
import { hentSammeSomKanter, type SammeSomKant } from './sammeSomKanter';
import { fetchHaendelseRows } from './haendelser';
import { fetchLivsdatoRows } from './livsdato';
import { fetchStoryRows } from './story';
import { normalizeKoen, normalizeKonfidens } from './types';
import type {
  AppPerson,
  Aux,
  Db,
  Geo,
  Provenance,
  ParentChild,
  RawArms,
  RawEstate,
  RawExtId,
  RawFact,
  RawMedia,
  RawMember,
  RawOrg,
  RawPerson,
  RawPlace,
  RawRelation,
  RawSource,
  RawTextMention,
  Union,
} from './types';

const PR = ['partner']; // parentRoles — README §8
const CR = ['barn']; //     childRoles (kun 'barn' er blodslægtskab)

const DATERBARE_PERSONFAKTA = new Set(['dåb', 'begravelse', 'bisættelse']);

export type LoadResult = {
  db: Db;
  aux: Aux;
  // Fornuftige start-id'er i de levende data (seed-id'erne findes ikke her).
  rootId: string;
  focusId: string;
  relAId: string;
  relBId: string;
  // samme_som-collapse: ethvert medlems-id → kanonisk id + proveniens pr. kanonisk (til badge).
  canonicalIdById: Record<string, string>;
  mergedFrom: Record<string, Provenance[]>;
  // 6e (paritetsplanens batch 4): linjer pr. kanonisk linje på tværs af udgaver, bogens kilder, udgaver og
  // linjerækker pr. udgave. Storen stempler felterne på modellen efter buildModel, som web's loadModel.
  udgaveLag: UdgaveLag;
  // Geo-lag (kortpunkter) — starter TOMT (review 27 P3, "lazy geo-kæde"): place+fact hentes ikke
  // ved cold-start. loadGeo() henter dem + bygger den rigtige Geo, kaldt af storen ved første
  // kort-brug (Slægtens kort, Godser-kort, livsrejse-minikort). Spejler web/src/data/model.ts.
  geo: Geo;
  loadGeo: () => Promise<Geo>;
  // Biografier hentes IKKE ved cold-start (personerne har bio:'' i db): alle id'er i ét kald ramte gæsternes
  // 3 s-loft i prod (1.725 id'er → 57014), og så faldt hele appen tilbage til offline-seed. loadBios() henter dem
  // i bidder og nøgler dem på kanonisk person-id; storen stempler dem ind bagefter. Spejler web/src/data/feedBios.ts.
  loadBios: () => Promise<LoadedBios>;
  // Generations-koordinater pr. kanonisk person-id (slægtled_lokal/gennem + kuld pr. linje).
  // Bruges af tree-byggerens hul-reparation (Task C1); spejler web/src/data/model.ts (Task B2).
  genCoordsByPerson: Record<string, GenCoord[]>;
  // Marker-gatet "forældre ukendt" pr. kanonisk person-id (grad + proveniens). KUN personer hvor
  // kilden faktisk angiver at forbindelsen opad ikke er kendt — spejler web/src/data/model.ts.
  parentsUnknownByPerson: Record<string, ParentsUnknown>;
  // Strukturerede fødsels-/dødsdatoer pr. kanonisk person-id (fase1-design.md §6.1) — til
  // dag-præcise feed-kort ('på denne dag', jubilæer). {} hvis livsdato-hentningen degraderer.
  livsdatoBy: LivsdatoBy;
  // Regenererbare narrativ-hændelser pr. kanonisk person-id (fase2-design.md §5.2).
  // {} hvis tabellen endnu ikke er migreret eller hentningen ellers degraderer.
  haendelserBy: HaendelserBy;
  // Publicerede redaktionelle minihistorier; {} ved umigreret/utilgængelig story-kæde.
  storieBy: StorieBy;
  // Redaktionel pin/skjul-kurering; [] betyder almindeligt, ukurateret fase 2-feed.
  feedPins: FeedPinInput[];
  // Lokal kopi: var indlæsningen på den sessionsløse gæsteklient (sb === sessionsloesKlient())?
  sessionsloes: boolean;
  // Rå levende-/privat-flag pr. hentet personrække (rå id), uden Boolean-tvang — null bevares.
  raaPersonFlag: { id: string; levende: boolean | null; privat: boolean | null }[];
  // Sand, når den tolerante hentning faldt tilbage til tomt pga. fejl (ikke blot var tom).
  degraderet: { haendelser: boolean; historier: boolean; livsdatoer: boolean; pins: boolean };
  // #444 §3: koordinaterne eller et af getAllMedGenforsoeg-kaldene endte i tilbagefaldet af en fejl, der kan gå over;
  // appen siger det til læseren, og den lokale kopi regnes ikke for fuldstændig (lokalKopi/format.ts).
  ufuldstaendig?: boolean;
};

export function mapAppPersons(
  persons: RawPerson[],
  bioBy: Record<string, string>,
  includePrivat: boolean,
  boern: ReadonlySet<string> = new Set(),
): AppPerson[] {
  return (persons || [])
    .filter((p) => includePrivat || !p.privat)
    .map((p) => ({
      id: String(p.id),
      // Fallback til visning_navn er MIDLERTIDIG kompat (spec §4.9) — visning_fuldt_navn er NULL
      // for personer der endnu ikke er regenereret efter udledt-slægtsnavn-backfillen.
      // Barn uden navn vises som »Unavngivet barn« (#388); boern kommer fra family_member.
      name: personVisningsnavn(p, boern.has(String(p.id))),
      born: parseYear(p.visning_foedt),
      died: parseYear(p.visning_doed),
      // Årsspænd som web (model.ts): buildModels kronologi-vagt sammenligner hele spænd; uden dem behandles
      // »† efter 1575« som præcis 1575, og et barn født 1580 mister forældrelinket.
      foedtSpaend: aarSpaend(p.visning_foedt),
      // »† s.å.« opløses mod fødslen, så et barn, der døde samme år, ikke får et åbent dødsår.
      doedSpaend: aarSpaend(p.visning_doed == null ? null : oploesRelativDato(p.visning_doed, p.visning_foedt ?? null) ?? p.visning_doed),
      floruit: p.visning_floruit ?? null,
      years: fmtVisningsAar(p.visning_foedt, p.visning_doed, p.visning_floruit),
      // Bogens tekst til sammenfoldningens overskrift (»† efter 1575«, ikke »† 1575«), som web.
      foedtTekst: p.visning_foedt ?? null,
      doedTekst: p.visning_doed ?? null,
      title: p.visning_titel || '',
      // Navnet uden slægtsnavn, til bogens formelle navneform (som web's model.ts).
      fornavne: p.visning_navn ?? null,
      bio: bioBy[String(p.id)] || '',
      privat: Boolean(p.privat),
      // Levende (RLS viser dem kun for redaktionen) — som web; »Kun i DAA 1939« gives aldrig en levende (batch 6).
      levende: Boolean(p.levende),
      koen: normalizeKoen(p.koen),
    }));
}

export function mapPublicBioVersionsByPersonV2(
  rows: readonly unknown[],
  canonicalIdById: Record<string, string>,
): Record<string, string> {
  const rowsByCanonicalPerson = new Map<string, unknown[]>();
  for (const row of rows) {
    if (typeof row !== 'object' || row === null || typeof (row as Record<string, unknown>).person_id !== 'number') {
      throw new Error('PUBLIC_BIO_SOURCE_VERSION_V2_INVALID_person_id');
    }
    const personId = (row as Record<string, number>).person_id;
    const canonicalId = canonicalIdById[String(personId)] ?? String(personId);
    const personRows = rowsByCanonicalPerson.get(canonicalId);
    if (personRows) personRows.push(row); else rowsByCanonicalPerson.set(canonicalId, [row]);
  }
  const bioBy: Record<string, string> = {};
  for (const [canonicalId, personRows] of rowsByCanonicalPerson) {
    const selected = selectDefaultPublicBioSourceVersionV2(mapPublicBioSourceVersionsV2(personRows));
    if (selected) bioBy[canonicalId] = selected.narrativeText;
  }
  return bioBy;
}

function mapPublicBioVersionsByPersonV1(
  rows: readonly unknown[],
  canonicalIdById: Record<string, string>,
): Record<string, string> {
  const bioBy: Record<string, string> = {};
  for (const row of rows) {
    if (typeof row !== 'object' || row === null) continue;
    const value = row as Record<string, unknown>;
    if (typeof value.person_id !== 'number'
      || (value.provenance_kind !== 'source_record' && value.provenance_kind !== 'legacy_narrative')
      || (value.record_ref !== null && typeof value.record_ref !== 'string')
      || typeof value.source_label !== 'string' || typeof value.record_label !== 'string'
      || typeof value.narrative_text !== 'string' || typeof value.citation_label !== 'string') continue;
    const text = buildBioSourceVersions([{
      record_ref: value.record_ref,
      source_label: value.source_label,
      record_label: value.record_label,
      narrative_text: value.narrative_text,
      citation_label: value.citation_label,
      provenance_kind: value.provenance_kind,
    }])[0]?.narrativeText;
    if (text) bioBy[canonicalIdById[String(value.person_id)] ?? String(value.person_id)] ??= text;
  }
  return bioBy;
}

// ---------- biografier i bidder (spejl af web/src/data/feedAux.ts) ----------

// `komplet: false` = mindst én bid blev ved med at ramme gæsternes 3 s-loft; de andre bidders biografier er med.
// `hentede` er de rå person-id'er i de lykkede bidder, også når RPC'en ikke gav en række for id'et.
export type LoadedBios = { bioBy: Record<string, string>; komplet: boolean; hentede: string[] };

type Sb = NonNullable<typeof supabase>;
type BioSvar = { data: unknown; error: unknown };

// Samme tal som web (målt som gæst mod prod 21/11): ~10 ms pr. id, 50 id'er à 3 parallelt holder sig under loftet.
export const BIO_IN_CHUNK = 50;
export const BIO_PARALLEL = 3;

// Én bid: ét forsøg; fejler det, prøves bidden igen som to halvdele. Returnerer rækkerne og de id'er, der stadig fejlede.
async function hentBioBid(sb: Sb, rpcName: string, ids: number[]): Promise<{ rows: unknown[]; fejlede: number[] }> {
  const kald = (del: number[]) => sb.rpc(rpcName, { p_person_ids: del }) as unknown as PromiseLike<BioSvar>;
  const foerste = await kald(ids);
  if (!foerste.error) {
    if (!Array.isArray(foerste.data)) throw new Error('PUBLIC_BIO_SOURCE_VERSIONS_UNAVAILABLE');
    return { rows: foerste.data, fejlede: [] };
  }
  const midt = Math.ceil(ids.length / 2);
  const rows: unknown[] = [];
  const fejlede: number[] = [];
  for (const del of [ids.slice(0, midt), ids.slice(midt)]) {
    if (!del.length) continue;
    const svar = await kald(del);
    if (svar.error) { fejlede.push(...del); continue; }
    if (!Array.isArray(svar.data)) throw new Error('PUBLIC_BIO_SOURCE_VERSIONS_UNAVAILABLE');
    rows.push(...svar.data);
  }
  return { rows, fejlede };
}

// A contract-gated RPC is the sole person biography reader; it never falls back to public.narrative.tekst.
// Kaster kun, når kontrakten ikke kan læses, eller når ALLE bidder fejler.
export async function hentBios(
  sb: Sb,
  personIds: number[],
  canonicalIdById: Record<string, string>,
): Promise<LoadedBios> {
  if (!personIds.length) return { bioBy: {}, komplet: true, hentede: [] };
  const contract = await sb.rpc('narrative_record_contract_version', {});
  if (contract.error || typeof contract.data !== 'number' || !Number.isInteger(contract.data)) {
    throw new Error('NARRATIVE_RECORD_CONTRACT_VERSION_UNAVAILABLE');
  }
  const v2 = contract.data >= 2;
  const rpcName = v2 ? 'public_person_bio_source_versions_v2' : 'public_person_bio_source_versions';
  const svar = await mapLimited(chunks(personIds, BIO_IN_CHUNK), BIO_PARALLEL, (ids) => hentBioBid(sb, rpcName, ids));
  const fejlede = new Set(svar.flatMap((r) => r.fejlede));
  const hentede = personIds.filter((id) => !fejlede.has(id)).map(String);
  if (!hentede.length) throw new Error('PUBLIC_BIO_SOURCE_VERSIONS_UNAVAILABLE');
  if (fejlede.size) console.warn(`[loadBios] ${fejlede.size} bio-id'er kunne ikke hentes — resten vises`);
  const rows = svar.flatMap((r) => r.rows);
  const bioBy = v2
    ? mapPublicBioVersionsByPersonV2(rows, canonicalIdById)
    : mapPublicBioVersionsByPersonV1(rows, canonicalIdById);
  return { bioBy, komplet: fejlede.size === 0, hentede };
}

// Sorterer forældre (partner-rolle-medlemmer af en familie) så far kommer før mor —
// DAA er patrilineær, linje/nr følger mandslinjen. `ordinal` er ægteskabs-nummer
// (1./2. ægteskab for DEN person), ikke en far/mor-markør: to forældre har typisk
// begge ordinal=1 for deres respektive første ægteskab, så en ren ordinal-sortering
// er vilkårlig og kan lige så godt vise mor som far i stamtræets forælder-slot.
// Kun tie-breaker for to forældre af samme/ukendt køn.
export function compareParentOrder(
  a: { person_id: number | string; ordinal: number | null },
  b: { person_id: number | string; ordinal: number | null },
  koenById: Record<string, string | null>,
): number {
  const rank = (k: string | null) => (k === 'mand' ? 0 : k === 'kvinde' ? 1 : 2);
  const koenDiff = rank(koenById[String(a.person_id)] ?? null) - rank(koenById[String(b.person_id)] ?? null);
  return koenDiff !== 0 ? koenDiff : (a.ordinal || 0) - (b.ordinal || 0);
}

// getAll til opstartens tolerante kald: ét genforsøg efter 500 ms, hvis fejlen kan gå over (#444 §3). Som web.
const getAllMedGenforsoeg = <T,>(hvad: string, makeQuery: Parameters<typeof getAll<T>>[0]) =>
  medGenforsoeg(hvad, 500, () => getAll<T>(makeQuery), kanGaaOver);

// Henter alt fra Supabase og bygger mellem-formen. Kaster ved fejl — kalderen falder tilbage
// til offline-seed.
// Let genhentning af våbenlaget (data/vaabenGenhent.ts): samme tabeller og samme opbygning som opstarten nedenfor.
export type Klient = NonNullable<typeof supabase>;

// Deler ét løfte mellem alle kaldere (igangværende og lykkede). Afvises løftet, glemmes det, så et nyt kald
// (fx genhentGeo efter geoFejl) kan prøve forfra.
function delLoeftet<T>(hent: () => Promise<T>): () => Promise<T> {
  let loefte: Promise<T> | null = null;
  return () => {
    if (!loefte) {
      const p = hent();
      loefte = p;
      p.catch(() => { if (loefte === p) loefte = null; });
    }
    return loefte;
  };
}
const VAABEN_PREFIX = 'coat_of_arms:';

// null = kunne ikke hentes; kalderen beholder så det hidtidige våbenlag (ingen tom forside efter et netværksudfald).
export async function hentVaabenLag(klient: Klient | null = supabase): Promise<VaabenLag | null> {
  if (!klient) return null; // ingen Supabase-konfiguration (seed)
  const sb = klient;
  try {
    const [arms, vaabenRelationer, slaegter, mediaRelations] = await Promise.all([
      getAll<RawArms>(() => sb.from('coat_of_arms').select('id,blasonering,note').order('id')),
      getAll<Pick<RawRelation, 'subjekt_type' | 'subjekt_id' | 'objekt_type' | 'objekt_id' | 'rolle'>>(() =>
        sb.from('relation').select('subjekt_type,subjekt_id,objekt_type,objekt_id,rolle')
          .in('subjekt_type', ['slaegt', 'lineage']).eq('objekt_type', 'coat_of_arms').eq('rolle', 'vaaben').order('id')),
      getAll<{ id: number; slug: string }>(() => sb.from('slaegt').select('id,slug').order('id')),
      getAll<RawRelation>(() => sb.from('relation')
        .select('subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,kvalifikator')
        .eq('subjekt_type', 'media').eq('rolle', 'afbildet').eq('objekt_type', 'coat_of_arms').order('id')),
    ]);
    const ids = [...new Set(mediaRelations.map((r) => Number(r.subjekt_id)).filter(Number.isFinite))];
    const [media, varianter] = ids.length ? await Promise.all([
      getAll<RawMedia>(() => sb.from('media')
        .select('id,slags,titel,kunstner,datering,storage_path,mime_type,upload_status,maa_publiceres,rettigheder_status,byte_size,bredde,hoejde,created_at')
        .in('id', ids).order('id')),
      getAll<{ media_id: number; tier: string; storage_path: string }>(() =>
        sb.from('media_variant').select('media_id,tier,storage_path').in('media_id', ids).in('tier', ['thumb', 'medium']).order('id'))
        .catch(() => [] as { media_id: number; tier: string; storage_path: string }[]),
    ]) : [[] as RawMedia[], [] as { media_id: number; tier: string; storage_path: string }[]];
    // Samme berigelse med billedstørrelser som load.ts.
    const sti = (tier: string) => new Map(varianter.filter((v) => v.tier === tier).map((v) => [String(v.media_id), v.storage_path]));
    const thumb = sti('thumb');
    const medium = sti('medium');
    const beriget = media.map((m) => {
      const t = thumb.get(String(m.id));
      const md = medium.get(String(m.id));
      return t || md ? { ...m, thumb_storage_path: t, medium_storage_path: md } : m;
    });
    const aux = buildAux({ sources: [], relations: [], estates: [], orgs: [], media: beriget, mediaRelations, arms, vaabenRelationer, slaegter });
    return {
      vaaben: aux.vaaben,
      vaabenKoblinger: aux.vaabenKoblinger,
      slaegtIdBySlug: aux.slaegtIdBySlug,
      vaabenMedier: Object.fromEntries(Object.entries(aux.mediaByObjekt).filter(([k]) => k.startsWith(VAABEN_PREFIX))),
      mediaById: aux.mediaById,
    };
  } catch (e) {
    console.warn('[hentVaabenLag] våben kunne ikke genhentes — beholder de hidtidige:', e);
    return null;
  }
}

export async function loadFromSupabase(opts?: {
  includePrivat?: boolean;
  collapse?: boolean; // default true; redaktion slår FRA for at se de separate DB-poster (spec §8)
  klient?: Klient; // default den delte klient; den sessionsløse gæsteklient giver gæstevisningen
}): Promise<LoadResult> {
  const sb = opts?.klient ?? supabase;
  if (!supabaseEnabled || !sb) throw new Error('Supabase ikke konfigureret');

  // Start "forældre ukendt"-markerings-hentningen NU, så den overlapper hoved-batchen (ingen
  // data-afhængighed af canonicalIdById — buildParentsUnknown kanoniserer bagefter). Spejler web.
  const puRowsP = fetchParentsUnknownRows(sb);
  // Hvilke tolerante hentninger der faldt tilbage til tomt pga. fejl (en tom samling alene er ikke bevis for fejl).
  const degraderet = { haendelser: false, historier: false, livsdatoer: false, pins: false };
  // #444 §3: en varig fejl (manglende tabel eller rettighed) tæller ikke — så stod beskeden der permanent.
  let ufuldstaendig = false;
  const noterFald = (e: unknown) => { if (kanGaaOver(e)) ufuldstaendig = true; };
  // Samme mønster for livsdato (fase1-design.md §6.1): starter parallelt med hoved-batchen,
  // kanoniseres først når collapsed.canonicalIdById findes.
  const livsdatoRowsP = fetchLivsdatoRows(sb, () => { degraderet.livsdatoer = true; });
  // Hændelsesprojektionen følger samme tolerante parallel-load og kanoniseres efter collapse.
  const haendelseRowsP = fetchHaendelseRows(sb, () => { degraderet.haendelser = true; });
  // Stories og pins starter parallelt; story-person-id'er kanoniseres først efter collapse.
  const storyRowsP = fetchStoryRows(sb, () => { degraderet.historier = true; });
  const feedPinsP = fetchFeedPins(sb, () => { degraderet.pins = true; });
  // Gods→gods-relationer (sammenlagt_i, hører_under) i ÉT filtreret opslag. En fejl fælder indlæsningen (som selve
  // godsopslaget; LoadGate viser fejlen med »Prøv igen«): uden relationerne stod de sammenlagte dublet-skaller som
  // ekstra godser uden ejere (#471, projektejerens afgørelse 29/11). Den tomme .catch forhindrer kun en advarsel om
  // et ubehandlet afslag, før løftet afventes nedenfor; afslaget når stadig frem dér.
  const godsRelP = Promise.resolve()
    .then(() => getAll<RawRelation>(() => sb.from('relation').select('subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw')
      .eq('subjekt_type', 'estate').eq('objekt_type', 'estate').in('rolle', ['sammenlagt_i', 'hører_under']).order('id')));
  godsRelP.catch(() => undefined);

  const [
    persons,
    members,
    extIds,
    sources,
    relations,
    mediaRelations,
    mediaMentions,
    estates,
    orgs,
    media,
    mediaVariants,
    lineage,
    schemes,
    schemeEntries,
    schemeMappings,
    arms,
    vaabenRelationer,
    slaegter,
    sameAsEdges,
    postRows,
  ] = await Promise.all([
      // Alle tabel-læsninger her sorteres på en ENTYDIG nøgle (PK / alle PK-kolonner): getAll
      // offset-paginerer, og uden fast rækkefølge kan rækker springes over/gentages mellem sider.
      getAll<RawPerson>(() =>
        sb.from('person').select('id,visning_navn,visning_fuldt_navn,visning_foedt,visning_doed,visning_floruit,visning_titel,koen,privat,levende').order('id'),
      ),
      getAll<RawMember>(() => sb.from('family_member').select('family_id,person_id,rolle,ordinal,konfidens')
        .order('family_id').order('person_id').order('rolle')),
      // Linje/nr + slægtled-koordinater pr. person — tolerant: kolonnerne kan mangle på en
      // ikke-migreret base. Uden .catch ville en manglende kolonne fælde HELE Promise.all'et og
      // erstatte det levende datasæt med det indlejrede SEED (F1, dual-review 2026-07-05) —
      // degrader i stedet til "ingen linje/generations-data" som web's model.ts-pendant.
      // 5c-2: koordinater fra public_person_source_coordinates (placement ved gældende membership, ellers legacy).
      // Kodereview 36 P2: ét kald (samlet jsonb); fald tilbage til rækkefunktionen via getAll, hvis DDL'en mangler.
      // Genforsøget ved 57014 o.l. bor i fetchPublicCoordinates (@daa/core, #491) — fælles for web og mobil.
      fetchPublicCoordinates(() => sb.rpc(COORDINATES_RPC_SAMLET), () => sb.rpc(COORDINATES_RPC_RAEKKER))
        .then((rows) => rows.map(coordinateRowToExtId))
        .catch((e) => { noterFald(e); console.warn('[loadFromSupabase] public_person_source_coordinates utilgængelig — linjer/generationer degraderet:', e); return [] as RawExtId[]; }),
      getAll<RawSource>(() => sb.from('source').select('id,slags,titel,udgave,aar,ekstern').order('id')),
      getAllMedGenforsoeg<RawRelation>('person-relationer', () =>
        sb
          .from('relation')
          .select('subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,kvalifikator,period_type,id')
          .eq('subjekt_type', 'person')
          .order('id'),
      ).catch((e) => {
        // Tabellen er tung under RLS (web målte 630-815 ms pr. side) og kan ramme gæsternes 3 s-loft (57014). Uden
        // .catch faldt hele appen til offline-seedet; nu mister vi kun embeder, godsejerskab og person→medie-relationer.
        noterFald(e);
        console.warn('[loadFromSupabase] person-relationer utilgængelige — embeder/godsejerskab degraderet:', e);
        return [] as RawRelation[];
      }),
      getAll<RawRelation>(() =>
        sb
          .from('relation')
          .select('subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,kvalifikator')
          .eq('subjekt_type', 'media')
          .eq('rolle', 'afbildet')
          .order('id'),
      ),
      getAll<RawTextMention>(() =>
        sb
          .from('text_mention')
          .select('kilde_type,kilde_id,maal_type,maal_id')
          .eq('maal_type', 'media')
          .order('kilde_type').order('kilde_id').order('maal_type').order('maal_id'),
      ),
      // godssted_id (kort spor 2): stedet, hvis koordinat godsets nål står på; ellers sognet (sted_id). Som web.
      getAll<RawEstate>(() => sb.from('estate').select('id,navn,slags,sted_id,godssted_id').order('id')),
      getAll<RawOrg>(() => sb.from('organisation').select('id,navn,slags').order('id')),
      // Faste kolonner, ikke '*': gæster har kun kolonneret på media (review 37 S8, db-rls.sql), så
      // select('*') giver »permission denied« som anon. Skal svare til RawMedia (data/types.ts).
      getAll<RawMedia>(() => sb.from('media')
        .select('id,slags,titel,kunstner,datering,storage_path,mime_type,upload_status,maa_publiceres,rettigheder_status,byte_size,bredde,hoejde,created_at')
        .order('id')),
      // Billedstørrelser (2026-07-05, Slice B3 'thumb' + Slice C 'medium' — narrativ-indlejrede
      // billeder). ÉN query for begge tiers (ikke to separate) — samme rækker filtreres i JS
      // nedenfor. Tolerant: tabellen kan mangle på en ikke-migreret base (samme mønster som
      // lineage/arms).
      getAllMedGenforsoeg<{ media_id: number; tier: string; storage_path: string }>('media_variant', () =>
        sb.from('media_variant').select('media_id,tier,storage_path').in('tier', ['thumb', 'medium']).order('id'),
      ).catch((e) => { noterFald(e); return [] as { media_id: number; tier: string; storage_path: string }[]; }),
      // Linjer og stamtavleskemaer (6e) som web (model.ts): små tabeller, sorteret på entydig nøgle til getAll. Tolerant
      // og logget: mangler lineage, bruges de trykte koder som navne; mangler skemaerne, falder linjerne tilbage til de
      // trykte koder i stedet for at fælde hele indlæsningen.
      getAllMedGenforsoeg<RawLineageContext>('lineage', () => sb.from('lineage').select('id,source_id,kode,navn,canonical_label,slaegt_id,slaegtsnavn,parent_lineage_id').order('id'))
        .catch((e) => { noterFald(e); console.warn('[loadFromSupabase] lineage utilgængelig — bruger linje-koder som navne:', e); return [] as RawLineageContext[]; }),
      getAllMedGenforsoeg<RawLineageScheme>('lineage_scheme', () => sb.from('lineage_scheme').select('id,slaegt_id,source_id,kind').order('id'))
        .catch((e) => { noterFald(e); console.warn('[loadFromSupabase] lineage_scheme utilgængelig — linjer vises med trykte koder:', e); return [] as RawLineageScheme[]; }),
      getAllMedGenforsoeg<RawLineageSchemeEntry>('lineage_scheme_entry', () => sb.from('lineage_scheme_entry').select('id,scheme_id,code,label').order('id'))
        .catch((e) => { noterFald(e); console.warn('[loadFromSupabase] lineage_scheme_entry utilgængelig — linjer vises med trykte koder:', e); return [] as RawLineageSchemeEntry[]; }),
      getAllMedGenforsoeg<RawLineageSchemeEntryLineage>('lineage_scheme_entry_lineage', () => sb.from('lineage_scheme_entry_lineage').select('entry_id,lineage_id,relation_kind').order('entry_id').order('lineage_id').order('relation_kind'))
        .catch((e) => { noterFald(e); console.warn('[loadFromSupabase] lineage_scheme_entry_lineage utilgængelig — linjer vises med trykte koder:', e); return [] as RawLineageSchemeEntryLineage[]; }),
      // Tolerant: coat_of_arms-tabellen findes måske ikke endnu.
      getAllMedGenforsoeg<RawArms>('coat_of_arms', () => sb.from('coat_of_arms').select('id,blasonering,note').order('id')).catch((e) => { noterFald(e); return [] as RawArms[]; }),
      getAllMedGenforsoeg<Pick<RawRelation, 'subjekt_type' | 'subjekt_id' | 'objekt_type' | 'objekt_id' | 'rolle'>>('våbenkoblinger', () =>
        sb.from('relation').select('subjekt_type,subjekt_id,objekt_type,objekt_id,rolle')
          .in('subjekt_type', ['slaegt', 'lineage']).eq('objekt_type', 'coat_of_arms').eq('rolle', 'vaaben').order('id'),
      ).catch((e) => { noterFald(e); console.warn('[loadFromSupabase] våbenkoblinger utilgængelige:', e); return null; }),
      getAllMedGenforsoeg<{ id: number; slug: string }>('slægter', () => sb.from('slaegt').select('id,slug').order('id'))
        .catch((e) => { noterFald(e); console.warn('[loadFromSupabase] slægter utilgængelige — viser monogram:', e); return []; }),
      // samme_som-kanter (relation + afklaret konklusion) i bidder med genforsøg; en fejl afviser hele load'en
      // (review 37 Y2, spejl af web). Redaktionen (collapse:false) henter dem slet ikke.
      opts?.collapse === false ? Promise.resolve([] as SammeSomKant[]) : hentSammeSomKanter(sb),
      // #541: henvisnings- og fejlpost-markeringer (poster med anden post som mål) til foldning/noter, som web. Hentes også
      // i redaktionens rå id-rum (collapse:false); tolerant — fejler opslaget, vises personerne uden markeringer.
      getAllMedGenforsoeg<RawPostMarkering>('postmarkeringer', () => sb.from('relation').select('subjekt_id,objekt_id,rolle').eq('subjekt_type', 'person').eq('objekt_type', 'person').in('rolle', ['henviser_til', 'fejlpost_af']).order('id'))
        .catch((e) => { noterFald(e); console.warn('[loadFromSupabase] postmarkeringer utilgængelige — ingen foldning:', e); return [] as RawPostMarkering[]; }),
      // place+fact (den tunge geo-kæde) er UDSKUDT (review 27 P3): de hentes først af loadGeo()
      // nedenfor, ved første kort-brug, ikke ved cold-start. Se loadGeo-closuren for de faktiske
      // queries (uændrede) + degradering.
    ]);

  // Biografierne hentes ikke her, men af loadBios() nedenfor (se LoadResult.loadBios). Personerne bygges med
  // bio:''; storen stempler biografierne ind efter identitets-collapse, så v2-tekst ikke klistres sammen på tværs
  // af aliaser.
  // Rå levende-/privat-flag uden Boolean-tvang (null bevares), før mapAppPersons og privat-filteret.
  const raaPersonFlag = (persons || []).map((p) => ({
    id: String(p.id), levende: p.levende ?? null, privat: p.privat ?? null,
  }));
  const appPersons = mapAppPersons(persons || [], {}, opts?.includePrivat ?? false, boernIder(members || []));

  // koen pr. person — bruges KUN til at afgøre forælder-rækkefølge nedenfor (ordinal er
  // ægteskabs-nummer, ikke far/mor-markør; to forældre i samme familie har typisk begge
  // ordinal=1 for deres respektive første ægteskab, så en ordinal-sortering er vilkårlig).
  const koenById: Record<string, string | null> = {};
  appPersons.forEach((p) => { koenById[p.id] = p.koen ?? null; });

  // Familie-nav → unions + parentChild (partner × barn).
  const byFam: Record<string, RawMember[]> = {};
  (members || []).forEach((m) => {
    (byFam[String(m.family_id)] = byFam[String(m.family_id)] || []).push(m);
  });
  const unions: Union[] = [];
  const parentChild: ParentChild[] = [];
  Object.keys(byFam).forEach((fid) => {
    const mem = byFam[fid];
    const parents = mem
      .filter((m) => PR.includes(String(m.rolle || '').toLowerCase()))
      .sort((a, b) => compareParentOrder(a, b, koenById));
    // Sortér børn efter ordinal — PostgREST har ingen garanteret rækkefølge, så uden dette
    // ville søskende-rækkefølgen være udefineret (og kunne skifte mellem loads).
    const children = mem
      .filter((m) => CR.includes(String(m.rolle || '').toLowerCase()))
      .sort((a, b) => (a.ordinal || 0) - (b.ordinal || 0));
    if (parents.length) {
      unions.push({
        id: 'f' + fid,
        p1: String(parents[0].person_id),
        p2: parents[1] ? String(parents[1].person_id) : null,
        p2_name: null,
        year: null,
      });
    }
    children.forEach((c) => {
      // Konfidens sidder på BARNETS medlemskabslink (rolle='barn'), ikke forælderens.
      const konfidens = normalizeKonfidens(c.konfidens);
      parents.forEach((pa) => {
        parentChild.push({
          child: String(c.person_id),
          parent: String(pa.person_id),
          union: 'f' + fid,
          konfidens,
        });
      });
    });
  });

  const rawDb: Db = { persons: appPersons, unions, parentChild };
  if (!rawDb.persons.length) throw new Error('Ingen personer hentet');

  // samme_som-collapse FØR alt andet: fold flere person-rækker der er samme fysiske person til
  // ÉN kanonisk post (spec 2026-07-02). Kun afklarede identiteter foldes; konflikter karantæneres.
  const edges = sameAsEdges;
  const extMap = new Map((extIds || []).map((x) => [String(x.person_id), { linje: x.linje, nr: x.nr, nr_label: x.nr_label ?? null }]));
  // Udgaven pr. person-række (som web), så sammenfoldningen kan sige, hvilken udgave der nævner hvilken forælder.
  const collapsed = collapseSameAs(rawDb, edges, extMap, byggUdgaveModel(sources, extIds).udgaveForPersonRaekke);
  if (collapsed.quarantined.length) {
    console.warn('[samme_som] karantæne (foldes ikke):', collapsed.quarantined);
  }
  const db = collapsed.db;
  // Alle rå person-id'er (også aliaser), som før; rækkerne nøgles på kanonisk id ved mapningen.
  const bioPersonIds = (persons || []).map((person) => Number(person.id)).filter(Number.isFinite);
  const loadBios = delLoeftet(() => hentBios(sb, bioPersonIds, collapsed.canonicalIdById));

  // Billedstørrelser (Slice B3 'thumb' + Slice C 'medium'): berig hver media-række med sine
  // variant-stier (hvis nogen) — downstream (buildAux/lib/media.ts) forbruger dermed bare to
  // ekstra felter på RawMedia i stedet for at kende til media_variant-tabellen. Ingen match
  // (rækker fra før Slice B) → felterne udelades.
  const thumbPathByMediaId = new Map(
    (mediaVariants || []).filter((v) => v.tier === 'thumb').map((v) => [String(v.media_id), v.storage_path]));
  const mediumPathByMediaId = new Map(
    (mediaVariants || []).filter((v) => v.tier === 'medium').map((v) => [String(v.media_id), v.storage_path]));
  const mediaEnriched = (media || []).map((m) => {
    const thumb = thumbPathByMediaId.get(String(m.id));
    const medium = mediumPathByMediaId.get(String(m.id));
    return (thumb || medium) ? { ...m, thumb_storage_path: thumb, medium_storage_path: medium } : m;
  });

  const udgaveLag = byggUdgaveLag(
    { extIds, sources, lineageRows: lineage, schemeRows: { schemes, entries: schemeEntries, mappings: schemeMappings } },
    collapsed.canonicalIdById,
  );
  const [citationKilder, adelsnavne, skilsmisser, foedenavne] = await Promise.all([
    fetchNavnProveniens(sb), fetchLinjeAdelsnavne(sb), fetchSkilsmisser(sb), fetchFoedenavne(sb),
  ]);
  const godsRelationer = await godsRelP;
  const aux = buildAux(
    {
      bogKilder: udgaveLag.sourcesBy, sources, relations, mediaRelations, mediaMentions, estates, godsRelationer,
      orgs, media: mediaEnriched, arms, vaabenRelationer, slaegter, lineage, citationKilder,
    },
    collapsed.canonicalIdById,
  );

  // Geo-lag: starter TOMT (review 27 P3, "lazy geo-kæde") — place+fact hentes ikke ved cold-start.
  // loadGeo() nedenfor henter dem + bygger den rigtige Geo, kaldt af storen ved første kort-brug.
  const geo = EMPTY_GEO;
  const loadGeo = delLoeftet(async (): Promise<Geo> => {
    // Geo-lag: godser m. sted (allerede hentet ovenfor), ALLE steder, geo-bærende fakta. En fejl i place/fact
    // kastes videre: storen sætter geoFejl, og kortet viser »Kunne ikke hente steder« + »Prøv igen«
    // (mobilkortets design 5/12) i stedet for et tavst tomt kort. Kort spor 2: også steder uden koordinat hentes (med parent_id, type og
    // koord_sikkerhed), så et sted kan låne sit overordnede steds punkt (effektivKoordinat i @daa/core);
    // .order('id') giver stabil paginering, når place har over 1000 rækker. Samme kald som web.
    const [places, facts, ejerskaber] = await Promise.all([
      getAll<RawPlace>(() =>
        sb.from('place').select('id,navn,lat,lon,parent_id,type,koord_sikkerhed,wikidata_qid,koord_kilde').order('id'),
      ),
      getAll<RawFact>(() =>
        sb.from('fact').select('id,subjekt_type,subjekt_id,faktatype,sted_id').not('sted_id', 'is', null).order('id'),
      ),
      hentGeoEjerskaber(sb),
    ]);
    const { persons, unions } = db;
    const synligePersoner = new Set(persons.map((p) => p.id));
    const synligeFamilier = new Set(unions
      .filter((u) => synligePersoner.has(u.p1) || (u.p2 != null && synligePersoner.has(u.p2)))
      .map((u) => u.id.replace(/^f/, '')));
    const datoFactIds: (number | string)[] = [];
    const detaljeFactIds: (number | string)[] = [];
    for (const f of facts) {
      if (f.id == null) continue;
      const type = f.faktatype?.toLowerCase() ?? '';
      const subjekt = String(f.subjekt_id);
      if (f.subjekt_type === 'person' && synligePersoner.has(collapsed.canonicalIdById[subjekt] ?? subjekt)) {
        if (DATERBARE_PERSONFAKTA.has(type)) {
          datoFactIds.push(f.id);
          detaljeFactIds.push(f.id);
        } else if (type === 'fødsel' || type === 'død') {
          detaljeFactIds.push(f.id);
        }
      } else if (f.subjekt_type === 'family' && type === 'vielse' && synligeFamilier.has(subjekt)) {
        datoFactIds.push(f.id);
        detaljeFactIds.push(f.id);
      }
    }
    const [datoer, detaljer] = await Promise.all([
      hentGeoDatoer(sb, datoFactIds),
      hentGeoDetaljer(sb, detaljeFactIds),
    ]);
    const sammenlagt = new Map(godsRelationer.filter((r) => r.rolle === 'sammenlagt_i').map((r) => [String(r.subjekt_id), String(r.objekt_id)]));
    // Geo-lag bygget på den COLLAPSED + (RLS-)privat-filtrerede db.persons — samme mønster som web.
    return buildGeo(
      // Ingen nål for »ikke et gods« eller en sammenlagt række (#471; godserPaaKortet i @daa/core, som web).
      {
        facts, estates: godserPaaKortet(estates, godsRelationer), places, persons, unions,
        datoer, detaljer, ejerskaber, estateIdKanonisk: (id) => estateKanonisk(id, sammenlagt),
        aeldreFamilier: collapsed.aeldreFamilier, // kortet viser kun nyeste udgaves vielsessted (#731)
      },
      collapsed.canonicalIdById,
    );
  });

  const genCoordsByPerson = buildGenCoords(extIds, lineage, collapsed.canonicalIdById);
  const puRows = await puRowsP;
  const parentsUnknownByPerson = buildParentsUnknown(puRows.facts, puRows.conclusions, puRows.assertions, puRows.citations, collapsed.canonicalIdById);
  const livsdatoRows = await livsdatoRowsP;
  const livsdatoBy = buildLivsdatoBy(livsdatoRows.facts, livsdatoRows.conclusions, livsdatoRows.assertions, collapsed.canonicalIdById);
  const haendelseRows = await haendelseRowsP;
  const haendelserBy = buildHaendelserBy(
    haendelseRows.rows, haendelseRows.narrativer, haendelseRows.sources,
    collapsed.canonicalIdById,
  );
  const storyRows = await storyRowsP;
  const storieBy = buildStorieBy(
    storyRows.rows, storyRows.kilder, storyRows.sources, collapsed.canonicalIdById,
  );
  const feedPins = await feedPinsP;

  // Vælg fornuftige start-id'er (flest børn = midt i træet) — på den COLLAPSED db, så et start-id
  // aldrig peger på et foldet alias.
  const childSet = new Set(db.parentChild.map((e) => e.child));
  const parentSet = new Set(db.parentChild.map((e) => e.parent));
  const kids: Record<string, number> = {};
  db.parentChild.forEach((e) => {
    kids[e.parent] = (kids[e.parent] || 0) + 1;
  });
  const byKids = (a: { id: string }, b: { id: string }) => (kids[b.id] || 0) - (kids[a.id] || 0);
  const midTree = db.persons.filter((p) => childSet.has(p.id) && parentSet.has(p.id)).sort(byKids);
  const anyParent = db.persons.filter((p) => parentSet.has(p.id)).sort(byKids);
  const roots = db.persons.filter((p) => !childSet.has(p.id));
  const focus = midTree[0] || anyParent[0] || roots[0] || db.persons[0];
  const root = roots[0] || db.persons[0];
  const leaves = db.persons.filter((p) => !parentSet.has(p.id));
  const relA = leaves[0] || db.persons[0];
  const relB = leaves[1] || leaves[0] || db.persons[0];

  return {
    db,
    aux,
    rootId: root.id,
    focusId: focus.id,
    relAId: relA.id,
    relBId: relB.id,
    canonicalIdById: collapsed.canonicalIdById,
    mergedFrom: collapsed.mergedFrom,
    // Linjernes adelsnavn + slægtsrodens navn til bogens formelle navneform (plan 2026-11-26), lagt på modellen som web.
    udgaveLag: { ...udgaveLag, adelsnavne, skilsmisser, foedenavne: kanoniskeFoedenavne(foedenavne, collapsed.canonicalIdById), slaegtsnavn: slaegtsrodensNavn(lineage), postMarkeringer: byggPostMarkeringer(postRows) },
    geo,
    loadGeo,
    loadBios,
    genCoordsByPerson,
    parentsUnknownByPerson,
    livsdatoBy,
    haendelserBy,
    storieBy,
    feedPins,
    sessionsloes: sb === sessionsloesKlient(),
    raaPersonFlag,
    degraderet,
    ufuldstaendig,
  };
}

// Hent de RÅ rækker til "forældre ukendt"-markeringer (faktatype 'forældre_ukendt' + afklaret
// konklusion + valgt assertions grad + citationens proveniens). Bevidst UDEN canonicalIdById, så
// den kan startes FØR collapse og overlappe hoved-batchen (buildParentsUnknown kanoniserer bagefter).
// Kort-cirkuleret på det (typisk lille/tomme) markerings-sæt; tolerant — fejl → tomme rækker.
// Spejler web/src/data/model.ts's fetchParentsUnknownRows.
type ParentsUnknownRows = {
  facts: { id: number | string; subjekt_id: number | string }[];
  conclusions: { target_id: number | string; valgt_assertion_id: number | string | null }[];
  assertions: { id: number | string; vaerdi_tekst: string | null }[];
  citations: Parameters<typeof buildParentsUnknown>[3];
};

// Proveniens til "Kilde i Aarbogen" for personer UDEN bog-nummer (de 627 ægtefæller). Kun
// `navn`-faktaet hentes: det er det ene faktum hver person beviseligt har (1756 af 1756), så
// omkostningen er ~1 række pr. person i stedet for hele faktabordet. Forbehold: en person med
// fakta fra flere udgaver får kun navnefaktaets kilde — men netop faldback-mængden har
// gennemgående præcis én kilde, så det koster intet i praksis.
// Tolerant: fejler opslaget, degraderer visningen til det den var før (ingen kilde vist).
// Id-lister i .in() deles i bidder à højst PROVENIENS_IN_CHUNK (en URL med ~1.756 + ~1.756 id'er er for lang og
// rammer gæsternes 3 s-loft), med begrænset parallelitet; et bud på web's feed-bidder (forside/kilder.ts).
export const PROVENIENS_IN_CHUNK = 200;
export const PROVENIENS_PARALLEL = 4;

// Linjernes adelsnavn (plan 2026-11-26-linjernes-adelsnavn): fact på lineage → afklaret konklusion → valgt påstand,
// stykket sammen af core (byggLinjeAdelsnavne; spejl af web/src/data/adelsnavn.ts). Tolerant: fejl → ingen regler.
export async function fetchLinjeAdelsnavne(sb: NonNullable<typeof supabase>): Promise<LinjeAdelsnavne> {
  try {
    const facts = await getAll<{ id: number; subjekt_id: number }>(() =>
      sb.from('fact').select('id,subjekt_id').eq('subjekt_type', 'lineage').eq('faktatype', 'adelsnavn').order('id'));
    if (!facts.length) return {};
    const conclusions = await getAll<{ target_id: number; valgt_assertion_id: number | null }>(() =>
      sb.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact').eq('status', 'afklaret')
        .in('target_id', facts.map((f) => f.id)).order('id'));
    const assertionIds = conclusions.map((c) => c.valgt_assertion_id).filter((v): v is number => v != null);
    if (!assertionIds.length) return {};
    const assertions = await getAll<{ id: number; vaerdi_tekst: string | null }>(() =>
      sb.from('assertion').select('id,vaerdi_tekst').in('id', assertionIds).order('id'));
    return byggLinjeAdelsnavne(facts, conclusions, assertions);
  } catch (e) {
    console.warn('[loadFromSupabase] linjernes adelsnavn utilgængelige — ingen formel navneform:', e);
    return {};
  }
}

export async function fetchNavnProveniens(sb: NonNullable<typeof supabase>): Promise<CitationProvenanceRow[]> {
  try {
    const facts = await getAll<{ id: number; subjekt_id: number }>(() =>
      sb.from('fact').select('id,subjekt_id').eq('subjekt_type', 'person').eq('faktatype', 'navn').order('id'));
    if (!facts.length) return [];
    const asserts = (await mapLimited(chunks(facts.map((f) => f.id), PROVENIENS_IN_CHUNK), PROVENIENS_PARALLEL, (ids) =>
      getAll<{ id: number; target_id: number }>(() =>
        sb.from('assertion').select('id,target_id').eq('target_type', 'fact').in('target_id', ids).order('id')))).flat();
    if (!asserts.length) return [];
    const cits = (await mapLimited(chunks(asserts.map((a) => a.id), PROVENIENS_IN_CHUNK), PROVENIENS_PARALLEL, (ids) =>
      getAll<RaaCitationRow>(() =>
        sb.from('citation').select('assertion_id,side,source:source_id(titel,udgave)').in('assertion_id', ids).order('id')))).flat();
    const personAfFact = new Map(facts.map((f) => [f.id, String(f.subjekt_id)]));
    const personAfAssert = new Map(asserts.map((a) => [a.id, personAfFact.get(a.target_id) ?? '']));
    return citationRowsTilProveniens(cits, personAfAssert);
  } catch (e) {
    console.warn('[loadFromSupabase] citation-proveniens utilgængelig — ægtefæller vises uden kilde:', e);
    return [];
  }
}

async function fetchParentsUnknownRows(sb: NonNullable<typeof supabase>): Promise<ParentsUnknownRows> {
  const empty: ParentsUnknownRows = { facts: [], conclusions: [], assertions: [], citations: [] };
  try {
    const facts = await getAll<ParentsUnknownRows['facts'][number]>(() =>
      sb.from('fact').select('id,subjekt_id').eq('subjekt_type', 'person').eq('faktatype', 'forældre_ukendt').order('id'),
    );
    if (!facts.length) return empty;
    const factIds = facts.map((f) => f.id);
    const conclusions = await getAll<ParentsUnknownRows['conclusions'][number]>(() =>
      sb.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact').eq('status', 'afklaret').in('target_id', factIds).order('id'),
    );
    const assertionIds = conclusions.map((c) => c.valgt_assertion_id).filter((v): v is number | string => v != null);
    if (!assertionIds.length) return { facts, conclusions, assertions: [], citations: [] };
    const [assertions, citations] = await Promise.all([
      getAll<ParentsUnknownRows['assertions'][number]>(() =>
        sb.from('assertion').select('id,vaerdi_tekst').in('id', assertionIds).order('id')),
      getAll<ParentsUnknownRows['citations'][number]>(() =>
        sb.from('citation').select('assertion_id,citat_tekst,source_id,side_trykt,source:source_id(udgave,titel)').in('assertion_id', assertionIds).order('id')),
    ]);
    return { facts, conclusions, assertions, citations };
  } catch (e) {
    console.warn('[loadFromSupabase] forældre_ukendt-markeringer utilgængelige — ingen kandidat-ringe:', e);
    return empty;
  }
}
