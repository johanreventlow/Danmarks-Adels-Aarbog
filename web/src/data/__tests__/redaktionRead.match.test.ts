// fetchMatchPersoner henter livsdatoernes tekst (bogens forbehold, #476) ved siden af RPC'en red_match_personer.
import { beforeEach, describe, expect, test, vi } from 'vitest';

const mocks = vi.hoisted(() => ({ rpc: vi.fn(), from: vi.fn() }));
vi.mock('../../supabase', () => ({ supabase: {
  rpc: mocks.rpc, from: mocks.from,
  auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) },
} }));

import { fetchMatchPersoner } from '../redaktionRead';

// Kædbar PostgREST-attrap: alle filter-/ordensmetoder returnerer kæden; await giver resultatet.
function kaede(result: { data: unknown; error: unknown }) {
  const q: Record<string, unknown> = {};
  for (const m of ['select', 'eq', 'in', 'or', 'order', 'not', 'range']) q[m] = vi.fn(() => q);
  q.then = (res: (v: unknown) => unknown, rej?: (e: unknown) => unknown) => Promise.resolve(result).then(res, rej);
  return q;
}

function opsaet(person: { data: unknown; error: unknown }) {
  const personKaede = kaede(person);
  mocks.from.mockImplementation((tabel: string) => (tabel === 'person' ? personKaede : kaede({ data: [], error: null })));
  mocks.rpc.mockResolvedValue({
    data: {
      persons: [{ id: 100, visning_navn: 'Prøve', koen: 'mand', staged: true }],
      facts: [], concs: [], assertions: [], extIds: [],
    },
    error: null,
  });
  return personKaede;
}

describe('fetchMatchPersoner — livsdatoernes tekst', () => {
  beforeEach(() => vi.clearAllMocks());

  test('teksten fra person følger med matchpersonen', async () => {
    const personKaede = opsaet({ data: [{ id: 100, visning_foedt: '* ca. 1501', visning_doed: '† efter 1561' }], error: null });
    const [p] = await fetchMatchPersoner();
    expect(mocks.rpc).toHaveBeenCalledWith('red_match_personer');
    expect(personKaede.select).toHaveBeenCalledWith('id,visning_foedt,visning_doed');
    expect(personKaede.order).toHaveBeenCalledWith('id');
    expect([p.foedtTekst, p.doedTekst]).toEqual(['* ca. 1501', '† efter 1561']);
  });

  test('kaster, hvis teksten ikke kan læses (ellers forsvandt forbeholdet tavst)', async () => {
    opsaet({ data: null, error: { message: 'person nede' } });
    await expect(fetchMatchPersoner()).rejects.toThrow('person nede');
  });
});
