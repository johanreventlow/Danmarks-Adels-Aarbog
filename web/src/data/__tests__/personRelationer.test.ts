// Redaktion etape 1: hvor en relations udsagn kommer fra (oprindelse). Rollen redaktion spørger databasen
// (red_relation_oprindelse); andre roller afgør det som før af påstandene: »bog«, når mindst én ikke er markeret som
// redaktørens egen (uforanderlig !== false). Kan det ikke afgøres, er svaret »ukendt« (sikker standard).
import { beforeEach, describe, expect, test, vi } from 'vitest';

type Svar = { data: unknown[] | null; error: { message: string } | null };
type AssertionKald = { targetType: unknown; ids: number[] };

const stand = vi.hoisted(() => ({
  relationer: [] as { id: number; objekt_type: string; objekt_id: number; rolle: string | null; periode_raw: string | null }[],
  assertionSvar: (_ids: number[]): Svar | Promise<Svar> => ({ data: [], error: null }),
  assertionKald: [] as AssertionKald[],
  oprindelseSvar: (_ids: number[]): Svar | Promise<Svar> => ({ data: [], error: null }),
  oprindelseKald: [] as { fn: string; ids: number[] }[],
  citationer: [] as Record<string, unknown>[],
  citationFejl: false,
  citationKald: [] as number[][],
  konklusionSvar: (_ids: number[]): Svar | Promise<Svar> => ({ data: [], error: null }),
  konklusionKald: [] as number[][],
}));

// Kædbar builder: eq/in/select/order optages; range() (getAll) og await (assertion-opslag) giver svaret.
vi.mock('../../supabase', () => {
  const lavBuilder = (tabel: string) => {
    const kald: { eq: Record<string, unknown>; ids: number[] } = { eq: {}, ids: [] };
    const svar = (): Svar | Promise<Svar> => {
      if (tabel === 'relation') return { data: stand.relationer, error: null };
      if (tabel === 'citation') {
        stand.citationKald.push(kald.ids);
        if (stand.citationFejl) return { data: null, error: { message: 'timeout' } };
        return { data: stand.citationer.filter((c) => kald.ids.includes(c.assertion_id as number)), error: null };
      }
      if (tabel === 'conclusion') { stand.konklusionKald.push(kald.ids); return stand.konklusionSvar(kald.ids); }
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
      in: (kol: string, ids: number[]) => { if (kol === 'target_id' || kol === 'assertion_id') kald.ids = ids; return b; },
      range: () => Promise.resolve(svar()),
      then: (ok: (v: unknown) => unknown, nej?: (e: unknown) => unknown) => Promise.resolve(svar()).then(ok, nej),
    };
    return b;
  };
  const rpc = (fn: string, args: { p_relation_ids: number[] }) => {
    stand.oprindelseKald.push({ fn, ids: args.p_relation_ids });
    return Promise.resolve(stand.oprindelseSvar(args.p_relation_ids));
  };
  return { supabase: { rpc, from: (t: string) => lavBuilder(t), auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) } } };
});

import { fetchEmbedeRoller, fetchPersonRelationer } from '../redaktionRead';

const rel = (id: number, objektType = 'organisation') => ({ id, objekt_type: objektType, objekt_id: 9000 + id, rolle: 'medlem', periode_raw: null });
const assertion = (targetId: number, uforanderlig: boolean | null) => ({ target_id: targetId, uforanderlig });
const beskyttede = async () => Object.fromEntries((await fetchPersonRelationer('-5')).map((r) => [r.relationId, r.oprindelse !== 'ingen']));
const oprindelser = async () => (await fetchPersonRelationer('-5', { redaktion: true })).map((r) => r.oprindelse);

beforeEach(() => {
  stand.relationer = [];
  stand.assertionKald = [];
  stand.assertionSvar = () => ({ data: [], error: null });
  stand.oprindelseKald = [];
  stand.oprindelseSvar = () => ({ data: [], error: null });
  stand.citationer = [];
  stand.citationFejl = false;
  stand.citationKald = [];
  stand.konklusionSvar = () => ({ data: [], error: null });
  stand.konklusionKald = [];
  vi.restoreAllMocks();
});

describe('fetchPersonRelationer — andre roller end redaktion (oprindelse af påstandene)', () => {
  test('andre roller kalder aldrig red_relation_oprindelse og får aldrig »redaktion« eller en kildetekst', async () => {
    stand.relationer = [rel(-1, 'estate'), rel(-2)];
    stand.assertionSvar = () => ({ data: [assertion(-1, false)], error: null });
    const rows = await fetchPersonRelationer('-5');
    expect(rows.map((r) => [r.oprindelse, r.kildeTekst])).toEqual([['ingen', null], ['ingen', null]]);
    expect(stand.oprindelseKald).toEqual([]);
    expect(stand.citationKald).toEqual([]);
  });

  test('når opslaget lykkes, er kilden aldrig ukendt', async () => {
    stand.relationer = [rel(-1), rel(-2), rel(-3)];
    stand.assertionSvar = () => ({ data: [assertion(-1, true), assertion(-2, false)], error: null });
    const rows = await fetchPersonRelationer('-5');
    expect(rows.map((r) => r.oprindelse)).toEqual(['bog', 'ingen', 'ingen']);
  });

  test('uforanderlig=true → bogens; null → bogens; kun false → redaktørens; ingen påstande → redaktørens', async () => {
    stand.relationer = [rel(-1), rel(-2), rel(-3), rel(-4), rel(-5, 'estate')];
    stand.assertionSvar = () => ({
      data: [assertion(-1, true), assertion(-2, null), assertion(-3, false), assertion(-3, false)],
      error: null,
    });
    expect(await beskyttede()).toEqual({ [-1]: true, [-2]: true, [-3]: false, [-4]: false, [-5]: false });
  });

  test('én bogpåstand blandt redaktørens egne er nok til »fra bogen«', async () => {
    stand.relationer = [rel(-1)];
    stand.assertionSvar = () => ({ data: [assertion(-1, false), assertion(-1, true)], error: null });
    expect(await beskyttede()).toEqual({ [-1]: true });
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
    // Kilden kunne ikke kontrolleres: rækken må ikke påstå »Fra bogen«, men skal kunne sige det ærligt.
    expect(rows.every((r) => r.oprindelse === 'ukendt')).toBe(true);
    expect(advarsel).toHaveBeenCalledTimes(1);
    expect(String(advarsel.mock.calls[0][0])).toContain('fetchPersonRelationer');
  });

  test('et opslag, der kaster, behandles som en fejl i opslaget', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = [rel(-1)];
    stand.assertionSvar = () => Promise.reject(new Error('netværk væk'));
    expect(await beskyttede()).toEqual({ [-1]: true });
  });

  test('250 relationer hentes i bidder, og alle får den rigtige værdi', async () => {
    stand.relationer = Array.from({ length: 250 }, (_, i) => rel(-(i + 1)));
    // Bogens: de relationer med lige id; resten uden påstande
    stand.assertionSvar = (ids) => ({ data: ids.filter((id) => id % 2 === 0).map((id) => assertion(id, true)), error: null });
    const resultat = await beskyttede();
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
    const resultat = await beskyttede();
    expect(Object.values(resultat).every((v) => v === true)).toBe(true);
  });

  test('delvis opslag (en bid af påstandene fejler): alle rækker er ukendte, også dem i den gode bid', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = Array.from({ length: 250 }, (_, i) => rel(-(i + 1)));
    stand.assertionSvar = (ids) => (ids.length > 100
      ? { data: [], error: null }
      : { data: null, error: { message: 'timeout' } });
    const rows = await fetchPersonRelationer('-5');
    expect(rows.every((r) => r.oprindelse === 'ukendt')).toBe(true);
  });

  test('en bid uden svar (data null, ingen fejl) kan ikke afgøres og gør rækken sikker', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = [rel(-1), rel(-2)];
    stand.assertionSvar = () => ({ data: null, error: null });
    expect(await beskyttede()).toEqual({ [-1]: true, [-2]: true });
  });

  test('en fuld side (1000 rækker) kan være afkortet og gør rækken sikker', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = [rel(-1), rel(-2)];
    stand.assertionSvar = () => ({ data: Array.from({ length: 1000 }, () => assertion(-1, false)), error: null });
    expect(await beskyttede()).toEqual({ [-1]: true, [-2]: true });
  });

  test('uden relationer spørges der ikke om påstande', async () => {
    stand.relationer = [];
    expect(await fetchPersonRelationer('-5')).toEqual([]);
    expect(stand.assertionKald).toEqual([]);
  });
});


const svarRaekker = (ids: number[], oprindelse = 'ingen') => ({ data: ids.map((id) => ({ relation_id: id, oprindelse })), error: null });
const mange = (n: number) => Array.from({ length: n }, (_, i) => rel(900001 + i, 'estate'));
const paastand = (id: number, target: number) => ({ id, target_id: target, uforanderlig: true });

describe('fetchPersonRelationer — redaktion (red_relation_oprindelse)', () => {
  test('de tre svar fra databasen og et id, der mangler i svaret, giver de fire oprindelser', async () => {
    stand.relationer = [rel(900001, 'estate'), rel(900002, 'estate'), rel(900003), rel(900004, 'estate')];
    stand.oprindelseSvar = () => ({
      data: [{ relation_id: 900001, oprindelse: 'bog' }, { relation_id: 900002, oprindelse: 'redaktion' }, { relation_id: 900003, oprindelse: 'ingen' }],
      error: null,
    });
    expect(await oprindelser()).toEqual(['bog', 'redaktion', 'ingen', 'ukendt']);
    expect(stand.oprindelseKald).toEqual([{ fn: 'red_relation_oprindelse', ids: [900001, 900002, 900003, 900004] }]);
  });

  test('en værdi, koden ikke kender, er ukendt', async () => {
    stand.relationer = [rel(900001, 'estate')];
    stand.oprindelseSvar = (ids) => svarRaekker(ids, 'noget-nyt');
    expect(await oprindelser()).toEqual(['ukendt']);
  });

  test('501 relationer spørges i to kald på højst 500', async () => {
    stand.relationer = mange(501);
    stand.oprindelseSvar = (ids) => svarRaekker(ids, 'bog');
    const svar = await oprindelser();
    expect(stand.oprindelseKald.map((k) => k.ids.length)).toEqual([500, 1]);
    expect(svar.every((o) => o === 'bog')).toBe(true);
  });

  test.each([
    ['fejl', (): Svar => ({ data: null, error: { message: 'timeout' } })],
    ['intet svar', (): Svar => ({ data: null, error: null })],
  ])('bid 2 giver %s: kun dens rækker er ukendte', async (_navn, fejlsvar) => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = mange(501);
    stand.oprindelseSvar = (ids) => (ids.length === 500 ? svarRaekker(ids) : fejlsvar());
    const svar = await oprindelser();
    expect(svar.slice(0, 500).every((o) => o === 'ingen')).toBe(true);
    expect(svar[500]).toBe('ukendt');
  });

  test('et kald, der kaster, gør kun sin bid ukendt, og rækkerne returneres stadig', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = mange(2);
    stand.oprindelseSvar = () => Promise.reject(new Error('netværk væk'));
    expect(await oprindelser()).toEqual(['ukendt', 'ukendt']);
  });

  test('uden egne ejerforhold hentes hverken påstande eller citationer', async () => {
    stand.relationer = [rel(900001, 'estate')];
    stand.oprindelseSvar = (ids) => svarRaekker(ids, 'bog');
    await oprindelser();
    expect(stand.assertionKald).toEqual([]);
    expect(stand.citationKald).toEqual([]);
  });

  test('kildeTekst: bog og trykt side fra den nyeste påstands citation, kun for redaktionens egne', async () => {
    stand.relationer = [rel(900001, 'estate'), rel(900002, 'estate')];
    stand.oprindelseSvar = () => ({ data: [{ relation_id: 900001, oprindelse: 'redaktion' }, { relation_id: 900002, oprindelse: 'bog' }], error: null });
    stand.assertionSvar = () => ({ data: [paastand(900101, 900001), { ...paastand(900102, 900001), uforanderlig: false }], error: null });
    const citation = (aid: number, udgave: string) => ({ assertion_id: aid, source_id: 900201, side_trykt: '12', citat_tekst: null, kvalitet: null,
      source: { titel: 'Eksempelbog', udgave, slags: 'DAA-udgave' } });
    stand.citationer = [citation(900101, 'Gammel udgave'), citation(900102, 'Eksempeludgaven')];
    const rows = await fetchPersonRelationer('-5', { redaktion: true });
    expect(rows.map((r) => r.kildeTekst)).toEqual(['Eksempeludgaven, s. 12', null]);
    expect(stand.assertionKald).toEqual([{ targetType: 'relation', ids: [900001] }]);
  });

  // red_ret_ejerforhold: ny påstand (uforanderlig=false) oven på, med kopieret citat_tekst og kvalitet.
  test('kildeTekst er kun kilde og side, også efter en rettelse; uden bog er der ingen kilde (citatet vises aldrig som kilde)', async () => {
    stand.relationer = [rel(900001, 'estate'), rel(900002, 'estate')];
    stand.oprindelseSvar = (ids) => svarRaekker(ids, 'redaktion');
    stand.assertionSvar = () => ({
      data: [paastand(900101, 900001), { ...paastand(900102, 900001), uforanderlig: false }, paastand(900103, 900002)],
      error: null,
    });
    const bog = { source_id: 900201, side_trykt: '12', citat_tekst: 'Opdigtet ordret citat.', kvalitet: 'sekundær',
      source: { titel: 'Eksempelbog', udgave: 'Eksempeludgaven', slags: 'DAA-udgave' } };
    stand.citationer = [
      { assertion_id: 900101, ...bog }, { assertion_id: 900102, ...bog },
      { assertion_id: 900103, source_id: null, side_trykt: null, citat_tekst: 'Opdigtet brev', kvalitet: null, source: null },
    ];
    const rows = await fetchPersonRelationer('-5', { redaktion: true });
    expect(rows.map((r) => r.kildeTekst)).toEqual(['Eksempeludgaven, s. 12', null]);
  });

  test('kildeTekst: mangler citationen, eller fejler opslaget, er den null, og oprindelsen står', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = [rel(900001, 'estate')];
    stand.oprindelseSvar = (ids) => svarRaekker(ids, 'redaktion');
    stand.assertionSvar = () => ({ data: [paastand(900101, 900001)], error: null });
    let rows = await fetchPersonRelationer('-5', { redaktion: true });
    expect([rows[0].oprindelse, rows[0].kildeTekst]).toEqual(['redaktion', null]);
    stand.citationFejl = true;
    rows = await fetchPersonRelationer('-5', { redaktion: true });
    expect([rows[0].oprindelse, rows[0].kildeTekst]).toEqual(['redaktion', null]);
  });
});

describe('fetchPersonRelationer — det, en rettelse af et embede bygger på (#552)', () => {
  test('råværdierne er uændrede, og den valgte påstand hentes kun for embeder og kun for redaktionen', async () => {
    stand.relationer = [{ ...rel(-1), rolle: ' ridder', periode_raw: null }, { ...rel(-2), rolle: null, periode_raw: '1745' }, rel(-3, 'estate')];
    stand.konklusionSvar = () => ({ data: [{ target_id: -1, valgt_assertion_id: -11 }], error: null });
    const rows = await fetchPersonRelationer('-5', { redaktion: true });
    expect(rows.map((r) => [r.rolleRaa, r.periodeRaa, r.valgtAssertionId])).toEqual([[' ridder', null, '-11'], [null, '1745', null], ['medlem', null, undefined]]);
    expect(rows[1].rolle).toBe('');
    expect(stand.konklusionKald).toEqual([[-1, -2]]);
    await fetchPersonRelationer('-5');
    expect(stand.konklusionKald).toHaveLength(1);
  });
  test('fejler opslaget, er den valgte påstand ukendt og ikke »ingen«, og rækkerne kommer stadig', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = [rel(-1)];
    stand.konklusionSvar = () => ({ data: null, error: { message: 'timeout' } });
    const rows = await fetchPersonRelationer('-5', { redaktion: true });
    expect(rows.map((r) => r.valgtAssertionId)).toEqual([undefined]);
  });
});

describe('fetchPersonRelationer — det, der stod om embedet før en rettelse (#552)', () => {
  const p = (id: number, over = {}) => ({ id, target_id: -1, vaerdi_tekst: 'amtmand', date_raw: '1730–47', date_qualifier: null, uforanderlig: true, ...over });
  const laes = async () => (await fetchPersonRelationer('-5', { redaktion: true })).map((r) => r.oprindelige);
  test('kun embedets uforanderlige påstande, præcis som de står, og kun for redaktionen', async () => {
    stand.relationer = [rel(-1), rel(-2), rel(-3, 'estate')];
    stand.assertionSvar = () => ({ data: [p(-11), p(-12, { uforanderlig: false }), p(-13, { target_id: -2, uforanderlig: null, vaerdi_tekst: null, date_raw: null, date_qualifier: 'floruit' })], error: null });
    expect(await laes()).toEqual([[{ assertionId: '-11', rolle: 'amtmand', periode: '1730–47', naevnt: false }],
      [{ assertionId: '-13', rolle: null, periode: null, naevnt: true }], undefined]);
    expect(stand.assertionKald).toEqual([{ targetType: 'relation', ids: [-1, -2] }]);
    expect((await fetchPersonRelationer('-5')).map((r) => r.oprindelige)).toEqual([undefined, undefined, undefined]);
  });
  test('et fejlet opslag er ikke »ingen«, og rækkerne kommer stadig', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    stand.relationer = [rel(-1)];
    stand.assertionSvar = () => ({ data: null, error: { message: 'timeout' } });
    expect(await laes()).toEqual([undefined]);
  });
});

describe('fetchEmbedeRoller', () => {
  test('forskellige roller i dansk orden, uden tomme', async () => {
    stand.relationer = ['ørnevogter', 'amtmand', null, ' amtmand ', '', 'ridder'].map((rolle, i) => ({ ...rel(-1 - i), rolle }));
    expect(await fetchEmbedeRoller()).toEqual(['amtmand', 'ridder', 'ørnevogter']);
  });
});
