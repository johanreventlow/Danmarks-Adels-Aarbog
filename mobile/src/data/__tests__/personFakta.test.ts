// Paritetsplanens batch 7: fakta med kilde pr. udgave på personskærmen. Eksemplet er den foldede person 446
// (DAA 2018-20) = 1337 (DAA 1939): rækkerne skal være præcis dem, web's byggUdgaveFakta giver for samme input.
import {
  buildModel, byggUdgaveFakta, SLUKKET_ENIGHED, type PublicPersonFactRow, type RawLineageContext,
} from '@daa/core';
import { byggFaktaInput, FAKTA_BID, hentFaktaRaekker, hentEgneKilder, hentPersonFakta } from '../personFakta';
import { byggPersonUdgave } from '../personUdgave';
import type { Model, RawExtId, RawSource } from '../types';
import { byggUdgaveLag } from '../udgaveLag';

const sources: RawSource[] = [
  { id: 1, slags: 'DAA-udgave', titel: 'Danmarks Adels Aarbog 1939', udgave: 'DAA 1939', aar: 1939, ekstern: null },
  { id: 2, slags: 'DAA-udgave', titel: 'Danmarks Adels Aarbog 2018-20', udgave: 'DAA 2018-20', aar: 2018, ekstern: null },
];
const lineageRows: RawLineageContext[] = [{ id: 50, source_id: 2, kode: 'V', navn: 'Den grevelige Linje af 1673', slaegt_id: 1 }];
const schemeRows = { schemes: [], entries: [], mappings: [] };
const extIds: RawExtId[] = [
  { person_id: 446, source_id: 2, linje: 'V', nr: 148, provenance: 'placement' },
  { person_id: 1337, source_id: 1, linje: 'IV', nr: 3, provenance: 'placement' },
];
const db = { persons: [{ id: '446', name: 'A', born: 1900, died: null, years: '1900', title: '', bio: '', privat: false }], unions: [], parentChild: [] };
const model: Model = { ...buildModel(db), ...byggUdgaveLag({ extIds, sources, lineageRows, schemeRows }, { '1337': '446' }) };
const mergedFrom = [{ personId: '1337' }] as never;

const INGEN = { fritekstKilde: {}, egneUdenKilde: new Set<string>(), fejlet: false };
let next = 1;
const row = (o: Partial<PublicPersonFactRow>): PublicPersonFactRow => {
  const id = next++;
  return {
    person_id: 446, fact_id: id, faktatype: 'død', conclusion_status: 'afklaret', assertion_id: id, chosen: true,
    vaerdi_tekst: null, date_raw: '1850', date_min: null, date_max: null, date_qualifier: null, date_certainty: null,
    source_id: 2, source_label: 'DAA 2018-20', side: null, record_ref: null, record_label: null, citation_label: null,
    ...o,
  };
};
const ROWS: PublicPersonFactRow[] = [
  row({ faktatype: 'fødsel', date_raw: '12.3.1780' }),
  row({ faktatype: 'død', date_raw: '1850' }),
  row({ person_id: 1337, faktatype: 'fødsel', date_raw: '12.3.1781', source_id: 1, source_label: 'DAA 1939' }),
  row({ person_id: 1337, faktatype: 'dåb', date_raw: '20.3.1781', source_id: 1, source_label: 'DAA 1939' }),
  // Redaktørens faktum uden bogkilde: fritekstkilden hentes fra citation.
  row({ faktatype: 'titel', vaerdi_tekst: 'Kammerherre', date_raw: null, source_id: null, source_label: null }),
];

type Kald = { rpc: number[][]; assertion: number[][]; assertionSelect?: string; factSelect?: string };
type FakeOpts = {
  rpc?: 'fejl' | 'kast' | PublicPersonFactRow[]; assertion?: 'fejl' | 'kast' | 'ikke en liste' | unknown[];
  fejlFraKald?: number; // assertion fejler fra og med dette kald (bidderne)
  fact?: 'fejl' | 'kast' | 'udenNot' | unknown[]; detalje?: 'fejl' | unknown[]; place?: 'fejl' | 'kast' | unknown[];
};
const egen = (id: number, citation: unknown[] = []) => ({ id, uforanderlig: false, citation });
const importeret = (id: number, citation: unknown[] = []) => ({ id, uforanderlig: true, citation });
const note = (citat_tekst: string | null, source_id: number | null = null) => ({ citat_tekst, source_id });
// En påstand uden kilde og bogpost.
const udenKilde = (assertion_id: number, o: Partial<PublicPersonFactRow> = {}) =>
  row({ assertion_id, faktatype: 'titel', vaerdi_tekst: 'x', date_raw: null, source_id: null, source_label: null, ...o });

function fakeSb(o: FakeOpts = {}) {
  const kald: Kald = { rpc: [], assertion: [] };
  const sb = {
    rpc: async (navn: string, args: { p_person_ids: number[] }) => {
      expect(navn).toBe('public_person_facts');
      kald.rpc.push(args.p_person_ids);
      if (o.rpc === 'kast') throw new Error('netfejl');
      if (o.rpc === 'fejl') return { data: null, error: { code: '57014', message: 'statement timeout' } };
      const ids = new Set(args.p_person_ids.map(String));
      return { data: (o.rpc ?? ROWS).filter((r) => ids.has(String(r.person_id))), error: null };
    },
    from: (tabel: string) => {
      if (tabel === 'fact') {
        // #687: stederne — samme kæde som web (select/eq/in/not)
        const f: Record<string, unknown> = {
          select: (s: string) => { kald.factSelect = s; return f; },
          eq: () => f,
          in: () => f,
          not: async () => {
            if (o.fact === 'kast') throw new Error('netfejl');
            if (o.fact === 'fejl') return { data: null, error: { code: '57014', message: 'statement timeout' } };
            return { data: o.fact ?? [], error: null };
          },
        };
        if (o.fact === 'udenNot') delete f.not;
        return f;
      }
      if (tabel === 'fact_steddetalje') {
        const d: Record<string, unknown> = {
          select: () => d, in: () => d, order: () => d,
          range: async () => (o.detalje === 'fejl' ? { data: null, error: { message: 'nej' } } : { data: o.detalje ?? [], error: null }),
        };
        return d;
      }
      if (tabel === 'place') {
        const p: Record<string, unknown> = {
          select: () => p,
          in: async () => {
            if (o.place === 'kast') throw new Error('netfejl');
            if (o.place === 'fejl') return { data: null, error: { message: 'nej' } };
            return { data: o.place ?? [], error: null };
          },
        };
        return p;
      }
      expect(tabel).toBe('assertion');
      const b: Record<string, unknown> = {
        select: (s: string) => { kald.assertionSelect = s; return b; },
        in: async (_k: string, ids: number[]) => {
          kald.assertion.push(ids);
          if (o.assertion === 'kast') throw new Error('netfejl');
          if (o.assertion === 'fejl' || (o.fejlFraKald && kald.assertion.length >= o.fejlFraKald)) return { data: null, error: { message: 'nej' } };
          if (o.assertion === 'ikke en liste') return { data: null, error: null };
          return { data: o.assertion ?? ids.map((id) => egen(id, [note('Rigsarkivet, kammerherreudnævnelse')])), error: null };
        },
      };
      return b;
    },
  };
  return { sb: sb as never, kald };
}

describe('hentPersonFakta', () => {
  test('alle medlems-id\'er i ét kald (få id\'er), fritekstkilden for redaktørens faktum', async () => {
    const { sb, kald } = fakeSb();
    const r = await hentPersonFakta(sb, '446', mergedFrom, model);
    expect(r.fejl).toBe(false);
    expect(kald.rpc).toEqual([[446, 1337]]);
    expect(r.input!.rows).toHaveLength(ROWS.length);
    expect(r.input!.fritekstKilde).toEqual({ [String(ROWS[4].assertion_id)]: ['Rigsarkivet, kammerherreudnævnelse'] });
  });

  test('rækkerne er de samme som byggUdgaveFakta giver på web for samme person og udgave', async () => {
    const { sb } = fakeSb();
    const r = await hentPersonFakta(sb, '446', mergedFrom, model);
    const web = (valgt: string | null) => byggUdgaveFakta({
      rows: ROWS, udgaver: model.udgaver ?? [], udgaveForPersonRaekke: model.udgaveForPersonRaekke ?? {},
      fritekstKilde: { [String(ROWS[4].assertion_id)]: ['Rigsarkivet, kammerherreudnævnelse'] }, slukketEnighed: SLUKKET_ENIGHED,
      egneUdenKilde: new Set([String(ROWS[4].assertion_id)]),
    }, valgt);
    const basis = { bioVersions: [], fallbackBio: '', fallbackKilder: [], faktaInput: r.input };
    const ny = byggPersonUdgave(model, '446', { ...basis, valgtUdgaveId: null });
    expect(ny.valgtUdgave).toBe('2');
    expect(ny.faktaVisning).toEqual(web('2'));
    expect(ny.faktaVisning!.linjer.length).toBeGreaterThan(0);
    const gammel = byggPersonUdgave(model, '446', { ...basis, valgtUdgaveId: '1' });
    expect(gammel.faktaVisning).toEqual(web('1'));
  });

  test('få id\'er pr. kald: højst FAKTA_BID', async () => {
    const { sb, kald } = fakeSb({ rpc: [] });
    const ids = Array.from({ length: 45 }, (_, i) => String(i + 1));
    expect(await hentFaktaRaekker(sb, ids)).toEqual([]);
    expect(kald.rpc.map((b) => b.length)).toEqual([FAKTA_BID, FAKTA_BID, 5]);
    expect(FAKTA_BID).toBeLessThanOrEqual(20);
  });

  test.each(['fejl', 'kast'] as const)('RPC\'en fejler (%s) → fejl, ingen fakta', async (art) => {
    const { sb } = fakeSb({ rpc: art });
    expect(await hentPersonFakta(sb, '446', mergedFrom, model)).toEqual({ input: null, fejl: true });
  });

  test('ingen klient (offline) → fejl', async () => {
    expect(await hentPersonFakta(null, '446', mergedFrom, model)).toEqual({ input: null, fejl: true });
  });

  describe('stedForFakta (#687)', () => {
    const FACT = [{ id: ROWS[1].fact_id, sted_id: 3, place: { navn: 'Testrup Kirke', type: 'bygning' } }, { id: 99, sted_id: 4, place: null }];
    const DETALJE = [{ fact_id: ROWS[1].fact_id, detalje: 'koret' }];
    const forventet = { [String(ROWS[1].fact_id)]: { stedId: 3, navn: 'Testrup Kirke', detalje: 'koret' } };

    test('henter steder og detaljer med samme select-streng som web, og linjen får stedet', async () => {
      const { sb, kald } = fakeSb({ fact: FACT, detalje: DETALJE });
      const r = await hentPersonFakta(sb, '446', mergedFrom, model);
      expect(kald.factSelect).toBe('id,sted_id,faktatype,place:sted_id(navn,type,parent_id)');
      expect(r.fejl).toBe(false);
      expect(r.input!.stedForFakta).toEqual(forventet);
      const v = byggUdgaveFakta(r.input!, '2');
      expect(v.linjer.find((l) => l.faktatype === 'død')?.sted).toBe('Testrup Kirke (koret)');
    });

    test.each(['fejl', 'kast', 'udenNot'] as const)('fact-opslaget fejler (%s) → {}, og fakta står stadig', async (art) => {
      const { sb } = fakeSb({ fact: art });
      const r = await hentPersonFakta(sb, '446', mergedFrom, model);
      expect(r.fejl).toBe(false);
      expect(r.input!.stedForFakta).toEqual({});
    });

    const TO = [
      { id: 1, sted_id: 3, faktatype: 'død', place: { navn: 'Testrup', type: 'by', parent_id: 20 } },
      { id: 2, sted_id: 4, faktatype: 'død', place: { navn: 'Nedby', type: 'by', parent_id: 21 } },
    ];
    test('#731: to steder af samme type giver forfaedre fra place-opslaget', async () => {
      const { sb } = fakeSb({ fact: TO, place: [{ id: 20, parent_id: 30 }, { id: 21, parent_id: 30 }, { id: 30, parent_id: null }] });
      const r = await hentPersonFakta(sb, '446', mergedFrom, model);
      expect(r.input!.stedForFakta?.['1'].forfaedre).toEqual([20, 30]);
      expect(r.input!.stedForFakta?.['2'].forfaedre).toEqual([21, 30]);
    });

    test.each(['fejl', 'kast'] as const)('#731: place-opslaget fejler (%s) → stederne med kaedeUkendt, ikke {}', async (art) => {
      const { sb } = fakeSb({ fact: TO, place: art });
      const r = await hentPersonFakta(sb, '446', mergedFrom, model);
      expect(r.fejl).toBe(false);
      expect(r.input!.stedForFakta).toEqual({
        '1': { stedId: 3, navn: 'Testrup', detalje: null, faktatype: 'død', parentId: 20, kaedeUkendt: true },
        '2': { stedId: 4, navn: 'Nedby', detalje: null, faktatype: 'død', parentId: 21, kaedeUkendt: true },
      });
    });

    test('fejl i detaljeopslaget giver steder uden detalje', async () => {
      const { sb } = fakeSb({ fact: FACT, detalje: 'fejl' });
      const r = await hentPersonFakta(sb, '446', mergedFrom, model);
      expect(r.input!.stedForFakta).toEqual({ [String(ROWS[1].fact_id)]: { stedId: 3, navn: 'Testrup Kirke', detalje: null } });
    });
  });

  test('byggFaktaInput har samme felter som på web', () => {
    const felter = { rows: ROWS, udgaver: model.udgaver, udgaveForPersonRaekke: model.udgaveForPersonRaekke, fritekstKilde: {}, slukketEnighed: SLUKKET_ENIGHED };
    expect(byggFaktaInput(ROWS, model, INGEN)).toStrictEqual({ ...felter, egneUdenKilde: new Set() });
    expect(byggFaktaInput(ROWS, model, { ...INGEN, fejlet: true })).toStrictEqual({ ...felter, egneUdenKilde: new Set(), kildeopslagFejlet: true });
  });
});

// #552 (spec 2026-12-23 §6.1): samme navne og svar som web's prøver (personDetail.udgaver.test.ts).
describe('hentEgneKilder: hvem har skrevet en oplysning', () => {
  const hent = async (rows: PublicPersonFactRow[], o: FakeOpts = {}) => {
    const { sb, kald } = fakeSb(o);
    return { kilder: await hentEgneKilder(sb, rows), kald };
  };

  test('uforanderlig_false_er_egen', async () => {
    const { kilder, kald } = await hent(
      [udenKilde(10), udenKilde(11, { source_id: 1 }), udenKilde(12, { record_ref: 'r1' })],
      { assertion: [egen(10, [note('Redaktørens tekst'), note('  '), note(null), note('Note til redaktionen', 5)])] });
    expect(kald.assertionSelect).toBe('id,uforanderlig,citation(citat_tekst,source_id)');
    expect(kald.assertion).toEqual([[10]]);
    expect(kilder).toEqual({ fritekstKilde: { '10': ['Redaktørens tekst'] }, egneUdenKilde: new Set(['10']), fejlet: false });
  });

  test('import_er_ikke_egen', async () => {
    const { kilder } = await hent([udenKilde(10), udenKilde(11)],
      { assertion: [importeret(10, [note('Importens tekst')]), { id: 11, uforanderlig: null, citation: null }] });
    expect([...kilder.egneUdenKilde]).toEqual([]);
    expect(kilder.fritekstKilde).toEqual({ '10': ['Importens tekst'] });
  });

  test('ikke_valgt_med', async () => {
    const { kilder, kald } = await hent([udenKilde(10, { chosen: false }), udenKilde(11, { chosen: false })],
      { assertion: [egen(10, [note('Kirkebogen')]), importeret(11, [note('Importens tekst')])] });
    expect(kald.assertion).toEqual([[10, 11]]);
    expect([...kilder.egneUdenKilde]).toEqual(['10']);
    expect(kilder.fritekstKilde).toEqual({ '10': ['Kirkebogen'] });
  });

  test('ikke_valgt_navn_ikke_med', async () => {
    const rows = [...['navn', 'fødenavn', 'tilnavn'].map((faktatype, i) => udenKilde(10 + i, { faktatype, chosen: false })),
      udenKilde(20, { faktatype: 'navn' })];
    const { kilder } = await hent(rows, { assertion: [10, 11, 12, 20].map((id) => egen(id, [note('Kirkebogen')])) });
    expect(kilder.fritekstKilde).toEqual({ '20': ['Kirkebogen'] });
    expect([...kilder.egneUdenKilde]).toEqual(['10', '11', '12', '20']);
  });

  test('paastand_uden_citation er stadig egen', async () => {
    const { kilder } = await hent([udenKilde(10)], { assertion: [egen(10)] });
    expect([...kilder.egneUdenKilde]).toEqual(['10']);
    expect(kilder.fritekstKilde).toEqual({});
  });

  test('ingen_uden_kilde_intet_opslag', async () => {
    const rows = [udenKilde(10, { source_id: 1 }), udenKilde(11, { record_ref: 'r1' }),
      udenKilde(12, { faktatype: 'forældrefamilie' }), udenKilde(13, { faktatype: 'forældre_ukendt' })];
    const { kilder, kald } = await hent(rows);
    expect(kald.assertion).toEqual([]);
    expect(kilder).toEqual({ fritekstKilde: {}, egneUdenKilde: new Set(), fejlet: false });
  });

  test.each(['fejl', 'kast', 'ikke en liste'] as const)('fejl_giver_flag, og fakta står stadig (%s)', async (art) => {
    const { sb } = fakeSb({ assertion: art });
    const r = await hentPersonFakta(sb, '446', mergedFrom, model);
    expect(r.fejl).toBe(false);
    expect(r.input!.rows).toHaveLength(ROWS.length);
    expect(r.input!.fritekstKilde).toEqual({});
    expect([...r.input!.egneUdenKilde!]).toEqual([]);
    expect(r.input!.kildeopslagFejlet).toBe(true);
  });

  test('bidder: mange påstande deles, og fejler én, er hele opslaget fejlet', async () => {
    const rows = Array.from({ length: 450 }, (_, i) => udenKilde(i + 1));
    const alle = await hent(rows);
    expect(alle.kald.assertion.map((b) => b.length)).toEqual([200, 200, 50]);
    expect(alle.kilder.egneUdenKilde.size).toBe(450);
    const fejlet = await hent(rows, { fejlFraKald: 2 });
    expect(fejlet.kilder).toEqual({ fritekstKilde: {}, egneUdenKilde: new Set(), fejlet: true });
  });

  // Mobilen har ingen cache: et fejlet svar huskes ikke, så næste besøg spørger igen.
  test('fejl_gemmes_ikke', async () => {
    const o: FakeOpts = { assertion: 'fejl' };
    const { sb, kald } = fakeSb(o);
    expect((await hentPersonFakta(sb, '446', mergedFrom, model)).input!.kildeopslagFejlet).toBe(true);
    o.assertion = undefined;
    const igen = (await hentPersonFakta(sb, '446', mergedFrom, model)).input!;
    expect('kildeopslagFejlet' in igen).toBe(false);
    expect(igen.egneUdenKilde!.has(String(ROWS[4].assertion_id))).toBe(true);
    expect(kald.assertion).toHaveLength(2);
  });
});

describe('udgavevælgeren (batch 7)', () => {
  const basis = { bioVersions: [], valgtUdgaveId: null, fallbackBio: '', fallbackKilder: [] };
  test('med fakta: udgaverne med fakta (som web)', () => {
    const kun2018 = byggFaktaInput(ROWS.filter((r) => r.person_id === 446), model, INGEN);
    expect(byggPersonUdgave(model, '446', { ...basis, faktaInput: kun2018 }).vaelger.chips.map((c) => c.label)).toEqual(['DAA 2018-20']);
    expect(byggPersonUdgave(model, '446', { ...basis, faktaInput: byggFaktaInput(ROWS, model, INGEN) }).vaelger.chips.map((c) => c.label))
      .toEqual(['DAA 2018-20', 'DAA 1939']);
  });
  test('før fakta er hentet (eller ved fejl): udgaverne med en bogpost', () => {
    const v = byggPersonUdgave(model, '446', { ...basis, faktaInput: null });
    expect(v.vaelger.chips.map((c) => c.label)).toEqual(['DAA 2018-20', 'DAA 1939']);
    expect(v.faktaVisning).toBeNull();
  });
});
