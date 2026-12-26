// #860 R39-02: et tabt svar må ikke give to ens poster. Kører gennem den rigtige supabase-klient, så headeren ses på selve kaldet.
import { createClient } from '@supabase/supabase-js';

type Kald = { fn: string; noegle: string | null; krop: Record<string, unknown> };
const mockKald: Kald[] = [];
let mockSvar: (k: Kald) => Promise<Response> | Response;
jest.mock('expo-crypto', () => ({ randomUUID: () => jest.requireActual('node:crypto').randomUUID() }));
jest.mock('../../lib/supabase', () => ({ supabase: null }));

import { GemtUdenSvarFejl } from '../handling';
import { erUafklaret, nulstilUafklarede, submitChange, type Change } from '../redaktionWrite';

const json = (v: unknown, status = 200) => new Response(JSON.stringify(v), { status, headers: { 'content-type': 'application/json' } });
const tabt = () => Promise.reject(new TypeError('fetch failed: The network connection was lost.'));
const OPSLAG = 'red_min_handling';
const intet = () => json({ saet: [], antal: 0 });
const fundet = (...poster: { type: string; id: number }[]) => json({ saet: [{ id: 1, reverteret_af: null, poster }], antal: 1 });
const skrivekald = () => mockKald.filter((k) => k.fn !== OPSLAG);
const opslag = () => mockKald.filter((k) => k.fn === OPSLAG);

beforeAll(() => {
  const klient = createClient('https://eksempel.invalid', 'opdigtet-noegle', {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { fetch: async (url, init) => {
      const k = { fn: String(url).split('/rpc/')[1], noegle: new Headers(init?.headers).get('x-daa-handling'), krop: JSON.parse(String(init?.body ?? '{}')) };
      mockKald.push(k);
      return mockSvar(k);
    } },
  });
  (jest.requireMock('../../lib/supabase') as { supabase: unknown }).supabase = klient;
});
beforeEach(() => { mockKald.length = 0; nulstilUafklarede(); });

const person = (navn = 'Eksempel Person') => ({ art: 'opretPerson', subjektType: 'person', subjektId: '', payload: { navn, levende: false } }) as Change;
const gods: Change = { art: 'opretEstate', subjektType: 'estate', subjektId: '', payload: { navn: 'Eksempelgård' } };
const kilde: Change = { art: 'opretKilde', subjektType: 'source', subjektId: '', payload: { titel: 'Eksempelbog' } };
const gem = (c: Change) => submitChange(c, { dryRun: false });
const fejl = (c: Change) => gem(c).then(() => { throw new Error('skulle fejle'); }, (e: Error) => e);

test('hvert gem sender en gyldig nøgle, og to gem får hver sin', async () => {
  mockSvar = () => json(900001);
  await gem(person()); await gem(person());
  await gem({ art: 'setPrivat', subjektType: 'person', subjektId: '900001', payload: { privat: true } } as Change);
  const noegler = mockKald.map((k) => k.noegle);
  expect(noegler).toHaveLength(3);
  noegler.forEach((n) => expect(n).toMatch(/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/));
  expect(new Set(noegler).size).toBe(3);
});

test('tabt svar, men gemt: oprettelsen lykkes med personens id og sendes ikke igen', async () => {
  mockSvar = (k) => (k.fn === OPSLAG ? fundet({ type: 'person', id: 900001 }) : tabt());
  expect(await gem(person())).toMatchObject({ result: 900001 });
  expect(skrivekald()).toHaveLength(1);
  expect(opslag()[0].krop).toEqual({ p_noegle: skrivekald()[0].noegle });
});

test('tabt svar, ikke fundet: uafklaret; et nyt forsøg slår først op og genbruger nøglen', async () => {
  mockSvar = (k) => (k.fn === OPSLAG ? intet() : tabt());
  expect(erUafklaret((await fejl(person())).message)).toBe(true);
  const noegle = skrivekald()[0].noegle;
  mockKald.length = 0;
  mockSvar = (k) => (k.fn === OPSLAG ? intet() : json(900002));
  expect(await gem(person())).toMatchObject({ result: 900002 });
  expect(mockKald.map((k) => k.fn)).toEqual([OPSLAG, 'red_opret_person']);
  expect(opslag()[0].krop.p_noegle).toBe(noegle);
  expect(skrivekald()[0].noegle).toBe(noegle);
});

test('det første kald lander sent: det nye forsøg siger det og sender intet; et bevidst nyt tryk derefter virker', async () => {
  mockSvar = (k) => (k.fn === OPSLAG ? intet() : tabt());
  await fejl(person());
  mockSvar = (k) => (k.fn === OPSLAG ? fundet({ type: 'person', id: 900003 }) : json(900999));
  const e = await fejl(person());
  expect(e).toBeInstanceOf(GemtUdenSvarFejl);
  expect(e.message).toMatch(/forrige forsøg blev gemt/);
  expect(skrivekald()).toHaveLength(1);
  expect(await gem(person())).toMatchObject({ result: 900999 });
});

test.each([
  ['netfejl', () => tabt()],
  ['afvisning', () => json({ code: '42501', message: 'kun redaktion' }, 403)],
  ['ugyldigt svar', () => json(null)],
])('opslaget giver %s: der sendes intet nyt, før det er afklaret', async (_navn, svar) => {
  mockSvar = (k) => (k.fn === OPSLAG ? svar() : tabt());
  await fejl(person());
  mockSvar = (k) => (k.fn === OPSLAG ? svar() : json(900999));
  expect(erUafklaret((await fejl(person())).message)).toBe(true);
  expect(skrivekald()).toHaveLength(1);
});

test('en anden person er ikke et genforsøg', async () => {
  mockSvar = (k) => (k.fn === OPSLAG ? intet() : tabt());
  await fejl(person('Eksempel A'));
  mockKald.length = 0;
  mockSvar = () => json(900004);
  await gem(person('Eksempel B'));
  expect(mockKald.map((k) => k.fn)).toEqual(['red_opret_person']);
});

test('gods: gemt uden svar er gemt; en senere, bevidst oprettelse med samme navn er tilladt', async () => {
  mockSvar = (k) => (k.fn === OPSLAG ? fundet({ type: 'estate', id: 900005 }) : tabt());
  expect(await gem(gods)).toMatchObject({ dryRun: false, result: undefined });
  mockSvar = () => json(900006);
  expect(await gem(gods)).toMatchObject({ result: 900006 });
});

test.each([
  ['kilde (ikke en post i historikken)', kilde, () => fundet()],
  ['person, når opslaget er tvetydigt', person(), () => fundet({ type: 'person', id: 1 }, { type: 'person', id: 2 })],
])('%s: gemt, men uden id; et nyt tryk opretter ikke igen', async (_navn, c, svar) => {
  mockSvar = (k) => (k.fn === OPSLAG ? svar() : tabt());
  expect(await fejl(c)).toBeInstanceOf(GemtUdenSvarFejl);
  mockSvar = (k) => (k.fn === OPSLAG ? svar() : json(900999));
  expect(await fejl(c)).toBeInstanceOf(GemtUdenSvarFejl);
  expect(skrivekald()).toHaveLength(1);
});

test('en gateway-fejl er et tabt svar; databasens afvisning er et svar', async () => {
  mockSvar = (k) => (k.fn === OPSLAG ? intet() : new Response('Bad Gateway', { status: 502 }));
  expect(erUafklaret((await fejl(person())).message)).toBe(true);
  nulstilUafklarede(); mockKald.length = 0;
  mockSvar = () => json({ code: '42501', message: 'kun redaktion' }, 403);
  expect(await fejl(person())).toMatchObject({ message: 'kun redaktion', code: '42501' });
  expect(opslag()).toHaveLength(0);
});

test('en rettelse slås ikke op, men er uafklaret', async () => {
  mockSvar = tabt;
  expect(erUafklaret((await fejl({ art: 'setPrivat', subjektType: 'person', subjektId: '900001', payload: { privat: true } } as Change)).message)).toBe(true);
  expect(opslag()).toHaveLength(0);
});

test('forbindelsen ryger midt i svaret: enhedens rå fejltekst er også et tabt svar', async () => {
  const afbrudt = () => Object.assign(new Response('', { status: 200 }), { text: () => Promise.reject(new Error('The network connection was lost.')) });
  mockSvar = (k) => (k.fn === OPSLAG ? fundet({ type: 'person', id: 900007 }) : afbrudt());
  expect(await gem(person())).toMatchObject({ result: 900007 });
  expect(skrivekald()).toHaveLength(1);
});

test('et fortrudt forsøg tæller ikke som gemt', async () => {
  mockSvar = (k) => (k.fn === OPSLAG ? intet() : tabt());
  await fejl(person());
  mockSvar = (k) => (k.fn === OPSLAG ? json({ saet: [{ id: 1, reverteret_af: 2, poster: [] }], antal: 1 }) : json(900008));
  expect(await gem(person())).toMatchObject({ result: 900008 });
});

const p = { subjektType: 'person', subjektId: '900001' };
test.each<[string, Change]>([
  ['opretFakta', { ...p, art: 'opretFakta', felt: 'dekoration', vaerdi: 'Eksempelorden' }],
  ['fakta', { ...p, art: 'fakta', felt: 'tilnavn', vaerdi: 'Eksempel' }],
  ['tilfoejOplysning', { ...p, art: 'tilfoejOplysning', factId: '900010', felt: 'titel', vaerdi: 'eksempel' }],
  ['redigerOplysning', { ...p, art: 'redigerOplysning', assertionId: '900011', felt: 'titel', vaerdi: 'eksempel' }],
  ['markerForaeldreUkendt', { ...p, art: 'markerForaeldreUkendt', vaerdi: 'forælder ukendt' }],
])('%s: et nyt forsøg slår op og sender ikke igen', async (_art, c) => {
  mockSvar = (k) => (k.fn === OPSLAG ? intet() : tabt());
  expect(erUafklaret((await fejl(c)).message)).toBe(true);
  mockSvar = (k) => (k.fn === OPSLAG ? fundet() : json(1));
  expect(await fejl(c)).toBeInstanceOf(GemtUdenSvarFejl);
  expect(skrivekald()).toHaveLength(1);
});

test('minihistorie: gemt uden id, aldrig en stille succes (kilderne skal bruge id\'et)', async () => {
  mockSvar = (k) => (k.fn === OPSLAG ? fundet({ type: 'person', id: 900001 }) : tabt());
  expect(await fejl({ ...p, art: 'opretStory', payload: { tekst: 'Eksempeltekst' } })).toBeInstanceOf(GemtUdenSvarFejl);
});

test('hverken skrivekaldet eller opslaget svarer: uafklaret efter 130 + 10 sekunder', async () => {
  jest.useFakeTimers();
  try {
    mockSvar = () => new Promise<Response>(() => undefined);
    const udfald = jest.fn();
    const kald = fejl(person()).then((e) => udfald(erUafklaret(e.message)));
    await jest.advanceTimersByTimeAsync(139_000);
    expect(udfald).not.toHaveBeenCalled();
    await jest.advanceTimersByTimeAsync(2_000);
    await kald;
    expect(udfald).toHaveBeenCalledWith(true);
  } finally { jest.useRealTimers(); }
});
