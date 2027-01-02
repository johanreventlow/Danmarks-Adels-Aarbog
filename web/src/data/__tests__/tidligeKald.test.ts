// @vitest-environment jsdom
// #622 trin 6: startfilen sender slægtens første kald, før appen kører. Klienten bruger et svar højst én gang og kun til samme adresse med samme
// login; ellers spørger den selv. Opdigtede data.
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';

const fetchMock = vi.fn<(url: string, init?: RequestInit) => Promise<Response>>();
const REST = 'https://test.invalid/rest/v1/';
const json = (v: unknown, status = 200) => new Response(JSON.stringify(v), { status, headers: { 'content-type': 'application/json' } });
const tomEvidens = { fakta: [], konklusioner: [], paastande: [] };
const svar = (url: string) => (url.endsWith('public_slaegt_personer') ? json({ version: 1, personer: [] })
  : url.endsWith('public_slaegt_familier') ? json({
    version: 1, familiemedlemmer: [], samme_som: [], postmarkeringer: [], skilsmisser: tomEvidens, foedenavne: tomEvidens, adelsnavne: tomEvidens,
    foraeldre_ukendt: { ...tomEvidens, henvisninger: [] },
  }) : json([]));
const kald = () => fetchMock.mock.calls.map(([url]) => String(url)).filter((u) => u.startsWith(REST)).map((u) => u.slice(REST.length));
const login = (token: string, id = 'bruger-a') => window.localStorage.setItem('sb-test-auth-token', JSON.stringify({
  access_token: token, refresh_token: 'r', token_type: 'bearer', expires_in: 3600, expires_at: Math.floor(Date.now() / 1000) + 3600, user: { id },
}));
const PERSONER = `${REST}rpc/public_slaegt_personer`;
const med = (token: string) => ({ headers: { Authorization: `Bearer ${token}` } });

let t: typeof import('../tidligeKald');
beforeEach(async () => {
  vi.resetModules();
  window.localStorage.clear();
  fetchMock.mockReset().mockImplementation(async (url) => svar(String(url)));
  vi.stubGlobal('fetch', fetchMock);
  t = await import('../tidligeKald');
});
afterEach(() => { vi.useRealTimers(); vi.unstubAllGlobals(); vi.restoreAllMocks(); });

describe('adresserne er appens egne', () => {
  test.each([['gæst', undefined], ['medlem', 'token-a']])('%s: slægten og bladenes pins hentes uden flere kald end skrivemåderne', async (_navn, token) => {
    if (token) login(token);
    t.spoergTidligt('/', '');
    const tidlige = kald();
    expect(new Set(tidlige).size).toBe(tidlige.length);
    for (const [, init] of fetchMock.mock.calls) expect(init).toMatchObject({ headers: { apikey: 'test-attrap', Authorization: `Bearer ${token ?? 'test-attrap'}` } });
    const { loadModel } = await import('../model');
    const { fetchFeedPins } = await import('../feedPins');
    const { hentSlaegtRaekker } = await import('../slaegtRaekker');
    await Promise.all([loadModel(), fetchFeedPins(), hentSlaegtRaekker()]);
    // Skrivemåderne (navneformer.ts) spørger appen selv om: der er ikke plads til dem i startfilens 5 kB.
    const udenSkrivemaader = () => kald().filter((u) => !u.startsWith('fact?'));
    expect(udenSkrivemaader()).toEqual(tidlige);
    expect(kald()).toHaveLength(tidlige.length + 1);
    await loadModel(); // og næste gang spørger appen selv om det samme
    expect(udenSkrivemaader().slice(tidlige.length).sort()).toEqual(tidlige.filter((u) => !u.startsWith('feed_pin') && !u.startsWith('slaegt?')).sort());
  });
});

test('slægtssidens indledning hentes uden et eneste kald mere', async () => {
  t.spoergIndledning('/slaegt/reventlow', '');
  const tidlige = kald();
  expect(tidlige.filter((u) => !u.startsWith('slaegt?'))).toHaveLength(2);
  const { fetchAbout } = await import('../public');
  expect(await fetchAbout()).toEqual({ rows: [], lineageRows: [] });
  expect(kald()).toEqual(tidlige);
});

describe('slægtens side og kort: kun slægtens udsnit (#622 punkt 1b)', () => {
  const LISTE = [[1, 'reventlow'], [2, 'ask']].map(([id, slug]) => ({ id, slug, navn: slug, sorteringsnavn: slug, status: 'active' }));
  const UDSNIT = { version: 1, slaegter: [], kant: [], personer: [], familiemedlemmer: [], koordinater: [], samme_som: [], postmarkeringer: [], skilsmisser: tomEvidens, foedenavne: tomEvidens,
    adelsnavne: tomEvidens, foraeldre_ukendt: { ...tomEvidens, henvisninger: [] } };
  const udsnit = () => kald().filter((u) => u.startsWith('rpc/public_slaegt_udsnit'));
  const somAppen = async (slaegtId: string) => { // i den orden, siden gør det
    const { hentSlaegtRaekker } = await import('../slaegtRaekker');
    expect(await hentSlaegtRaekker()).toEqual(LISTE);
    const { hentUdsnit } = await import('../udsnit');
    const { fetchBesiddelseSlaegter } = await import('../public');
    const [u] = await Promise.all([hentUdsnit({ slaegtId }), fetchBesiddelseSlaegter()]);
    expect(u).toHaveProperty('udsnit');
  };
  beforeEach(() => {
    fetchMock.mockImplementation(async (url) => (String(url).includes('/slaegt?') ? json(LISTE) : String(url).includes('public_slaegt_udsnit') ? json(UDSNIT)
      : String(url).includes('public_besiddelse_slaegter') ? json({ besiddelser: [] }) : svar(String(url))));
  });
  test.each([['/slaegt/reventlow', '', '1'], ['/slaegt/reventlow/besiddelser', '?visning=kort', '1'], ['/slaegt/ask', '', '2'], ['/slaegt/ask/besiddelser', '?visning=kort', '2']])(
    '%s%s: appen spørger ikke om mere end skrivemåderne, og udsnittet hentes én gang', async (sti, soeg, id) => {
      t.spoergIndledning(sti, soeg);
      t.spoergTidligt(sti, soeg);
      await somAppen(id);
      const alle = kald();
      expect(new Set(alle).size).toBe(alle.length);
      expect(udsnit()).toEqual([`rpc/public_slaegt_udsnit?p_slaegt_id=${id}`]);
      expect(alle.filter((u) => /public_slaegt_(personer|familier)|coordinates|^estate/.test(u))).toEqual([]);
      const pins = alle.filter((u) => u.startsWith('feed_pin'));
      expect(pins).toHaveLength(soeg ? 0 : 1);
      const { hentUdsnit } = await import('../udsnit');
      await hentUdsnit({ slaegtId: id }); // næste gang spørger appen selv
      expect(udsnit()).toHaveLength(2);
    });
  test.each([['/slaegt/reventlow/stamtrae', '', '1'], ['/slaegt/ask/stamtrae', '?fokus=7', '2']])('%s%s: udsnittet og de små tabeller, men hverken indledning, besiddelser eller hele registret', async (sti, soeg, id) => {
    t.spoergIndledning(sti, soeg);
    t.spoergTidligt(sti, soeg);
    const { hentSlaegtRaekker } = await import('../slaegtRaekker');
    await hentSlaegtRaekker();
    const { hentUdsnit } = await import('../udsnit');
    expect(await hentUdsnit({ slaegtId: id })).toHaveProperty('udsnit');
    const alle = kald();
    expect(new Set(alle).size).toBe(alle.length);
    expect(udsnit()).toEqual([`rpc/public_slaegt_udsnit?p_slaegt_id=${id}`]);
    expect(alle.filter((u) => /public_slaegt_(personer|familier)|coordinates|^estate|besiddelse|^narrative|feed_pin/.test(u))).toEqual([]);
  });
  test('appen er hurtigst: den venter på startfilens udsnit og spørger ikke selv', async () => {
    let slip!: (r: Response) => void;
    fetchMock.mockImplementationOnce(() => new Promise((r) => { slip = r; }));
    t.spoergIndledning('/slaegt/ask', '');
    t.spoergTidligt('/slaegt/ask', '');
    const mig = t.hentMedTidlige(`${REST}rpc/public_slaegt_udsnit?p_slaegt_id=2`, med('test-attrap'));
    slip(json(LISTE));
    expect(await (await mig).json()).toMatchObject({ version: 1 });
    expect(udsnit()).toHaveLength(1);
  });
  test.each([['står ikke i listen', async () => json(LISTE.slice(0, 1))], ['ikke udgivet', async () => json(LISTE.map((s) => ({ ...s, status: 'inactive' })))], ['listen fejler', async () => json({}, 500)], ['nettet fejler', async () => { throw new TypeError('net'); }]])(
    '%s: intet udsnit', async (_navn, listen) => {
      fetchMock.mockImplementation(async (url) => (String(url).includes('/slaegt?') ? listen() : svar(String(url))));
      t.spoergIndledning('/slaegt/ask', '');
      t.spoergTidligt('/slaegt/ask', '');
      await new Promise((r) => setTimeout(r, 5));
      expect(kald()).toHaveLength(1);
    });
});

test('startfilens slægtsliste hænger: når appen selv henter den, venter udsnittet ikke længere', async () => {
  const LISTEN = `${REST}slaegt?select=id%2Cslug%2Cnavn%2Csorteringsnavn%2Cstatus&order=id.asc&offset=0&limit=1000`;
  let lister = 0;
  fetchMock.mockImplementation((url) => (String(url).includes('/slaegt?') && ++lister === 1 ? new Promise(() => {}) : Promise.resolve(json([]))));
  t.spoergIndledning('/slaegt/ask', '');
  t.spoergTidligt('/slaegt/ask', '');
  void t.hentMedTidlige(LISTEN, med('test-attrap')); // appens første spørgsmål får startfilens svar, der aldrig kommer
  const mig = t.hentMedTidlige(`${REST}rpc/public_slaegt_udsnit?p_slaegt_id=2`, med('test-attrap'));
  expect(await Promise.race([mig.then(() => 'svar'), new Promise((r) => setTimeout(() => r('venter'), 20))])).toBe('venter');
  await t.hentMedTidlige(LISTEN, med('test-attrap')); // »Prøv igen«
  expect((await t.hentMedTidlige(`${REST}rpc/public_slaegt_udsnit?p_slaegt_id=2`, med('test-attrap'))).status).toBe(200);
});
test.each(['active', 'historical', 'inactive', 'afventer', ''])('status »%s«: startfilen og appen er enige om, hvad der er udgivet', async (status) => {
  const { erUdgivetSlaegt } = await import('@daa/core');
  fetchMock.mockImplementation(async (url) => json(String(url).includes('/slaegt?') ? [{ id: 2, slug: 'ask', navn: 'Ask', status }] : []));
  t.spoergIndledning('/slaegt/ask', '');
  t.spoergTidligt('/slaegt/ask', '');
  await new Promise((r) => setTimeout(r, 5));
  expect(kald().some((u) => u.includes('public_slaegt_udsnit'))).toBe(erUdgivetSlaegt(status));
});

test.each(['/slaegt/ask/stamtrae', '/slaegt/ask/besiddelser'])('%s, en slægt koden ikke kender: kun slægtslisten, og appen spørger ikke igen', async (sti) => {
  t.spoergIndledning(sti, '');
  t.spoergTidligt(sti, '');
  const tidlige = kald();
  expect(tidlige).toHaveLength(1);
  const { hentSlaegtRaekker } = await import('../slaegtRaekker');
  expect(await hentSlaegtRaekker()).toEqual([]);
  expect(kald()).toEqual(tidlige);
});

describe('hvornår der spørges', () => {
  test.each(['/', '/person/1', '/redaktion'])('%s: ingen indledning', (sti) => {
    t.spoergIndledning(sti, '');
    expect(kald()).toEqual([]);
  });

  test.each(['/slaegtskab', '/soeg?q=x', '/stamtrae?fokus=7', '/slaegt/reventlow/besiddelser', '/besiddelse/1'])('%s: slægten, men ikke bladenes pins', (adresse) => {
    const [sti, soeg = ''] = adresse.split('?');
    t.spoergTidligt(sti, soeg && `?${soeg}`);
    expect(kald()).toContain('rpc/public_slaegt_personer');
    expect(kald().some((u) => u.startsWith('feed_pin'))).toBe(false);
  });

  test.each(['/person/1', '/redaktion', '/redaktion/person/1', '/x/y/z'])('%s: intet', (sti) => {
    t.spoergTidligt(sti, '');
    expect(kald()).toEqual([]);
  });

  test('et login, startfilen ikke kan bruge: intet', () => {
    window.localStorage.setItem('sb-test-auth-token', 'opdigtet');
    t.spoergTidligt('/', '');
    expect(kald()).toEqual([]);
  });

  test('siden begynder kun én gang, og forsidens fil hentes med', () => {
    window.history.replaceState(null, '', '/');
    t.begyndSiden();
    const antal = fetchMock.mock.calls.length;
    expect(fetchMock.mock.calls.filter(([u]) => u === '/api/forside-data')).toHaveLength(1);
    t.begyndSiden();
    expect(fetchMock.mock.calls).toHaveLength(antal);
  });
});

describe('hvem svaret gives til', () => {
  const antal = () => kald().filter((u) => u === 'rpc/public_slaegt_personer').length;

  test('samme login: svaret bruges, og kun én gang', async () => {
    login('token-a');
    t.spoergTidligt('/slaegtskab', '');
    expect(await (await t.hentMedTidlige(PERSONER, med('token-a'))).json()).toMatchObject({ version: 1 });
    expect(antal()).toBe(1);
    await t.hentMedTidlige(PERSONER, med('token-a'));
    expect(antal()).toBe(2);
  });

  test.each([['en anden bruger', 'token-b'], ['en gæst', 'test-attrap']])('%s får aldrig et medlems svar', async (_navn, token) => {
    login('token-a');
    t.spoergTidligt('/slaegtskab', '');
    await t.hentMedTidlige(PERSONER, med(token));
    expect(antal()).toBe(2);
    expect(fetchMock.mock.lastCall![1]).toEqual(med(token));
    await t.hentMedTidlige(PERSONER, med('token-a')); // og svaret er smidt væk
    expect(antal()).toBe(3);
  });

  test('et medlem får ikke gæstens svar', async () => {
    t.spoergTidligt('/slaegtskab', '');
    await t.hentMedTidlige(PERSONER, med('token-a'));
    expect(antal()).toBe(2);
  });

  test('et gammelt svar bruges ikke', async () => {
    vi.useFakeTimers();
    t.spoergTidligt('/slaegtskab', '');
    vi.advanceTimersByTime(30_001);
    await t.hentMedTidlige(PERSONER, med('test-attrap'));
    expect(antal()).toBe(2);
  });

  test.each<[string, RequestInit]>([
    ['kan afbrydes', { ...med('test-attrap'), signal: new AbortController().signal }],
    ['beder om én række', { headers: { ...med('test-attrap').headers, Accept: 'application/vnd.pgrst.object+json' } }],
  ])('et kald, der %s, stilles selv', async (_navn, init) => {
    t.spoergTidligt('/slaegtskab', '');
    await t.hentMedTidlige(PERSONER, init);
    expect(antal()).toBe(2);
  });

  test('databasens fejl gives videre, så en presset database ikke spørges en gang mere', async () => {
    fetchMock.mockImplementationOnce(async () => json({ code: '57014' }, 500));
    t.spoergTidligt('/slaegtskab', '');
    expect((await t.hentMedTidlige(PERSONER, med('test-attrap'))).status).toBe(500);
    expect(antal()).toBe(1);
  });

  test('et netudfald: appen spørger selv', async () => {
    fetchMock.mockImplementationOnce(async () => { throw new TypeError('net'); });
    t.spoergTidligt('/slaegtskab', '');
    expect(await (await t.hentMedTidlige(PERSONER, med('test-attrap'))).json()).toMatchObject({ version: 1 });
    expect(antal()).toBe(2);
  });

  test('en skrivning til samme adresse går altid til databasen', async () => {
    t.spoergTidligt('/slaegtskab', '');
    await t.hentMedTidlige(PERSONER, { method: 'POST', ...med('test-attrap') });
    expect(fetchMock.mock.lastCall![1]).toMatchObject({ method: 'POST' });
    expect(antal()).toBe(2);
  });
});
