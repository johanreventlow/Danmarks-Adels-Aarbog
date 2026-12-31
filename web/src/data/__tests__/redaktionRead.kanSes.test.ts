// #552: må kildefeltet sige, at læserne ser oplysningen? Kun når personen kan ses. Opdigtede svar.
import { beforeEach, expect, test, vi } from 'vitest';

const svar = vi.hoisted(() => ({}) as Record<string, unknown>);
const rpc = vi.hoisted(() => vi.fn());
vi.mock('../../supabase', () => {
  const kaede = (tabel: string) => {
    const k = {
      select: () => k, eq: () => k, in: () => k, order: () => k, maybeSingle: () => k,
      then: (ok: (v: unknown) => unknown) => Promise.resolve({ data: svar[tabel] ?? [], error: null }).then(ok),
    };
    return k;
  };
  return { supabase: { from: kaede, rpc, auth: { onAuthStateChange: vi.fn() } } };
});

import { fetchPersonEvidence } from '../redaktionRead';

beforeEach(() => { for (const k of Object.keys(svar)) delete svar[k]; });

test.each([
  ['gæster kan se personen', { data: true, error: null }, true], ['gæster kan ikke se personen', { data: false, error: null }, false],
  ['databasen svarer ikke: det vides ikke', { data: null, error: { message: 'afbrudt' } }, undefined],
])('%s, med og uden fakta', async (_navn, databasen, kanSes) => {
  svar.person = { koen: 'mand' };
  rpc.mockResolvedValue(databasen);
  for (const fakta of [[], [{ id: 900001, faktatype: 'fødsel' }]]) {
    svar.fact = fakta;
    expect((await fetchPersonEvidence('-1')).kanSes).toBe(kanSes);
  }
  expect(rpc).toHaveBeenCalledWith('person_offentlig', { pid: -1 });
});
