// Paritetsplanens batch 6: ⚭-datoer på mobilen. Hentningen deler id-listerne i bidder à højst 200 (gæsteloftet),
// og enhver fejl i kæden giver ingen ⚭ frem for en fejlet skærm.
import { buildModel, familieIderForPerson, vielseVisningPrAegtefaelle, type Db } from '@daa/core';
import { hentParKilder, hentVielsesDatoer, hentVielsesSteder, vielsesFamilier, VIELSE_BID } from '../vielser';

type Rows = Record<string, unknown[] | 'fejl' | 'kast'>;
// Filtrerer på .in()-listen (som PostgREST), så hver bid kun får sine egne rækker.
function fakeSb(byTable: Rows) {
  const inStoerrelser: Record<string, number[]> = {};
  const sb = {
    from: (table: string) => {
      let filter: { kol: string; vals: Set<string> } | null = null;
      const b: Record<string, unknown> = {
        select: () => b,
        eq: () => b,
        not: () => b,
        in: (kol: string, vals: unknown[]) => {
          if (kol !== 'status') {
            (inStoerrelser[table] ??= []).push(vals.length);
            filter = { kol, vals: new Set(vals.map(String)) };
          }
          return b;
        },
        order: () => b,
        then: (res: (v: unknown) => unknown) => {
          const r = byTable[table];
          if (r === 'fejl' || r === 'kast') return res({ data: null, error: { message: 'nede' } });
          const f = filter;
          return res({ data: (r ?? []).filter((x) => !f || f.vals.has(String((x as Record<string, unknown>)[f.kol]))), error: null });
        },
        range: async (from: number) => {
          const r = byTable[table];
          if (r === 'kast') throw new Error('netfejl');
          if (r === 'fejl') return { data: null, error: { code: '57014', message: 'statement timeout' } };
          const f = filter;
          const rows = (r ?? []).filter((x) => !f || f.vals.has(String((x as Record<string, unknown>)[f.kol])));
          return { data: from === 0 ? rows : [], error: null };
        },
      };
      return b;
    },
  };
  return { sb: sb as never, inStoerrelser };
}

const fam = (n: number) => Array.from({ length: n }, (_, i) => String(1000 + i));

describe('hentVielsesDatoer', () => {
  test('kæden giver færdig tekst pr. familie, den mest præcise vinder', async () => {
    const { sb } = fakeSb({
      fact: [{ id: 1, subjekt_id: 100 }, { id: 2, subjekt_id: 100 }],
      conclusion: [{ target_id: 1, valgt_assertion_id: 11 }, { target_id: 2, valgt_assertion_id: 12 }],
      assertion: [
        { id: 11, date_min: '1667-01-01', date_max: '1667-12-31', date_qualifier: null, date_raw: '1667' },
        { id: 12, date_min: '1667-07-21', date_max: '1667-07-21', date_qualifier: null, date_raw: '21.7.1667' },
      ],
    });
    expect(await hentVielsesDatoer(sb, ['100'])).toEqual({ '100': '⚭ 21. juli 1667' });
  });

  test('hver id-liste deles i bidder à højst 200', async () => {
    expect(VIELSE_BID).toBeLessThanOrEqual(200);
    const facts = Array.from({ length: 450 }, (_, i) => ({ id: i + 1, subjekt_id: 1000 + i }));
    const { sb, inStoerrelser } = fakeSb({
      fact: facts,
      conclusion: facts.map((f) => ({ target_id: f.id, valgt_assertion_id: 5000 + f.id })),
      assertion: facts.map((f) => ({ id: 5000 + f.id, date_min: '1700-01-01', date_max: '1700-12-31' })),
    });
    const ud = await hentVielsesDatoer(sb, fam(450));
    expect(Object.keys(ud)).toHaveLength(450);
    for (const t of ['fact', 'conclusion', 'assertion']) {
      expect(inStoerrelser[t].length).toBeGreaterThan(1);
      expect(Math.max(...inStoerrelser[t])).toBeLessThanOrEqual(200);
      expect(inStoerrelser[t].reduce((a, b) => a + b, 0)).toBe(450);
    }
  });

  test.each(['fejl', 'kast'] as const)('kæden brister (%s) → ingen ⚭', async (art) => {
    for (const t of ['fact', 'conclusion', 'assertion']) {
      const { sb } = fakeSb({
        fact: [{ id: 1, subjekt_id: 100 }], conclusion: [{ target_id: 1, valgt_assertion_id: 11 }],
        assertion: [{ id: 11, date_min: '1667-07-21', date_max: '1667-07-21' }], [t]: art,
      });
      expect(await hentVielsesDatoer(sb, ['100'])).toEqual({});
    }
  });

  test('ingen klient (offline) eller ingen familier → ingen kald, ingen ⚭', async () => {
    expect(await hentVielsesDatoer(null, ['100'])).toEqual({});
    const { sb, inStoerrelser } = fakeSb({});
    expect(await hentVielsesDatoer(sb, [])).toEqual({});
    expect(inStoerrelser).toEqual({});
  });
});

describe('vielse pr. ægtefælle', () => {
  const P = (id: string) => ({ id, name: id, born: null, died: null, years: '', title: '', bio: '', privat: false, koen: null });
  const db: Db = {
    persons: [P('A'), P('B'), P('C')],
    unions: [
      { id: 'f1', p1: 'A', p2: 'B', p2_name: null, year: null },
      { id: 'f2', p1: 'A', p2: 'B', p2_name: null, year: null }, // samme par i en anden udgave
      { id: 'f3', p1: 'A', p2: 'C', p2_name: null, year: null },
    ],
    parentChild: [],
  };
  const m = buildModel(db);

  test('personens familier og den mest præcise dato pr. ægtefælle', () => {
    expect(vielsesFamilier(m.indexes, 'A')).toEqual(['1', '2', '3']);
    const ud = vielseVisningPrAegtefaelle(familieIderForPerson(m.indexes, 'A').aegteskaber,
      { '1': '⚭ 1667', '2': '⚭ 21. juli 1667', '3': '⚭ ca. 1690' }, {}, []);
    expect(ud).toEqual({ B: { familyId: '2', tekst: '⚭ 21. juli 1667', noter: [] }, C: { tekst: '⚭ ca. 1690', noter: [] } });
  });
});

// #737: vielsesstedet og kilderne (assertion → citation), i bidder à højst 200.
describe('hentVielsesSteder', () => {
  const stedFact = (id: number, fam: number, stedId: number, navn: string, parent: number | null = null) =>
    ({ id, subjekt_id: fam, sted_id: stedId, faktatype: 'vielse', place: { navn, type: 'by', parent_id: parent } });
  const grundlag = (): Rows => ({
    fact: [stedFact(1, 100, 10, 'Gammelby'), stedFact(2, 200, 11, 'Nyby')],
    assertion: [{ id: 21, target_id: 1 }, { id: 22, target_id: 2 }],
    citation: [{ id: 1, assertion_id: 21, source_id: 7 }, { id: 2, assertion_id: 22, source_id: 8 }],
    place: [{ id: 10, parent_id: null }, { id: 11, parent_id: null }],
  });

  test('sted og kilder pr. familie', async () => {
    const { sb } = fakeSb(grundlag());
    const ud = await hentVielsesSteder(sb, ['100', '200']);
    expect(ud['100'].sted).toMatchObject({ stedId: 10, navn: 'Gammelby' });
    expect(ud['100'].kilder).toEqual(['7']);
    expect(ud['200'].kilder).toEqual(['8']);
  });

  test('hver id-liste deles i bidder à højst 200', async () => {
    const facts = Array.from({ length: 450 }, (_, i) => stedFact(i + 1, 1000 + i, 10, 'By'));
    const { sb, inStoerrelser } = fakeSb({
      fact: facts, assertion: facts.map((f) => ({ id: 5000 + f.id, target_id: f.id })),
      citation: facts.map((f) => ({ id: f.id, assertion_id: 5000 + f.id, source_id: 7 })),
    });
    expect(Object.keys(await hentVielsesSteder(sb, fam(450)))).toHaveLength(450);
    for (const t of ['fact', 'assertion', 'citation']) {
      expect(Math.max(...inStoerrelser[t])).toBeLessThanOrEqual(200);
      expect(inStoerrelser[t].reduce((a, b) => a + b, 0)).toBe(450);
    }
  });

  test('fejl i kilder eller forælderkæde: sted bevares, uden kilder / med ukendt kæde', async () => {
    const r = grundlag();
    r.fact = [stedFact(1, 100, 10, 'Gammelby', 99), stedFact(2, 200, 11, 'Nyby', 98)];
    const { sb } = fakeSb({ ...r, citation: 'fejl', place: 'fejl' });
    const ud = await hentVielsesSteder(sb, ['100', '200']);
    expect(ud['100'].kilder).toEqual([]);
    expect(ud['100'].sted.kaedeUkendt).toBe(true);
  });

  test.each(['fejl', 'kast'] as const)('fejl i stedopslaget (%s), ingen klient eller ingen familier → {}', async (art) => {
    expect(await hentVielsesSteder(fakeSb({ ...grundlag(), fact: art }).sb, ['100'])).toEqual({});
    expect(await hentVielsesSteder(null, ['100'])).toEqual({});
    expect(await hentVielsesSteder(fakeSb({}).sb, [])).toEqual({});
  });
});

describe('hentParKilder', () => {
  const data = {
    fact: [{ id: 1, subjekt_id: 100, faktatype: 'vielse' }, { id: 2, subjekt_id: 100, faktatype: 'skilsmisse' }],
    conclusion: [{ target_id: 1, valgt_assertion_id: 11 }, { target_id: 2, valgt_assertion_id: 12 }],
    assertion: [{ id: 11, target_id: 1 }, { id: 12, target_id: 2 }],
    citation: [{ assertion_id: 11, source_id: 1 }, { assertion_id: 12, source_id: 3 }],
  };
  test('kilderne for den valgte påstand pr. familie og type; fejl og ingen klient giver {}', async () => {
    expect(await hentParKilder(fakeSb(data).sb, ['100'])).toEqual({ '100': { vielse: ['1'], skilsmisse: ['3'] } });
    expect(await hentParKilder(fakeSb({ ...data, citation: 'fejl' }).sb, ['100'])).toEqual({});
    expect(await hentParKilder(null, ['100'])).toEqual({});
  });
});
