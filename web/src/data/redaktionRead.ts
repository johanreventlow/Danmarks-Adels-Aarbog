// Evidens-read-lag til web-redaktørbordet — porteret fra mobil (mobile/src/data/redaktionRead.ts).
// Modellen er polymorf (assertion/conclusion peger på fact via target_type/target_id UDEN rigtig
// FK), så vi henter N flade queries og joiner i klienten. citation→source HAR FK og nestes.
// joinEvidence er ren/testbar uden net.
import { supabase } from '../supabase';
import { dbId, dbIder, erIkkeGods, erUdgivetSlaegt, slaegtsraekker, GODS_ROLLER, fmtYears, parseYear, getAll, buildMatchPersoner, buildFamilyGraph, sletVejFraPreview, sletSpaerringFraPreview, UDEN_NAVN } from '@daa/core';
import type { Database, SletAarsag, SletSpaerring } from '@daa/core';
import type { RedMatchPerson, MatchPersonRow, MatchFactRow, MatchConcRow, MatchAssertRow, MatchExtIdRow, MatchLineageRow, MatchLivsdatoRow, RawFamilyMember, Union, ParentChild } from '@daa/core';
import { FELT_FAKTATYPE } from './redaktionWrite';
import { resolveOrgEstateNames } from './public';
import { orThrow } from './orThrow';
import { fetchInChunks } from './forside/kilder';
import { kildeAf } from './kildeAf';
import { signPaths, fetchThumbPathByMediaId } from './media';
import { MEDIA_AFBILDET_OBJEKT_TYPER, MEDIA_INTERNE_FELTER_BID } from './mediaKontrakt';
import type { Model } from './types';

// --- Redaktions-person-liste (pagineret, inkl. levende/privat) ---

export type RedPerson = {
  id: string; navn: string; aar: string; born: number | null; levende: boolean; privat: boolean;
  // Proveniens/gennemsigtighed (udledt-slægtsnavn-design §4.4): true når visning_efternavn er
  // afledt af linje-medlemskab. `navn` forbliver den RÅ visning_navn — redaktion collapser/
  // omskriver aldrig bogens påstand, kun et badge markerer at et efternavn er tilføjet ved visning.
  efternavnAfledt: boolean;
  staged: boolean; // ikke publiceret
  fuldtNavn?: string; // bogens navn med slægtsnavnet, til personlisten; tomt = kun `navn`
};
type RawRedPerson = {
  id: number; visning_navn: string | null; visning_fuldt_navn?: string | null; visning_efternavn: string | null; visning_foedt: string | null;
  visning_doed: string | null; levende: boolean | null; privat: boolean | null; staged: boolean | null;
};

export function mapRedPerson(r: RawRedPerson): RedPerson {
  return {
    id: String(r.id),
    navn: r.visning_navn ?? UDEN_NAVN,
    aar: fmtYears(r.visning_foedt, r.visning_doed),
    born: parseYear(r.visning_foedt), // DIREKTE fra fødselsfeltet — aldrig dødsår
    levende: Boolean(r.levende),
    privat: Boolean(r.privat),
    efternavnAfledt: r.visning_efternavn != null,
    staged: Boolean(r.staged),
    fuldtNavn: r.visning_fuldt_navn?.trim() || undefined,
  };
}

// Uden id: alle. Med id: kun den persons linje, efter en rettelse (#860 R39-10).
export async function fetchRedaktionPersoner(id?: string): Promise<RedPerson[]> {
  const rows = await getAll<RawRedPerson>(() => {
    const q = supabase.from('person').select('id,visning_navn,visning_fuldt_navn,visning_efternavn,visning_foedt,visning_doed,levende,privat,staged');
    return (id == null ? q : q.eq('id', dbId(id))).order('id');
  });
  return rows.map(mapRedPerson);
}

// --- Evidens-læsning til person-editor ---

// faktatype → UI-felt (omvendt af FELT_FAKTATYPE).
export const FAKTATYPE_FELT: Record<string, string> = Object.fromEntries(
  Object.entries(FELT_FAKTATYPE).map(([felt, ft]) => [ft, felt]),
);

export type Kilde = {
  sourceId: number | null;
  sourceTitel?: string;
  sourceUdgave?: string;
  sourceSlags?: string; // source.slags ('DAA-udgave' for en trykt udgave)
  kvalitet?: string;    // citation.kvalitet: 'primær' (bogens ord) · 'sekundær' (vurdering/ikke-DAA-kilde) · mangler (ubundet)
  side?: string;       // citation.side: PDF-siden for importerede udgaver (rå; vis aldrig til redaktøren)
  sideTrykt?: string;  // side_trykt (sidekortet): bogens trykte side; mangler når siden ikke kan omregnes
  citatTekst?: string;
  citatDato?: string;
};
export type Oplysning = {
  assertionId: number;
  vaerdi: string;
  dato?: { min: string | null; max: string | null; qualifier: string | null; raw: string | null };
  kilder: Kilde[];
  erKonklusion: boolean;
  // Importerede kildepåstande er uforanderlige og kan ikke slettes (red_slet_oplysning afviser dem, review trin B
  // 1d.1-02); kun redaktørens egne (uforanderlig=false i basen) er sletbare. Mangler feltet, behandles det som sandt.
  uforanderlig?: boolean;
  // Rå kolonner til OCR-rettelsens forventede mål (red_ret_ocr_paastand's p_forventet): vaerdi er en visningsværdi
  // (vaerdi_tekst ?? date_raw) og kan ikke skelne dem. Mangler felterne, kan påstanden ikke rettes som læsefejl.
  vaerdiTekst?: string | null;
  dateRaw?: string | null;
};
export type FeltEvidens = {
  felt: string;
  faktatype: string;
  factId: number;
  konklusionAssertionId: number | null;
  oplysninger: Oplysning[];
  uenig: boolean;
  // Faktummets sted (fact.sted_id + stedets navn); null når faktummet intet sted har (#775).
  stedId: number | null;
  stedNavn: string | null;
};
// felter: en LISTE af facts pr. felt — en person kan have flere facts af samme type (fx 6 titler
// gennem livet). uenig er PR. FACT (kilde-uenighed om samme forhold), ikke på tværs af distinkte facts.
// ukendte: fakta af en slags, redaktionen endnu ikke har et felt til (fx en ny slags fra en import). De vises som
// læse-kort i stedet for at forsvinde, som de fem slags gjorde før #558. Forældre-slottene har deres egne flader.
export type PersonEvidence = { felter: Record<string, FeltEvidens[]>; koen: string | null; ukendte?: FeltEvidens[];
  kanSes?: boolean; // kan læserne se personen? Mangler den, vides det ikke (#552)
};
// Faktatyper, der vises andre steder i redaktionen (familien og »Forældre ukendt«), og derfor ikke er »ukendte«.
const EGEN_FLADE_FAKTATYPER = new Set(['forældrefamilie', 'forældre_ukendt']);

// place: PostgREST-indlejringen af fact.sted_id (typet som liste uden genererede typer; kører som ét objekt eller null).
type RawPlace = { navn: string | null };
type RawFact = { id: number; faktatype: string; sted_id?: number | null; place?: RawPlace | RawPlace[] | null };
const stedNavnFra = (p: RawFact['place']): string | null => (Array.isArray(p) ? p[0]?.navn : p?.navn) ?? null;
type RawAssert = { id: number; target_id: number; vaerdi_tekst: string | null;
  date_min: string | null; date_max: string | null; date_qualifier: string | null; date_raw: string | null;
  uforanderlig?: boolean | null };
type RawConc = { target_id: number; valgt_assertion_id: number | null; status?: string | null };
// Review 37 R37B-5: kun en gældende konklusion udpeger en påstand som konklusion (som læsefladerne, schema.sql
// cn.status IN ('afklaret','omstridt')). Uden status (ældre kaldere/fixtures) regnes den som gældende.
const GAELDENDE_KONKLUSION = new Set(['afklaret', 'omstridt']);
const erGaeldende = (c: RawConc) => c.status == null || GAELDENDE_KONKLUSION.has(c.status);
type RawCit = { assertion_id: number; source_id: number | null; side: string | null; side_trykt?: string | null;
  citat_tekst: string | null; citat_dato: string | null; kvalitet?: string | null;
  source?: { titel?: string | null; udgave?: string | null; slags?: string | null } | null };

export function joinEvidence(rows: {
  facts: RawFact[]; assertions: RawAssert[]; conclusions: RawConc[]; citations: RawCit[]; koen: string | null;
}): PersonEvidence {
  const concByFact = new Map(rows.conclusions.filter(erGaeldende).map((c) => [c.target_id, c.valgt_assertion_id]));
  const citByAssert = new Map<number, Kilde[]>();
  for (const c of rows.citations) {
    const list = citByAssert.get(c.assertion_id) ?? [];
    list.push({
      sourceId: c.source_id, sourceTitel: c.source?.titel ?? undefined,
      sourceUdgave: c.source?.udgave ?? undefined, sourceSlags: c.source?.slags ?? undefined, kvalitet: c.kvalitet ?? undefined,
      side: c.side ?? undefined, sideTrykt: c.side_trykt ?? undefined, citatTekst: c.citat_tekst ?? undefined, citatDato: c.citat_dato ?? undefined,
    });
    citByAssert.set(c.assertion_id, list);
  }
  const felter: Record<string, FeltEvidens[]> = {};
  const ukendte: FeltEvidens[] = [];
  const sortedFacts = [...rows.facts].sort((a, b) => a.id - b.id);
  for (const f of sortedFacts) {
    const kendt = FAKTATYPE_FELT[f.faktatype];
    if (!kendt && EGEN_FLADE_FAKTATYPER.has(f.faktatype)) continue;
    // Ukendt slags: feltnøglen er faktatypen selv; den bruges kun til visning (kortene er læse-kort).
    const felt = kendt ?? f.faktatype;
    const valgt = concByFact.get(f.id) ?? null;
    const opl = rows.assertions
      .filter((a) => a.target_id === f.id)
      .map<Oplysning>((a) => ({
        assertionId: a.id,
        vaerdi: a.vaerdi_tekst ?? a.date_raw ?? '',
        dato: a.date_raw != null || a.date_min != null
          ? { min: a.date_min, max: a.date_max, qualifier: a.date_qualifier, raw: a.date_raw } : undefined,
        kilder: citByAssert.get(a.id) ?? [],
        erKonklusion: a.id === valgt,
        uforanderlig: a.uforanderlig !== false,
        vaerdiTekst: a.vaerdi_tekst,
        dateRaw: a.date_raw,
      }));
    // uenig = >1 DISTINKT NON-TOM værdi inden for DETTE fact. Tomme værdier ekskluderes
    // (ellers ville en rigtig værdi + en tom assertion give falsk "uenig").
    const distinkte = new Set(opl.map((o) => o.vaerdi.trim()).filter(Boolean));
    const ev: FeltEvidens = {
      felt, faktatype: f.faktatype, factId: f.id,
      konklusionAssertionId: valgt, oplysninger: opl, uenig: distinkte.size > 1,
      stedId: f.sted_id ?? null, stedNavn: f.sted_id != null ? stedNavnFra(f.place) : null,
    };
    if (kendt) (felter[felt] ??= []).push(ev); else ukendte.push(ev);
  }
  return ukendte.length ? { felter, koen: rows.koen, ukendte } : { felter, koen: rows.koen };
}

/** Kan gæster se personen? Databasen svarer (også om ti år efter døden, #909); undefined = det vides ikke. */
export async function hentKanSes(pid: number): Promise<boolean | undefined> {
  const { data, error } = await supabase.rpc('person_offentlig', { pid });
  return error || typeof data !== 'boolean' ? undefined : data;
}

export async function fetchPersonEvidence(personId: string): Promise<PersonEvidence> {
  const empty: PersonEvidence = { felter: {}, koen: null };
  if (!personId) return empty;
  const pid = Number(personId);
  const facts = orThrow(await supabase
    .from('fact').select('id,faktatype,sted_id,place:sted_id(navn)').eq('subjekt_type', 'person').eq('subjekt_id', pid), 'fetchPersonEvidence/fact');
  const factIds = (facts ?? []).map((f: { id: number }) => f.id);
  if (!factIds.length) {
    const [p0Res, kanSes] = await Promise.all([supabase.from('person').select('koen').eq('id', pid).maybeSingle(), hentKanSes(pid)]);
    return { felter: {}, koen: orThrow(p0Res, 'fetchPersonEvidence/person')?.koen ?? null, kanSes };
  }
  const [assertionsRes, conclusionsRes, personRes, kanSes] = await Promise.all([
    supabase.from('assertion').select('id,target_id,vaerdi_tekst,date_min,date_max,date_qualifier,date_raw,uforanderlig')
      .eq('target_type', 'fact').in('target_id', factIds),
    supabase.from('conclusion').select('target_id,valgt_assertion_id,status')
      .eq('target_type', 'fact').in('target_id', factIds),
    supabase.from('person').select('koen').eq('id', pid).maybeSingle(),
    hentKanSes(pid),
  ]);
  const assertions = orThrow(assertionsRes, 'fetchPersonEvidence/assertion');
  const conclusions = orThrow(conclusionsRes, 'fetchPersonEvidence/conclusion');
  const person = orThrow(personRes, 'fetchPersonEvidence/person');
  const assertIds = (assertions ?? []).map((a: RawAssert) => a.id);
  const citations = assertIds.length
    ? orThrow(await supabase.from('citation')
        .select('assertion_id,source_id,side,side_trykt,citat_tekst,citat_dato,kvalitet,source(titel,udgave,slags)')
        .in('assertion_id', assertIds), 'fetchPersonEvidence/citation')
    : [];
  return { ...joinEvidence({
    facts: (facts ?? []) as unknown as RawFact[],
    assertions: (assertions ?? []) as RawAssert[],
    conclusions: (conclusions ?? []) as RawConc[],
    citations: (citations ?? []) as RawCit[],
    koen: person?.koen ?? null,
  }), kanSes };
}

// --- "Forældre ukendt"-markering (docs/reviews/25): den aktuelle afklarede markering på en person ---
// Returnerer null hvis personen IKKE er markeret. factId bruges til fjern (tilbagetræk hele fakta-slottet).
export type ForaeldreUkendtMarkering = { factId: number; assertionId: number; grade: string; kilde: string | null;
  kildeSourceId?: number | null; kildeSideTrykt?: string | null; kildeKvalitet?: string | null };

export async function fetchForaeldreUkendtMarkering(personId: string): Promise<ForaeldreUkendtMarkering | null> {
  if (!personId) return null;
  const pid = Number(personId);
  const { data: facts, error: fErr } = await supabase
    .from('fact').select('id').eq('subjekt_type', 'person').eq('subjekt_id', pid).eq('faktatype', 'forældre_ukendt');
  if (fErr) throw fErr;
  const factIds = (facts ?? []).map((f: { id: number }) => f.id);
  if (!factIds.length) return null;
  const { data: conc, error: cErr } = await supabase
    .from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact').eq('status', 'afklaret')
    .in('target_id', factIds).order('target_id').limit(1).maybeSingle(); // deterministisk (laveste fact-id) — spejler PU-loaderens .order('id')
  if (cErr) throw cErr;
  const aid = conc?.valgt_assertion_id;
  const fid = conc?.target_id;
  if (aid == null || fid == null) return null;
  const [{ data: a, error: aErr }, { data: cit, error: citErr }] = await Promise.all([
    supabase.from('assertion').select('vaerdi_tekst').eq('id', aid).maybeSingle(),
    supabase.from('citation').select('citat_tekst,source_id,side_trykt,kvalitet').eq('assertion_id', aid).limit(1).maybeSingle(),
  ]);
  // En fejl her må ikke ligne en markering uden grad og kilde: standardgraden kunne blive gemt oven i den rigtige (#860 R39-12).
  if (aErr ?? citErr) throw aErr ?? citErr;
  if (!a) throw new Error('Markeringens oplysning blev ikke fundet');
  return { factId: Number(fid), assertionId: Number(aid), grade: a.vaerdi_tekst ?? '', kilde: cit?.citat_tekst ?? null,
    kildeSourceId: cit?.source_id ?? null, kildeSideTrykt: cit?.side_trykt ?? null, kildeKvalitet: cit?.kvalitet ?? null };
}

// --- Forældrefamilie-slot (Problem 2): konkurrerende forældre-påstande pr. barn ---
// Redaktion-only sti VED SIDEN AF den offentlige familie-læsning (model.ts rører IKKE slottet —
// blast-radius-vagt, spec §2/§8). Ren buildForaeldreSlot samler de flade queries (polymorf model).
export type ForaeldreForaelder = { personId: number; navn: string };
export type ForaeldrePaastand = {
  assertionId: number; familyId: number; foraeldre: ForaeldreForaelder[];
  udgave: string | null; side: string | null; sideTrykt: string | null; citat: string | null; valgt: boolean;
};
export type ForaeldreSlot = { factId: number; status: string | null; paastande: ForaeldrePaastand[] };

type RawSlotAssert = { id: number; objekt_id: number | null };
type RawSlotCit = { assertion_id: number; side: string | null; side_trykt?: string | null; citat_tekst: string | null;
  source: { udgave: string | null; titel: string | null } | null };
type RawSlotConc = { valgt_assertion_id: number | null; status: string | null };
type RawFamPartner = { family_id: number; person_id: number; visning_navn: string | null };

export function buildForaeldreSlot(
  factId: number, assertions: RawSlotAssert[], citations: RawSlotCit[],
  conclusion: RawSlotConc | null, partners: RawFamPartner[],
): ForaeldreSlot {
  const citByAssert = new Map<number, RawSlotCit>();
  for (const c of citations) if (!citByAssert.has(c.assertion_id)) citByAssert.set(c.assertion_id, c);
  const partnersByFam = new Map<number, ForaeldreForaelder[]>();
  for (const p of partners) {
    const arr = partnersByFam.get(p.family_id) ?? [];
    arr.push({ personId: p.person_id, navn: p.visning_navn ?? '(ukendt)' });
    partnersByFam.set(p.family_id, arr);
  }
  const valgt = conclusion?.valgt_assertion_id ?? null;
  const paastande = assertions
    .filter((a) => a.objekt_id != null)
    .map((a) => {
      const cit = citByAssert.get(a.id);
      return {
        assertionId: a.id, familyId: a.objekt_id as number,
        foraeldre: partnersByFam.get(a.objekt_id as number) ?? [],
        udgave: cit?.source?.udgave ?? cit?.source?.titel ?? null,
        side: cit?.side ?? null, sideTrykt: cit?.side_trykt ?? null, citat: cit?.citat_tekst ?? null,
        valgt: a.id === valgt,
      };
    });
  return { factId, status: conclusion?.status ?? null, paastande };
}

export async function fetchForaeldreSlot(personId: string): Promise<ForaeldreSlot | null> {
  if (!personId) return null;
  const pid = Number(personId);
  const facts = orThrow(await supabase.from('fact').select('id')
    .eq('subjekt_type', 'person').eq('subjekt_id', pid).eq('faktatype', 'forældrefamilie'), 'fetchForaeldreSlot/fact');
  const factId = (facts ?? [])[0]?.id;
  if (factId == null) return null;
  const assertions = orThrow(await supabase.from('assertion').select('id,objekt_id')
    .eq('target_type', 'fact').eq('target_id', factId).eq('objekt_type', 'family'), 'fetchForaeldreSlot/assertion');
  const aList = (assertions ?? []) as RawSlotAssert[];
  const aids = aList.map((a) => a.id);
  const famIds = aList.map((a) => a.objekt_id).filter((x): x is number => x != null);
  const [citRes, concRes, partRes] = await Promise.all([
    aids.length ? supabase.from('citation').select('assertion_id,side,side_trykt,citat_tekst,source(udgave,titel)').in('assertion_id', aids).order('id') : Promise.resolve({ data: [] as unknown[] }),
    supabase.from('conclusion').select('valgt_assertion_id,status').eq('target_type', 'fact').eq('target_id', factId).maybeSingle(),
    famIds.length ? supabase.from('family_member').select('family_id,person_id,person(visning_navn)').in('family_id', famIds).eq('rolle', 'partner') : Promise.resolve({ data: [] as unknown[] }),
  ]);
  const citData = orThrow(citRes as { data: unknown[] | null; error?: unknown }, 'fetchForaeldreSlot/citation');
  const concData = orThrow(concRes as { data: unknown; error?: unknown }, 'fetchForaeldreSlot/conclusion');
  const partData = orThrow(partRes as { data: unknown[] | null; error?: unknown }, 'fetchForaeldreSlot/family_member');
  const flatPartners: RawFamPartner[] = ((partData ?? []) as { family_id: number; person_id: number; person: { visning_navn: string | null } | null }[])
    .map((p) => ({ family_id: p.family_id, person_id: p.person_id, visning_navn: p.person?.visning_navn ?? null }));
  return buildForaeldreSlot(Number(factId), aList, (citData ?? []) as RawSlotCit[], (concData ?? null) as RawSlotConc | null, flatPartners);
}

// En persons EGEN fødselsfamilie + kildeudgave — bruges til §6 trin (a): importér en samme_som-
// linket persons (anden udgaves) forældre som en rival-påstand på den kanoniske person.
export type BarnFamilie = { familyId: number; foraeldre: ForaeldreForaelder[]; sourceId: number | null; udgave: string | null };

export async function fetchBarnFamilie(personId: string): Promise<BarnFamilie | null> {
  if (!personId) return null;
  const pid = Number(personId);
  const bm = orThrow(await supabase.from('family_member').select('family_id').eq('person_id', pid).eq('rolle', 'barn').maybeSingle(), 'fetchBarnFamilie/family_member');
  const familyId = (bm as { family_id: number } | null)?.family_id;
  if (familyId == null) return null;
  const [partRes, extRes] = await Promise.all([
    supabase.from('family_member').select('person_id,person(visning_navn)').eq('family_id', familyId).eq('rolle', 'partner'),
    supabase.from('person_external_id').select('source_id,source(udgave,titel)').eq('person_id', pid).order('source_id').limit(1).maybeSingle(),
  ]);
  const foraeldre: ForaeldreForaelder[] = ((orThrow(partRes, 'fetchBarnFamilie/partnere') ?? []) as unknown as { person_id: number; person: { visning_navn: string | null } | null }[])
    .map((p) => ({ personId: p.person_id, navn: p.person?.visning_navn ?? '(ukendt)' }));
  const ext = orThrow(extRes, 'fetchBarnFamilie/person_external_id') as unknown as { source_id: number | null; source: { udgave: string | null; titel: string | null } | null } | null;
  return { familyId, foraeldre, sourceId: ext?.source_id ?? null, udgave: ext?.source?.udgave ?? ext?.source?.titel ?? null };
}

export type ForaeldreKonflikt = { personId: number; factId: number; antalFamilier: number; antalPaastande: number; status: string | null; navn: string | null;
  ukendt: boolean }; // markeret »forældre ukendt«, og markeringen er afklaret
export const manglerAfgoerelse = (k: ForaeldreKonflikt): boolean => k.status !== 'afklaret' && !k.ukendt;

// Antal til menuens arbejdskø-tal (#552), efter samme regel som listen.
export async function fetchForaeldreKonfliktAntal(): Promise<number> {
  return (await fetchForaeldreKonflikter({ medNavne: false })).filter(manglerAfgoerelse).length;
}

export async function fetchForaeldreKonflikter({ medNavne = true }: { medNavne?: boolean } = {}): Promise<ForaeldreKonflikt[]> {
  // Kast fejl frem for tavst [] (review 30): dette er discovery-fladen — en brudt view/RLS må
  // IKKE maskeres som "ingen konflikter".
  const [rows, ukendte] = await Promise.all([
    getAll<{ person_id: number; fact_id: number; antal_familier: number; antal_paastande: number; status: string | null }>(
      () => supabase.from('red_foraeldre_konflikt').select('person_id,fact_id,antal_familier,antal_paastande,status').order('fact_id') as never),
    fetchForaeldreUkendtPersoner(),
  ]);
  const persons = medNavne ? await fetchInChunks<{ id: number; visning_navn: string | null }, number>([...new Set(rows.map((r) => r.person_id))],
    (ids) => supabase.from('person').select('id,visning_navn').in('id', ids)) : [];
  const navnById = new Map(persons.map((p) => [p.id, p.visning_navn]));
  return rows.map((r) => ({ personId: r.person_id, factId: r.fact_id, antalFamilier: r.antal_familier,
    antalPaastande: r.antal_paastande, status: r.status, navn: navnById.get(r.person_id) ?? null, ukendt: ukendte.has(r.person_id) }));
}

// Samme regel som buildParentsUnknown (@daa/core): markeringen tæller kun med en afklaret konklusion, der har en valgt påstand.
async function fetchForaeldreUkendtPersoner(): Promise<Set<number>> {
  const facts = await getAll<{ id: number; subjekt_id: number }>(() =>
    supabase.from('fact').select('id,subjekt_id').eq('subjekt_type', 'person').eq('faktatype', 'forældre_ukendt').order('id'));
  const valgte = await fetchInChunks<{ target_id: number; valgt_assertion_id: number | null }, number>(facts.map((f) => f.id), (ids) =>
    supabase.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact').eq('status', 'afklaret').in('target_id', ids));
  const afklaret = new Set(valgte.filter((c) => c.valgt_assertion_id != null).map((c) => c.target_id));
  return new Set(facts.filter((f) => afklaret.has(f.id)).map((f) => f.subjekt_id));
}

// --- Narrativ-læsning: ALLE udgaver pr. person (source-join til byline + ordning) ---
// Én narrativ pr. (person, source_id). Redaktøren viser en fane pr. udgave; skrive-målet
// (red_upsert_narrativ) nøgles på source_id, så prefill-kilde == skrive-mål pr. udgave.

// Generel slægtsbeskrivelse (billeder-i-narrativer 2026-07-05, Slice C3): subjekt_type='slaegt' har
// INGEN bagvedliggende tabel — subjekt_id er en FAST, delt sentinel-konstant (ikke en fremmednøgle
// til noget), nødvendig fordi narrative.subjekt_id er NOT NULL. Kanonisk ét sted (ikke ét pr.
// skærm) i dette read-lag, som allerede er fetchNarrativer's naturlige hjem.
export const SLAEGT_SUBJEKT_ID = 1;

export type PersonNarrativ = { id: number; sourceId: number | null; sourceTitel: string | null; udgave: string | null; side: string | null; tekst: string; privat: boolean };

type RawNarrativRow = { id: number; source_id: number | null; side: string | null; tekst: string | null; privat: boolean | null; source: { titel: string | null; udgave: string | null } | null };

export function mapNarrativer(rows: RawNarrativRow[]): PersonNarrativ[] {
  return rows
    .map((r) => ({
      id: r.id, sourceId: r.source_id, sourceTitel: r.source?.titel ?? null,
      udgave: r.source?.udgave ?? null, side: r.side, tekst: r.tekst ?? '', privat: Boolean(r.privat),
    }))
    .sort((a, b) => (a.sourceId ?? Infinity) - (b.sourceId ?? Infinity) || a.id - b.id);
}

// Generaliseret fra person-only til ethvert subjekt (billeder-i-narrativer 2026-07-05, Slice C3)
// — slægts/linje-narrativer bruger samme udgave-fane-mønster som person-narrativer, samme RPC
// (red_upsert_narrativ), blot en anden (subjekt_type, subjekt_id).
export async function fetchNarrativer(subjektType: string, subjektId: number): Promise<PersonNarrativ[]> {
  const { data, error } = await supabase
    .from('narrative').select('id,source_id,side,tekst,privat,source:source_id(titel,udgave)')
    .eq('subjekt_type', subjektType).eq('subjekt_id', subjektId)
    .order('source_id', { ascending: true }).order('id', { ascending: true });
  if (error) throw new Error(error.message);
  return mapNarrativer((data ?? []) as unknown as RawNarrativRow[]);
}

// #152 v2 editor contract.  This is deliberately separate from fetchNarrativer:
// generic editors still use the old source-level narrative model, while a person/DAA
// editor must opt into the record RPC and can never fall back after a v2 failure.
export type NarrativeRecordAction =
  | 'create_draft'
  | 'save_draft'
  | 'discard_draft'
  | 'publish'
  | 'publish_revision'
  | 'revalidate'
  | 'withdraw'
  | 'withdraw_legacy';

export type PersonNarrativeRecord = {
  sourceId: number;
  sourceYear: number | null;
  sourceLabel: string;
  recordKey: string;
  sourceRecordRef: string;
  status: 'none' | 'draft' | 'published' | 'stale_published' | 'withdrawn' | 'blocked';
  stateSha256: string;
  text: string;
  recordLabel: string;
  citationLabel: string;
  allowedActions: readonly Exclude<NarrativeRecordAction, 'withdraw_legacy'>[];
  blockingReason: string | null;
};

export type LegacyNarrativePublication = {
  legacyPublicationRef: string;
  sourceId: number | null;
  narrativeId: number;
  status: 'legacy_active' | 'legacy_withdrawn';
  stateSha256: string;
  text: string;
  allowedActions: readonly Extract<NarrativeRecordAction, 'withdraw_legacy'>[];
  blockingReason: string | null;
};

export type PersonNarrativeRecordRead = {
  records: PersonNarrativeRecord[];
  legacyPublications: LegacyNarrativePublication[];
};

type RawNarrativeRecordRow = {
  source_id: unknown;
  source_year: unknown;
  source_label: unknown;
  provenance_kind: unknown;
  record_key: unknown;
  source_record_ref: unknown;
  legacy_publication_ref: unknown;
  narrative_id: unknown;
  record_label: unknown;
  citation_label: unknown;
  narrative_text: unknown;
  publication_status: unknown;
  state_sha256: unknown;
  allowed_actions: unknown;
  blocking_reason: unknown;
};

const RECORD_ACTIONS = new Set<NarrativeRecordAction>([
  'create_draft', 'save_draft', 'discard_draft', 'publish', 'publish_revision', 'revalidate', 'withdraw', 'withdraw_legacy',
]);
const RECORD_STATUSES = new Set<PersonNarrativeRecord['status']>(['none', 'draft', 'published', 'stale_published', 'withdrawn', 'blocked']);

function recordContractError(): never {
  throw new Error('NARRATIVE_RECORD_EDITOR_RESPONSE_INVALID');
}

function requiredString(value: unknown): string {
  if (typeof value !== 'string') return recordContractError();
  return value;
}

function nullableString(value: unknown): string | null {
  if (value == null) return null;
  return typeof value === 'string' ? value : recordContractError();
}

function requiredPositiveInt(value: unknown): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value <= 0) return recordContractError();
  return value;
}

function nullableInt(value: unknown): number | null {
  if (value == null) return null;
  return typeof value === 'number' && Number.isSafeInteger(value) ? value : recordContractError();
}

function mapAllowedActions(value: unknown): NarrativeRecordAction[] {
  if (!Array.isArray(value) || value.some((action) => typeof action !== 'string' || !RECORD_ACTIONS.has(action as NarrativeRecordAction))) {
    return recordContractError();
  }
  return value as NarrativeRecordAction[];
}

export function mapNarrativeRecordRows(rows: RawNarrativeRecordRow[]): PersonNarrativeRecordRead {
  const records: PersonNarrativeRecord[] = [];
  const legacyPublications: LegacyNarrativePublication[] = [];
  for (const row of rows) {
    const kind = requiredString(row.provenance_kind);
    const actions = mapAllowedActions(row.allowed_actions);
    const blockingReason = nullableString(row.blocking_reason);
    if (kind === 'source_record') {
      const publicationStatus = requiredString(row.publication_status);
      if (!RECORD_STATUSES.has(publicationStatus as PersonNarrativeRecord['status']) || actions.includes('withdraw_legacy')) return recordContractError();
      records.push({
        sourceId: requiredPositiveInt(row.source_id),
        sourceYear: nullableInt(row.source_year),
        sourceLabel: requiredString(row.source_label),
        recordKey: requiredString(row.record_key),
        sourceRecordRef: requiredString(row.source_record_ref),
        status: blockingReason == null ? publicationStatus as PersonNarrativeRecord['status'] : 'blocked',
        stateSha256: requiredString(row.state_sha256),
        text: nullableString(row.narrative_text) ?? '',
        recordLabel: requiredString(row.record_label),
        citationLabel: requiredString(row.citation_label),
        allowedActions: actions as Exclude<NarrativeRecordAction, 'withdraw_legacy'>[],
        blockingReason,
      });
      continue;
    }
    if (kind === 'grandfathered_legacy') {
      const publicationStatus = requiredString(row.publication_status);
      const status = publicationStatus === 'withdrawn'
        ? 'legacy_withdrawn'
        : publicationStatus === 'published' || publicationStatus === 'stale_published'
          ? 'legacy_active'
          : null;
      if (status == null || actions.some((action) => action !== 'withdraw_legacy')) return recordContractError();
      legacyPublications.push({
        legacyPublicationRef: requiredString(row.legacy_publication_ref),
        sourceId: row.source_id == null ? null : requiredPositiveInt(row.source_id),
        narrativeId: requiredPositiveInt(row.narrative_id),
        status,
        stateSha256: requiredString(row.state_sha256),
        text: requiredString(row.narrative_text),
        allowedActions: actions as Extract<NarrativeRecordAction, 'withdraw_legacy'>[],
        blockingReason,
      });
      continue;
    }
    return recordContractError();
  }
  return { records, legacyPublications };
}

export async function fetchNarrativeRecordContractVersion(): Promise<number> {
  const { data, error } = await supabase.rpc('narrative_record_contract_version', {});
  if (error || typeof data !== 'number' || !Number.isInteger(data)) {
    throw new Error(error?.message ?? 'NARRATIVE_RECORD_CONTRACT_VERSION_UNAVAILABLE');
  }
  return data;
}

export async function fetchPersonNarrativeRecords(personId: number): Promise<PersonNarrativeRecordRead> {
  if (!Number.isSafeInteger(personId) || personId <= 0) throw new Error('NARRATIVE_RECORD_PERSON_INVALID');
  const contractVersion = await fetchNarrativeRecordContractVersion();
  if (contractVersion < 2) throw new Error('NARRATIVE_RECORD_CONTRACT_VERSION_UNSUPPORTED');
  const { data, error } = await supabase.rpc('red_person_narrative_records', { p_person_id: personId });
  if (error) throw new Error(error.message);
  if (!Array.isArray(data)) throw new Error('NARRATIVE_RECORD_EDITOR_RESPONSE_INVALID');
  return mapNarrativeRecordRows(data as RawNarrativeRecordRow[]);
}

// Trin 6d-2a: oversigtsomtaler. En narrativ for P er en oversigtsomtale, når P's tekst allerede står i en
// detaljepost Q for samme udgave (samme_som). Læseren udelader den; redaktøren ser den, men med et mærke.
// RPC'en er redaktion-only (REDAKTION_REQUIRED) og returnerer kun de markerede narrativer.
export async function fetchOverviewMentions(personIds: number[]): Promise<Map<number, number>> {
  const out = new Map<number, number>();
  if (personIds.length === 0) return out;
  const { data, error } = await supabase.rpc('red_overview_mentions', { p_person_ids: personIds });
  if (error) throw new Error(error.message);
  if (!Array.isArray(data)) throw new Error('OVERVIEW_MENTIONS_RESPONSE_INVALID');
  for (const row of data as { narrative_id: unknown; detail_person_id: unknown }[]) {
    if (!Number.isSafeInteger(row?.narrative_id) || !Number.isSafeInteger(row?.detail_person_id)) {
      throw new Error('OVERVIEW_MENTIONS_RESPONSE_INVALID');
    }
    out.set(row.narrative_id as number, row.detail_person_id as number);
  }
  return out;
}

// v2-editoren viser kildeposter (nøglet på source_id), ikke narrativ-id'er: oversæt de markerede narrativer til
// source_id (source_id -> detail_person_id). Én narrativ pr. (person, udgave), så mærket gælder udgavens poster.
export async function fetchOverviewMentionSources(personId: number): Promise<Map<number, number>> {
  return (await fetchOverviewMarks(personId)).bySource;
}

// Ét RPC-kald, to opslag: v2-kildeposter mærkes pr. source_id, overgangsbiografier pr. egen narrativ (der kan være
// flere overgangsnarrativer for samme kilde). Begge afledes af samme svar, så de ikke kan modsige hinanden.
export async function fetchOverviewMarks(personId: number): Promise<{ bySource: Map<number, number>; byNarrative: Map<number, number> }> {
  const byNarrative = await fetchOverviewMentions([personId]);
  const bySource = new Map<number, number>();
  if (byNarrative.size === 0) return { bySource, byNarrative };
  for (const n of await fetchNarrativer('person', personId)) {
    const detail = byNarrative.get(n.id);
    if (detail !== undefined && n.sourceId !== null) bySource.set(n.sourceId, detail);
  }
  return { bySource, byNarrative };
}

// --- Hændelses-tidslinje (levende feed fase 2) ---
export type HaendelsePost = {
  id: number; klausul: string; kategori: string | null;
  dato: { min: string | null; max: string | null; qualifier: string | null; raw: string | null };
  feedStatus: 'kandidat' | 'interessant' | 'skjult';
  narrativeId: number; spanStart: number | null; spanLaengde: number | null;
  sourceId?: number; sourceTitel?: string; side?: string;
  factId: number | null; relationId: number | null;
};
type RawHaendelseRow = {
  id: number; klausul: string; kategori: string | null;
  date_min: string | null; date_max: string | null; date_qualifier: string | null; date_raw: string | null;
  feed_status: 'kandidat' | 'interessant' | 'skjult'; narrative_id: number;
  span_start: number | null; span_laengde: number | null; fact_id: number | null; relation_id: number | null;
  narrative: { side: string | null; source: { id: number; titel: string | null; udgave: string | null } | null } | null;
};

export function mapHaendelser(rows: RawHaendelseRow[]): HaendelsePost[] {
  return rows.map((r) => ({
    id: Number(r.id), klausul: r.klausul, kategori: r.kategori,
    dato: { min: r.date_min, max: r.date_max, qualifier: r.date_qualifier, raw: r.date_raw },
    feedStatus: r.feed_status, narrativeId: Number(r.narrative_id),
    spanStart: r.span_start, spanLaengde: r.span_laengde,
    sourceId: r.narrative?.source?.id != null ? Number(r.narrative.source.id) : undefined,
    sourceTitel: r.narrative?.source?.titel ?? r.narrative?.source?.udgave ?? undefined,
    side: r.narrative?.side ?? undefined,
    factId: r.fact_id == null ? null : Number(r.fact_id),
    relationId: r.relation_id == null ? null : Number(r.relation_id),
  }));
}

export async function fetchHaendelserForPerson(personId: string): Promise<HaendelsePost[]> {
  if (!personId) return [];
  const { data, error } = await supabase.from('haendelse')
    .select('id,klausul,kategori,date_min,date_max,date_qualifier,date_raw,feed_status,narrative_id,span_start,span_laengde,fact_id,relation_id,narrative:narrative_id(side,source:source_id(id,titel,udgave))')
    .eq('subjekt_type', 'person').eq('subjekt_id', Number(personId)).order('id');
  if (error) throw new Error(error.message);
  return mapHaendelser((data ?? []) as unknown as RawHaendelseRow[]);
}

export type TidslinjePost = {
  art: 'haendelse' | 'rygrad'; id: string;
  dato: HaendelsePost['dato']; klausul: string; kategori: string | null;
  sourceId?: number; sourceTitel?: string; side?: string; narrativeId?: number;
  spanStart?: number | null; spanLaengde?: number | null;
  haendelseId?: number; feedStatus?: HaendelsePost['feedStatus']; factId?: number;
};

export function buildTidslinje(haendelser: HaendelsePost[], evidens: PersonEvidence): TidslinjePost[] {
  const poster: TidslinjePost[] = [];
  const linked = new Set<number>();
  for (const feltFacts of Object.values(evidens.felter)) for (const fact of feltFacts) {
    const valgt = fact.oplysninger.find((o) => o.erKonklusion && o.dato);
    if (!valgt?.dato) continue;
    const h = haendelser.find((x) => x.factId === fact.factId);
    if (h) linked.add(h.id);
    const kilde = valgt.kilder[0];
    poster.push({
      art: 'rygrad', id: `f:${fact.factId}`, factId: fact.factId, dato: valgt.dato,
      klausul: h?.klausul ?? valgt.vaerdi, kategori: h?.kategori ?? fact.faktatype,
      sourceId: h?.sourceId ?? kilde?.sourceId ?? undefined,
      sourceTitel: h?.sourceTitel ?? kilde?.sourceTitel, side: h?.side ?? kilde?.side,
      narrativeId: h?.narrativeId, spanStart: h?.spanStart, spanLaengde: h?.spanLaengde,
    });
  }
  for (const h of haendelser) if (!linked.has(h.id)) poster.push({
    art: 'haendelse', id: `h:${h.id}`, haendelseId: h.id, dato: h.dato,
    klausul: h.klausul, kategori: h.kategori, sourceId: h.sourceId,
    sourceTitel: h.sourceTitel, side: h.side,
    narrativeId: h.narrativeId, spanStart: h.spanStart, spanLaengde: h.spanLaengde,
    feedStatus: h.feedStatus, factId: h.factId ?? undefined,
  });
  return poster.sort((a, b) => {
    const ad = a.dato.min; const bd = b.dato.min;
    if (ad == null && bd != null) return 1;
    if (ad != null && bd == null) return -1;
    if (ad != null && bd != null && ad !== bd) return ad.localeCompare(bd);
    const ai = Number(a.id.slice(2)); const bi = Number(b.id.slice(2));
    return ai - bi || a.art.localeCompare(b.art);
  });
}

// Forudfyldning af story-editoren fra en hændelses-post (fase3-spec §7.2): klausulen er
// startpunkt; dato og narrativets kilde følger ankeret.
export function storyPrefillFraPost(post: TidslinjePost): {
  tekst: string; haendelseId: number | null;
  dateMin: string | null; dateMax: string | null;
  dateQualifier: string | null; dateRaw: string | null;
  kilder: { sourceId: number; side?: string }[];
} {
  return {
    tekst: post.klausul,
    haendelseId: post.haendelseId ?? null,
    dateMin: post.dato.min, dateMax: post.dato.max,
    dateQualifier: post.dato.qualifier, dateRaw: post.dato.raw,
    kilder: post.sourceId != null
      ? [{ sourceId: post.sourceId, ...(post.side != null ? { side: post.side } : {}) }]
      : [],
  };
}

export type StoryPost = {
  id: number; titel: string | null; tekst: string;
  dato: { min: string | null; max: string | null; qualifier: string | null; raw: string | null };
  status: 'kladde' | 'klar' | 'publiceret' | 'arkiveret';
  publiceretDato: string | null; privat: boolean;
  haendelseId: number | null; factId: number | null; relationId: number | null;
  historicalEventId: number | null;
  kilder: { sourceId: number; side: string | null; sourceTitel?: string }[];
};

export type RawStoryRow = {
  id: number; titel: string | null; tekst: string;
  date_min: string | null; date_max: string | null; date_qualifier: string | null; date_raw: string | null;
  status: StoryPost['status']; publiceret_dato: string | null; privat: boolean | null;
  haendelse_id: number | null; fact_id: number | null; relation_id: number | null;
  historical_event_id: number | null;
  story_kilde: Array<{ id: number; source_id: number; side: string | null;
    source: { titel: string | null; udgave: string | null } | null }> | null;
};

export function mapStories(rows: RawStoryRow[]): StoryPost[] {
  return rows.map((r) => ({
    id: Number(r.id), titel: r.titel, tekst: r.tekst,
    dato: { min: r.date_min, max: r.date_max, qualifier: r.date_qualifier, raw: r.date_raw },
    status: r.status, publiceretDato: r.publiceret_dato, privat: Boolean(r.privat),
    haendelseId: r.haendelse_id == null ? null : Number(r.haendelse_id),
    factId: r.fact_id == null ? null : Number(r.fact_id),
    relationId: r.relation_id == null ? null : Number(r.relation_id),
    historicalEventId: r.historical_event_id == null ? null : Number(r.historical_event_id),
    kilder: [...(r.story_kilde ?? [])].sort((a, b) => a.id - b.id).map((k) => ({
      sourceId: Number(k.source_id), side: k.side,
      sourceTitel: k.source?.titel ?? k.source?.udgave ?? undefined,
    })),
  }));
}

export async function fetchStoriesForPerson(personId: string): Promise<StoryPost[]> {
  if (!personId) return [];
  const { data, error } = await supabase.from('story')
    .select('id,titel,tekst,date_min,date_max,date_qualifier,date_raw,status,publiceret_dato,privat,haendelse_id,fact_id,relation_id,historical_event_id,story_kilde(id,source_id,side,source:source_id(titel,udgave))')
    .eq('subjekt_type', 'person').eq('subjekt_id', Number(personId)).order('id');
  if (error) throw new Error(error.message);
  return mapStories((data ?? []) as unknown as RawStoryRow[]);
}

export async function fetchPubliceredeStories(): Promise<(StoryPost & { subjektId: number })[]> {
  const rows = await getAll<RawStoryRow & { subjekt_id: number }>(() => supabase.from('story')
    .select('id,subjekt_id,titel,tekst,date_min,date_max,date_qualifier,date_raw,status,publiceret_dato,privat,haendelse_id,fact_id,relation_id,historical_event_id,story_kilde(id,source_id,side,source:source_id(titel,udgave))')
    .eq('subjekt_type', 'person').eq('status', 'publiceret').order('id') as never);
  return rows.map((row) => ({
    ...mapStories([row])[0], subjektId: Number(row.subjekt_id),
  }));
}

export type SourceRow = { id: number; titel: string | null; udgave: string | null; slags: string | null; aar: number | null };

export async function fetchSources(): Promise<SourceRow[]> {
  const { data, error } = await supabase
    .from('source').select('id,titel,udgave,slags,aar')
    .order('aar', { ascending: false, nullsFirst: false });
  if (error) throw new Error(error.message);
  return (data ?? []) as SourceRow[];
}

// Rå lineage-rækker med deres RIGTIGE numeriske id (til subjekt_id på 'lineage'-narrativer, Slice
// C3) — bevidst IKKE genbrugt fra Følgesvend-modellens aux.linjeList (den bærer kun linje-KODEN
// 'I'/'II'/… som nøgle, ikke lineage.id).
export type LineageRow = MatchLineageRow & { id: number; slaegtsnavn?: string | null; parent_lineage_id?: number | null };

export async function fetchLineages(): Promise<LineageRow[]> {
  // `udenforMatchning` udledes HER, så reglen står ét sted og UI'et aldrig parser
  // lineage.status (fri tekst). En linje hvis gren_af-relation er 'omstridt' hævder
  // ikke afstamning fra slægtsroden og har derfor ingen modpart i den anden udgave —
  // DAA 1939s fyenske Linje, som DAA 2018-20 bevidst udelod. Fejler relations-
  // opslaget, markeres ingen som undtaget: at vise for mange kandidater er en
  // irritation, at skjule en ægte kandidat er et datatab.
  const [{ data, error }, { data: grenData, error: grenError }] = await Promise.all([
    supabase.from('lineage').select('id,source_id,kode,navn,slaegt_id,slaegtsnavn,parent_lineage_id').order('kode', { ascending: true }),
    supabase.from('relation')
      .select('subjekt_id')
      .eq('subjekt_type', 'lineage').eq('objekt_type', 'lineage')
      .eq('rolle', 'gren_af').eq('konfidens', 'omstridt'),
  ]);
  if (error) throw new Error(error.message);
  if (grenError) console.warn('[fetchLineages] gren_af-opslag fejlede — ingen linjer undtages:', grenError.message);
  const omstridte = new Set((grenData ?? []).map((r: { subjekt_id: number }) => r.subjekt_id));
  return (data ?? []).map((l) => ({ ...l, udenforMatchning: omstridte.has((l as LineageRow).id) })) as LineageRow[];
}

// --- Generiske entitets-lister (simple tabeller) til midter-panelet ---

// slags: kun for godser/majorater (vocab 'estate_slags'); bruges af godsredigeringen (#555).
/** `label` er til visning (evt. »(uden navn)«); `navn` er godsets rå navn i databasen. */
export type EntityRecord = { id: string; label: string; sub: string; badge: string; slags?: string | null; navn?: string | null;
  sted?: string | null; udenSted?: boolean; // godser og majorater
  udgave?: string | null; aar?: number | null; // kilder
};

// Trivielt læsbare entiteter (én tabel). Family/majorat/hverv/medie har ikke en simpel
// liste-kilde og returnerer tom (UI viser "kommer"-tilstand) — dedikerede reads er follow-up.
// --- Majorater (#554 trin 1): gårde under et majorat over tid ---
// Majorat-arterne i vocab 'estate_slags' (schema.sql). »gård«, »byejendom« og »ikke_gods« er ikke majorater.
export const MAJORAT_SLAGS = ['grevskab', 'baroni', 'stamhus'] as const;

export type HoererUnder = {
  relationId: number;
  gaardId: string; gaardNavn: string;
  majoratId: string; majoratNavn: string;
  periode: string;            // relation.periode_raw, ordret (fx »1729-1924«, »1731-«)
  fraAar: number | null;      // første årstal i perioden — kun til sortering
  kilder: { sourceId: number | null; citat: string | null }[];
};

const foersteAar = (periode: string): number | null => {
  const m = /\d{4}/.exec(periode);
  return m ? Number(m[0]) : null;
};

// Sorteret kronologisk (ukendt periode sidst), derefter efter navn — så et majorats udvikling læses oppefra.
export function sorterHoererUnder(rows: HoererUnder[], navn: (r: HoererUnder) => string): HoererUnder[] {
  return [...rows].sort((a, b) => (a.fraAar ?? Infinity) - (b.fraAar ?? Infinity)
    || navn(a).localeCompare(navn(b), 'da'));
}

// Henter hører_under-koblinger for et majorat (gårdene under det) eller for en gård (majoraterne over den).
// Kilden står på påstanden bag koblingen (red_hoerer_under: assertion → citation).
export async function fetchHoererUnder(side: 'majorat' | 'gaard', estateId: string): Promise<HoererUnder[]> {
  const id = Number(estateId);
  const rels = orThrow(await supabase.from('relation').select('id,subjekt_id,objekt_id,periode_raw')
    .eq('rolle', 'hører_under').eq('subjekt_type', 'estate').eq('objekt_type', 'estate')
    .eq(side === 'majorat' ? 'objekt_id' : 'subjekt_id', id), 'fetchHoererUnder/relation') as
    { id: number; subjekt_id: number; objekt_id: number; periode_raw: string | null }[];
  if (!rels.length) return [];
  const estIds = [...new Set(rels.flatMap((r) => [r.subjekt_id, r.objekt_id]))];
  const relIds = rels.map((r) => r.id);
  const [ests, asserts] = await Promise.all([
    supabase.from('estate').select('id,navn').in('id', estIds),
    supabase.from('assertion').select('id,target_id').eq('target_type', 'relation').in('target_id', relIds),
  ]);
  const navnById = new Map((orThrow(ests, 'fetchHoererUnder/estate') as { id: number; navn: string | null }[])
    .map((e) => [e.id, e.navn ?? `#${e.id}`]));
  const assertRows = orThrow(asserts, 'fetchHoererUnder/assertion') as { id: number; target_id: number }[];
  const cits = assertRows.length
    ? orThrow(await supabase.from('citation').select('assertion_id,source_id,citat_tekst').in('assertion_id', assertRows.map((a) => a.id)),
      'fetchHoererUnder/citation') as { assertion_id: number; source_id: number | null; citat_tekst: string | null }[]
    : [];
  const relByAssert = new Map(assertRows.map((a) => [a.id, a.target_id]));
  const kilderByRel = new Map<number, HoererUnder['kilder']>();
  for (const c of cits) {
    const rid = relByAssert.get(c.assertion_id);
    if (rid == null) continue;
    kilderByRel.set(rid, [...(kilderByRel.get(rid) ?? []), { sourceId: c.source_id, citat: c.citat_tekst }]);
  }
  return rels.map((r) => {
    const periode = r.periode_raw ?? '';
    return {
      relationId: r.id,
      gaardId: String(r.subjekt_id), gaardNavn: navnById.get(r.subjekt_id) ?? `#${r.subjekt_id}`,
      majoratId: String(r.objekt_id), majoratNavn: navnById.get(r.objekt_id) ?? `#${r.objekt_id}`,
      periode, fraAar: foersteAar(periode), kilder: kilderByRel.get(r.id) ?? [],
    };
  });
}

// Sammenlagte godser: gods-id → id på det gods, det er lagt ind i (relation sammenlagt_i).
export async function fetchSammenlagteGodser(): Promise<Map<string, string>> {
  const rows = await getAll<{ subjekt_id: number; objekt_id: number }>(() =>
    supabase.from('relation').select('subjekt_id,objekt_id').eq('rolle', 'sammenlagt_i')
      .eq('subjekt_type', 'estate').eq('objekt_type', 'estate').order('id') as never);
  return new Map(rows.map((r) => [String(r.subjekt_id), String(r.objekt_id)]));
}

const GODS_FELTER = 'id,navn,slags,sted:sted_id(navn),godssted:godssted_id(navn)';
type RawGods = { id: number; navn: string | null; slags: string | null; sted: { navn: string | null } | null; godssted: { navn: string | null } | null };
const godsPost = (r: RawGods, art: string, badge: string): EntityRecord => ({ id: String(r.id), label: r.navn || UDEN_NAVN, navn: r.navn, sub: r.slags ?? art, badge, slags: r.slags,
  sted: r.sted?.navn ?? r.godssted?.navn ?? null, udenSted: !r.sted && !r.godssted && !erIkkeGods(r.slags) });

export async function fetchEntityRecords(entity: string): Promise<EntityRecord[]> {
  const sel = async <T>(tabel: keyof Database['public']['Tables'], cols: string): Promise<T[]> => {
    const table = tabel as 'estate'; // kun navnet er fælles; kolonnerne kontrolleres ikke her
    return getAll<T>(() => supabase.from(table).select(cols).order('id') as never);
  };
  if (entity === 'estate') {
    // Sammenlagte dublet-skaller (relation sammenlagt_i, #471) står ikke i listen — som på læsersiden. Et dybt
    // link til et sammenlagt gods virker stadig (Redaktion viser, hvor det er lagt ind).
    const [rows, sammenlagt] = await Promise.all([
      sel<RawGods>('estate', GODS_FELTER),
      fetchSammenlagteGodser(),
    ]);
    return rows.filter((r) => !sammenlagt.has(String(r.id)))
      .map((r) => godsPost(r, 'gods', '⌂'));
  }
  if (entity === 'source') {
    const rows = await sel<{ id: number; titel: string | null; slags: string | null; udgave: string | null; aar: number | null }>('source', 'id,titel,slags,udgave,aar');
    return rows.map((r) => ({ id: String(r.id), label: r.titel ?? '(uden titel)', sub: r.slags ?? 'kilde', badge: '§', udgave: r.udgave, aar: r.aar }));
  }
  if (entity === 'org') {
    const rows = await sel<{ id: number; navn: string | null; slags: string | null }>('organisation', 'id,navn,slags');
    return rows.map((r) => ({ id: String(r.id), label: r.navn ?? UDEN_NAVN, sub: r.slags ?? 'organisation', badge: '◈' }));
  }
  if (entity === 'arms') {
    const rows = await sel<{ id: number; blasonering: string | null }>('coat_of_arms', 'id,blasonering');
    return rows.map((r) => ({ id: String(r.id), label: (r.blasonering ?? '(uden blasonering)').slice(0, 48), sub: 'våben', badge: '⛨' }));
  }
  if (entity === 'majorat') {
    // #554: et majorat er en ejerskabsform, der samler gårde (decisions 2026-11-26, #471). Lagret som
    // estate-rækker med en majorat-art; gårdene hører under det via relationen hører_under.
    const rows = await getAll<RawGods>(() =>
      supabase.from('estate').select(GODS_FELTER).in('slags', [...MAJORAT_SLAGS]).order('navn').order('id') as never);
    const sammenlagt = await fetchSammenlagteGodser();
    return rows.filter((r) => !sammenlagt.has(String(r.id)))
      .map((r) => godsPost(r, 'majorat', '⚜'));
  }
  if (entity === 'narrative') {
    const rows = await sel<{ id: number; subjekt_type: string | null; tekst: string | null; privat: boolean | null }>(
      'narrative', 'id,subjekt_type,tekst,privat');
    return rows.map((r) => ({ id: String(r.id), label: (r.tekst ?? '(tom)').slice(0, 48),
      sub: (r.subjekt_type ?? '?') + (r.privat ? ' · privat' : ' · offentlig'), badge: '¶' }));
  }
  return [];
}

// --- Slet-preview (relations-advarsel til slet-modalen) ---

export type SletPreview = {
  antalRelationer: number;
  antalFacts: number;
  // 2026-08-20: biografien og dens kildebinding fulgte hele tiden med i sletningen, men
  // preview nævnte dem ikke. Medlemskaber er slaegt + lineage lagt sammen.
  antalNarrativer: number;
  antalBindinger: number;
  antalMedlemskaber: number;
  relationer: { rolle: string; retning: string; modpartId: number }[];
  // Review 37 P11: kan sletningen fortrydes (kun en offentlig person), og ellers hvorfor ikke. Fail-closed: et svar uden
  // feltet (database fra før P11) giver kanFortrydes=false og aarsag='ukendt' (sletVejFraPreview, @daa/core).
  kanFortrydes: boolean;
  aarsag: SletAarsag | null;
  // #860 R39-56: hvad der spærrer for den fortrydelige sletning (null = intet); sletSpaerringFraPreview, @daa/core.
  spaerring: SletSpaerring | null;
};

// Redaktørlæsning af ét godses ejerforhold med udgave (#749). Kun til redaktionsskærme.
// kanRettes spejler red_ret_ejerforhold; spaerretFordi er grunden, når den er falsk.
export type GodsEjerforhold = { relationId: string; personId: string; rolle: string; periode: string | null; udgave: string | null;
  kanRettes: boolean; spaerretFordi: string | null };
type RawRel = { id: number; subjekt_type: string; subjekt_id: number; objekt_type: string; objekt_id: number; rolle: string; periode_raw: string | null };
type RawAssertion = { id: number; target_type: string; target_id: number };
type RawCitation = { assertion_id: number; source_id: number | null };
type RawSource = { id: number; titel: string | null; udgave: string | null; aar: number | null };
type RawKonklusion = { target_id: number; valgt_assertion_id: number | null; status: string | null };

const EJER_INGEN_KILDE = 'Ejerforholdet har ingen kilde. Fjern det, og tilføj det igen med kilde.';
const EJER_FLERE_KILDER = 'Ejerforholdet har flere kilder og kan ikke rettes her.';
const EJER_UAFKLARET = 'Ejerforholdet er ikke afklaret og kan ikke rettes her.';
const EJER_IKKE_GODS = 'Rettes ikke, fordi det er markeret som ikke et gods.';

export function mapGodsEjerforhold(rels: RawRel[], assertions: RawAssertion[], citations: RawCitation[], sources: RawSource[],
  konklusioner: RawKonklusion[], ikkeGods = false): GodsEjerforhold[] {
  const roller: readonly string[] = GODS_ROLLER;
  const sourceById = new Map(sources.map((s) => [s.id, s]));
  const relByAssertion = new Map<number, number>();
  for (const a of assertions) if (a.target_type === 'relation') relByAssertion.set(a.id, a.target_id);
  const kilderByRel = new Map<number, RawSource[]>();
  for (const c of citations) {
    const relId = relByAssertion.get(c.assertion_id);
    const s = c.source_id == null ? undefined : sourceById.get(c.source_id);
    if (relId == null || !s) continue;
    kilderByRel.set(relId, [...(kilderByRel.get(relId) ?? []), s]);
  }
  const udgaveFor = (relId: number): string | null => {
    const kilder = [...(kilderByRel.get(relId) ?? [])]
      .sort((a, b) => (a.aar ?? Infinity) - (b.aar ?? Infinity) || a.id - b.id);
    const navne = [...new Set(kilder.map((s) => s.udgave ?? s.titel).filter((n): n is string => !!n))];
    return navne.length ? navne.join(', ') : null;
  };
  const aar = (p: string | null): number => {
    const m = p ? /\d{3,4}/.exec(p) : null;
    return m ? Number(m[0]) : Infinity;
  };
  // Samme krav som databasen: en afklaret konklusion, hvis valgte påstand hører til forholdet og har præcis én citation.
  const spaerretFordi = (relId: number): string | null => {
    if (ikkeGods) return EJER_IKKE_GODS;
    if (!citations.some((c) => relByAssertion.get(c.assertion_id) === relId)) return EJER_INGEN_KILDE;
    const valgt = konklusioner.find((k) => k.target_id === relId && k.status === 'afklaret')?.valgt_assertion_id;
    if (valgt == null || relByAssertion.get(valgt) !== relId) return EJER_UAFKLARET;
    const antal = citations.filter((c) => c.assertion_id === valgt).length;
    return antal === 1 ? null : antal === 0 ? EJER_INGEN_KILDE : EJER_FLERE_KILDER;
  };
  return rels
    .filter((r) => r.subjekt_type === 'person' && r.objekt_type === 'estate' && roller.includes(r.rolle))
    .map((r) => ({ r, y: aar(r.periode_raw) }))
    .sort((a, b) => (a.y === b.y ? 0 : a.y < b.y ? -1 : 1) || a.r.id - b.r.id)
    .map(({ r }) => {
      const grund = spaerretFordi(r.id);
      return { relationId: String(r.id), personId: String(r.subjekt_id), rolle: r.rolle, periode: r.periode_raw, udgave: udgaveFor(r.id),
        kanRettes: grund === null, spaerretFordi: grund };
    });
}

// Kaster ved fejl: en fejlet hentning må ikke ligne »ingen ejere«.
export async function fetchGodsEjerforhold(estateId: string): Promise<GodsEjerforhold[]> {
  const rels = orThrow(await supabase.from('relation').select('id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle,periode_raw')
    .eq('objekt_type', 'estate').eq('objekt_id', Number(estateId)).eq('subjekt_type', 'person').in('rolle', [...GODS_ROLLER])
    .order('id'), 'fetchGodsEjerforhold/relation') as RawRel[];
  if (!rels.length) return [];
  const [assertions, godsRaekker] = await Promise.all([
    (async () => orThrow(await supabase.from('assertion').select('id,target_type,target_id')
      .eq('target_type', 'relation').in('target_id', rels.map((r) => r.id)), 'fetchGodsEjerforhold/assertion') as RawAssertion[])(),
    (async () => orThrow(await supabase.from('estate').select('slags').eq('id', Number(estateId)),
      'fetchGodsEjerforhold/estate') as { slags: string | null }[])(),
  ]);
  const [citations, konklusioner] = await Promise.all([
    (async () => assertions.length
      ? orThrow(await supabase.from('citation').select('assertion_id,source_id').in('assertion_id', assertions.map((a) => a.id)),
        'fetchGodsEjerforhold/citation') as RawCitation[]
      : [])(),
    (async () => orThrow(await supabase.from('conclusion').select('target_id,valgt_assertion_id,status')
      .eq('target_type', 'relation').in('target_id', rels.map((r) => r.id)), 'fetchGodsEjerforhold/conclusion') as RawKonklusion[])(),
  ]);
  const sourceIds = [...new Set(citations.map((c) => c.source_id).filter((x): x is number => x != null))];
  const sources = sourceIds.length
    ? orThrow(await supabase.from('source').select('id,titel,udgave,aar').in('id', sourceIds),
      'fetchGodsEjerforhold/source') as RawSource[]
    : [];
  return mapGodsEjerforhold(rels, assertions, citations, sources, konklusioner, godsRaekker[0]?.slags === 'ikke_gods');
}

// Kaster ved fejl (P11): et tomt overblik må ikke se ud som »intet at slette« eller vælge en vej.
export async function fetchSletPreview(personId: string): Promise<SletPreview> {
  const { data, error } = await supabase.rpc('red_slet_person_preview', { p_person_id: Number(personId) });
  if (error) throw Object.assign(new Error(error.message), { code: error.code });
  const d = (data ?? {}) as Record<string, unknown> & { relationer?: { rolle: string; retning: string; modpart_id: number }[] };
  return {
    antalRelationer: Number(d.antal_relationer ?? 0),
    antalFacts: Number(d.antal_facts ?? 0),
    antalNarrativer: Number(d.antal_narrativer ?? 0),
    antalBindinger: Number(d.antal_bindinger ?? 0),
    antalMedlemskaber: Number(d.antal_medlemskaber ?? 0),
    relationer: (d.relationer ?? []).map((r) => ({
      rolle: r.rolle,
      retning: r.retning,
      modpartId: r.modpart_id,
    })),
    ...sletVejFraPreview(d),
    spaerring: sletSpaerringFraPreview(d),
  };
}

// --- Slettede personer (review 37 P11): redaktionens liste over fortrydelige sletninger ---
export type SlettetPerson = { changeSetId: string; slettetNaar: string; actorNavn: string | null; personId: string; navn: string | null };

// Kaster ved fejl: en tom liste må ikke ligne »intet at fortryde«, når den ikke kunne hentes.
export async function fetchSlettedePersoner(limit = 100): Promise<SlettetPerson[]> {
  const { data, error } = await supabase.rpc('red_slettede_personer', { p_limit: limit });
  if (error) throw Object.assign(new Error(error.message), { code: error.code });
  return ((data ?? []) as { change_set_id: number; slettet_naar: string; actor_navn: string | null; person_id: number; navn: string | null }[])
    .map((r) => ({ changeSetId: String(r.change_set_id), slettetNaar: r.slettet_naar, actorNavn: r.actor_navn ?? null,
      personId: String(r.person_id), navn: r.navn ?? null }));
}

// --- Familie-læsning til person-editor (porteret fra mobil 2C-2b — hold i sync) ---

export type FamiliePartner = { personId: string; navn: string; aar: string; konfidens: string | null; ordinal: number | null };
export type FamilieBarn = { personId: string; navn: string; aar: string; rolle: string; konfidens: string | null; ordinal: number | null };
export type FamilieUnion = { familyId: string; type: string; partnere: FamiliePartner[]; boern: FamilieBarn[] };
export type SomBarn = { familyId: string; rolle: string; konfidens: string | null; foraeldre: { personId: string; navn: string }[] };
export type PersonFamilie = { somPartner: FamilieUnion[]; somBarn: SomBarn[] };
type RawFamRow = { family_id: number; person_id: number; rolle: string; ordinal: number | null; konfidens: string | null };
type RawFamilyMeta = { id: number; type: string | null };
export const BARN_ROLLER = ['barn', 'adopteret_barn', 'plejebarn', 'stedbarn'] as const;

export function mapFamilieRows(personId: string, families: RawFamilyMeta[], members: RawFamRow[], model: Model | null): PersonFamilie {
  const navnAf = (pid: number) => model?.byId?.[String(pid)]?.name ?? `#${pid}`;
  // Fødsels/dødsår slås op fra samme cache som navnet (model.byId[pid].years, fx "1650–1700",
  // "* 1675") — ingen ekstra query. Tom streng når personen ikke er i model (graceful).
  const aarAf = (pid: number) => model?.byId?.[String(pid)]?.years ?? '';
  const typeAf = new Map(families.map((f) => [String(f.id), f.type ?? '']));
  const byFamily = new Map<string, RawFamRow[]>();
  members.forEach((m) => {
    const k = String(m.family_id);
    if (!byFamily.has(k)) byFamily.set(k, []);
    byFamily.get(k)!.push(m);
  });
  const somPartner: FamilieUnion[] = [];
  const somBarn: SomBarn[] = [];
  byFamily.forEach((rows, familyId) => {
    // Bucket ALLE fokus-personens medlemskaber (PK inkl. rolle → flere barn-roller muligt).
    const migRows = rows.filter((r) => String(r.person_id) === personId);
    if (!migRows.length) return;
    if (migRows.some((r) => r.rolle === 'partner')) {
      somPartner.push({
        familyId, type: typeAf.get(familyId) ?? '',
        partnere: rows.filter((r) => r.rolle === 'partner' && String(r.person_id) !== personId)
          .map((r) => ({ personId: String(r.person_id), navn: navnAf(r.person_id), aar: aarAf(r.person_id), konfidens: r.konfidens, ordinal: r.ordinal })),
        boern: rows.filter((r) => (BARN_ROLLER as readonly string[]).includes(r.rolle) && String(r.person_id) !== personId)
          .map((r) => ({ personId: String(r.person_id), navn: navnAf(r.person_id), aar: aarAf(r.person_id), rolle: r.rolle, konfidens: r.konfidens, ordinal: r.ordinal })),
      });
    }
    migRows.filter((r) => (BARN_ROLLER as readonly string[]).includes(r.rolle)).forEach((mig) => {
      somBarn.push({
        familyId, rolle: mig.rolle, konfidens: mig.konfidens,
        foraeldre: rows.filter((r) => r.rolle === 'partner')
          .map((r) => ({ personId: String(r.person_id), navn: navnAf(r.person_id) })),
      });
    });
  });
  return { somPartner, somBarn };
}

export async function fetchPersonFamilie(id: string, model: Model | null): Promise<PersonFamilie> {
  const mine = await getAll<{ family_id: number }>(() =>
    supabase.from('family_member').select('family_id').eq('person_id', Number(id)).order('family_id').order('rolle'));
  const famIds = Array.from(new Set(mine.map((m) => m.family_id)));
  if (!famIds.length) return { somPartner: [], somBarn: [] };
  const [members, families] = await Promise.all([
    getAll<RawFamRow>(() =>
      supabase.from('family_member').select('family_id,person_id,rolle,ordinal,konfidens').in('family_id', famIds)
        .order('ordinal', { ascending: true, nullsFirst: false }).order('person_id').order('family_id').order('rolle')),
    getAll<RawFamilyMeta>(() => supabase.from('family').select('id,type').in('id', famIds).order('id')),
  ]);
  return mapFamilieRows(id, families, members, model);
}

// --- Relationer pr. person (hverv/godser) — navne slås op direkte (ingen Aux i web) ---

// oprindelse (hvor relationens udsagn kommer fra): 'bog' må ikke slettes; 'redaktion' er redaktionens eget ejerforhold,
// som kan trækkes tilbage; 'ingen' har ingen kildepåstand og kan fjernes; 'ukendt' kunne ikke afgøres og beskyttes som
// bogens (hellere et skjult kryds end en slettet kildepåstand), men rækken må ikke påstå »Fra bogen«.
// Rollen redaktion spørger databasen (red_relation_oprindelse). Andre roller må ikke kalde den og afgør det som før af
// påstandene: 'bog', når mindst én ikke er redaktørens egen (uforanderlig er ikke false), ellers 'ingen'.
export type RelationOprindelse = 'bog' | 'redaktion' | 'ingen' | 'ukendt';
export type PersonRelation = { relationId: number; art: 'hverv' | 'gods' | 'event'; objektType: string; objektId: string; navn: string; rolle: string; periode: string; oprindelse: RelationOprindelse; kildeTekst: string | null;
  personId: string; periodType: string | null; ikkeGods: boolean;
  /** Som de står i databasen: det, en rettelse sammenlignes med. */
  rolleRaa: string | null; periodeRaa: string | null;
  /** Kun embeder, og kun for redaktionen. null = ingen er valgt; undefined = ikke hentet. */
  valgtAssertionId: string | null | undefined;
  /** Embedets uforanderlige påstande: det, der stod før en rettelse. Kun for redaktionen. undefined = ikke hentet. */
  oprindelige?: OprindeligPaastand[] };
/** Kun det, påstanden selv siger; organisationen står ikke i den. */
export type OprindeligPaastand = { assertionId: string; rolle: string | null; periode: string | null; naevnt: boolean };
type RawRelRow = { id: number; objekt_type: string; objekt_id: number; rolle: string | null; periode_raw: string | null; period_type?: string | null };

const fejlBesked = (e: unknown) => (e instanceof Error ? e.message : (e as { message?: string } | null)?.message ?? e);

// Et svar uden rækkeliste og uden fejl kan ikke afgøres: det må ikke ligne »ingen rækker«. PostgREST afkorter lydløst ved
// 1000 rækker (getAll.PAGE); en fuld side kan have mistet rækker.
async function alleEllerFejl<T>(opslag: PromiseLike<{ data: unknown; error: unknown }>, hvad: string): Promise<{ data: T[] | null; error: unknown }> {
  const svar = await opslag;
  if (svar.error) return { data: null, error: svar.error };
  const data = svar.data as T[] | null;
  if (data == null) return { data: null, error: new Error(`${hvad}-opslaget gav intet svar`) };
  if (data.length >= 1000) return { data: null, error: new Error(`${hvad}-opslaget kan være afkortet`) };
  return { data, error: null };
}

// Mængden af relationer, der har en påstand fra bogen. Kaster ved enhver fejl; kalderen vælger den sikre standard.
async function fetchBogRelationer(relationIds: number[]): Promise<Set<number>> {
  const rows = await fetchInChunks(relationIds, (idsChunk) => alleEllerFejl<{ target_id: number; uforanderlig: boolean | null }>(
    supabase.from('assertion').select('target_id,uforanderlig').eq('target_type', 'relation').in('target_id', idsChunk), 'assertion'));
  return new Set(rows.filter((a) => a.uforanderlig !== false).map((a) => Number(a.target_id)));
}

async function oprindelseAfPaastande(relationIds: number[]): Promise<(id: number) => RelationOprindelse> {
  try {
    const bog = await fetchBogRelationer(relationIds);
    return (id) => (bog.has(id) ? 'bog' : 'ingen');
  } catch (e) {
    console.warn('[fetchPersonRelationer] opslag af bogens påstande fejlede — alle relationer behandles som ukendte:', fejlBesked(e));
    return () => 'ukendt';
  }
}

const OPRINDELSE_BID = 500; // red_relation_oprindelse afviser flere
const KENDTE_OPRINDELSER: ReadonlySet<unknown> = new Set(['bog', 'redaktion', 'ingen']);

// Hver bid står for sig: fejler den, eller mangler et id i svaret, er netop de rækker 'ukendt'.
async function oprindelseFraDatabasen(relationIds: number[]): Promise<(id: number) => RelationOprindelse> {
  const svar = new Map<number, RelationOprindelse>();
  for (let i = 0; i < relationIds.length; i += OPRINDELSE_BID) {
    try {
      const { data, error } = await supabase.rpc('red_relation_oprindelse', { p_relation_ids: relationIds.slice(i, i + OPRINDELSE_BID) });
      if (error || !data) throw error ?? new Error('red_relation_oprindelse gav intet svar');
      for (const r of data as { relation_id: number; oprindelse: string }[]) {
        if (KENDTE_OPRINDELSER.has(r.oprindelse)) svar.set(Number(r.relation_id), r.oprindelse as RelationOprindelse);
      }
    } catch (e) {
      console.warn('[fetchPersonRelationer] red_relation_oprindelse fejlede — relationerne behandles som ukendte:', fejlBesked(e));
    }
  }
  return (id) => svar.get(id) ?? 'ukendt';
}

type RawEgenCit = Pick<RawCit, 'assertion_id' | 'source_id' | 'side_trykt' | 'source'>;

// Kilden til redaktionens egne ejerforhold (»<kilde, side>«), formateret med kildeAf som på oplysningskortene og taget
// fra den nyeste påstand med en citation (red_ret_ejerforhold lægger en ny påstand oven på og kopierer citationen).
// Citat og kvalitet gives ikke videre: teksten er den samme før og efter en rettelse, og et citat vises aldrig som kilde.
// Mangler kilden, eller kan den ikke hentes, udelades den.
async function fetchEjerforholdKilder(relationIds: number[]): Promise<Map<number, string>> {
  const tekster = new Map<number, string>();
  if (!relationIds.length) return tekster;
  try {
    const paastande = await fetchInChunks(relationIds, (idsChunk) => alleEllerFejl<{ id: number; target_id: number }>(
      supabase.from('assertion').select('id,target_id').eq('target_type', 'relation').in('target_id', idsChunk), 'assertion'));
    if (!paastande.length) return tekster;
    const citationer = await fetchInChunks(paastande.map((a) => a.id), (idsChunk) => alleEllerFejl<RawEgenCit>(
      supabase.from('citation').select('assertion_id,source_id,side_trykt,source(titel,udgave)').in('assertion_id', idsChunk), 'citation'));
    for (const a of [...paastande].sort((x, y) => y.id - x.id)) {
      const relationId = Number(a.target_id);
      const c = citationer.find((x) => Number(x.assertion_id) === Number(a.id));
      if (!c || tekster.has(relationId)) continue;
      const tekst = kildeAf({
        assertionId: a.id, vaerdi: '', erKonklusion: true,
        kilder: [{
          sourceId: c.source_id, sourceTitel: c.source?.titel ?? undefined, sourceUdgave: c.source?.udgave ?? undefined,
          sideTrykt: c.side_trykt ?? undefined,
        }],
      });
      if (tekst !== 'ingen kilde') tekster.set(relationId, tekst);
    }
  } catch (e) {
    console.warn('[fetchPersonRelationer] kilden til redaktionens ejerforhold kunne ikke hentes:', fejlBesked(e));
  }
  return tekster;
}

// Et fejlet opslag er ikke »ingen valgt«: så er svaret undefined, og embedet kan ikke rettes.
async function fetchValgtePaastande(relationIds: number[]): Promise<(id: number) => string | null | undefined> {
  if (!relationIds.length) return () => undefined;
  try {
    const rows = await fetchInChunks(relationIds, (idsChunk) => alleEllerFejl<{ target_id: number; valgt_assertion_id: number | null }>(
      supabase.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'relation').in('target_id', idsChunk), 'conclusion'));
    const valgte = new Map(rows.map((r) => [Number(r.target_id), r.valgt_assertion_id == null ? null : String(r.valgt_assertion_id)]));
    return (id) => valgte.get(id) ?? null;
  } catch (e) {
    console.warn('[fetchPersonRelationer] embedernes valgte påstande kunne ikke hentes:', fejlBesked(e));
    return () => undefined;
  }
}

// Et fejlet opslag er ikke »ingen«: så er svaret undefined.
async function fetchOprindelige(relationIds: number[]): Promise<(id: number) => OprindeligPaastand[] | undefined> {
  if (!relationIds.length) return () => undefined;
  type Raw = { id: number; target_id: number; vaerdi_tekst: string | null; date_raw: string | null; date_qualifier: string | null; uforanderlig: boolean | null };
  try {
    const rows = (await fetchInChunks(relationIds, (idsChunk) => alleEllerFejl<Raw>(
      supabase.from('assertion').select('id,target_id,vaerdi_tekst,date_raw,date_qualifier,uforanderlig').eq('target_type', 'relation').in('target_id', idsChunk), 'assertion')))
      .filter((a) => a.uforanderlig !== false);
    return (id) => rows.filter((a) => Number(a.target_id) === id)
      .map((a) => ({ assertionId: String(a.id), rolle: a.vaerdi_tekst, periode: a.date_raw, naevnt: a.date_qualifier === 'floruit' }));
  } catch (e) {
    console.warn('[fetchPersonRelationer] embedernes oprindelige påstande kunne ikke hentes:', fejlBesked(e));
    return () => undefined;
  }
}

/** Rollerne, der findes på embeder i dag: forslag i formularen. */
export async function fetchEmbedeRoller(): Promise<string[]> {
  const rows = await getAll<{ rolle: string | null }>(() =>
    supabase.from('relation').select('id,rolle').eq('subjekt_type', 'person').eq('objekt_type', 'organisation').order('id'));
  return [...new Set(rows.map((r) => r.rolle?.trim() ?? ''))].filter(Boolean).sort((a, b) => a.localeCompare(b, 'da'));
}

export async function fetchPersonRelationer(id: string, opts?: { redaktion?: boolean }): Promise<PersonRelation[]> {
  const rows = await getAll<RawRelRow>(() =>
    supabase.from('relation').select('id,objekt_type,objekt_id,rolle,periode_raw,period_type')
      .eq('subjekt_type', 'person').eq('subjekt_id', Number(id))
      .in('objekt_type', ['organisation', 'estate', 'historical_event']).order('id'));
  const orgIds = rows.filter((r) => r.objekt_type === 'organisation').map((r) => r.objekt_id);
  const estIds = rows.filter((r) => r.objekt_type === 'estate').map((r) => r.objekt_id);
  const relationIds = rows.map((r) => r.id);
  const embeder = opts?.redaktion ? rows.filter((r) => r.objekt_type === 'organisation').map((r) => r.id) : [];
  const [{ org: orgNavn, estate: estNavn, estateIkkeGods }, { oprindelseAf, kilder }, valgtAf, oprindeligeAf] = await Promise.all([
    resolveOrgEstateNames(orgIds, estIds),
    (async () => {
      const oprindelseAf = await (opts?.redaktion ? oprindelseFraDatabasen(relationIds) : oprindelseAfPaastande(relationIds));
      const kilder = await fetchEjerforholdKilder(opts?.redaktion ? relationIds.filter((r) => oprindelseAf(r) === 'redaktion') : []);
      return { oprindelseAf, kilder };
    })(),
    fetchValgtePaastande(embeder),
    fetchOprindelige(embeder),
  ]);
  return rows.map((r) => {
    const objektId = String(r.objekt_id);
    let art: PersonRelation['art'] = 'event';
    let navn = `Begivenhed #${objektId}`;
    if (r.objekt_type === 'organisation') { art = 'hverv'; navn = orgNavn.get(objektId) || `#${objektId}`; }
    else if (r.objekt_type === 'estate') { art = 'gods'; navn = estNavn.get(objektId) || `#${objektId}`; }
    return { relationId: r.id, art, objektType: r.objekt_type, objektId, navn, rolle: r.rolle ?? '', periode: r.periode_raw ?? '', oprindelse: oprindelseAf(r.id), kildeTekst: kilder.get(r.id) ?? null,
      personId: id, periodType: r.period_type ?? null, ikkeGods: art === 'gods' && estateIkkeGods.has(objektId),
      rolleRaa: r.rolle, periodeRaa: r.periode_raw, valgtAssertionId: art === 'hverv' ? valgtAf(r.id) : undefined,
      oprindelige: art === 'hverv' ? oprindeligeAf(r.id) : undefined };
  });
}

// Samlet, dyr kandidat-detalje til "Sammenlign udgaver". Denne funktion må kun kaldes lazy
// ved panel-ekspansion: den komponerer de eksisterende redaktions-fetches og introducerer ingen
// ny query/RPC. Familie-navne opløses af panelet mod SammenlignUdgavers ufoldede person-cache.
export type KandidatDetalje = {
  evidence: PersonEvidence;
  narrativer: PersonNarrativ[];
  familie: PersonFamilie;
  relationer: Omit<PersonRelation, 'personId' | 'periodType' | 'ikkeGods' | 'rolleRaa' | 'periodeRaa' | 'valgtAssertionId' | 'oprindelige'>[]; // kandidaten er kendt; resten er til den samlede side
};

type KandidatDetaljeLoaders = {
  evidence: typeof fetchPersonEvidence;
  narrativer: typeof fetchNarrativer;
  familie: (personId: string) => Promise<PersonFamilie>;
  relationer: typeof fetchPersonRelationer;
};

const kandidatDetaljeLoaders: KandidatDetaljeLoaders = {
  evidence: fetchPersonEvidence,
  narrativer: fetchNarrativer,
  familie: (personId) => fetchPersonFamilie(personId, null),
  relationer: fetchPersonRelationer,
};

export async function fetchKandidatDetalje(
  personId: string,
  loaders: KandidatDetaljeLoaders = kandidatDetaljeLoaders,
): Promise<KandidatDetalje> {
  const [evidence, narrativer, familie, relationer] = await Promise.all([
    loaders.evidence(personId),
    loaders.narrativer('person', Number(personId)),
    loaders.familie(personId),
    loaders.relationer(personId),
  ]);
  return { evidence, narrativer, familie, relationer };
}

// --- samme_som identitets-links (spec 2026-07-02) ---
export type SammeSomLink = { relationId: string; retning: 'alias' | 'kanonisk'; modpartId: string };

// Klassificér rå samme_som-rækker set fra personId: alias hvis personen er subjekt (peger på en
// kanonisk), kanonisk hvis personen er objekt (andre peger på den). Ren/testbar.
export function mapSammeSomLinks(
  personId: string,
  rows: { id: number | string; subjekt_id: number | string; objekt_id: number | string }[],
): SammeSomLink[] {
  return rows.map((r) =>
    String(r.subjekt_id) === personId
      ? { relationId: String(r.id), retning: 'alias' as const, modpartId: String(r.objekt_id) }
      : { relationId: String(r.id), retning: 'kanonisk' as const, modpartId: String(r.subjekt_id) },
  );
}

// Hent alle samme_som-links der involverer personId (begge retninger).
export async function fetchSammeSomLinks(personId: string): Promise<SammeSomLink[]> {
  const data = orThrow(await supabase
    .from('relation')
    .select('id,subjekt_id,objekt_id')
    .eq('rolle', 'samme_som')
    .eq('subjekt_type', 'person')
    .eq('objekt_type', 'person')
    .or(`subjekt_id.eq.${Number(personId)},objekt_id.eq.${Number(personId)}`), 'fetchSammeSomLinks');
  return mapSammeSomLinks(personId, (data ?? []) as never);
}

// --- Medier pr. person, redaktør-scope (mediehåndtering Slice 0g, porteret fra mobile) ---
// Adskilt fra data/media.ts's fetchPersonMedia (den er RLS-gatet til 'klar'+maa_publiceres for
// anon/medlem); redaktionens redaktion_read-politik viser ALLE upload_status, så redaktøren ser
// egne uploads (også 'kladde') uanset rettigheds-/publikationsstatus. Navngivet forskelligt fra
// media.ts's samme-formåls-funktion for at undgå importforveksling i Redaktion.tsx.
// Fase 1: redaktionen beholder også upload_status='fjernet', så mediet kan genoprettes fra filsiden.
export type PersonMedia = {
  id: string; relationId: string; slags: string; titel: string | null; storagePath: string | null;
  kunstner: string | null; datering: string | null; rettighederStatus: string;
  mimeType: string | null; byteSize: number | null; bredde: number | null; hoejde: number | null;
  originalFilnavn: string | null; uploadStatus: string; maaPubliceres: boolean; createdAt: string | null;
  primaer: boolean; sha256: string | null; url: string | null; thumbUrl: string | null;
};
type RawPersonMediaRow = { id: number | string; slags: string | null; titel: string | null; kunstner: string | null;
  datering: string | null; storage_path: string | null; upload_status: string | null;
  maa_publiceres: boolean | null; rettigheder_status: string | null; mime_type: string | null;
  byte_size: number | null; bredde: number | null; hoejde: number | null; original_filnavn: string | null;
  created_at?: string | null; sha256?: string | null };

// signed/relByMediaId/thumbPathByMediaId er valgfri (default tomme Maps) så testen kan kalde ren,
// netværksfri — kun fetch-funktionerne nedenfor sender reelt udfyldte Maps (signeret ét sted,
// ligesom media.ts's loadMediaItems, i stedet for at kalderen holder separat state + effekt).
// thumbUrl (billedstørrelser 2026-07-05, Slice B3): falder tilbage til url hvis ingen thumb-variant
// findes (rækker fra før Slice B, eller ren pre-variant-fejl).
export function mapPersonMediaRows(
  rows: RawPersonMediaRow[],
  signed: Map<string, string> = new Map(),
  relByMediaId: Map<string, string> = new Map(),
  thumbPathByMediaId: Map<string, string> = new Map(),
): PersonMedia[] {
  return rows.map((m) => {
      const url = m.storage_path ? signed.get(m.storage_path) ?? null : null;
      const thumbPath = thumbPathByMediaId.get(String(m.id));
      return {
        id: String(m.id),
        relationId: relByMediaId.get(String(m.id)) ?? '',
        slags: m.slags ?? '',
        titel: m.titel,
        storagePath: m.storage_path,
        kunstner: m.kunstner,
        datering: m.datering,
        rettighederStatus: m.rettigheder_status ?? 'ukendt',
        mimeType: m.mime_type,
        byteSize: m.byte_size,
        bredde: m.bredde,
        hoejde: m.hoejde,
        originalFilnavn: m.original_filnavn,
        uploadStatus: m.upload_status ?? 'kladde',
        maaPubliceres: Boolean(m.maa_publiceres),
        createdAt: m.created_at ?? null,
        primaer: false,
        sha256: m.sha256 ?? null,
        url,
        thumbUrl: (thumbPath ? signed.get(thumbPath) : null) ?? url,
      };
    });
}

// Review 37 R37S8-1 (#397): original_filnavn og sha256 er ikke læsbare direkte på media (kolonne-kontrakten i
// mediaKontrakt.ts); redaktionen henter dem gennem den rolle-gatede red_media_interne_felter i bidder à højst
// MEDIA_INTERNE_FELTER_BID id'er (serverens loft er 1000). Svaret caster id til tekst, så et bigint-id aldrig passerer
// et JavaScript number; et id over 2^53 sendes som streng (PostgREST læser JSON-arrayet ind i bigint[]).
export type MediaInterneFelter = { originalFilnavn: string | null; sha256: string | null };
type RawMediaInterneFelter = { id: number | string; original_filnavn: string | null; sha256: string | null };
type InterneFelterRpc = (ids: (number | string)[]) => Promise<{ data: RawMediaInterneFelter[] | null; error: { message: string } | null }>;

const defaultInterneFelterRpc: InterneFelterRpc = async (ids) => {
  const { data, error } = await supabase.rpc('red_media_interne_felter', { p_ids: ids })
    .select('id::text,original_filnavn,sha256');
  return { data: data as RawMediaInterneFelter[] | null, error };
};

const bigintArg = (id: number | string): number | string => {
  if (typeof id === 'number') return id;
  const n = Number(id);
  return Number.isSafeInteger(n) ? n : id;
};

// Et medlem kan åbne redaktionen i forslagstilstand og se de medier, RLS viser det; serverens gate svarer da
// »Kun redaktion«. Det er ikke en fejl i listen, men netop skellet: medlemmet får listen uden de interne felter (null).
// Alle andre fejl kastes frem.
const erIkkeRedaktion = (error: { message?: string } | null | undefined) => error?.message === 'Kun redaktion';
export async function fetchMediaInterneFelter(
  ids: readonly (number | string)[],
  rpc: InterneFelterRpc = defaultInterneFelterRpc,
): Promise<Map<string, MediaInterneFelter>> {
  const unikke = [...new Map(ids.map((id) => [String(id), id])).values()];
  const out = new Map<string, MediaInterneFelter>();
  for (let i = 0; i < unikke.length; i += MEDIA_INTERNE_FELTER_BID) {
    const bid = unikke.slice(i, i + MEDIA_INTERNE_FELTER_BID).map(bigintArg);
    const svar = await rpc(bid);
    if (erIkkeRedaktion(svar.error)) return new Map();
    const rows = orThrow(svar, 'red_media_interne_felter') ?? [];
    for (const r of rows) out.set(String(r.id), { originalFilnavn: r.original_filnavn, sha256: r.sha256 });
  }
  return out;
}

/** Fletter de interne felter ind på id; et medie uden svar (fx slettet imellem) får null i begge. */
export function flettInterneFelter<T extends { id: number | string }>(
  rows: readonly T[], felter: ReadonlyMap<string, MediaInterneFelter>,
): (T & { original_filnavn: string | null; sha256: string | null })[] {
  return rows.map((r) => {
    const f = felter.get(String(r.id));
    return { ...r, original_filnavn: f?.originalFilnavn ?? null, sha256: f?.sha256 ?? null };
  });
}

// Fælles hale: rel-par (media-id + relation-id) → signede/mappede PersonMedia. Retningen af selve
// relations-forespørgslen (person→media vs. media→objekt) afgøres af kalderne nedenfor.
async function mediaFromRelPairs(pairs: { mediaId: number; relationId: number; primaer?: boolean }[]): Promise<PersonMedia[]> {
  if (!pairs.length) return [];
  const relByMediaId = new Map(pairs.map((p) => [String(p.mediaId), String(p.relationId)]));
  const primaerByMediaId = new Map(pairs.map((p) => [String(p.mediaId), p.primaer === true]));
  const mediaIds = pairs.map((p) => p.mediaId);
  const [tabelRows, interne, thumbPathByMediaId] = await Promise.all([
    getAll<Omit<RawPersonMediaRow, 'original_filnavn' | 'sha256'>>(() =>
      supabase.from('media').select('id,slags,titel,kunstner,datering,storage_path,upload_status,maa_publiceres,rettigheder_status,mime_type,byte_size,bredde,hoejde,created_at').in('id', mediaIds).order('id')),
    fetchMediaInterneFelter(mediaIds),
    fetchThumbPathByMediaId(mediaIds),
  ]);
  const rows = flettInterneFelter(tabelRows, interne);
  const signed = await signPaths([
    ...rows.map((r) => r.storage_path ?? ''),
    ...thumbPathByMediaId.values(),
  ].filter(Boolean));
  return mapPersonMediaRows(rows, signed, relByMediaId, thumbPathByMediaId)
    .map((media) => ({ ...media, primaer: primaerByMediaId.get(media.id) === true }));
}

export async function fetchRedPersonMedia(id: string): Promise<PersonMedia[]> {
  const rels = await getAll<{ id: number; objekt_id: number; kvalifikator: { primaer?: boolean } | null }>(() =>
    supabase.from('relation').select('id,objekt_id,kvalifikator')
      .eq('subjekt_type', 'person').eq('subjekt_id', Number(id))
      .eq('objekt_type', 'media').eq('rolle', 'afbildet').order('id'));
  return mediaFromRelPairs(rels.map((r) => ({
    mediaId: r.objekt_id, relationId: r.id, primaer: r.kvalifikator?.primaer === true,
  })));
}

// Objekt-foto (gods/våben m.fl.): relationen går OMVENDT af person-varianten — media er subjekt,
// objektet (estate/coat_of_arms) er objekt (jf. red_upload_media's p_objekt_type-gren).
export async function fetchRedObjectMedia(objektType: string, objektId: string): Promise<PersonMedia[]> {
  const rels = await getAll<{ id: number; subjekt_id: number }>(() =>
    supabase.from('relation').select('id,subjekt_id')
      .eq('subjekt_type', 'media')
      .eq('objekt_type', objektType).eq('objekt_id', Number(objektId))
      .eq('rolle', 'afbildet').order('id'));
  return mediaFromRelPairs(rels.map((r) => ({ mediaId: r.subjekt_id, relationId: r.id })));
}

// --- Tværgående mediebibliotek + "bruges på" (mediehåndtering fase 2) ---

export type MedieKoe = 'rettigheder' | 'loese' | 'strandede' | 'papirkurv' | 'dubletter';

const TIME = 60 * 60 * 1000;
const DAG = 24 * TIME;
const UGE = 7 * DAG;
const MAANED = 30 * DAG;

export function formatMedieAlder(createdAt: string | null, nu: Date = new Date()): string {
  if (!createdAt) return 'ukendt alder';
  const oprettet = Date.parse(createdAt);
  const nuTid = nu.getTime();
  if (!Number.isFinite(oprettet) || !Number.isFinite(nuTid) || oprettet > nuTid) return 'ukendt alder';
  const alder = nuTid - oprettet;
  if (alder < TIME) return 'under 1 time — muligvis i gang';
  if (alder < DAG) {
    const timer = Math.floor(alder / TIME);
    return `${timer} ${timer === 1 ? 'time' : 'timer'}`;
  }
  if (alder < UGE) {
    const dage = Math.floor(alder / DAG);
    return `${dage} ${dage === 1 ? 'dag' : 'dage'}`;
  }
  if (alder < MAANED) {
    const uger = Math.floor(alder / UGE);
    return `${uger} ${uger === 1 ? 'uge' : 'uger'}`;
  }
  const maaneder = Math.floor(alder / MAANED);
  return `${maaneder} ${maaneder === 1 ? 'måned' : 'måneder'}`;
}

export type MedieDubletGrundlag = {
  id: number | string;
  upload_status?: string | null;
  byte_size?: number | null;
  bredde?: number | null;
  hoejde?: number | null;
};

export function findMedieDubletKandidatIds(mediaRows: MedieDubletGrundlag[]): ReadonlySet<string> {
  const idsByNoegle = new Map<string, Set<string>>();
  for (const media of mediaRows) {
    if (media.upload_status !== 'klar'
      || media.byte_size == null || media.bredde == null || media.hoejde == null) continue;
    // Fase 3 bruger empirisk den planlagte 3-feltsnøgle. mime_type medtages ikke: testen
    // bevarer et signal på tværs af containerformat, mens køen fortsat kun er en mistanke.
    const noegle = JSON.stringify([media.byte_size, media.bredde, media.hoejde]);
    const ids = idsByNoegle.get(noegle) ?? new Set<string>();
    ids.add(String(media.id));
    idsByNoegle.set(noegle, ids);
  }
  const kandidater = new Set<string>();
  for (const ids of idsByNoegle.values()) {
    if (ids.size > 1) ids.forEach((id) => kandidater.add(id));
  }
  return kandidater;
}

/** Billeder uden kendte rettigheder eller ikke offentliggjort: køen »Rettigheder« og tallet på Overblik (#552). */
export const erIRettighedskoe = (m: { uploadStatus: string; rettighederStatus: string; maaPubliceres: boolean }): boolean =>
  m.uploadStatus === 'klar' && (m.rettighederStatus === 'ukendt' || !m.maaPubliceres);

export async function fetchRettighedskoeAntal(): Promise<number> {
  const rows = await getAll<{ upload_status: string | null; rettigheder_status: string | null; maa_publiceres: boolean | null }>(() =>
    supabase.from('media').select('id,upload_status,rettigheder_status,maa_publiceres').order('id'));
  // Samme standarder som mapPersonMediaRows, så tallet og køen er ens.
  return rows.filter((r) => erIRettighedskoe({ uploadStatus: r.upload_status ?? 'kladde', rettighederStatus: r.rettigheder_status ?? 'ukendt', maaPubliceres: Boolean(r.maa_publiceres) })).length;
}

export function klassificerMedie(
  m: { uploadStatus: string; rettighederStatus: string; maaPubliceres: boolean },
  antalAfbildet: number,
  antalMentions: number,
  harDubletKandidat: boolean,
): MedieKoe[] {
  const koeer: MedieKoe[] = [];
  if (erIRettighedskoe(m)) koeer.push('rettigheder');
  if (m.uploadStatus === 'klar' && antalAfbildet === 0 && antalMentions === 0) {
    koeer.push('loese');
  }
  if (m.uploadStatus === 'kladde' || m.uploadStatus === 'fejlet') koeer.push('strandede');
  if (m.uploadStatus === 'fjernet') koeer.push('papirkurv');
  if (m.uploadStatus === 'klar' && harDubletKandidat) koeer.push('dubletter');
  return koeer;
}

export type MediaBibliotekPost = Omit<PersonMedia, 'relationId'> & {
  antalAfbildet: number;
  antalMentions: number;
  koeer: MedieKoe[];
};

type RawPersonMediaRelation = { subjekt_id: number | string; objekt_id: number | string };
type RawObjectMediaRelation = { subjekt_id: number | string; objekt_type: string; objekt_id: number | string };
type RawMediaMentionCount = { maal_id: number | string };

// Query-specs er eksporterede, så bigint-grænsen kan testes uden netværk. Castet ligger i selve
// PostgREST SELECT'en og sker dermed før JSON-dekodning; filtre nedenfor bruger fortsat rå kolonner.
export function mediaBibliotekQuerySpecs() {
  return {
    // Uden original_filnavn/sha256 (R37S8-1): de flettes ind fra red_media_interne_felter.
    media: { table: 'media', select: 'id::text,slags,titel,kunstner,datering,storage_path,upload_status,maa_publiceres,rettigheder_status,mime_type,byte_size,bredde,hoejde,created_at' },
    personRelationer: { table: 'relation', select: 'subjekt_id::text,objekt_id::text' },
    objektRelationer: { table: 'relation', select: 'subjekt_id::text,objekt_type,objekt_id::text' },
    mentions: { table: 'text_mention', select: 'maal_id::text' },
  } as const;
}

function countById(rows: Array<number | string>): Map<string, number> {
  const out = new Map<string, number>();
  for (const id of rows) {
    const key = String(id);
    out.set(key, (out.get(key) ?? 0) + 1);
  }
  return out;
}

export function mapMediaBibliotekRows(
  mediaRows: RawPersonMediaRow[],
  personRelationer: RawPersonMediaRelation[],
  objektRelationer: RawObjectMediaRelation[],
  mentions: RawMediaMentionCount[],
  signed: Map<string, string> = new Map(),
  thumbPathByMediaId: Map<string, string> = new Map(),
): MediaBibliotekPost[] {
  const afbildetByMediaId = new Map<string, Set<string>>();
  const tilfoej = (mediaId: number | string, target: string) => {
    const targets = afbildetByMediaId.get(String(mediaId)) ?? new Set<string>();
    targets.add(target); afbildetByMediaId.set(String(mediaId), targets);
  };
  personRelationer.forEach((r) => tilfoej(r.objekt_id, `person:${r.subjekt_id}`));
  objektRelationer.forEach((r) => tilfoej(r.subjekt_id, `${r.objekt_type}:${r.objekt_id}`));
  const mentionCount = countById(mentions.map((m) => m.maal_id));
  const dubletKandidatIds = findMedieDubletKandidatIds(mediaRows);

  return mapPersonMediaRows(mediaRows, signed, new Map(), thumbPathByMediaId).map(({ relationId: _relationId, ...media }) => {
    const antalAfbildet = afbildetByMediaId.get(media.id)?.size ?? 0;
    const antalMentions = mentionCount.get(media.id) ?? 0;
    return {
      ...media,
      antalAfbildet,
      antalMentions,
      koeer: klassificerMedie(media, antalAfbildet, antalMentions, dubletKandidatIds.has(media.id)),
    };
  });
}

export async function fetchMediaBibliotek(): Promise<MediaBibliotekPost[]> {
  // Ingen upload_status-filter her: kladder, fejl og fjernede rækker er selve grundlaget for
  // bibliotekets strandede-/papirkurvskøer. RLS afgør fortsat, hvem der må se dem.
  const specs = mediaBibliotekQuerySpecs();
  const [tabelRows, personRelationer, objektRelationer, mentions] = await Promise.all([
    getAll<Omit<RawPersonMediaRow, 'original_filnavn' | 'sha256'>>(() =>
      supabase.from(specs.media.table).select(specs.media.select).order('id')),
    getAll<RawPersonMediaRelation>(() =>
      supabase.from(specs.personRelationer.table).select(specs.personRelationer.select).eq('subjekt_type', 'person').eq('objekt_type', 'media').eq('rolle', 'afbildet').order('id')),
    getAll<RawObjectMediaRelation>(() =>
      supabase.from(specs.objektRelationer.table).select(specs.objektRelationer.select).eq('subjekt_type', 'media').in('objekt_type', [...MEDIA_AFBILDET_OBJEKT_TYPER]).eq('rolle', 'afbildet').order('id')),
    getAll<RawMediaMentionCount>(() =>
      supabase.from(specs.mentions.table).select(specs.mentions.select).eq('maal_type', 'media').order('kilde_type').order('kilde_id').order('maal_id')),
  ]);
  const mediaIds = tabelRows.map((m) => m.id);
  const [interne, thumbPathByMediaId] = await Promise.all([
    fetchMediaInterneFelter(mediaIds),
    fetchThumbPathByMediaId(mediaIds),
  ]);
  const mediaRows = flettInterneFelter(tabelRows, interne);
  const signed = await signPaths([
    ...mediaRows.map((m) => m.storage_path ?? ''),
    ...thumbPathByMediaId.values(),
  ].filter(Boolean));
  return mapMediaBibliotekRows(mediaRows, personRelationer, objektRelationer, mentions, signed, thumbPathByMediaId);
}

export async function fetchVaabenEjere(): Promise<{
  slaegter: { id: string; navn: string; ikkeUdgivet?: boolean }[]; // alle, uanset status; redaktøren kan gøre våbnet klar før udgivelsen
  linjer: { id: string; navn: string; kode: string | null; slaegtId: string | null }[];
  koblinger: { ejerType: 'slaegt' | 'lineage'; ejerId: string; vaabenId: string }[];
}> {
  const [slaegter, linjer, koblinger] = await Promise.all([
    getAll<{ id: string; navn: string; status: string }>(() =>
      supabase.from('slaegt').select('id::text,navn,status').order('sorteringsnavn').order('id')),
    getAll<{ id: string; navn: string; kode: string | null; slaegt_id: string | null }>(() =>
      supabase.from('lineage').select('id::text,navn,kode,slaegt_id::text').not('kode', 'is', null).order('kode').order('id')),
    getAll<{ subjekt_type: string; subjekt_id: string; objekt_id: string }>(() =>
      supabase.from('relation').select('subjekt_type,subjekt_id::text,objekt_id::text')
        .eq('rolle', 'vaaben').eq('objekt_type', 'coat_of_arms').in('subjekt_type', ['slaegt', 'lineage']).order('id')),
  ]);
  // En linje, der kun er slægten selv, er ikke en ejer ved siden af slægten — medmindre den allerede har et våben.
  const hele = slaegtsraekker(linjer, slaegter.map((r) => ({ id: String(r.id), navn: r.navn })));
  const koblet = new Set(koblinger.filter((k) => k.subjekt_type === 'lineage').map((k) => String(k.subjekt_id)));
  return {
    slaegter: slaegter.map((r) => ({ id: String(r.id), navn: r.navn, ...(erUdgivetSlaegt(r.status) ? {} : { ikkeUdgivet: true }) })),
    linjer: linjer.filter((r) => !hele.has(String(r.id)) || koblet.has(String(r.id))).map((r) => ({ id: String(r.id), navn: r.navn, kode: r.kode, slaegtId: r.slaegt_id == null ? null : String(r.slaegt_id) })),
    koblinger: koblinger.map((r) => ({ ejerType: r.subjekt_type as 'slaegt' | 'lineage', ejerId: String(r.subjekt_id), vaabenId: String(r.objekt_id) })),
  };
}

export type MediaAnvendelse = {
  afbildet: { type: string; id: string; navn: string; relationId: string; primaer: boolean; maerke: boolean }[];
  mentions: { kildeType: string; kildeId: string; subjektNavn: string }[];
};

type RawMediaPersonAnvendelse = { id: number | string; subjekt_id: number | string;
  kvalifikator?: { primaer?: boolean } | null };
type RawMediaObjektAnvendelse = { id: number | string; objekt_type: string; objekt_id: number | string;
  kvalifikator?: { maerke?: boolean } | null };
type RawMediaMention = { kilde_type: string; kilde_id: number | string };
type RawNarrativeSubject = { id: number | string; subjekt_type: string; subjekt_id: number | string };

export function mediaAnvendelseQuerySpecs() {
  return {
    personRelationer: { table: 'relation', select: 'id::text,subjekt_id::text,kvalifikator' },
    objektRelationer: { table: 'relation', select: 'id::text,objekt_type,objekt_id::text,kvalifikator' },
    mentions: { table: 'text_mention', select: 'kilde_type,kilde_id::text' },
    narrativer: { table: 'narrative', select: 'id::text,subjekt_type,subjekt_id::text' },
  } as const;
}

const subjectKey = (type: string, id: number | string) => `${type}:${id}`;
const fallbackSubjectName = (type: string, id: number | string) => `${type} #${id}`;

export function mapMediaAnvendelse(rows: {
  personRelationer: RawMediaPersonAnvendelse[];
  objektRelationer: RawMediaObjektAnvendelse[];
  mentions: RawMediaMention[];
  narrativer: RawNarrativeSubject[];
  navneBySubjekt: Map<string, string>;
}): MediaAnvendelse {
  const narrativById = new Map(rows.narrativer.map((n) => [String(n.id), n]));
  return {
    afbildet: [
      ...rows.personRelationer.map((r) => ({
        type: 'person',
        id: String(r.subjekt_id),
        navn: rows.navneBySubjekt.get(subjectKey('person', r.subjekt_id)) ?? fallbackSubjectName('person', r.subjekt_id),
        relationId: String(r.id),
        primaer: r.kvalifikator?.primaer === true,
        maerke: false,
      })),
      ...rows.objektRelationer.map((r) => ({
        type: r.objekt_type,
        id: String(r.objekt_id),
        navn: rows.navneBySubjekt.get(subjectKey(r.objekt_type, r.objekt_id)) ?? fallbackSubjectName(r.objekt_type, r.objekt_id),
        relationId: String(r.id),
        primaer: false,
        maerke: r.kvalifikator?.maerke === true,
      })),
    ],
    mentions: rows.mentions.map((m) => {
      const narrativ = m.kilde_type === 'narrative' ? narrativById.get(String(m.kilde_id)) : undefined;
      return {
        kildeType: m.kilde_type,
        kildeId: String(m.kilde_id),
        subjektNavn: narrativ
          ? rows.navneBySubjekt.get(subjectKey(narrativ.subjekt_type, narrativ.subjekt_id))
            ?? fallbackSubjectName(narrativ.subjekt_type, narrativ.subjekt_id)
          : '(ukendt subjekt)',
      };
    }),
  };
}

function parseDatabaseId(value: string): number | string | null {
  const trimmed = value.trim();
  if (!/^[1-9][0-9]*$/.test(trimmed) || trimmed.length > 19 || (trimmed.length === 19 && trimmed > '9223372036854775807')) return null;
  const id = Number(trimmed);
  return Number.isSafeInteger(id) ? id : trimmed;
}

async function fetchMediaSubjectNames(subjects: { type: string; id: number | string }[]): Promise<Map<string, string>> {
  const idsByType = new Map<string, Set<number | string>>();
  for (const subject of subjects) {
    const ids = idsByType.get(subject.type) ?? new Set<number | string>();
    ids.add(subject.id);
    idsByType.set(subject.type, ids);
  }
  const out = new Map<string, string>();
  await Promise.all([...idsByType].map(async ([type, idSet]) => {
    const ids = [...idSet];
    if (!ids.length) return;
    if (type === 'person') {
      const rows = await getAll<{ id: number | string; visning_navn: string | null }>(() =>
        supabase.from('person').select('id::text,visning_navn').in('id', dbIder(ids)).order('id'));
      rows.forEach((r) => out.set(subjectKey(type, r.id), r.visning_navn ?? fallbackSubjectName(type, r.id)));
    } else if (type === 'estate') {
      const rows = await getAll<{ id: number | string; navn: string | null }>(() =>
        supabase.from('estate').select('id::text,navn').in('id', dbIder(ids)).order('id'));
      rows.forEach((r) => out.set(subjectKey(type, r.id), r.navn ?? fallbackSubjectName(type, r.id)));
    } else if (type === 'coat_of_arms') {
      const rows = await getAll<{ id: number | string; blasonering: string | null }>(() =>
        supabase.from('coat_of_arms').select('id::text,blasonering').in('id', dbIder(ids)).order('id'));
      rows.forEach((r) => out.set(subjectKey(type, r.id), r.blasonering ?? fallbackSubjectName(type, r.id)));
    } else if (type === 'lineage') {
      const rows = await getAll<{ id: number | string; navn: string | null }>(() =>
        supabase.from('lineage').select('id::text,navn').in('id', dbIder(ids)).order('id'));
      rows.forEach((r) => out.set(subjectKey(type, r.id), r.navn ?? fallbackSubjectName(type, r.id)));
    } else if (type === 'place') {
      const rows = await getAll<{ id: number | string; navn: string | null }>(() =>
        supabase.from('place').select('id::text,navn').in('id', dbIder(ids)).order('id'));
      rows.forEach((r) => out.set(subjectKey(type, r.id), r.navn ?? fallbackSubjectName(type, r.id)));
    } else if (type === 'family') {
      // R37B-3: en familie (union) har intet navn; etiketten er læsbar uden ekstra opslag. Partnernes navne ville
      // kræve family_member + person og levende-hensyn for et billede, der endnu ikke findes i prod (0 rækker 26/11).
      ids.forEach((id) => out.set(subjectKey(type, id), `Familie #${id}`));
    } else if (type === 'slaegt') {
      ids.forEach((id) => out.set(subjectKey(type, id), 'Slægten (generelt)'));
    }
  }));
  return out;
}

export async function fetchMediaAnvendelse(mediaId: string): Promise<MediaAnvendelse> {
  const id = parseDatabaseId(mediaId);
  if (id == null) return { afbildet: [], mentions: [] };
  const specs = mediaAnvendelseQuerySpecs();
  const [personRelationer, objektRelationer, mentions] = await Promise.all([
    getAll<RawMediaPersonAnvendelse>(() =>
      supabase.from(specs.personRelationer.table).select(specs.personRelationer.select)
        .eq('subjekt_type', 'person').eq('objekt_type', 'media').eq('objekt_id', dbId(id)).eq('rolle', 'afbildet').order('id')),
    getAll<RawMediaObjektAnvendelse>(() =>
      supabase.from(specs.objektRelationer.table).select(specs.objektRelationer.select)
        .eq('subjekt_type', 'media').eq('subjekt_id', dbId(id)).eq('rolle', 'afbildet').order('id')),
    getAll<RawMediaMention>(() =>
      supabase.from(specs.mentions.table).select(specs.mentions.select)
        .eq('maal_type', 'media').eq('maal_id', dbId(id)).order('kilde_type').order('kilde_id')),
  ]);
  const narrativIds = [...new Set(mentions.filter((m) => m.kilde_type === 'narrative').map((m) => m.kilde_id))];
  const narrativer = narrativIds.length
    ? await getAll<RawNarrativeSubject>(() =>
      supabase.from(specs.narrativer.table).select(specs.narrativer.select).in('id', dbIder(narrativIds)).order('id'))
    : [];
  const navneBySubjekt = await fetchMediaSubjectNames([
    ...personRelationer.map((r) => ({ type: 'person', id: r.subjekt_id })),
    ...objektRelationer.map((r) => ({ type: r.objekt_type, id: r.objekt_id })),
    ...narrativer.map((n) => ({ type: n.subjekt_type, id: n.subjekt_id })),
  ]);
  return mapMediaAnvendelse({ personRelationer, objektRelationer, mentions, narrativer, navneBySubjekt });
}

export type UdrensPreview = {
  uploadStatus: string;
  kanUdrenses: boolean;
  blokeringer: string[];
  antalTilknytninger: number;
  antalMentions: number;
  antalFakta: number;
  antalStories: number;
  antalNarrativer: number;
  antalNoter: number;
  antalForslag: number;
  tilknytninger: { relationId: string; retning: 'ud' | 'ind'; modpartType: string; modpartId: string }[];
  mentions: { kildeType: string; kildeId: string }[];
  fakta: string[];
  stories: string[];
  narrativer: string[];
  noter: string[];
  forslag: string[];
  stier: { bucket: string; sti: string; kilde: string }[];
};

export function mapUdrensPreview(raw: unknown): UdrensPreview {
  const r = (raw ?? {}) as Record<string, unknown>;
  const arr = (value: unknown): unknown[] => (Array.isArray(value) ? value : []);
  const ids = (value: unknown): string[] => arr(value).map(String);
  return {
    uploadStatus: String(r.upload_status ?? ''),
    kanUdrenses: r.kan_udrenses === true,
    blokeringer: arr(r.blokeringer).map(String),
    antalTilknytninger: Number(r.antal_tilknytninger ?? 0),
    antalMentions: Number(r.antal_mentions ?? 0),
    antalFakta: Number(r.antal_fakta ?? 0),
    antalStories: Number(r.antal_stories ?? 0),
    antalNarrativer: Number(r.antal_narrativer ?? 0),
    antalNoter: Number(r.antal_noter ?? 0),
    antalForslag: Number(r.antal_forslag ?? 0),
    tilknytninger: arr(r.tilknytninger).map((tilknytning) => {
      const x = tilknytning as Record<string, unknown>;
      return {
        relationId: String(x.relation_id),
        retning: x.retning === 'ud' ? 'ud' as const : 'ind' as const,
        modpartType: String(x.modpart_type),
        modpartId: String(x.modpart_id),
      };
    }),
    mentions: arr(r.mentions).map((mention) => {
      const x = mention as Record<string, unknown>;
      return { kildeType: String(x.kilde_type), kildeId: String(x.kilde_id) };
    }),
    fakta: ids(r.fakta),
    stories: ids(r.stories),
    narrativer: ids(r.narrativer),
    noter: ids(r.noter),
    forslag: ids(r.forslag),
    stier: arr(r.stier).map((sti) => {
      const x = sti as Record<string, unknown>;
      return { bucket: String(x.bucket), sti: String(x.sti), kilde: String(x.kilde ?? 'media') };
    }),
  };
}

export async function fetchUdrensPreview(mediaId: string): Promise<UdrensPreview> {
  const id = parseDatabaseId(mediaId);
  if (id == null) throw new Error('Ugyldigt media-id');
  const { data, error } = await supabase.rpc('red_udrens_media_preview', { p_media_id: id });
  if (error) throw new Error(error.message);
  return mapUdrensPreview(data);
}

// ---- Tværudgave-matching: MatchFrame-input fra DB (Problem 3 §11) ----
// Tynde supabase-fetches; de rene mappere bor i
// @daa/core (samme delt-logik-split som matcher-kernen). Re-eksportér RedMatchPerson for forbrugere.
export type { RedMatchPerson };

/** Hent MatchFrame-input for hele redaktions-datasættet (tynd; @daa/core-mappere gør arbejdet).
 *  Ét batchet RPC-kald (`red_match_personer`, Fase 4.1) i stedet for 5 parallelle pagineret-i-1000
 *  `getAll()`-læsninger — undgik den akkumulerede net-roundtrip-latens ved 1758+ personer. */
export async function fetchMatchPersoner(): Promise<RedMatchPerson[]> {
  const [{ data, error }, lineages, livsdatoer] = await Promise.all([
    supabase.rpc('red_match_personer'),
    fetchLineages(),
    // Bogens datotekst med forbehold (#476); RPC'en har kun date_min/date_max.
    getAll<MatchLivsdatoRow>(() => supabase.from('person').select('id,visning_foedt,visning_doed').order('id')),
  ]);
  if (error) throw new Error(error.message);
  if (data == null) throw new Error('red_match_personer returnerede intet datasæt');
  const { persons, facts, concs, assertions, extIds } = data as {
    persons: MatchPersonRow[];
    facts: MatchFactRow[];
    concs: MatchConcRow[];
    assertions: MatchAssertRow[];
    extIds: MatchExtIdRow[];
  };
  return buildMatchPersoner(persons, facts, concs, assertions, extIds, lineages, livsdatoer);
}

export type MatchRelationPar = { relationId: string; aId: string; bId: string };
type RawMatchRelation = { id: number; subjekt_id: number; objekt_id: number };

export function parseMatchRelationPar(rows: RawMatchRelation[]): MatchRelationPar[] {
  return rows.map((row) => ({
    relationId: String(row.id),
    aId: String(row.subjekt_id),
    bId: String(row.objekt_id),
  }));
}

/** Hent eksisterende ikke_samme_som-afvisninger (person→person). */
export async function fetchIkkeSammeSomPar(): Promise<MatchRelationPar[]> {
  const rows = await getAll<RawMatchRelation>(() =>
    supabase.from('relation').select('id,subjekt_id,objekt_id')
      .eq('rolle', 'ikke_samme_som').eq('subjekt_type', 'person').eq('objekt_type', 'person').order('id'));
  return parseMatchRelationPar(rows);
}

/** Hent alle samme_som-links (person→person) — til arbejdslistens "afklaret"-markering. */
export async function fetchSammeSomPar(): Promise<MatchRelationPar[]> {
  const rows = await getAll<RawMatchRelation>(() =>
    supabase.from('relation').select('id,subjekt_id,objekt_id')
      .eq('rolle', 'samme_som').eq('subjekt_type', 'person').eq('objekt_type', 'person').order('id'));
  return parseMatchRelationPar(rows);
}

export type MatchAuditPost = MatchRelationPar & {
  beslutning: 'samme_som' | 'ikke_samme_som';
  actorNavn: string | null;
  actorRolle: string | null;
  createdAt: string | null;
  operation: string | null;
};
type RawMatchAudit = {
  subjekt_id: number;
  actor_navn: string | null;
  actor_rolle: string | null;
  created_at: string;
  operation: string | null;
  summary?: string | null;
};

/** Hent oprettelsesaudit for alle aktive matchbeslutninger via den rolle-gatede historik-RPC. */
export async function fetchMatchAudit(
  sammeSom: MatchRelationPar[],
  ikkeSammeSom: MatchRelationPar[],
): Promise<MatchAuditPost[]> {
  const beslutninger = [
    ...sammeSom.map((link) => ({
      ...link,
      beslutning: 'samme_som' as const,
      auditPersonId: link.bId,
      operation: 'red_samme_som',
      summary: `Markerede person ${link.aId} som samme som ${link.bId}`,
    })),
    ...ikkeSammeSom.map((link) => ({
      ...link,
      beslutning: 'ikke_samme_som' as const,
      auditPersonId: link.aId,
      operation: 'red_ikke_samme_som',
      summary: `Markerede person ${link.aId} og ${link.bId} som forskellige`,
    })),
  ];
  if (beslutninger.length === 0) return [];

  try {
    const pIds = [...new Set(beslutninger.map(({ auditPersonId }) => Number(auditPersonId)))];
    const { data, error } = await supabase.rpc('hist_for_subjekter', {
      p_type: 'person',
      p_ids: pIds,
    });
    if (error) throw new Error(error.message);

    const auditByPersonId = new Map<number, RawMatchAudit[]>();
    for (const row of (data ?? []) as RawMatchAudit[]) {
      const rows = auditByPersonId.get(row.subjekt_id) ?? [];
      rows.push(row);
      auditByPersonId.set(row.subjekt_id, rows);
    }

    return beslutninger.map(({ auditPersonId, summary, ...beslutning }) => {
      const change = auditByPersonId.get(Number(auditPersonId))
        ?.find((row) => row.operation === beslutning.operation && row.summary?.includes(summary));
      return {
        relationId: beslutning.relationId,
        aId: beslutning.aId,
        bId: beslutning.bId,
        beslutning: beslutning.beslutning,
        actorNavn: change?.actor_navn ?? null,
        actorRolle: change?.actor_rolle ?? null,
        createdAt: change?.created_at ?? null,
        operation: change?.operation ?? null,
      };
    });
  } catch {
    return beslutninger.map(({ auditPersonId: _auditPersonId, summary: _summary, ...beslutning }) => ({
        relationId: beslutning.relationId,
        aId: beslutning.aId,
        bId: beslutning.bId,
        beslutning: beslutning.beslutning,
        actorNavn: null,
        actorRolle: null,
        createdAt: null,
        operation: null,
      }));
  }
}

/** Hent hele familie-grafen (union + forælder→barn) til den rådgivende samme_som-fold-preview
 *  (§7.18) — bruges sammen med fetchMatchPersoner til at bygge et Db der kan køres gennem
 *  collapseSameAs/previewSammeSom i redaktionen. Bevidst UDEN far-før-mor-ordinal-sortering
 *  (buildFamilyGraph, kommentar deri) — rækkefølgen er uden betydning for karantæne-tjek. */
export async function fetchFamilyGraph(): Promise<{ unions: Union[]; parentChild: ParentChild[] }> {
  const members = await getAll<RawFamilyMember>(() =>
    supabase.from('family_member').select('family_id,person_id,rolle').order('family_id').order('person_id').order('rolle'));
  return buildFamilyGraph(members);
}
