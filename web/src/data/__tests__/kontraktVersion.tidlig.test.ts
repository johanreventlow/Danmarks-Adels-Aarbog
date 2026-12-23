// #622 trin 4, opgave 11: kontraktens version fra startfilen bruges, når den er der; ellers spørger biografien selv, som før.
import { beforeEach, expect, test, vi } from 'vitest';

const { rpc, tagVersion } = vi.hoisted(() => ({ rpc: vi.fn(), tagVersion: vi.fn() }));
vi.mock('../tidligKreds', () => ({ tagVersion, tag: () => null, kasser: () => {} }));
vi.mock('../media', () => ({ fetchPersonMedia: async () => [], fetchObjectMedia: async () => new Map() }));
vi.mock('../../supabase', () => {
  const q: Record<string, unknown> = {};
  for (const m of ['select', 'eq', 'in', 'not', 'is', 'order', 'range', 'limit']) q[m] = () => q;
  q.then = (ok: (v: unknown) => unknown) => Promise.resolve({ data: [], error: null }).then(ok);
  return { supabase: { from: () => q, rpc } };
});
const { fetchPersonDetail, nulstilKontraktVersion } = await import('../public');

const spurgt = () => rpc.mock.calls.filter(([n]) => n === 'narrative_record_contract_version').length;
beforeEach(() => {
  vi.clearAllMocks();
  nulstilKontraktVersion();
  rpc.mockImplementation(async (n: string) => ({ data: n === 'narrative_record_contract_version' ? 2 : [], error: null }));
});

test('versionen er hentet tidligt: der spørges ikke igen, heller ikke for den næste person', async () => {
  tagVersion.mockReturnValueOnce(Promise.resolve({ data: 2, error: null })).mockReturnValue(null);
  await fetchPersonDetail('1');
  await fetchPersonDetail('2');
  expect(spurgt()).toBe(0);
  expect(rpc.mock.calls.map(([n]) => n)).toContain('public_person_bio_source_versions_v2');
});

test.each([['intet tidligt kald', null], ['det fejlede', Promise.resolve(null)], ['svaret er ikke et tal', Promise.resolve({ data: 'to', error: null })]])('%s: der spørges én gang', async (_n, tidlig) => {
  tagVersion.mockReturnValueOnce(tidlig).mockReturnValue(null);
  await fetchPersonDetail('1');
  expect(spurgt()).toBe(1);
});
