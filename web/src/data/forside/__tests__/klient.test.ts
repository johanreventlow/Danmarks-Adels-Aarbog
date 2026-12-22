import { afterEach, describe, expect, it, vi } from 'vitest';
import { forhaandsHentForsideData, hentForsideData } from '../klient';

const NU = Date.parse('2026-11-24T10:00:00.000Z');
const del = (data: unknown) => ({ komplet: true, data });
const gyldig = (o: Record<string, unknown> = {}) => ({
  version: 2, genereret: new Date(NU - 3600_000).toISOString(), personIder: ['1'],
  bios: del({ kontrakt: 2, rows: [], fejlede: [] }), haendelser: del({ rows: [], narrativer: [], sources: [] }),
  livsdato: del({ facts: [], conclusions: [], assertions: [] }), historier: del({ rows: [], kilder: [], sources: [] }),
  naevnt: del([[], [], []]), billeder: del([]), ...o,
});
const svar = (body: string, status = 200, type = 'application/json') =>
  vi.fn(async () => new Response(body, { status, headers: { 'content-type': type } })) as unknown as typeof fetch;

afterEach(() => { vi.useRealTimers(); });

describe('hentForsideData', () => {
  it('gyldig fil returneres', async () => {
    const fd = await hentForsideData({ fetchFn: svar(JSON.stringify(gyldig())), nu: () => NU });
    expect(fd?.version).toBe(2);
    expect(fd?.personIder).toEqual(['1']);
  });

  it('langsom server: null efter fristen', async () => {
    vi.useFakeTimers();
    const evig = vi.fn(() => new Promise<Response>(() => {})) as unknown as typeof fetch;
    const p = hentForsideData({ fetchFn: evig, fristMs: 2000, nu: () => NU });
    await vi.advanceTimersByTimeAsync(2001);
    expect(await p).toBeNull();
  });

  // #607 pkt 1: Vercel gemmer kun filen, når kaldet bliver hentet færdigt. Afbrydes det ved fristen, bliver cachen aldrig
  // varm efter en deploy, og hver besøgende får den langsomme direkte hentning (målt 18–28 s).
  it('langsom server: hentningen afbrydes ikke ved fristen, så filen kan blive gemt', async () => {
    vi.useFakeTimers();
    let init: RequestInit | undefined;
    let svarSent: (r: Response) => void = () => {};
    let laest = false;
    const langsom = vi.fn((_: unknown, i?: RequestInit) => {
      init = i;
      return new Promise<Response>((res) => { svarSent = res; });
    }) as unknown as typeof fetch;
    const p = hentForsideData({ fetchFn: langsom, fristMs: 2000, nu: () => NU });
    await vi.advanceTimersByTimeAsync(2001);
    expect(await p).toBeNull();
    expect(init?.signal?.aborted ?? false).toBe(false);
    // Svaret kommer efter fristen: kroppen læses færdig (resultatet bruges ikke), og intet kaster.
    const sent = new Response(JSON.stringify(gyldig()), { status: 200, headers: { 'content-type': 'application/json' } });
    const json = sent.json.bind(sent);
    sent.json = async () => { laest = true; return json(); };
    svarSent(sent);
    await vi.advanceTimersByTimeAsync(0);
    expect(laest).toBe(true);
  });

  it('langsom server, der fejler efter fristen, giver ingen ubehandlet afvisning', async () => {
    vi.useFakeTimers();
    let afvis: (e: unknown) => void = () => {};
    const fejler = vi.fn(() => new Promise<Response>((_res, rej) => { afvis = rej; })) as unknown as typeof fetch;
    const p = hentForsideData({ fetchFn: fejler, fristMs: 2000, nu: () => NU });
    await vi.advanceTimersByTimeAsync(2001);
    expect(await p).toBeNull();
    afvis(new TypeError('netværk væk'));
    await vi.advanceTimersByTimeAsync(0);
  });

  // #607 pkt 1b: den første besøgende efter en deploy får filen, når den er bygget (11–16 s), i stedet for at vente på hele
  // den direkte hentning (18–28 s).
  it('sen fil: null ved fristen, og den gyldige fil gives videre, når den kommer', async () => {
    vi.useFakeTimers();
    let svarSent: (r: Response) => void = () => {};
    const naarSent = vi.fn();
    const p = hentForsideData({
      fetchFn: vi.fn(() => new Promise<Response>((res) => { svarSent = res; })) as unknown as typeof fetch,
      fristMs: 2000, nu: () => NU, naarSent,
    });
    await vi.advanceTimersByTimeAsync(2001);
    expect(await p).toBeNull();
    expect(naarSent).not.toHaveBeenCalled();
    svarSent(new Response(JSON.stringify(gyldig()), { status: 200, headers: { 'content-type': 'application/json' } }));
    await vi.advanceTimersByTimeAsync(0);
    expect(naarSent).toHaveBeenCalledTimes(1);
    expect(naarSent.mock.calls[0][0].personIder).toEqual(['1']);
  });

  it('sen fil, der er ugyldig, gives ikke videre', async () => {
    vi.useFakeTimers();
    let svarSent: (r: Response) => void = () => {};
    const naarSent = vi.fn();
    const p = hentForsideData({
      fetchFn: vi.fn(() => new Promise<Response>((res) => { svarSent = res; })) as unknown as typeof fetch,
      fristMs: 2000, nu: () => NU, naarSent,
    });
    await vi.advanceTimersByTimeAsync(2001);
    expect(await p).toBeNull();
    svarSent(new Response(JSON.stringify(gyldig({ version: 1 })), { status: 200, headers: { 'content-type': 'application/json' } }));
    await vi.advanceTimersByTimeAsync(0);
    expect(naarSent).not.toHaveBeenCalled();
  });

  it('fil inden for fristen: naarSent kaldes ikke (filen er allerede returneret)', async () => {
    const naarSent = vi.fn();
    const fd = await hentForsideData({ fetchFn: svar(JSON.stringify(gyldig())), nu: () => NU, naarSent });
    expect(fd?.version).toBe(2);
    expect(naarSent).not.toHaveBeenCalled();
  });

  it('HTML-svar (rewrite til index.html) giver null', async () => {
    expect(await hentForsideData({ fetchFn: svar('<!doctype html><html></html>', 200, 'text/html'), nu: () => NU })).toBeNull();
  });

  it('forkert version (fx en gammel fil i CDN\'et fra før billed-delen) giver null', async () => {
    expect(await hentForsideData({ fetchFn: svar(JSON.stringify(gyldig({ version: 1 }))), nu: () => NU })).toBeNull();
  });

  it('fil ældre end 48 timer giver null', async () => {
    const gammel = gyldig({ genereret: new Date(NU - 49 * 3600_000).toISOString() });
    expect(await hentForsideData({ fetchFn: svar(JSON.stringify(gammel)), nu: () => NU })).toBeNull();
  });

  it('503 giver null', async () => {
    expect(await hentForsideData({ fetchFn: svar(JSON.stringify(gyldig()), 503), nu: () => NU })).toBeNull();
  });

  it('manglende del giver null', async () => {
    const { haendelser: _udeladt, ...uden } = gyldig();
    expect(await hentForsideData({ fetchFn: svar(JSON.stringify(uden)), nu: () => NU })).toBeNull();
  });
});

// #607 pkt 2: filen afhænger ikke af modellen, så på sider med feedet hentes den fra første øjeblik, i stedet for at vente
// på hele loadModel (~1,7 s).
describe('forhaandsHentForsideData', () => {
  it.each([['/', ''], ['/slaegt/reventlow', '']])('starter hentningen på en side med feedet (%s)', async (sti, soeg) => {
    const fetchFn = svar(JSON.stringify(gyldig()));
    expect(forhaandsHentForsideData(sti, soeg, { fetchFn })).toBe(true);
    expect(fetchFn).toHaveBeenCalledWith('/api/forside-data');
    // Ryd op: brug forhåndshentningen, så den ikke hænger ved til næste test.
    await hentForsideData({ nu: () => NU });
  });

  it.each([['/person/1', ''], ['/slaegt/reventlow/stamtrae', ''], ['/soeg', '?q=x'], ['/x/y/z', ''], ['/findes-ikke', ''], ['/redaktion', ''], ['/redaktion/person/1', '']])(
    'henter ikke på en side uden feedet (%s)', (sti, soeg) => {
      const fetchFn = svar(JSON.stringify(gyldig()));
      expect(forhaandsHentForsideData(sti, soeg, { fetchFn })).toBe(false);
      expect(fetchFn).not.toHaveBeenCalled();
    });

  it('hentForsideData bruger forhåndshentningen én gang, derefter en ny hentning', async () => {
    const forhaand = svar(JSON.stringify(gyldig()));
    forhaandsHentForsideData('/', '', { fetchFn: forhaand });
    const senere = svar(JSON.stringify(gyldig()));
    expect((await hentForsideData({ fetchFn: senere, nu: () => NU }))?.version).toBe(2);
    expect(senere).not.toHaveBeenCalled();
    expect((await hentForsideData({ fetchFn: senere, nu: () => NU }))?.version).toBe(2);
    expect(senere).toHaveBeenCalledTimes(1);
    expect(forhaand).toHaveBeenCalledTimes(1);
  });

  it('en fejlet forhåndshentning giver null (direkte hentning), ikke en ubehandlet afvisning', async () => {
    const spy = vi.spyOn(console, 'warn').mockImplementation(() => undefined);
    const fejl = vi.fn(async () => { throw new TypeError('netværk væk'); }) as unknown as typeof fetch;
    forhaandsHentForsideData('/', '', { fetchFn: fejl });
    await Promise.resolve();
    expect(await hentForsideData({ fetchFn: svar(JSON.stringify(gyldig())), nu: () => NU })).toBeNull();
    spy.mockRestore();
  });
});
