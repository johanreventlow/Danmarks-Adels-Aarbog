// #552 etape 3: tallene på Overblik er de samme som listerne, linkene åbner. Navne og numre er opdigtede.
import { beforeEach, expect, test, vi } from 'vitest';
import { supabase } from '../../supabase';
import { laesAdresse } from '../../redaktion/adresse';
import { LINJER, type Tal } from '../overblik';
import { filtrer, hentRaekker } from '../redaktionLister';
import { fetchForaeldreKonflikter, fetchMediaBibliotek, manglerAfgoerelse } from '../redaktionRead';

vi.mock('../../supabase', () => ({ supabase: { from: vi.fn(), rpc: vi.fn(), storage: { from: () => ({ createSignedUrls: async () => ({ data: [], error: null }) }) }, auth: { onAuthStateChange: vi.fn() } } }));

const linje = (key: string) => LINJER.find((l) => l.key === key)!;
const maal = (key: string) => { const [sti, q] = linje(key).til.split('?'); return laesAdresse(sti, q ?? ''); };
const antal = async (key: string) => { const t: Tal = await linje(key).hent(); return t.slags === 'tal' ? t.antal : t.slags; };
let tabeller: Record<string, Record<string, unknown>[]>;
let fejler: string[];
beforeEach(() => {
  vi.spyOn(console, 'warn').mockImplementation(() => undefined);
  tabeller = {}; fejler = [];
  vi.mocked(supabase.rpc).mockReset().mockReturnValue(Object.assign(Promise.resolve({ data: [], error: null }), { select: async () => ({ data: [], error: null }) }) as never);
  vi.mocked(supabase.from).mockImplementation((tabel: string) => {
    let rows = tabeller[tabel] ?? [];
    const svar = (data: unknown) => (fejler.includes(tabel) ? { data: null, error: { message: 'afvist' } } : { data, error: null });
    const q = {
      select: () => q, order: () => q, or: () => q, not: () => q, is: () => q, limit: () => q,
      eq: (f: string, v: unknown) => { rows = rows.filter((r) => String(r[f]) === String(v)); return q; },
      in: (f: string, v: unknown[]) => { rows = rows.filter((r) => v.map(String).includes(String(r[f]))); return q; },
      range: async (fra: number, til: number) => svar(rows.slice(fra, til + 1)),
      then: (ok: (v: unknown) => unknown) => ok(svar(rows)),
    };
    return q as never;
  });
});

const billede = (id: number, upload_status: string | null, rettigheder_status: string | null, maa_publiceres: boolean | null) => ({ id, upload_status, rettigheder_status, maa_publiceres, titel: null, slags: 'foto', storage_path: null });

test('tal_er_lig_liste: billeder i køen »Rettigheder«', async () => {
  tabeller.media = [billede(-1, 'klar', 'ukendt', true), billede(-2, 'klar', 'fri', false), billede(-3, 'klar', 'fri', true), billede(-4, 'kladde', 'ukendt', false), billede(-5, null, null, null), billede(-6, 'klar', null, true)];
  const koe = (await fetchMediaBibliotek()).filter((m) => m.koeer.includes('rettigheder')).length;
  expect(koe).toBe(3);
  expect(await antal('rettigheder')).toBe(koe);
  expect(maal('rettigheder')).toMatchObject({ entity: 'media', filter: 'rettigheder' });
});

test('tal_er_lig_liste og ikke_gods_taelles_ikke: godser uden sted', async () => {
  const gods = (id: number, slags: string | null, sted: string | null) => ({ id, navn: `Eksempelgaard ${-id}`, slags, sted: sted && { navn: sted }, godssted: null });
  tabeller.estate = [gods(-1, null, null), gods(-2, null, 'Prøvesogn'), gods(-3, 'ikke_gods', null), gods(-4, null, null)];
  const liste = filtrer((await hentRaekker('estate')).raekker, 'estate', { q: '', filter: 'uden-sted', sortering: null });
  expect(await antal('uden-sted')).toBe(liste.length);
  expect(liste.some((r) => r.id === '-3')).toBe(false);
  expect(maal('uden-sted')).toMatchObject({ entity: 'estate', filter: 'uden-sted' });
});

test('hundrede_eller_flere: kildepersonaer hentes 100 ad gangen pr. status, og linket har samme status', async () => {
  const svar = (n: number) => ({ data: Array.from({ length: n }, (_, i) => ({ source_persona_id: `p${i}`, persona_key: `p${i}` })), error: null });
  vi.mocked(supabase.rpc).mockImplementation(((navn: string, b: { p_status: string }) => Promise.resolve(navn === 'red_source_persona_queue' ? svar(b.p_status === 'proposed' ? 100 : 99) : { data: [], error: null })) as never);
  expect(await linje('kildepersonaer:proposed').hent()).toEqual({ slags: 'tal', antal: 100, mindst: true });
  expect(await linje('kildepersonaer:unresolved').hent()).toEqual({ slags: 'tal', antal: 99 });
  expect(vi.mocked(supabase.rpc).mock.calls.map((k) => (k[1] as { p_page_size: number }).p_page_size)).toEqual([100, 100]);
  expect(maal('kildepersonaer:duplicate_unresolved')).toMatchObject({ entity: 'kildepersonaer', filter: 'duplicate_unresolved' });
});

test('fejl_er_ikke_nul: en læsning, der fejler, bliver aldrig til et tal', async () => {
  fejler = ['media', 'estate'];
  vi.mocked(supabase.rpc).mockResolvedValue({ data: null, error: { message: 'afvist' } } as never);
  for (const key of ['rettigheder', 'uden-sted', 'kildepersonaer:proposed', 'filer']) expect(await linje(key).hent()).toEqual({ slags: 'fejl' });
});

test('tal_er_lig_liste: forældre, der mangler en afgørelse', async () => {
  tabeller.red_foraeldre_konflikt = [{ person_id: -1, fact_id: -1, status: 'omstridt' }, { person_id: -2, fact_id: -2, status: 'afklaret' }, { person_id: -3, fact_id: -3, status: null }];
  const liste = (await fetchForaeldreKonflikter({ medNavne: false })).filter(manglerAfgoerelse);
  expect(liste).toHaveLength(2);
  expect(await antal('foraeldre')).toBe(liste.length);
  expect(maal('foraeldre')).toMatchObject({ entity: 'foraeldre-konflikter', filter: null }); // standardfilteret er »mangler«
});
