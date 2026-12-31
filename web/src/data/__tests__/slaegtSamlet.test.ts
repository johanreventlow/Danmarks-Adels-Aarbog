// #622 trin 4, del C: hele slægten i to kald. Hvert udfald af kaldene, og hvornår tabelvejen (mange flere kald) må bruges.
import { createClient } from '@supabase/supabase-js';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { Raekke } from '@daa/core/test/attrapBase';
import { slaegtSvar } from '@daa/core/test/slaegtSvar';
import { facitBase, facitTabeller, laesFacit } from './facitKreds';

type Svar = { data: unknown; error: unknown };
const base = vi.hoisted(() => ({ nu: null as unknown as { from: (t: string) => unknown; rpc: (f: string, a?: Raekke) => Promise<Svar> } }));
vi.mock('../../supabase', () => ({ supabase: { from: (t: string) => base.nu.from(t), rpc: (f: string, a: Raekke) => base.nu.rpc(f, a) } }));
const { loadModel } = await import('../model');
const { hentSlaegtSamlet } = await import('../slaegtSamlet');
const { hentSlaegtFraTabeller } = await import('../slaegtTabeller');

const facit = laesFacit();
const PERSONER = 'public_slaegt_personer', FAMILIER = 'public_slaegt_familier';
// Uden 'fact': skrivemåderne af slægtsnavnene (navneformer) hentes altid derfra.
const TABELVEJ = ['person', 'family_member', 'relation', 'conclusion', 'assertion', 'citation'];
const fejl = (code: string) => ({ data: null, error: { code, message: 'opdigtet fejl' } });

// Svarene pr. funktion, ét pr. forsøg; er listen brugt op, svarer databasen rigtigt.
function klient(afvig: Record<string, Svar[]> = {}) {
  const rigtig = facitBase(facit);
  const kald: Record<string, number> = {}, tabeller: string[] = [];
  base.nu = {
    from: (t) => { tabeller.push(t); return rigtig.from(t); },
    rpc: async (f, a) => { kald[f] = (kald[f] ?? 0) + 1; return afvig[f]?.shift() ?? rigtig.rpc(f, a); },
  };
  return { kald, tabelvej: () => tabeller.filter((t) => TABELVEJ.includes(t)) };
}
const samlet = () => hentSlaegtSamlet(base.nu as unknown as Parameters<typeof hentSlaegtSamlet>[0]);

let warn: ReturnType<typeof vi.spyOn>;
beforeEach(() => { vi.useFakeTimers(); warn = vi.spyOn(console, 'warn').mockImplementation(() => {}); });
afterEach(() => { vi.useRealTimers(); vi.restoreAllMocks(); });
// Modellen uden det ene felt, tabelvejen ikke kan give.
const udenFeltet = (m: Awaited<ReturnType<typeof loadModel>>) => JSON.stringify({ ...m, lineage: { ...m.lineage, udenLinje: undefined } });
const frem = async <T,>(p: Promise<T>): Promise<T> => { p.catch(() => {}); await vi.advanceTimersByTimeAsync(500); return p; };

describe('hentSlaegtSamlet', () => {
  it('giver præcis de rækker, tabelvejen giver, i samme orden, og dertil medlemmerne uden linje', async () => {
    klient();
    const a = await samlet();
    const b = await hentSlaegtFraTabeller({ collapse: true });
    expect(b.ufuldstaendig).toBe(false);
    expect(a!.persons).toHaveLength(50);
    // Medlemstabellen er lukket for klienterne: tabelvejen kender ikke medlemmerne uden linje og viser dem som før.
    const { udenLinje, ...raekker } = a!;
    expect(raekker).toEqual(b.raekker);
    expect(udenLinje).toEqual(facit.fuld.slaegter_uden_linje);
    expect(udenLinje!.length).toBeGreaterThan(0);
  });

  it('testhjælperen slaegtSvar regner det samme ud som den rigtige database', () => {
    const s = slaegtSvar(facitTabeller(facit));
    const { koordinater: _k, linjer: _l, skemaer: _s, skemaindgange: _i, skemalinjer: _m, kilder: _q, personer, slaegter_uden_linje, ...familier } = facit.fuld;
    expect(s[PERSONER]).toEqual({ version: 1, personer, slaegter_uden_linje });
    expect(s[FAMILIER]).toEqual({ version: 1, ...familier });
  });

  it.each([PERSONER, FAMILIER])('%s: en fejl, der går over → ét genforsøg af netop det kald', async (navn) => {
    const { kald } = klient({ [navn]: [fejl('57014')] });
    expect(await frem(samlet())).not.toBeNull();
    expect(kald).toEqual({ [PERSONER]: 1, [FAMILIER]: 1, [navn]: 2 });
  });
});

describe('med den rigtige Supabase-klient', () => {
  // Klienten prøver kun GET igen af sig selv; som POST gav et udfald på et par sekunder fejlskærmen efter et halvt.
  it.each(['netudfald', '503'])('%s i 1,5 sekund → rækkerne kommer alligevel, og kaldene er GET', async (slags) => {
    klient();
    const metoder = new Set<string>(), start = Date.now();
    const hent = async (url: RequestInfo | URL, init?: RequestInit) => {
      metoder.add(init?.method ?? 'GET');
      if (Date.now() - start < 1500) {
        if (slags === 'netudfald') throw new TypeError('Failed to fetch');
        return new Response(JSON.stringify({ code: 'PGRST002', message: 'opdigtet' }), { status: 503 });
      }
      const { data } = await base.nu.rpc(new URL(String(url)).pathname.split('/').pop()!);
      return new Response(JSON.stringify(data), { status: 200, headers: { 'content-type': 'application/json' } });
    };
    const sb = createClient('https://opdigtet.invalid', 'opdigtet', { global: { fetch: hent }, auth: { persistSession: false, autoRefreshToken: false } });
    const svar = hentSlaegtSamlet(sb as unknown as Parameters<typeof hentSlaegtSamlet>[0]);
    svar.catch(() => {});
    await vi.advanceTimersByTimeAsync(15_000);
    expect((await svar)!.persons).toHaveLength(50);
    expect([...metoder]).toEqual(['GET']);
  });
});

describe('loadModel: hvornår tabelvejen bruges', () => {
  it('begge kald svarer → ingen af slægtens tabeller hentes', async () => {
    const { kald, tabelvej } = klient();
    const m = await loadModel();
    expect(m.persons.length).toBeGreaterThan(0);
    expect(tabelvej()).toEqual([]);
    expect(kald).toMatchObject({ [PERSONER]: 1, [FAMILIER]: 1 });
  });

  it.each([
    ['PGRST202', fejl('PGRST202')], ['42883', fejl('42883')], ['ukendt version', { data: { version: 2 }, error: null }],
    ['tom liste', { data: [], error: null }], ['null', { data: null, error: null }],
  ])('%s på ét af kaldene → tabellerne straks, uden ventetid, og samme model på nær medlemmerne uden linje', async (_navn, svar) => {
    klient();
    const ventet = await loadModel();
    expect(ventet.lineage?.udenLinje).toBeDefined();
    for (const navn of [PERSONER, FAMILIER]) {
      const { kald, tabelvej } = klient({ [navn]: [svar as Svar] });
      const m = await loadModel(); // falske timere: en ventetid ville få testen til at hænge
      expect(kald[navn]).toBe(1);
      expect(tabelvej()).toContain('person');
      expect(m.lineage?.udenLinje).toBeUndefined();
      expect(udenFeltet(m)).toBe(udenFeltet(ventet));
      expect(m.ufuldstaendig).toBeFalsy();
      expect(warn.mock.calls.some((c: unknown[]) => String(c[0]).includes('henter slægten fra tabellerne'))).toBe(true);
    }
  });

  it.each([PERSONER, FAMILIER])('%s: to tidsudløb → fejl, og tabellerne spørges ikke', async (navn) => {
    const { kald, tabelvej } = klient({ [navn]: [fejl('57014'), fejl('57014')] });
    await expect(frem(loadModel())).rejects.toMatchObject({ code: '57014' });
    expect(kald[navn]).toBe(2);
    expect(tabelvej()).toEqual([]);
  });

  it('manglende rettighed kan ikke gå over → fejl uden genforsøg', async () => {
    const { kald, tabelvej } = klient({ [FAMILIER]: [fejl('42501')] });
    await expect(loadModel()).rejects.toMatchObject({ code: '42501' });
    expect(kald[FAMILIER]).toBe(1);
    expect(tabelvej()).toEqual([]);
  });

  it('redaktionen (collapse: false) får de rå poster på begge veje', async () => {
    klient();
    const ny = await loadModel({ collapse: false });
    klient({ [PERSONER]: [fejl('PGRST202')] });
    const gammel = await loadModel({ collapse: false });
    expect(ny.byId['2']).toBeDefined(); // foldes ind i 1 hos læseren
    expect(udenFeltet(ny)).toBe(udenFeltet(gammel));
  });
});
