const mockMaybeSingle = jest.fn();
const mockSignInPw = jest.fn();
const mockSignOutSb = jest.fn();
jest.mock('../supabase', () => ({ supabase: {
  from: () => ({ select: () => ({ eq: () => ({ maybeSingle: () => mockMaybeSingle() }) }) }),
  auth: { signInWithPassword: (...a: unknown[]) => mockSignInPw(...a), signOut: () => mockSignOutSb() },
} }));

import AsyncStorage from '@react-native-async-storage/async-storage';
import { fetchProfile, mapProfileRow, ROLLE_UDFALD, signIn, signOut } from '../auth';

describe('mapProfileRow', () => {
  it('defaulter til medlem når row mangler', () => {
    expect(mapProfileRow(null)).toEqual({ rolle: 'medlem', reventlowPersonId: null });
  });
  it('mapper redaktion-row', () => {
    expect(mapProfileRow({ rolle: 'redaktion', reventlow_person_id: 42 }))
      .toEqual({ rolle: 'redaktion', reventlowPersonId: '42' });
  });
  it('ukendt rolle falder til medlem', () => {
    expect(mapProfileRow({ rolle: 'noget', reventlow_person_id: null }).rolle).toBe('medlem');
  });
});

describe('fetchProfile / signIn — fejlet rolleopslag (review 37 W6)', () => {
  beforeEach(() => {
    jest.spyOn(console, 'warn').mockImplementation(() => undefined);
    mockMaybeSingle.mockReset(); mockSignInPw.mockReset(); mockSignOutSb.mockReset();
    mockSignOutSb.mockResolvedValue({});
  });
  afterEach(() => jest.restoreAllMocks());

  it('ingen profilrække er legitimt medlem', async () => {
    mockMaybeSingle.mockResolvedValue({ data: null, error: null });
    await expect(fetchProfile('u1')).resolves.toEqual({ rolle: 'medlem', reventlowPersonId: null });
  });
  it('forespørgselsfejl kastes i stedet for at give medlem', async () => {
    mockMaybeSingle.mockResolvedValue({ data: null, error: { message: 'timeout' } });
    await expect(fetchProfile('u1')).rejects.toThrow(ROLLE_UDFALD);
  });
  it('netværksfejl (kastet) bliver også til rolle-fejl', async () => {
    mockMaybeSingle.mockRejectedValue(new Error('offline'));
    await expect(fetchProfile('u1')).rejects.toThrow(ROLLE_UDFALD);
  });
  it('signIn logger ud og kaster når rollen ikke kan hentes', async () => {
    mockSignInPw.mockResolvedValue({ data: { user: { id: 'u1' } }, error: null });
    mockMaybeSingle.mockResolvedValue({ data: null, error: { message: 'x' } });
    await expect(signIn('a@b.dk', 'pw')).rejects.toThrow(ROLLE_UDFALD);
    expect(mockSignOutSb).toHaveBeenCalledTimes(1);
  });
  it('signIn lykkes med rolle', async () => {
    mockSignInPw.mockResolvedValue({ data: { user: { id: 'u1' } }, error: null });
    mockMaybeSingle.mockResolvedValue({ data: { rolle: 'redaktion', reventlow_person_id: 3 }, error: null });
    await expect(signIn('a@b.dk', 'pw')).resolves.toEqual({ userId: 'u1', rolle: 'redaktion', reventlowPersonId: '3' });
    expect(mockSignOutSb).not.toHaveBeenCalled();
  });
});

describe('signOut, når et udløbet login ikke kan fornys (nettet er væk)', () => {
  const URL_ATTRAP = 'https://kopitest.example.invalid';
  // Nøglen fra den rigtige klient: skifter supabase-js navn, skal testen opdage det.
  const { createClient } = jest.requireActual<typeof import('@supabase/supabase-js')>('@supabase/supabase-js');
  const NOEGLE = (createClient(URL_ATTRAP, 'opdigtet', { auth: { persistSession: false, autoRefreshToken: false } }).auth as unknown as { storageKey: string }).storageKey;
  const foer = process.env.EXPO_PUBLIC_SUPABASE_URL;
  beforeEach(async () => {
    process.env.EXPO_PUBLIC_SUPABASE_URL = URL_ATTRAP; // Expos byggetrin holder fast i objektet, så værdien sættes direkte
    mockSignOutSb.mockReset();
    await AsyncStorage.setItem(NOEGLE, 'opdigtet');
    await AsyncStorage.setItem('andet', 'bliver');
  });
  afterEach(() => { if (foer === undefined) delete process.env.EXPO_PUBLIC_SUPABASE_URL; else process.env.EXPO_PUBLIC_SUPABASE_URL = foer; });

  it('klienten melder fejl og lader loginet ligge: vi sletter det, og kun det', async () => {
    const loginVed: (string | null)[] = [];
    mockSignOutSb.mockImplementation(async () => { const l = await AsyncStorage.getItem(NOEGLE); loginVed.push(l); return { error: l ? { name: 'AuthRetryableFetchError' } : null }; });
    await signOut();
    expect(loginVed).toEqual(['opdigtet', null]); // anden gang uden login, så klienten melder SIGNED_OUT
    expect(await AsyncStorage.getItem(NOEGLE)).toBeNull();
    expect(await AsyncStorage.getItem('andet')).toBe('bliver');
  });
  it('lykkes det, rører vi ikke lageret selv', async () => {
    mockSignOutSb.mockResolvedValue({ error: null });
    await signOut();
    expect(await AsyncStorage.getItem(NOEGLE)).toBe('opdigtet');
  });
});
