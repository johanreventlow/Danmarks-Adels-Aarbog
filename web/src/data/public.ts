// Lean offentlige læse-queries til publikums-visningerne (Godser, Våben, Om, person-detalje).
// Fejlregel (review 36 K4): en hentning, hvis kalder viser en fejl med »Prøv igen« (besiddelser, ejerrække,
// persondetalje), KASTER — en databasefejl må ikke ligne tomme data. Kun ren ekstra pynt uden fejl-UI går gennem
// safe() nedenfor og giver en tom-tilstand (logget i konsollen).
import { tagVersion } from './tidligKreds';
import { supabase } from '../supabase';
import type { Model } from './types';
import type { EjerRelation } from './ejerraekke';
import { byggAboutSections, type AboutSection, type RawAboutRow, type RawAboutLineage, buildBioSourceVersions, mapPublicBioSourceVersionsV2 as mapCorePublicBioSourceVersionsV2, selectDefaultPublicBioSourceVersionV2, buildBioVersions, getAll, buildProvenanceSources, citationRowsTilProveniens, buildPersonFacts, egneKilderFraSvar, kildeopslagIder, type PaastandMedCitationer, estateKanonisk, estateErSammenlagt, erIkkeGods, erBesiddelse, periodeTekst, samlEmbeder, BESIDDELSE_ROLLER, type BioSourceVersion, type BioSourceVersionV2, type NarrativeCand, type PersonFactView, type PublicPersonFactRow, type RaaCitationRow, type SourceRef, type Udgave, type UdgaveFaktaInput, stedForFaktaFraRaekker, medForfaedre, UDEN_NAVN, type ForaeldreRaekke, type StedForFakta, type StedRaekke } from '@daa/core';
import type { VaabenKobling, VaabenLinje, VaabenRaekke } from '@daa/core';
import { laesCitationer } from './citationLaes';
import { SLUKKET_ENIGHED } from './udgaver';
import { hentSlaegtRaekker } from './slaegtRaekker';
import { hentGeoDetaljer, hentPersonDetaljer } from './stedDetaljer';
import { fetchPersonMedia, fetchObjectMedia, fetchMediaAfSlags, type MediaItem } from './media';

// Rå narrativ-række med source-join (PostgREST embedded resource).
type RawNarr = { id: number; subjekt_id: number | string; tekst: string | null; source_id: number | null; source: { slags: string | null; aar: number | null; udgave: string | null } | null };

class PublicNarrativeFetchError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'PublicNarrativeFetchError';
  }
}

// Tolerant fallback — en dokumenteret undtagelse fra fejlreglen øverst (review 36 K4). Kun for hentninger, hvis
// kaldere IKKE har en fejl-tilstand, og hvor en tom visning er acceptabel: fetchVaabenGrundlag (slægtens våben + feedets våbenkort),
// og fetchEstateInfo (besiddelsens historik/beliggenhed/billeder; ejerrækken har sin egen
// fejl). Kalderne sætter også selv tom ved .catch. Får en af dem en fejl-UI, skal den ud af safe() og kaste.
async function safe<T>(fn: () => Promise<T>, fallback: T, label: string): Promise<T> {
  try {
    return await fn();
  } catch (e) {
    console.warn(`[public] ${label} fejlede:`, e);
    return fallback;
  }
}

// Pakker et supabase-{data,error}-svar ud: kaster ved .error (en kastende hentning når kalderens fejl-UI; inde i
// safe() logges den og giver tom),
// returnerer ellers data. supabase-js kaster ikke selv, så uden dette bliver en RLS-/grant-fejl
// tavst til tom-tilstand (review 27 R1).
export function orThrow<T>(res: { data: T; error: unknown }, label: string): T {
  if (res.error) throw Object.assign(new Error(`${label}: ${(res.error as { message?: string })?.message ?? 'ukendt fejl'}`), { cause: res.error });
  return res.data;
}

// Den offentlige RPC er den eneste record-aware indgang. Udtræk felt-for-felt,
// så eventuelle fremtidige/private kolonner aldrig bliver en del af UI-kontrakten.
export function mapPublicBioSourceVersions(rows: unknown[]): BioSourceVersion[] {
  return buildBioSourceVersions(rows.flatMap((row) => {
    if (typeof row !== 'object' || row === null) return [];
    const value = row as Record<string, unknown>;
    const kind = value.provenance_kind;
    if ((kind !== 'source_record' && kind !== 'legacy_narrative')
      || (value.record_ref !== null && typeof value.record_ref !== 'string')
      || typeof value.source_label !== 'string' || typeof value.record_label !== 'string'
      || typeof value.narrative_text !== 'string' || typeof value.citation_label !== 'string') return [];
    return [{
      record_ref: value.record_ref,
      source_label: value.source_label,
      record_label: value.record_label,
      narrative_text: value.narrative_text,
      citation_label: value.citation_label,
      provenance_kind: kind,
    }];
  }));
}

// V2 validation and ordering live in core so web and mobile cannot diverge.
// It throws on malformed RPC rows; callers keep that as an explicit v2 fetch
// failure instead of guessing from the direct narrative table.
export function mapPublicBioSourceVersionsV2(rows: unknown[]) {
  return mapCorePublicBioSourceVersionsV2(rows);
}

// ejerIds: rå person-id'er med en besiddelsesrolle (ejer, medejer, panthaver; før samme_som-fletning); ownerCount tælles om mod modellen i Folgesvend.
export type EstateItem = { id: string; navn: string; slags: string; ownerCount: number; ejerIds?: string[]; slaegtIder?: readonly string[] }; // slaegtIder: databasens svar (fetchBesiddelseSlaegter)
export type ArmsItem = VaabenRaekke & { media: MediaItem[]; slaegtSlug?: string }; // slaegtSlug: den slægt, våbnet er koblet til; udeladt = standardslægten
export type EstateInfo = { narrativ: string; sted: string; media: MediaItem[] };

type RawEstate = { id: number; navn: string | null; slags: string | null };
type RawEstateRel = { subjekt_id: number; objekt_id: number; rolle: string | null; periode_raw: string | null };

// »Hører under«: en gård hørte under et majorat (grevskab/baroni/stamhus) i en periode (#471).
export type HoererUnder = { gaard: string; majorat: string; periode: string };
export type EstatesData = {
  estates: EstateItem[];
  // sammenlagt gods → det gods, det blev lagt ind i (alle id'er som tekst). Sammenlagte rækker står ikke i `estates`;
  // en kreds er ingen sammenlægning (estateKanonisk i @daa/core, samme regel som mobilen).
  sammenlagt: Map<string, string>;
  hoererUnder: HoererUnder[];
  // Rækker markeret »ikke et gods« (bogen nævner intet gods): skjult fra lister, søgning, feed og kort, men direkte
  // link til /besiddelse/<id> viser dem (#471).
  ikkeGods: EstateItem[];
};

type RawEstateGodsRel = { subjekt_id: number; objekt_id: number; rolle: string | null; periode_raw: string | null };

// Kaster ved fejl (fase 7b): en fejlet hentning må ikke ligne »ingen besiddelser«. ownerCount er antal forskellige
// ejere (personer), ikke ejer-relationer — samme person med to perioder er én ejer.
// Gods→gods-relationerne (sammenlagt_i, hører_under) hentes i ÉT filtreret opslag (ikke pr. gods). En fejl dér kaster
// som de andre opslag: uden dem stod de sammenlagte dublet-skaller som ekstra godser uden ejere (#471, projektejerens
// afgørelse 29/11), så besiddelsessiderne siger fejlen og kan prøve igen.
export async function fetchEstates(): Promise<EstatesData> {
  const [estates, rels, godsRels] = await Promise.all([
    getAll<RawEstate>(() => supabase.from('estate').select('id,navn,slags').order('id')),
    getAll<{ subjekt_id: number; objekt_id: number }>(() => supabase.from('relation').select('subjekt_id,objekt_id')
      .eq('objekt_type', 'estate').eq('subjekt_type', 'person').in('rolle', [...BESIDDELSE_ROLLER]).order('id')),
    getAll<RawEstateGodsRel>(() => supabase.from('relation').select('subjekt_id,objekt_id,rolle,periode_raw')
      .eq('subjekt_type', 'estate').eq('objekt_type', 'estate').in('rolle', ['sammenlagt_i', 'hører_under']).order('id')),
  ]);
  const ejere: Record<string, Set<string>> = {};
  rels.forEach((r) => { (ejere[String(r.objekt_id)] ??= new Set()).add(String(r.subjekt_id)); });
  const sammenlagt = new Map<string, string>();
  godsRels.filter((r) => r.rolle === 'sammenlagt_i').forEach((r) => sammenlagt.set(String(r.subjekt_id), String(r.objekt_id)));
  const kendt = new Set(estates.map((e) => String(e.id)));
  const hoererUnder: HoererUnder[] = [];
  const set = new Set<string>();
  godsRels.filter((r) => r.rolle === 'hører_under').forEach((r) => {
    const gaard = estateKanonisk(String(r.subjekt_id), sammenlagt), majorat = estateKanonisk(String(r.objekt_id), sammenlagt);
    const nøgle = `${gaard}|${majorat}|${r.periode_raw ?? ''}`;
    if (gaard === majorat || !kendt.has(gaard) || !kendt.has(majorat) || set.has(nøgle)) return;
    set.add(nøgle);
    hoererUnder.push({ gaard, majorat, periode: r.periode_raw ?? '' });
  });
  const alle = estates
    .filter((e) => !estateErSammenlagt(String(e.id), sammenlagt))
    .map((e) => ({ id: String(e.id), navn: e.navn ?? UDEN_NAVN, slags: e.slags ?? '', ownerCount: ejere[String(e.id)]?.size ?? 0, ejerIds: [...(ejere[String(e.id)] ?? [])] }))
    .sort((a, b) => b.ownerCount - a.ownerCount || a.navn.localeCompare(b.navn, 'da'));
  return { estates: alle.filter((e) => !erIkkeGods(e.slags)), sammenlagt, hoererUnder, ikkeGods: alle.filter((e) => erIkkeGods(e.slags)) };
}

/** Besiddelse → de slægter, dens synlige ejere hører til; tom liste = ingen kendt. Til sider, der kun har én slægts udsnit og derfor ikke selv kan
 * regne det ud af ejerne (#622). Kaster ved fejl. */
export async function fetchBesiddelseSlaegter(): Promise<Map<string, readonly string[]>> {
  const { data, error } = await supabase.rpc('public_besiddelse_slaegter', {}, { get: true });
  if (error) throw error;
  const { besiddelser } = data as { besiddelser: { estate_id: number | string; slaegter: (number | string)[] }[] };
  return new Map(besiddelser.map((b) => [String(b.estate_id), b.slaegter.map(String)]));
}

// Ejer-relationerne for én besiddelse. En relation kan være registreret under et foldet alias-person-id → kanonisér
// via model.canonicalIdById. Navne, rækkefølge og udeladelse af ejere, læseren ikke kan se, sker i byggEjerraekke.
// Kaster ved fejl (fase 7b): en fejlet hentning må ikke ligne »ingen ejere«.
export async function fetchEstateOwners(estateId: string, model: Model | null): Promise<EjerRelation[]> {
  const canon = (id: string) => model?.canonicalIdById?.[id] ?? id;
  const rows = await getAll<RawEstateRel>(() =>
    supabase.from('relation').select('subjekt_id,objekt_id,rolle,periode_raw')
      .eq('objekt_type', 'estate').eq('objekt_id', Number(estateId)).eq('subjekt_type', 'person').in('rolle', [...BESIDDELSE_ROLLER]).order('id'));
  return rows.map((r) => ({ personId: canon(String(r.subjekt_id)), periode: r.periode_raw ?? '' }));
}

export type VaabenGrundlag = {
  vaaben: VaabenRaekke[];
  koblinger: VaabenKobling[];
  medierPrVaaben: Record<string, MediaItem[]>;
  linjer: (VaabenLinje & { kode: string | null })[];
  slaegtIdBySlug: Record<string, string>;
};

export const TOMT_VAABENGRUNDLAG: VaabenGrundlag = {
  vaaben: [], koblinger: [], medierPrVaaben: {}, linjer: [], slaegtIdBySlug: {},
};

async function laesVaabenRaekker(): Promise<VaabenRaekke[]> {
  const rows = await getAll<{ id: number; blasonering: string | null; note: string | null }>(() =>
    supabase.from('coat_of_arms').select('id,blasonering,note').order('id'));
  return rows.map((r) => ({ id: String(r.id), blasonering: r.blasonering ?? '', note: r.note ?? '' }));
}

export function fetchVaabenGrundlag(): Promise<VaabenGrundlag> {
  return safe(async () => {
    const [vaaben, relationer, linjer, slaegter] = await Promise.all([
      laesVaabenRaekker(),
      getAll<{ subjekt_type: string; subjekt_id: number; objekt_id: number }>(() =>
        supabase.from('relation').select('subjekt_type,subjekt_id,objekt_id')
          .in('subjekt_type', ['slaegt', 'lineage']).eq('objekt_type', 'coat_of_arms').eq('rolle', 'vaaben').order('id')),
      getAll<{ id: number; navn: string | null; kode: string | null; slaegt_id: number | null }>(() =>
        supabase.from('lineage').select('id,navn,kode,slaegt_id').order('kode', { ascending: true }).order('id')),
      hentSlaegtRaekker(),
    ]);
    // Galleriet må kun vises, når mærkekoblingerne kunne læses.
    const medier = await fetchObjectMedia('coat_of_arms', vaaben.map((v) => Number(v.id)), { kastVedFejl: true });
    return {
      vaaben,
      koblinger: relationer.map((r) => ({ ejerType: r.subjekt_type as VaabenKobling['ejerType'], ejerId: String(r.subjekt_id), vaabenId: String(r.objekt_id) })),
      medierPrVaaben: Object.fromEntries(medier),
      linjer: linjer.map((l) => ({ id: String(l.id), navn: l.navn ?? 'Linje uden navn', kode: l.kode, slaegtId: l.slaegt_id == null ? null : String(l.slaegt_id) })),
      slaegtIdBySlug: Object.fromEntries(slaegter.flatMap((s) => (s.slug ? [[s.slug, String(s.id)]] : []))),
    };
  }, TOMT_VAABENGRUNDLAG, 'fetchVaabenGrundlag');
}

// Bogens våbenbilleder til våbensidens galleri (runde 3). Ren pynt: en fejl giver et tomt galleri, ikke en fejlside.
export function fetchVaabenGalleri(): Promise<MediaItem[]> {
  return safe(() => fetchMediaAfSlags('våben', { udeladVaabenAfbildninger: true }), [], 'fetchVaabenGalleri');
}

// Gods-detalje: historik-narrativ (offentlig) + beliggenhed (place via sted_id). Tolerant.
export function fetchEstateInfo(estateId: string): Promise<EstateInfo> {
  return safe(async () => {
    // Medie-fetchen afhænger kun af estateId → kør den samtidig med narrativ/sted-kæden (ikke bagefter).
    const mediaP = fetchObjectMedia('estate', [Number(estateId)]);
    const [narr, est] = await Promise.all([
      supabase.from('narrative').select('tekst').eq('subjekt_type', 'estate').eq('subjekt_id', Number(estateId))
        .eq('privat', false).order('id', { ascending: true }).limit(1),
      supabase.from('estate').select('sted_id').eq('id', Number(estateId)).maybeSingle(),
    ]);
    const narrativ = ((orThrow(narr, 'fetchEstateInfo/narrative') ?? [])[0] as { tekst: string | null } | undefined)?.tekst ?? '';
    let sted = '';
    const stedId = (orThrow(est, 'fetchEstateInfo/estate') as { sted_id: number | null } | null)?.sted_id;
    if (stedId) {
      const plRes = await supabase.from('place').select('navn').eq('id', stedId).maybeSingle();
      const pl = orThrow(plRes, 'fetchEstateInfo/place');
      sted = (pl as { navn: string | null } | null)?.navn ?? '';
    }
    const media = (await mediaP).get(estateId) ?? [];
    return { narrativ, sted, media };
  }, { narrativ: '', sted: '', media: [] }, 'fetchEstateInfo');
}

// --- Person-detalje (bio + embeder + godser) til højre-panelet ---

// Slå organisation/estate-navne op i ét hug (delt af person-detalje + relations-læsning).
export async function resolveOrgEstateNames(orgIds: number[], estIds: number[]): Promise<{ org: Map<string, string>; estate: Map<string, string>; estateIkkeGods: Set<string> }> {
  const [orgs, ests] = await Promise.all([
    orgIds.length ? supabase.from('organisation').select('id,navn').in('id', orgIds) : Promise.resolve({ data: [] as { id: number; navn: string | null }[], error: null }),
    estIds.length ? supabase.from('estate').select('id,navn,slags').in('id', estIds) : Promise.resolve({ data: [] as { id: number; navn: string | null; slags: string | null }[], error: null }),
  ]);
  const estRows = orThrow(ests, 'resolveOrgEstateNames/estate') ?? [];
  return {
    org: new Map((orThrow(orgs, 'resolveOrgEstateNames/organisation') ?? []).map((o) => [String(o.id), o.navn ?? ''])),
    estate: new Map(estRows.map((e) => [String(e.id), e.navn ?? ''])),
    // Rækker markeret »ikke et gods«: navnet kan slås op, men personsiden viser dem ikke som besiddelser (#471).
    estateIkkeGods: new Set(estRows.filter((e) => erIkkeGods(e.slags ?? null)).map((e) => String(e.id))),
  };
}

// rolle: rå relation.rolle (titelalgoritmen læser den; label er kun visning)
// relationIds (#552): de relationer, linjen er samlet af, så »Ret« kan finde dem.
export type PersonOffice = { label: string; period: string; rolle: string | null; relationIds?: string[] };
// period: bogens periodetekst for besiddelsen (tom, når bogen ingen angiver).
export type PersonEstate = { id: string; navn: string; personId: string; period: string; relationIds?: string[] };
// bioVersions: alle offentlige DAA-udgave-versioner af biografien, nyeste først (§7.18
// versionsvælger). bio er altid = bioVersions[0]?.tekst (bagudkompatibel — mobile og øvrige
// kaldere der kun læser .bio er upåvirkede).
// sources: kilde udledt af EVIDENSLAGET (citation→source). Hentes kun når personen ikke har et
// bog-nummer (person_external_id) — se hentKilder nedenfor.
// facts/factsError (B11, spec 2026-10-29 §4.3-4.4): personens fakta med kilde fra public_person_facts; en fejl dér
// sætter factsError, så sektionen siger det i stedet for at stå tom, mens resten af detaljen vises.
// facts: forældet i web — brug faktaInput/byggUdgaveFakta (bevares for planens kompatibilitet).
// media: null = personen har billeder, men de er på vej (R38-23: teksten venter ikke på dem); de kommer i mediaSenere,
// som aldrig afvises. [] = ingen billeder, medmindre mediaFejl siger, at de ikke kunne hentes.
// stederUkendt: opslaget af faktaenes steder fejlede, så et tomt stedkort ikke betyder »ingen steder«.
export type BilledSvar = { media: MediaItem[]; mediaFejl: boolean };
export type PersonDetailData = { bio: string; bioVersions: BioSourceVersion[]; offices: PersonOffice[]; estates: PersonEstate[]; media: MediaItem[] | null; mediaSenere?: Promise<BilledSvar>; mediaFejl?: boolean; sources: SourceRef[]; facts: PersonFactView[]; factsError: boolean; stederUkendt?: boolean; faktaInput: UdgaveFaktaInput | null };

// Det, personsiden viser (#622 trin 4): teksten først; embedernes og godsernes navne og kilderne kan komme bagefter, som billederne.
// null: ikke hentet endnu (navneSenere/kilderSenere, som aldrig afvises) eller ikke til at hente (navneFejl/kilderFejl), aldrig »ingen«.
// forventet: hvad der er på vej, fra relationerne selv, så pladsen og titlen under navnet er rigtige fra start.
export type NavneSvar = { offices: PersonOffice[] | null; estates: PersonEstate[] | null; navneFejl: boolean };
export type KildeSvar = { sources: SourceRef[] | null; kilderFejl: boolean };
export type SideDetalje = Omit<PersonDetailData, 'offices' | 'estates' | 'sources'> & Pick<NavneSvar, 'offices' | 'estates'> & Pick<KildeSvar, 'sources'> & {
  forventet?: { offices: Omit<PersonOffice, 'label'>[]; estates: Omit<PersonEstate, 'navn'>[] };
  navneSenere?: Promise<NavneSvar>; navneFejl?: boolean; kilderSenere?: Promise<KildeSvar>; kilderFejl?: boolean;
};

type RawPersonRel = {
  id?: number | string;
  subjekt_id: number | string; objekt_type: string; objekt_id: number; rolle: string | null; periode_raw: string | null;
  period_type?: string | null; // #530: 'floruit' = embedet er kun belagt på datoen (»nævnt som …«)
};

// #687: personens faktums steder (fact.sted_id → place) og detaljer (fact_steddetalje) til faktumlinjen. Tolerant: enhver
// fejl — også en synkron — giver null (»ukendt«), så linjerne står uden sted og aldrig med en fejlbesked (ingen orThrow). Samme
// select-streng som mobilens personFakta.ts (paritetstesten).
async function fetchStedForFakta(numIds: number[]): Promise<StedForFakta | null> {
  try {
    // Teksten venter på stederne: detaljerne hentes samtidig, ikke bagefter (#622). Før personens egne stedfakta, så et kast dér ikke efterlader dem.
    const paaPersonen = hentPersonDetaljer(supabase, numIds);
    const res = await supabase.from('fact').select('id,sted_id,faktatype,place:sted_id(navn,type,parent_id)')
      .eq('subjekt_type', 'person').in('subjekt_id', numIds).not('sted_id', 'is', null);
    if (!res || res.error || !Array.isArray(res.data)) return null;
    const raekker = res.data as unknown as StedRaekke[];
    const kort = stedForFaktaFraRaekker(raekker, await paaPersonen ?? await hentGeoDetaljer(supabase, raekker.map((r) => r.id)));
    // #731: forælderkæden til uenighedsnoterne; fejl giver kaedeUkendt, aldrig {}
    return await medForfaedre(kort, async (ids) => {
      const r = await supabase.from('place').select('id,parent_id').in('id', ids);
      return !r || r.error || !Array.isArray(r.data) ? null : (r.data as ForaeldreRaekke[]);
    });
  } catch {
    return null;
  }
}

// Proveniens for personer UDEN bog-nummer (de 627 ægtefæller): fact → assertion → citation →
// source. Tre flade opslag, fordi assertion.target_id er polymorf og derfor uden FK at neste på.
async function fetchProveniens(numIds: number[]): Promise<SourceRef[]> {
  if (!numIds.length) return [];
  // Fejl i fact/assertion kaster (review 36 K4): personsiden viser fejlen med »Prøv igen« frem for »ingen kilde«.
  // Citationerne læses tolerant af laesCitationer (dokumenteret overgang til 6e-2's DDL).
  const facts = orThrow(await supabase.from('fact')
    .select('id,subjekt_id').eq('subjekt_type', 'person').in('subjekt_id', numIds), 'fetchProveniens/fact');
  const factRows = (facts ?? []) as { id: number; subjekt_id: number }[];
  if (!factRows.length) return [];
  const asserts = orThrow(await supabase.from('assertion')
    .select('id,target_id').eq('target_type', 'fact').in('target_id', factRows.map((f) => f.id)), 'fetchProveniens/assertion');
  const assertRows = (asserts ?? []) as { id: number; target_id: number }[];
  if (!assertRows.length) return [];
  const assertIds = assertRows.map((a) => a.id);
  const cits = await laesCitationer((medSideTrykt) => supabase.from('citation')
    .select(medSideTrykt ? 'assertion_id,side,side_trykt,source:source_id(titel,udgave)' : 'assertion_id,side,source:source_id(titel,udgave)')
    .in('assertion_id', assertIds));
  const personAfFact = new Map(factRows.map((f) => [f.id, String(f.subjekt_id)]));
  const personAfAssert = new Map(assertRows.map((a) => [a.id, personAfFact.get(a.target_id) ?? '']));
  const rows = citationRowsTilProveniens((cits ?? []) as unknown as RaaCitationRow[], personAfAssert);
  // Alle medlems-id'er hører til den samme foldede person her, så de samles under én nøgle.
  const perPerson = buildProvenanceSources(rows, Object.fromEntries(numIds.map((n) => [String(n), String(numIds[0])])));
  return perPerson[String(numIds[0])] ?? [];
}

// Relationernes id'er som tekst, uden gentagelser; ingen id'er = intet felt.
function medRelationIds(ider: (string | null)[]): { relationIds?: string[] } {
  const ud = [...new Set(ider.filter((x): x is string => x != null))];
  return ud.length ? { relationIds: ud } : {};
}
const relationId = (r: RawPersonRel): string | null => (r.id == null ? null : String(r.id));

// Samling, etiket og kronologi (#444) står i @daa/core (samlEmbeder), fælles med redaktionens side.
function byggEmbeder(rels: RawPersonRel[], navn: (id: string) => string | null): PersonOffice[] {
  return samlEmbeder(
    rels.filter((r) => r.objekt_type === 'organisation').map((r) => ({
      relationId: relationId(r),
      personId: String(r.subjekt_id),
      rolle: r.rolle ?? null,
      organisation: navn(String(r.objekt_id)),
      organisationId: String(r.objekt_id),
      periode: r.periode_raw,
      periodType: r.period_type ?? null,
    })),
  ).map((l) => ({ label: l.label, period: l.periode, rolle: l.rolle, ...medRelationIds(l.raekker.map((r) => r.relationId)) }));
}

// Kun besiddelser (ejer, medejer, panthaver); en forpagter eller lejer er ikke en besiddelse. Perioden bæres med, og
// samme person + gods + periode er én række, men to perioder på samme gods bevares begge.
function byggBesiddelser(rels: RawPersonRel[], navn: (id: string) => string, ikkeGods: Set<string>): PersonEstate[] {
  const ud = new Map<string, { estate: PersonEstate; ider: (string | null)[] }>();
  for (const r of rels) {
    if (r.objekt_type !== 'estate' || !erBesiddelse(r.rolle) || ikkeGods.has(String(r.objekt_id))) continue;
    const e = { id: String(r.objekt_id), navn: navn(String(r.objekt_id)), personId: String(r.subjekt_id), period: periodeTekst(r.periode_raw ?? '') };
    const k = `${e.personId}|${e.id}|${e.period}`;
    const kendt = ud.get(k);
    if (kendt) kendt.ider.push(relationId(r));
    else ud.set(k, { estate: e, ider: [relationId(r)] });
  }
  return [...ud.values()].map(({ estate, ider }) => ({ ...estate, ...medRelationIds(ider) }));
}

type Embeder = { offices: PersonOffice[]; estates: PersonEstate[] };
// Det, relationerne selv siger, før navnene er slået op.
function forventedeEmbeder(rels: RawPersonRel[]): NonNullable<SideDetalje['forventet']> {
  return {
    offices: byggEmbeder(rels, (id) => id).map(({ period, rolle }) => ({ period, rolle })),
    estates: byggBesiddelser(rels, () => '', new Set()).map(({ id, personId, period }) => ({ id, personId, period })),
  };
}
async function hentEmbeder(rels: RawPersonRel[], forventet: NonNullable<SideDetalje['forventet']>): Promise<Embeder> {
  if (!forventet.offices.length && !forventet.estates.length) return { offices: [], estates: [] };
  const ider = (type: string) => rels.filter((r) => r.objekt_type === type).map((r) => r.objekt_id);
  // Databasevagterne (ESTATE_SAMMENLAGT_HAR_KOBLINGER/ESTATE_ER_SAMMENLAGT) sikrer, at en besiddelse aldrig peger på et
  // sammenlagt gods, så personsiden bruger id'erne direkte (ingen ekstra rundtur).
  const { org, estate, estateIkkeGods } = await resolveOrgEstateNames(ider('organisation'), ider('estate'));
  return {
    offices: byggEmbeder(rels, (id) => org.get(id) ?? null),
    estates: byggBesiddelser(rels, (id) => estate.get(id) || `#${id}`, estateIkkeGods),
  };
}

// En del, der ikke må holde teksten tilbage. nu(): værdien, hvis den er landet; senere: afvises aldrig, og en fejl er ikke »ingen«.
function efterTeksten<T>(loefte: Promise<T>, label: string): { nu: () => T | null; senere: Promise<T | null> } {
  let landet: T | null = null;
  const senere = loefte.then((v) => (landet = v), (e) => { console.warn(`[public] ${label} kunne ikke hentes:`, e); return null; });
  return { nu: () => landet, senere };
}

// Hvem har skrevet de påstande, der hverken har kilde eller bogpost, og hvilken kildetekst hører til dem (#552, spec
// 2026-12-23 §6.1)? Reglen står i @daa/core (kildeopslagIder, egneKilderFraSvar); her hentes. Enhver fejl, også et svar
// uden alle de spurgte påstande, giver tomme felter og fejlet = true — fakta vises stadig; det er ikke en faktafejl.
// Ingen bidder (mobilen har dem): svaret gælder én persons påstande, og opslaget skal være ét. Id'erne står i adressen
// med op til ca. 10 tegn hver, så grænsen for en adresse (omkring 16 kB) nås først omkring 1.500 påstande.
type EgneKilder = { fritekstKilde: Record<string, string[]>; egneUdenKilde: ReadonlySet<string>; fejlet: boolean };

async function fetchEgneKilder(rows: PublicPersonFactRow[]): Promise<EgneKilder> {
  const ids = kildeopslagIder(rows);
  const tomt = (fejlet: boolean): EgneKilder => ({ fritekstKilde: {}, egneUdenKilde: new Set(), fejlet });
  if (!ids.length) return tomt(false);
  try {
    // .is på den indlejrede tabel (uden !inner): noter på registrerede kilder sendes ikke til læserens browser.
    const res = await supabase.from('assertion').select('id,uforanderlig,citation(citat_tekst,source_id)')
      .is('citation.source_id', null).in('id', ids as unknown as number[]);
    if (res.error || !Array.isArray(res.data)) return tomt(true);
    const raekker = res.data as unknown as PaastandMedCitationer[];
    const faaet = new Set(raekker.map((a) => String(a.id)));
    if (ids.some((id) => !faaet.has(id))) return tomt(true);
    return { ...egneKilderFraSvar(rows, raekker), fejlet: false };
  } catch {
    return tomt(true);
  }
}

// Redaktøren ser levende (decisions 2026-11-13, trin 2). Udgivelsesreglen tillader aldrig udgivelse af en levende,
// privat eller staged persons biografi (publication_allowed er bagt ind i den hash-bundne tilstand), så den findes kun
// som kladde. En nyligt døds udgivne biografi er skjult, til de ti år er gået (#909), og hentes samme vej. For redaktøren hentes kladden med kildehenvisning fra den eksisterende redaktør-RPC for de medlemmer,
// gæster ikke kan se, og mærkes kunRedaktion. En fejl logges og koster kun det berørte medlems kladder; resten af
// personsiden står. redaktionRead importerer public.ts, derfor dynamisk import (bryder cirklen og holder koden ude af
// læserens vej).
const KLADDE_STATUS = new Set(['draft', 'published', 'stale_published']);
async function fetchRedaktionKladder(numIds: number[]): Promise<BioSourceVersionV2[]> {
  try {
    // Databasen afgør, hvem gæster ikke kan se (også en nyligt død, #909).
    const svarene = await Promise.all(numIds.map((pid) => supabase.rpc('person_offentlig', { pid })));
    const fejl = svarene.find((r) => r.error);
    if (fejl) {
      console.warn('[fetchPersonDetail] redaktørens kladder: personopslag fejlede — ingen kladder:', fejl.error);
      return [];
    }
    const skjulte = numIds.filter((_, i) => svarene[i].data !== true)
      .filter((n) => Number.isSafeInteger(n) && n > 0)
      .sort((a, b) => a - b);
    if (!skjulte.length) return [];
    const { mapNarrativeRecordRows } = await import('./redaktionRead');
    const svar = await Promise.all(skjulte.map(async (pid) => {
      try {
        const r = await supabase.rpc('red_person_narrative_records', { p_person_id: pid });
        if (r.error || !Array.isArray(r.data)) throw new Error(String((r.error as { message?: string } | null)?.message ?? 'svar er ikke en liste'));
        return mapNarrativeRecordRows(r.data as Parameters<typeof mapNarrativeRecordRows>[0]).records
          .filter((x) => KLADDE_STATUS.has(x.status) && x.text.trim() !== '')
          .map((x): BioSourceVersionV2 => ({
            personId: pid, sourceId: x.sourceId, sourceYear: x.sourceYear, recordOrder: null,
            sourceRecordRef: x.sourceRecordRef, recordRef: x.sourceRecordRef,
            sourceLabel: x.sourceLabel, recordLabel: x.recordLabel, citationLabel: x.citationLabel,
            narrativeText: x.text.trim(), provenanceKind: 'source_record', kunRedaktion: true,
          }));
      } catch (e) {
        console.warn(`[fetchPersonDetail] redaktørens kladder for person ${pid} fejlede — ingen kladder for den:`, e);
        return [] as BioSourceVersionV2[];
      }
    }));
    return svar.flat();
  } catch (e) {
    console.warn('[fetchPersonDetail] redaktørens kladder fejlede — ingen kladder:', e);
    return [];
  }
}

// »Kilde i Aarbogen« for en person uden bogens nummer, hentet for sig (#607 pkt 3c: personsidens cache henter detaljen,
// før modellen afgør, om kilderne behøves, og lægger dem til bagefter). Samme opslag som fetchPersonDetail(…, true).
export function hentPersonKilder(memberIds: string[]): Promise<SourceRef[]> {
  return fetchProveniens(memberIds.map(Number).filter((n) => !Number.isNaN(n)));
}

// Narrativ-kontraktens version (#607 pkt 3b): én gang pr. side-indlæsning, ikke én ekstra rundtur før hver persons
// biografi. Versionen skifter kun ved en deploy af databasen, og så indlæses siden alligevel igen ved næste besøg.
// Kun et gyldigt svar gemmes; en fejl prøves igen ved næste person.
let kontraktVersion: Promise<number> | null = null;
function hentKontraktVersion(rpc: (name: string, args: unknown) => Promise<{ data: unknown; error: unknown }>): Promise<number> {
  if (!kontraktVersion) {
    const loefte = (async () => {
      // Startfilen har måske allerede spurgt (tidligKreds.ts).
      const tidlig = await tagVersion();
      if (Number.isInteger(tidlig?.data)) return tidlig!.data as number;
      let svar: { data: unknown; error: unknown };
      try {
        svar = await rpc('narrative_record_contract_version', {});
      } catch {
        throw new PublicNarrativeFetchError('NARRATIVE_RECORD_CONTRACT_VERSION_UNAVAILABLE');
      }
      if (svar.error || typeof svar.data !== 'number' || !Number.isInteger(svar.data)) {
        throw new PublicNarrativeFetchError('NARRATIVE_RECORD_CONTRACT_VERSION_UNAVAILABLE');
      }
      return svar.data;
    })();
    kontraktVersion = loefte;
    loefte.catch(() => { if (kontraktVersion === loefte) kontraktVersion = null; });
  }
  return kontraktVersion;
}
// Kun til tests: hver test styrer selv kontraktens svar.
export function nulstilKontraktVersion(): void { kontraktVersion = null; }

// memberIds: for en samme_som-foldet person, alle medlems-id'er i gruppen — narrativ + relationer
// unioneres over dem (spec §8). Uden memberIds (ikke-foldet) = kun personens eget id.
// hentKilder: kun sandt når personen mangler bog-nummer, så de ~1129 hovedposter ikke betaler for
// tre ekstra opslag de alligevel ikke bruger.
// redaktoer: kalderen er logget ind med rollen redaktion (kladder for ikke-offentlige medlemmer, se ovenfor).
// Kaster ved fejl (review 36 K4): begge kaldere (personpanelet/-siden og præsenslisten) viser fejlen og kan prøve igen,
// så et fejlet relations-, navne- eller kildeopslag må ikke blive til en tom person. Bevidst tolerante delopslag:
// fakta (factsError), opslaget af redaktørens kilder (kildeopslagFejlet) og kladder, billeder (media.ts) og citationer (laesCitationer).
// delt (personsiden, #622 trin 4): svaret kommer, når teksten er der; navne og kilder følger i SideDetalje's navneSenere og kilderSenere, og en
// fejl dér står i svaret i stedet for at blive kastet.
type DetaljeKontekst = { udgaver: Udgave[]; udgaveForPersonRaekke: Record<string, string> };
export function fetchPersonDetail(id: string, memberIds?: string[], hentKilder?: boolean, udgaveKontekst?: DetaljeKontekst, redaktoer?: boolean): Promise<PersonDetailData>;
export function fetchPersonDetail(id: string, memberIds: string[], hentKilder: boolean, udgaveKontekst: DetaljeKontekst | undefined, redaktoer: boolean, delt: true): Promise<SideDetalje>;
export function fetchPersonDetail(id: string, memberIds?: string[], hentKilder = false, udgaveKontekst?: DetaljeKontekst, redaktoer = false, delt = false): Promise<SideDetalje> {
  const ids = memberIds && memberIds.length ? memberIds : [id];
  const numIds = ids.map(Number).filter((n) => !Number.isNaN(n));
  return (async () => {
    const rpcClient = supabase as unknown as { rpc?: (name: string, args: unknown) => Promise<{ data: unknown; error: unknown }> };
    const hasRpc = typeof rpcClient.rpc === 'function';
    if (!hasRpc) {
      throw new PublicNarrativeFetchError('NARRATIVE_RECORD_CONTRACT_VERSION_UNAVAILABLE');
    }
    const contractVersion = await hentKontraktVersion(rpcClient.rpc!.bind(rpcClient));
    const usesV2 = contractVersion >= 2;
    // Portræt/materiale: union over foldede medlems-id'er (afbildet person→media). RLS-gatet. Bølgen nedenfor venter kun på
    // svaret på, om der er billeder; er selve billederne ikke færdige med den, kommer de i mediaSenere (R38-23).
    let billeder: BilledSvar | null = null;
    let antalBilleder = 0;
    let koblingerKendt: () => void = () => {};
    const billederAfklaret = new Promise<void>((r) => { koblingerKendt = r; });
    const mediaSenere: Promise<BilledSvar> = fetchPersonMedia(numIds, {
      kastVedFejl: true, vedKoblinger: (antal) => { antalBilleder = antal; koblingerKendt(); },
    }).then(
      // Koblinger uden ét viseligt billede er en fejl (opslag eller signering), ikke »ingen billeder«.
      (media) => ({ media, mediaFejl: antalBilleder > 0 && !media.some((m) => m.url) }),
      (e) => { console.warn('[public] personens billeder kunne ikke hentes:', e); return { media: [], mediaFejl: true }; },
    );
    void mediaSenere.then((svar) => { billeder = svar; koblingerKendt(); });
    const relationer = getAll<RawPersonRel>(() => supabase.from('relation').select('id,subjekt_id,objekt_type,objekt_id,rolle,periode_raw,period_type')
      .eq('subjekt_type', 'person').in('subjekt_id', numIds).in('objekt_type', ['organisation', 'estate']).order('id'));
    // Navnene og kilderne begynder straks, men bølgen nedenfor venter ikke på dem (#622 trin 4).
    const embeder = relationer.then((r) => hentEmbeder(r, forventedeEmbeder(r)));
    const kilder = hentKilder ? fetchProveniens(numIds) : Promise.resolve([] as SourceRef[]);
    const navne = efterTeksten(embeder, 'embeder og besiddelser');
    const kildeDel = efterTeksten(kilder, 'kilderne');
    const [narr, rels, , rpcVersions, fakta, kladder, stedSvar] = await Promise.all([
      // V1 keeps its existing fallback query.  At contract v2 this query is
      // never issued: event text is available only through the v2 RPC.
      usesV2
        ? Promise.resolve({ data: [] as RawNarr[], error: null })
        : supabase.from('narrative').select('id,subjekt_id,tekst,source_id,source:source_id(slags,aar,udgave)')
          .eq('subjekt_type', 'person').in('subjekt_id', numIds)
          .eq('privat', false).order('id', { ascending: true }),
      relationer,
      billederAfklaret,
      // The contract version, not an RPC error, selects the reader.  A v2
      // failure rejects the complete biography fetch and never reaches v1.
      Promise.resolve()
        .then(() => rpcClient.rpc!(usesV2 ? 'public_person_bio_source_versions_v2' : 'public_person_bio_source_versions', { p_person_ids: numIds }))
        .then((res) => {
          if (res.error || !Array.isArray(res.data)) {
            if (usesV2) throw new PublicNarrativeFetchError('PUBLIC_BIO_SOURCE_V2_UNAVAILABLE');
            return null;
          }
          if (!usesV2) return mapPublicBioSourceVersions(res.data);
          try {
            return mapPublicBioSourceVersionsV2(res.data);
          } catch (e) {
            throw new PublicNarrativeFetchError(String((e as Error)?.message ?? 'PUBLIC_BIO_SOURCE_V2_INVALID'));
          }
        }, () => {
          if (usesV2) throw new PublicNarrativeFetchError('PUBLIC_BIO_SOURCE_V2_UNAVAILABLE');
          // v1: en afvist RPC behandles som et fejlsvar ovenfor — fald tilbage til narrative-tabellen. (Før review 36
          // K4 slugte safe() kastet og gav en helt tom person.)
          return null;
        }),
      // B11: fakta med kilde for alle medlems-id'er; null = fejl (sektionen siger det, resten står).
      Promise.resolve()
        .then(() => rpcClient.rpc!('public_person_facts', { p_person_ids: numIds }))
        .then(async (res) => {
          if (!res || res.error || !Array.isArray(res.data)) return null;
          const rows = res.data as PublicPersonFactRow[];
          // Med fakta, ikke bagefter: kildeteksten afgør, hvilken udgave et faktum hører til.
          return { rows, kilder: await fetchEgneKilder(rows) };
        })
        // .catch, ikke then(_, fejl): også et kast i selve svarbehandlingen må kun ramme fakta-sektionen.
        .catch(() => null),
      usesV2 && redaktoer ? fetchRedaktionKladder(numIds) : Promise.resolve([] as BioSourceVersionV2[]),
      // #687: stedet på faktumlinjen, parallelt med fakta-RPC'en (tolerant, giver {} ved fejl).
      fetchStedForFakta(numIds),
    ]);
    // Udgave-versioner (§7.18): ÉN version pr. DAA-udgave, nyeste først. Kandidater ordnet
    // kanonisk (id) FØRST, så en samme_som-foldet person med narrativ i samme udgave fra
    // flere medlemmer sammenføjer den fulde founder-bio før en kort kryds-reference-stub.
    const candsByMember = new Map<string, NarrativeCand[]>();
    for (const n of (orThrow(narr as { data: unknown; error: unknown }, 'fetchPersonDetail/narrative') ?? []) as RawNarr[]) {
      const k = String(n.subjekt_id);
      const arr = candsByMember.get(k) ?? [];
      arr.push({ narrativeId: n.id, tekst: n.tekst, sourceId: n.source_id, slags: n.source?.slags ?? null, aar: n.source?.aar ?? null, udgave: n.source?.udgave ?? null });
      candsByMember.set(k, arr);
    }
    const orderedIds = [id, ...ids.filter((m) => m !== id)];
    const allCands = orderedIds.flatMap((mid) => candsByMember.get(mid) ?? []);
    const fallbackVersions = buildBioVersions(allCands).map((version) => ({
      recordRef: null,
      sourceLabel: version.udgave ?? (version.aar != null ? String(version.aar) : 'DAA-udgave'),
      recordLabel: 'Overgangsdata',
      narrativeText: version.tekst,
      citationLabel: '',
      provenanceKind: 'legacy_narrative' as const,
    }));
    // Kladderne (kun redaktør, kun ikke-offentlige medlemmer) står efter de offentlige versioner; detail.bio er den
    // offentlige tekst, når den findes. Personsidens udgavevælger kan stadig åbne på en kladde (nyeste udgave), som så
    // bærer mærkatet.
    const v2Versions = [...((rpcVersions ?? []) as BioSourceVersionV2[]), ...kladder];
    const bioVersions = usesV2 ? v2Versions : (rpcVersions && rpcVersions.length ? rpcVersions : fallbackVersions);
    const bio = usesV2
      ? (selectDefaultPublicBioSourceVersionV2((rpcVersions ?? []) as BioSourceVersionV2[])
        ?? selectDefaultPublicBioSourceVersionV2(kladder))?.narrativeText ?? ''
      : bioVersions[0]?.narrativeText ?? '';
    const factRows = fakta?.rows ?? null;
    const facts = factRows ? buildPersonFacts(factRows) : []; // forældet i web — brug faktaInput/byggUdgaveFakta
    const faktaInput: UdgaveFaktaInput | null = factRows
      ? {
        rows: factRows,
        udgaver: udgaveKontekst?.udgaver ?? [],
        udgaveForPersonRaekke: udgaveKontekst?.udgaveForPersonRaekke ?? {},
        fritekstKilde: fakta!.kilder.fritekstKilde,
        egneUdenKilde: fakta!.kilder.egneUdenKilde,
        ...(fakta!.kilder.fejlet ? { kildeopslagFejlet: true as const } : {}),
        slukketEnighed: SLUKKET_ENIGHED,
        stedForFakta: stedSvar ?? {},
      }
      : null;
    const nu: BilledSvar | null = billeder ?? (antalBilleder > 0 ? null : { media: [], mediaFejl: false });
    const tekst = {
      bio, bioVersions, ...(nu ?? { media: null, mediaSenere }), facts,
      factsError: factRows === null, stederUkendt: stedSvar === null || !faktaInput, faktaInput,
    };
    if (!delt) return { ...tekst, ...await embeder, sources: await kilder };
    const forventet = forventedeEmbeder(rels);
    const embederNu = navne.nu() ?? (forventet.offices.length || forventet.estates.length ? null : { offices: [], estates: [] });
    const kilderNu = kildeDel.nu();
    return {
      ...tekst,
      ...(embederNu ?? { offices: null, estates: null, forventet, navneSenere: navne.senere.then((v): NavneSvar => ({ offices: v?.offices ?? null, estates: v?.estates ?? null, navneFejl: !v })) }),
      ...(kilderNu ? { sources: kilderNu } : { sources: null, kilderSenere: kildeDel.senere.then((v): KildeSvar => ({ sources: v, kilderFejl: !v })) }),
    };
  })();
}

// »Om slægten«: afsnittene bygges i @daa/core (omSlaegten.ts), så web og mobil viser dem ens; typerne re-eksporteres
// her for de eksisterende importstier.
export { byggAboutSections };
export type { AboutSection, RawAboutRow, RawAboutLineage };

// Alle slægters rækker i ét svar; siden vælger sin egen slægts med byggAboutSections.
export type AboutRaekker = { rows: RawAboutRow[]; lineageRows: RawAboutLineage[] };

export async function fetchAbout(): Promise<AboutRaekker> {
  // Håndfuld rækker (6 subjekter × få udgaver) — ingen getAll-paginering nødvendig. Rå cast
  // (samme mønster som RawNarr ovenfor): Supabases genererede typer for et embedded
  // source_id(...)-join matcher ikke automatisk to-en-kardinalitet.
  const [narr, lin] = await Promise.all([
    // privat filtreres i query (matcher fetchPersonDetail/fetchEstateInfo); RLS gater også
    // privat for anon+auth — empirisk verificeret mod prod 2026-07-12.
    supabase.from('narrative').select('id,subjekt_type,subjekt_id,source_id,tekst,source:source_id(slags,titel,aar,udgave)').in('subjekt_type', ['slaegt', 'lineage']).eq('privat', false),
    supabase.from('lineage').select('id,navn,kode,slaegt_id').order('kode', { ascending: true }),
  ]);
  const rows = (orThrow(narr, 'fetchAbout/narrative') ?? []) as unknown as RawAboutRow[];
  const lineageRows = (orThrow(lin, 'fetchAbout/lineage') ?? []) as RawAboutLineage[];
  return { rows, lineageRows };
}
