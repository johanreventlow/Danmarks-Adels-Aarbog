// #552: må kildefeltet sige, at læserne ser oplysningen? Kun når personen kan ses. Opdigtede svar.
import { beforeEach, expect, test, vi } from 'vitest';

const svar = vi.hoisted(() => ({}) as Record<string, unknown>);
vi.mock('../../supabase', () => {
  const kaede = (tabel: string) => {
    const k = {
      select: () => k, eq: () => k, in: () => k, order: () => k, maybeSingle: () => k,
      then: (ok: (v: unknown) => unknown) => Promise.resolve({ data: svar[tabel] ?? [], error: null }).then(ok),
    };
    return k;
  };
  return { supabase: { from: kaede, rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } };
});

import { fetchPersonEvidence } from '../redaktionRead';

beforeEach(() => { for (const k of Object.keys(svar)) delete svar[k]; });

test.each([
  ['afdød og offentlig', {}, true], ['ikke publiceret', { staged: true }, false], ['ukendt levende-status', { levende: null }, false],
  ['levende', { levende: true }, false], ['privat', { privat: true }, false],
] as const)('%s, med og uden fakta', async (_navn, over, kanSes) => {
  svar.person = { koen: 'mand', levende: false, privat: null, staged: null, ...over };
  for (const fakta of [[], [{ id: 900001, faktatype: 'fødsel' }]]) {
    svar.fact = fakta;
    expect((await fetchPersonEvidence('-1')).kanSes).toBe(kanSes);
  }
});
