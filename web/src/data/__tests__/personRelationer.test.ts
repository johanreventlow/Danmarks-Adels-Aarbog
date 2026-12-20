// Opgave 3 (redaktion etape 1): en relation er »fra bogen«, når den har mindst én påstand, der ikke er
// markeret som redaktørens egen (uforanderlig !== false) — eller når vi ikke kan afgøre det (sikker standard).
import { beforeEach, describe, expect, test, vi } from 'vitest';

type Svar = { data: unknown[] | null; error: { message: string } | null };
type AssertionKald = { targetType: unknown; ids: number[] };

const stand = vi.hoisted(() => ({
  relationer: [] as { id: number; objekt_type: string; objekt_id: number; rolle: string | null; periode_raw: string | null }[],
  assertionSvar: (_ids: number[]): Svar | Promise<Svar> => ({ data: [], error: null }),
  assertionKald: [] as AssertionKald[],
}));

// Kædbar builder: eq/in/select/order optages; range() (getAll) og await (assertion-opslag) giver svaret.
vi.mock('../../supabase', () => {
  const lavBuilder = (tabel: string) => {
    const kald: { eq: Record<string, unknown>; ids: number[] } = { eq: {}, ids: [] };
    const svar = (): Svar | Promise<Svar> => {
      if (tabel === 'relation') return { data: stand.relationer, error: null };
      if (tabel === 'assertion') {
        stand.assertionKald.push({ targetType: kald.eq.target_type, ids: kald.ids });
        return stand.assertionSvar(kald.ids);
      }
      return { data: [], error: null }; // organisation/estate: navne er ligegyldige her
    };
    const b: Record<string, unknown> = {
      select: () => b,
      order: () => b,
      eq: (kol: string, v: unknown) => { kald.eq[kol] = v; return b; },
      in: (kol: string, ids: number[]) => { if (kol === 'target_id') kald.ids = ids; return b; },
      range: () => Promise.resolve(svar()),
      then: (ok: (v: unknown) => unknown, nej?: (e: unknown) => unknown) => Promise.resolve(svar()).then(ok, nej),
    };
    return b;
  };
  return { supabase: { from: (t: string) => lavBuilder(t), auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) } } };
});

import { fetchPersonRelationer } from '../redaktionRead';

const rel = (id: number, objektType = 'organisation') => ({ id, objekt_type: objektType, objekt_id: 9000 + id, rolle: 'medlem', periode_raw: null });
const assertion = (targetId: number, uforanderlig: boolean | null) => ({ target_id: targetId, uforanderlig });
const fraBogen = async () => Object.fromEntries((await fetchPersonRelationer('-5')).map((r) => [r.relationId, r.fraBogen]));

beforeEach(() => {
  stand.relationer = [];
  stand.assertionKald = [];
  stand.assertionSvar = () => ({ data: [], error: null });
  vi.restoreAllMocks();
});

describe('fetchPersonRelationer — fraBogen', () => {
  test('når opslaget lykkes, er kilden aldrig ukendt', async () => {
    stand.relationer = [rel(-1), rel(-2), rel(-3)];
    stand.assertionSvar = () => ({ data: [assertion(-1, true), assertion(-2, false)], error: null });
    const rows = await fetchPersonRelationer('-5');
    expect(rows.map((r) => !!r.kildeUkendt)).toEqual([false, false, false]);
  });

  test('uforanderlig=true → bogens; null → bogens; kun false → redaktørens; ingen påstande → redaktørens', async () => {
    stand.relationer = [rel(-1), rel(-2), rel(-3), rel(-4), rel(-5, 'estate')];
    stand.assertionSvar = () => ({
      data: [assertion(-1, true), assertion(-2, null), assertion(-3, false), assertion(-3, false)],
      error: null,
    });
    expect(await fraBogen()).toEqual({ [-1]: true, [-2]: true, [-3]: false, [-4]: false, [-5]: false });
  });

  test('én bogpåstand blandt redaktørens egne er nok til »fra bogen«', async () => {
    stand.relationer = [rel(-1)];
    stand.assertionSvar = () => ({ data: [assertion(-1, false), assertion(-1, true)], error: null });
    expect(await fraBogen()).toEqual({ [-1]: true });
  });

  test('opslaget går mod påstande på relationer, kun for de hentede relationer', async () => {
    stand.relationer = [rel(-1), rel(-2)];
    await fetchPersonRelationer('-5');
    expect(stand.assertionKald).toEqual([{ targetType: 'relation', ids: [-1, -2] }]);
  });

  test('fejl i opslaget: relationerne returneres stadig, alle som fra bogen, og fejlen logges', async () => {
    const advarsel = vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = [rel(-1), rel(-2)];
    stand.assertionSvar = () => ({ data: null, error: { message: 'permission denied for table assertion' } });
    const rows = await fetchPersonRelationer('-5');
    expect(rows.map((r) => r.relationId)).toEqual([-1, -2]);
    expect(rows.every((r) => r.fraBogen === true)).toBe(true);
    // Kilden kunne ikke kontrolleres: rækken må ikke påstå »Fra bogen«, men skal kunne sige det ærligt.
    expect(rows.every((r) => r.kildeUkendt === true)).toBe(true);
    expect(advarsel).toHaveBeenCalledTimes(1);
    expect(String(advarsel.mock.calls[0][0])).toContain('fetchPersonRelationer');
  });

  test('et opslag, der kaster, behandles som en fejl i opslaget', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = [rel(-1)];
    stand.assertionSvar = () => Promise.reject(new Error('netværk væk'));
    expect(await fraBogen()).toEqual({ [-1]: true });
  });

  test('250 relationer hentes i bidder, og alle får den rigtige værdi', async () => {
    stand.relationer = Array.from({ length: 250 }, (_, i) => rel(-(i + 1)));
    // Bogens: de relationer med lige id; resten uden påstande
    stand.assertionSvar = (ids) => ({ data: ids.filter((id) => id % 2 === 0).map((id) => assertion(id, true)), error: null });
    const resultat = await fraBogen();
    expect(stand.assertionKald.length).toBeGreaterThan(1);
    expect(stand.assertionKald.every((k) => k.ids.length <= 200)).toBe(true);
    expect(stand.assertionKald.flatMap((k) => k.ids).sort((a, b) => a - b)).toEqual(Array.from({ length: 250 }, (_, i) => -250 + i));
    for (let i = 1; i <= 250; i++) expect(resultat[-i]).toBe(-i % 2 === 0);
  });

  test('en bid, der fejler, gør hele rækken sikker (alle som fra bogen)', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = Array.from({ length: 250 }, (_, i) => rel(-(i + 1)));
    stand.assertionSvar = (ids) => (ids.length > 100
      ? { data: [], error: null }
      : { data: null, error: { message: 'timeout' } });
    const resultat = await fraBogen();
    expect(Object.values(resultat).every((v) => v === true)).toBe(true);
  });

  test('delvis opslag (en bid fejler): alle rækker er kildeUkendt, også dem i den gode bid', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = Array.from({ length: 250 }, (_, i) => rel(-(i + 1)));
    stand.assertionSvar = (ids) => (ids.length > 100
      ? { data: [], error: null }
      : { data: null, error: { message: 'timeout' } });
    const rows = await fetchPersonRelationer('-5');
    expect(rows.every((r) => r.fraBogen === true && r.kildeUkendt === true)).toBe(true);
  });

  test('en bid uden svar (data null, ingen fejl) kan ikke afgøres og gør rækken sikker', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = [rel(-1), rel(-2)];
    stand.assertionSvar = () => ({ data: null, error: null });
    expect(await fraBogen()).toEqual({ [-1]: true, [-2]: true });
  });

  test('en fuld side (1000 rækker) kan være afkortet og gør rækken sikker', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = [rel(-1), rel(-2)];
    stand.assertionSvar = () => ({ data: Array.from({ length: 1000 }, () => assertion(-1, false)), error: null });
    expect(await fraBogen()).toEqual({ [-1]: true, [-2]: true });
  });

  test('uden relationer spørges der ikke om påstande', async () => {
    stand.relationer = [];
    expect(await fetchPersonRelationer('-5')).toEqual([]);
    expect(stand.assertionKald).toEqual([]);
  });
});
