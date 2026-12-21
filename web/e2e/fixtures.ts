import type { Page, Route } from '@playwright/test';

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
export const TABLE_FIXTURES: Record<string, unknown[]> = {
  person: PERSONS,
  family_member: FAMILY_MEMBERS,
  narrative: NARRATIVES,
  source: SOURCES,
  estate: ESTATES,
  coat_of_arms: ARMS,
};

// ---------------------------------------------------------------------------------------------------------------------
// Redaktionen (#552, etape 1): opdigtet redaktørsession og opdigtede læsninger til personeditoren.
// Alt her er opdigtet: negative id'er (findes aldrig i en rigtig base) og »Eksempel«-navne. Sessionen findes kun i
// testkoden og i browserens hukommelse; den kan ikke bruges mod noget, og ingen .env læses eller oprettes.
// Mocken (mockRedaktion) er skrevet, så en prøve kan BEVISE, at der ikke blev skrevet: et skrivekald (en red_*-rpc, POST/
// PATCH/DELETE mod en tabel, eller en skrivning til storage) registreres i `skrivekald` og afvises med 500, og enhver
// læsning, mocken ikke kender, registreres i `ukendte` og afvises også. En prøve, der afslutter med to tomme lister, har
// altså set alle sine kald og ingen skrivning.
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
];
export const RED_KILDE = { id: -1, slags: 'DAA-udgave', titel: 'Eksempel-aarbogen', udgave: 'DAA Eksempel 1900', aar: 1900, ekstern: null };

// Person -1: dødsfaktum med to oplysninger (bogens og redaktørens egen), to embeder (bogens og redaktørens egen) og ét billede.
const FAKTA = [
  { id: 90011, faktatype: 'død', subjekt_type: 'person', subjekt_id: -1, sted_id: 9101, place: { navn: 'Eksempel-kirken' } },
];
const PAASTANDE = [
  { id: -111, target_type: 'fact', target_id: 90011, vaerdi_tekst: null, date_min: '1760-01-01', date_max: '1760-12-31', date_qualifier: null, date_raw: '1760', uforanderlig: true },
  { id: -112, target_type: 'fact', target_id: 90011, vaerdi_tekst: null, date_min: '1761-01-01', date_max: '1761-12-31', date_qualifier: null, date_raw: '1761', uforanderlig: false },
  { id: -211, target_type: 'relation', target_id: -21, vaerdi_tekst: null, date_min: null, date_max: null, date_qualifier: null, date_raw: null, uforanderlig: true },
  { id: -221, target_type: 'relation', target_id: -22, vaerdi_tekst: null, date_min: null, date_max: null, date_qualifier: null, date_raw: null, uforanderlig: false },
];
const KONKLUSIONER = [{ target_type: 'fact', target_id: 90011, valgt_assertion_id: -111, status: 'afklaret' }];
const CITATIONER = [
  { assertion_id: -111, source_id: -1, side: '12', side_trykt: '12', citat_tekst: null, citat_dato: null, kvalitet: 'primær', source: { titel: RED_KILDE.titel, udgave: RED_KILDE.udgave, slags: RED_KILDE.slags } },
];
const RELATIONER = [
  { id: -21, subjekt_type: 'person', subjekt_id: -1, objekt_type: 'organisation', objekt_id: -31, rolle: 'embede', periode_raw: '1740-1750', kvalifikator: null },
  { id: -22, subjekt_type: 'person', subjekt_id: -1, objekt_type: 'organisation', objekt_id: -32, rolle: 'embede', periode_raw: '1751-1755', kvalifikator: null },
  { id: -41, subjekt_type: 'person', subjekt_id: -1, objekt_type: 'media', objekt_id: -51, rolle: 'afbildet', periode_raw: null, kvalifikator: { primaer: true } },
];
const MEDIER = [{
  id: -51, slags: 'portræt', titel: 'Eksempelportræt', kunstner: null, datering: null, storage_path: 'eksempel/-51.png',
  upload_status: 'klar', maa_publiceres: true, rettigheder_status: 'ukendt', mime_type: 'image/png', byte_size: 70, bredde: 1, hoejde: 1,
  created_at: '2020-01-01T00:00:00Z',
}];

// Kendte tabeller; alle andre læsninger er »ukendte« og afvises. En tom liste er et bevidst svar: »findes ikke for personen«.
export const RED_TABELLER: Record<string, Record<string, unknown>[]> = {
  person: RED_PERSONER, source: [RED_KILDE], estate: [], family_member: [], family: [], lineage: [], lineage_scheme: [],
  lineage_scheme_entry: [], lineage_scheme_entry_lineage: [], person_external_id: [], profiles: [{ id: REDAKTOER.uid, rolle: 'redaktion' }],
  fact: FAKTA, assertion: PAASTANDE, conclusion: KONKLUSIONER, citation: CITATIONER, relation: RELATIONER, media: MEDIER,
  media_variant: [], haendelse: [], story: [], narrative: [], text_mention: [], organisation: [
    { id: -31, navn: 'Eksempel-kancelliet' }, { id: -32, navn: 'Eksempel-rådet' },
  ],
  red_foraeldre_konflikt: [],
};

// Et PNG på 1 × 1 punkt: billedet, signerede adresser peger på.
const PNG_1X1 = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYGD4DwABBAEAwS2OUAAAAABJRU5ErkJggg==', 'base64');

// Parametre, der ikke indskrænker rækkerne (kolonnevalg, rækkefølge, sidestørrelse; rækkerne er få nok til én side).
const UBEROERTE_PARAMETRE = new Set(['select', 'order', 'limit', 'offset']);
type Raekke = Record<string, unknown>;
// Ét led af et filter: eq, neq, in eller is. null = et led, mocken ikke forstår.
function led(noegle: string, op: string, arg: string): ((r: Raekke) => boolean) | null {
  if (op === 'eq') return (r) => String(r[noegle]) === arg;
  if (op === 'neq') return (r) => String(r[noegle]) !== arg;
  if (op === 'in') { const m = new Set(arg.replace(/^\(|\)$/g, '').split(',').map((x) => x.replace(/^"|"$/g, ''))); return (r) => m.has(String(r[noegle])); }
  if (op === 'is') return (r) => (arg === 'null' ? r[noegle] == null : String(r[noegle]) === arg);
  return null;
}
// De PostgREST-filtre, redaktionens læsninger bruger: eq, neq, in, is og or=(kol.eq.x,kol.eq.y). Alt andet (and, filtre på
// indlejrede kolonner, andre operatorer) afviser læsningen i stedet for at svare for bredt.
function filtrer(rows: Raekke[], params: URLSearchParams): Raekke[] | null {
  let ud = rows;
  for (const [noegle, vaerdi] of params) {
    if (UBEROERTE_PARAMETRE.has(noegle)) continue;
    if (noegle === 'or') {
      const dele = vaerdi.replace(/^\(|\)$/g, '').split(',').map((d) => { const [k = '', op = '', ...rest] = d.split('.'); return led(k, op, rest.join('.')); });
      if (dele.length === 0 || dele.some((d) => d === null)) return null;
      ud = ud.filter((r) => dele.some((d) => d!(r)));
      continue;
    }
    if (noegle === 'and' || noegle.includes('.')) return null;
    const [op = '', ...rest] = vaerdi.split('.');
    const f = led(noegle, op, rest.join('.'));
    if (!f) return null;
    ud = ud.filter(f);
  }
  return ud;
}

export type RedMock = { skrivekald: string[]; ukendte: string[]; kald: string[] };

/** Mock for hele redaktionen: login, læsninger fra RED_TABELLER, signerede billedadresser. Se afsnittets forklaring. */
export async function mockRedaktion(page: Page): Promise<RedMock> {
  const mock: RedMock = { skrivekald: [], ukendte: [], kald: [] };
  // Læse-rpc'er med et kendt, tomt svar. Alt andet, der hedder red_*, er en skrivning (de eneste læsninger er disse).
  const rpcSvar: Record<string, unknown> = {
    narrative_record_contract_version: 2, public_person_source_coordinates_samlet: [], hist_for_subjekt: [], hist_for_subjekter: [],
    red_overview_mentions: [], red_person_purge_udbakke: [], red_person_narrative_publication_history: [],
    red_media_interne_felter: [{ id: '-51', original_filnavn: 'eksempelportraet.png', sha256: null }],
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
      // Alt, der skriver (en red_*-rpc uden kendt læsesvar), registreres og afvises, så en prøve uden skrivning ender med en tom liste.
      if (navn.startsWith('red_') && !(navn in rpcSvar)) return afvis(route, mock.skrivekald, `rpc ${navn} ${JSON.stringify(body ?? {})}`);
      if (navn in rpcSvar) return svar(route, rpcSvar[navn]);
      return afvis(route, mock.ukendte, `rpc ${navn}`);
    }
    if (req.method() !== 'GET' && req.method() !== 'HEAD') return afvis(route, mock.skrivekald, `${req.method()} ${sti}`);
    const raekker = RED_TABELLER[sti];
    const udvalgt = raekker ? filtrer(raekker, url.searchParams) : null;
    if (!udvalgt) return afvis(route, mock.ukendte, `læsning ${sti}?${url.searchParams.toString()}`);
    return svar(route, udvalgt);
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
