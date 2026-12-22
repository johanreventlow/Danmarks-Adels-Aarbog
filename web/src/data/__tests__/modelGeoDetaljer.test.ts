import { expect, it, vi } from 'vitest';

const opslag = vi.hoisted(() => ({ detaljer: vi.fn(), datoer: vi.fn() }));
const fact = (id: number, faktatype: string, subjekt_id = 1, subjekt_type = 'person', sted_id: number | null = 10) =>
  ({ id, faktatype, subjekt_type, subjekt_id, sted_id });
const tabeller: Record<string, unknown[]> = {
  person: [{ id: 1, visning_navn: 'Ada Prøvesen', privat: false }],
  family_member: [{ family_id: 2, person_id: 1, rolle: 'partner' }],
  place: [{ id: 10, navn: 'Prøvekapellet', lat: 55, lon: 10 }],
  fact: [
    fact(11, 'fødsel'), fact(12, 'død'), fact(13, 'dåb'), fact(14, 'begravelse'), fact(15, 'bisættelse'),
    fact(16, 'vielse', 2, 'family'), fact(17, 'død', 99), fact(18, 'vielse', 99, 'family'),
    fact(19, 'erhverv'), fact(20, 'fødsel', 1, 'person', null),
  ],
  fact_steddetalje: [{ fact_id: 11, detalje: 'sydfløjen' }, { fact_id: 12, detalje: 'østfløjen' }],
};

vi.mock('../../supabase', () => ({
  supabase: {
    rpc: async () => ({ data: [], error: null }),
    from(tabel: string) {
      let raekker = tabeller[tabel] ?? [];
      const q = {
        select: () => q,
        order: () => q,
        or: () => q,
        eq: (felt: string, vaerdi: unknown) => {
          raekker = raekker.filter((r) => (r as Record<string, unknown>)[felt] === vaerdi);
          return q;
        },
        not: (felt: string, _operator: string, vaerdi: unknown) => {
          raekker = raekker.filter((r) => (r as Record<string, unknown>)[felt] !== vaerdi);
          return q;
        },
        in: (felt: string, ids: string[]) => {
          if (tabel === 'fact_steddetalje') opslag.detaljer(ids);
          if (tabel === 'conclusion' && felt === 'target_id') opslag.datoer(ids);
          raekker = raekker.filter((r) => ids.includes(String((r as Record<string, unknown>)[felt])));
          return q;
        },
        range: async (start: number, slut: number) => ({ data: raekker.slice(start, slut + 1), error: null }),
      };
      return q;
    },
  },
}));

const { loadModel } = await import('../model');

it('loadGeo henter detaljer til alle synlige kortfakta og bruger særskilte dato-id’er', async () => {
  const model = await loadModel({ collapse: false });
  const { geo, fejl } = await model.loadGeo!();
  expect(fejl).toBe(false);
  expect(opslag.datoer).toHaveBeenCalledExactlyOnceWith(['13', '14', '15', '16']);
  expect(opslag.detaljer).toHaveBeenCalledExactlyOnceWith(['11', '12', '13', '14', '15', '16']);
  expect(geo.byPerson['1']).toEqual(expect.arrayContaining([
    expect.objectContaining({ kind: 'fødsel', factId: '11', detalje: 'sydfløjen' }),
    expect.objectContaining({ kind: 'død', factId: '12', detalje: 'østfløjen' }),
  ]));
});
