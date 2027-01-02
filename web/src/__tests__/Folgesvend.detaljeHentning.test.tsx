// @vitest-environment jsdom
// Review 36 P1: persondetaljen (og en besiddelses ejerrække) hentes ÉN gang ved et dybt link — ikke før modellen
// findes, når den lander og igen, når den lazy geo-kæde laver et nyt model-objekt.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { StrictMode } from 'react';
import { beforeAll, beforeEach, describe, expect, test, vi } from 'vitest';
import { buildModel } from '@daa/core';

// Geo-svaret bærer et mærke, så testen ser forskel på modellens tomme start-geo og det landede svar.
const GEO_MAERKE = 'geo-svar';
const mocks = vi.hoisted(() => ({
  loadModel: vi.fn(),
  fetchPersonDetail: vi.fn(),
  fetchEstates: vi.fn(),
  fetchVaabenGrundlag: vi.fn(),
  fetchAbout: vi.fn(),
  fetchEstateInfo: vi.fn(),
  fetchEstateOwners: vi.fn(),
  currentSession: vi.fn(),
  hentSammeSomNaboer: vi.fn(),
  rpc: vi.fn(),
  kredsGeo: vi.fn(),
  authLytter: null as null | ((event: string, userId: string | null) => void),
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
vi.mock('../supabase', async () => ({ supabase: (await import('../test/kredsSvar')).klientMed(mocks.rpc) }));
// Kortets steder for kredsens person (#622 trin 4); personsiden henter dem, som før fra modellens loadGeo.
vi.mock('../data/kredsGeo', () => ({ hentKredsGeo: mocks.kredsGeo }));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
// #607 pkt 3c: personens samme_som-naboer til forhåndshentningen. Standard: opslaget fejler (ingen forhåndshentning).
vi.mock('../data/sammeSomKanter', () => ({ hentSammeSomNaboer: mocks.hentSammeSomNaboer }));
vi.mock('../data/public', async (importOriginal) => ({
  ...await importOriginal<typeof import('../data/public')>(),
  fetchPersonDetail: mocks.fetchPersonDetail,
  fetchEstates: mocks.fetchEstates,
  fetchVaabenGrundlag: mocks.fetchVaabenGrundlag,
  fetchAbout: mocks.fetchAbout,
  fetchEstateInfo: mocks.fetchEstateInfo,
  fetchEstateOwners: mocks.fetchEstateOwners,
}));
vi.mock('../data/auth', () => ({
  LOGIN_UDFALD: 'LOGIN_UDFALD',
  currentSession: mocks.currentSession,
  signIn: vi.fn(), onAuthChange: (f: (event: string, userId: string | null) => void) => { mocks.authLytter = f; return () => {}; },
  loginFejlTekst: () => 'Login lykkedes ikke.',
  signOut: vi.fn(),
}));
vi.mock('../data/bookmarks', () => ({
  useBookmarks: () => ({
    canSave: false, ready: true, hydrationVersion: 1, ids: new Set<string>(), viste: new Set<string>(), has: () => false, toggle: vi.fn(),
  }),
}));
// Personsiden viser, om modellen har fået geo — beviset for, at geo-kæden faktisk er landet i testen.
// Hver render noteres (focusId + detaljens bio), så testen kan se, om en anden persons detalje nåede siden.
const personSideRenders = vi.hoisted(() => [] as { focusId: string; bio: string | null }[]);
// Knappen »rul« svarer til, at livsrejsen nærmer sig skærmen.
vi.mock('../components/PersonSide', () => ({
  PersonSide: (props: {
    focusId: string; model: { geo?: { maerke?: string } }; detail: { bio: string; media: { id: string }[] | null; mediaFejl?: boolean; offices: { label: string }[] | null; navneFejl?: boolean; sources: { work: string }[] | null; kilderFejl?: boolean } | null;
    detailError?: string | null; onRetry?: () => void;
    geoFejl?: boolean; geoLoading?: boolean; onBehovGeo?: () => void; onProevGeoIgen?: () => void;
  }) => (
    personSideRenders.push({ focusId: props.focusId, bio: props.detail?.bio ?? null }),
    <main>
      Personside {props.focusId}: {props.detail ? props.detail.bio : 'henter'} · {props.model.geo?.maerke === GEO_MAERKE ? 'geo landet' : 'uden geo'}
      <p data-testid="billeder">{props.detail?.mediaFejl ? 'fejl' : props.detail?.media === null ? 'på vej' : props.detail?.media.map((m) => m.id).join(',') ?? '-'}</p>
      <p data-testid="embeder">{props.detail?.navneFejl ? 'fejl' : props.detail?.offices === null ? 'på vej' : props.detail?.offices.map((o) => o.label).join(',') ?? '-'}</p>
      <p data-testid="kilder">{props.detail?.kilderFejl ? 'fejl' : props.detail?.sources === null ? 'på vej' : props.detail?.sources.map((s) => s.work).join(',') ?? '-'}</p>
      {props.detailError && <p>siden fejlede</p>}
      <button type="button" onClick={props.onRetry}>prøv detaljen igen</button>
      {props.geoFejl && <p>kortfejl</p>}
      {props.geoLoading && <p>kortet henter</p>}
      <button type="button" onClick={props.onBehovGeo}>rul</button>
      <button type="button" onClick={props.onProevGeoIgen}>prøv kort igen</button>
    </main>
  ),
}));
vi.mock('../components/TreeView', () => ({ TreeView: () => <div>Stamtræet</div> }));
vi.mock('../components/DetailPanel', () => ({ DetailPanel: () => <aside>panel</aside> }));
vi.mock('../components/RelateView', () => ({ RelateView: () => <div>Slægtskabssiden</div> }));
vi.mock('../components/EstatesView', () => ({
  EstatesView: (props: { ejere: { status: string }; geo?: { maerke?: string }; estates: unknown[] | null; estatesFejl: boolean; onRetryEstates: () => void }) => (
    <main>
      Besiddelse: ejere {props.ejere.status} · {props.geo?.maerke === GEO_MAERKE ? 'geo landet' : 'uden geo'}
      <p data-testid="godser">{props.estatesFejl ? 'fejl' : props.estates ? `${props.estates.length} godser` : 'henter godser'}</p>
      <button type="button" onClick={props.onRetryEstates}>prøv godser igen</button>
    </main>
  ),
}));

import Folgesvend from '../Folgesvend';
import { hentAlleSider } from '../test/hentSider';
import { kredsRpc, kredsSvar, personRaekke, raekker, UDEN_KREDS } from '../test/kredsSvar';
import { tilladTilbagefald, vogtTilbagefald } from '../test/ingenTilbagefald';

function udskudt<T>() {
  let resolve!: (v: T) => void;
  const promise = new Promise<T>((r) => { resolve = r; });
  return { promise, resolve };
}

const DETALJE = { bio: 'Hentet', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null };
// Foldet person (samme_som): '1' har medlemmerne '1' og '7' — kun modellen ved det.
function lavModel() {
  const base = buildModel({
    persons: [{ id: '1', name: 'Testperson', born: null, died: 1900, years: '', title: '', bio: '', privat: false }],
    unions: [],
    parentChild: [],
  });
  return {
    ...base,
    byId: { ...base.byId, '1': { ...base.byId['1'], mergedFrom: [{ personId: '1', linje: null, nr: null, nr_label: null }, { personId: '7', linje: null, nr: null, nr_label: null }] } },
    sourcesBy: { '1': [{ ref: 'Linje I, nr. 1', work: 'DAA 1939' }] },
  };
}

// De samme personer som databasens rækker: en gæst får personens kreds (#622 trin 4). '1' er foldet med '7', og begge har et bog-nummer.
const RAEKKER = raekker({
  personer: [personRaekke({ id: '1', visning_navn: 'Testperson', visning_doed: '1900' }), personRaekke({ id: '2', visning_navn: 'Anden person', visning_doed: '1900' }), personRaekke({ id: '7' })],
  samme_som: [{ alias: '7', canonical: '1' }],
  koordinater: ['1', '2'].map((person_id) => ({ person_id, source_id: 1, legacy_line_code: 'I', printed_number: Number(person_id), printed_number_label: person_id,
    generation_local: null, generation_global: null, kuld_label: null, provenance_kind: 'placement', printed_page: null })) as never,
  kilder: [{ id: 1, slags: 'DAA-udgave', titel: 'Opdigtet', udgave: 'DAA 1939', aar: 1939, ekstern: null }] as never,
});
// Siden på hele slægtens model, som før kredsen (kaldet findes ikke i databasen endnu).
const paaFuldModel = () => { tilladTilbagefald(); mocks.rpc.mockImplementation(UDEN_KREDS); };

beforeAll(hentAlleSider);
vogtTilbagefald();
beforeEach(() => {
  vi.clearAllMocks();
  mocks.rpc.mockImplementation(kredsRpc(RAEKKER));
  mocks.kredsGeo.mockReturnValue(new Promise(() => {}));
  personSideRenders.length = 0;
  locCache.v = null;
  mocks.currentSession.mockResolvedValue(null);
  mocks.fetchPersonDetail.mockResolvedValue(DETALJE);
  mocks.hentSammeSomNaboer.mockRejectedValue(new Error('ingen forbindelse'));
  mocks.fetchEstates.mockResolvedValue({ estates: [{ id: '1', navn: 'Wittenberg', slags: 'gods', ownerCount: 1 }], sammenlagt: new Map(), hoererUnder: [], ikkeGods: [] });
  mocks.fetchVaabenGrundlag.mockResolvedValue({ vaaben: [], koblinger: [], medierPrVaaben: {}, linjer: [], slaegtIdBySlug: {} });
  mocks.fetchAbout.mockResolvedValue({ rows: [], lineageRows: [] });
  mocks.fetchEstateInfo.mockResolvedValue({ narrativ: '', sted: '', media: [] });
  mocks.fetchEstateOwners.mockResolvedValue([]);
});

test('dybt link /person/<id>: detaljen hentes præcis én gang gennem kredsen på vej → kredsen lander → geo lander', async () => {
  window.history.replaceState({}, '', '/person/1');
  const kredsSvaret = udskudt<unknown>();
  const geoSvar = udskudt<unknown>();
  mocks.rpc.mockReturnValue(kredsSvaret.promise);
  mocks.kredsGeo.mockReturnValue(geoSvar.promise);
  render(<Folgesvend />);

  // Før kredsen findes, hentes intet (medlems-id'erne kendes ikke).
  await waitFor(() => expect(mocks.rpc).toHaveBeenCalledTimes(1));
  expect(mocks.fetchPersonDetail).not.toHaveBeenCalled();

  kredsSvaret.resolve({ data: kredsSvar(RAEKKER, '1'), error: null });
  await screen.findByText(/Personside 1: Hentet · uden geo/);
  expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(1);
  // Hentet med kredsens viden: begge medlems-id'er, og ingen kildeopslag (personen har et bog-nummer).
  const [id, members, hentKilder, , redaktoer] = mocks.fetchPersonDetail.mock.calls[0];
  expect(id).toBe('1');
  expect(members).toEqual(['1', '7']);
  expect(hentKilder).toBe(false);
  expect(redaktoer).toBe(false);

  // R38-22: stederne hentes først, når kortet nærmer sig skærmen.
  expect(mocks.kredsGeo).not.toHaveBeenCalled();
  fireEvent.click(screen.getByRole('button', { name: 'rul' }));
  await waitFor(() => expect(mocks.kredsGeo).toHaveBeenCalledTimes(1));
  geoSvar.resolve({ geo: { points: [], maerke: GEO_MAERKE }, fejl: false });
  await screen.findByText(/geo landet/);
  expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(1);
});

// #607 pkt 3c: detaljen venter på den gendannede session (før hentede siden én gang som gæst med redaktørens login og
// igen som redaktør). Nu: én hentning, som redaktør — med kladder.
test('gendannet redaktør-session: detaljen hentes først, når rollen kendes — én gang, med kladder', async () => {
  window.history.replaceState({}, '', '/person/1');
  const sessionSvar = udskudt<unknown>();
  mocks.currentSession.mockReturnValue(sessionSvar.promise);
  mocks.loadModel.mockResolvedValue({ ...lavModel(), loadGeo: () => new Promise(() => {}) });
  render(<Folgesvend />);
  await screen.findByText('Henter …'); // intet hentes, før rollen kendes, så siden er heller ikke tegnet endnu
  expect(mocks.loadModel).not.toHaveBeenCalled();
  expect(mocks.fetchPersonDetail).not.toHaveBeenCalled();

  sessionSvar.resolve({ email: 'r@x', role: 'redaktion', userId: 'u1' });
  await screen.findByText(/Personside 1: Hentet/);
  expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(1);
  expect(mocks.fetchPersonDetail.mock.calls[0][4]).toBe(true);
});

test('dybt link /besiddelse/<id>: ejerrækken hentes præcis én gang gennem model=null → model lander → geo lander', async () => {
  window.history.replaceState({}, '', '/besiddelse/1');
  const modelSvar = udskudt<unknown>();
  const geoSvar = udskudt<unknown>();
  let geoBedt = false;
  mocks.loadModel.mockReturnValue(modelSvar.promise);
  render(<Folgesvend />);
  await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(1));
  expect(mocks.fetchEstateOwners).not.toHaveBeenCalled();

  modelSvar.resolve({ ...lavModel(), loadGeo: () => { geoBedt = true; return geoSvar.promise; } });
  await screen.findByText('Besiddelse: ejere ok · uden geo');
  expect(mocks.fetchEstateOwners).toHaveBeenCalledTimes(1);
  expect(geoBedt).toBe(true);

  geoSvar.resolve({ geo: { points: [], maerke: GEO_MAERKE }, fejl: false });
  await screen.findByText('Besiddelse: ejere ok · geo landet');
  expect(mocks.fetchEstateOwners).toHaveBeenCalledTimes(1);
});

test('personskift: den forrige persons detalje når aldrig den nye persons side (heller ikke i én render)', async () => {
  window.history.replaceState({}, '', '/person/1');
  const base = buildModel({
    persons: [
      { id: '1', name: 'Testperson', born: null, died: 1900, years: '', title: '', bio: '', privat: false },
      { id: '2', name: 'Anden person', born: null, died: 1900, years: '', title: '', bio: '', privat: false },
    ],
    unions: [],
    parentChild: [],
  });
  mocks.loadModel.mockResolvedValue({ ...base, loadGeo: () => new Promise(() => {}) });
  const { rerender } = render(<Folgesvend />);
  await screen.findByText(/Personside 1: Hentet/);
  // Person 2's detalje kommer aldrig: siden må vise »henter«, ikke person 1's detalje.
  mocks.fetchPersonDetail.mockReturnValue(new Promise(() => {}));
  window.history.replaceState({}, '', '/person/2');
  rerender(<Folgesvend />);
  await screen.findByText(/Personside 2: henter/);
  const forkerte = personSideRenders.filter((r) => r.focusId === '2' && r.bio !== null);
  expect(forkerte).toEqual([]);
});

// #607 pkt 3c: mens modellen hentes, begynder siden på detaljen med personens samme_som-naboer som medlemmer.
test('3c: detaljen hentes, mens modellen hentes, og genbruges, når medlemmerne passer', async () => {
  paaFuldModel();
  window.history.replaceState({}, '', '/person/1');
  mocks.hentSammeSomNaboer.mockResolvedValue(['7']);
  const modelSvar = udskudt<unknown>();
  mocks.loadModel.mockReturnValue(modelSvar.promise);
  render(<Folgesvend />);
  await waitFor(() => expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(1));
  expect(mocks.fetchPersonDetail.mock.calls[0].slice(0, 3)).toEqual(['1', ['1', '7'], false]);

  modelSvar.resolve({ ...lavModel(), loadGeo: () => new Promise(() => {}) });
  await screen.findByText(/Personside 1: Hentet/);
  expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(1);
});

test('3c: passer modellens medlemmer ikke med gættet, hentes detaljen igen med modellens', async () => {
  paaFuldModel();
  window.history.replaceState({}, '', '/person/1');
  mocks.hentSammeSomNaboer.mockResolvedValue([]);
  const modelSvar = udskudt<unknown>();
  mocks.loadModel.mockReturnValue(modelSvar.promise);
  render(<Folgesvend />);
  await waitFor(() => expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(1));
  modelSvar.resolve({ ...lavModel(), loadGeo: () => new Promise(() => {}) });
  await screen.findByText(/Personside 1: Hentet/);
  expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(2);
  expect(mocks.fetchPersonDetail.mock.calls[1][1]).toEqual(['1', '7']);
});

// #607 pkt 3d: tilbage til en person, der lige er vist, viser detaljen straks og henter den ikke igen.
test('3d: tilbage til en person viser detaljen straks fra cachen', async () => {
  window.history.replaceState({}, '', '/person/1');
  const base = buildModel({
    persons: [
      { id: '1', name: 'Testperson', born: null, died: 1900, years: '', title: '', bio: '', privat: false },
      { id: '2', name: 'Anden person', born: null, died: 1900, years: '', title: '', bio: '', privat: false },
    ],
    unions: [],
    parentChild: [],
  });
  mocks.loadModel.mockResolvedValue({ ...base, sourcesBy: { '1': [{ ref: 'I-1', work: 'DAA 1939' }], '2': [{ ref: 'I-2', work: 'DAA 1939' }] }, loadGeo: () => new Promise(() => {}) });
  const { rerender } = render(<Folgesvend />);
  await screen.findByText(/Personside 1: Hentet/);
  mocks.fetchPersonDetail.mockResolvedValue({ ...DETALJE, bio: 'Anden' });
  window.history.replaceState({}, '', '/person/2');
  rerender(<Folgesvend />);
  await screen.findByText(/Personside 2: Anden/);
  personSideRenders.length = 0;
  window.history.replaceState({}, '', '/person/1');
  rerender(<Folgesvend />);
  await screen.findByText(/Personside 1: Hentet/);
  expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(2);
  expect(personSideRenders.filter((r) => r.focusId === '1' && r.bio === null)).toEqual([]);
});

// Log ud (også i en anden fane) henter modellen forfra; detaljer hentet med det gamle login må ikke vises bagefter.
test('3d: efter log ud hentes detaljen igen — intet fra det gamle login genbruges', async () => {
  window.history.replaceState({}, '', '/person/1');
  mocks.loadModel.mockImplementation(async () => ({ ...lavModel(), loadGeo: () => new Promise(() => {}) }));
  render(<Folgesvend />);
  await screen.findByText(/Personside 1: Hentet/);
  expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(1);
  mocks.fetchPersonDetail.mockResolvedValue({ ...DETALJE, bio: 'Som gæst' });
  act(() => mocks.authLytter!('SIGNED_OUT', null));
  await screen.findByText(/Personside 1: Som gæst/);
  expect(mocks.rpc).toHaveBeenCalledTimes(2);
  expect(mocks.loadModel).not.toHaveBeenCalled();
  expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(2);
});

// Før den gemte session er slået op, kan Supabase-klienten sende redaktørens login, mens siden tror, læseren er gæst.
test('3c: forhåndshentningen venter, til sessionen er slået op', async () => {
  paaFuldModel();
  window.history.replaceState({}, '', '/person/1');
  mocks.hentSammeSomNaboer.mockResolvedValue(['7']);
  const sessionSvar = udskudt<unknown>();
  mocks.currentSession.mockReturnValue(sessionSvar.promise);
  mocks.loadModel.mockReturnValue(new Promise(() => {}));
  render(<Folgesvend />);
  await waitFor(() => expect(mocks.currentSession).toHaveBeenCalledTimes(1));
  await new Promise((r) => setTimeout(r, 20));
  expect(mocks.fetchPersonDetail).not.toHaveBeenCalled();
  sessionSvar.resolve(null);
  await waitFor(() => expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(1));
});

// En redaktør kan rette personen i en anden fane. Tilbage til personen efter mere end 10 s: den gemte detalje vises straks,
// men en frisk hentes i baggrunden og skifter den ud.
test('3d, redaktør: en gemt detalje over 10 s gammel vises straks og skiftes ud med en frisk', async () => {
  vi.useFakeTimers({ toFake: ['Date'] });
  try {
    window.history.replaceState({}, '', '/person/1');
    mocks.currentSession.mockResolvedValue({ email: 'r@x', role: 'redaktion', userId: 'u1' });
    const base = buildModel({
      persons: [
        { id: '1', name: 'Testperson', born: null, died: 1900, years: '', title: '', bio: '', privat: false },
        { id: '2', name: 'Anden person', born: null, died: 1900, years: '', title: '', bio: '', privat: false },
      ],
      unions: [],
      parentChild: [],
    });
    mocks.loadModel.mockResolvedValue({ ...base, sourcesBy: { '1': [{ ref: 'I-1', work: 'DAA 1939' }], '2': [{ ref: 'I-2', work: 'DAA 1939' }] }, loadGeo: () => new Promise(() => {}) });
    const { rerender } = render(<Folgesvend />);
    await screen.findByText(/Personside 1: Hentet/);
    window.history.replaceState({}, '', '/person/2');
    rerender(<Folgesvend />);
    await waitFor(() => expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(2));
    vi.setSystemTime(Date.now() + 11_000);
    const frisk = udskudt<unknown>();
    mocks.fetchPersonDetail.mockReturnValue(frisk.promise);
    personSideRenders.length = 0;
    window.history.replaceState({}, '', '/person/1');
    rerender(<Folgesvend />);
    await screen.findByText(/Personside 1: Hentet/);
    expect(personSideRenders.filter((r) => r.focusId === '1' && r.bio === null)).toEqual([]);
    await waitFor(() => expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(3));
    frisk.resolve({ ...DETALJE, bio: 'Rettet i en anden fane' });
    await screen.findByText(/Personside 1: Rettet i en anden fane/);
  } finally {
    vi.useRealTimers();
  }
});

test('kortets steder fejler: siden får det at vide, og »Prøv igen« henter dem på ny (R38-22)', async () => {
  window.history.replaceState({}, '', '/person/1');
  mocks.kredsGeo
    .mockResolvedValueOnce({ geo: { points: [] }, fejl: true })
    .mockRejectedValueOnce(new Error('opdigtet fejl'))
    .mockResolvedValueOnce({ geo: { points: [], maerke: GEO_MAERKE }, fejl: false });
  render(<Folgesvend />);
  await screen.findByText(/Personside 1: Hentet/);
  fireEvent.click(screen.getByRole('button', { name: 'rul' }));
  await screen.findByText('kortfejl');
  fireEvent.click(screen.getByRole('button', { name: 'prøv kort igen' }));
  await waitFor(() => expect(mocks.kredsGeo).toHaveBeenCalledTimes(2));
  await screen.findByText('kortfejl');
  fireEvent.click(screen.getByRole('button', { name: 'prøv kort igen' }));
  await screen.findByText(/geo landet/);
  expect(screen.queryByText('kortfejl')).toBeNull();
});

test('genforsøg efter en fejl siger »henter«, også når der allerede er punkter fra andre (R38-22)', async () => {
  window.history.replaceState({}, '', '/person/1');
  mocks.kredsGeo
    .mockResolvedValueOnce({ geo: { points: [{ id: 1 }] }, fejl: true })
    .mockReturnValueOnce(new Promise(() => {}));
  render(<Folgesvend />);
  await screen.findByText(/Personside 1: Hentet/);
  fireEvent.click(screen.getByRole('button', { name: 'rul' }));
  await screen.findByText('kortfejl');
  fireEvent.click(screen.getByRole('button', { name: 'prøv kort igen' }));
  await screen.findByText('kortet henter');
  expect(screen.queryByText('kortfejl')).toBeNull();
});

test('rolleopslaget fejler, og »Prøv igen« lykkes for samme bruger: den nye model henter selv stederne', async () => {
  window.history.replaceState({}, '', '/person/1');
  mocks.currentSession.mockResolvedValue({ email: 'r@example.test', role: 'redaktion', userId: 'u1' });
  const loadGeo: ReturnType<typeof vi.fn>[] = [];
  mocks.loadModel.mockImplementation(async () => {
    const hent = vi.fn(async () => ({ geo: { points: [{ id: 1 }], maerke: GEO_MAERKE }, fejl: false }));
    loadGeo.push(hent); // som i produktion: hver model har sin egen loadGeo
    return { ...lavModel(), loadGeo: hent };
  });
  render(<Folgesvend />);
  await screen.findByText(/Personside 1: Hentet/);
  fireEvent.click(screen.getByRole('button', { name: 'rul' }));
  await screen.findByText(/geo landet/);
  const foer = loadGeo.length;

  mocks.currentSession.mockRejectedValueOnce(new Error('rolleopslag fejlede'));
  await act(async () => { mocks.authLytter!('USER_UPDATED', 'u1'); });
  fireEvent.click(await screen.findByRole('button', { name: 'Prøv igen' }));
  await screen.findByText(/geo landet/);
  expect(loadGeo.length).toBeGreaterThan(foer);
  expect(loadGeo.at(-1)).toHaveBeenCalledTimes(1);
});

describe('billederne kommer efter teksten (R38-23)', () => {
  const billede = (id: string) => ({ media: [{ id }], mediaFejl: false });
  beforeEach(() => { window.history.replaceState({}, '', '/person/1'); });

  test('teksten vises straks; billederne sættes ind, når de lander', async () => {
    const senere = udskudt<unknown>();
    mocks.fetchPersonDetail.mockResolvedValue({ ...DETALJE, media: null, mediaSenere: senere.promise });
    mocks.loadModel.mockResolvedValue({ ...lavModel(), loadGeo: () => new Promise(() => {}) });
    render(<Folgesvend />);
    await screen.findByText(/Personside 1: Hentet/);
    expect(screen.getByTestId('billeder').textContent).toBe('på vej');
    await act(async () => senere.resolve(billede('b1')));
    expect(screen.getByTestId('billeder').textContent).toBe('b1');
    expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(1);
  });

  test('billederne kan ikke hentes: siden får fejlen, ikke »ingen billeder«', async () => {
    const senere = udskudt<unknown>();
    mocks.fetchPersonDetail.mockResolvedValue({ ...DETALJE, media: null, mediaSenere: senere.promise });
    mocks.loadModel.mockResolvedValue({ ...lavModel(), loadGeo: () => new Promise(() => {}) });
    render(<Folgesvend />);
    await screen.findByText(/Personside 1: Hentet/);
    await act(async () => senere.resolve({ media: [], mediaFejl: true }));
    expect(screen.getByTestId('billeder').textContent).toBe('fejl');
  });

  test('log ud, mens redaktørens billeder er på vej: de når aldrig gæstens side', async () => {
    const senere = udskudt<unknown>();
    mocks.currentSession.mockResolvedValue({ email: 'r@example.test', role: 'redaktion', userId: 'u1' });
    mocks.loadModel.mockImplementation(async () => ({ ...lavModel(), loadGeo: () => new Promise(() => {}) }));
    mocks.fetchPersonDetail.mockResolvedValueOnce({ ...DETALJE, bio: 'Kladde', media: null, mediaSenere: senere.promise });
    render(<Folgesvend />);
    await screen.findByText(/Personside 1: Kladde/);
    await act(async () => { mocks.authLytter!('SIGNED_OUT', null); });
    await screen.findByText(/Personside 1: Hentet/);
    await act(async () => senere.resolve(billede('kladdebillede')));
    expect(screen.getByTestId('billeder').textContent).toBe('');
  });
});

describe('embeder, besiddelser og kilder kommer efter teksten (#622 trin 4)', () => {
  type Navne = { offices: { label: string; period: string; rolle: null }[] | null; estates: never[] | null; navneFejl: boolean };
  type Kilder = { sources: { work: string }[] | null; kilderFejl: boolean };
  const navneSvar = (label: string): Navne => ({ offices: [{ label, period: '', rolle: null }], estates: [], navneFejl: false });
  const senere = () => { const navne = udskudt<Navne>(); const kilder = udskudt<Kilder>(); return { navne, kilder,
    d: { ...DETALJE, offices: null, estates: null, navneSenere: navne.promise, sources: null, kilderSenere: kilder.promise } }; };
  const tekst = (id: string) => screen.getByTestId(id).textContent;
  beforeEach(() => { window.history.replaceState({}, '', '/person/1'); });

  test('teksten vises straks, og hver del sættes ind, når den lander', async () => {
    const x = senere();
    mocks.fetchPersonDetail.mockResolvedValue(x.d);
    render(<Folgesvend />);
    await screen.findByText(/Personside 1: Hentet/);
    expect([tekst('embeder'), tekst('kilder')]).toEqual(['på vej', 'på vej']);
    await act(async () => x.kilder.resolve({ sources: [{ work: 'Prøvebog' }], kilderFejl: false }));
    expect([tekst('embeder'), tekst('kilder')]).toEqual(['på vej', 'Prøvebog']);
    await act(async () => x.navne.resolve(navneSvar('Kammerherre')));
    expect([tekst('embeder'), tekst('kilder')]).toEqual(['Kammerherre', 'Prøvebog']);
    expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(1);
  });

  test('fejl i det senere: teksten bliver stående, også mens »Prøv igen« henter, og hvis det fejler igen', async () => {
    const x = senere();
    mocks.fetchPersonDetail.mockResolvedValueOnce(x.d);
    render(<Folgesvend />);
    await screen.findByText(/Personside 1: Hentet/);
    await act(async () => { x.navne.resolve({ offices: null, estates: null, navneFejl: true }); x.kilder.resolve({ sources: null, kilderFejl: true }); });
    expect([tekst('embeder'), tekst('kilder')]).toEqual(['fejl', 'fejl']);
    expect(screen.getByText(/Personside 1: Hentet/)).toBeTruthy();

    let afvis!: (e: Error) => void;
    mocks.fetchPersonDetail.mockReturnValueOnce(new Promise((_, r) => { afvis = r; }));
    fireEvent.click(screen.getByRole('button', { name: 'prøv detaljen igen' }));
    expect(screen.getByText(/Personside 1: Hentet/)).toBeTruthy();
    expect([tekst('embeder'), tekst('kilder')]).toEqual(['på vej', 'på vej']);
    vi.spyOn(console, 'warn').mockImplementationOnce(() => {});
    await act(async () => afvis(new Error('opdigtet')));
    expect(screen.getByText(/Personside 1: Hentet/)).toBeTruthy();
    expect(screen.queryByText('siden fejlede')).toBeNull();
    expect([tekst('embeder'), tekst('kilder')]).toEqual(['fejl', 'fejl']);

    mocks.fetchPersonDetail.mockResolvedValueOnce({ ...DETALJE, offices: navneSvar('Kammerherre').offices });
    fireEvent.click(screen.getByRole('button', { name: 'prøv detaljen igen' }));
    await waitFor(() => expect(tekst('embeder')).toBe('Kammerherre'));
    expect(tekst('kilder')).toBe('');
  });

  test('klik videre, før det senere er landet: det når aldrig den næste person, men er der, når læseren går tilbage', async () => {
    const x = senere();
    mocks.fetchPersonDetail.mockImplementation(async (id: string) => (id === '1' ? x.d : { ...DETALJE, bio: 'Toeren' }));
    const { rerender } = render(<Folgesvend />);
    await screen.findByText(/Personside 1: Hentet/);
    window.history.replaceState({}, '', '/person/2');
    rerender(<Folgesvend />);
    await screen.findByText(/Personside 2: Toeren/);
    await act(async () => { x.navne.resolve(navneSvar('Kammerherre')); x.kilder.resolve({ sources: [], kilderFejl: false }); });
    expect(screen.getByText(/Personside 2: Toeren/)).toBeTruthy();
    expect(tekst('embeder')).toBe('');
    window.history.replaceState({}, '', '/person/1');
    rerender(<Folgesvend />);
    expect(screen.getByText(/Personside 1: Hentet/)).toBeTruthy();
    expect(tekst('embeder')).toBe('Kammerherre');
  });

  test('log ud, mens redaktørens embeder er på vej: de når aldrig gæstens side', async () => {
    const x = senere();
    mocks.currentSession.mockResolvedValue({ email: 'r@example.test', role: 'redaktion', userId: 'u1' });
    mocks.loadModel.mockImplementation(async () => ({ ...lavModel(), loadGeo: () => new Promise(() => {}) }));
    mocks.fetchPersonDetail.mockResolvedValueOnce({ ...x.d, bio: 'Kladde' });
    render(<Folgesvend />);
    await screen.findByText(/Personside 1: Kladde/);
    await act(async () => { mocks.authLytter!('SIGNED_OUT', null); });
    await screen.findByText(/Personside 1: Hentet/);
    await act(async () => x.navne.resolve(navneSvar('Hemmelig')));
    expect(tekst('embeder')).toBe('');
  });
});

// #622 trin 4: besiddelserne hentes kun, hvor de vises (forsiden, slægtssiden, besiddelser og søgning).
const GODSER = { estates: [{ id: '1', navn: 'Wittenberg', slags: 'gods', ownerCount: 1 }], sammenlagt: new Map(), hoererUnder: [], ikkeGods: [] };
const vent = () => act(async () => { await new Promise((r) => setTimeout(r, 20)); });

test.each([
  ['/person/1', /Personside 1: Hentet/],
  ['/slaegt/reventlow/stamtrae?fokus=1', 'Stamtræet'],
  ['/slaegtskab', 'Slægtskabssiden'],
])('%s henter ikke besiddelserne', async (sti, synlig) => {
  window.history.replaceState({}, '', sti);
  mocks.loadModel.mockResolvedValue({ ...lavModel(), loadGeo: () => new Promise(() => {}) });
  render(<Folgesvend />);
  await screen.findByText(synlig);
  await vent();
  expect(mocks.fetchEstates).not.toHaveBeenCalled();
});

test('går læseren til besiddelserne, hentes de; skift væk og tilbage midt i kaldet giver stadig ét kald', async () => {
  const svar = udskudt<unknown>();
  mocks.fetchEstates.mockReturnValue(svar.promise);
  mocks.loadModel.mockResolvedValue({ ...lavModel(), loadGeo: () => new Promise(() => {}) });
  window.history.replaceState({}, '', '/person/1');
  const { rerender } = render(<Folgesvend />);
  await screen.findByText(/Personside 1: Hentet/);
  expect(mocks.fetchEstates).not.toHaveBeenCalled();
  const gaaTil = async (sti: string) => { window.history.replaceState({}, '', sti); rerender(<Folgesvend />); await vent(); };
  await gaaTil('/slaegt/reventlow/besiddelser');
  expect(screen.getByTestId('godser').textContent).toBe('henter godser');
  await gaaTil('/person/1');
  await gaaTil('/slaegt/reventlow/besiddelser');
  await act(async () => svar.resolve(GODSER));
  expect(screen.getByTestId('godser').textContent).toBe('1 godser');
  expect(mocks.fetchEstates).toHaveBeenCalledTimes(1);
});

test('en fejlet hentning kan prøves igen', async () => {
  mocks.fetchEstates.mockRejectedValueOnce(new Error('netværk')).mockResolvedValue(GODSER);
  mocks.loadModel.mockResolvedValue({ ...lavModel(), loadGeo: () => new Promise(() => {}) });
  window.history.replaceState({}, '', '/slaegt/reventlow/besiddelser');
  render(<Folgesvend />);
  await waitFor(() => expect(screen.getByTestId('godser').textContent).toBe('fejl'));
  fireEvent.click(screen.getByRole('button', { name: 'prøv godser igen' }));
  await waitFor(() => expect(screen.getByTestId('godser').textContent).toBe('1 godser'));
  expect(mocks.fetchEstates).toHaveBeenCalledTimes(2);
});

test('StrictMode (som i appen): effekten kører to gange, men giver ét kald, og svaret bruges', async () => {
  mocks.loadModel.mockResolvedValue({ ...lavModel(), loadGeo: () => new Promise(() => {}) });
  window.history.replaceState({}, '', '/slaegt/reventlow/besiddelser');
  render(<StrictMode><Folgesvend /></StrictMode>);
  await waitFor(() => expect(screen.getByTestId('godser').textContent).toBe('1 godser'));
  expect(mocks.fetchEstates).toHaveBeenCalledTimes(1);
});
