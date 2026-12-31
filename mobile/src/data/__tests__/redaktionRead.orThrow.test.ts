// Læsefejl må ikke ligne tomme data (review 37 M6): spejl af web's orThrow-dækning.
type Res = { data: unknown; error: unknown };
let mockTabelSvar: Record<string, Res> = {};
let mockKanSes: Res = { data: true, error: null };

function mockKaede(tabel: string): unknown {
  const res = () => mockTabelSvar[tabel] ?? { data: [], error: null };
  const proxy: unknown = new Proxy(() => undefined, {
    get: (_t, prop) => {
      if (prop === 'then') return (ok: (v: Res) => unknown) => Promise.resolve(res()).then(ok);
      return () => proxy;
    },
  });
  return proxy;
}

jest.mock('../../lib/supabase', () => ({
  supabase: { from: (t: string) => mockKaede(t), rpc: async () => mockKanSes },
}));

import { fetchPersonEvidence, fetchSammeSomLinks } from '../redaktionRead';

beforeEach(() => { mockTabelSvar = {}; mockKanSes = { data: true, error: null }; });

describe('redaktionRead — orThrow', () => {
  it('fetchPersonEvidence kaster ved databasefejl i stedet for tom evidens', async () => {
    mockTabelSvar.fact = { data: null, error: { message: 'netfejl' } };
    await expect(fetchPersonEvidence('7')).rejects.toThrow('fetchPersonEvidence/fact: netfejl');
  });

  it('fetchPersonEvidence kaster ved fejl i påstande (efter at fakta er læst)', async () => {
    mockTabelSvar.fact = { data: [{ id: 1, faktatype: 'fødsel' }], error: null };
    mockTabelSvar.assertion = { data: null, error: { message: 'RLS' } };
    await expect(fetchPersonEvidence('7')).rejects.toThrow('fetchPersonEvidence/assertion: RLS');
  });

  it('fetchPersonEvidence returnerer tom evidens, når der reelt ingen fakta er', async () => {
    mockTabelSvar.fact = { data: [], error: null };
    mockTabelSvar.person = { data: { koen: 'M' }, error: null };
    await expect(fetchPersonEvidence('7')).resolves.toEqual({ felter: {}, koen: 'M', kanSes: true });
  });

  it.each([['gæster kan ikke se personen', { data: false, error: null }, false], ['databasen svarer ikke: det vides ikke', { data: null, error: { message: 'netfejl' } }, undefined]])(
    'fetchPersonEvidence: %s, med og uden fakta', async (_navn, databasen, kanSes) => {
      mockKanSes = databasen;
      mockTabelSvar.person = { data: { koen: 'M' }, error: null };
      for (const fakta of [[], [{ id: 1, faktatype: 'fødsel' }]]) {
        mockTabelSvar.fact = { data: fakta, error: null };
        mockTabelSvar.assertion = mockTabelSvar.conclusion = { data: [], error: null };
        expect((await fetchPersonEvidence('7')).kanSes).toBe(kanSes);
      }
    });

  it('fetchSammeSomLinks kaster ved fejl i stedet for at melde »ingen links«', async () => {
    mockTabelSvar.relation = { data: null, error: { message: 'timeout' } };
    await expect(fetchSammeSomLinks('7')).rejects.toThrow('fetchSammeSomLinks: timeout');
  });
});
