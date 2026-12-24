// Review 37 W6: et udfald i rolleopslaget må ikke stille gøre en redaktør til »medlem«.
import { beforeEach, describe, expect, test, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  profil: vi.fn(),
  signInWithPassword: vi.fn(),
  getSession: vi.fn(),
  signOut: vi.fn(),
  login: vi.fn(),
}));

vi.mock('../supabase', () => ({
  supabase: {
    auth: { signInWithPassword: mocks.signInWithPassword, getSession: mocks.getSession, signOut: mocks.signOut },
    from: () => { const q = { select: () => q, eq: () => q, setHeader: (_n: string, v: string) => { mocks.login(v); return q; }, maybeSingle: () => mocks.profil() }; return q; },
  },
}));

const { tagRolle } = vi.hoisted(() => ({ tagRolle: vi.fn() }));
vi.mock('../data/tidligKreds', () => ({ tagRolle, loginNoegle: () => 'sb-test-auth-token' }));

import { LOGIN_UDFALD, ROLLE_UDFALD, currentSession, loginFejlTekst, signIn } from '../data/auth';

const bruger = { id: 'u1', email: 'red@example.dk' };

beforeEach(() => {
  vi.clearAllMocks();
  vi.spyOn(console, 'warn').mockImplementation(() => undefined);
  mocks.signInWithPassword.mockResolvedValue({ data: { user: bruger }, error: null });
  mocks.getSession.mockResolvedValue({ data: { session: { user: bruger, access_token: 'opdigtet-a' } }, error: null });
  mocks.signOut.mockResolvedValue({ error: null });
  tagRolle.mockReturnValue(null);
});

describe('rolleopslag', () => {
  test('redaktion-profil giver redaktion', async () => {
    mocks.profil.mockResolvedValue({ data: { rolle: 'redaktion' }, error: null });
    expect((await signIn('red@example.dk', 'x')).role).toBe('redaktion');
  });

  test('eget login: rollen slås op med det login, svaret gav, ikke med det, klienten har imens', async () => {
    mocks.signInWithPassword.mockResolvedValue({ data: { user: bruger, session: { access_token: 'opdigtet-b' } }, error: null });
    mocks.profil.mockResolvedValue({ data: { rolle: 'redaktion' }, error: null });
    await signIn('red@example.dk', 'x');
    expect(mocks.login.mock.calls).toEqual([['Bearer opdigtet-b']]);
  });

  test('en rigtig, tom profil giver medlem', async () => {
    mocks.profil.mockResolvedValue({ data: null, error: null });
    expect((await signIn('red@example.dk', 'x')).role).toBe('medlem');
  });

  test('en databasefejl degraderer ikke til medlem: login afvises, sessionen lukkes, fejltekst kan vises', async () => {
    mocks.profil.mockResolvedValue({ data: null, error: { message: 'statement timeout' } });
    const fejl = await signIn('red@example.dk', 'x').catch((e) => e);
    expect(fejl).toBeInstanceOf(Error);
    expect((fejl as Error).message).toBe(ROLLE_UDFALD);
    expect(mocks.signOut).toHaveBeenCalled();
    expect(loginFejlTekst(fejl)).toMatch(/rolle/i);
  });

  test('et kastet netværksudfald degraderer heller ikke', async () => {
    mocks.profil.mockRejectedValue(new Error('fetch failed'));
    await expect(signIn('red@example.dk', 'x')).rejects.toThrow(ROLLE_UDFALD);
  });

  test('genskabelse af session ved sideindlæsning: fejl kastes i stedet for medlem', async () => {
    mocks.profil.mockResolvedValue({ data: null, error: { message: 'statement timeout' } });
    await expect(currentSession()).rejects.toThrow(ROLLE_UDFALD);
  });

  test('loginet meldes, før rollen er slået op, og opslaget bruger netop det login', async () => {
    let svar!: (v: unknown) => void;
    mocks.profil.mockReturnValue(new Promise((r) => { svar = r; }));
    const vedLogin = vi.fn();
    const p = currentSession(vedLogin);
    await vi.waitFor(() => expect(mocks.profil).toHaveBeenCalled());
    expect(vedLogin.mock.calls).toEqual([[{ userId: 'u1', token: 'opdigtet-a' }]]);
    expect(mocks.login).toHaveBeenCalledWith('Bearer opdigtet-a');
    svar({ data: { rolle: 'redaktion' }, error: null });
    expect((await p)?.role).toBe('redaktion');
  });

  test('intet login: null, og intet rolleopslag', async () => {
    mocks.getSession.mockResolvedValue({ data: { session: null }, error: null });
    const vedLogin = vi.fn();
    expect(await currentSession(vedLogin)).toBeNull();
    expect(vedLogin.mock.calls).toEqual([[null]]);
    expect(tagRolle).toHaveBeenCalledTimes(1);
    expect(mocks.profil).not.toHaveBeenCalled();
  });

  test('loginet kan ikke fornys (nettet): en fejl, ikke en gæst', async () => {
    mocks.getSession.mockResolvedValue({ data: { session: null }, error: { name: 'AuthRetryableFetchError', message: 'opdigtet' } });
    const vedLogin = vi.fn();
    await expect(currentSession(vedLogin)).rejects.toThrow(LOGIN_UDFALD);
    expect(loginFejlTekst(new Error(LOGIN_UDFALD))).toMatch(/login kunne ikke fornys/i);
    expect(tagRolle).toHaveBeenCalledTimes(1); // startfilens rolle bliver ikke liggende
    expect(vedLogin).not.toHaveBeenCalled();
  });

  test('startfilens rolle bruges ved opstart; har den ingen, spørges der selv', async () => {
    mocks.profil.mockResolvedValue({ data: { rolle: 'medlem' }, error: null });
    tagRolle.mockReturnValueOnce(Promise.resolve('redaktion'));
    expect((await currentSession())?.role).toBe('redaktion');
    expect(tagRolle).toHaveBeenCalledWith('u1');
    expect(mocks.profil).not.toHaveBeenCalled();
    tagRolle.mockReturnValueOnce(Promise.resolve(null));
    expect((await currentSession())?.role).toBe('medlem');
    expect(mocks.profil).toHaveBeenCalledTimes(1);
  });

  test('401 på både startfilens og appens opslag: rollefejl, aldrig medlem', async () => {
    tagRolle.mockReturnValueOnce(Promise.resolve(null));
    mocks.profil.mockResolvedValue({ data: null, error: { code: 'PGRST303', message: 'JWT expired' } });
    await expect(currentSession()).rejects.toThrow(ROLLE_UDFALD);
  });
});
