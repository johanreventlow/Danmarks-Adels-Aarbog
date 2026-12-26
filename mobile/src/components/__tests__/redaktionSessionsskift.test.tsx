// #763: personredaktøren og ændringshistorikken holder hentede data i skærmens egen tilstand. Logges der ud, eller
// skifter brugeren, skal de væk straks, og den nye brugers svar skal hentes forfra.
import { buildModel } from '@daa/core';
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import type { ReactElement } from 'react';

jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '1' }),
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
  useFocusEffect: jest.fn(),
  // Fanerne tegnes ikke; kun »Tilføj«-knappens tryk fanges.
  Tabs: Object.assign(({ children }: { children: unknown }) => children, {
    Screen: ({ name, listeners }: { name: string; listeners?: { tabPress: (e: { preventDefault: () => void }) => void } }) => {
      if (name === 'tilfoej') mockTilfoej = () => listeners!.tabPress({ preventDefault: () => {} });
      return null;
    },
  }),
}));
let mockTilfoej: () => void;
let mockArk: { change?: unknown; onUafklaret?: () => void; onClose: () => void };
let mockDetalje: { onGemMetadata: (p: Record<string, unknown>) => void };
let mockNyHistorie: (post: unknown) => void;
const mockVaelger = jest.fn((_props: unknown) => null);
jest.mock('../redaktion/EntitetPicker', () => ({ EntitetPicker: (p: unknown) => mockVaelger(p) }));
jest.mock('../redaktion/HaendelseTidslinje', () => ({ HaendelseTidslinje: (p: { onNyHistorie: (post: unknown) => void }) => { mockNyHistorie = p.onNyHistorie; return null; } }));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({ SkrivePreviewSheet: (p: typeof mockArk) => { mockArk = p; return null; } }));
jest.mock('../redaktion/LoginSheet', () => ({ LoginSheet: () => null }));
jest.mock('../redaktion/ForaeldrePaastandePanel', () => ({ ForaeldrePaastandePanel: () => null }));
jest.mock('../redaktion/MaterialeSektion', () => ({ MaterialeSektion: () => null }));
jest.mock('../../lib/media', () => ({ useMediaAndThumbUris: () => ({ uris: {}, thumbUris: {}, klar: true }) }));
jest.mock('../redaktion/MediaDetaljeSheet', () => ({ MediaDetaljeSheet: (p: typeof mockDetalje) => { mockDetalje = p; return null; } }));
// Ejersektionen holder sit udkast og sin ventende ændring i egen tilstand.
jest.mock('../redaktion/EjereSektion', () => ({ EjereSektion: () => {
  const { useState } = jest.requireActual('react') as typeof import('react');
  const { TextInput } = jest.requireActual('react-native') as typeof import('react-native');
  const [tekst, setTekst] = useState('');
  return <TextInput accessibilityLabel="Ejerudkast" value={tekst} onChangeText={setTekst} />;
} }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../data/load', () => ({ loadFromSupabase: jest.fn(() => new Promise(() => undefined)) }));
jest.mock('../../lib/supabase', () => ({
  sessionsloesKlient: () => null,
  supabase: { auth: { getSession: () => new Promise(() => undefined), onAuthStateChange: jest.fn() } },
}));
const mockHistorik = jest.fn();
const mockKonflikter = jest.fn();
const mockEvidens = jest.fn();
jest.mock('../../data/redaktionRead', () => ({
  ...jest.requireActual('../../data/redaktionRead'),
  fetchHistorik: () => mockHistorik(),
  fetchDoedeLinks: () => Promise.resolve([]),
  fetchKonflikter: () => mockKonflikter(),
  fetchPersonEvidence: () => mockEvidens(),
  // De øvrige hentninger svarer aldrig: prøverne rører dem ikke, og den rigtige hentning støjer mod attrappen.
  fetchPersonPrivat: () => new Promise(() => undefined),
  fetchForaeldreUkendtMarkering: () => new Promise(() => undefined),
  fetchPersonRelationer: () => new Promise(() => undefined),
  fetchPersonFamilie: () => new Promise(() => undefined),
  fetchSammeSomLinks: () => new Promise(() => undefined),
  fetchPersonMedia: () => new Promise(() => undefined),
  fetchForaeldreSlot: () => new Promise(() => undefined), fetchBarnFamilie: () => new Promise(() => undefined),
  fetchHaendelserForPerson: () => Promise.resolve([]),
  fetchStoriesForPerson: () => Promise.resolve([]),
  fetchSources: () => Promise.resolve([]),
  fetchLineages: () => Promise.resolve([{ id: 900001, source_id: 1, kode: 'I', navn: 'Eksempellinje' }]),
  fetchMediaBibliotek: () => Promise.resolve([{ id: '900001', titel: 'Eksempelbillede', uploadStatus: 'klar', storagePath: 'x', thumbStoragePath: null }]),
  fetchMediaAnvendelse: () => new Promise(() => undefined),
  fetchNarrativeEditorState: () => Promise.resolve({ kind: 'legacy', tekst: '', privat: false, side: '', narrativer: [] }),
}));

import HistorikSkaerm from '../../app/redaktion/historik/[id]';
import PersonEditor from '../../app/redaktion/person/[id]';
import Dashboard from '../../app/redaktion/(red-tabs)/index';
import RedTabsLayout from '../../app/redaktion/(red-tabs)/_layout';
import SlaegtNarrativ from '../../app/redaktion/entitet/slaegt-narrativ';
import MedieDetalje from '../../app/redaktion/entitet/medie/[id]';
import ObjektMateriale from '../../app/redaktion/entitet/materiale';
import { useStore } from '../../store/useStore';

// Skærmenes hentninger svarer straks: lad dem lande inde i act lige efter tegningen.
const tegn = async (el: ReactElement) => { render(el); await act(async () => {}); };
const sess = (id: string) => ({ user: { id, email: `${id}@example.dk` } }) as never;
const post = { id: '5', resume: 'Skjult ændring', hvem: 'Prøve', hvornaar: '1. januar', reverteret: false, erFortryd: false, renset: false };

beforeEach(() => {
  mockHistorik.mockReset().mockResolvedValue([post]);
  mockEvidens.mockReset().mockReturnValue(new Promise(() => undefined));
  mockKonflikter.mockReset().mockResolvedValue([]);
  useStore.setState({
    session: sess('u1'), rolle: 'redaktion', model: null,
    redaktionModel: buildModel({
      persons: [{ id: '1', name: 'Skjulte Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
      unions: [], parentChild: [],
    }) as never, redaktionStatus: 'ready',
  });
});

test('historik: en renset ændring (#783) har ingen fortryd-knap', async () => {
  mockHistorik.mockResolvedValue([post, { ...post, id: '6', resume: 'Renset ændring', renset: true }]);
  await tegn(<HistorikSkaerm />);
  await screen.findByText('Renset ændring');
  expect(screen.getByText('Kan ikke fortrydes: en tekst er fjernet')).toBeTruthy();
  expect(screen.getAllByText('Fortryd')).toHaveLength(1);
});

test('historik: logout fjerner posterne straks', async () => {
  await tegn(<HistorikSkaerm />);
  expect(await screen.findByText('Skjult ændring')).toBeTruthy();
  await act(async () => { useStore.getState().haandterAuthEvent('SIGNED_OUT', null); });
  expect(screen.queryByText('Skjult ændring')).toBeNull();
  expect(screen.getByText('Log ind for at redigere.')).toBeTruthy();
});

test('historik: en anden bruger får sit eget svar, ikke den forriges', async () => {
  await tegn(<HistorikSkaerm />);
  await screen.findByText('Skjult ændring');
  mockHistorik.mockReturnValue(new Promise(() => undefined));
  await act(async () => { useStore.setState({ session: sess('u2'), rolle: 'medlem' }); });
  expect(screen.queryByText('Skjult ændring')).toBeNull();
  expect(mockHistorik).toHaveBeenCalledTimes(2);
});

test('historik: tokenfornyelse for samme bruger henter intet igen', async () => {
  await tegn(<HistorikSkaerm />);
  await screen.findByText('Skjult ændring');
  await act(async () => { useStore.getState().haandterAuthEvent('TOKEN_REFRESHED', sess('u1')); });
  expect(screen.getByText('Skjult ændring')).toBeTruthy();
  expect(mockHistorik).toHaveBeenCalledTimes(1);
});

test('personredaktøren lukkes ved logout', async () => {
  await tegn(<PersonEditor />);
  expect((await screen.findAllByText(/Skjulte Anna/)).length).toBeGreaterThan(0);
  await act(async () => { useStore.getState().haandterAuthEvent('SIGNED_OUT', null); });
  expect(screen.queryByText(/Skjulte Anna/)).toBeNull();
  expect(screen.getByText('Log ind for at redigere.')).toBeTruthy();
});

test('oversigten viser ikke den forrige brugers konflikter til den næste', async () => {
  mockKonflikter.mockResolvedValue([{ personId: '1', factId: 9, felt: 'prøvefelt' }]);
  await tegn(<Dashboard />);
  expect(await screen.findByText(/prøvefelt/)).toBeTruthy();
  mockKonflikter.mockReturnValue(new Promise(() => undefined));
  await act(async () => { useStore.setState({ session: sess('u2'), rolle: 'medlem' }); });
  expect(screen.queryByText(/prøvefelt/)).toBeNull();
});

test('personredaktøren henter forfra for en anden bruger på samme person', async () => {
  await tegn(<PersonEditor />);
  expect(mockEvidens).toHaveBeenCalledTimes(1);
  await act(async () => { useStore.setState({ session: sess('u2'), rolle: 'medlem' }); });
  expect(mockEvidens).toHaveBeenCalledTimes(2);
});

test('oversigten: den forrige brugers sene svar fylder ikke den nyes kø', async () => {
  let sen!: (k: unknown) => void;
  mockKonflikter.mockReturnValueOnce(new Promise((r) => { sen = r; }));
  await tegn(<Dashboard />);
  await act(async () => { useStore.setState({ session: sess('u2'), rolle: 'medlem' }); });
  await act(async () => { sen([{ personId: '1', factId: 9, felt: 'prøvefelt' }]); });
  expect(mockKonflikter).toHaveBeenCalledTimes(2);
  expect(screen.queryByText(/prøvefelt/)).toBeNull();
});

// Etape 2e (#552): udkast, der bevares efter et gem uden svar, må aldrig følge med til den næste bruger.
const nyBruger = () => act(async () => { useStore.setState({ session: sess('u2'), rolle: 'redaktion' }); });
const logUd = () => act(async () => { useStore.getState().haandterAuthEvent('SIGNED_OUT', null); });

async function udfyldOpretUdenSvar() {
  await tegn(<RedTabsLayout />);
  await act(async () => { mockTilfoej(); });
  fireEvent.press(screen.getByText('Person'));
  fireEvent.changeText(screen.getByPlaceholderText('Navn'), 'Eksempel Udkast');
  fireEvent.press(screen.getByText('Gennemse & opret'));
  await act(async () => { mockArk.onUafklaret!(); mockArk.onClose(); });
  expect(screen.getByDisplayValue('Eksempel Udkast')).toBeTruthy();
}

test.each([['logout', logUd], ['brugerskift', nyBruger]])('opret-arkets udkast kasseres ved %s, og arket lukkes', async (_navn, skift) => {
  await udfyldOpretUdenSvar();
  await skift();
  expect(screen.queryByDisplayValue('Eksempel Udkast')).toBeNull();
  expect(screen.queryByText('Opret ny post')).toBeNull();
  await act(async () => { useStore.setState({ session: sess('u2'), rolle: 'redaktion' }); });
  await act(async () => { mockTilfoej(); });
  expect(screen.getByText('Opret ny post')).toBeTruthy();
  expect(screen.queryByDisplayValue('Eksempel Udkast')).toBeNull();
});

test.each([['logout', logUd], ['brugerskift', nyBruger]])('personskærmens udkast kasseres ved %s', async (_navn, skift) => {
  mockEvidens.mockReturnValue(Promise.resolve({ felter: {} }));
  await tegn(<PersonEditor />);
  await act(async () => {});
  // Ny oplysning
  await act(async () => { fireEvent.press(screen.getAllByText(/^\+ Ny /)[0]); });
  fireEvent.changeText(screen.getByPlaceholderText(/^Ny .*…$/), 'Udkast til oplysning');
  // Biografi
  fireEvent.changeText(screen.getByPlaceholderText('Skriv biografi her…'), 'Udkast til biografi');
  // Historie uden svar, lagt på listen
  await act(async () => { mockNyHistorie({ klausul: 'Udkast til historie', haendelseId: null, sourceId: null,
    dato: { min: null, max: null, qualifier: null, raw: null } }); });
  await act(async () => { fireEvent.press(screen.getByText('Gem historie')); });
  await act(async () => { mockArk.onUafklaret!(); mockArk.onClose(); });
  // Hverv
  await act(async () => { fireEvent.press(screen.getByRole('button', { name: '+ Tilføj hverv' })); });
  const vaelger = () => mockVaelger.mock.calls.at(-1)![0] as { onValg: (v: unknown) => void; onLukket: () => void };
  await act(async () => { vaelger().onValg({ objektType: 'organisation', objektId: '900031', navn: 'Eksempelrådet' }); });
  await act(async () => { vaelger().onLukket(); });
  fireEvent.changeText(screen.getByLabelText('Bogens ordlyd for hvervet'), 'Udkast til hverv');
  mockEvidens.mockReturnValue(new Promise(() => undefined));
  await skift();
  for (const tekst of ['Udkast til oplysning', 'Udkast til biografi', 'Udkast til historie', 'Udkast til hverv']) {
    expect(screen.queryByDisplayValue(tekst)).toBeNull();
  }
  expect(screen.queryByText(/Udkast, der måske ikke er gemt/)).toBeNull();
});

test('slægtsbiografiens udkast kasseres, når brugeren skifter', async () => {
  const router = jest.requireMock('expo-router') as { useLocalSearchParams: () => unknown };
  const foer = router.useLocalSearchParams;
  router.useLocalSearchParams = () => ({ subjektType: 'lineage', subjektId: '900001' });
  try {
    await tegn(<SlaegtNarrativ />);
    fireEvent.changeText(await screen.findByPlaceholderText('Skriv biografi her…'), 'Udkast til slægtsbiografi');
    await nyBruger();
    expect(screen.queryByDisplayValue('Udkast til slægtsbiografi')).toBeNull();
  } finally { router.useLocalSearchParams = foer; }
});

async function medParametre(params: Record<string, string>, krop: () => Promise<void>) {
  const router = jest.requireMock('expo-router') as { useLocalSearchParams: () => unknown; useFocusEffect: jest.Mock };
  const foer = router.useLocalSearchParams;
  router.useLocalSearchParams = () => params;
  router.useFocusEffect.mockImplementation((fn: () => void) => { jest.requireActual('react').useEffect(fn, [fn]); });
  try { await krop(); } finally { router.useLocalSearchParams = foer; router.useFocusEffect.mockReset(); }
}

test('en ventende ændring på filsiden overlever ikke et brugerskift', async () => {
  await medParametre({ id: '900001' }, async () => {
    await tegn(<MedieDetalje />);
    await act(async () => { mockDetalje.onGemMetadata({ titel: 'Ny titel' }); });
    expect(mockArk.change).toMatchObject({ art: 'opdaterMedia' });
    await nyBruger();
    expect(mockArk.change).toBeNull();
  });
});

test('ejersektionens udkast på materialeskærmen overlever ikke et brugerskift', async () => {
  await medParametre({ type: 'gods', id: '900001' }, async () => {
    await tegn(<ObjektMateriale />);
    fireEvent.changeText(screen.getByLabelText('Ejerudkast'), 'Udkast til ejer');
    await nyBruger();
    expect(screen.queryByDisplayValue('Udkast til ejer')).toBeNull();
  });
});
