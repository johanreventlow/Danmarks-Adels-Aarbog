// #622 trin 4, del C: låser alt, loadFromSupabase giver, for facitfilens slægt (tests/fixtures, fra en rigtig database), også rækkefølgen af nøgler og
// lister. Øjebliksbillederne er taget med den gamle hentning fra tabellerne og må ikke ændre sig, når rækkerne kommer i to samlede kald.
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { attrapBase, type Raekke } from '@daa/core/test/attrapBase';
import { facitTabeller, type FacitRaekker } from '@daa/core/test/facitTabeller';
import { slaegtSvar } from '@daa/core/test/slaegtSvar';

type Svar = { data: unknown; error: unknown };
type Base = { from: (t: string) => unknown; rpc: (f: string, a?: Raekke) => Promise<Svar> };
const mockBase: { nu: Base; bioIder: unknown[] } = { nu: null as unknown as Base, bioIder: [] };
jest.mock('../../lib/supabase', () => {
  const klient = { from: (t: string) => mockBase.nu.from(t), rpc: (f: string, a?: Record<string, unknown>) => mockBase.nu.rpc(f, a),
    auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) } };
  return { supabaseEnabled: true, supabase: klient, sessionsloesKlient: () => klient };
});

import { loadFromSupabase, type LoadResult } from '../load';
import { byggKopi } from '../lokalKopi/format';
import { friskUdsnit, kopiStrukturForaeldet } from '../lokalKopi/foraeldet';

const { fuld } = JSON.parse(readFileSync(resolve(__dirname, '../../../../tests/fixtures/person-kreds-622.json'), 'utf8')) as { fuld: FacitRaekker };

// Facitfilen er gæstens udsnit. Disse fire opdigtede har det, den mangler: levende, privat, ukendt om hun lever, og en privat forælder.
const person = (id: number, visning_navn: string, koen: string, levende: boolean | null, privat: boolean | null): Raekke => ({
  id, visning_navn, visning_fuldt_navn: `${visning_navn} Prøvesen`, visning_foedt: '1950', visning_doed: null, visning_floruit: null, visning_titel: null, koen, privat, levende });
const EKSTRA: Record<string, Raekke[]> = {
  person: [person(901, 'Levke', 'kvinde', true, false), person(902, 'Privat', 'mand', false, true), person(903, 'Uvis', 'kvinde', null, false), person(904, 'Lukket', 'mand', false, true)],
  family_member: [
    { family_id: 90, person_id: 901, rolle: 'barn', ordinal: 1, konfidens: 'sikker' }, { family_id: 90, person_id: 902, rolle: 'partner', ordinal: 1, konfidens: null },
    { family_id: 90, person_id: 903, rolle: 'barn', ordinal: 2, konfidens: null }, { family_id: 90, person_id: 904, rolle: 'barn', ordinal: 3, konfidens: null },
  ],
};

function tabeller(medEkstra: boolean): Record<string, Raekke[]> {
  const t = facitTabeller(fuld);
  if (medEkstra) for (const [navn, r] of Object.entries(EKSTRA)) t[navn] = [...t[navn], ...r];
  // Kolonner og tabeller, kun mobilens øvrige opslag læser.
  const relation = (r: Raekke): Raekke => ({ periode_raw: null, kvalifikator: null, period_type: null, ejerperiode_start_min: null, ejerperiode_start_max: null,
    ejerperiode_end_min: null, ejerperiode_end_max: null, ejerperiode_type: null, ...r });
  t.relation = [...t.relation, { id: 3000, subjekt_type: 'person', subjekt_id: 1, objekt_type: 'estate', objekt_id: 31, rolle: 'ejer', periode_raw: '1830-1840' }].map(relation);
  // Forsidens datoer og navnenes kildehenvisninger. 4 og 24 har intet bognummer (ellers vinder bogens kilde), og 24 er sammenlagt med en anden post.
  t.fact = [...t.fact, { id: 9001, subjekt_type: 'person', subjekt_id: 1, faktatype: 'fødsel', sted_id: 100 },
    { id: 9002, subjekt_type: 'person', subjekt_id: 4, faktatype: 'navn', sted_id: null }, { id: 9003, subjekt_type: 'person', subjekt_id: 24, faktatype: 'navn', sted_id: null }];
  t.conclusion = [...t.conclusion, { target_type: 'fact', target_id: 9001, valgt_assertion_id: 9101, status: 'afklaret' }];
  t.assertion = [...t.assertion, { id: 9101, target_id: 9001, vaerdi_tekst: null, date_min: '1800-03-04', date_max: '1800-03-04', date_qualifier: 'exact' },
    { id: 9102, target_id: 9002, vaerdi_tekst: 'Prøve' }, { id: 9103, target_id: 9003, vaerdi_tekst: 'Prøve' }];
  const henvisning = (r: Raekke): Raekke => ({ side: null, side_trykt: null, citat_tekst: null, source_id: null, ...r });
  t.citation = [...t.citation, { assertion_id: 9102, side: 12, source: { titel: 'Prøvebogen A', udgave: '1901' } }, { assertion_id: 9103, side: 34, source: { titel: 'Prøvebogen B', udgave: '1902' } }].map(henvisning);
  t.assertion = t.assertion.map((a) => ({ target_type: 'fact', target_id: null, date_min: null, date_max: null, date_qualifier: null, date_certainty: null, date_raw: null, ...a }));
  return {
    ...t, estate: [{ id: 31, navn: 'Prøvegaard', slags: 'gård', sted_id: 100, godssted_id: null }], slaegt: [{ id: 1, slug: 'vintermaane', navn: 'Vintermåne', sorteringsnavn: null, status: 'active' }],
    place: [{ id: 100, navn: 'Testrup', lat: 55, lon: 10, parent_id: null, type: 'sogn', koord_sikkerhed: null, wikidata_qid: null, koord_kilde: null }],
    text_mention: [], organisation: [], media: [], media_variant: [], coat_of_arms: [], story: [], story_kilde: [], feed_pin: [],
  };
}

function base(t: Record<string, Raekke[]>): Base {
  const slaegt = slaegtSvar(t);
  return attrapBase(t, {
    public_slaegt_personer: () => ({ data: slaegt.public_slaegt_personer, error: null }),
    public_slaegt_familier: () => ({ data: slaegt.public_slaegt_familier, error: null }),
    public_person_source_coordinates_samlet: () => ({ data: fuld.koordinater, error: null }),
    public_personvaaben: () => ({ data: { baerere: [], arvinger: [] }, error: null }),
    public_haendelse_feed: () => ({ data: { rows: [], narrativer: [], sources: [], naeste: null }, error: null }),
    narrative_record_contract_version: () => ({ data: 2, error: null }),
    public_person_bio_source_versions_v2: (a) => { mockBase.bioIder.push(...(a.p_person_ids as unknown[])); return { data: [], error: null }; },
  });
}

// Én linje pr. felt og pr. person, så en forskel kan læses. JSON bevarer nøglernes orden; jests egen udskrift ville sortere dem og skjule en forskel.
const json = (v: unknown) => JSON.stringify(v, (_k, x) => (x instanceof Set ? { set: [...x] } : typeof x === 'function' ? '[funktion]' : x === undefined ? '[undefined]' : x));
const ordret = (r: LoadResult) => Object.entries(r).sort(([a], [b]) => (a < b ? -1 : 1)).flatMap(([felt, v]) =>
  felt === 'db' ? [...r.db.persons.map((p) => `person: ${json(p)}`), `unions: ${json(r.db.unions)}`, `parentChild: ${json(r.db.parentChild)}`] : [`${felt}: ${json(v)}`]).join('\n');

let warn: jest.SpyInstance;
beforeEach(() => { mockBase.bioIder = []; warn = jest.spyOn(console, 'warn').mockImplementation(() => {}); });
afterEach(() => jest.restoreAllMocks());

// Øjebliksbillederne er en base uden feltet med slægtens medlemmer uden linje; feltet har sin egen prøve nederst.
async function hent(medEkstra: boolean, opts?: Parameters<typeof loadFromSupabase>[0], udenLinje = false) {
  const { medlem_uden_linje, ...t } = tabeller(medEkstra);
  mockBase.nu = base(udenLinje ? { ...t, medlem_uden_linje } : t);
  const r = await loadFromSupabase(opts);
  await r.loadBios();
  return { r, tekst: `${ordret(r)}\ngeo hentet: ${json(await r.loadGeo())}\nbiografier spurgt om: ${json(mockBase.bioIder)}` };
}

test('storens indlæsning (foldet, med private): præcis som før', async () => {
  const { r, tekst } = await hent(true, { includePrivat: true });
  expect(tekst).toMatchSnapshot();
  // Så et tomt billede ikke kan bestå.
  expect(r.raaPersonFlag).toHaveLength(54);
  expect(r.db.persons.length).toBeLessThan(54);
  expect(r.db.unions.length).toBeGreaterThan(5);
  expect(r.udgaveLag.postMarkeringer).toHaveLength(4);
  for (const felt of [r.udgaveLag.skilsmisser, r.udgaveLag.foedenavne, r.udgaveLag.adelsnavne, r.parentsUnknownByPerson, r.mergedFrom, r.genCoordsByPerson]) {
    expect(Object.keys(felt ?? {}).length).toBeGreaterThan(0);
  }
  expect(r.raaPersonFlag.slice(-4)).toEqual([
    { id: '901', levende: true, privat: false }, { id: '902', levende: false, privat: true }, { id: '903', levende: null, privat: false }, { id: '904', levende: false, privat: true }]);
  expect(r.livsdatoBy).toMatchObject({ 1: { foedt: { min: '1800-03-04' } } });
  for (const vaerk of ['Prøvebogen A', 'Prøvebogen B']) expect(json(r.aux.sourcesBy)).toContain(vaerk);
  expect(r.ufuldstaendig).toBe(false);
  expect(warn.mock.calls.filter(([t]) => String(t).startsWith('[loadFromSupabase]'))).toEqual([]);
});

test('redaktionens indlæsning (ufoldet, med private): præcis som før', async () => {
  const { r, tekst } = await hent(true, { includePrivat: true, collapse: false });
  expect(tekst).toMatchSnapshot();
  expect(r.db.persons).toHaveLength(54);
  expect(r.canonicalIdById).toEqual({});
});

test('den lokale kopis indlæsning (gæst, uden private): præcis som før', async () => {
  const { r, tekst } = await hent(false);
  expect(tekst).toMatchSnapshot();
  expect(r.sessionsloes).toBe(true);
});

test('en person, der forsvinder fra svaret eller ikke længere er offentlig, gør den lokale kopi forældet', async () => {
  const kopi = byggKopi((await hent(false)).r, { bioBy: {}, komplet: true }, null, 1);
  expect(kopi).not.toBeNull();
  const forfra = async (aendr: (p: Raekke[]) => Raekke[]) => {
    const t = tabeller(false);
    mockBase.nu = base({ ...t, person: aendr(t.person) });
    return kopiStrukturForaeldet(kopi!, friskUdsnit(await loadFromSupabase()));
  };
  expect(await forfra((p) => p)).toBe(false);
  expect(await forfra((p) => p.filter((x) => x.id !== 62))).toBe(true);
  expect(await forfra((p) => p.map((x) => (x.id === 62 ? { ...x, levende: null } : x)))).toBe(true);
  expect(await forfra((p) => p.map((x) => (x.id === 62 ? { ...x, privat: true } : x)))).toBe(true);
});

test('slægtens medlemmer uden linje: deres eget felt, og alt andet præcis som uden; kopien tager det med', async () => {
  const { r } = await hent(false, undefined, true);
  // 2 er en post for 1, der har linjen; 15 er en post for 10.
  expect(r.udgaveLag.lineage.udenLinje).toEqual({ 10: ['2'], 25: ['2'], 62: ['1'], 72: ['2'] });
  const { udenLinje: _u, ...lineage } = r.udgaveLag.lineage;
  expect(ordret({ ...r, udgaveLag: { ...r.udgaveLag, lineage } })).toBe(ordret((await hent(false)).r));
  expect(byggKopi(r, { bioBy: {}, komplet: true }, null, 1)!.data.udgaveLag.lineage.udenLinje).toEqual(r.udgaveLag.lineage.udenLinje);
});
