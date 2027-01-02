// Loader-robusthed (paritetsaudit batch 2): navneproveniens i bidder, og en fejlet person-relationslæsning
// (57014 under gæsteloftet) må ikke vælte hele indlæsningen til offline-seedet.
type Ark = { tabel: string; ids?: unknown[]; filtre: Record<string, unknown> };

const mock: {
  rows: Record<string, unknown[]>;
  fejlRelationPerson: boolean;
  fejlSkema: boolean;
  fejlGodsRel: boolean;
  koord: unknown[];
  fejlSlaegt: boolean;
  laesninger: Ark[];
  fejlGeoDato: boolean;
  fejlEjerskab: boolean;
  inKald: { tabel: string; kol: string; antal: number }[];
  fejlTabeller: Set<string>;
} = { fejlTabeller: new Set<string>(), rows: {}, fejlRelationPerson: false, fejlSkema: false, fejlGodsRel: false, koord: [], fejlSlaegt: false, laesninger: [], fejlGeoDato: false, fejlEjerskab: false, inKald: [] };

jest.mock('../../lib/supabase', () => {
  const { slaegtSvar } = jest.requireActual<typeof import('@daa/core/test/slaegtSvar')>('@daa/core/test/slaegtSvar');
  const lav = (tabel: string) => {
    const ark: Ark = { tabel, filtre: {} };
    const q: Record<string, unknown> = {};
    const kæde = () => q;
    q.select = (kolonner: string) => { ark.filtre.__sel = kolonner; return q; };
    for (const m of ['order', 'neq', 'is', 'not', 'gte', 'lte', 'or', 'limit']) q[m] = kæde;
    q.eq = (k: string, v: unknown) => { ark.filtre[k] = v; return q; };
    q.in = (k: string, v: unknown[]) => { ark.ids = v; mock.inKald.push({ tabel, kol: k, antal: v.length }); return q; };
    q.range = async (from: number) => {
      mock.laesninger.push(ark);
      if (mock.fejlTabeller.has(tabel)) return { data: null, error: { code: '57014' } };
      if (tabel === 'conclusion' && ark.filtre.__sel === 'target_id,valgt_assertion_id,status') {
        if (mock.fejlGeoDato) return { data: null, error: { code: '57014' } };
        return { data: [{ target_id: 14, valgt_assertion_id: 114, status: 'afklaret' }], error: null };
      }
      if (tabel === 'assertion' && String(ark.filtre.__sel).startsWith('id,date_min,date_max,date_qualifier,date_certainty')) {
        return { data: [{ id: 114, date_min: '1720-03-20', date_max: '1720-03-20' }], error: null };
      }
      if (tabel === 'relation' && String(ark.filtre.__sel).includes('ejerperiode_type')) {
        if (mock.fejlEjerskab) return { data: null, error: { code: '57014' } };
        const roller = (ark.ids ?? []) as unknown[];
        return { data: ((mock.rows.relation ?? []) as Record<string, unknown>[]).filter((r) => r.subjekt_type === ark.filtre.subjekt_type
          && r.objekt_type === ark.filtre.objekt_type && roller.includes(r.rolle)), error: null };
      }
      if (tabel === 'relation' && ark.filtre.subjekt_type === 'person' && String(ark.filtre.__sel).includes('kvalifikator') && mock.fejlRelationPerson) {
        return { data: null, error: { code: '57014' } };
      }
      if (tabel === 'relation' && ark.filtre.subjekt_type === 'estate' && mock.fejlGodsRel) return { data: null, error: { code: '57014' } };
      if (tabel.startsWith('lineage_scheme') && mock.fejlSkema) return { data: null, error: { code: '42501', message: 'permission denied' } };
      const alle = (mock.rows[tabel] ?? []) as Record<string, unknown>[];
      const filtreret = alle.filter((r) => Object.entries(ark.filtre).filter(([k]) => k !== '__sel').every(([k, v]) => r[k] === v)
        && (!ark.ids || ark.ids.includes(r.target_id) || ark.ids.includes(r.assertion_id) || ark.ids.includes(String(r.fact_id))));
      return { data: filtreret.slice(from, from + 1000), error: null };
    };
    q.then = (res: (v: unknown) => unknown) => Promise.resolve({ data: [], error: null }).then(res);
    return q;
  };
  // Slægten i to kald, regnet ud af testens egne tabeller.
  const rpc = async (fn: string) => {
    if (fn.startsWith('public_slaegt_')) {
      if (mock.fejlSlaegt) return { data: null, error: { code: '57014' } };
      return { data: slaegtSvar(mock.rows as Record<string, object[]>)[fn as 'public_slaegt_personer'], error: null };
    }
    if (fn === 'public_personvaaben') return { data: { baerere: [], arvinger: [] }, error: null };
    return { data: fn === 'public_person_source_coordinates_samlet' ? mock.koord : [], error: null };
  };
  const delt = { from: lav, rpc, auth: { getSession: async () => ({ data: { session: null } }), onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) } };
  // Den sessionsløse klient er et andet objekt end den delte, men svarer på samme måde.
  const gaest = { ...delt };
  return {
    supabaseEnabled: true,
    supabase: delt,
    sessionsloesKlient: () => gaest,
  };
});

import { buildModel } from '@daa/core';
import { fetchNavnProveniens, loadFromSupabase, PROVENIENS_IN_CHUNK } from '../load';
import { supabase, sessionsloesKlient } from '../../lib/supabase';

beforeEach(() => {
  mock.inKald = [];
  mock.laesninger = [];
  mock.fejlTabeller = new Set();
  mock.fejlGeoDato = false;
  mock.fejlEjerskab = false;
  mock.fejlRelationPerson = false;
  mock.fejlSkema = false;
  mock.fejlGodsRel = false;
  mock.fejlSlaegt = false;
  mock.koord = [];
  mock.rows = {};
  jest.spyOn(console, 'warn').mockImplementation(() => {});
});
afterEach(() => { jest.useRealTimers(); jest.restoreAllMocks(); });

// En forbigående fejl (57014) på et tolerant kald giver ét genforsøg efter 500 ms (#444 §3) — spol ventetiden frem.
async function indlaesMedGenforsoeg() {
  jest.useFakeTimers();
  const p = loadFromSupabase();
  await jest.advanceTimersByTimeAsync(500);
  return p;
}

test('fetchNavnProveniens: .in()-lister deles i bidder à højst 200 id', async () => {
  const n = 450;
  mock.rows.fact = Array.from({ length: n }, (_, i) => ({ id: i + 1, subjekt_id: 1000 + i, subjekt_type: 'person', faktatype: 'navn' }));
  mock.rows.assertion = Array.from({ length: n }, (_, i) => ({ id: 5000 + i, target_id: i + 1, target_type: 'fact' }));
  mock.rows.citation = [];
  await fetchNavnProveniens(supabase as never);
  expect(mock.inKald.length).toBeGreaterThanOrEqual(6); // 3 bidder til assertion + 3 til citation
  expect(Math.max(...mock.inKald.map((k) => k.antal))).toBeLessThanOrEqual(PROVENIENS_IN_CHUNK);
  expect(mock.inKald.filter((k) => k.tabel === 'assertion').reduce((a, k) => a + k.antal, 0)).toBe(n);
});

test('fetchNavnProveniens: en fejlet bid degraderer til ingen proveniens i stedet for at kaste', async () => {
  mock.rows.fact = [{ id: 1, subjekt_id: 7, subjekt_type: 'person', faktatype: 'navn' }];
  const sb = {
    from: (t: string) => {
      const q: Record<string, unknown> = {};
      for (const m of ['select', 'eq', 'order']) q[m] = () => q;
      q.in = () => q;
      q.range = async () => (t === 'assertion' ? { data: null, error: { code: '57014' } } : { data: t === 'fact' ? mock.rows.fact : [], error: null });
      return q;
    },
  };
  await expect(fetchNavnProveniens(sb as never)).resolves.toEqual([]);
});

test('loadFromSupabase: kan kildehenvisningerne ikke hentes, er indlæsningen ufuldstændig, så en god lokal kopi ikke erstattes', async () => {
  mock.rows.person = [{ id: 1, visning_navn: 'Rod', visning_foedt: '1600', visning_doed: null, privat: false }];
  mock.rows.fact = [{ id: 1, subjekt_id: 1, subjekt_type: 'person', faktatype: 'navn' }];
  expect((await loadFromSupabase()).ufuldstaendig).toBe(false);
  mock.fejlTabeller.add('assertion');
  expect((await loadFromSupabase()).ufuldstaendig).toBe(true);
});

test('loadFromSupabase: 57014 på person-relationerne giver en degraderet model, ikke en kastet fejl', async () => {
  mock.rows.person = [{ id: 1, visning_navn: 'Rod', visning_foedt: '1600', visning_doed: null, privat: false }];
  mock.fejlRelationPerson = true;
  const r = await indlaesMedGenforsoeg();
  expect(r.db.persons.length).toBe(1);
  expect(console.warn).toHaveBeenCalledWith(expect.stringContaining('person-relationer utilgængelige'), expect.anything());
});

// 6e (batch 4): fejler stamtavleskemaerne, falder linjerne tilbage til de trykte koder — indlæsningen fejler ikke.
test('loadFromSupabase: utilgængelige lineage_scheme-tabeller giver trykte koder, ikke offline-seed', async () => {
  mock.rows.person = [{ id: 446, visning_navn: 'A', visning_foedt: '1900', visning_doed: null, privat: false }];
  mock.rows.source = [{ id: 2, slags: 'DAA-udgave', titel: 'DAA 2018-20', udgave: 'DAA 2018-20', aar: 2018, ekstern: null }];
  mock.koord = [{
    person_id: 446, source_id: 2, legacy_line_code: 'V', printed_number: 148, printed_number_label: null,
    generation_local: 9, generation_global: null, kuld_label: null, provenance_kind: 'placement', printed_page: '512',
  }];
  mock.fejlSkema = true;
  const r = await loadFromSupabase();
  expect(r.db.persons.map((p) => p.id)).toEqual(['446']);
  expect(r.udgaveLag.lineage.list.map((l) => l.linje)).toEqual(['V']);
  expect(r.udgaveLag.sourcesBy['446']?.[0]?.ref).toBe('Linje V, nr. 148');
  expect(r.aux.sourcesBy['446']?.[0]?.ref).toBe('Linje V, nr. 148');
  expect(console.warn).toHaveBeenCalledWith(expect.stringContaining('lineage_scheme utilgængelig'), expect.anything());
});

// #471, projektejerens afgørelse 29/11: et fejlet opslag af gods→gods-relationerne må ikke ligne »som før
// oprydningen« (så stod de tomme dublet-skaller som ekstra godser). Indlæsningen fejler synligt (LoadGate: »Prøv igen«).
test('loadFromSupabase: fejlede gods→gods-relationer fælder indlæsningen i stedet for at vise dubletterne', async () => {
  mock.rows.person = [{ id: 1, visning_navn: 'Rod', visning_foedt: '1600', visning_doed: null, privat: false }];
  mock.fejlGodsRel = true;
  await expect(loadFromSupabase()).rejects.toBeTruthy();
});

// #541: henvisnings-/fejlpost-markeringerne følger med slægten, også i redaktionens rå id-rum.
test('loadFromSupabase: henviser_til/fejlpost_af lægges på modellen — også med collapse:false', async () => {
  mock.rows.person = [{ id: 1, visning_navn: 'Rod', visning_foedt: '1600', visning_doed: null, privat: false }];
  mock.rows.relation = [{ id: 5, subjekt_type: 'person', subjekt_id: 1, objekt_type: 'person', objekt_id: 2, rolle: 'fejlpost_af' }];
  for (const opts of [undefined, { collapse: false }]) {
    expect((await loadFromSupabase(opts)).udgaveLag.postMarkeringer).toEqual([{ fra: '1', til: '2', rolle: 'fejlpost_af' }]);
  }
});

test('loadFromSupabase: kan slægten ikke hentes, afviser indlæsningen i stedet for at vise en halv slægt', async () => {
  mock.rows.person = [{ id: 1, visning_navn: 'Rod', visning_foedt: '1600', visning_doed: null, privat: false }];
  mock.fejlSlaegt = true;
  jest.useFakeTimers();
  const afvist = expect(loadFromSupabase()).rejects.toMatchObject({ code: '57014' });
  await jest.advanceTimersByTimeAsync(500);
  await afvist;
});

test('loadGeo læser datoer for synlige personer og familier og henter ejerperioderne først ved kortet', async () => {
  mock.rows.person = [{ id: 1, visning_navn: 'Runa Prøvesen', visning_foedt: '1700', privat: false }];
  mock.rows.family_member = [
    { family_id: 21, person_id: 1, rolle: 'partner', ordinal: 1 },
    { family_id: 21, person_id: 2, rolle: 'partner', ordinal: 2 },
    { family_id: 22, person_id: 2, rolle: 'partner', ordinal: 1 },
  ];
  mock.rows.fact = [
    { id: 11, subjekt_type: 'person', subjekt_id: 1, faktatype: 'fødsel', sted_id: 100 },
    { id: 12, subjekt_type: 'person', subjekt_id: 1, faktatype: 'dåb', sted_id: 100 },
    { id: 13, subjekt_type: 'person', subjekt_id: 2, faktatype: 'dåb', sted_id: 100 },
    { id: 14, subjekt_type: 'family', subjekt_id: 21, faktatype: 'vielse', sted_id: 100 },
    { id: 15, subjekt_type: 'family', subjekt_id: 22, faktatype: 'vielse', sted_id: 100 },
  ];
  mock.rows.place = [{ id: 100, navn: 'Testrup Kirke', lat: 55, lon: 10, type: 'bygning' }];
  mock.rows.fact_steddetalje = [{ fact_id: 11, detalje: 'koret' }, { fact_id: 14, detalje: 'Gravkapellet' }];
  mock.rows.estate = [{ id: 31, navn: 'Prøvegaard', sted_id: 100, slags: 'gård' }];
  mock.rows.relation = [
    { id: 41, subjekt_type: 'person', subjekt_id: 1, objekt_type: 'estate', objekt_id: 31, rolle: 'panthaver',
      ejerperiode_type: 'closed', ejerperiode_start_min: '1710-01-01', ejerperiode_end_max: '1720-12-31' },
    { id: 42, subjekt_type: 'person', subjekt_id: 2, objekt_type: 'estate', objekt_id: 31, rolle: 'ejer' },
  ];
  const { loadGeo } = await loadFromSupabase();
  const personRelationer = mock.laesninger.find((k) =>
    k.tabel === 'relation' && String(k.filtre.__sel).includes('kvalifikator'));
  // Opstarten henter kun relationens id oveni — ejerperioderne venter til kortet (#658).
  expect(String(personRelationer?.filtre.__sel).split(',')).toContain('id');
  expect(String(personRelationer?.filtre.__sel)).not.toContain('ejerperiode');
  mock.laesninger = [];

  const geo = await loadGeo();
  expect(mock.laesninger.filter((k) => k.tabel === 'relation').map((k) => String(k.filtre.__sel)))
    .toEqual([expect.stringContaining('ejerperiode_type')]);
  expect(mock.laesninger.find((k) => k.tabel === 'fact')?.filtre.__sel).toBe('id,subjekt_type,subjekt_id,faktatype,sted_id');
  expect(mock.laesninger.find((k) => k.tabel === 'conclusion')?.ids).toEqual(['12', '14']);
  expect(mock.laesninger.find((k) => k.tabel === 'fact_steddetalje')?.ids).toEqual(['11', '12', '14']);
  expect(geo.byPerson['1']).toMatchObject([
    { kind: 'fødsel', placeId: '100', detalje: 'koret' },
    { kind: 'dåb', placeId: '100', detalje: null },
    { kind: 'vielse', placeId: '100', detalje: 'Gravkapellet' },
  ]);
  expect(geo.points.map((p) => [p.kind, p.aar.map((s) => s.fra)])).toEqual([
    ['estate', [1710]], ['fødsel', [1700]], ['dåb', []], ['vielse', [1720]],
  ]);
  expect(geo.byEstate['31'].aarUfuldstaendig).toBe(false);
  expect(geo.byPerson['2']).toBeUndefined();

  mock.fejlGeoDato = true;
  // loadGeo er memoiseret pr. indlæsning, så hvert forsøg her bruger en frisk indlæsning.
  const fallback = await (await loadFromSupabase()).loadGeo();
  expect(fallback.points.find((p) => p.kind === 'vielse')?.aar).toEqual([]);
  expect(fallback.points.find((p) => p.kind === 'fødsel')?.aar[0]?.fra).toBe(1700);
  expect(console.warn).toHaveBeenCalledWith(expect.stringContaining('Begivenhedsdatoer'), expect.anything());

  // Fejler ejerperioderne, mister godset kun sine årstal; kortet bygges stadig.
  mock.fejlGeoDato = false;
  mock.fejlEjerskab = true;
  const udenEjerskaber = await (await loadFromSupabase()).loadGeo();
  expect(udenEjerskaber.byEstate['31']).toMatchObject({ aar: [] });
  expect(console.warn).toHaveBeenCalledWith(expect.stringContaining('Ejerskaber'), expect.anything());
});

// ---------- lokal kopi, opgave 1: klientvalg, mærker, degradering, delte løfter ----------

type DeltKlient = { from: (t: string) => unknown; rpc: (fn: string, a?: unknown) => Promise<unknown> };
const delt = () => supabase as unknown as DeltKlient;
const enPerson = () => [{ id: 1, visning_navn: 'Rod', visning_foedt: '1600', visning_doed: null, privat: false }];

test('klient-parameteren bruges til alle kald; den delte klient kaldes ikke', async () => {
  mock.rows.person = enPerson();
  const { from, rpc } = delt();
  const eget = { ...delt(), from: jest.fn(from), rpc: jest.fn(rpc) };
  const deltFrom = jest.spyOn(delt(), 'from');
  const deltRpc = jest.spyOn(delt(), 'rpc');
  const r = await loadFromSupabase({ klient: eget as never });
  expect(r.db.persons.length).toBe(1);
  expect(eget.from).toHaveBeenCalled();
  expect(eget.rpc).toHaveBeenCalled();
  expect(deltFrom).not.toHaveBeenCalled();
  expect(deltRpc).not.toHaveBeenCalled();
});

test('sessionsloes er sand kun med den sessionsløse klient', async () => {
  mock.rows.person = enPerson();
  expect((await loadFromSupabase()).sessionsloes).toBe(false);
  expect((await loadFromSupabase({ klient: sessionsloesKlient() as never })).sessionsloes).toBe(true);
  expect((await loadFromSupabase({ klient: { ...delt() } as never })).sessionsloes).toBe(false);
});

test('raaPersonFlag bevarer null', async () => {
  mock.rows.person = [
    { id: 1, visning_navn: 'A', visning_foedt: '1600', privat: null, levende: null },
    { id: 2, visning_navn: 'B', visning_foedt: '1601', privat: false, levende: true },
    { id: 3, visning_navn: 'C', visning_foedt: '1602', privat: true, levende: false },
  ];
  const r = await loadFromSupabase({ includePrivat: true });
  expect(r.raaPersonFlag).toEqual([
    { id: '1', levende: null, privat: null },
    { id: '2', levende: true, privat: false },
    { id: '3', levende: false, privat: true },
  ]);
});

test('includePrivat: en offentlig person får sine private forældre i modellen', async () => {
  mock.rows.person = [
    { id: 1, visning_navn: 'Barn', visning_foedt: '1700', privat: false, levende: false },
    { id: 2, visning_navn: 'Far', visning_foedt: '1670', privat: true, levende: false, koen: 'm' },
    { id: 3, visning_navn: 'Mor', visning_foedt: '1675', privat: true, levende: false, koen: 'k' },
  ];
  mock.rows.family_member = [
    { family_id: 9, person_id: 1, rolle: 'barn', ordinal: 1, konfidens: 'sikker' },
    { family_id: 9, person_id: 2, rolle: 'partner', ordinal: 1, konfidens: null },
    { family_id: 9, person_id: 3, rolle: 'partner', ordinal: 1, konfidens: null },
  ];
  const model = buildModel((await loadFromSupabase({ includePrivat: true })).db);
  expect([...(model.indexes.parentsByChild['1'] ?? [])].sort()).toEqual(['2', '3']);
  expect(model.byId['2']).toMatchObject({ name: 'Far', privat: true });
});

const medHaendelserOk = () => ({
  ...delt(),
  rpc: async (fn: string, a?: unknown) => (fn === 'public_haendelse_feed'
    ? { data: { rows: [], narrativer: [], sources: [], naeste: null }, error: null } : delt().rpc(fn, a)),
});

test('en fejlet hændelseshentning giver degraderet.haendelser true og tom samling', async () => {
  mock.rows.person = enPerson();
  const eget = { ...delt(), rpc: async (fn: string, a?: unknown) => (fn === 'public_haendelse_feed'
    ? { data: null, error: { code: '57014' } } : delt().rpc(fn, a)) };
  const r = await loadFromSupabase({ klient: eget as never });
  expect(r.degraderet).toEqual({ haendelser: true, historier: false, livsdatoer: false, pins: false });
  expect(r.haendelserBy).toEqual({});
});

test('uden fejl er alle degraderet-flag falske', async () => {
  mock.rows.person = enPerson();
  const r = await loadFromSupabase({ klient: medHaendelserOk() as never });
  expect(r.degraderet).toEqual({ haendelser: false, historier: false, livsdatoer: false, pins: false });
});

test.each([
  ['story', 'historier'],
  ['feed_pin', 'pins'],
  ['fact', 'livsdatoer'],
] as const)('en fejlet %s-hentning sætter degraderet.%s og kun det flag', async (tabel, flag) => {
  mock.rows.person = enPerson();
  mock.fejlTabeller.add(tabel);
  const r = await loadFromSupabase({ klient: medHaendelserOk() as never });
  expect(r.degraderet).toEqual({ haendelser: false, historier: false, livsdatoer: false, pins: false, [flag]: true });
});

const bioKlient = (kald: string[], opts: { fejl: () => boolean }) => ({
  ...delt(),
  rpc: async (fn: string, a?: unknown) => {
    kald.push(fn);
    if (fn === 'narrative_record_contract_version') return opts.fejl() ? { data: null, error: { code: '57014' } } : { data: 2, error: null };
    if (fn === 'public_person_bio_source_versions_v2') return { data: [], error: null };
    return delt().rpc(fn, a);
  },
});

test('loadBios kaldt to gange → ét RPC-forløb', async () => {
  mock.rows.person = enPerson();
  const kald: string[] = [];
  const r = await loadFromSupabase({ klient: bioKlient(kald, { fejl: () => false }) as never });
  const a = r.loadBios();
  expect(r.loadBios()).toBe(a);
  await a;
  expect(r.loadBios()).toBe(a);
  expect(kald.filter((f) => f === 'narrative_record_contract_version')).toHaveLength(1);
  expect(kald.filter((f) => f === 'public_person_bio_source_versions_v2')).toHaveLength(1);
});

test('loadBios nulstiller memoiseringen ved afvisning, så et nyt forsøg kan lykkes', async () => {
  mock.rows.person = enPerson();
  let fejl = true;
  const r = await loadFromSupabase({ klient: bioKlient([], { fejl: () => fejl }) as never });
  const foerste = r.loadBios();
  await expect(foerste).rejects.toBeTruthy();
  fejl = false;
  const andet = r.loadBios();
  expect(andet).not.toBe(foerste);
  await expect(andet).resolves.toEqual({ bioBy: {}, komplet: true, hentede: ['1'] });
  expect(r.loadBios()).toBe(andet);
});

test('loadGeo deler ét løfte og nulstilles ved afvisning', async () => {
  mock.rows.person = enPerson();
  mock.rows.place = [{ id: 100, navn: 'Testrup', lat: 55, lon: 10, type: 'bygning' }];
  const r = await loadFromSupabase();
  mock.fejlTabeller.add('place');
  const foerste = r.loadGeo();
  expect(r.loadGeo()).toBe(foerste);
  await expect(foerste).rejects.toBeTruthy();
  mock.fejlTabeller.delete('place');
  const andet = r.loadGeo();
  expect(andet).not.toBe(foerste);
  await expect(andet).resolves.toBeTruthy();
  expect(r.loadGeo()).toBe(andet);
});
