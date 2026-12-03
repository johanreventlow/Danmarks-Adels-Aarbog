import { afterEach, describe, expect, it, vi } from 'vitest';
import { hentForsideData } from '../klient';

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
