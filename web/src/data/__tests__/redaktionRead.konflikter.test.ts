// #552: hvilke forældre-konflikter mangler en afgørelse? Opdigtede numre.
import { beforeEach, expect, it, vi } from 'vitest';
import { supabase } from '../../supabase';
import { fetchForaeldreKonfliktAntal, fetchForaeldreKonflikter, manglerAfgoerelse } from '../redaktionRead';

vi.mock('../../supabase', () => ({ supabase: { from: vi.fn(), rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

let tabeller: Record<string, Record<string, unknown>[] | Error>;
let opslag: string[];
beforeEach(() => {
  opslag = [];
  tabeller = {};
  vi.mocked(supabase.from).mockImplementation((tabel: string) => {
    opslag.push(tabel);
    const data = tabeller[tabel] ?? [];
    let rows = data instanceof Error ? [] : data;
    const svar = (r: unknown[]) => (data instanceof Error ? { data: null, error: data } : { data: r.slice(0, 1000), error: null });
    const q = {
      select: () => q, order: () => q,
      eq: (f: string, v: unknown) => { rows = rows.filter((r) => r[f] === v); return q; },
      in: (f: string, v: unknown[]) => { expect(v.length).toBeLessThanOrEqual(200); rows = rows.filter((r) => v.includes(r[f])); return q; },
      range: async (fra: number, til: number) => svar(rows.slice(fra, til + 1)),
      then: (ok: (r: unknown) => unknown) => Promise.resolve(svar(rows)).then(ok),
    };
    return q as never;
  });
});
const konflikt = (n: number, status: string | null = 'omstridt') => ({ person_id: n, fact_id: n, antal_familier: 2, antal_paastande: 2, status });
const markering = (id: number, person: number) => ({ id, subjekt_type: 'person', subjekt_id: person, faktatype: 'forældre_ukendt' });
const valg = (fact: number, status = 'afklaret', valgt: number | null = 1) => ({ target_type: 'fact', target_id: fact, status, valgt_assertion_id: valgt });

it('over_tusind_raekker, med navne', async () => {
  tabeller = { red_foraeldre_konflikt: Array.from({ length: 1201 }, (_, i) => konflikt(900001 + i)), person: [{ id: 901201, visning_navn: 'Anna Eksempel' }] };
  const r = await fetchForaeldreKonflikter();
  expect(r).toHaveLength(1201);
  expect(r[1200].navn).toBe('Anna Eksempel');
});
it('tom_status_mangler, og en afklaret gør ikke; tallet følger samme regel og henter ingen navne', async () => {
  tabeller = { red_foraeldre_konflikt: [konflikt(-1, null), konflikt(-2, 'afklaret'), konflikt(-3)] };
  expect((await fetchForaeldreKonflikter()).filter(manglerAfgoerelse).map((k) => k.personId)).toEqual([-1, -3]);
  opslag = [];
  expect(await fetchForaeldreKonfliktAntal()).toBe(2);
  expect(opslag).not.toContain('person');
});
it('ukendt_er_ikke_med: kun en afklaret markering med en valgt påstand tæller', async () => {
  tabeller = { red_foraeldre_konflikt: [konflikt(-1), konflikt(-2), konflikt(-3)], fact: [markering(11, -1), markering(12, -2), markering(13, -3)],
    conclusion: [valg(11), valg(12, 'omstridt'), valg(13, 'afklaret', null)] };
  expect((await fetchForaeldreKonflikter()).filter(manglerAfgoerelse).map((k) => k.personId)).toEqual([-2, -3]);
});
it.each(['red_foraeldre_konflikt', 'fact', 'conclusion'])('markering_fejler_giver_fejl: %s', async (tabel) => {
  tabeller = { red_foraeldre_konflikt: [konflikt(-1)], fact: [markering(11, -1)], conclusion: [valg(11)], [tabel]: new Error('opdigtet') };
  await expect(fetchForaeldreKonfliktAntal()).rejects.toThrow('opdigtet');
});
