// #541: loadModel henter henvisnings- og fejlpost-markeringer ét filtreret opslag og tåler, at opslaget fejler.
import { describe, expect, it, vi } from 'vitest';

const stat = vi.hoisted(() => ({ fejl: false, roller: [] as unknown[][] }));
const TABELLER: Record<string, unknown[]> = {
  person: [
    { id: 1, visning_navn: 'Anna Hansen', visning_fuldt_navn: 'Anna Hansen', visning_foedt: null, visning_doed: null, visning_titel: null, koen: 'kvinde', privat: false },
    { id: 2, visning_navn: 'Anna Hansen', visning_fuldt_navn: 'Anna Hansen', visning_foedt: null, visning_doed: null, visning_titel: null, koen: 'kvinde', privat: false },
  ],
  family_member: [],
};
const MARK = [{ subjekt_id: 1, objekt_id: 2, rolle: 'fejlpost_af' }];

function kaede(t: string, rows: unknown[]) {
  const q: Record<string, unknown> = {};
  const rolleFilter = { v: false };
  for (const m of ['select', 'eq', 'or', 'order', 'not', 'is']) q[m] = () => q;
  q.in = (_k: string, v: unknown[]) => { if (t === 'relation') { stat.roller.push(v); rolleFilter.v = true; } return q; };
  const svar = () => (t === 'relation' && rolleFilter.v
    ? (stat.fejl ? { data: null, error: { message: 'boom' } } : { data: MARK, error: null })
    : { data: rows, error: null });
  q.range = async (a: number, b: number) => { const s = svar(); return s.error ? s : { data: (s.data as unknown[]).slice(a, b + 1), error: null }; };
  q.then = (res: (v: unknown) => unknown, rej?: (e: unknown) => unknown) => Promise.resolve(svar()).then(res, rej);
  return q;
}
vi.mock('../../supabase', () => ({
  supabase: { from: (t: string) => kaede(t, TABELLER[t] ?? []), rpc: () => kaede('rpc', []) },
}));
vi.mock('../genforsoeg', async (orig) => {
  const m = await orig<typeof import('../genforsoeg')>();
  // Genforsøget uden ventetid i testen, så intet genforsøg hænger over i næste test.
  return { ...m, medGenforsoeg: <T,>(hvad: string, _ventMs: number, kald: () => Promise<T>, proevIgen?: (e: unknown) => boolean) => m.medGenforsoeg(hvad, 0, kald, proevIgen) };
});

const { loadModel } = await import('../model');

describe('loadModel: postmarkeringer', () => {
  it('henter henviser_til/fejlpost_af og lægger dem på modellen', async () => {
    stat.fejl = false;
    const m = await loadModel({ collapse: false });
    expect(stat.roller.some((v) => v.includes('henviser_til') && v.includes('fejlpost_af'))).toBe(true);
    expect(m.postMarkeringer).toEqual([{ fra: '1', til: '2', rolle: 'fejlpost_af' }]);
  });
  it('tåler at opslaget fejler: tom liste og en advarsel', async () => {
    stat.fejl = true;
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
    const m = await loadModel({ collapse: false });
    expect(m.postMarkeringer).toEqual([]);
    expect(warn.mock.calls.some((c) => String(c[0]).includes('postmarkeringer'))).toBe(true);
    warn.mockRestore();
  });
});
