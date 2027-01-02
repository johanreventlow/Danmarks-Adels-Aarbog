// @vitest-environment jsdom
// Review 37 W5: ved logout ryddes modellen (med redaktørens levende personer) straks, og et sent
// svar fra en tidligere hentning overskriver ikke den nyeste model.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeAll, beforeEach, describe, expect, test, vi } from 'vitest';
import { buildModel } from '@daa/core';

const mocks = vi.hoisted(() => ({
  loadModel: vi.fn(), estateInfo: vi.fn(), currentSession: vi.fn(), signOut: vi.fn(), signIn: vi.fn(),
  authCb: null as null | ((event: string, userId: string | null) => void),
}));

vi.mock('../supabase', () => ({
  supabase: {
    auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe: () => {} } } }) },
    from: () => { throw new Error('ikke i brug'); },
    rpc: () => Promise.resolve({ data: [], error: null }),
  },
}));
vi.mock('../useSmalSkaerm', () => ({ useSmalSkaerm: () => false }));
const locCache = vi.hoisted(() => ({ v: null as { path: string; search: string } | null }));
vi.mock('../router', () => ({
  navigate: vi.fn(),
  usePath: () => window.location.pathname,
  useLocation: () => {
    const c = locCache;
    if (c.v && c.v.path === window.location.pathname && c.v.search === window.location.search) return c.v;
    c.v = { path: window.location.pathname, search: window.location.search };
    return c.v;
  },
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/public', async (importOriginal) => ({
  ...await importOriginal<typeof import('../data/public')>(),
  fetchEstates: async () => ({ estates: [{ id: '7', navn: 'Eksempelgård', slags: 'gods', ownerCount: 0 }], sammenlagt: new Map(), hoererUnder: [], ikkeGods: [] }), fetchVaabenGrundlag: async () => ({ vaaben: [], koblinger: [], medierPrVaaben: {}, linjer: [], slaegtIdBySlug: {} }), fetchAbout: async () => [],
  fetchEstateInfo: mocks.estateInfo,
  fetchEstateOwners: async () => [],
  fetchPersonDetail: async () => ({ bio: '', offices: [] }),
}));
vi.mock('../data/media', () => ({ withUrl: (m: unknown[]) => m, fetchPersonMedia: async () => [], fetchObjectMedia: async () => new Map() }));
vi.mock('../data/auth', () => ({
  LOGIN_UDFALD: 'LOGIN_UDFALD',
  currentSession: mocks.currentSession, signIn: mocks.signIn, loginFejlTekst: () => 'x', signOut: mocks.signOut,
  onAuthChange: (cb: (event: string, userId: string | null) => void) => { mocks.authCb = cb; return () => { mocks.authCb = null; }; },
}));
vi.mock('../data/bookmarks', () => ({
  useBookmarks: () => ({ canSave: false, ready: true, hydrationVersion: 1, ids: new Set<string>(), viste: new Set<string>(), has: () => false, toggle: vi.fn() }),
}));
vi.mock('../components/TreeView', () => ({
  TreeView: (props: { model: { persons: { name: string }[] } | null }) => <div>{'Stamtræ: ' + (props.model?.persons ?? []).map((p) => p.name).join(',')}</div>,
}));
vi.mock('../components/DetailPanel', () => ({ DetailPanel: () => <aside>panel</aside> }));

import Folgesvend from '../Folgesvend';
import { hentAlleSider } from '../test/hentSider';

const model = (navn: string) => ({
  ...buildModel({
    persons: [{ id: '1', name: navn, born: null, died: null, years: '', title: '', bio: '', privat: false }],
    unions: [], parentChild: [],
  }),
  loadGeo: () => new Promise(() => {}),
});

function udsat<T>() {
  let resolve!: (v: T) => void;
  const promise = new Promise<T>((r) => { resolve = r; });
  return { promise, resolve };
}

beforeAll(hentAlleSider);
beforeEach(() => {
  vi.clearAllMocks();
  locCache.v = null;
  vi.spyOn(console, 'warn').mockImplementation(() => undefined);
  window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=1');
  mocks.currentSession.mockResolvedValue({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' });
  mocks.signOut.mockResolvedValue(undefined);
  mocks.estateInfo.mockResolvedValue({ narrativ: '', sted: '', media: [] });
  mocks.authCb = null;
});

test('logout rydder den indlæste model med levende personer, før den offentlige model er hentet', async () => {
  const offentlig = udsat<unknown>();
  mocks.loadModel.mockResolvedValueOnce(model('Levende Lars')).mockReturnValueOnce(offentlig.promise);
  render(<Folgesvend />);
  expect(await screen.findByText(/Levende Lars/)).toBeTruthy();
  fireEvent.click(await screen.findByRole('button', { name: 'Log ud' }));
  await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(2));
  expect(screen.queryByText(/Levende Lars/)).toBeNull();
  await act(async () => { offentlig.resolve(model('Afdød Anna')); });
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
});

// Billedadresserne udløber, og en tidligere læsers kan ikke fornys: uden en ny hentning gik billeder længere nede i stykker (#622).
test('logout på en besiddelse glemmer dens tekst og billeder og henter dem igen som gæst', async () => {
  window.history.replaceState({}, '', '/besiddelse/7');
  mocks.loadModel.mockResolvedValue(model('Afdød Anna'));
  const somGaest = udsat<unknown>();
  mocks.estateInfo.mockResolvedValueOnce({ narrativ: 'Kun for redaktøren.', sted: '', media: [] }).mockReturnValueOnce(somGaest.promise);
  render(<Folgesvend />);
  expect(await screen.findByText(/Kun for redaktøren/)).toBeTruthy();
  fireEvent.click(await screen.findByRole('button', { name: 'Log ud' }));
  await waitFor(() => expect(mocks.estateInfo).toHaveBeenCalledTimes(2));
  expect(screen.queryByText(/Kun for redaktøren/)).toBeNull();
  await act(async () => { somGaest.resolve({ narrativ: 'For alle.', sted: '', media: [] }); });
  expect(await screen.findByText(/For alle/)).toBeTruthy();
  expect(mocks.estateInfo).toHaveBeenCalledTimes(2);
});

test('et sent svar fra den tidligere (redaktør-)hentning overskriver ikke den nyeste model', async () => {
  const gammel = udsat<unknown>();
  mocks.loadModel.mockReturnValueOnce(gammel.promise).mockResolvedValueOnce(model('Afdød Anna'));
  render(<Folgesvend />);
  await waitFor(() => expect(mocks.currentSession).toHaveBeenCalled());
  fireEvent.click(await screen.findByRole('button', { name: 'Log ud' }));
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
  await act(async () => { gammel.resolve(model('Levende Lars')); });
  expect(screen.queryByText(/Levende Lars/)).toBeNull();
  expect(screen.getByText(/Afdød Anna/)).toBeTruthy();
});

test('logout i en anden fane (SIGNED_OUT udefra) rydder redaktørens model og henter den offentlige', async () => {
  const offentlig = udsat<unknown>();
  mocks.loadModel.mockResolvedValueOnce(model('Levende Lars')).mockReturnValueOnce(offentlig.promise);
  render(<Folgesvend />);
  expect(await screen.findByText(/Levende Lars/)).toBeTruthy();
  await waitFor(() => expect(screen.getByRole('button', { name: 'Log ud' })).toBeTruthy());
  act(() => { mocks.authCb?.('SIGNED_OUT', null); });
  await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(2));
  expect(screen.queryByText(/Levende Lars/)).toBeNull();
  expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
  await act(async () => { offentlig.resolve(model('Afdød Anna')); });
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
});

test('fejlet sessionsgenskabelse (aktiv JWT, rolleopslag fejler) viser fejl med »Prøv igen« — ikke anonym status med privilegerede data', async () => {
  mocks.currentSession.mockRejectedValueOnce(new Error('ROLLE_UDFALD'));
  mocks.loadModel.mockResolvedValue(model('Levende Lars'));
  render(<Folgesvend />);
  expect(await screen.findByText('Din rolle kunne ikke hentes')).toBeTruthy();
  expect(screen.queryByText(/Levende Lars/)).toBeNull();
  expect(screen.queryByRole('button', { name: 'Log ind' })).toBeNull();
  // Rolleopslaget lykkes ved nyt forsøg.
  fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(await screen.findByText(/Levende Lars/)).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Log ud' })).toBeTruthy();
});

const redaktoer = { email: 'red@example.dk', role: 'redaktion', userId: 'u1' };

test('logout under det initiale rolleopslag: sene svar genskaber hverken session eller model', async () => {
  const sessionSvar = udsat<unknown>();
  const gammelModel = udsat<unknown>();
  mocks.currentSession.mockReturnValueOnce(sessionSvar.promise);
  mocks.loadModel.mockReturnValueOnce(gammelModel.promise).mockResolvedValueOnce(model('Afdød Anna'));
  render(<Folgesvend />);
  await waitFor(() => expect(mocks.authCb).not.toBeNull());
  act(() => { mocks.authCb?.('SIGNED_OUT', null); });
  await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(2));
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
  await act(async () => { sessionSvar.resolve(redaktoer); gammelModel.resolve(model('Levende Lars')); });
  expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
  expect(screen.queryByText(/Levende Lars/)).toBeNull();
  expect(screen.getByText(/Afdød Anna/)).toBeTruthy();
  expect(mocks.loadModel).toHaveBeenCalledTimes(2);
});

test('USER_UPDATED efterfulgt af SIGNED_OUT: det sene sessionsopslag ignoreres', async () => {
  const sent = udsat<unknown>();
  mocks.loadModel.mockResolvedValueOnce(model('Levende Lars')).mockResolvedValueOnce(model('Afdød Anna'));
  render(<Folgesvend />);
  expect(await screen.findByText(/Levende Lars/)).toBeTruthy();
  await screen.findByRole('button', { name: 'Log ud' });
  mocks.currentSession.mockReturnValueOnce(sent.promise);
  act(() => { mocks.authCb?.('USER_UPDATED', 'u1'); });
  await waitFor(() => expect(mocks.currentSession).toHaveBeenCalledTimes(2));
  act(() => { mocks.authCb?.('SIGNED_OUT', null); });
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
  await act(async () => { sent.resolve(redaktoer); });
  expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
  expect(screen.getByText(/Afdød Anna/)).toBeTruthy();
});

test('SIGNED_IN for en anden bruger: gammel redaktørstatus og model ryddes straks, mens det nye rolleopslag venter', async () => {
  const nyRolle = udsat<unknown>();
  mocks.loadModel.mockResolvedValueOnce(model('Levende Lars')).mockResolvedValueOnce(model('Afdød Anna')).mockResolvedValue(model('Bent'));
  render(<Folgesvend />);
  expect(await screen.findByText(/Levende Lars/)).toBeTruthy();
  await screen.findByRole('button', { name: 'Log ud' });
  mocks.currentSession.mockReturnValueOnce(nyRolle.promise);
  act(() => { mocks.authCb?.('SIGNED_IN', 'u2'); });
  expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
  expect(screen.queryByText(/Levende Lars/)).toBeNull();
  await waitFor(() => expect(mocks.currentSession).toHaveBeenCalledTimes(2));
  await act(async () => { nyRolle.resolve({ email: 'x@example.dk', role: 'medlem', userId: 'u2' }); });
  expect(await screen.findByRole('button', { name: 'Log ud' })).toBeTruthy();
});

test('logout under loginets rolleopslag: det sene signIn-svar genindsætter ikke brugeren, og eget SIGNED_IN giver intet dobbeltopslag', async () => {
  const loginSvar = udsat<unknown>();
  mocks.currentSession.mockResolvedValue(null);
  mocks.signIn.mockReturnValue(loginSvar.promise);
  mocks.loadModel.mockResolvedValue(model('Afdød Anna'));
  render(<Folgesvend />);
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
  fireEvent.change(screen.getByLabelText('E-mail'), { target: { value: 'red@example.dk' } });
  fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'hemmeligt' } });
  fireEvent.submit(screen.getByRole('dialog'));
  await waitFor(() => expect(mocks.signIn).toHaveBeenCalled());
  act(() => { mocks.authCb?.('SIGNED_IN', 'u1'); }); // eget login
  await new Promise((r) => setTimeout(r, 20));
  expect(mocks.currentSession).toHaveBeenCalledTimes(1); // kun opstarten
  act(() => { mocks.authCb?.('SIGNED_OUT', null); });
  await act(async () => { loginSvar.resolve(redaktoer); });
  expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
});

test('anden bruger logger ind i en anden fane under eget login: det sene login-svar for u1 kasseres', async () => {
  const loginSvar = udsat<unknown>();
  mocks.currentSession.mockResolvedValueOnce(null).mockResolvedValue({ email: 'b@example.dk', role: 'medlem', userId: 'u2' });
  mocks.signIn.mockReturnValue(loginSvar.promise);
  mocks.loadModel.mockResolvedValue(model('Afdød Anna'));
  render(<Folgesvend />);
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
  fireEvent.change(screen.getByLabelText('E-mail'), { target: { value: 'red@example.dk' } });
  fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'hemmeligt' } });
  fireEvent.submit(screen.getByRole('dialog'));
  await waitFor(() => expect(mocks.signIn).toHaveBeenCalled());
  act(() => { mocks.authCb?.('SIGNED_IN', 'u2'); }); // anden fane, uden SIGNED_OUT imellem
  await act(async () => { loginSvar.resolve(redaktoer); });
  // u1's redaktørstatus må ikke stå: den aktive session er u2's, som genskabes (medlem).
  await waitFor(() => expect(mocks.currentSession).toHaveBeenCalledTimes(2));
  expect(screen.queryByText(/redaktion/i)).toBeNull();
});

test('SIGNED_OUT + SIGNED_IN(u2) i en anden fane under eget login: u2-sessionen genskabes, når u1-svaret er forældet', async () => {
  const loginSvar = udsat<unknown>();
  mocks.currentSession.mockResolvedValueOnce(null).mockResolvedValue({ email: 'b@example.dk', role: 'medlem', userId: 'u2' });
  mocks.signIn.mockReturnValue(loginSvar.promise);
  mocks.loadModel.mockResolvedValue(model('Afdød Anna'));
  render(<Folgesvend />);
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
  fireEvent.change(screen.getByLabelText('E-mail'), { target: { value: 'red@example.dk' } });
  fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'hemmeligt' } });
  fireEvent.submit(screen.getByRole('dialog'));
  await waitFor(() => expect(mocks.signIn).toHaveBeenCalled());
  act(() => { mocks.authCb?.('SIGNED_OUT', null); mocks.authCb?.('SIGNED_IN', 'u2'); });
  await act(async () => { loginSvar.resolve(redaktoer); });
  // u1-svaret er forældet (logout talte generationen op), men u2's session må ikke gå tabt.
  await waitFor(() => expect(mocks.currentSession).toHaveBeenCalledTimes(2));
  expect(await screen.findByRole('button', { name: 'Log ud' })).toBeTruthy();
});

test('SIGNED_IN(u2) i en anden fane, og eget login afvises: u2-sessionen genskabes', async () => {
  const loginSvar = udsat<unknown>();
  mocks.currentSession.mockResolvedValueOnce(null).mockResolvedValue({ email: 'b@example.dk', role: 'medlem', userId: 'u2' });
  mocks.signIn.mockReturnValue(loginSvar.promise.then(() => { throw new Error('afvist'); }));
  mocks.loadModel.mockResolvedValue(model('Afdød Anna'));
  render(<Folgesvend />);
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
  fireEvent.change(screen.getByLabelText('E-mail'), { target: { value: 'red@example.dk' } });
  fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'forkert' } });
  fireEvent.submit(screen.getByRole('dialog'));
  await waitFor(() => expect(mocks.signIn).toHaveBeenCalled());
  act(() => { mocks.authCb?.('SIGNED_IN', 'u2'); });
  await act(async () => { loginSvar.resolve(null); });
  await waitFor(() => expect(mocks.currentSession).toHaveBeenCalledTimes(2));
  expect(await screen.findByRole('button', { name: 'Log ud' })).toBeTruthy();
});

test('review 37 W8: login-dialogen starter i e-mailfeltet, Esc lukker, og fokus vender tilbage til knappen', async () => {
  mocks.currentSession.mockResolvedValue(null);
  mocks.loadModel.mockResolvedValue(model('Afdød Anna'));
  render(<Folgesvend />);
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
  const knap = screen.getByRole('button', { name: 'Log ind' });
  knap.focus();
  fireEvent.click(knap);
  expect(document.activeElement).toBe(screen.getByLabelText('E-mail'));
  fireEvent.keyDown(document, { key: 'Escape' });
  expect(screen.queryByRole('dialog')).toBeNull();
  expect(document.activeElement).toBe(knap);
});

// #462: en opdigtet adresse henter ingen data, heller ikke når sessionen skifter.
const vent = () => act(async () => { await new Promise((r) => setTimeout(r, 20)); });

test('ukendt adresse: genskabt session, login-skift og logout henter ikke modellen', async () => {
  window.history.replaceState({}, '', '/x/y/z');
  mocks.loadModel.mockResolvedValue(model('Afdød Anna'));
  const { rerender } = render(<Folgesvend />);
  await screen.findByRole('button', { name: 'Log ud' });
  await vent();
  act(() => { mocks.authCb?.('SIGNED_IN', 'u2'); });
  await vent();
  act(() => { mocks.authCb?.('SIGNED_OUT', null); });
  await vent();
  expect(mocks.loadModel).not.toHaveBeenCalled();
  window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae');
  rerender(<Folgesvend />);
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
  await vent();
  expect(mocks.loadModel).toHaveBeenCalledTimes(1);
});

test('logout på en ukendt adresse rydder modellen; den hentes først igen på en kendt side', async () => {
  mocks.loadModel.mockResolvedValueOnce(model('Levende Lars')).mockResolvedValue(model('Afdød Anna'));
  const { rerender } = render(<Folgesvend />);
  expect(await screen.findByText(/Levende Lars/)).toBeTruthy();
  await screen.findByRole('button', { name: 'Log ud' });
  window.history.replaceState({}, '', '/findes-ikke');
  rerender(<Folgesvend />);
  await vent();
  act(() => { mocks.authCb?.('SIGNED_OUT', null); });
  await vent();
  expect(mocks.loadModel).toHaveBeenCalledTimes(1);
  window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae');
  rerender(<Folgesvend />);
  expect(screen.queryByText(/Levende Lars/)).toBeNull();
  expect(await screen.findByText(/Afdød Anna/)).toBeTruthy();
  expect(mocks.loadModel).toHaveBeenCalledTimes(2);
});

describe('sessionsopslaget og hændelser undervejs (#622)', () => {
  type VedLogin = (login: { userId: string; token: string } | null) => void;
  let opslag: { vedLogin: VedLogin; loes: (v: unknown) => void; afvis: (e: Error) => void }[];
  const bruger = (userId: string) => ({ email: `${userId}@example.dk`, role: 'medlem', userId });
  const laes = (nr: number, userId: string) => act(async () => { opslag[nr].vedLogin({ userId, token: 'opdigtet' }); });
  const svar = (nr: number, userId: string) => act(async () => { opslag[nr].loes(bruger(userId)); });
  const fejl = (nr: number, kode: string) => act(async () => { opslag[nr].afvis(new Error(kode)); });
  const haendelse = (event: string, userId: string | null) => act(async () => { mocks.authCb!(event, userId); await new Promise((r) => setTimeout(r, 5)); });
  const start = () => act(async () => { render(<Folgesvend />); });
  beforeEach(() => {
    opslag = [];
    mocks.currentSession.mockImplementation((vedLogin: VedLogin) => new Promise((loes, afvis) => { opslag.push({ vedLogin, loes, afvis }); }));
    mocks.loadModel.mockReset().mockImplementation(async () => model('Fælles Frida'));
  });

  test('en anden bruger logger ind, mens det gamle login læses: modellen hentet med det gamle login bliver ikke stående', async () => {
    mocks.loadModel.mockImplementationOnce(async () => model('Kun For U1'));
    await start();
    expect(screen.getByText(/Kun For U1/)).toBeTruthy();
    await haendelse('SIGNED_IN', 'u9');
    await laes(0, 'u1');
    expect(screen.queryByText(/Kun For U1/)).toBeNull();
    await laes(1, 'u9');
    await svar(1, 'u9');
    expect(screen.getByText(/Fælles Frida/)).toBeTruthy();
    expect(document.body.textContent).not.toContain('Kun For U1');
  });

  test.each(['før loginet læses', 'efter loginet er læst'])('brugerskift: en model, der er bestilt, før det nye login er læst, bruges ikke (lander %s)', async (hvornaar) => {
    await start();
    await laes(0, 'u1');
    await svar(0, 'u1');
    const gammel = udsat<unknown>();
    mocks.loadModel.mockReturnValueOnce(gammel.promise);
    await haendelse('SIGNED_IN', 'u9');
    const land = () => act(async () => { gammel.resolve(model('Kun For U1')); });
    if (hvornaar === 'før loginet læses') await land();
    await laes(1, 'u9');
    if (hvornaar !== 'før loginet læses') await land();
    await svar(1, 'u9');
    expect(screen.getByText(/Fælles Frida/)).toBeTruthy();
    expect(document.body.textContent).not.toContain('Kun For U1');
  });

  test('rollen kunne ikke slås op: en hændelse for samme bruger slår den op igen', async () => {
    await start();
    await laes(0, 'u1');
    await fejl(0, 'ROLLE_UDFALD');
    expect(screen.getByText('Din rolle kunne ikke hentes')).toBeTruthy();
    await haendelse('TOKEN_REFRESHED', 'u1');
    expect(opslag).toHaveLength(2);
    await laes(1, 'u1');
    await svar(1, 'u1');
    expect(screen.getByRole('button', { name: 'Log ud' })).toBeTruthy();
    expect(screen.queryByText('Din rolle kunne ikke hentes')).toBeNull();
  });

  test('ud og ind igen i en anden fane, mens rollen slås op: hun ender som logget ind', async () => {
    await start();
    await laes(0, 'u1');
    await haendelse('SIGNED_OUT', null);
    await haendelse('SIGNED_IN', 'u1');
    expect(opslag).toHaveLength(2);
    await laes(1, 'u1');
    await svar(1, 'u1');
    expect(screen.getByRole('button', { name: 'Log ud' })).toBeTruthy();
  });

  test('USER_UPDATED, mens rollen slås op: den slås op igen, og det gamle svar bestemmer intet', async () => {
    await start();
    await laes(0, 'u1');
    await haendelse('USER_UPDATED', 'u1');
    expect(opslag).toHaveLength(2);
    await svar(0, 'u1');
    expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
    await laes(1, 'u1');
    await svar(1, 'u1');
    expect(screen.getByRole('button', { name: 'Log ud' })).toBeTruthy();
  });

  test('loginet kunne ikke fornys: egen besked, og »Prøv igen« genindlæser siden', async () => {
    const reload = vi.fn(), rigtig = window.location;
    vi.stubGlobal('location', new Proxy({}, { get: (_t, k) => (k === 'reload' ? reload : Reflect.get(rigtig, k)) }));
    try {
      await start();
      await fejl(0, 'LOGIN_UDFALD');
      expect(screen.getByText('Dit login kunne ikke fornys')).toBeTruthy();
      expect(screen.queryByRole('button', { name: 'Log ind' })).toBeNull();
      fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
      expect([reload.mock.calls.length, opslag.length]).toEqual([1, 1]);
    } finally { vi.unstubAllGlobals(); }
  });

  test('loginet kunne ikke fornys, men en anden fane har gjort det imens: det læses igen', async () => {
    await start();
    await haendelse('TOKEN_REFRESHED', 'u1');
    await fejl(0, 'LOGIN_UDFALD');
    expect([opslag.length, screen.queryByText('Dit login kunne ikke fornys')]).toEqual([2, null]);
    await laes(1, 'u1');
    await svar(1, 'u1');
    expect(screen.getByRole('button', { name: 'Log ud' })).toBeTruthy();
  });
});
