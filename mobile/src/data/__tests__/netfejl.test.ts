// Tabt forbindelse (#552): fejlteksten, som den faktisk når appen (Expos fetch gennem supabase-js), og tidsgrænsen på skrivning.
import { createClient } from '@supabase/supabase-js';
import { FetchError } from 'expo/src/winter/fetch/FetchErrors';

const mockRpc = jest.fn();
jest.mock('../../lib/supabase', () => ({ supabase: { rpc: (...a: unknown[]) => Object.assign(Promise.resolve(mockRpc(...a)), { setHeader() { return this; } }) } }));

import { erUafklaret, oversaetFejl, oversaetLaeseFejl, submitChange } from '../redaktionWrite';

const SKRIV = 'Vi fik intet svar, så vi ved ikke, om ændringen er gemt. Luk, vent et øjeblik, og se efter på siden, før du prøver igen.';
const LAES = 'Ingen forbindelse. Prøv igen.';

const klient = () => createClient('https://eksempel.invalid', 'opdigtet-noegle', {
  auth: { persistSession: false, autoRefreshToken: false },
  global: { fetch: () => Promise.reject(FetchError.createFromError(new Error('The network connection was lost.'))) },
});

test('rpc gennem postgrest: enhedens fejltekst oversættes', async () => {
  const { error } = await klient().rpc('red_tilfoej_embede', {});
  expect(error!.message).toContain('fetch failed: The network connection was lost.');
  expect(oversaetFejl(error!.message)).toBe(SKRIV);
  expect(oversaetLaeseFejl(error!.message)).toBe(LAES);
});

test('login gennem auth-js: enhedens fejltekst giver læseteksten', async () => {
  const { error } = await klient().auth.signInWithPassword({ email: 'u1@example.dk', password: 'opdigtet' });
  expect(error!.message).toContain('fetch failed');
  expect(oversaetLaeseFejl(error!.message)).toBe(LAES);
});

test('oversaetLaeseFejl: andre fejl oversættes som før', () => {
  expect(oversaetLaeseFejl('kun redaktion')).toBe('Kræver redaktør-rettigheder.');
});

test('erUafklaret: kun tabt forbindelse og udløbet frist; et svar fra databasen er et svar', () => {
  expect(erUafklaret('TypeError: fetch failed: The network connection was lost.')).toBe(true);
  expect(erUafklaret('canceling statement due to statement timeout')).toBe(false);
  expect(erUafklaret('kun redaktion')).toBe(false);
});

describe('submitChange: et kald uden svar', () => {
  const aendring = { art: 'haendelseStatus', subjektType: 'person', subjektId: '900001', haendelseId: 900002, status: 'skjult' } as const;
  beforeEach(() => { jest.useFakeTimers(); mockRpc.mockReset(); });
  afterEach(() => { jest.useRealTimers(); });

  it('ender efter 130 sekunder (over databasens 2 minutter) i skriveteksten, og et senere svar ignoreres', async () => {
    let svar!: (v: unknown) => void;
    mockRpc.mockReturnValue(new Promise((r) => { svar = r; }));
    const udfald = jest.fn();
    const uafklaret: boolean[] = [];
    const kald = submitChange(aendring, { dryRun: false })
      .then(udfald, (e: Error) => { uafklaret.push(erUafklaret(e.message)); udfald(oversaetFejl(e.message)); });
    await jest.advanceTimersByTimeAsync(129_999);
    expect(udfald).not.toHaveBeenCalled();
    await jest.advanceTimersByTimeAsync(1);
    await kald;
    svar({ data: 1, error: null });
    await jest.advanceTimersByTimeAsync(0);
    expect(udfald.mock.calls).toEqual([[SKRIV]]);
    expect(uafklaret).toEqual([true]);
  });

  it('et svar inden grænsen efterlader ingen timer', async () => {
    mockRpc.mockResolvedValue({ data: 1, error: null });
    await submitChange(aendring, { dryRun: false });
    expect(jest.getTimerCount()).toBe(0);
  });
});
