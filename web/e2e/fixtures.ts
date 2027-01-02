import type { HistorikSaet } from '../../packages/core/src/fortrydelse';
import type { Page, Route } from '@playwright/test';
import { kredsSvar, personRaekke as kredsPerson, raekker, type Raekker } from '../src/test/kredsSvar';
import { slaegtSvar } from '@daa/core/test/slaegtSvar';

// Minimal, selvstændig testdatasæt til e2e-røgtesten (task 11). Stort nok til at
// buildFeedOrder producerer et rigt sæt kort (portrætter, citater, gods, forbundet, våben)
// uden at afhænge af en levende database. Feltnavne matcher PRÆCIS det web/src/data/model.ts,
// public.ts og feedAux.ts selecter — se de respektive filer for den autoritative kilde.
const LONG_BIO_1 =
  'Han blev født på slægtens gamle gods og voksede op midt i egnens landbrug og skovbrug. Senere i livet virkede han som embedsmand ved hoffet og deltog i flere af tidens vigtige forhandlinger.';
const LONG_BIO_2 =
  'Hun overtog godset efter sin fars død og drev det gennem en urolig periode med krig og misvækst. Hendes indsats for slægtens økonomi huskes stadig i egnens lokalhistorie.';

export const PERSONS = Array.from({ length: 8 }, (_, i) => ({
  id: i + 1,
  visning_navn: `Person ${i + 1}`,
  visning_fuldt_navn: `Person ${i + 1} af Testslægten`,
  visning_foedt: String(1700 + i * 10),
  visning_doed: String(1760 + i * 10),
  visning_titel: i % 3 === 0 ? 'greve' : '',
  koen: i % 2 === 0 ? 'mand' : 'kvinde',
  privat: false,
}));

export const FAMILY_MEMBERS = [
  { family_id: 1, person_id: 1, rolle: 'partner', ordinal: 1, konfidens: 'sikker' },
  { family_id: 1, person_id: 2, rolle: 'partner', ordinal: 1, konfidens: 'sikker' },
];

export const SOURCES = [
  { id: 1, slags: 'DAA-udgave', titel: 'Danmarks Adels Aarbog', udgave: 'DAA 2012-14', aar: 2012, ekstern: null },
];

export const NARRATIVES = PERSONS.map((p, i) => ({
  id: i + 1,
  subjekt_id: p.id,
  subjekt_type: 'person',
  tekst: i % 2 === 0 ? LONG_BIO_1 : LONG_BIO_2,
  privat: false,
  source_id: 1,
}));

// Bogens koordinater (public_person_source_coordinates[_samlet]) for alle personer: »Linje I, nr. <id>«.
export const COORDINATE_ROWS = PERSONS.map((p) => ({
  person_id: p.id, source_id: 1, legacy_line_code: 'I', printed_number: p.id, printed_number_label: String(p.id),
  generation_local: null, generation_global: null, kuld_label: null, provenance_kind: 'placement',
}));

export const ESTATES = [
  { id: 1, navn: 'Christianssæde', slags: 'Grevskab', sted_id: null },
  { id: 2, navn: 'Bukkehave', slags: 'Gods', sted_id: null },
];

export const ARMS = [
  { id: 1, blasonering: 'Delt skjold, øverst tre stjerner, nederst en løve', note: '' },
];

// PostgREST-tabelnavn → fixture-rækker. Alle andre tabeller (fx lineage, person_external_id,
// relation, conclusion, fact, media, media_variant) besvares tolerant med en tom liste — hele
// vejen igennem den rigtige kode er disse enten .catch()-hærdede eller degraderer gracefully
// til en tom liste/tomt map, matcher den etablerede "aldrig et brud på siden"-invariant.
// Uden standardslægten er slægtslisten en fejl (useSlaegter.ts), så den er altid med.
export const SLAEGT = { id: 1, slug: 'reventlow', navn: 'Reventlow', sorteringsnavn: null, status: 'active' };

export const TABLE_FIXTURES: Record<string, unknown[]> = {
  slaegt: [SLAEGT],
  person: PERSONS,
  family_member: FAMILY_MEMBERS,
  narrative: NARRATIVES,
  source: SOURCES,
  estate: ESTATES,
  coat_of_arms: ARMS,
};

type SammeSom = { id: number; subjekt_id: number; objekt_id: number };
/** Svaret på de to kald, der henter hele slægten (#622 trin 4), regnet ud af prøvens egne rækker; resten er tabellernes standard. undefined: et andet kald. */
export function slaegtRpc(sti: string, { sammeSom = [], ...egne }: Record<string, object[]> & { sammeSom?: SammeSom[] } = {}): unknown {
  if (!sti.startsWith('rpc/public_slaegt_')) return undefined;
  const mellemPersoner = { subjekt_type: 'person', objekt_type: 'person', rolle: 'samme_som' };
  return slaegtSvar({
    ...TABLE_FIXTURES as Record<string, object[]>, relation: sammeSom.map((r) => ({ ...r, ...mellemPersoner })),
    conclusion: sammeSom.map((r) => ({ target_type: 'relation', target_id: r.id, status: 'afklaret' })), ...egne,
  })[sti.slice(4) as keyof ReturnType<typeof slaegtSvar>];
}
for (const sti of ['rpc/public_slaegt_personer', 'rpc/public_slaegt_familier']) TABLE_FIXTURES[sti] = slaegtRpc(sti) as unknown[];
TABLE_FIXTURES['rpc/public_personvaaben'] = { baerere: [], arvinger: [] } as unknown as unknown[];

// Personsidens kald (#622 trin 4). `data` er de rækker, prøven selv svarer med på tabellerne; resten er tabellernes standard.
type KredsData = { person?: { id: number }[]; family_member?: unknown[]; source?: unknown[]; koordinater?: unknown[]; sammeSom?: { subjekt_id: number; objekt_id: number }[] };
/** Svaret på `rpc/public_person_kreds`: null for en person, der ikke findes. */
export const personKreds = (route: Route, data: KredsData = {}) => kredsSvar(raekker({
  personer: (data.person ?? PERSONS).map(kredsPerson),
  familiemedlemmer: (data.family_member ?? FAMILY_MEMBERS) as Raekker['familiemedlemmer'],
  kilder: (data.source ?? SOURCES) as Raekker['kilder'],
  koordinater: (data.koordinater ?? []) as Raekker['koordinater'],
  samme_som: (data.sammeSom ?? []).map((r) => ({ alias: r.subjekt_id, canonical: r.objekt_id })),
}), (route.request().postDataJSON() as { p_person_id: string }).p_person_id);
/** Stedfakta: hele slægtens kort henter dem alle, personsiden kun personens egne og hendes ægteskabers. */
export function stedfakta<T extends { subjekt_type: string; subjekt_id: number }>(url: URL, fakta: T[]): T[] {
  const art = url.searchParams.get('subjekt_type'), ider = url.searchParams.get('subjekt_id');
  return fakta.filter((f) => (!art || art === `eq.${f.subjekt_type}`) && (!ider || ider.slice(4, -1).split(',').includes(String(f.subjekt_id))));
}

// ---------------------------------------------------------------------------------------------------------------------
// Redaktionen (#552, etape 1): opdigtet redaktørsession og opdigtede læsninger til personeditoren.
// Alt her er opdigtet: negative id'er (findes aldrig i en rigtig base) og »Eksempel«-navne. Sessionen findes kun i
// testkoden og i browserens hukommelse; den kan ikke bruges mod noget, og ingen .env læses eller oprettes.
// Mocken (mockRedaktion) er skrevet, så en prøve kan BEVISE, at der ikke blev skrevet: et skrivekald (en red_*-rpc, POST/
// PATCH/DELETE mod en tabel, eller en skrivning til storage) registreres i `skrivekald` og afvises med 500, og enhver
// læsning, mocken ikke kender, registreres i `ukendte` og afvises også. En prøve, der afslutter med to tomme lister, har
// altså set alle sine kald og ingen skrivning.
// En prøve kan tillade udvalgte skrivninger (`mock.tillad`). Svarene på historikkens læsefunktioner regnes ud af
// forespørgslen: et sæt findes kun på den handlingsnøgle (`x-daa-handling`), mocken selv har set på skrivekaldet.
// ---------------------------------------------------------------------------------------------------------------------

export const REDAKTOER = { epost: 'eksempel-redaktoer@e2e.invalid', adgangskode: 'eksempel-adgangskode', uid: 'e2e-redaktoer-uid' };

const personRaekke = (id: number, navn: string, foedt: string, doed: string) => ({
  id, visning_navn: navn, visning_fuldt_navn: navn, visning_efternavn: null, visning_foedt: foedt, visning_doed: doed,
  visning_floruit: null, visning_titel: '', koen: 'mand', privat: false, levende: false,
});
export const RED_PERSONER = [
  personRaekke(-1, 'Eksempel Hansen', '1700', '1760'),
  personRaekke(-2, 'Eksempel Jensen', '1702', '1765'),
  personRaekke(-3, 'Eksempel Madsen', '1705', '1770'),
  // Positive, opdigtede id'er fra 900001: skriveren afviser negative id'er, så kun her rammer en handling sin rigtige RPC.
  personRaekke(900001, 'Eksempel Nielsen', '1710', '1780'),
];
export const RED_KILDE = { id: -1, slags: 'DAA-udgave', titel: 'Eksempel-aarbogen', udgave: 'DAA Eksempel 1900', aar: 1900, ekstern: null };

// Person -1: dødsfaktum med to oplysninger (bogens og redaktørens egen), to embeder (bogens og redaktørens eget med en
// foranderlig påstand) og ét billede. Det, en prøve kan slette, har positive id'er: skriveren afviser negative.
const FAKTA = [
  { id: 90011, faktatype: 'død', subjekt_type: 'person', subjekt_id: -1, sted_id: 9101, place: { navn: 'Eksempel-kirken' } },
  { id: 900011, faktatype: 'død', subjekt_type: 'person', subjekt_id: 900001, sted_id: null, place: null },
];
const PAASTANDE = [
  { id: -111, target_type: 'fact', target_id: 90011, vaerdi_tekst: null, date_min: '1760-01-01', date_max: '1760-12-31', date_qualifier: null, date_raw: '1760', uforanderlig: true },
  { id: 900102, target_type: 'fact', target_id: 90011, vaerdi_tekst: null, date_min: '1761-01-01', date_max: '1761-12-31', date_qualifier: null, date_raw: '1761', uforanderlig: false },
  { id: -211, target_type: 'relation', target_id: -21, vaerdi_tekst: null, date_min: null, date_max: null, date_qualifier: null, date_raw: null, uforanderlig: true },
  { id: -221, target_type: 'relation', target_id: 900024, vaerdi_tekst: null, date_min: null, date_max: null, date_qualifier: null, date_raw: null, uforanderlig: false },
  // Person 900001: bogens og redaktørens egen dødsoplysning, bogens ejerforhold og redaktionens eget ejerforhold.
  { id: 900111, target_type: 'fact', target_id: 900011, vaerdi_tekst: null, date_min: '1779-01-01', date_max: '1779-12-31', date_qualifier: null, date_raw: '1779', uforanderlig: true },
  { id: 900112, target_type: 'fact', target_id: 900011, vaerdi_tekst: null, date_min: '1780-01-01', date_max: '1780-12-31', date_qualifier: null, date_raw: '1780', uforanderlig: false },
  { id: 900211, target_type: 'relation', target_id: 900021, vaerdi_tekst: null, date_min: null, date_max: null, date_qualifier: null, date_raw: null, uforanderlig: true },
  { id: 900221, target_type: 'relation', target_id: 900022, vaerdi_tekst: null, date_min: null, date_max: null, date_qualifier: null, date_raw: null, uforanderlig: true },
];
const KONKLUSIONER = [
  { target_type: 'fact', target_id: 90011, valgt_assertion_id: -111, status: 'afklaret' },
  { target_type: 'fact', target_id: 900011, valgt_assertion_id: 900112, status: 'afklaret' },
];
const CITATIONER = [
  { assertion_id: -111, source_id: -1, side: '12', side_trykt: '12', citat_tekst: null, citat_dato: null, kvalitet: 'primær', source: { titel: RED_KILDE.titel, udgave: RED_KILDE.udgave, slags: RED_KILDE.slags } },
  { assertion_id: 900211, source_id: -1, side: '34', side_trykt: '34', citat_tekst: null, citat_dato: null, kvalitet: 'primær', source: { titel: RED_KILDE.titel, udgave: RED_KILDE.udgave, slags: RED_KILDE.slags } },
];
const RELATIONER = [
  { id: -21, subjekt_type: 'person', subjekt_id: -1, objekt_type: 'organisation', objekt_id: -31, rolle: 'embede', periode_raw: '1740-1750', kvalifikator: null },
  { id: 900024, subjekt_type: 'person', subjekt_id: -1, objekt_type: 'organisation', objekt_id: -32, rolle: 'embede', periode_raw: '1751-1755', kvalifikator: null },
  { id: 900043, subjekt_type: 'person', subjekt_id: -1, objekt_type: 'media', objekt_id: -51, rolle: 'afbildet', periode_raw: null, kvalifikator: { primaer: true } },
  { id: 900021, subjekt_type: 'person', subjekt_id: 900001, objekt_type: 'estate', objekt_id: 900031, rolle: 'ejer', periode_raw: '1740-1750', kvalifikator: null },
  { id: 900022, subjekt_type: 'person', subjekt_id: 900001, objekt_type: 'estate', objekt_id: 900032, rolle: 'ejer', periode_raw: '1751-1760', kvalifikator: null },
  { id: 900041, subjekt_type: 'person', subjekt_id: 900001, objekt_type: 'media', objekt_id: 900051, rolle: 'afbildet', periode_raw: null, kvalifikator: { primaer: true } },
];
const MEDIER = [{
  id: -51, slags: 'portræt', titel: 'Eksempelportræt', kunstner: null, datering: null, storage_path: 'eksempel/-51.png',
  upload_status: 'klar', maa_publiceres: true, rettigheder_status: 'ukendt', mime_type: 'image/png', byte_size: 70, bredde: 1, hoejde: 1,
  created_at: '2020-01-01T00:00:00Z',
}];
MEDIER.push({ ...MEDIER[0], id: 900051, titel: 'Eksempelmaleri', storage_path: 'eksempel/900051.png' });

// Stederne: ét ubrugt (kan slettes) og ét med et punkt (kan flyttes). Kortlisten hentes som en kopi pr. prøve, så en
// prøve kan spille »en anden redaktør har flyttet punktet«.
type RedSted = {
  id: number; navn: string; type: string | null; parent_id: number | null; lat: number | null; lon: number | null; koord_kilde: string | null;
  koord_sikkerhed: string | null; wikidata_qid: string | null; fakta: number; godser: number; godssted_for: number[]; laast_7b: boolean;
};
export const redSteder = (): RedSted[] => [
  { id: 900061, navn: 'Eksempel-lunden', type: null, parent_id: null, lat: null, lon: null, koord_kilde: null, koord_sikkerhed: null, wikidata_qid: null, fakta: 0, godser: 0, godssted_for: [], laast_7b: false },
  { id: 900062, navn: 'Eksempelby', type: null, parent_id: null, lat: 55.1, lon: 10.2, koord_kilde: 'redaktoer', koord_sikkerhed: 'sikker', wikidata_qid: null, fakta: 1, godser: 0, godssted_for: [], laast_7b: false },
];

// Kendte tabeller; alle andre læsninger er »ukendte« og afvises. En tom liste er et bevidst svar: »findes ikke for personen«.
export const RED_TABELLER: Record<string, Record<string, unknown>[]> = {
  person: RED_PERSONER, source: [RED_KILDE], estate: [{ id: 900031, navn: 'Eksempelgård' }, { id: 900032, navn: 'Eksempelholm' }], family_member: [], family: [], lineage: [], lineage_scheme: [],
  slaegt: [{ id: 1, slug: 'reventlow', navn: 'Reventlow', sorteringsnavn: 'Reventlow', status: 'active' }],
  lineage_scheme_entry: [], lineage_scheme_entry_lineage: [], person_external_id: [], profiles: [{ id: REDAKTOER.uid, rolle: 'redaktion' }],
  fact: FAKTA, assertion: PAASTANDE, conclusion: KONKLUSIONER, citation: CITATIONER, relation: RELATIONER, media: MEDIER,
  media_variant: [], fact_steddetalje: [], haendelse: [], story: [], narrative: [], text_mention: [], organisation: [
    { id: -31, navn: 'Eksempel-kancelliet' }, { id: -32, navn: 'Eksempel-rådet' },
  ],
  red_foraeldre_konflikt: [], vocab: [], place: redSteder().map(({ id, navn, type, parent_id, lat, lon, wikidata_qid }) => ({ id, navn, type, parent_id, lat, lon, wikidata_qid })),
};

// ---- Den samlede personside (etape 2) ----
// Én opdigtet person i to udgaver (900101 er den nyeste, 900102 den ældre). Lægges kun i en prøves egne tabeller med
// `tilfoejSamletPerson(mock)`, så de øvrige prøver læser det samme som før. Læserens fakta (public_person_facts) regnes ud af
// de samme rækker som redaktionens evidens, så de to aldrig kan modsige hinanden.
export const SAMLET = { ny: 900101, gammel: 900102, doedFakta: 900120, doedPaastand: 900420, kildeNy: 900081, kildeGammel: 900082 };
const KIRKEN = { navn: 'Eksempelby Kirke', type: 'kirke', parent_id: null };
const SAMLET_FAKTA: { id: number; person: number; faktatype: string; tekst: string | null; dato: string | null; sted?: true }[] = [
  { id: 900110, person: SAMLET.ny, faktatype: 'navn', tekst: 'Eksempel Holger', dato: null },
  { id: 900111, person: SAMLET.ny, faktatype: 'fødsel', tekst: null, dato: '1710', sted: true },
  { id: SAMLET.doedFakta, person: SAMLET.ny, faktatype: 'død', tekst: null, dato: '1780' },
  { id: 900113, person: SAMLET.ny, faktatype: 'titel', tekst: 'eksempelamtmand', dato: null },
  { id: 900114, person: SAMLET.gammel, faktatype: 'navn', tekst: 'Eksempel Holger', dato: null },
  { id: 900115, person: SAMLET.gammel, faktatype: 'fødsel', tekst: null, dato: '1711', sted: true },
  { id: 900116, person: SAMLET.gammel, faktatype: 'begravelse', tekst: 'Eksempelby Kirke', dato: null },
];
const kildeFor = (person: number) => (person === SAMLET.ny ? SAMLET.kildeNy : SAMLET.kildeGammel);
const samletKilde = (id: number, udgave: string, aar: number) => ({ id, slags: 'DAA-udgave', titel: 'Eksempel-aarbogen', udgave, aar, ekstern: null });

/** Lægger den samlede sides person i prøvens egne tabeller. Kaldes før siden åbnes. */
export function tilfoejSamletPerson(mock: RedMock): void {
  const kilder = [samletKilde(SAMLET.kildeNy, 'DAA Eksempel 1950', 1950), samletKilde(SAMLET.kildeGammel, 'DAA Eksempel 1920', 1920)];
  const til = (tabel: string, raekker: Raekke[]) => { mock.tabeller[tabel] = [...(mock.tabeller[tabel] ?? []), ...raekker]; };
  til('source', kilder);
  til('person', [personRaekke(SAMLET.ny, 'Eksempel Holger', '1710', '1780'), personRaekke(SAMLET.gammel, 'Eksempel Holger', '1711', '')]
    .map((p) => ({ ...p, visning_doed: p.visning_doed || null, staged: false })));
  til('place', [{ id: 900063, ...KIRKEN, lat: null, lon: null, wikidata_qid: null }]);
  til('fact', SAMLET_FAKTA.map((f) => ({ id: f.id, faktatype: f.faktatype, subjekt_type: 'person', subjekt_id: f.person, sted_id: f.sted ? 900063 : null, place: f.sted ? KIRKEN : null })));
  til('assertion', SAMLET_FAKTA.map((f) => ({ id: f.id + 300, target_type: 'fact', target_id: f.id, vaerdi_tekst: f.tekst, date_raw: f.dato,
    date_min: f.dato && `${f.dato}-01-01`, date_max: f.dato && `${f.dato}-12-31`, date_qualifier: null, uforanderlig: true })));
  til('conclusion', [...SAMLET_FAKTA.map((f) => ({ target_type: 'fact', target_id: f.id, valgt_assertion_id: f.id + 300, status: 'afklaret' })),
    { target_type: 'relation', target_id: 900150, valgt_assertion_id: 900250, status: 'afklaret' }]);
  til('citation', SAMLET_FAKTA.map((f) => {
    const k = kilder.find((x) => x.id === kildeFor(f.person))!;
    return { assertion_id: f.id + 300, source_id: k.id, side: '12', side_trykt: '12', citat_tekst: null, citat_dato: null, kvalitet: 'primær', source: { titel: k.titel, udgave: k.udgave, slags: k.slags } };
  }));
  til('relation', [{ id: 900150, subjekt_type: 'person', subjekt_id: SAMLET.gammel, objekt_type: 'person', objekt_id: SAMLET.ny, rolle: 'samme_som', periode_raw: null, kvalifikator: null }]);
  mock.koordinater = [SAMLET.ny, SAMLET.gammel].map((id) => ({
    person_id: id, source_id: kildeFor(id), legacy_line_code: 'I', printed_number: 7, printed_number_label: '7',
    generation_local: null, generation_global: null, kuld_label: null, provenance_kind: 'placement',
  }));
  mock.biografier = [SAMLET.ny, SAMLET.gammel].map((id) => {
    const k = kilder.find((x) => x.id === kildeFor(id))!;
    return { person_id: id, source_id: k.id, source_year: k.aar, record_order: 1, source_record_ref: `eksempel-${id}`, source_label: k.udgave, record_label: 'nr. 7',
      citation_label: `${k.udgave}, s. 12`, provenance_kind: 'source_record',
      narrative_text: `Eksempel Holger, * ${id === SAMLET.ny ? '1710' : '1711'} i Eksempelby, ${id === SAMLET.ny ? '† 1780, eksempelamtmand' : 'begr. i Eksempelby Kirke'}. Opdigtet tekst fra ${k.udgave}. ${LONG_BIO_1}` };
  });
}

// Som databasens public_person_facts: én række pr. påstand og kildehenvisning, læst af prøvens egne tabeller.
function offentligeFakta(t: RedMock['tabeller'], personer: number[]): Raekke[] {
  return t.fact.filter((f) => f.subjekt_type === 'person' && personer.includes(Number(f.subjekt_id))).flatMap((f) => {
    const k = t.conclusion.find((c) => c.target_type === 'fact' && c.target_id === f.id);
    return t.assertion.filter((a) => a.target_type === 'fact' && a.target_id === f.id).flatMap((a) => {
      const citationer = t.citation.filter((c) => c.assertion_id === a.id);
      return (citationer.length ? citationer : [null]).map((c) => {
        const kilde = c?.source as { udgave: string | null; titel: string | null } | null | undefined;
        const label = kilde?.udgave ?? kilde?.titel ?? null;
        return {
          person_id: f.subjekt_id, fact_id: f.id, faktatype: f.faktatype, conclusion_status: k?.status ?? 'omstridt', assertion_id: a.id,
          chosen: k?.valgt_assertion_id === a.id, vaerdi_tekst: a.vaerdi_tekst, date_raw: a.date_raw, date_min: a.date_min, date_max: a.date_max,
          date_qualifier: a.date_qualifier, date_certainty: null, source_id: c?.source_id ?? null, source_label: label, side: c?.side ?? null,
          record_ref: null, record_label: null, citation_label: label && `${label}, s. ${c!.side_trykt}`, udgavens_ord: a.uforanderlig !== false || c?.kvalitet === 'primær',
        };
      });
    });
  });
}

// Et PNG på 1 × 1 punkt: billedet, signerede adresser peger på.
const PNG_1X1 = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYGD4DwABBAEAwS2OUAAAAABJRU5ErkJggg==', 'base64');

// Parametre, der ikke indskrænker rækkerne (kolonnevalg, rækkefølge, sidestørrelse; rækkerne er få nok til én side).
const UBEROERTE_PARAMETRE = new Set(['select', 'order', 'limit', 'offset']);
type Raekke = Record<string, unknown>;
const uden = (params: URLSearchParams, noegle: string | null) => new URLSearchParams([...params].filter(([k]) => k !== noegle));
// Ét led af et filter: eq, neq, in, is eller not foran ét af dem. null = et led, mocken ikke forstår.
function led(noegle: string, op: string, arg: string): ((r: Raekke) => boolean) | null {
  if (op === 'eq') return (r) => String(r[noegle]) === arg;
  if (op === 'neq') return (r) => String(r[noegle]) !== arg;
  if (op === 'in') { const m = new Set(arg.replace(/^\(|\)$/g, '').split(',').map((x) => x.replace(/^"|"$/g, ''))); return (r) => m.has(String(r[noegle])); }
  if (op === 'not') { const [o = '', ...rest] = arg.split('.'); const f = led(noegle, o, rest.join('.')); return f && ((r) => !f(r)); }
  if (op === 'is') return (r) => (arg === 'null' ? r[noegle] == null : String(r[noegle]) === arg);
  return null;
}
// De PostgREST-filtre, redaktionens læsninger bruger: eq, neq, in, is, not og or=(kol.eq.x,kol.eq.y). Alt andet (and, filtre på
// indlejrede kolonner uden for `indlejret`, andre operatorer) afviser læsningen i stedet for at svare for bredt.
function filtrer(rows: Raekke[], params: URLSearchParams, indlejret: ReadonlySet<string> = new Set()): Raekke[] | null {
  let ud = rows;
  for (const [noegle, vaerdi] of params) {
    if (UBEROERTE_PARAMETRE.has(noegle)) continue;
    if (noegle === 'or') {
      const dele = vaerdi.replace(/^\(|\)$/g, '').split(',').map((d) => { const [k = '', op = '', ...rest] = d.split('.'); return led(k, op, rest.join('.')); });
      if (dele.length === 0 || dele.some((d) => d === null)) return null;
      ud = ud.filter((r) => dele.some((d) => d!(r)));
      continue;
    }
    if (noegle === 'and' || (noegle.includes('.') && !indlejret.has(noegle))) return null;
    const [op = '', ...rest] = vaerdi.split('.');
    const f = led(noegle, op, rest.join('.'));
    if (!f) return null;
    ud = ud.filter(f);
  }
  return ud;
}

/** Et skrivekald, som det nåede frem: `noegler` er hver eneste `x-daa-handling`-header på kaldet. */
export type RedSkrivning = { navn: string; body: Record<string, unknown>; noegler: string[] };
/** Svaret på en tilladt skrivning. `saet` er det ændringssæt, databasen ville have oprettet. */
export type RedSvar = { status?: number; body?: unknown; saet?: HistorikSaet };
export type RedMock = {
  skrivekald: string[]; ukendte: string[]; kald: string[];
  skrivninger: RedSkrivning[];
  /** Tom = enhver skrivning afvises. */
  tillad: Record<string, (body: Record<string, unknown>) => RedSvar>;
  steder: RedSted[];
  navneformer: Record<string, string[]>; // sted-id → navneformer (red_sted_navneformer_alle)
  /** Prøvens egne tabeller (fra start RED_TABELLER). En prøve, der ændrer dem, spiller databasen efter en skrivning; rækker skiftes ud, aldrig rettes. */
  tabeller: Record<string, Raekke[]>;
  koordinater: Raekke[]; biografier: Raekke[];
  /** Kvalitetsarkets rækker (red_person_grid_udsnit). */
  ark: Raekke[];
  /** Relationer, prøvens egne skrivninger har oprettet som redaktionens (tilladEmbeder). */
  egneRelationer: Set<number>;
};

// Som private.relationers_oprindelse (schema.sql): kun uforanderlige påstande tæller. Ingen = 'ingen'; er de alle oprettet af
// red_tilfoej_ejerforhold (i databasen læst af loggen, her listet) = 'redaktion'; ellers 'bog'.
const EGNE_EJERPAASTANDE = new Set([900211]);
const oprindelse = (relationId: number): 'bog' | 'redaktion' | 'ingen' => {
  const faste = PAASTANDE.filter((a) => a.target_type === 'relation' && a.target_id === relationId && a.uforanderlig !== false);
  return faste.length === 0 ? 'ingen' : faste.every((a) => EGNE_EJERPAASTANDE.has(a.id)) ? 'redaktion' : 'bog';
};

/** Mock for hele redaktionen: login, læsninger fra RED_TABELLER, signerede billedadresser. Se afsnittets forklaring. */
export async function mockRedaktion(page: Page): Promise<RedMock> {
  const mock: RedMock = { skrivekald: [], ukendte: [], kald: [], skrivninger: [], tillad: {}, steder: redSteder(), navneformer: {}, tabeller: { ...RED_TABELLER }, koordinater: [], biografier: [], ark: [], egneRelationer: new Set() };
  // De gemte ændringssæt, ældste først, med den handlingsnøgle skrivekaldet bar.
  const gemte: { noegle: string; saet: HistorikSaet }[] = [];
  const nyesteFoerst = (liste: typeof gemte) => liste.map((g) => g.saet).reverse();
  // Læse-rpc'er med et kendt svar. Alt andet, der hedder red_*, er en skrivning (de eneste læsninger er disse).
  const laesSvar: Record<string, (body: Record<string, unknown>) => unknown> = {
    narrative_record_contract_version: () => 2, public_person_source_coordinates_samlet: () => mock.koordinater, hist_for_subjekter: () => [],
    public_personvaaben: () => ({ baerere: [], arvinger: [] }),
    public_slaegt_personer: () => slaegtSvar(mock.tabeller).public_slaegt_personer, public_slaegt_familier: () => slaegtSvar(mock.tabeller).public_slaegt_familier,
    person_offentlig: (b) => mock.tabeller.person.some((p) => p.id === b.pid && p.levende === false && !p.privat && !p.staged),
    public_person_facts: (b) => offentligeFakta(mock.tabeller, (b.p_person_ids as number[]).map(Number)),
    public_person_bio_source_versions_v2: (b) => mock.biografier.filter((r) => (b.p_person_ids as number[]).map(Number).includes(Number(r.person_id))),
    red_person_grid_udsnit: (b) => mock.ark.filter((r) => String(r.person_id) === String(b.p_person_id)),
    red_overview_mentions: () => [], red_person_purge_udbakke: () => [], red_source_persona_queue: () => [], red_person_narrative_records: () => [],
    red_media_interne_felter: () => [
      { id: '-51', original_filnavn: 'eksempelportraet.png', sha256: null },
      { id: '900051', original_filnavn: 'eksempelmaleri.png', sha256: null },
    ],
    red_min_handling: (b) => {
      const egne = gemte.filter((g) => g.noegle === b.p_noegle);
      return { saet: nyesteFoerst(egne), antal: egne.length };
    },
    red_historik: (b) => ({
      saet: nyesteFoerst(gemte.filter((g) => g.saet.poster.some((p) => p.type === b.p_type && p.id === b.p_id))),
      naeste_foer_id: null,
    }),
    red_relation_oprindelse: (b) => (b.p_relation_ids as number[]).flatMap((id) => {
      if (RELATIONER.some((r) => r.id === id)) return [{ relation_id: id, oprindelse: oprindelse(id) }];
      if (!mock.tabeller.relation.some((r) => r.id === id)) return [];
      // Relationer, prøven selv har lagt til: som ovenfor, men læst af prøvens tabeller.
      const bog = mock.tabeller.assertion.some((a) => a.target_type === 'relation' && a.target_id === id && a.uforanderlig !== false);
      return [{ relation_id: id, oprindelse: mock.egneRelationer.has(id) ? 'redaktion' : bog ? 'bog' : 'ingen' }];
    }),
    red_kortredaktoer_liste: () => ({ steder: mock.steder, godser: [] }),
    red_sted_brug: (b) => {
      const sted = mock.steder.find((s) => s.id === b.p_place_id);
      return { sted: { id: b.p_place_id, navn: sted?.navn ?? null, type: null, parent_id: null, parent_navn: null }, fakta: [], godser: [], boern: [], antal: { fakta: 0, godser: 0, boern: 0 }, afkortet: false };
    },
    red_sted_navneformer: () => [],
    red_sted_navneformer_alle: () => mock.navneformer,
    // Som databasen: én række pr. handling (den nyeste ændring først); med p_noegle én række pr. ændring i den handling.
    red_seneste_aendringer: (b) => {
      const valgte = b.p_noegle ? gemte.filter((g) => g.noegle === b.p_noegle) : gemte;
      const raekker = [...valgte].reverse().filter((g, i, alle) => b.p_noegle || alle.findIndex((x) => x.noegle === g.noegle) === i).map((g) => {
        const egne = gemte.filter((x) => x.noegle === g.noegle);
        return { noegle: g.noegle, antal: b.p_noegle ? 1 : egne.length, antal_fortrudt: egne.filter((x) => x.saet.reverteret_af !== null).length, saet: g.saet, andre_poster: [] };
      });
      return { raekker, naeste_foer_id: null };
    },
  };
  const svar = (route: Route, body: unknown, status = 200) => route.fulfill({ status, contentType: 'application/json', body: JSON.stringify(body) });
  const afvis = (route: Route, liste: string[], tekst: string) => { liste.push(tekst); return svar(route, { message: `e2e: ${tekst}` }, 500); };

  // Fang-alt (registreres først, og har derfor lavest prioritet): alt andet, der rammer Supabase-adressen eller en af
  // Supabase' tjenestestier (functions, realtime, graphql …), registreres som ukendt og afvises. De tre ruter herunder
  // tager sig af auth, storage og rest.
  const supabaseVaert = new URL(process.env.VITE_SUPABASE_URL ?? 'https://e2e.invalid').hostname;
  await page.route((url) => url.hostname === supabaseVaert || /^\/(rest|auth|storage|functions|realtime|graphql)\/v1\//.test(url.pathname), async (route) => {
    const req = route.request();
    const sti = new URL(req.url()).pathname;
    mock.kald.push(`${req.method()} ${sti}`);
    return afvis(route, mock.ukendte, `${req.method()} ${sti}`);
  });

  await page.route('**/auth/v1/**', async (route) => {
    const req = route.request();
    const sti = new URL(req.url()).pathname.split('/auth/v1/')[1] ?? '';
    mock.kald.push(`${req.method()} auth/${sti}`);
    if (sti === 'token' && req.method() === 'POST') {
      return svar(route, {
        access_token: 'e2e-opdigtet-adgang', token_type: 'bearer', expires_in: 3600, expires_at: Math.floor(Date.now() / 1000) + 3600,
        refresh_token: 'e2e-opdigtet-fornyelse', user: { id: REDAKTOER.uid, email: REDAKTOER.epost, aud: 'authenticated', role: 'authenticated', app_metadata: {}, user_metadata: {}, created_at: '2020-01-01T00:00:00Z' },
      });
    }
    return afvis(route, mock.ukendte, `ukendt auth-kald ${req.method()} ${sti}`);
  });

  await page.route('**/storage/v1/**', async (route) => {
    const req = route.request();
    const sti = new URL(req.url()).pathname.split('/storage/v1/')[1] ?? '';
    mock.kald.push(`${req.method()} storage/${sti}`);
    // Signering af adresser er en læsning, selvom den er en POST: den opretter intet og ændrer intet.
    if (req.method() === 'POST' && sti === 'object/sign/media') {
      const stier = ((req.postDataJSON() as { paths?: string[] } | null)?.paths ?? []);
      return svar(route, stier.map((p) => ({ error: null, path: p, signedURL: `/object/sign/media/${p}?e2e=1` })));
    }
    if (req.method() === 'GET' && sti.startsWith('object/sign/media/')) return route.fulfill({ status: 200, contentType: 'image/png', body: PNG_1X1 });
    return afvis(route, req.method() === 'GET' ? mock.ukendte : mock.skrivekald, `${req.method()} storage/${sti}`);
  });

  await page.route('**/rest/v1/**', async (route) => {
    const req = route.request();
    const url = new URL(req.url());
    const sti = url.pathname.split('/rest/v1/')[1] ?? '';
    mock.kald.push(`${req.method()} ${sti}`);
    if (sti.startsWith('rpc/')) {
      const navn = sti.slice(4);
      const body = req.postDataJSON?.() as Record<string, unknown> | null;
      if (navn in laesSvar) return svar(route, laesSvar[navn](body ?? {}));
      if (!navn.startsWith('red_')) return afvis(route, mock.ukendte, `rpc ${navn}`);
      // Alt andet, der hedder red_*, skriver: det registreres altid og afvises, medmindre prøven har tilladt det.
      // headersArray, ikke headers(): en header sendt to gange må ikke smelte sammen til én værdi.
      const noegler = (await req.headersArray()).filter((h) => h.name.toLowerCase() === 'x-daa-handling').map((h) => h.value);
      mock.skrivninger.push({ navn, body: body ?? {}, noegler });
      const tekst = `rpc ${navn} ${JSON.stringify(body ?? {})}`;
      const tilladt = mock.tillad[navn];
      if (!tilladt) return afvis(route, mock.skrivekald, tekst);
      mock.skrivekald.push(tekst);
      const s = tilladt(body ?? {});
      if (s.saet && noegler.length === 1) {
        // En fortrydelse markerer det sæt, den ruller tilbage.
        const fortrudt = navn === 'red_fortryd_change_set' ? gemte.find((g) => g.saet.id === body?.p_change_set_id) : undefined;
        if (fortrudt) fortrudt.saet = { ...fortrudt.saet, reverteret_af: s.saet.id };
        gemte.push({ noegle: noegler[0], saet: s.saet });
      }
      // void-funktioner (returns void) svarer 204 uden krop.
      if (s.body === undefined && (s.status ?? 200) === 200) return route.fulfill({ status: 204 });
      return svar(route, s.body, s.status ?? 200);
    }
    if (req.method() !== 'GET' && req.method() !== 'HEAD') return afvis(route, mock.skrivekald, `${req.method()} ${sti}`);
    const raekker = mock.tabeller[sti];
    // Kildeopslaget (#552) indlejrer påstandens citationer, som PostgREST gør; citation.source_id=is.null indskrænker kun dem.
    const medCitationer = sti === 'assertion' && !!url.searchParams.get('select')?.includes('citation(');
    const udenKildeKun = url.searchParams.get('citation.source_id') === 'is.null';
    // Stedernes detaljer hentes med et filter på det faktum, de hører til (fact!inner, #622 trin 4).
    const udvalgt = sti === 'fact_steddetalje' && raekker
      ? filtrer(raekker.flatMap((r) => mock.tabeller.fact.filter((f) => f.id === r.fact_id).map((f) => ({ ...r, 'fact.subjekt_type': f.subjekt_type, 'fact.subjekt_id': f.subjekt_id }))),
        url.searchParams, new Set(['fact.subjekt_type', 'fact.subjekt_id']))
      : raekker ? filtrer(raekker, uden(url.searchParams, medCitationer ? 'citation.source_id' : null)) : null;
    if (!udvalgt) return afvis(route, mock.ukendte, `læsning ${sti}?${url.searchParams.toString()}`);
    return svar(route, medCitationer
      ? udvalgt.map((a) => ({ ...a, citation: mock.tabeller.citation.filter((c) => c.assertion_id === a.id && (!udenKildeKun || c.source_id == null)) }))
      : udvalgt);
  });
  return mock;
}

/** Logger ind på /redaktion/<sti> med den opdigtede redaktør (mockRedaktion skal være sat op). */
export async function logIndSomRedaktoer(page: Page, sti = '/redaktion/person/-1'): Promise<void> {
  await page.goto(sti);
  await page.getByLabel('E-mail').fill(REDAKTOER.epost);
  await page.getByLabel('Adgangskode').fill(REDAKTOER.adgangskode);
  await page.getByRole('button', { name: 'Log ind' }).click();
}

// ---- Embeder på den samlede side (etape 2b) ----
// Svarer som databasens red_tilfoej_embede, red_ret_embede og red_slet_relation (tests/sql/test-redaktion-embeder.sql) på det,
// siden sender; databasens afvisninger af ugyldigt input spilles ikke.
export const EMBEDE_ORG = { id: 900070, navn: 'Eksempelregimentet', slags: 'regiment' };
export function tilladEmbeder(mock: RedMock): void {
  mock.tabeller.organisation = [...mock.tabeller.organisation, EMBEDE_ORG];
  let nr = 900700, saetNr = 900800;
  const saet = (handling: string, personId: unknown): HistorikSaet => ({
    id: ++saetNr, tidspunkt: '2026-01-02T10:00:00Z', aktoer: 'Eksempelredaktør', operation: handling, handling, reverteret_af: null, reverterer_id: null,
    antal_poster: 1, poster: [{ type: 'person', id: Number(personId), navn: 'Eksempel Holger' }], tekstpublicering: [],
    // Mindst én linje, som i databasen: uden den tilbyder kvitteringen ikke »Fortryd«.
    antal_linjer: 1, linjer: [{ slags: 'relation', op: handling === 'red_slet_relation' ? 'DELETE' : handling === 'red_ret_embede' ? 'UPDATE' : 'INSERT', om: null, modpart: null, felt: 'relation', foer: null, efter: null }],
  });
  const paaRelation = (r: Raekke) => r.target_type === 'relation';
  const valgt = (id: unknown) => mock.tabeller.conclusion.find((k) => paaRelation(k) && k.target_id === id)?.valgt_assertion_id;

  mock.tillad.red_tilfoej_embede = (b) => {
    const t = mock.tabeller;
    const type = b.p_naevnt_som ? 'floruit' : null;
    const findes = t.relation.find((r) => r.subjekt_type === 'person' && r.subjekt_id === b.p_person_id && r.objekt_type === 'organisation'
      && r.objekt_id === b.p_organisation_id && r.rolle === b.p_rolle && r.periode_raw === b.p_periode_raw && (r.period_type === 'floruit') === (type !== null)
      && t.assertion.some((a) => paaRelation(a) && a.target_id === r.id && t.citation.some((c) => c.assertion_id === a.id && c.source_id === b.p_source_id)));
    if (findes) return { body: findes.id }; // intet ændringssæt
    const id = ++nr, paastand = ++nr;
    const kilde = t.source.find((k) => k.id === b.p_source_id)!;
    t.relation = [...t.relation, { id, subjekt_type: 'person', subjekt_id: b.p_person_id, objekt_type: 'organisation', objekt_id: b.p_organisation_id,
      rolle: b.p_rolle, periode_raw: b.p_periode_raw, period_type: type, kvalifikator: null }];
    t.assertion = [...t.assertion, { id: paastand, target_type: 'relation', target_id: id, vaerdi_tekst: b.p_rolle, date_raw: b.p_periode_raw,
      date_min: null, date_max: null, date_qualifier: type, uforanderlig: true }];
    t.conclusion = [...t.conclusion, { target_type: 'relation', target_id: id, valgt_assertion_id: paastand, status: 'afklaret' }];
    t.citation = [...t.citation, { assertion_id: paastand, source_id: b.p_source_id, side: b.p_side_trykt, side_trykt: b.p_side_trykt, citat_tekst: b.p_citat,
      citat_dato: null, kvalitet: kilde.slags === 'DAA-udgave' ? 'primær' : 'sekundær', source: { titel: kilde.titel, udgave: kilde.udgave, slags: kilde.slags } }];
    mock.egneRelationer.add(id);
    return { body: id, saet: saet('red_tilfoej_embede', b.p_person_id) };
  };

  mock.tillad.red_ret_embede = (b) => {
    const t = mock.tabeller;
    const r = t.relation.find((x) => x.id === b.p_relation_id)!;
    const gammel = valgt(r.id);
    const f = (b.p_forventet ?? {}) as Record<string, unknown>;
    if (f.rolle !== r.rolle || f.periode_raw !== r.periode_raw || f.period_type !== r.period_type || f.valgt_assertion_id !== String(gammel)) {
      return { status: 409, body: { code: 'PT409', message: 'EMBEDE_AENDRET_IMENS: embedet er ændret af en anden, siden du åbnede det' } };
    }
    const type = b.p_naevnt_som ? 'floruit' : r.period_type === 'floruit' ? null : r.period_type;
    const ny = ++nr;
    t.assertion = [...t.assertion, { ...t.assertion.find((a) => a.id === gammel)!, id: ny, vaerdi_tekst: b.p_rolle, date_raw: b.p_periode_raw,
      date_qualifier: type, uforanderlig: false }];
    t.citation = [...t.citation, { ...t.citation.find((c) => c.assertion_id === gammel)!, assertion_id: ny }];
    t.conclusion = t.conclusion.map((k) => (paaRelation(k) && k.target_id === r.id ? { ...k, valgt_assertion_id: ny } : k));
    t.relation = t.relation.map((x) => (x === r ? { ...x, rolle: b.p_rolle, periode_raw: b.p_periode_raw, period_type: type } : x));
    return { body: ny, saet: saet('red_ret_embede', r.subjekt_id) };
  };

  // Kun redaktionens egne kan fjernes; alt, der følger med forholdet, fjernes i samme sæt.
  mock.tillad.red_slet_relation = (b) => {
    const t = mock.tabeller;
    const id = Number(b.p_relation_id);
    const r = t.relation.find((x) => x.id === id);
    if (!r || !mock.egneRelationer.has(id)) return { status: 400, body: { code: '23514', message: 'RELATION_BOGENS_UDSAGN: udsagnet er bogens' } };
    const paastande = new Set(t.assertion.filter((a) => paaRelation(a) && a.target_id === id).map((a) => a.id));
    t.relation = t.relation.filter((x) => x !== r);
    t.assertion = t.assertion.filter((a) => !paastande.has(a.id));
    t.citation = t.citation.filter((c) => !paastande.has(c.assertion_id));
    t.conclusion = t.conclusion.filter((k) => !(paaRelation(k) && k.target_id === id));
    return { saet: saet('red_slet_relation', r.subjekt_id) };
  };
}

// Det, personsiden læser ud over redaktionens skærme: det samlede kald, regnet af prøvens egne tabeller, standardslægten og to tomme tabeller.
export async function medPersonside(page: Page, mock: RedMock): Promise<void> {
  Object.assign(mock.tabeller, { bookmark: [], coat_of_arms: [], slaegt: [SLAEGT] });
  await page.route('**/rest/v1/rpc/public_person_kreds', (route) => {
    const t = mock.tabeller;
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(personKreds(route, {
      person: t.person as { id: number }[], family_member: t.family_member, source: t.source, koordinater: mock.koordinater,
      sammeSom: t.relation.filter((r) => r.rolle === 'samme_som') as { subjekt_id: number; objekt_id: number }[],
    })) });
  });
}

// ---- Ret en dødsdato på den samlede side, og fortryd ----
const NY_PAASTAND = 900500;
const samletSaet = (id: number, over: Partial<HistorikSaet>): HistorikSaet => ({
  id, tidspunkt: '2026-01-02T10:00:00Z', aktoer: 'Eksempelredaktør', operation: 'fortryd', handling: null, reverteret_af: null, reverterer_id: null,
  antal_poster: 1, poster: [{ type: 'person', id: SAMLET.ny, navn: 'Eksempel Holger' }], linjer: [], antal_linjer: 0, tekstpublicering: [], ...over,
});

// Som databasen: en ny påstand med sin kilde bliver den valgte, og leveårene følger med. Fortrydelsen sætter det hele tilbage.
export function tilladRetOgFortryd(mock: RedMock): void {
  mock.tillad.red_edit_oplysning = (b) => {
    const foer = { ...mock.tabeller };
    const t = mock.tabeller;
    t.assertion = [...t.assertion, { id: NY_PAASTAND, target_type: 'fact', target_id: SAMLET.doedFakta, vaerdi_tekst: b.p_vaerdi, date_raw: b.p_date_raw,
      date_min: b.p_date_min, date_max: b.p_date_max, date_qualifier: null, uforanderlig: false }];
    t.citation = [...t.citation, { assertion_id: NY_PAASTAND, source_id: SAMLET.kildeNy, side: null, side_trykt: b.p_side_trykt, citat_tekst: null, citat_dato: null,
      kvalitet: 'sekundær', source: { titel: 'Eksempel-aarbogen', udgave: 'DAA Eksempel 1950', slags: 'DAA-udgave' } }];
    t.conclusion = t.conclusion.map((k) => (k.target_type === 'fact' && k.target_id === SAMLET.doedFakta ? { ...k, valgt_assertion_id: NY_PAASTAND } : k));
    t.person = t.person.map((p) => (p.id === SAMLET.ny ? { ...p, visning_doed: String(b.p_vaerdi) } : p));
    mock.tillad.red_fortryd_change_set = () => {
      mock.tabeller = foer;
      return { body: { reversal_change_set: 900599, divergenser: 0 }, saet: samletSaet(900599, { reverterer_id: 900501 }) };
    };
    return { body: { ny_assertion_id: NY_PAASTAND, citation_id: 900700 }, saet: samletSaet(900501, {
      operation: 'red_edit_oplysning', handling: 'red_edit_oplysning', antal_linjer: 1,
      linjer: [{ slags: 'oplysning', op: 'UPDATE', om: 'død', modpart: null, felt: 'død', foer: '1780', efter: '1782' }],
    }) };
  };
}
