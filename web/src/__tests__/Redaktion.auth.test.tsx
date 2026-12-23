// @vitest-environment jsdom
// #763: sessionsskift uden for redaktionens eget login/logout (logout i en anden fane, udløb, brugerskift). Projektejeren
// 20/12: arbejdsbordet lukkes straks, også med ugemt tekst, og login-skærmen forklarer hvorfor.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), signIn: vi.fn(), signOut: vi.fn(), rydSammenlignCache: vi.fn(),
  authCb: null as null | ((event: string, userId: string | null) => void),
  fetchRedaktionPersoner: vi.fn(),
  fetchSources: vi.fn(),
  fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(),
  fetchStoriesForPerson: vi.fn(),
  fetchNarrativer: vi.fn(),
  fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(),
  fetchSammeSomLinks: vi.fn(),
  fetchRedPersonMedia: vi.fn(),
  fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(),
  fetchBarnFamilie: vi.fn(),
  loadModel: vi.fn(),
  submitChange: vi.fn(),
}));

// Udbakken hentes ved mount for redaktion; uden mock rammer den et rigtigt netværkskald (ustabil under belastning).
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
  executeSletHelt: vi.fn().mockRejectedValue(new Error('forbindelsen blev afbrudt')),
}));
vi.mock('../data/auth', () => ({
  currentSession: mocks.currentSession, signIn: mocks.signIn, signOut: mocks.signOut, loginFejlTekst: () => 'Login lykkedes ikke.',
  onAuthChange: (cb: (event: string, userId: string | null) => void) => { mocks.authCb = cb; return () => { mocks.authCb = null; }; },
}));
vi.mock('../components/SammenlignUdgaver', () => ({ SammenlignUdgaver: () => null, rydSammenlignCache: mocks.rydSammenlignCache }));
vi.mock('../components/SletPersonDialog', () => ({
  SletPersonDialog: (p: { onHeltSlettet: () => void; executeHelt: (o: object) => Promise<unknown> }) => <>
    <button onClick={p.onHeltSlettet}>helt slettet</button>
    <button onClick={() => { p.executeHelt({}).catch(() => undefined); }}>slet helt</button>
  </>,
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner,
  fetchSources: mocks.fetchSources,
  fetchPersonEvidence: mocks.fetchPersonEvidence,
  fetchHaendelserForPerson: mocks.fetchHaendelserForPerson,
  fetchStoriesForPerson: mocks.fetchStoriesForPerson,
  fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: mocks.fetchPersonFamilie,
  fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchSammeSomLinks: mocks.fetchSammeSomLinks,
  fetchRedPersonMedia: mocks.fetchRedPersonMedia,
  fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering,
  fetchForaeldreSlot: mocks.fetchForaeldreSlot,
  fetchBarnFamilie: mocks.fetchBarnFamilie,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import Redaktion from '../Redaktion';

const session = (userId: string, role = 'redaktion'): RedSession => ({ email: `${userId}@example.dk`, role, userId });
const person = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });

function udsat<T>() {
  let resolve!: (v: T) => void;
  const promise = new Promise<T>((r) => { resolve = r; });
  return { promise, resolve };
}

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/1');
  mocks.authCb = null;
  mocks.signOut.mockResolvedValue(undefined);
  mocks.currentSession.mockResolvedValue(session('u1'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([person('1', 'Skjulte Anna')]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
  mocks.fetchHaendelserForPerson.mockResolvedValue([]);
  mocks.fetchStoriesForPerson.mockResolvedValue([{
    id: 1, titel: 'Prøvehistorie', tekst: 'Gemt tekst', status: 'kladde', privat: false, kilder: [],
    dato: { raw: null, min: null, max: null, qualifier: null },
  }]);
  mocks.fetchNarrativer.mockResolvedValue([]);
  mocks.fetchPersonFamilie.mockResolvedValue({ somPartner: [], somBarn: [] });
  mocks.fetchPersonRelationer.mockResolvedValue([]);
  mocks.fetchSammeSomLinks.mockResolvedValue([]);
  mocks.fetchRedPersonMedia.mockResolvedValue([]);
  mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(null);
  mocks.fetchForaeldreSlot.mockResolvedValue(null);
  mocks.fetchBarnFamilie.mockResolvedValue(null);
  mocks.loadModel.mockResolvedValue(null);
  mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'x', args: {} }, direkte: true });
});

const send = (event: string, userId: string | null) => act(async () => { mocks.authCb!(event, userId); });
const logInd = () => {
  fireEvent.change(screen.getByLabelText('E-mail'), { target: { value: 'u1@example.dk' } });
  fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'opdigtet' } });
  fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
};
const loginSkaerm = () => screen.queryByRole('heading', { name: 'Redaktør-login' });
async function aabn() {
  const r = render(<Redaktion />);
  expect((await screen.findAllByText(/Skjulte Anna/)).length).toBeGreaterThan(0);
  return r;
}

describe('Redaktion — sessionsskift udefra', () => {
  test('logout i en anden fane: data er væk straks, og login-skærmen forklarer hvorfor', async () => {
    await aabn();
    mocks.rydSammenlignCache.mockClear();
    await send('SIGNED_OUT', null);
    expect(loginSkaerm()).toBeTruthy();
    expect(screen.getByRole('alert').textContent).toMatch(/logget ud.*ikke gemt/i);
    expect(screen.queryByText(/Skjulte Anna/)).toBeNull();
    expect(mocks.rydSammenlignCache).toHaveBeenCalled();
  });

  test('eget »Log ud« viser login-skærmen uden forklaring, også når hændelsen kommer bagefter', async () => {
    await aabn();
    mocks.rydSammenlignCache.mockClear();
    fireEvent.click(screen.getByText('Log ud'));
    await send('SIGNED_OUT', null);
    expect(loginSkaerm()).toBeTruthy();
    expect(screen.queryByRole('alert')).toBeNull();
    expect(mocks.rydSammenlignCache).toHaveBeenCalled();
  });

  // Supabase kan forny tokenet eller melde fokus for brugeren, mens logout er undervejs, eller hvis det mislykkedes.
  test.each(['TOKEN_REFRESHED', 'SIGNED_IN'])('%s for den, der selv loggede ud, åbner ikke arbejdsbordet igen', async (event) => {
    mocks.signOut.mockReturnValue(new Promise(() => undefined));
    await aabn();
    fireEvent.click(screen.getByText('Log ud'));
    await send(event, 'u1');
    await act(async () => { await new Promise((r) => setTimeout(r, 5)); });
    expect(loginSkaerm()).toBeTruthy();
    expect(mocks.currentSession).toHaveBeenCalledTimes(1);
    await send('SIGNED_OUT', null);
    expect(screen.queryByRole('alert')).toBeNull();
    // Når logout er gennemført, er et nyt login i en anden fane igen et rigtigt sessionsskift.
    await send('SIGNED_IN', 'u1');
    expect((await screen.findAllByText(/Skjulte Anna/)).length).toBeGreaterThan(0);
  });

  test.each(['under', 'efter'])('et afvist login ophæver ikke eget logout (hændelsen kommer %s forsøget)', async (hvornaar) => {
    mocks.signOut.mockReturnValue(new Promise(() => undefined));
    await aabn();
    fireEvent.click(screen.getByText('Log ud'));
    mocks.signIn.mockImplementation(async () => {
      if (hvornaar === 'under') mocks.authCb!('TOKEN_REFRESHED', 'u1');
      throw new Error('Invalid login credentials');
    });
    logInd();
    expect((await screen.findByRole('alert')).textContent).toBe('Login lykkedes ikke.');
    if (hvornaar === 'efter') await send('SIGNED_IN', 'u1');
    await act(async () => { await new Promise((r) => setTimeout(r, 5)); });
    expect(loginSkaerm()).toBeTruthy();
    expect(mocks.currentSession).toHaveBeenCalledTimes(1);
  });

  test('mislykket eget logout, så en anden bruger, så den første igen: hvert skift slår igennem', async () => {
    mocks.signOut.mockReturnValue(new Promise(() => undefined));
    await aabn();
    fireEvent.click(screen.getByText('Log ud'));
    mocks.currentSession.mockResolvedValue(session('u2', 'medlem'));
    await send('SIGNED_IN', 'u2');
    expect(await screen.findByText(/medlem · forslag/)).toBeTruthy();
    mocks.currentSession.mockResolvedValue(session('u1'));
    await send('SIGNED_IN', 'u1');
    expect(screen.queryByText(/medlem · forslag/)).toBeNull();
    await waitFor(() => expect(mocks.currentSession).toHaveBeenCalledTimes(3));
  });

  test('SIGNED_OUT under et afvist login afslutter eget logout: et senere login i en anden fane slår igennem', async () => {
    mocks.signOut.mockReturnValue(new Promise(() => undefined));
    await aabn();
    fireEvent.click(screen.getByText('Log ud'));
    mocks.signIn.mockImplementation(async () => { mocks.authCb!('SIGNED_OUT', null); throw new Error('Invalid login credentials'); });
    logInd();
    await screen.findByRole('alert');
    await send('SIGNED_IN', 'u1');
    expect((await screen.findAllByText(/Skjulte Anna/)).length).toBeGreaterThan(0);
  });

  test('anden bruger åbnet under et afvist login: skift tilbage til den første slår igennem', async () => {
    mocks.signOut.mockReturnValue(new Promise(() => undefined));
    await aabn();
    fireEvent.click(screen.getByText('Log ud'));
    mocks.currentSession.mockResolvedValue(session('u2', 'medlem'));
    mocks.signIn.mockImplementation(async () => { mocks.authCb!('SIGNED_IN', 'u2'); throw new Error('Invalid login credentials'); });
    logInd();
    expect(await screen.findByText(/medlem · forslag/)).toBeTruthy();
    mocks.currentSession.mockResolvedValue(session('u1'));
    await send('SIGNED_IN', 'u1');
    expect(screen.queryByText(/medlem · forslag/)).toBeNull();
    expect((await screen.findAllByText(/Skjulte Anna/)).length).toBeGreaterThan(0);
  });

  test('anden bruger under et afvist login, og den første igen, mens rollen slås op: det sene svar vinder ikke', async () => {
    mocks.signOut.mockReturnValue(new Promise(() => undefined));
    await aabn();
    fireEvent.click(screen.getByText('Log ud'));
    const sen = udsat<RedSession>();
    mocks.currentSession.mockReturnValueOnce(sen.promise);
    mocks.signIn.mockImplementation(async () => { mocks.authCb!('SIGNED_IN', 'u2'); throw new Error('Invalid login credentials'); });
    logInd();
    await waitFor(() => expect(mocks.currentSession).toHaveBeenCalledTimes(2));
    await send('SIGNED_IN', 'u1');
    await act(async () => { sen.resolve(session('u2', 'medlem')); });
    expect((await screen.findAllByText(/Skjulte Anna/)).length).toBeGreaterThan(0);
    expect(screen.queryByText(/medlem · forslag/)).toBeNull();
  });

  test('et planlagt opslag, der overhales af et logout, fjerner ikke forklaringen', async () => {
    await aabn();
    mocks.currentSession.mockResolvedValue(null);
    await act(async () => { mocks.authCb!('SIGNED_IN', 'u2'); mocks.authCb!('SIGNED_OUT', null); });
    await act(async () => { await new Promise((r) => setTimeout(r, 5)); });
    expect(screen.getByRole('alert').textContent).toMatch(/logget ud/i);
    expect(mocks.currentSession).toHaveBeenCalledTimes(1);
  });

  test('logout midt i et brugerskift forklares også, for det åbne arbejdsbord er lukket', async () => {
    await aabn();
    const ny = udsat<RedSession>();
    mocks.currentSession.mockReturnValueOnce(ny.promise);
    await send('SIGNED_IN', 'u2');
    await waitFor(() => expect(mocks.currentSession).toHaveBeenCalledTimes(2));
    await send('SIGNED_OUT', null);
    await act(async () => { ny.resolve(session('u2')); });
    expect(loginSkaerm()).toBeTruthy();
    expect(screen.getByRole('alert').textContent).toMatch(/logget ud/i);
  });

  test('brugerskift: gamle data er væk, mens rollen slås op, og den nye rolle vises', async () => {
    await aabn();
    const ny = udsat<RedSession>();
    mocks.currentSession.mockReturnValueOnce(ny.promise);
    mocks.fetchRedaktionPersoner.mockResolvedValue([person('3', 'Offentlige Otto')]);
    mocks.rydSammenlignCache.mockClear();
    await send('SIGNED_IN', 'u2');
    expect(screen.queryByText(/Skjulte Anna/)).toBeNull();
    expect(loginSkaerm()).toBeNull(); // ikke et blink af login-skærmen
    expect(mocks.rydSammenlignCache).toHaveBeenCalled();
    await waitFor(() => expect(mocks.currentSession).toHaveBeenCalledTimes(2));
    await act(async () => { ny.resolve(session('u2', 'medlem')); });
    expect((await screen.findAllByText(/Offentlige Otto/)).length).toBeGreaterThan(0);
    expect(screen.getByText(/medlem · forslag/)).toBeTruthy();
    expect(screen.queryByText(/Skjulte Anna/)).toBeNull();
  });

  test('et sent svar på det første opslag logger ikke ind igen efter logout', async () => {
    const foerste = udsat<RedSession>();
    mocks.currentSession.mockReturnValueOnce(foerste.promise);
    render(<Redaktion />);
    await send('SIGNED_OUT', null);
    await act(async () => { foerste.resolve(session('u1')); });
    expect(loginSkaerm()).toBeTruthy();
    expect(mocks.fetchRedaktionPersoner).not.toHaveBeenCalled();
  });

  test.each(['TOKEN_REFRESHED', 'SIGNED_IN', 'USER_UPDATED'])('%s for samme bruger: ugemt tekst står, intet hentes igen', async (event) => {
    const { container } = await aabn();
    fireEvent.click(await screen.findByRole('button', { name: 'Redigér' }));
    const felt = container.querySelector('textarea')!;
    fireEvent.change(felt, { target: { value: 'Ugemt udkast' } });
    const hentet = mocks.fetchRedaktionPersoner.mock.calls.length;
    await send(event, 'u1');
    await act(async () => { await new Promise((r) => setTimeout(r, 5)); });
    expect(container.querySelector('textarea')).toBe(felt);
    expect(felt.value).toBe('Ugemt udkast');
    expect(mocks.currentSession).toHaveBeenCalledTimes(1);
    expect(mocks.fetchRedaktionPersoner).toHaveBeenCalledTimes(hentet);
  });

  test('forlades redaktionen, ryddes cachen, så et logout andetsteds ikke efterlader den', async () => {
    const { unmount } = await aabn();
    mocks.rydSammenlignCache.mockClear();
    unmount();
    expect(mocks.rydSammenlignCache).toHaveBeenCalled();
    expect(mocks.authCb).toBeNull();
  });

  test('fuld sletning af en person rydder sammenligningens cache', async () => {
    await aabn();
    fireEvent.click(await screen.findByText(/^Slet person/));
    mocks.rydSammenlignCache.mockClear();
    await act(async () => { fireEvent.click(screen.getByText('helt slettet')); });
    expect(mocks.rydSammenlignCache).toHaveBeenCalledTimes(1);
  });
});

test('svaret fra en fuld sletning går tabt: cachen ryddes alligevel, for personen kan være slettet', async () => {
  await aabn();
  fireEvent.click(await screen.findByText(/^Slet person/));
  mocks.rydSammenlignCache.mockClear();
  await act(async () => { fireEvent.click(screen.getByText('slet helt')); });
  expect(mocks.rydSammenlignCache).toHaveBeenCalled();
});

describe('Redaktion — login og sessionsskift samtidig', () => {
  beforeEach(() => mocks.currentSession.mockResolvedValueOnce(null));

  test('eget login giver intet ekstra rolleopslag', async () => {
    render(<Redaktion />);
    await screen.findByRole('heading', { name: 'Redaktør-login' });
    mocks.signIn.mockImplementation(async () => { mocks.authCb!('SIGNED_IN', 'u1'); return session('u1'); });
    logInd();
    expect((await screen.findAllByText(/Skjulte Anna/)).length).toBeGreaterThan(0);
    await act(async () => { await new Promise((r) => setTimeout(r, 5)); });
    expect(mocks.currentSession).toHaveBeenCalledTimes(1);
  });

  test('en anden bruger logger ind i en anden fane undervejs: den faktiske session vises', async () => {
    render(<Redaktion />);
    await screen.findByRole('heading', { name: 'Redaktør-login' });
    const login = udsat<RedSession>();
    mocks.signIn.mockReturnValue(login.promise);
    mocks.currentSession.mockResolvedValue(session('u2', 'medlem'));
    logInd();
    await send('SIGNED_IN', 'u1');
    await send('SIGNED_IN', 'u2');
    await act(async () => { login.resolve(session('u1')); });
    expect(await screen.findByText(/medlem · forslag/)).toBeTruthy();
  });

  test('logout i en anden fane undervejs: login-svaret bruges ikke, og formularen kan bruges igen', async () => {
    render(<Redaktion />);
    await screen.findByRole('heading', { name: 'Redaktør-login' });
    const login = udsat<RedSession>();
    mocks.signIn.mockReturnValue(login.promise);
    logInd();
    await send('SIGNED_OUT', null);
    await act(async () => { login.resolve(session('u1')); });
    expect(mocks.fetchRedaktionPersoner).not.toHaveBeenCalled();
    expect((screen.getByRole('button', { name: 'Log ind' }) as HTMLButtonElement).disabled).toBe(false);
  });
});
