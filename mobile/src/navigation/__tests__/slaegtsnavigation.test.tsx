import { act, fireEvent, renderRouter, testRouter } from 'expo-router/testing-library';
import { router } from 'expo-router';
import { buildModel } from '@daa/core';
import { resolve } from 'node:path';
import { FlatList, Modal } from 'react-native';
import type { Session } from '@supabase/supabase-js';
import { buildAux } from '../../data/buildAux';
import type { PresensGrundlag } from '../../data/presens';
import { selectDitFokus, useStore } from '../../store/useStore';

const mockBogmaerkeliste = jest.fn<Promise<{ data: { person_id: string }[]; error: null }>, []>();
let mockBrugBogmaerkeliste = false;
jest.mock('../../lib/supabase', () => ({
  get supabase() {
    return mockBrugBogmaerkeliste ? {
      auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) },
      from: (tabel: string) => {
        if (tabel !== 'bookmark') throw new Error(`Uventet tabel i navigationstesten: ${tabel}`);
        return { select: () => ({ order: mockBogmaerkeliste }) };
      },
    } : null;
  },
  supabaseEnabled: false,
}));
jest.mock('../../theme/fonts', () => ({ useAppFonts: () => true }));
jest.mock('react-native-reanimated/mock', () => {
  const React = jest.requireActual('react');
  const { View } = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: { View, createAnimatedComponent: (component: unknown) => component },
    useSharedValue: (value: number) => React.useRef({ value }).current,
    useAnimatedStyle: (read: () => object) => read(),
    withTiming: (value: number) => value,
    withDelay: (_delay: number, value: number) => value,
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

const session: Session = {
  access_token: 'test-token', refresh_token: 'test-refresh', expires_in: 3600, token_type: 'bearer',
  user: {
    id: 'testbruger', email: 'redaktoer@example.test', aud: 'authenticated',
    app_metadata: {}, user_metadata: { full_name: 'Dagmar Eksempelsen' },
    created_at: '2026-01-01T00:00:00Z',
  },
};

beforeEach(() => {
  mockBrugBogmaerkeliste = false;
  mockBogmaerkeliste.mockReset();
  mockHentPraesens.mockReset();
  mockHentPraesens.mockResolvedValue({ ankre: [], levendeById: {} });
  useStore.setState({
    ...useStore.getInitialState(), model, rootId: '101', status: 'ready',
    focusId: '101', load: async () => {}, hydrateAuth: async () => {}, hydrateMe: async () => {},
  }, true);
});

afterEach(() => jest.useRealTimers());

async function vis(initialUrl = '/') {
  const view = renderRouter(resolve(__dirname, '../../app'), { initialUrl });
  await act(async () => {});
  return view;
}

test('viser fem faner i rækkefølge og åbner arket over den aktuelle fane', async () => {
  const view = await vis('/dit-stamtrae');
  const faner = view.getAllByRole('button', { name: /, tab,/ });
  expect(faner.map((fane) => fane.props.accessibilityLabel.split(',')[0])).toEqual([
    'Hjem', 'Slægterne', 'Dit stamtræ', 'Kort', 'Søg',
  ]);

  fireEvent.press(view.getByRole('button', { name: /^Slægterne, tab/ }));

  expect(view.getPathname()).toBe('/dit-stamtrae');
  expect(view.getByRole('button', { name: /^Dit stamtræ, tab/, selected: true })).toBeOnTheScreen();
  expect(view.getByText('Vælg slægt')).toBeOnTheScreen();
});

test('fanetryk fra en underside beholder undersiden bag arket', async () => {
  const view = await vis('/slaegt/reventlow/besiddelser?visning=kort');
  fireEvent.press(view.getByRole('button', { name: /^Slægterne, tab/ }));

  expect(view.getPathnameWithParams()).toBe('/slaegt/reventlow/besiddelser?visning=kort');
  fireEvent.press(view.getByRole('button', { name: 'Luk' }));
  expect(view.getByText('Slægtens kort')).toBeOnTheScreen();
  testRouter.back('/slaegt/reventlow');
});

test('arkets søgning filtrerer og valg af Reventlow aktiverer fanen og lukker arket', async () => {
  const view = await vis();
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

test('tilbage lukker modalarket uden at navigere', async () => {
  const view = await vis();
  fireEvent.press(view.getByRole('button', { name: /^Slægterne, tab/ }));
  const ark = view.UNSAFE_getAllByType(Modal).find((modal) => modal.props.visible);
  expect(ark).toBeDefined();
  fireEvent(ark!, 'requestClose');

  expect(view.queryByText('Vælg slægt')).toBeNull();
  expect(view.getPathname()).toBe('/');
});

test('det direkte link til slægtslisten bruger samme søgning og valg', async () => {
  const view = await vis('/slaegter');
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
  const view = await vis('/slaegt/reventlow');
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
  const view = await vis('/slaegt/reventlow');
  const praesens = await view.findByRole('link', { name: 'Præsens' });
  await act(async () => fireEvent.press(praesens));
  expect(view.getPathname()).toBe('/slaegt/reventlow/praesens');
  expect(view.getByRole('header', { name: 'Præsensliste' })).toBeOnTheScreen();
  expect(mockHentPraesens).toHaveBeenCalledTimes(1);
  fireEvent.press(view.getByRole('button', { name: 'Tilbage' }));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
});

test.each([
  ['/', 'Danmarks Adels Aarbog'],
  ['/slaegt/reventlow', 'Reventlow'],
  ['/dit-stamtrae', 'Dit stamtræ'],
  ['/kort-her', 'Kort'],
  ['/soeg', 'Søg'],
])('viser den fælles topbjælke på %s', async (adresse, titel) => {
  const view = await vis(adresse);
  if (adresse === '/') {
    expect(view.getAllByRole('header', { name: titel })).toHaveLength(1);
    expect(view.getByText('Slægterne, personerne og stederne fra bogen')).toBeOnTheScreen();
    expect(view.queryByText(/slægten reventlow|skift slægt|^(personer|linjer|besiddelser)$/i)).toBeNull();
    fireEvent.scroll(view.UNSAFE_getByType(FlatList), { nativeEvent: { contentOffset: { y: 121 } } });
  }
  if (adresse === '/slaegt/reventlow') {
    // Det store hoved har titlen fra start. Det kompakte hoved kommer efter scroll.
    const hoved = view.getByRole('header', { name: titel }).parent!;
    fireEvent(hoved, 'layout', { nativeEvent: { layout: { height: 150 } } });
    fireEvent.scroll(hoved, { nativeEvent: { contentOffset: { y: 180 } } });
    expect(view.getAllByRole('header', { name: titel })).toHaveLength(2);
  } else if (adresse === '/') {
    expect(view.getAllByRole('header', { name: titel })).toHaveLength(2);
  } else {
    expect(view.getAllByRole('header').map((header) => header.props.children)).toEqual([titel]);
  }
  expect(view.getByRole('link', { name: 'Bogmærker' })).toBeOnTheScreen();
  expect(view.queryByRole('button', { name: 'Tilbage' })).toBeNull();
  fireEvent.press(view.getByRole('button', { name: 'Åbn menu' }));
  expect(view.getByText('MIN SIDE')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Luk menu' }));
  expect(view.queryByText('MIN SIDE')).toBeNull();
  expect(view.getPathname()).toBe(adresse);
});

test.each([false, true])('Hjem viser Dagens blad én gang og åbner personen (sen biografi: %s)', async (senBio) => {
  const bio = 'Alma samlede beretninger fra oplandet og førte dem ind i sin dagbog. Hun lærte naboernes børn at skrive og lod dem låne sine bøger. En del af samlingen blev senere overdraget til byens bibliotek.';
  const person = { id: '101', name: 'Alma Prøvesen', born: 1720, died: 1790, years: 'ca. 1720–1790',
    title: 'Bogsamler', bio, privat: false };
  const dagensModel = buildModel({ persons: [person], unions: [], parentChild: [] });
  const modelUdenBio = buildModel({
    persons: [{ ...person, bio: '' }],
    unions: [], parentChild: [],
  });
  useStore.setState({
    model: senBio ? modelUdenBio : dagensModel, biosStatus: senBio ? 'delvis' : 'komplet',
    aux: buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] }),
  });
  const view = await vis();
  if (senBio) {
    expect(await view.findByText(/personer i registeret uden eget blad/)).toBeOnTheScreen();
    expect(view.queryByText('DAGENS BLAD')).toBeNull();
    act(() => useStore.setState({ model: dagensModel, biosStatus: 'komplet' }));
  }
  const blad = await view.findByRole('link', { name: /Alma Prøvesen/ });

  expect(view.getByText('DAGENS BLAD')).toBeOnTheScreen();
  expect(view.getAllByText(/^(DAGENS BLAD|DINE SLÆGTER)$/).map((label) => label.props.children)).toEqual([
    'DAGENS BLAD', 'DINE SLÆGTER',
  ]);
  expect(view.getByText('AP')).toBeOnTheScreen();
  expect(view.getAllByText('Alma Prøvesen')).toHaveLength(1);
  expect(view.getByText('ca. 1720–1790')).toBeOnTheScreen();
  expect(view.getByText(bio).props.numberOfLines).toBe(1);
  expect(view.UNSAFE_getByType(FlatList).props.data).toEqual([]);
  await act(async () => fireEvent.press(blad));
  expect(view.getPathname()).toBe('/person/101');
});

test('Hjem udelader Dagens blad uden en kandidat og åbner den tilgængelige slægt', async () => {
  const view = await vis();
  expect(view.queryByText('DAGENS BLAD')).toBeNull();
  expect(view.getByText('DINE SLÆGTER')).toBeOnTheScreen();
  expect(view.getByText('R')).toBeOnTheScreen();
  expect(view.queryByText(/Ahlefeldt-Laurvig|Bardenfleth|Scheel/)).toBeNull();
  await act(async () => fireEvent.press(view.getByRole('link', { name: 'Reventlow' })));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
});

test.each(['Alle slægter ›', 'Fastgør en slægt'])('Hjems »%s« åbner Slægterne-arket', async (navn) => {
  const view = await vis();
  fireEvent.press(view.getByRole('button', { name: navn }));
  expect(view.getByText('Vælg slægt')).toBeOnTheScreen();
  expect(view.getPathname()).toBe('/');
});

test('menuen viser login og relevante genveje uden session', async () => {
  const view = await vis('/kort-her');
  fireEvent.press(view.getByRole('button', { name: 'Åbn menu' }));
  expect(view.getByRole('link', { name: 'Log ind' })).toBeOnTheScreen();
  expect(view.getByRole('link', { name: 'Bogmærker, 0 gemt' })).toBeOnTheScreen();
  expect(view.getByText('Vælg hvem du er i Aarbogen')).toBeOnTheScreen();
  expect(view.queryByRole('button', { name: 'Log ud' })).toBeNull();
  expect(view.queryByRole('link', { name: 'Redaktionen' })).toBeNull();
  expect(view.queryByText(/Autoriseret|Slægtens kort|Skift slægt|Præsensliste/)).toBeNull();
  fireEvent.press(view.getByRole('link', { name: 'Log ind' }));
  expect(view.getPathname()).toBe('/min-side');
  expect(view.queryByText('MIN SIDE')).toBeNull();
});

test('menuen viser e-mail og Medlem, og Det er mig bruger den kanoniske person', async () => {
  useStore.setState({
    session: { ...session, user: { ...session.user, user_metadata: {} } },
    meId: '203', canonicalIdById: { '203': '202' },
  });
  const view = await vis('/soeg');
  await act(async () => fireEvent.press(view.getByRole('button', { name: 'Åbn menu' })));
  expect(view.getByText('redaktoer@example.test')).toBeOnTheScreen();
  expect(view.getByText('Medlem')).toBeOnTheScreen();
  expect(view.getByText('Din forfar i Aarbogen: Bertel Eksempelsen')).toBeOnTheScreen();
  expect(view.queryByRole('link', { name: 'Redaktionen' })).toBeNull();
  fireEvent.press(view.getByRole('link', { name: 'Det er mig' }));
  expect(view.getPathname()).toBe('/min-side');
});

test('redaktørens navn, initialer og adgang vises i menuen', async () => {
  useStore.setState({ session, rolle: 'redaktion', redaktionStatus: 'ready' });
  const view = await vis('/kort-her');
  await act(async () => fireEvent.press(view.getByRole('button', { name: 'Åbn menu' })));
  expect(view.getByText('DE')).toBeOnTheScreen();
  expect(view.getByText('Dagmar Eksempelsen')).toBeOnTheScreen();
  expect(view.getByText('Redaktør')).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Log ud' })).toBeOnTheScreen();
  expect(view.getByText(/^version \d+\.\d+/)).toBeOnTheScreen();
  await act(async () => fireEvent.press(view.getByRole('link', { name: 'Redaktionen' })));
  expect(view.getPathname()).toBe('/redaktion');
});

test('Log ud bruger den eksisterende logudhandling og lukker menuen', async () => {
  const doSignOut = jest.fn(async () => { useStore.setState({ session: null }); });
  useStore.setState({ session, doSignOut });
  const view = await vis('/kort-her');
  await act(async () => fireEvent.press(view.getByRole('button', { name: 'Åbn menu' })));
  await act(async () => fireEvent.press(view.getByRole('button', { name: 'Log ud' })));
  expect(doSignOut).toHaveBeenCalledTimes(1);
  expect(view.queryByText('MIN SIDE')).toBeNull();
});

test('menuen, fanens tæller og bogmærkesiden genbruger den samme liste', async () => {
  mockBrugBogmaerkeliste = true;
  mockBogmaerkeliste.mockResolvedValue({ data: [{ person_id: '202' }], error: null });
  useStore.setState({ session });
  const view = await vis('/kort-her');

  await view.findByText('1');
  expect(view.getByRole('link', { name: 'Bogmærker' }).props.accessibilityHint).toBe('1 gemt');
  fireEvent.press(view.getByRole('button', { name: 'Åbn menu' }));
  const genvej = view.getByRole('link', { name: 'Bogmærker, 1 gemt' });
  await act(async () => fireEvent.press(genvej));
  expect(view.getPathname()).toBe('/min-side/bogmaerker');
  expect(view.getByText('Bertel Eksempelsen')).toBeOnTheScreen();
  expect(mockBogmaerkeliste).toHaveBeenCalledTimes(1);
});

test.each([
  ['/dit-stamtrae', 'Er vi i familie? ›', '/slaegtskab'],
  ['/kort-her', 'Bogmærker', '/min-side/bogmaerker'],
  ['/slaegt/reventlow', 'Stamtræ', '/slaegt/reventlow/stamtrae'],
])('tilbage-pilen går til %s efter tryk på %s', async (start, link, maal) => {
  const view = await vis(start);
  await act(async () => fireEvent.press(view.getByRole('link', { name: link })));
  expect(view.getPathname()).toBe(maal);
  fireEvent.press(view.getByRole('button', { name: 'Tilbage' }));
  expect(view.getPathname()).toBe(start);
});

test.each(['/slaegt/proeveslaegt', '/slaegt/proeveslaegt/stamtrae?fokus=202'])('ukendt slægt i %s kan åbne arket', async (adresse) => {
  const view = await vis(adresse);
  expect(view.getByText('Slægten findes ikke i appen endnu')).toBeOnTheScreen();
  expect(view.queryByRole('link', { name: 'Stamtræ' })).toBeNull();
  fireEvent.press(view.getByRole('button', { name: 'Vælg en slægt' }));
  expect(view.getByText('Vælg slægt')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Reventlow' }));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
});

test('et dybt link sætter kun fokus i slægtens træ og bevarer det ved faneskift', async () => {
  const view = await vis('/slaegt/reventlow/stamtrae?fokus=202');
  expect(useStore.getState()).toMatchObject({ aktivtTrae: 'slaegt', focusId: '202' });
  expect(selectDitFokus(useStore.getState())).toBe('101');

  fireEvent.press(view.getByRole('button', { name: /^Dit stamtræ, tab/ }));
  expect(view.getPathname()).toBe('/dit-stamtrae');
  expect(useStore.getState()).toMatchObject({ aktivtTrae: 'dit', focusId: '101', traeer: { slaegt: { focusId: '202' } } });
});

test('et stamtræslink åbnet under indlæsning anvender fokus efter modellen er klar', async () => {
  useStore.setState({ status: 'loading', model: null });
  const view = await vis('/slaegt/reventlow/stamtrae?fokus=202');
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
])('%s omdirigerer til %s', async (gammel, ny) => {
  const view = await vis(gammel);
  expect(view.getPathnameWithParams()).toBe(ny);
});

test('gamle slægtskabslinks beholder valg og tilbage går ikke gennem omdirigeringen', async () => {
  const view = await vis();
  await act(async () => router.push('/relate?a=101&b=202'));
  expect(view.getPathnameWithParams()).toBe('/slaegtskab?a=101&b=202');
  expect(useStore.getState()).toMatchObject({ relA: '101', relB: '202' });
  testRouter.back('/');
});

test('q fra adressen udfylder søgefeltet', async () => {
  const view = await vis('/soeg?q=Bertel');
  expect(view.getByDisplayValue('Bertel')).toBeOnTheScreen();
});
