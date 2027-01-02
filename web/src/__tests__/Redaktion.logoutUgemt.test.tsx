// @vitest-environment jsdom
// #552 + #763 (projektejeren 20/12): logout, brugerskift eller rolletab, som brugeren ikke selv har udløst i denne fane, lukker
// altid arbejdsbordet straks, også med ugemt tekst og åbne dialoger. Intet af det viste må blive stående, og et sent svar må
// hverken åbne noget, røre den næste brugers formularer eller skrive videre i dennes navn. Kun eget »Log ud« spørger først.
// Opdigtede data, negative id'er.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import { navigate, saetNavigationsvagt, usePath } from '../router';
import { hentUgemtSpoergsmaal, ugemteFormularer } from '../data/ugemt';
import { post, saet } from '../test/historikFixtur';

const mocks = vi.hoisted(() => ({
  authCb: null as null | ((event: string, userId: string | null) => void),
  currentSession: vi.fn(), signOut: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(), fetchStoriesForPerson: vi.fn(), fetchNarrativer: vi.fn(), fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(), fetchSammeSomLinks: vi.fn(), fetchRedPersonMedia: vi.fn(), fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(), fetchBarnFamilie: vi.fn(), loadModel: vi.fn(), submitChange: vi.fn(), hentHistorik: vi.fn(),
  fetchEntityRecords: vi.fn(), fetchSletPreview: vi.fn(), fetchForaeldreKonfliktAntal: vi.fn(), fetchPersonNarrativeRecords: vi.fn(),
  fetchMatchPersoner: vi.fn(), fetchIkkeSammeSomPar: vi.fn(), fetchSammeSomPar: vi.fn(), fetchMatchAudit: vi.fn(), fetchFamilyGraph: vi.fn(),
  kortListe: vi.fn(), kortRegister: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({
  currentSession: mocks.currentSession, signIn: vi.fn(), signOut: mocks.signOut, loginFejlTekst: () => 'Login lykkedes ikke.',
  onAuthChange: (cb: (event: string, userId: string | null) => void) => { mocks.authCb = cb; return () => { mocks.authCb = null; }; },
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources,
  fetchPersonEvidence: mocks.fetchPersonEvidence, fetchHaendelserForPerson: mocks.fetchHaendelserForPerson,
  fetchStoriesForPerson: mocks.fetchStoriesForPerson, fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: mocks.fetchPersonFamilie, fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchSammeSomLinks: mocks.fetchSammeSomLinks, fetchRedPersonMedia: mocks.fetchRedPersonMedia,
  fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering, fetchForaeldreSlot: mocks.fetchForaeldreSlot,
  fetchBarnFamilie: mocks.fetchBarnFamilie, fetchEntityRecords: mocks.fetchEntityRecords, fetchSletPreview: mocks.fetchSletPreview,
  fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal, fetchPersonNarrativeRecords: mocks.fetchPersonNarrativeRecords,
  fetchMatchPersoner: mocks.fetchMatchPersoner, fetchIkkeSammeSomPar: mocks.fetchIkkeSammeSomPar, fetchSammeSomPar: mocks.fetchSammeSomPar,
  fetchMatchAudit: mocks.fetchMatchAudit, fetchFamilyGraph: mocks.fetchFamilyGraph,
}));
vi.mock('../router', async (importOriginal) => {
  const org = await importOriginal<typeof import('../router')>();
  return { ...org, saetNavigationsvagt: vi.fn(org.saetNavigationsvagt) };
});
vi.mock('../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../data/kortredaktoer', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/kortredaktoer')>()),
  hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: mocks.kortListe, hentStedRegister: mocks.kortRegister, hentNavneformer: vi.fn(async () => []),
  hentStedTyper: vi.fn(async () => [{ code: 'by', label: 'By' }]), hentFaktaDetaljer: vi.fn(async () => new Map()),
  hentStedBrug: vi.fn(async (id: string) => ({ sted: { id, navn: null, type: null, parent_id: null, parent_navn: null }, fakta: [], godser: [],
    boern: [], antal: { fakta: 1, godser: 0, boern: 0 }, afkortet: false })),
}));
vi.mock('../components/kortredaktoer/PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()),
  hentHistorik: mocks.hentHistorik,
}));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import Redaktion from '../Redaktion';
import { UgemtFelt } from '../components/UgemtFelt';

const session = (userId: string, role = 'redaktion'): RedSession => ({ email: `${userId}@example.dk`, role, userId });
const pers = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });
const gemt = (result: unknown = null) => ({ dryRun: false, call: { fn: 'x', args: {} }, direkte: true, result });
const oplysning = {
  assertionId: -31, vaerdi: '1702 i Eksempelby', vaerdiTekst: null, dateRaw: '1702', erKonklusion: true, uforanderlig: false,
  kilder: [{ sourceId: null, citatTekst: 'Opdigtet kilde' }],
};
const HEMMELIGT = 'Ugemt hemmelig tekst';

function App() {
  return usePath().startsWith('/redaktion') ? <Redaktion /> : <div>Websiden</div>;
}
const iRo = () => act(async () => { await new Promise((r) => setTimeout(r, 40)); });
function udsat<T>() {
  let resolve!: (v: T) => void;
  const promise = new Promise<T>((r) => { resolve = r; });
  return { promise, resolve };
}

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  mocks.authCb = null;
  // Gennem routeren, så begge indgange har et indeks: -2 ligger før -1 i historikken.
  navigate('/redaktion/person/-2');
  navigate('/redaktion/person/-1');
  mocks.currentSession.mockResolvedValue(session('u1'));
  mocks.signOut.mockResolvedValue(undefined);
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel'), pers('-2', 'Bent Eksempel')]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockImplementation(async (id: string) => (id !== '-1' ? { felter: {}, koen: null } : { koen: null, felter: { foedt: [{
    felt: 'foedt', faktatype: 'foedt', factId: -5, konklusionAssertionId: -31, uenig: false, stedId: null, stedNavn: null, oplysninger: [oplysning] }] } }));
  for (const f of [mocks.fetchHaendelserForPerson, mocks.fetchStoriesForPerson, mocks.fetchNarrativer, mocks.fetchPersonRelationer,
    mocks.fetchSammeSomLinks, mocks.fetchRedPersonMedia, mocks.fetchEntityRecords,
    mocks.fetchMatchPersoner, mocks.fetchIkkeSammeSomPar, mocks.fetchSammeSomPar, mocks.fetchMatchAudit]) f.mockResolvedValue([]);
  mocks.hentHistorik.mockResolvedValue({ saet: [], naeste_foer_id: null });
  for (const f of [mocks.fetchForaeldreUkendtMarkering, mocks.fetchForaeldreSlot, mocks.fetchBarnFamilie, mocks.loadModel]) f.mockResolvedValue(null);
  mocks.fetchPersonFamilie.mockResolvedValue({ somPartner: [], somBarn: [] });
  mocks.fetchFamilyGraph.mockResolvedValue({ unions: [], parentChild: [] });
  mocks.fetchForaeldreKonfliktAntal.mockResolvedValue(0);
  mocks.fetchPersonNarrativeRecords.mockResolvedValue({ records: [], legacyPublications: [] });
  mocks.fetchSletPreview.mockResolvedValue({ kanFortrydes: true, aarsag: null });
  mocks.submitChange.mockResolvedValue(gemt());
});
afterEach(iRo);

const send = (event: string, userId: string | null) => act(async () => { mocks.authCb!(event, userId); });
const klik = (navn: string | RegExp) => fireEvent.click(screen.getByRole('button', { name: navn }));
const loginSkaerm = () => screen.queryByRole('heading', { name: 'Redaktør-login' });
const findUgemtDialog = () => screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
const sti = () => window.location.pathname;
const lukFane = () => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; };

async function aabnRet() {
  const antal = await screen.findByText('1 oplysning');
  if (!screen.queryByTitle('Redigér')) fireEvent.click(antal);
  fireEvent.click(await screen.findByTitle('Redigér'));
  return screen.findByPlaceholderText('Værdi');
}
async function skriv() {
  fireEvent.change(await aabnRet(), { target: { value: HEMMELIGT } });
  expect(ugemteFormularer().map((f) => f.noegle)).toEqual(['oplysning:-31']);
}
// Hele dokumentet, ikke kun containeren: dialoger og kvitteringer er portaler. Felternes indhold står ikke i textContent.
function intetTilbage() {
  expect(document.body.textContent).not.toMatch(/Anna|Bent|Eksempelby|Opdigtet|hemmelig/);
  const felter = [...document.querySelectorAll<HTMLInputElement>('input, textarea, select')].map((f) => f.value);
  expect(felter.filter(Boolean)).toEqual([]);
  expect(document.querySelectorAll('[role="dialog"], [role="status"]')).toHaveLength(0);
  expect(ugemteFormularer()).toEqual([]);
  expect(hentUgemtSpoergsmaal()).toBeNull();
  expect(vi.mocked(saetNavigationsvagt).mock.lastCall).toEqual([null]);
  expect(lukFane()).toBe(false);
}
async function loggetUd() {
  expect(loginSkaerm()).toBeTruthy();
  expect(screen.getByRole('alert').textContent).toMatch(/logget ud.*ikke gemt/i);
  intetTilbage();
}

describe('logout udefra lukker straks', () => {
  test('»Log ud« i redaktionen slår »Ret denne side« fra (#552)', async () => {
    window.sessionStorage.setItem('daa.ret-til', '1');
    render(<App />);
    await iRo();
    await act(async () => { fireEvent.click(screen.getByText('Log ud')); });
    expect(mocks.signOut).toHaveBeenCalled();
    expect(window.sessionStorage.getItem('daa.ret-til')).toBeNull();
  });

  test('ugemt tekst: intet bliver stående, og vagten er væk', async () => {
    render(<App />);
    await skriv();
    expect(lukFane()).toBe(true);
    await send('SIGNED_OUT', null);
    await loggetUd();
    act(() => navigate('/'));
    expect(screen.getByText('Websiden')).toBeTruthy();
  });

  test('åben ugemt-dialog: spørgsmålet forsvinder, og den ventende navigation sker aldrig', async () => {
    render(<App />);
    await skriv();
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    await send('SIGNED_OUT', null);
    await loggetUd();
    await iRo();
    expect(sti()).toBe('/redaktion/person/-1');
  });

  test('et holdt tilbage-tryk gennemføres ikke bagefter', async () => {
    render(<App />);
    await skriv();
    act(() => window.history.back());
    await findUgemtDialog();
    await send('SIGNED_OUT', null);
    await loggetUd();
    await act(async () => { await new Promise((r) => setTimeout(r, 400)); });
    expect(sti()).toBe('/redaktion/person/-1');
    await loggetUd();
  });

  test('åben bekræftelse (»Slet oplysning«) oven på ugemt tekst', async () => {
    mocks.fetchPersonEvidence.mockResolvedValue({ koen: null, felter: { foedt: [{ felt: 'foedt', faktatype: 'foedt', factId: -5,
      konklusionAssertionId: -31, uenig: false, stedId: null, stedNavn: null, oplysninger: [oplysning, { ...oplysning, assertionId: -32, erKonklusion: false, vaerdi: '1705 i Eksempelby' }] }] } });
    render(<App />);
    fireEvent.click(await screen.findByText('2 oplysninger'));
    fireEvent.click((await screen.findAllByTitle('Redigér'))[0]);
    fireEvent.change(await screen.findByPlaceholderText('Værdi'), { target: { value: HEMMELIGT } });
    klik('Slet oplysningen 1705 i Eksempelby');
    await screen.findByRole('dialog', { name: 'Slet oplysningen?' });
    await send('SIGNED_OUT', null);
    await loggetUd();
    expect(mocks.submitChange).not.toHaveBeenCalled();
  });

  test('åben sletdialog for personen oven på ugemt tekst', async () => {
    render(<App />);
    await skriv();
    fireEvent.click(screen.getByText('Slet person…'));
    await screen.findByRole('dialog', { name: /Slet person/ });
    await send('SIGNED_OUT', null);
    await loggetUd();
  });

  test('igangværende gem: svaret åbner og viser intet bagefter', async () => {
    const svar = udsat<unknown>();
    mocks.submitChange.mockReturnValue(svar.promise);
    render(<App />);
    await screen.findByText('1 oplysning');
    await skriv();
    fireEvent.click(screen.getByText('Gem ændring'));
    await send('SIGNED_OUT', null);
    await loggetUd();
    await act(async () => { svar.resolve(gemt()); });
    await iRo();
    await loggetUd();
    expect(sti()).toBe('/redaktion/person/-1');
  });
});

describe('et sent svar rører ikke den næste session', () => {
  test('gem fra før logout melder ikke den samme formular gemt efter nyt login', async () => {
    const svar = udsat<unknown>();
    mocks.submitChange.mockReturnValue(svar.promise);
    render(<App />);
    await screen.findByText('1 oplysning');
    await skriv();
    fireEvent.click(screen.getByText('Gem ændring'));
    await send('SIGNED_OUT', null);
    await send('SIGNED_IN', 'u1');
    const felt = await aabnRet() as HTMLInputElement;
    expect(felt.value).toBe('1702 i Eksempelby');
    fireEvent.change(felt, { target: { value: 'Ny tekst efter login' } });
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    await act(async () => { svar.resolve(gemt()); });
    await iRo();
    expect(ugemteFormularer().map((f) => f.noegle)).toEqual(['oplysning:-31']);
    expect(screen.getByRole('dialog', { name: 'Du har ugemte ændringer' })).toBeTruthy();
    expect(sti()).toBe('/redaktion/person/-1');
  });

  test('nyt gods og svaret »Bliv«: knappen står ikke klar til at oprette det samme igen (#820)', async () => {
    mocks.submitChange.mockResolvedValue(gemt('-77'));
    navigate('/redaktion/estate');
    render(<><App /><UgemtFelt noegle="proeve" navn="Opdigtet formular" tekst="ugemt" aendret nulstil={() => undefined} /></>);
    fireEvent.change(await screen.findByPlaceholderText('Søg…'), { target: { value: 'Opdigtet Gods' } });
    klik('+ Opret gods »Opdigtet Gods«');
    fireEvent.click(await screen.findByRole('button', { name: 'Bliv' }));
    expect(sti()).toBe('/redaktion/estate');
    expect(screen.queryByRole('button', { name: '+ Opret gods »Opdigtet Gods«' })).toBeNull();
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
  });

  test.each([['logout', null], ['brugerskift', 'u2']])('nyt gods oprettet lige før %s åbnes ikke bagefter', async (_navn, bruger) => {
    const svar = udsat<unknown>();
    mocks.submitChange.mockReturnValue(svar.promise);
    navigate('/redaktion/estate');
    render(<App />);
    fireEvent.change(await screen.findByPlaceholderText('Søg…'), { target: { value: 'Opdigtet Gods' } });
    klik('+ Opret gods »Opdigtet Gods«');
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    mocks.currentSession.mockResolvedValue(session('u2'));
    await send(bruger ? 'SIGNED_IN' : 'SIGNED_OUT', bruger);
    await iRo();
    await act(async () => { svar.resolve(gemt('-77')); });
    await iRo();
    expect(sti()).toBe('/redaktion/estate');
  });

  test.each([['logout', null], ['brugerskift', 'u2']])('ny person oprettet lige før %s kobles ikke i en andens navn', async (_navn, bruger) => {
    const svar = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svar.promise);
    render(<App />);
    const nyt = await screen.findByText('+ Opret et nyt forhold');
    fireEvent.click(nyt);
    fireEvent.change(screen.getAllByPlaceholderText('Søg…').at(-1)!, { target: { value: 'Cilla Eksempel' } });
    klik('+ Findes ikke? Opret »Cilla Eksempel«');
    fireEvent.click(await screen.findByRole('button', { name: 'Opret person' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    mocks.currentSession.mockResolvedValue(session('u2'));
    await send(bruger ? 'SIGNED_IN' : 'SIGNED_OUT', bruger);
    await iRo();
    await act(async () => { svar.resolve(gemt('-77')); });
    await iRo();
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
    expect(sti()).toBe('/redaktion/person/-1');
  });

  test('samlet afvisning af kandidater stopper ved brugerskift: resten sendes ikke i en andens navn', async () => {
    const kandidat = (id: string, sourceId: number) => ({
      id, navn: 'alfa', fuldtNavn: 'Alfa Eksempel', koen: 'mand', titel: null, bogReferencer: [], sourceIds: [sourceId], staged: false,
      foedsel: { date_min: '1660-01-01', date_max: '1660-12-31' }, doed: { date_min: '1730-01-01', date_max: '1730-12-31' }, udenforMatchning: false,
    });
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    mocks.fetchMatchPersoner.mockResolvedValue([kandidat('-1', 3), kandidat('-2', 7), kandidat('-3', 7)]);
    const svar = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svar.promise);
    navigate('/redaktion/sammenlign');
    render(<App />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    klik('Markér som ny person');
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Afvis kandidaterne' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    mocks.currentSession.mockResolvedValue(session('u2'));
    await send('SIGNED_IN', 'u2');
    await iRo();
    await act(async () => { svar.resolve(gemt()); });
    await iRo();
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
  });

  // Sammenlægningen sendes et øjeblik efter klikket (bag Steders spærre); skiftet kan ske imens.
  test('sammenlægning af steder sendes ikke i en andens navn', async () => {
    const sted = (id: string, navn: string) => ({ id, navn, type: 'by', parent_id: null, lat: null, lon: null, koord_kilde: null,
      koord_sikkerhed: null, wikidata_qid: null, fakta: 1, godser: 0, godssted_for: [], laast_7b: false });
    const steder = [sted('-11', 'Eksempelby'), sted('-12', 'Eksempelrup')];
    mocks.kortListe.mockResolvedValue({ steder, godser: [] });
    mocks.kortRegister.mockResolvedValue(steder);
    navigate('/redaktion/steder');
    render(<App />);
    fireEvent.click(await screen.findByRole('button', { name: /^Eksempelby/ }));
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen…' }).disabled).toBe(false));
    klik('Læg sammen…');
    const d = within(await screen.findByRole('dialog', { name: /^Læg ›/ }));
    fireEvent.change(d.getByLabelText('Mål'), { target: { value: 'Eksempelrup' } });
    fireEvent.click(await d.findByRole('option', { name: /^Eksempelrup/ }));
    const knap = d.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen' });
    await waitFor(() => expect(knap.disabled).toBe(false));
    mocks.currentSession.mockResolvedValue(session('u2'));
    await act(async () => { fireEvent.click(knap); mocks.authCb!('SIGNED_IN', 'u2'); });
    await iRo();
    expect(mocks.submitChange).not.toHaveBeenCalled();
  });

  test.each([['logout', null], ['brugerskift', 'u2']])('en fortrydelse, der er undervejs ved %s, låser ikke Steder for den næste', async (_navn, bruger) => {
    mocks.hentHistorik.mockResolvedValue({ saet: [saet({ poster: [post(-1)] })], naeste_foer_id: null });
    mocks.kortListe.mockResolvedValue({ steder: [], godser: [] });
    mocks.kortRegister.mockResolvedValue([]);
    const svar = udsat<unknown>();
    mocks.submitChange.mockReturnValue(svar.promise);
    const nytSted = () => screen.findByRole<HTMLButtonElement>('button', { name: '+ Nyt sted' });
    render(<App />);
    await screen.findByTestId('historik-raekke');
    fireEvent.click(within(screen.getByTestId('historik-raekke')).getByRole('button', { name: 'Fortryd' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    fireEvent.click(screen.getByText('Steder'));
    expect((await nytSted()).disabled).toBe(true);
    mocks.currentSession.mockResolvedValue(session('u2'));
    await send(bruger ? 'SIGNED_IN' : 'SIGNED_OUT', bruger);
    if (!bruger) await send('SIGNED_IN', 'u2');
    await iRo();
    expect((await nytSted()).disabled).toBe(false);
    const hentet = mocks.kortListe.mock.calls.length;
    await act(async () => { svar.resolve(gemt()); });
    await iRo();
    expect((await nytSted()).disabled).toBe(false);
    expect(mocks.kortListe.mock.calls.length).toBe(hentet);
  });

  test('brugerskift til en anden redaktør: den forriges ugemte tekst er væk, og formularen åbner ren', async () => {
    render(<App />);
    await skriv();
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    const ny = udsat<RedSession>();
    mocks.currentSession.mockReturnValueOnce(ny.promise);
    await send('SIGNED_IN', 'u2');
    intetTilbage(); // også mens den nye rolle slås op
    await iRo();
    await act(async () => { ny.resolve(session('u2')); });
    expect(((await aabnRet()) as HTMLInputElement).value).toBe('1702 i Eksempelby');
    expect(ugemteFormularer()).toEqual([]);
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(sti()).toBe('/redaktion/person/-1');
  });
});

describe('eget »Log ud« spørger først ved ugemt tekst', () => {
  test('»Bliv« lader alt stå, og et logout i en anden fane lukker og forklarer stadig', async () => {
    render(<App />);
    await skriv();
    fireEvent.click(screen.getByText('Log ud'));
    await findUgemtDialog();
    klik('Bliv');
    expect((screen.getByPlaceholderText('Værdi') as HTMLInputElement).value).toBe(HEMMELIGT);
    expect(mocks.signOut).not.toHaveBeenCalled();
    await send('SIGNED_OUT', null);
    await loggetUd();
    // Eget logout står ikke hængende: samme bruger logger ind igen i den anden fane.
    await send('SIGNED_IN', 'u1');
    expect((await screen.findAllByText(/Anna Eksempel/)).length).toBeGreaterThan(0);
  });

  test('»Bliv« og derefter et brugerskift væk og tilbage: hvert skift slår igennem', async () => {
    render(<App />);
    await skriv();
    fireEvent.click(screen.getByText('Log ud'));
    await findUgemtDialog();
    klik('Bliv');
    mocks.currentSession.mockResolvedValue(session('u2', 'medlem'));
    await send('SIGNED_IN', 'u2');
    expect(await screen.findByText(/medlem · forslag/)).toBeTruthy();
    mocks.currentSession.mockResolvedValue(session('u1'));
    await send('SIGNED_IN', 'u1');
    expect(await screen.findByText('1 oplysning')).toBeTruthy();
    expect(screen.queryByText(/medlem · forslag/)).toBeNull();
  });

  test('»Forlad uden at gemme« logger ud uden forklaring, og intet bliver stående', async () => {
    render(<App />);
    await skriv();
    fireEvent.click(screen.getByText('Log ud'));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    expect(mocks.signOut).toHaveBeenCalledTimes(1);
    expect(loginSkaerm()).toBeTruthy();
    intetTilbage();
    await send('SIGNED_OUT', null);
    expect(screen.queryByRole('alert')).toBeNull();
    intetTilbage();
  });
});
