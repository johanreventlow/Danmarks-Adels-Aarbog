// @vitest-environment jsdom
// #622 trin 4, opgave 11: startfilen beder om personens kreds, før appen er landet. Kun på en personside og kun uden tegn på et login (biografiens kontraktversion
// er ens for alle og hentes altid); svaret gives
// højst én gang, og en fejl giver »intet svar«, så appen spørger selv. Opdigtede data.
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

  test.each(['/person/1#access_token=opdigtet&type=magiclink', '/person/1#type=recovery&access_token=opdigtet', '/person/1?code=opdigtet', '/person/1?x=1&code=opdigtet'])('loginsvar i adressen (%s): intet kald', (adresse) => {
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
