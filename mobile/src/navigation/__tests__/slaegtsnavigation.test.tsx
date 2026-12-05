import { act, fireEvent, renderRouter, testRouter } from 'expo-router/testing-library';
import { router } from 'expo-router';
import { buildModel } from '@daa/core';
import { resolve } from 'node:path';
import { Modal } from 'react-native';
import type { Session } from '@supabase/supabase-js';
import type { PresensGrundlag } from '../../data/presens';
import { selectDitFokus, useStore } from '../../store/useStore';

jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
jest.mock('../../theme/fonts', () => ({ useAppFonts: () => true }));
jest.mock('../../app/(tabs)/index', () => {
  const { Text } = jest.requireActual('react-native');
  return { __esModule: true, default: () => <Text>Forsidens indhold</Text> };
});
jest.mock('react-native-reanimated/mock', () => {
  const React = jest.requireActual('react');
  const { View } = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: { View, createAnimatedComponent: (component: unknown) => component },
    useSharedValue: (value: number) => React.useRef({ value }).current,
    useAnimatedStyle: (read: () => object) => read(),
    withTiming: (value: number) => value,
  };
});
jest.mock('react-native-webview', () => ({ WebView: () => null }));
jest.mock('../../lib/media', () => ({
  ...jest.requireActual('../../lib/media'),
  useObjektMedia: () => ({ items: [], lightboxItems: [] }),
}));
jest.mock('@expo/vector-icons', () => ({ Ionicons: Object.assign(() => null, { glyphMap: {} }) }));

const mockHentPraesens = jest.fn<Promise<PresensGrundlag>, []>();
jest.mock('../../data/presens', () => ({
  ...jest.requireActual('../../data/presens'),
  fetchPresensGrundlag: () => mockHentPraesens(),
}));

const model = buildModel({
  persons: ['101', '202'].map((id, i) => ({
    id, name: i === 0 ? 'Alma Prøvesen' : 'Bertel Eksempelsen',
    born: null, died: null, years: '', title: '', bio: '', privat: false,
  })),
  unions: [],
  parentChild: [],
});

beforeEach(() => {
  mockHentPraesens.mockReset();
  mockHentPraesens.mockResolvedValue({ ankre: [], levendeById: {} });
  useStore.setState({
    ...useStore.getInitialState(), model, rootId: '101', status: 'ready',
    focusId: '101', load: async () => {}, hydrateAuth: async () => {}, hydrateMe: async () => {},
  }, true);
});

afterEach(() => jest.useRealTimers());

function vis(initialUrl = '/') {
  return renderRouter(resolve(__dirname, '../../app'), { initialUrl });
}

test('viser fem faner i rækkefølge og åbner arket over den aktuelle fane', () => {
  const view = vis('/dit-stamtrae');
  const faner = view.getAllByRole('button', { name: /, tab,/ });
  expect(faner.map((fane) => fane.props.accessibilityLabel.split(',')[0])).toEqual([
    'Hjem', 'Slægterne', 'Dit stamtræ', 'Kort', 'Søg',
  ]);

  fireEvent.press(view.getByRole('button', { name: /^Slægterne, tab/ }));

  expect(view.getPathname()).toBe('/dit-stamtrae');
  expect(view.getByRole('button', { name: /^Dit stamtræ, tab/, selected: true })).toBeOnTheScreen();
  expect(view.getByText('Vælg slægt')).toBeOnTheScreen();
});

test('fanetryk fra en underside beholder undersiden bag arket', () => {
  const view = vis('/slaegt/reventlow/besiddelser?visning=kort');
  fireEvent.press(view.getByRole('button', { name: /^Slægterne, tab/ }));

  expect(view.getPathnameWithParams()).toBe('/slaegt/reventlow/besiddelser?visning=kort');
  fireEvent.press(view.getByRole('button', { name: 'Luk' }));
  expect(view.getByText('Slægtens kort')).toBeOnTheScreen();
  testRouter.back('/slaegt/reventlow');
});

test('arkets søgning filtrerer og valg af Reventlow aktiverer fanen og lukker arket', () => {
  const view = vis();
  fireEvent.press(view.getByRole('button', { name: /^Slægterne, tab/ }));
  expect(view.getByRole('button', { name: 'Scheel', disabled: true })).toBeOnTheScreen();
  fireEvent.changeText(view.getByPlaceholderText('Find en slægt'), 'REVENT');
  expect(view.queryByText('Scheel')).toBeNull();

  fireEvent.press(view.getByRole('button', { name: 'Reventlow' }));

  expect(view.getPathname()).toBe('/slaegt/reventlow');
  expect(view.getByRole('button', { name: /^Slægterne, tab/, selected: true })).toBeOnTheScreen();
  expect(view.queryByText('Vælg slægt')).toBeNull();
  fireEvent.press(view.getByRole('button', { name: 'Skift slægt ▾' }));
  expect(view.getByText('Scheel')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Luk slægtsvælger' }));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
  expect(view.queryByText('Vælg slægt')).toBeNull();
});

test('tilbage lukker modalarket uden at navigere', () => {
  const view = vis();
  fireEvent.press(view.getByRole('button', { name: /^Slægterne, tab/ }));
  fireEvent(view.UNSAFE_getByType(Modal), 'requestClose');

  expect(view.queryByText('Vælg slægt')).toBeNull();
  expect(view.getPathname()).toBe('/');
});

test('det direkte link til slægtslisten bruger samme søgning og valg', () => {
  const view = vis('/slaegter');
  expect(view.getByRole('header', { name: 'Slægterne' })).toBeOnTheScreen();
  fireEvent.changeText(view.getByPlaceholderText('Find en slægt'), 'ingen sådan slægt');
  expect(view.getByText('Ingen slægter fundet.')).toBeOnTheScreen();
  fireEvent.changeText(view.getByPlaceholderText('Find en slægt'), 'reventlow');
  fireEvent.press(view.getByRole('button', { name: 'Reventlow' }));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
});

test.each([
  ['Stamtræ', '/slaegt/reventlow/stamtrae'],
  ['Slægtens kort', '/slaegt/reventlow/besiddelser?visning=kort'],
  ['Besiddelser', '/slaegt/reventlow/besiddelser'],
  ['Våben', '/slaegt/reventlow/vaaben'],
  ['Om slægten', '/slaegt/reventlow/om'],
  ['Bogmærker', '/min-side/bogmaerker'],
])('%s åbner %s', async (titel, adresse) => {
  const view = vis('/slaegt/reventlow');
  expect(view.getByText('2 personer · 0 linjer')).toBeOnTheScreen();
  expect(view.queryByRole('link', { name: 'Præsens' })).toBeNull();

  await act(async () => fireEvent.press(view.getByRole('link', { name: titel })));
  expect(view.getPathnameWithParams()).toBe(adresse);
  if (titel !== 'Bogmærker') {
    expect(view.getByRole('button', { name: /^Slægterne, tab/, selected: true })).toBeOnTheScreen();
  }
});

test('Præsens vises med registrets nulevende og åbner samme præsensliste', async () => {
  useStore.setState({ rolle: 'redaktion', session: { user: { id: 'testredaktoer' } } as Session });
  mockHentPraesens.mockResolvedValue({
    ankre: [{ personId: '202', linje: 'II', gren: 1, raaVaerdi: 'II linje, 1. gren' }],
    levendeById: { '202': true },
  });
  const view = vis('/slaegt/reventlow');
  const praesens = await view.findByRole('link', { name: 'Præsens' });
  await act(async () => fireEvent.press(praesens));
  expect(view.getPathname()).toBe('/slaegt/reventlow/praesens');
  expect(view.getByText('Præsensliste')).toBeOnTheScreen();
  expect(mockHentPraesens).toHaveBeenCalledTimes(1);
});

test.each(['/slaegt/proeveslaegt', '/slaegt/proeveslaegt/stamtrae?fokus=202'])('ukendt slægt i %s kan åbne arket', (adresse) => {
  const view = vis(adresse);
  expect(view.getByText('Slægten findes ikke i appen endnu')).toBeOnTheScreen();
  expect(view.queryByRole('link', { name: 'Stamtræ' })).toBeNull();
  fireEvent.press(view.getByRole('button', { name: 'Vælg en slægt' }));
  expect(view.getByText('Vælg slægt')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Reventlow' }));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
});

test('et dybt link sætter kun fokus i slægtens træ og bevarer det ved faneskift', () => {
  const view = vis('/slaegt/reventlow/stamtrae?fokus=202');
  expect(useStore.getState()).toMatchObject({ aktivtTrae: 'slaegt', focusId: '202' });
  expect(selectDitFokus(useStore.getState())).toBe('101');

  fireEvent.press(view.getByRole('button', { name: /^Dit stamtræ, tab/ }));
  expect(view.getPathname()).toBe('/dit-stamtrae');
  expect(useStore.getState()).toMatchObject({ aktivtTrae: 'dit', focusId: '101', traeer: { slaegt: { focusId: '202' } } });
});

test('et stamtræslink åbnet under indlæsning anvender fokus efter modellen er klar', () => {
  useStore.setState({ status: 'loading', model: null });
  const view = vis('/slaegt/reventlow/stamtrae?fokus=202');
  expect(view.getByText('Henter slægtsdata…')).toBeOnTheScreen();

  act(() => useStore.setState({ status: 'ready', model, loadEpoch: 1, aktivtTrae: 'dit', focusId: '101' }));

  expect(view.getAllByText('Bertel Eksempelsen')[0]).toBeOnTheScreen();
  expect(selectDitFokus(useStore.getState())).toBe('101');
});

test.each([
  ['/about', '/slaegt/reventlow'],
  ['/estates', '/slaegt/reventlow/besiddelser'],
  ['/kort', '/slaegt/reventlow/besiddelser?visning=kort'],
  ['/arms', '/slaegt/reventlow/vaaben'],
  ['/praesens', '/slaegt/reventlow/praesens'],
  ['/tree', '/dit-stamtrae'],
  ['/search?q=Alma', '/soeg?q=Alma'],
  ['/relate?a=101&b=202', '/slaegtskab?a=101&b=202'],
  ['/konto', '/min-side'],
  ['/bogmaerker', '/min-side/bogmaerker'],
  ['/estate/888', '/besiddelse/888'],
])('%s omdirigerer til %s', (gammel, ny) => {
  const view = vis(gammel);
  expect(view.getPathnameWithParams()).toBe(ny);
});

test('gamle slægtskabslinks beholder valg og tilbage går ikke gennem omdirigeringen', async () => {
  const view = vis();
  await act(async () => router.push('/relate?a=101&b=202'));
  expect(view.getPathnameWithParams()).toBe('/slaegtskab?a=101&b=202');
  expect(useStore.getState()).toMatchObject({ relA: '101', relB: '202' });
  testRouter.back('/');
});

test('q fra adressen udfylder søgefeltet', () => {
  const view = vis('/soeg?q=Bertel');
  expect(view.getByDisplayValue('Bertel')).toBeOnTheScreen();
});
