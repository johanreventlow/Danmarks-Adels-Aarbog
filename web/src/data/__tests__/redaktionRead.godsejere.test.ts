// 2e (#552): hvilke ejerforhold kan rettes fra godsets side? Reglerne spejler red_ret_ejerforhold. Opdigtede data.
import { describe, expect, it, vi } from 'vitest';
import { supabase } from '../../supabase';
import { fetchGodsEjerforhold, mapGodsEjerforhold } from '../redaktionRead';

vi.mock('../../supabase', () => ({ supabase: { from: vi.fn(), rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

const rel = { id: 1, subjekt_type: 'person', subjekt_id: 900001, objekt_type: 'estate', objekt_id: 900050, rolle: 'ejer', periode_raw: '1800' };
const paastand = (id: number, relationId = 1) => ({ id, target_type: 'relation', target_id: relationId });
const cit = (assertionId: number, sourceId: number | null = 3) => ({ assertion_id: assertionId, source_id: sourceId });
const valg = (assertionId: number | null, status = 'afklaret') => ({ target_id: 1, valgt_assertion_id: assertionId, status });
const INGEN_KILDE = 'Ejerforholdet har ingen kilde. Fjern det, og tilføj det igen med kilde.';
const FLERE = 'Ejerforholdet har flere kilder og kan ikke rettes her.';
const UAFKLARET = 'Ejerforholdet er ikke afklaret og kan ikke rettes her.';
const IKKE_GODS = 'Rettes ikke, fordi det er markeret som ikke et gods.';

describe('mapGodsEjerforhold: kanRettes', () => {
  const map = (a: ReturnType<typeof paastand>[], c: ReturnType<typeof cit>[], k: ReturnType<typeof valg>[], ikkeGods = false) => {
    const r = mapGodsEjerforhold([rel], a, c, [], k, ikkeGods)[0];
    return [r.kanRettes, r.spaerretFordi];
  };
  it('afklaret valg med præcis én citation kan rettes (også når citationen ikke nævner en bog)', () => {
    expect(map([paastand(10)], [cit(10)], [valg(10)])).toEqual([true, null]);
    expect(map([paastand(10)], [cit(10, null)], [valg(10)])).toEqual([true, null]);
  });
  it('uden kilde', () => {
    expect(map([], [], [])).toEqual([false, INGEN_KILDE]);
    expect(map([paastand(10)], [], [valg(10)])).toEqual([false, INGEN_KILDE]);
    expect(map([paastand(10), paastand(11)], [cit(11)], [valg(10)])).toEqual([false, INGEN_KILDE]);
  });
  it('to kilder på den valgte påstand', () => {
    expect(map([paastand(10)], [cit(10, 3), cit(10, 4)], [valg(10)])).toEqual([false, FLERE]);
  });
  it('uafklaret: ingen konklusion, anden status, intet valg', () => {
    expect(map([paastand(10)], [cit(10)], [])).toEqual([false, UAFKLARET]);
    expect(map([paastand(10)], [cit(10)], [valg(10, 'omstridt')])).toEqual([false, UAFKLARET]);
    expect(map([paastand(10)], [cit(10)], [valg(null)])).toEqual([false, UAFKLARET]);
  });
  it('den valgte påstand hører til et andet forhold', () => {
    expect(map([paastand(10), paastand(20, 2)], [cit(10), cit(20)], [valg(20)])).toEqual([false, UAFKLARET]);
  });
  it('ikke et gods går forud for alt andet', () => {
    expect(map([paastand(10)], [cit(10)], [valg(10)], true)).toEqual([false, IKKE_GODS]);
    expect(map([], [], [], true)).toEqual([false, IKKE_GODS]);
  });
});

describe('fetchGodsEjerforhold', () => {
  // Uden konklusionerne og godsets art i opslaget ville alle rækker være spærrede, eller »ikke et gods« kunne rettes.
  const svar = (slags: string) => {
    const data: Record<string, unknown[]> = { relation: [rel], assertion: [paastand(10)], citation: [cit(10)], conclusion: [valg(10)],
      source: [{ id: 3, titel: 'Eksempelbog', udgave: null, aar: 1900 }], estate: [{ slags }] };
    vi.mocked(supabase.from).mockImplementation((tabel: string) => {
      const q: Record<string, unknown> = { then: (ok: (r: unknown) => unknown) => Promise.resolve({ data: data[tabel], error: null }).then(ok) };
      for (const m of ['select', 'eq', 'in', 'order']) q[m] = () => q;
      return q as never;
    });
  };
  it('læser konklusionen og godsets art', async () => {
    svar('gård');
    expect((await fetchGodsEjerforhold('900050'))[0]).toMatchObject({ kanRettes: true, spaerretFordi: null, udgave: 'Eksempelbog' });
    svar('ikke_gods');
    expect((await fetchGodsEjerforhold('900050'))[0]).toMatchObject({ kanRettes: false, spaerretFordi: IKKE_GODS });
  });
});
