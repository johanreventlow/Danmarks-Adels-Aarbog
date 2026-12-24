// @vitest-environment jsdom
// #622 trin 4, opgave 11: startfilen beder om personens kreds, før appen er landet: som gæst, eller med et gyldigt gemt login (og så også rollen). Biografiens
// kontraktversion hentes altid. Svaret gives højst én gang og kun til den, det er hentet for; en fejl giver »intet svar«, så appen spørger selv. Opdigtede data.
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';

const fetchMock = vi.fn();
const svar = (status: number, krop: string) => new Response(krop, { status });
let t: typeof import('../tidligKreds');
const paa = (adresse: string) => { window.history.replaceState(null, '', adresse); t.begynd(); };
const kaldt = () => fetchMock.mock.calls.map(([url]) => String(url).split('/rest/v1/')[1]);

beforeEach(async () => {
  vi.resetModules();
  t = await import('../tidligKreds');
  window.localStorage.clear();
  fetchMock.mockReset().mockImplementation(async (url: string) => (url.endsWith('public_person_kreds') ? svar(200, '{"version":1}') : svar(200, '2')));
  vi.stubGlobal('fetch', fetchMock);
});
afterEach(() => { vi.unstubAllGlobals(); vi.restoreAllMocks(); });

describe('hvornår der spørges', () => {
  test('en gæst på /person/<tal>: kredsen og kontraktens version, med den offentlige nøgle og id\'et som tekst', async () => {
    paa('/person/9007199254740993');
    expect(kaldt()).toEqual(['rpc/public_person_kreds', 'rpc/narrative_record_contract_version']);
    const [url, o] = fetchMock.mock.calls[0];
    expect(url).toBe('https://test.invalid/rest/v1/rpc/public_person_kreds');
    expect(o).toMatchObject({ method: 'POST', body: '{"p_person_id":"9007199254740993"}', headers: { apikey: 'test-attrap', Authorization: 'Bearer test-attrap' } });
    expect(await t.tag('9007199254740993', null)).toEqual({ data: { version: 1 }, error: null });
    expect(await t.tagVersion()).toEqual({ data: 2, error: null });
  });

  test.each(['/', '/personer', '/person/', '/person/abc', '/person/1/mere', '/slaegt/reventlow/stamtrae?fokus=1', '/slaegtskab/1/2', '/redaktion/person/1'])('%s: intet kald', (sti) => {
    paa(sti);
    expect(kaldt()).toEqual([]);
    expect([t.tag('1', null), t.tagVersion()]).toEqual([null, null]);
  });

  test.each(['sb-test-auth-token', 'sb-test-auth-token.0', 'sb-test-auth-token-code-verifier'])('gemt login (%s): kun kontraktversionen, med den offentlige nøgle', (noegle) => {
    window.localStorage.setItem('andet', 'x');
    window.localStorage.setItem(noegle, 'opdigtet');
    paa('/person/1');
    expect(kaldt()).toEqual(['rpc/narrative_record_contract_version']);
    expect(fetchMock.mock.calls[0][1]).toMatchObject({ headers: { Authorization: 'Bearer test-attrap' } });
    expect(t.tag('1', null)).toBeNull();
  });

  test.each(['/person/1#access_token=opdigtet&type=magiclink', '/person/1#type=recovery&access_token=opdigtet', '/person/1?code=opdigtet', '/person/1?x=1&code=opdigtet'])('loginsvar i adressen (%s): kun versionen hentes', (adresse) => {
    paa(adresse);
    expect(kaldt()).toEqual(['rpc/narrative_record_contract_version']);
  });

  test('localStorage kan ikke læses: personen hentes ikke, og startfilen fortsætter', () => {
    vi.spyOn(window, 'localStorage', 'get').mockImplementation(() => { throw new DOMException('spærret', 'SecurityError'); });
    expect(() => paa('/person/1')).not.toThrow();
    expect(kaldt()).toEqual(['rpc/narrative_record_contract_version']);
  });

  test('andre nøgler i localStorage er ikke et login', () => {
    window.localStorage.setItem('daa-mig', '1');
    paa('/person/1');
    expect(kaldt()).toHaveLength(2);
  });
});

describe('overleveringen', () => {
  test('svaret gives én gang', async () => {
    paa('/person/1');
    expect(await t.tag('1', null)).not.toBeNull();
    expect(t.tag('1', null)).toBeNull();
    expect(await t.tagVersion()).not.toBeNull();
    expect(t.tagVersion()).toBeNull();
  });

  test('spørges der om en anden person, er svaret forældet og kommer ikke igen', () => {
    paa('/person/1');
    expect(t.tag('2', null)).toBeNull();
    expect(t.tag('1', null)).toBeNull();
  });

  test('svaret gives kun til den, det er hentet for: gæst til medlem, medlem til gæst og A til B', async () => {
    paa('/person/1');
    expect(t.tag('1', 'a')).toBeNull();
    expect(t.tag('1', null)).toBeNull(); // og er så væk
    for (const spoerger of [null, 'b']) {
      t.gem('1', 'a', Promise.resolve({ data: 'opdigtet', error: null }));
      expect(t.tag('1', spoerger)).toBeNull();
      expect(t.tag('1', 'a')).toBeNull();
    }
    t.gem('1', 'a', Promise.resolve({ data: 'opdigtet', error: null }));
    expect(await t.tag('1', 'a')).toEqual({ data: 'opdigtet', error: null });
  });

  test('kasser(): kredsen er væk; versionen er ikke personlig og bliver', async () => {
    paa('/person/1');
    t.kasser();
    expect(t.tag('1', null)).toBeNull();
    expect(await t.tagVersion()).toEqual({ data: 2, error: null });
  });

  test('»findes ikke« (null) er et svar, ikke en fejl', async () => {
    fetchMock.mockImplementation(async () => svar(200, 'null'));
    paa('/person/1');
    expect(await t.tag('1', null)).toEqual({ data: null, error: null });
  });

  test.each([
    ['nettet svigter', async () => { throw new TypeError('Failed to fetch'); }],
    ['funktionen findes ikke', async () => svar(404, '{"code":"PGRST202"}')],
    ['databasen fejler', async () => svar(500, 'nej')],
    ['svaret er ikke JSON', async () => svar(200, '<html>')],
    ['fetch kaster straks', () => { throw new Error('opdigtet'); }],
  ])('%s: intet svar, og intet kastes', async (_navn, lav) => {
    fetchMock.mockImplementation(lav);
    paa('/person/1');
    expect(await t.tag('1', null)).toBeNull();
    expect(await t.tagVersion()).toBeNull();
  });
});

describe('et gemt login (#622)', () => {
  const NAVN = 'sb-test-auth-token';
  const om = (sek: number) => Math.floor(Date.now() / 1000) + sek;
  const login = (aendr: object = {}) => ({ access_token: 'opdigtet-a', refresh_token: 'opdigtet-r', expires_at: om(3600), user: { id: 'u1' }, ...aendr });
  const gemt = (v: unknown, navn = NAVN) => window.localStorage.setItem(navn, typeof v === 'string' ? v : JSON.stringify(v));
  const KUN_VERSION = ['rpc/narrative_record_contract_version'];
  let profil: () => Promise<Response>;
  beforeEach(() => {
    profil = async () => svar(200, '[{"rolle":"redaktion"}]');
    fetchMock.mockImplementation(async (url: string) => (url.includes('/profiles') ? profil() : url.endsWith('public_person_kreds') ? svar(200, '{"version":1}') : svar(200, '2')));
  });

  test('nøglen er den, Supabase-klienten selv bruger', async () => {
    const { createClient } = await vi.importActual<typeof import('@supabase/supabase-js')>('@supabase/supabase-js');
    for (const url of ['https://test.invalid', 'https://abcdefgh.supabase.co', 'https://localhost:54622']) {
      const klient = createClient(url, 'test-attrap', { auth: { persistSession: false, autoRefreshToken: false } });
      expect(t.loginNoegle(url)).toBe((klient as unknown as { storageKey: string }).storageKey);
    }
  });

  test('gyldigt: person og rolle med loginet, versionen med den offentlige nøgle; loginet står kun i Authorization', async () => {
    gemt(login());
    paa('/person/1');
    expect(kaldt()).toEqual(['rpc/public_person_kreds', 'profiles?select=rolle&id=eq.u1', ...KUN_VERSION]);
    expect(fetchMock.mock.calls.map(([, o]) => o.headers.Authorization)).toEqual(['Bearer opdigtet-a', 'Bearer opdigtet-a', 'Bearer test-attrap']);
    expect(JSON.stringify(fetchMock.mock.calls.map(([url, o]) => [url, o.body]))).not.toContain('opdigtet-');
    expect(await t.tag('1', 'u1')).toEqual({ data: { version: 1 }, error: null });
    expect(await t.tagRolle('u1')).toBe('redaktion');
    expect(t.tagRolle('u1')).toBeNull(); // højst én gang
  });

  test('personen og rollen gives kun til samme bruger', () => {
    for (const spoerger of [null, 'u2']) {
      gemt(login());
      paa('/person/1');
      expect(t.tag('1', spoerger)).toBeNull();
      expect(t.tag('1', 'u1')).toBeNull();
      if (spoerger) expect([t.tagRolle(spoerger), t.tagRolle('u1')]).toEqual([null, null]);
    }
  });

  test('90 sekunder er grænsen', () => {
    vi.useFakeTimers({ now: 1_900_000_000_000 });
    gemt(login({ expires_at: om(90) }));
    paa('/person/1');
    expect(kaldt()).toHaveLength(3);
    fetchMock.mockClear();
    gemt(login({ expires_at: om(89) }));
    paa('/person/1');
    expect(kaldt()).toEqual(KUN_VERSION);
    vi.useRealTimers();
  });

  test.each<[string, unknown]>([
    ['udløbet', login({ expires_at: 1 })], ['uden udløb', login({ expires_at: undefined })], ['uden refresh_token', login({ refresh_token: undefined })],
    ['uden access_token', login({ access_token: '' })], ['uden bruger', login({ user: undefined })], ['ikke JSON', 'base64-opdigtet'], ['null', 'null'],
  ])('%s: ved ikke, så hverken person eller rolle hentes', (_navn, v) => {
    gemt(v);
    paa('/person/1');
    expect([kaldt(), t.tag('1', 'u1'), t.tag('1', null), t.tagRolle('u1')]).toEqual([KUN_VERSION, null, null, null]);
  });

  test('et andet projekts login, eller to nøgler: ved ikke', () => {
    gemt(login(), 'sb-andet-auth-token');
    paa('/person/1');
    expect(kaldt()).toEqual(KUN_VERSION);
    fetchMock.mockClear();
    gemt(login());
    paa('/person/1');
    expect(kaldt()).toEqual(KUN_VERSION);
  });

  test('ingen række i profiles er »medlem«, som i auth.ts', async () => {
    profil = async () => svar(200, '[]');
    gemt(login());
    paa('/person/1');
    expect(await t.tagRolle('u1')).toBe('medlem');
  });

  test.each<[string, () => Promise<Response>]>([
    ['401', async () => svar(401, '{"code":"PGRST303"}')], ['500', async () => svar(500, 'nej')], ['nettet svigter', async () => { throw new TypeError('Failed to fetch'); }],
    ['ikke en liste', async () => svar(200, '{}')], ['to rækker', async () => svar(200, '[{"rolle":"medlem"},{"rolle":"medlem"}]')], ['rolle uden tekst', async () => svar(200, '[{"rolle":null}]')],
  ])('rolleopslaget: %s er aldrig en rolle', async (_navn, lav) => {
    profil = lav;
    gemt(login());
    paa('/person/1');
    expect(await t.tagRolle('u1')).toBeNull();
  });

  test('kasser() rydder også rollen', () => {
    gemt(login());
    paa('/person/1');
    t.kasser();
    expect([t.tag('1', 'u1'), t.tagRolle('u1')]).toEqual([null, null]);
  });
});
