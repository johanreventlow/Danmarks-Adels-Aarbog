import { beforeEach, describe, expect, it, vi } from 'vitest';

// Vielsesdatoer læses fact → conclusion → assertion direkte fra tabellerne (gæster må læse dem). Tabellernes svar
// simuleres pr. tabelnavn; hvert kald noteres med sine filtre, så testen kan se, hvad der blev spurgt om.
type Svar = { data: unknown[] | null; error: unknown };
let svar: Record<string, Svar> = {};
let kald: Array<{ table: string; filtre: Array<[string, string, unknown]> }> = [];

vi.mock('../../supabase', () => ({
  supabase: {
    from(table: string) {
      const post = { table, filtre: [] as Array<[string, string, unknown]> };
      kald.push(post);
      const b = {
        select: () => b,
        eq: (k: string, v: unknown) => (post.filtre.push(['eq', k, v]), b),
        in: (k: string, v: unknown) => (post.filtre.push(['in', k, v]), b),
        not: () => b,
        // direkte await af kæden (fx place-opslaget uden getAll)
        then: (res: (v: Svar) => unknown) => res(svar[table] ?? { data: [], error: null }),
        order: () => b,
        range: async () => svar[table] ?? { data: [], error: null },
      };
      return b;
    },
  },
}));

const { hentParKilder, hentVielsesDatoer, hentVielsesSteder } = await import('../vielser');

beforeEach(() => {
  kald = [];
  svar = {
    fact: { data: [{ id: 1, subjekt_id: 265 }, { id: 2, subjekt_id: 266 }, { id: 3, subjekt_id: 267 }], error: null },
    conclusion: {
      data: [
        { target_id: 1, valgt_assertion_id: 11 },
        { target_id: 2, valgt_assertion_id: 12 },
        { target_id: 3, valgt_assertion_id: 13 },
      ],
      error: null,
    },
    assertion: {
      data: [
        { id: 11, date_min: '1667-07-21', date_max: '1667-07-21' },
        { id: 12, date_min: '1681-05-01', date_max: '1681-05-01' },
        { id: 13, date_min: null, date_max: null },
      ],
      error: null,
    },
  };
});

describe('hentVielsesDatoer', () => {
  it('returnerer ⚭-tekst pr. familie; familie uden brugbar dato udelades', async () => {
    expect(await hentVielsesDatoer(['265', '266', '267'])).toEqual({ '265': '⚭ 21. juli 1667', '266': '⚭ 1. maj 1681' });
    const fact = kald.find((k) => k.table === 'fact')!;
    expect(fact.filtre).toContainEqual(['eq', 'subjekt_type', 'family']);
    expect(fact.filtre).toContainEqual(['eq', 'faktatype', 'vielse']);
    const konkl = kald.find((k) => k.table === 'conclusion')!;
    expect(konkl.filtre).toContainEqual(['eq', 'target_type', 'fact']);
    expect(konkl.filtre).toContainEqual(['in', 'status', ['afklaret', 'omstridt']]);
  });

  it('»Gift ca. 1688« i den rå tekst giver »⚭ ca. 1688«, ikke et sikkert år', async () => {
    svar.fact = { data: [{ id: 1, subjekt_id: 6 }], error: null };
    svar.conclusion = { data: [{ target_id: 1, valgt_assertion_id: 11 }], error: null };
    svar.assertion = { data: [{ id: 11, date_min: '1688-01-01', date_max: '1688-12-31', date_qualifier: null, date_raw: 'Gift ca. 1688' }], error: null };
    expect(await hentVielsesDatoer(['6'])).toEqual({ '6': '⚭ ca. 1688' });
  });

  it('tom liste kalder ikke databasen', async () => {
    expect(await hentVielsesDatoer([])).toEqual({});
    expect(kald).toEqual([]);
  });

  it('fejl giver tomt resultat', async () => {
    svar.conclusion = { data: null, error: { message: 'nede' } };
    expect(await hentVielsesDatoer(['265'])).toEqual({});
  });
});

// #737: vielsesstedet (fact.sted_id → place) og udgaven via kilderne på faktummets påstande (assertion → citation).
describe('hentVielsesSteder', () => {
  const stedFact = (id: number, fam: number, stedId: number, navn: string, parent: number | null = null) =>
    ({ id, subjekt_id: fam, sted_id: stedId, faktatype: 'vielse', place: { navn, type: 'by', parent_id: parent } });
  beforeEach(() => {
    svar = {
      fact: { data: [stedFact(1, 265, 10, 'Gammelby'), stedFact(2, 266, 11, 'Nyby')], error: null },
      assertion: { data: [{ id: 21, target_id: 1 }, { id: 22, target_id: 2 }], error: null },
      citation: { data: [{ assertion_id: 21, source_id: 7 }, { assertion_id: 22, source_id: 8 }], error: null },
      place: { data: [{ id: 10, parent_id: null }, { id: 11, parent_id: null }], error: null },
    };
  });

  it('sted og kilder pr. familie; opslagene samles (ingen N+1)', async () => {
    const ud = await hentVielsesSteder(['265', '266']);
    expect(ud['265'].sted).toMatchObject({ stedId: 10, navn: 'Gammelby' });
    expect(ud['265'].kilder).toEqual(['7']);
    expect(ud['265'].sted.kaedeUkendt).toBeUndefined();
    expect(ud['266'].kilder).toEqual(['8']);
    expect(kald.filter((k) => k.table === 'fact')).toHaveLength(1);
    expect(kald.filter((k) => k.table === 'citation')).toHaveLength(1);
    expect(kald.find((k) => k.table === 'fact')!.filtre).toContainEqual(['eq', 'faktatype', 'vielse']);
  });

  it('fejl i kilderne: stedet står uden kilder; fejl i forælderopslaget giver ukendt kæde', async () => {
    svar.citation = { data: null, error: { message: 'nede' } };
    svar.place = { data: null, error: { message: 'nede' } };
    svar.fact = { data: [stedFact(1, 265, 10, 'Gammelby', 99), stedFact(2, 266, 11, 'Nyby', 98)], error: null }; // forælder skal slås op
    const ud = await hentVielsesSteder(['265', '266']);
    expect(ud['265'].kilder).toEqual([]);
    expect(ud['265'].sted.kaedeUkendt).toBe(true);
  });

  it('to uenige steder i samme familie: familien udelades, og svaret meldes som ufuldstændigt', async () => {
    const vedUkendt = vi.fn();
    await hentVielsesSteder(['265', '266'], vedUkendt);
    expect(vedUkendt).not.toHaveBeenCalled();
    svar.fact = { data: [stedFact(1, 265, 10, 'Gammelby'), stedFact(2, 265, 11, 'Nyby')], error: null };
    expect(await hentVielsesSteder(['265'], vedUkendt)).toEqual({});
    expect(vedUkendt).toHaveBeenCalled();
  });

  it('fejl i stedopslaget giver {}; tom liste kalder ikke databasen', async () => {
    svar.fact = { data: null, error: { message: 'nede' } };
    const vedUkendt = vi.fn();
    expect(await hentVielsesSteder(['265'], vedUkendt)).toEqual({});
    expect(vedUkendt).toHaveBeenCalled(); // {} er her ikke »ingen steder«
    kald = [];
    expect(await hentVielsesSteder([])).toEqual({});
    expect(kald).toEqual([]);
  });
});

describe('hentParKilder', () => {
  it('kilderne for den valgte påstand pr. familie og type; fejl giver {}', async () => {
    svar.fact = { data: [{ id: 1, subjekt_id: 265, faktatype: 'vielse' }, { id: 2, subjekt_id: 265, faktatype: 'skilsmisse' }], error: null };
    svar.assertion = { data: [{ id: 11, target_id: 1 }, { id: 12, target_id: 2 }], error: null };
    svar.citation = { data: [{ assertion_id: 11, source_id: 1 }, { assertion_id: 12, source_id: 3 }], error: null };
    expect(await hentParKilder(['265'])).toEqual({ '265': { vielse: ['1'], skilsmisse: ['3'] } });
    svar.citation = { data: null, error: { message: 'nede' } };
    expect(await hentParKilder(['265'])).toEqual({});
    expect(await hentParKilder([])).toEqual({});
  });
});
