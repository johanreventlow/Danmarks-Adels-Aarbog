import { act, fireEvent, renderRouter, testRouter } from 'expo-router/testing-library';
import { router } from 'expo-router';
import { within } from '@testing-library/react-native';
import {
  buildGenCoords, buildLineage, buildModel, medMedlemmerUdenLinje, slaegtsnavnePrSlaegt, type RawLineageContext, byggLinjeRaekker, byggUdgaveModel, GRADE_FORAELDER_UKENDT,
  lineageContextKey, type Db, type LineageSchemeRows, type RawExtId, type RawSource,
} from '@daa/core';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { resolve } from 'node:path';
import { AccessibilityInfo, ActivityIndicator, FlatList, Modal, ScrollView, StyleSheet, type ViewStyle } from 'react-native';
import { Line } from 'react-native-svg';
import { Colors } from '../../theme/tokens';
import type { Session } from '@supabase/supabase-js';
import { buildAux } from '../../data/buildAux';
import { slaegtslag } from '../../data/slaegter';
import type { RawMedia } from '../../data/types';
import type { PresensGrundlag } from '../../data/presens';
import { selectDitFokus, useStore } from '../../store/useStore';
import { vejTilMig } from '../../data/vejviser';
import { CARD_H, ETIKET_OVER_KORT, fokusMidte, lodretLuft } from '../../components/generationerGeometri';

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
  supabaseEnabled: true,
}));
jest.mock('../../theme/fonts', () => ({ useAppFonts: () => true }));
jest.mock('react-native-reanimated/mock', () => {
  const React = jest.requireActual('react');
  const { View } = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: { View, createAnimatedComponent: (component: unknown) => component },
    useSharedValue: (value: number) => React.useRef({
      value,
      get() { return this.value; },
      set(next: number) { this.value = next; },
    }).current,
    useAnimatedStyle: (read: () => object) => read(),
    // Glidningen er straks færdig (som ved »Reducer bevægelse«), så skifterens slut-callback melder skiftet.
    withTiming: (value: number, _config?: unknown, slut?: (faerdig: boolean) => void) => { slut?.(true); return value; },
    withSpring: (value: number) => value,
    withDelay: (_delay: number, value: number) => value,
    // Overgangen Familie ↔ Slægt (#714): keyframes gemmes, så testen kan se, hvilken overgang et lag har.
    Keyframe: class {
      frames: unknown;
      constructor(rammer: unknown) { this.frames = rammer; }
      duration() { return this; }
      reduceMotion() { return this; }
    },
    LayoutAnimationConfig: ({ children }: { children: React.ReactNode }) => children,
    ReduceMotion: { System: 'system' },
  };
});
jest.mock('react-native-worklets', () => ({
  scheduleOnRN: (fn: (arg: unknown) => void, arg: unknown) => fn(arg),
  runOnUISync: (fn: (...args: unknown[]) => unknown, ...args: unknown[]) => fn(...args),
}));
jest.mock('react-native-gesture-handler', () => ({
  ...jest.requireActual('react-native-gesture-handler'),
  GestureDetector: ({ children }: { children: React.ReactNode }) => children,
}));
jest.mock('../../hooks/useMinPlacering', () => ({
  useMinPlacering: () => ({ placering: { tilstand: 'ukendt' }, harTilladelse: false, find: jest.fn() }),
}));
jest.mock('react-native-webview', () => ({ WebView: () => null }));
jest.mock('../../lib/media', () => ({
  ...jest.requireActual('../../lib/media'),
  useObjektMedia: (medier: RawMedia[]) => ({
    items: medier.filter((m) => m.storage_path).map((media) => ({
      media, uri: `https://img.invalid/${media.storage_path}`, thumbUri: `https://img.invalid/${media.storage_path}`,
    })),
    lightboxItems: [],
  }),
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

beforeEach(async () => {
  await AsyncStorage.clear();
  mockBrugBogmaerkeliste = false;
  mockBogmaerkeliste.mockReset();
  mockHentPraesens.mockReset();
  mockHentPraesens.mockResolvedValue({ ankre: [], levendeById: {} });
  useStore.setState({
    ...useStore.getInitialState(), model, rootId: '101', status: 'ready', source: 'live',
    focusId: '101', load: async () => {}, hydrateAuth: async () => {}, hydrateMe: async () => {},
  }, true);
});

afterEach(() => jest.useRealTimers());

async function vis(initialUrl = '/') {
  const view = await renderRouter(resolve(__dirname, '../../app'), { initialUrl });
  await act(async () => {});
  return view;
}

// Første test i filen betaler den kolde indlæsning af hele rutetræet (renderRouter på app/); på CI's delte runner
// kan det alene overskride jests standardgrænse på 5 s, selvom testen lokalt tager under 1 s.
test('viser fem faner i rækkefølge og åbner arket over den aktuelle fane', async () => {
  const view = await vis('/dit-stamtrae');
  const faner = view.getAllByRole('button', { name: /, tab,/ });
  expect(faner.map((fane) => fane.props.accessibilityLabel.split(',')[0])).toEqual([
    'Hjem', 'Slægter', 'Stamtræ', 'Kort', 'Søg',
  ]);

  fireEvent.press(view.getByRole('button', { name: /^Slægter, tab/ }));

  expect(view.getPathname()).toBe('/dit-stamtrae');
  expect(view.getByRole('button', { name: /^Stamtræ, tab/, selected: true })).toBeOnTheScreen();
  expect(view.getByText('Vælg slægt')).toBeOnTheScreen();
}, 30_000);

test('fanetryk fra en underside beholder undersiden bag arket', async () => {
  useStore.setState({ geoLoaded: true });
  const view = await vis('/slaegt/reventlow/besiddelser?visning=kort');
  fireEvent.press(view.getByRole('button', { name: /^Slægter, tab/ }));

  expect(view.getPathnameWithParams()).toBe('/slaegt/reventlow/besiddelser?visning=kort');
  fireEvent.press(view.getByRole('button', { name: 'Luk' }));
  expect(view.getByText('Steder i udsnittet')).toBeOnTheScreen();
  await testRouter.back('/slaegt/reventlow');
});

test('arkets søgning filtrerer og valg af Reventlow aktiverer fanen og lukker arket', async () => {
  const view = await vis();
  fireEvent.press(view.getByRole('button', { name: /^Slægter, tab/ }));
  // Kun slægter, der er i appen, står i arket; ingen pladsholdere for kommende udtræk.
  expect(view.queryByText('Tilføjes i kommende udtræk')).toBeNull();
  fireEvent.changeText(view.getByPlaceholderText('Find en slægt'), 'xyz');
  expect(view.getByText('Ingen slægter fundet.')).toBeOnTheScreen();
  fireEvent.changeText(view.getByPlaceholderText('Find en slægt'), 'REVENT');
  expect(view.queryByText('Ingen slægter fundet.')).toBeNull();

  fireEvent.press(view.getByRole('button', { name: 'Reventlow' }));

  expect(view.getPathname()).toBe('/slaegt/reventlow');
  expect(view.getByRole('button', { name: /^Slægter, tab/, selected: true })).toBeOnTheScreen();
  expect(view.queryByText('Vælg slægt')).toBeNull();
  fireEvent.press(view.getByRole('button', { name: 'Skift slægt ▾' }));
  expect(view.getByText('Vælg slægt')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Luk slægtsvælger' }));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
  expect(view.queryByText('Vælg slægt')).toBeNull();
});

test('tilbage lukker modalarket uden at navigere', async () => {
  const view = await vis();
  fireEvent.press(view.getByRole('button', { name: /^Slægter, tab/ }));
  const ark = view.UNSAFE_getAllByType(Modal).find((modal) => modal.props.visible);
  expect(ark).toBeDefined();
  fireEvent(ark!, 'requestClose');

  expect(view.queryByText('Vælg slægt')).toBeNull();
  expect(view.getPathname()).toBe('/');
});

test('det direkte link til slægtslisten bruger samme søgning og valg', async () => {
  const view = await vis('/slaegter');
  expect(view.getByRole('header', { name: 'Slægter' })).toBeOnTheScreen();
  fireEvent.changeText(view.getByPlaceholderText('Find en slægt'), 'ingen sådan slægt');
  expect(view.getByText('Ingen slægter fundet.')).toBeOnTheScreen();
  fireEvent.changeText(view.getByPlaceholderText('Find en slægt'), 'reventlow');
  fireEvent.press(view.getByRole('button', { name: 'Reventlow' }));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
});

test.each([
  ['Aarbogen', '/slaegt/reventlow/stamtrae'],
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
    expect(view.getByRole('button', { name: /^Slægter, tab/, selected: true })).toBeOnTheScreen();
  }
  if (titel === 'Slægtens kort') {
    fireEvent.press(view.getByRole('button', { name: 'Tilbage' }));
    expect(view.getPathname()).toBe('/slaegt/reventlow');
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
  ['/dit-stamtrae', 'Stamtræ'],
  ['/kort-her', 'Kort'],
  ['/soeg', 'Søg'],
])('viser fanens navigation på %s', async (adresse, titel) => {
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
  } else if (adresse === '/kort-her') {
    expect(view.getByRole('button', { name: 'Min placering' })).toBeOnTheScreen();
  } else if (adresse === '/dit-stamtrae') {
    expect(view.getAllByRole('header', { name: titel })).toHaveLength(1);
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

test('Hjem viser ikke Dagens blad, heller ikke når der er en kandidat (projektejeren 6/12)', async () => {
  const bio = 'Alma samlede beretninger fra oplandet og førte dem ind i sin dagbog. Hun lærte naboernes børn at skrive og lod dem låne sine bøger. En del af samlingen blev senere overdraget til byens bibliotek.';
  const person = { id: '101', name: 'Alma Prøvesen', born: 1720, died: 1790, years: 'ca. 1720–1790',
    title: 'Bogsamler', bio, privat: false };
  useStore.setState({
    model: buildModel({ persons: [person], unions: [], parentChild: [] }), biosStatus: 'komplet',
    aux: buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] }),
  });
  const view = await vis();
  // Strømmen er færdigbygget, når slutmarkeringen står.
  expect(await view.findByText('Du har set dagens blade')).toBeOnTheScreen();
  expect(view.queryByText('DAGENS BLAD')).toBeNull();
  const kinds = (view.UNSAFE_getByType(FlatList).props.data as { kind: string }[]).map((card) => card.kind);
  expect(kinds).not.toContain('dagensperson');
  expect(view.getByText('DINE SLÆGTER')).toBeOnTheScreen();
});

test('Hjem viser Dine slægter og åbner den tilgængelige slægt', async () => {
  const view = await vis();
  expect(view.queryByText('DAGENS BLAD')).toBeNull();
  expect(view.getByText('DINE SLÆGTER')).toBeOnTheScreen();
  expect(view.getByText('R')).toBeOnTheScreen();
  expect(view.queryByText(/Ahlefeldt-Laurvig|Bardenfleth|Scheel/)).toBeNull();
  await act(async () => fireEvent.press(view.getByRole('link', { name: 'Reventlow' })));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
});

function vaabenAux(medKobling: boolean) {
  return buildAux({
    sources: [], relations: [], estates: [], orgs: [],
    arms: [{ id: 3, blasonering: 'Tre sølvstjerner', note: '' }],
    slaegter: [{ id: 9, slug: 'reventlow', navn: 'Reventlow', status: 'active' }],
    vaabenRelationer: medKobling ? [{ subjekt_type: 'slaegt', subjekt_id: 9, objekt_type: 'coat_of_arms', objekt_id: 3, rolle: 'vaaben' }] : [],
    media: [{ id: 31, storage_path: 'farve.png' }, { id: 32, storage_path: 'maerke.png' }],
    mediaRelations: [
      { subjekt_type: 'media', subjekt_id: 32, objekt_type: 'coat_of_arms', objekt_id: 3, rolle: 'afbildet', periode_raw: null, kvalifikator: { maerke: true } },
      { subjekt_type: 'media', subjekt_id: 31, objekt_type: 'coat_of_arms', objekt_id: 3, rolle: 'afbildet', periode_raw: null },
    ],
  });
}

test('slægtssidens hoved viser det koblede våbens farve', async () => {
  useStore.setState({ aux: vaabenAux(true) });
  const view = await vis('/slaegt/reventlow');
  expect(view.getByLabelText('Reventlows våben').props.source).toEqual([{ uri: 'https://img.invalid/farve.png' }]);
  expect(view.queryByText('R')).toBeNull();
});

test.each(['/slaegt/reventlow', '/dit-stamtrae', '/slaegt/reventlow/stamtrae'])(
  '%s viser beskeden om ufuldstændige data én gang (#444)', async (adresse) => {
    useStore.setState({ ufuldstaendig: true });
    const view = await vis(adresse);
    expect(view.getAllByText(/^Nogle oplysninger kunne ikke hentes/)).toHaveLength(1);
  });

test('slægtssiden viser monogrammet, når der findes våben uden en slægtskobling', async () => {
  useStore.setState({ aux: vaabenAux(false) });
  const view = await vis('/slaegt/reventlow');
  expect(view.queryByLabelText('Reventlows våben')).toBeNull();
  expect(view.getByText('R')).toBeOnTheScreen();
});

test('Hjem viser højst seks slægter med de fulgte først, og »Følg« står på slægtens side', async () => {
  const navne = ['Ask', 'Birk', 'Bøg', 'Eg', 'El', 'Gran', 'Pil'];
  useStore.setState({ slaegter: [...useStore.getState().slaegter, ...navne.map((navn, i) => ({ id: `${90 + i}`, slug: navn.toLowerCase(), navn }))] });
  const view = await vis('/slaegt/pil');
  await act(async () => fireEvent.press(view.getByRole('button', { name: 'Følg' })));
  expect(view.getByRole('button', { name: 'Følger ✓', selected: true })).toBeOnTheScreen();
  await act(async () => router.navigate('/'));
  const kort = ['Reventlow', ...navne].filter((navn) => view.queryByRole('link', { name: navn }));
  expect(kort).toHaveLength(6);
  expect(kort).toContain('Pil');
  expect(kort).not.toContain('Gran');
});

test('Hjem har »Er vi i familie?« øverst', async () => {
  const view = await vis();
  await act(async () => fireEvent.press(view.getByRole('link', { name: 'Er vi i familie? ›' })));
  expect(view.getPathname()).toBe('/slaegtskab');
});

test('Hjems »Alle slægter ›« åbner Slægterne-arket', async () => {
  const view = await vis();
  fireEvent.press(view.getByRole('button', { name: 'Alle slægter ›' }));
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
  expect(view.getByText('Det er dig: Bertel Eksempelsen')).toBeOnTheScreen();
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
  ['/kort-her', 'Bogmærker', '/min-side/bogmaerker'],
  ['/slaegt/reventlow', 'Aarbogen', '/slaegt/reventlow/stamtrae'],
])('tilbage-pilen går til %s efter tryk på %s', async (start, link, maal) => {
  const view = await vis(start);
  await act(async () => fireEvent.press(view.getByRole('link', { name: link })));
  expect(view.getPathname()).toBe(maal);
  fireEvent.press(view.getByRole('button', { name: 'Tilbage' }));
  expect(view.getPathname()).toBe(start);
});

test.each(['/slaegt/proeveslaegt', '/slaegt/proeveslaegt/stamtrae?fokus=202'])('ukendt slægt i %s kan åbne arket', async (adresse) => {
  const view = await vis(adresse);
  expect(view.getByText('Slægten findes ikke her')).toBeOnTheScreen();
  expect(view.queryByRole('link', { name: 'Aarbogen' })).toBeNull();
  fireEvent.press(view.getByRole('button', { name: 'Vælg en slægt' }));
  expect(view.getByText('Vælg slægt')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Reventlow' }));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
});

test('et dybt link sætter kun fokus i slægtens træ og bevarer det ved faneskift', async () => {
  const view = await vis('/slaegt/reventlow/stamtrae?fokus=202');
  expect(useStore.getState()).toMatchObject({ aktivtTrae: 'slaegt', focusId: '202' });
  expect(selectDitFokus(useStore.getState())).toBe('101');

  fireEvent.press(view.getByRole('button', { name: /^Stamtræ, tab/ }));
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

// Alma → Carl → Ditmer ← Bertel. Ena har ingen kendt forbindelse.
const stitrae = buildModel({
  persons: [
    { ...model.byId['101'], koen: 'kvinde' },
    { ...model.byId['202'], koen: 'mand' },
    { ...model.byId['101'], id: '303', name: 'Carl Papirsen', koen: 'mand', years: 'ca. 1780–1845' },
    { ...model.byId['101'], id: '404', name: 'Ditmer Stiborg', koen: 'mand' },
    { ...model.byId['101'], id: '505', name: 'Ena Udenfor' },
  ],
  unions: [
    { id: 'u1', p1: '303', p2: null, p2_name: null, year: null },
    { id: 'u2', p1: '404', p2: null, p2_name: null, year: null },
  ],
  parentChild: [
    { child: '101', parent: '303', union: 'u1', konfidens: 'formodet' },
    { child: '303', parent: '404', union: 'u2' },
    { child: '202', parent: '404', union: 'u2' },
  ],
});

// Alma har far (Carl) og mor (Frida). Fridas far (Gorm) står i data, så hendes linje kan følges i Spor.
const morData: Db = {
  persons: [
    { ...model.byId['101'], koen: 'kvinde', born: 1800 },
    { ...model.byId['101'], id: '808', name: 'Hilda Søstersen', koen: 'kvinde', born: 1802 },
    { ...model.byId['101'], id: '303', name: 'Carl Papirsen', koen: 'mand' },
    { ...model.byId['101'], id: '404', name: 'Ditmer Stiborg', koen: 'mand' },
    { ...model.byId['101'], id: '606', name: 'Frida Moderen', koen: 'kvinde' },
    { ...model.byId['101'], id: '707', name: 'Gorm Morfarsen', koen: 'mand' },
    { ...model.byId['101'], id: '909', name: 'Ida Andenborg', koen: 'kvinde' },
  ],
  unions: [
    { id: 'u1', p1: '303', p2: '606', p2_name: null, year: null },
    { id: 'u2', p1: '404', p2: null, p2_name: null, year: null },
    { id: 'u3', p1: '707', p2: null, p2_name: null, year: null },
    { id: 'u4', p1: '303', p2: '909', p2_name: null, year: null },
  ],
  parentChild: [
    { child: '101', parent: '303', union: 'u1' },
    { child: '101', parent: '606', union: 'u1' },
    { child: '808', parent: '303', union: 'u4', konfidens: 'formodet' },
    { child: '808', parent: '909', union: 'u4' },
    { child: '303', parent: '404', union: 'u2' },
    { child: '606', parent: '707', union: 'u3' },
  ],
};
const morTrae = buildModel(morData);

const FAMILIE = 'Familie – familien omkring personen';
const SLAEGT = 'Slægt – op og ned gennem slægten';
const SLAEGTSKAB = 'Er vi i familie?';
const ARKTITEL = { name: 'Er vi i familie?' };
const FOER_VALG = 'Vælg Fra og Til for at se slægtskabet.';

type RuteVisning = Awaited<ReturnType<typeof vis>>;

function slaegtskabsark(view: RuteVisning) {
  const ark = view.UNSAFE_getAllByType(Modal).find((modal) => modal.props.presentationStyle === 'pageSheet'
    && modal.props.onDismiss);
  if (!ark) throw new Error('Slægtskabsarket mangler');
  return ark;
}

async function lukArk(view: RuteVisning) {
  const ark = slaegtskabsark(view);
  fireEvent.press(within(ark).getByRole('button', { name: 'Luk' }));
  await act(async () => fireEvent(ark, 'dismiss'));
}

async function aabnVejprofil(view: RuteVisning, name: string | RegExp) {
  const ark = slaegtskabsark(view);
  fireEvent.press(within(ark).getByRole('link', { name }));
  await act(async () => fireEvent(ark, 'dismiss'));
}

function layout(x: number, y: number, width: number, height: number) {
  return { nativeEvent: { layout: { x, y, width, height } } };
}

function sporLayout(view: Awaited<ReturnType<typeof vis>>) {
  fireEvent(view.getByTestId('generationer-gitter'), 'layout', {
    nativeEvent: { layout: { x: 0, y: 0, width: 393, height: 480 } },
  });
}

function overvaagNoterSet() {
  const noterSet = jest.fn(useStore.getState().noterSet);
  useStore.setState({ noterSet });
  return noterSet;
}

// #714: Familie og Slægt er nær og fjern af samme træ; skiftet fader med en let zoom (Familie-siden 0,96, Slægt-siden 1,04).
test('skiftet mellem Familie og Slægt fader med en let zoom, og Aarbogen har ingen overgang', async () => {
  type Lag = { props: { entering?: { frames: Record<number, { opacity: number; transform: { scale: number }[] }> };
    exiting?: { frames: Record<number, { opacity: number; transform: { scale: number }[] }> } } };
  const skala = (lag: Lag, slags: 'entering' | 'exiting', trin: 0 | 100) => lag.props[slags]!.frames[trin].transform[0].scale;
  useStore.setState({ model: morTrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  const familie = view.getByTestId('visningslag-familie') as unknown as Lag;
  // Familie trækker sig væk (skrumper), når man går ud til Slægt, og kommer nærmere fra 0,96, når man går ind.
  expect([skala(familie, 'exiting', 0), skala(familie, 'exiting', 100)]).toEqual([1, 0.96]);
  expect([skala(familie, 'entering', 0), skala(familie, 'entering', 100)]).toEqual([0.96, 1]);
  expect(familie.props.exiting!.frames[100].opacity).toBe(0);

  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  const slaegt = view.getByTestId('visningslag-generationer') as unknown as Lag;
  expect([skala(slaegt, 'entering', 0), skala(slaegt, 'entering', 100)]).toEqual([1.04, 1]);
  expect([skala(slaegt, 'exiting', 0), skala(slaegt, 'exiting', 100)]).toEqual([1, 1.04]);
  expect(slaegt.props.entering!.frames[0].opacity).toBe(0);

  await act(async () => router.push('/slaegt/reventlow/stamtrae?fokus=101'));
  expect(view.queryByTestId('visningslag-slaegtled')).toBeNull();
});

test('skifteren skifter visning på samme skærm', async () => {
  useStore.setState({ model: morTrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(view.getByRole('tab', { name: FAMILIE, selected: true })).toBeOnTheScreen();

  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  expect(view.getPathname()).toBe('/dit-stamtrae');
  expect(view.getByRole('tab', { name: SLAEGT, selected: true })).toBeOnTheScreen();
  expect(view.queryByText('Denne generation')).toBeNull();
  expect(view.queryByRole('header', { name: 'Generationer' })).toBeNull();
  expect(view.queryByText(/^Gen \d/)).toBeNull();
});

test('vejviser-pillen beskriver vejen i stryg, ikke generationer eller slægtled', async () => {
  useStore.setState({ meId: '101', model: stitrae });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  sporLayout(view);
  act(() => useStore.getState().setFocus('404'));
  sporLayout(view);
  expect(view.getByText('▼ 2 ned til dig')).toBeOnTheScreen();
  expect(view.queryByText(/^[▲▼◂▸] .*(generation|slægtled)/)).toBeNull();
});

test('fokusrammen står om kortets midte efter reglen, ikke midt i rullefladen', async () => {
  useStore.setState({ meId: '101', model: stitrae });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  sporLayout(view);
  const ramme = StyleSheet.flatten(view.getByTestId('generationer-ramme').props.style);
  expect(ramme.top).toBeCloseTo(fokusMidte(480) - (ramme.height as number) / 2);
});

// Projektejeren 16/12: Slægt-gitteret går ned under den svævende skifter (gennemsigtig bund som i Familie).
// Midten og luften under sidste række regnes af den synlige del, så fokus står samme sted og sidste række kan
// rulles fri af skifteren.
test('Slægt-gitteret går ned under skifteren og centrerer i den synlige del', async () => {
  useStore.setState({ meId: '101', model: stitrae });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  fireEvent(view.getByTestId('skifter-raekke'), 'layout', layout(0, 0, 393, 60));
  sporLayout(view);
  const gitter = view.getByTestId('generationer-gitter');
  // Ingen tom stribe under gitteret: laget om Slægt reserverer ikke plads til skifteren.
  // Ingen tom stribe under gitteret: intet lag mellem gitteret og visningslaget reserverer plads til skifteren.
  const bundpladser: number[] = [];
  for (let n = gitter.parent; n && n.props.testID !== 'visningslag-generationer'; n = n.parent) {
    bundpladser.push(Number(StyleSheet.flatten(n.props.style)?.paddingBottom ?? 0));
  }
  expect(bundpladser.filter((b) => b > 0)).toEqual([]);
  const ramme = StyleSheet.flatten(view.getByTestId('generationer-ramme').props.style);
  expect(ramme.top).toBeCloseTo(fokusMidte(480 - 60) - (ramme.height as number) / 2);
  const lodret = within(gitter).UNSAFE_getAllByType(ScrollView).find((rul) => !rul.props.horizontal)!;
  expect(StyleSheet.flatten(lodret.props.contentContainerStyle).paddingBottom).toBeCloseTo(lodretLuft(480 - 60).bund + 60);
});

// Alma har far Carl og mor Frida; Fridas forældre er Gorm og Hanne, og Fridas søster Ida har datteren Kusine.
const kusineTrae = (() => {
  const p = (id: string, name: string, koen: 'mand' | 'kvinde', born: number) => ({ ...model.byId['101'], id, name, koen, born });
  return buildModel({
    persons: [
      p('101', 'Alma Prøvesen', 'kvinde', 1800), p('303', 'Carl Papirsen', 'mand', 1770), p('606', 'Frida Moderen', 'kvinde', 1772),
      p('707', 'Gorm Morfarsen', 'mand', 1740), p('808', 'Hanne Mormoder', 'kvinde', 1742),
      p('909', 'Ida Andenborg', 'kvinde', 1775), p('1010', 'Kusine Andenborg', 'kvinde', 1805),
    ],
    unions: [
      { id: 'u1', p1: '303', p2: '606', p2_name: null, year: null },
      { id: 'u2', p1: '707', p2: '808', p2_name: null, year: null },
      { id: 'u3', p1: '909', p2: null, p2_name: null, year: null },
    ],
    parentChild: [
      { child: '101', parent: '303', union: 'u1' }, { child: '101', parent: '606', union: 'u1' },
      { child: '606', parent: '707', union: 'u2' }, { child: '606', parent: '808', union: 'u2' },
      { child: '909', parent: '707', union: 'u2' }, { child: '909', parent: '808', union: 'u2' },
      { child: '1010', parent: '909', union: 'u3' },
    ],
  });
})();

// Følger pillens første handling (via storens udfoerHandling), indtil pillen siger »Du er her«. Fejler ved gentaget
// tilstand eller flere skridt end den første vej lovede; hvert skridt skal passe til det, pillen viser.
async function foelgPillen(view: Awaited<ReturnType<typeof vis>>) {
  const nu = () => {
    const s = useStore.getState();
    return { snapPath: s.snapPath, snapDepth: s.snapDepth, foraeldreValg: s.foraeldreValg, sporLinje: s.sporLinje };
  };
  const foerste = vejTilMig(useStore.getState().model!, nu(), useStore.getState().meId!);
  if (foerste.status !== 'vej') throw new Error('ingen vej fra start');
  const max = foerste.vej.trin.length;
  const sete = new Set<string>();
  const tekster: string[] = [];
  for (let i = 0; i <= max; i++) {
    const noegle = JSON.stringify(nu());
    expect(sete.has(noegle)).toBe(false);
    sete.add(noegle);
    if (view.queryByText('★ Du er her')) return tekster;
    expect(i).toBeLessThan(max);
    const v = vejTilMig(useStore.getState().model!, nu(), useStore.getState().meId!);
    if (v.status !== 'vej') throw new Error(`pillen forsvandt efter ${i} skridt`);
    expect(view.getByText(`${v.pil} ${v.tekst}`)).toBeOnTheScreen();
    tekster.push(`${v.pil} ${v.tekst}`);
    let udfoert = false;
    act(() => { udfoert = useStore.getState().udfoerHandling(v.vej.trin[0].handling); });
    expect(udfoert).toBe(true);
  }
  throw new Error('nåede ikke dig');
}

test.each([
  ['mormor (mor → mormor)', '808', ['▸ Vælg mor · Frida Moderen', '▲ 1 op · vælg mor · 1 op', '▸ Vælg mor · Hanne Mormoder', '▲ 1 op til dig']],
  ['kusine via mor', '1010', ['▸ Vælg mor · Frida Moderen']],
])('pillens første handling fører til %s uden gentaget tilstand', async (_navn, me, forventet) => {
  useStore.setState({ model: kusineTrae, meId: me });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  act(() => useStore.getState().setFocus('101'));
  sporLayout(view);
  const tekster = await foelgPillen(view);
  expect(tekster[0]).toBe(forventet[0]);
  if (me === '808') expect(tekster).toEqual(forventet);
  expect(useStore.getState().focusId).toBe(me);
  expect(view.getByText('★ Du er her')).toBeOnTheScreen();
});

describe('de tre tilstande', () => {
  const medEna = buildModel({
    persons: [...kusineTrae.persons, { ...model.byId['101'], id: '505', name: 'Ena Udenfor' }],
    unions: [{ id: 'u1', p1: '303', p2: '606', p2_name: null, year: null }],
    parentChild: [{ child: '101', parent: '303', union: 'u1' }, { child: '101', parent: '606', union: 'u1' }],
  });
  async function visGenerationer(meId: string | null) {
    useStore.setState({ model: medEna, meId });
    const view = await vis('/dit-stamtrae');
    fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
    act(() => useStore.getState().setFocus('101'));
    sporLayout(view);
    return view;
  }
  test('ingen identitet', async () => {
    // Slægt findes kun i Dit stamtræ (#714); uden identitet når man derind fra en profil (»Vis i stamtræ«).
    useStore.setState({ meId: null, focusId: '202', ditVistUdefra: true });
    const view = await vis('/dit-stamtrae');
    fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
    expect(view.getByText('Vælg dig selv i en profil')).toBeOnTheScreen();
    expect(view.queryByText(/^[▲▼◂▸] /)).toBeNull();
  });
  test('ingen påvist vej: hverken pille eller rød streg', async () => {
    const view = await visGenerationer('505');
    expect(view.queryByText(/^[▲▼◂▸] /)).toBeNull();
    expect(view.queryByText(/^★ Du er her|Vælg dig selv/)).toBeNull();
    expect(view.queryByText(/^(MOR|FAR|FORÆLDER) ›|^‹ (MOR|FAR|FORÆLDER)/)).toBeNull();
  });
  test('målet nået', async () => {
    const view = await visGenerationer('101');
    expect(view.getByText('★ Du er her')).toBeOnTheScreen();
  });
  test('skift lige over fokus: skiftmærket står i rækken over, og stregen drejer mod moren', async () => {
    const view = await visGenerationer('606');
    expect(view.getByText('▸ Vælg mor · Frida Moderen')).toBeOnTheScreen();
    expect(view.getByText('MOR ›')).toBeOnTheScreen();
  });
  test('skift over en omstridt kant: den røde stub stiples, ellers ikke (#715)', async () => {
    const stiplede = (view: Awaited<ReturnType<typeof visGenerationer>>) =>
      view.UNSAFE_queryAllByType(Line).filter((streg) => streg.props.strokeDasharray && streg.props.stroke === Colors.bordeaux).length;
    const sikker = await visGenerationer('606');
    const foer = stiplede(sikker);
    sikker.unmount();
    useStore.setState({ model: { ...medEna, indexes: { ...medEna.indexes, konfByEdge: { '101|606': 'omstridt' } } }, meId: '606' });
    const view = await vis('/dit-stamtrae');
    fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
    act(() => useStore.getState().setFocus('101'));
    sporLayout(view);
    expect(view.getByText('MOR ›')).toBeOnTheScreen();
    expect(stiplede(view)).toBe(foer + 1);
  });
});

test('Generationer har ingen linje-/slægtledsbjælke og viser kun årstal på kortene', async () => {
  const years = '* 20. juli 1830 † 26. febr. 1837';
  const linje = 'slaegt:9:lineage:1:scheme:canonical';
  useStore.setState({
    meId: '101',
    model: {
      ...stitrae,
      byId: { ...stitrae.byId, '101': { ...stitrae.byId['101'], born: 1830, died: 1837, years } },
      lineage: {
        byPerson: { '101': [linje] },
        navn: { [linje]: 'Prøvelinjen' },
        list: [{ linje, navn: 'Prøvelinjen', count: 1, headId: '101' }],
      },
    },
    genCoordsByPerson: {
      '101': [{ sourceId: 'prøve', linje: 'I', lineageId: null, parentLineageId: null, lokal: 7, gennem: 12, kuld: null }],
    },
  });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  sporLayout(view);

  expect(view.queryByText(/Prøvelinjen/)).toBeNull();
  expect(view.queryByText(/slægtled/)).toBeNull();
  expect(view.queryByText(/^Gen \d/)).toBeNull();
  expect(view.getByText('* 1830 † 1837')).toBeOnTheScreen();
  expect(view.queryByText(years)).toBeNull();
});

// På vejen ligger den røde stiplede streg oven på den grå, så den grå står tilbage, når vejen toner ud under et træk.
test.each([
  { meId: '101', farve: Colors.bordeaux, antal: 2 },
  { meId: '404', farve: 'rgba(34,31,26,0.13)', antal: 1 },
])('Generationer stipler den formodede kant på sporet med $farve', async ({ meId, farve, antal }) => {
  useStore.setState({ model: stitrae, focusId: '303', meId });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  sporLayout(view);

  const stiplet = view.UNSAFE_getAllByType(Line).filter((streg) => streg.props.strokeDasharray);
  expect(stiplet).toHaveLength(antal);
  expect(stiplet[0].props.stroke).toBe('rgba(34,31,26,0.13)');
  expect(stiplet[antal - 1].props.stroke).toBe(farve);
});

test('hjem står øverst i Gå til person og bevarer visningen', async () => {
  useStore.setState({ model: morTrae, focusId: '404', meId: '101', ditStartId: '303' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  fireEvent.press(view.getByRole('button', { name: 'Gå til person. Viser Ditmer Stiborg' }));

  const hjem = view.getByRole('button', { name: '★ Til dig, Alma Prøvesen' });
  const forslag = within(view.UNSAFE_getByType(FlatList)).getAllByRole('button');
  expect(forslag[0]).toBe(hjem);
  fireEvent.press(hjem);
  expect(useStore.getState()).toMatchObject({ focusId: '101', visning: 'generationer', ditStartId: '303', senestSet: ['404'] });
});

// #714 trin A: Slægtens stamtræ viser kun Aarbogen (dagens Slægtled-kolonner) uden skifter og »I familie?«.
test('Slægtens stamtræ viser kun Aarbogen', async () => {
  const view = await vis('/slaegt/reventlow/stamtrae?fokus=202');
  expect(view.getByText('Aarbogen')).toBeOnTheScreen();
  expect(view.queryByText('Slægtens stamtræ')).toBeNull();
  expect(view.queryByTestId('skifter-faner')).toBeNull();
  expect(view.queryByRole('tab', { name: FAMILIE })).toBeNull();
  expect(view.queryByRole('tab', { name: SLAEGT })).toBeNull();
  expect(view.queryByRole('button', { name: SLAEGTSKAB })).toBeNull();
  expect(view.queryByTestId('generationer-gitter')).toBeNull();
  expect(view.queryByTestId('foraelder-raekke')).toBeNull();
  expect(useStore.getState().visning).toBe('slaegtled');
  fireEvent.press(view.getByRole('button', { name: 'Gå til person. Viser Bertel Eksempelsen' }));
  expect(view.getByText('Gå til person')).toBeOnTheScreen();
  expect(view.getByText('Til stamfaderen')).toBeOnTheScreen();
  expect(view.queryByText('★ Mig')).toBeNull();
});

test('link med ?fokus= til Slægtens stamtræ åbner Aarbogen ved personen', async () => {
  useStore.setState({ model: morTrae });
  const view = await vis('/slaegt/reventlow/stamtrae?fokus=303');
  expect(useStore.getState()).toMatchObject({ visning: 'slaegtled', focusId: '303', anchorId: '303' });
  expect(view.queryByTestId('skifter-faner')).toBeNull();
});

test('Dit stamtræ i en gammel Slægtled-tilstand viser Familie', async () => {
  useStore.setState({ model: morTrae, meId: '101', visning: 'slaegtled' });
  const view = await vis('/dit-stamtrae');
  expect(view.getByRole('tab', { name: FAMILIE, selected: true })).toBeOnTheScreen();
  expect(view.getByTestId('foraelder-raekke')).toBeOnTheScreen();
  expect(view.queryByTestId('slaegtled-baand')).toBeNull();
});

test('Dit stamtræ har skifteren Familie | Slægt og »I familie?«, men ingen Slægtled', async () => {
  useStore.setState({ model: morTrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(view.getByRole('tab', { name: FAMILIE, selected: true })).toBeOnTheScreen();
  expect(view.getByRole('tab', { name: SLAEGT, selected: false })).toBeOnTheScreen();
  expect(view.getByRole('button', { name: SLAEGTSKAB })).toBeOnTheScreen();
  expect(view.queryByRole('button', { name: /Slægtled/ })).toBeNull();
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  expect(view.getByTestId('generationer-gitter')).toBeOnTheScreen();
  expect(view.getByRole('tab', { name: SLAEGT, selected: true })).toBeOnTheScreen();
});

test('Familie har ingen visningsoverskrift, og ingen af visningerne har gamle knapper', async () => {
  useStore.setState({ model: morTrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(view.queryByRole('header', { name: /Familie/ })).toBeNull();
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  expect(view.queryByRole('header', { name: /Generationer|Slægt/ })).toBeNull();
  fireEvent.press(view.getByRole('tab', { name: FAMILIE }));
  for (const tekst of ['Spor', 'Kolonner', 'Fokus', 'Stamlinje', /følg linjen/i, '‹ Fokus', 'Gå til person ▾']) {
    expect(view.queryByText(tekst)).toBeNull();
  }
});

test('Slægt-båndet står over gitteret uden hjælpetekst', async () => {
  useStore.setState({ model: morTrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  // getAllByTestId giver træets rækkefølge.
  expect(view.getAllByTestId(/^generationer-(baand|gitter)$/).map((el) => el.props.testID))
    .toEqual(['generationer-baand', 'generationer-gitter']);
  expect(view.queryByText('↕ generationer · ↔ søskende · ↔ over dig: far / mor')).toBeNull();
});

// #718: far og mor er et par. Et langt navn må ikke skubbe den anden ramme ned under; begge rammer er lige brede.
test('Familier: forældrerammerne står side om side og er lige brede, også ved ét langt og ét kort navn', async () => {
  const langtNavn = 'Carl Christian Ditlev Frederik Papirsen-Eksempelborg til Prøvegaard';
  const langtTrae = buildModel({
    ...morData,
    persons: morData.persons.map((p) => (p.id === '303' ? { ...p, name: langtNavn } : p)),
  });
  useStore.setState({ model: langtTrae, focusId: '101', meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: FAMILIE }));

  const raekke = view.getByTestId('foraelder-raekke');
  const raekkeStil = StyleSheet.flatten(raekke.props.style);
  expect(raekkeStil.flexDirection).toBe('row');
  expect(raekkeStil.flexWrap).toBeUndefined();
  const rammer = raekke.children as unknown as { props: { style: unknown } }[];
  expect(rammer).toHaveLength(2);
  expect(within(raekke).getByText(langtNavn)).toBeOnTheScreen();
  expect(within(raekke).getByText('Frida Moderen')).toBeOnTheScreen();
  for (const ramme of rammer) expect(StyleSheet.flatten(ramme.props.style as ViewStyle)!.flex).toBe(1);
});

test('Familier: én forælder og »ikke registreret« er to lige brede rammer; ingen forældre er én centreret ramme', async () => {
  useStore.setState({ model: stitrae, focusId: '101', meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: FAMILIE }));

  let raekke = view.getByTestId('foraelder-raekke');
  let rammer = raekke.children as unknown as { props: { style: unknown } }[];
  expect(rammer).toHaveLength(2);
  expect(within(raekke).getByText('Mor ikke registreret')).toBeOnTheScreen();
  for (const ramme of rammer) expect(StyleSheet.flatten(ramme.props.style as ViewStyle)!.flex).toBe(1);

  act(() => useStore.getState().setFocus('505'));
  raekke = view.getByTestId('foraelder-raekke');
  rammer = raekke.children as unknown as { props: { style: unknown } }[];
  expect(rammer).toHaveLength(1);
  expect(within(raekke).getByText('Forældre ikke registreret')).toBeOnTheScreen();
  expect(StyleSheet.flatten(rammer[0].props.style as ViewStyle)!.flex).toBeUndefined();
  expect(StyleSheet.flatten(raekke.props.style).justifyContent).toBe('center');
});

test('Åbn profil og Centrér er mindst 44 pt', async () => {
  useStore.setState({ model: morTrae, meId: '101' });
  const view = await vis('/slaegt/reventlow/stamtrae?fokus=101');
  fireEvent.press(view.getByText('Carl Papirsen'));

  for (const label of view.getAllByText('Åbn profil ›')) {
    let knap = label.parent;
    while (knap && typeof knap.props.onClick !== 'function') knap = knap.parent;
    expect(knap).not.toBeNull();
    expect(StyleSheet.flatten(knap?.props.style).minHeight ?? 0).toBeGreaterThanOrEqual(44);
  }
  // Kortet er selv en knap og rummer teksten; den inderste er selve Centrér-knappen.
  const centrer = view.getAllByRole('button', { name: '⌖ Centrér' }).at(-1)!;
  const stil = StyleSheet.flatten(centrer.props.style);
  expect(stil.minHeight).toBeGreaterThanOrEqual(44);
  expect(stil.minWidth).toBeGreaterThanOrEqual(44);
});

test('Slægtled viser hele navnet i alle tre korttyper', async () => {
  const navne = {
    '101': 'Almar Prøvesen Papirkvist Eksempelborg Testgren Slægtsprøvesen',
    '202': 'Bertel Eksempelsen Papirgren Prøvebjerg Testkilde Stamtavlesen',
    '303': 'Cilla Prøvedatter Eksempelgren Papirborg Testlinje Kildeskriver',
  };
  const modelMedLangeNavne = buildModel({
    persons: Object.entries(navne).map(([id, name]) => ({ ...model.byId['101'], id, name, koen: 'mand' })),
    unions: [],
    parentChild: [],
  });
  const koordinat = { sourceId: '1', linje: 'V', lineageId: '1', parentLineageId: null, gennem: null, kuld: null };
  const markering = { grade: GRADE_FORAELDER_UKENDT, kilde: 'Prøvekilde' };
  useStore.setState({
    model: modelMedLangeNavne,
    meId: '101',
    genCoordsByPerson: {
      '101': [{ ...koordinat, lokal: 2 }],
      '202': [{ ...koordinat, lokal: 1 }],
      '303': [{ ...koordinat, lokal: 3 }],
    },
    parentsUnknownByPerson: { '101': markering, '303': markering },
  });

  const view = await vis('/slaegt/reventlow/stamtrae?fokus=101');

  const kolonner = view.UNSAFE_getAllByType(ScrollView).find((rul) => rul.props.horizontal && !erLinjechips(rul))!;
  expect(Object.values(navne).map((navn) => within(kolonner).getByText(navn).props.numberOfLines))
    .toEqual([undefined, undefined, undefined]);
});

const greveligLinje = 'Den grevelige linje af 1673';
const mecklenburgskLinje = 'Den mecklenburgske linje';

async function visSlaegtled({ andenLinje = false, offline = false, kandidat = false } = {}) {
  const kilde: RawSource = { id: -2, aar: 2018, udgave: 'DAA 2018-20', slags: 'DAA-udgave', titel: null, ekstern: null };
  const skema: LineageSchemeRows = {
    schemes: [{ id: 2, slaegt_id: 1, source_id: kilde.id, kind: 'stamtavle' }],
    entries: [
      { id: 22, scheme_id: 2, code: 'V', label: greveligLinje },
      { id: 23, scheme_id: 2, code: 'III', label: mecklenburgskLinje },
    ],
    mappings: [
      { entry_id: 22, lineage_id: 100, relation_kind: 'canonical' },
      { entry_id: 23, lineage_id: 101, relation_kind: 'canonical' },
    ],
  };
  const placeringer: RawExtId[] = [
    { person_id: '101', source_id: kilde.id, linje: 'V', nr: 1, provenance: 'placement', slaegtled_lokal: 3, slaegtled_gennem: 14 },
    {
      person_id: '303', source_id: kilde.id, linje: andenLinje ? 'III' : 'V', nr: 1,
      provenance: 'placement', slaegtled_lokal: 2, slaegtled_gennem: andenLinje ? null : 13,
    },
  ];
  const raalinjer = skema.entries.map(({ id, code, label }) => ({ id, source_id: kilde.id, kode: code, navn: label }));
  const basismodel = kandidat ? buildModel({ ...morData, parentChild: [] }) : morTrae;
  const list = offline
    ? [{ linje: 'V', navn: greveligLinje, headId: '101', count: 2 }]
    : skema.entries.map(({ label }, i) => ({
      linje: lineageContextKey({ slaegtId: '1', lineageId: String(skema.mappings[i].lineage_id) }),
      navn: label, headId: i === 0 ? '101' : '303', count: i === 0 && !andenLinje ? 2 : 1,
    }));
  useStore.setState({
    model: {
      ...basismodel,
      lineage: { byPerson: {}, navn: {}, list },
      linjeRaekkerBy: offline ? {} : byggLinjeRaekker(placeringer, [kilde], {}, skema),
      udgaver: offline ? [] : byggUdgaveModel([kilde], placeringer).udgaver,
    },
    genCoordsByPerson: offline ? {} : buildGenCoords(placeringer, raalinjer, {}),
    parentsUnknownByPerson: kandidat ? { '101': { grade: GRADE_FORAELDER_UKENDT, kilde: 'Prøvekilde' } } : {},
    meId: '101',
  });
  // Aarbogen (dagens Slægtled-kolonner) findes kun i Slægtens stamtræ (#714).
  return vis('/slaegt/reventlow/stamtrae?fokus=101');
}

// Aarbogen står i Slægtens stamtræ, hvis topbjælke har linjechips (»Hele slægten«, linjerne); de tælles ikke med.
function erLinjechips(rul: Parameters<typeof within>[0]) {
  return within(rul).queryByText('Hele slægten') !== null;
}

test('Slægtled viser linjens navn én gang i et bånd', async () => {
  const view = await visSlaegtled();
  expect(within(view.getByTestId('slaegtled-baand')).getByText(greveligLinje)).toBeOnTheScreen();
  const chips = view.UNSAFE_getAllByType(ScrollView).find(erLinjechips)!;
  expect(view.getAllByText(greveligLinje).filter((t) => within(chips).queryAllByText(greveligLinje).includes(t)))
    .toHaveLength(1);
  expect(view.getAllByText(greveligLinje)).toHaveLength(2);
  const vandrette = view.UNSAFE_getAllByType(ScrollView).filter((rul) => rul.props.horizontal && !erLinjechips(rul));
  expect(vandrette).toHaveLength(1);
  for (const rul of vandrette) {
    expect(within(rul).queryByTestId('slaegtled-baand')).toBeNull();
    expect(within(rul).queryByText(greveligLinje)).toBeNull();
  }
}, 30_000);

test('kolonneoverskriften har slægtskab og årbogens tælling', async () => {
  const view = await visSlaegtled();
  const foraeldre = view.UNSAFE_getAllByType(ScrollView).find(
    (rul) => !rul.props.horizontal && within(rul).queryByText('Carl Papirsen'),
  )!;
  expect(within(foraeldre).getByText('Forældre')).toBeOnTheScreen();
  expect(within(foraeldre).getByText('2. (13.) slægtled')).toBeOnTheScreen();
  expect(view.queryByText(/-linjen/)).toBeNull();
});

test('kolonne i anden linje viser sit eget navn', async () => {
  const view = await visSlaegtled({ andenLinje: true });
  const foraeldre = view.UNSAFE_getAllByType(ScrollView).find(
    (rul) => !rul.props.horizontal && within(rul).queryByText('Carl Papirsen'),
  )!;
  expect(within(foraeldre).getByText(mecklenburgskLinje)).toBeOnTheScreen();
  expect(within(foraeldre).getByText('2. slægtled')).toBeOnTheScreen();
});

test('intet bånd uden linjedata', async () => {
  const view = await visSlaegtled({ offline: true });
  expect(view.queryByTestId('slaegtled-baand')).toBeNull();
  const chips = view.UNSAFE_getAllByType(ScrollView).find(erLinjechips)!;
  expect(view.queryAllByText(greveligLinje).filter((t) => !within(chips).queryAllByText(greveligLinje).includes(t)))
    .toHaveLength(0);
  expect(view.queryByText(mecklenburgskLinje)).toBeNull();
  expect(view.queryByText(/^\d+\. .*slægtled$/)).toBeNull();
  expect(view.getByText('Forældre')).toBeOnTheScreen();
});

test('kandidatkolonnen uden Forældre', async () => {
  const view = await visSlaegtled({ kandidat: true });
  const kandidater = view.UNSAFE_getAllByType(ScrollView).find(
    (rul) => !rul.props.horizontal && within(rul).queryByText('Carl Papirsen'),
  )!;
  expect(within(kandidater).queryByText('Forældre')).toBeNull();
  expect(within(kandidater).getByText('Mulige forældre — kilden navngiver dem ikke')).toBeOnTheScreen();
  expect(within(kandidater).getByText('2. (13.) slægtled')).toBeOnTheScreen();
});

test('Fokus viser begge forældre og bedsteforældre på begge sider', async () => {
  useStore.setState({ model: morTrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(view.getByText('Far ▲')).toBeOnTheScreen();
  expect(view.getByText('Mor ▲')).toBeOnTheScreen();
  expect(view.getByText('Frida Moderen')).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Farfar: Ditmer Stiborg' })).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Morfar: Gorm Morfarsen' })).toBeOnTheScreen();
  fireEvent.press(view.getByText('Frida Moderen'));
  expect(selectDitFokus(useStore.getState())).toBe('606');
});

// #718: bedsteforældrene står i en kolonne over den forælder, de hører til; rollen står kun i VoiceOver-etiketten.
test('Familier: bedsteforældre står over deres egen forælder under overskriften Bedsteforældre', async () => {
  useStore.setState({ model: morTrae, focusId: '101', meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: FAMILIE }));

  expect(view.getByText('Bedsteforældre')).toBeOnTheScreen();
  expect(view.queryByText('Aner')).toBeNull();
  const kolonner = view.getByTestId('bedste-raekke').children as unknown as Parameters<typeof within>[0][];
  expect(kolonner).toHaveLength(2);
  expect(within(kolonner[0]).getByRole('button', { name: 'Farfar: Ditmer Stiborg' })).toBeOnTheScreen();
  expect(within(kolonner[0]).getByText('Ditmer Stiborg')).toBeOnTheScreen();
  expect(within(kolonner[1]).getByRole('button', { name: 'Morfar: Gorm Morfarsen' })).toBeOnTheScreen();
  expect(view.queryByText(/^Farfar:|^Morfar:/)).toBeNull();
  for (const kolonne of kolonner) expect(StyleSheet.flatten((kolonne as unknown as { props: { style: ViewStyle } }).props.style)!.flex).toBe(1);
});

// Udgaverne kan nævne hver sin anden forælder; så er der tre rammer, og tredjedele er for smalle til navnene.
test('Familier: tre forældre ombrydes som før, og bedsteforældrene har rollen på', async () => {
  const treForaeldre = buildModel({
    ...morData,
    parentChild: [
      ...morData.parentChild.filter((pc) => pc.child !== '101'),
      { child: '101', parent: '303', union: 'u1', udgaveUenig: { sourceIds: ['1'] } },
      { child: '101', parent: '606', union: 'u1', udgaveUenig: { sourceIds: ['1'] } },
      { child: '101', parent: '909', union: 'u4', udgaveUenig: { sourceIds: ['2'] } },
    ],
  });
  useStore.setState({ model: treForaeldre, focusId: '101', meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: FAMILIE }));

  const raekke = view.getByTestId('foraelder-raekke');
  expect(StyleSheet.flatten(raekke.props.style).flexWrap).toBe('wrap');
  const rammer = raekke.children as unknown as { props: { style: unknown } }[];
  expect(rammer).toHaveLength(3);
  for (const ramme of rammer) expect(StyleSheet.flatten(ramme.props.style as ViewStyle)!.flex).toBeUndefined();
  expect(StyleSheet.flatten(view.getByTestId('bedste-raekke').props.style).flexWrap).toBe('wrap');
  expect(view.getByText('Farfar: Ditmer Stiborg')).toBeOnTheScreen();
});

test('Familier: morsiden står tom over »ikke registreret«, og uden bedsteforældre hedder overskriften Aner', async () => {
  useStore.setState({ model: stitrae, focusId: '101', meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: FAMILIE }));

  const kolonner = view.getByTestId('bedste-raekke').children as unknown as Parameters<typeof within>[0][];
  expect(kolonner).toHaveLength(2);
  expect(within(kolonner[0]).getByRole('button', { name: 'Farfar: Ditmer Stiborg' })).toBeOnTheScreen();
  expect(within(kolonner[1]).queryAllByRole('button')).toHaveLength(0);

  act(() => useStore.getState().setFocus('505'));
  expect(view.getByText('Aner')).toBeOnTheScreen();
  expect(view.queryByText('Bedsteforældre')).toBeNull();
  expect(view.queryByTestId('bedste-raekke')).toBeNull();
});

test('Fokus siger det, når bogen ikke angiver moderen', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(view.getByText('Far ▲')).toBeOnTheScreen();
  expect(view.getByText('Mor ikke registreret')).toBeOnTheScreen();
});

// ── Far/Mor over fokus (#715) ──
// Olav → Karl, Jens ; Karl + Else → Ida, Agnes ; Karl + Bodil → Mogens (Idas halvbror) ; Ida → Per. Else har ingen
// forældre i data, så stien over Ida er to led under Karl og ét under Else.
const holm = (() => {
  const p = (id: string, name: string, koen: 'mand' | 'kvinde' | null, born: number) => ({ ...model.byId['101'], id, name, koen, born });
  return {
    persons: [
      p('olav', 'Olav Holm', 'mand', 1640), p('karl', 'Karl Holm', 'mand', 1670), p('jens', 'Jens Holm', 'mand', 1672),
      p('else', 'Else Brun', 'kvinde', 1672), p('bodil', 'Bodil Sand', 'kvinde', 1675),
      p('ida', 'Ida Lindeborg', 'kvinde', 1700), p('agnes', 'Agnes Holm', 'kvinde', 1702), p('mogens', 'Mogens Holm', 'mand', 1710),
      p('per', 'Per Lindeborg', 'mand', 1730),
    ],
    unions: [
      { id: 'uo', p1: 'olav', p2: null, p2_name: null, year: null },
      { id: 'uk', p1: 'karl', p2: 'else', p2_name: null, year: null },
      { id: 'ub', p1: 'karl', p2: 'bodil', p2_name: null, year: null },
      { id: 'ui', p1: 'ida', p2: null, p2_name: null, year: null },
    ],
    parentChild: [
      { child: 'karl', parent: 'olav', union: 'uo' }, { child: 'jens', parent: 'olav', union: 'uo' },
      { child: 'ida', parent: 'karl', union: 'uk' }, { child: 'ida', parent: 'else', union: 'uk' },
      { child: 'agnes', parent: 'karl', union: 'uk' }, { child: 'agnes', parent: 'else', union: 'uk' },
      { child: 'mogens', parent: 'karl', union: 'ub' }, { child: 'mogens', parent: 'bodil', union: 'ub' },
      { child: 'per', parent: 'ida', union: 'ui' },
    ],
  } satisfies Db;
})();
const HSTEP = 164;
const BREDDE = 393;

async function visHolm(db: Db = holm) {
  useStore.setState({ model: buildModel(db), meId: 'per', focusId: 'ida' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  sporLayout(view);
  return view;
}
const pager = (view: RuteVisning) => view.UNSAFE_getAllByType(ScrollView).find((rul) => rul.props.pagingEnabled)!;
const lodretSpor = (view: RuteVisning) => view.UNSAFE_getAllByType(ScrollView).find((rul) => !rul.props.horizontal && rul.props.snapToOffsets)!;
const fokusRaekke = (view: RuteVisning) => view.UNSAFE_getAllByType(ScrollView).find((rul) => rul.props.horizontal && rul.props.scrollEnabled
  && !rul.props.pagingEnabled && rul.props.snapToOffsets)!;

test('Far → Mor → Far: samme fokus og navn, forælderrækken består, og alle tre flader synkroniseres', async () => {
  const rul = jest.spyOn(ScrollView.prototype, 'scrollTo');
  try {
    const view = await visHolm();
    const raekke = pager(view).instance;
    expect(useStore.getState()).toMatchObject({ snapPath: ['olav', 'karl', 'ida', 'per'], snapDepth: 2 });
    const kald = () => rul.mock.calls.map((args, i) => ({ mod: rul.mock.contexts[i], args: args[0] }));

    rul.mockClear();
    fireEvent(pager(view), 'scrollBeginDrag', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
    fireEvent(pager(view), 'momentumScrollEnd', { nativeEvent: { contentOffset: { x: BREDDE, y: 0 } } });
    expect(useStore.getState()).toMatchObject({ focusId: 'ida', snapPath: ['else', 'ida', 'per'], snapDepth: 1 });
    expect(pager(view).instance).toBe(raekke);
    expect(view.getByRole('button', { name: 'Gå til person. Viser Ida Lindeborg' })).toBeOnTheScreen();
    expect(kald()).toEqual(expect.arrayContaining([
      { mod: lodretSpor(view).instance, args: { x: 0, y: 138, animated: false } },
      { mod: raekke, args: { x: BREDDE, animated: false } },
      { mod: fokusRaekke(view).instance, args: { x: 0, animated: false } },
    ]));

    rul.mockClear();
    const mor = view.getByRole('button', { name: 'Mor, Else Brun, 2 af 2' });
    fireEvent(mor, 'accessibilityAction', { nativeEvent: { actionName: 'vis-karl' } });
    expect(useStore.getState()).toMatchObject({ focusId: 'ida', snapPath: ['olav', 'karl', 'ida', 'per'], snapDepth: 2 });
    expect(pager(view).instance).toBe(raekke);
    expect(kald()).toEqual(expect.arrayContaining([
      { mod: lodretSpor(view).instance, args: { x: 0, y: 276, animated: false } },
      { mod: raekke, args: { x: 0, animated: false } },
      { mod: fokusRaekke(view).instance, args: { x: 0, animated: false } },
    ]));
    expect(view.getByRole('button', { name: 'Gå til person. Viser Ida Lindeborg' })).toBeOnTheScreen();
    fireEvent.press(within(fokusRaekke(view)).getByText('Ida Lindeborg'));
    expect(view.getPathname()).toBe('/person/ida');
  } finally {
    rul.mockRestore();
  }
});

test('søskendeskift under Mor beholder forælderrækken, dens side og lukker et åbent træk', async () => {
  const rul = jest.spyOn(ScrollView.prototype, 'scrollTo');
  try {
    const view = await visHolm();
    fireEvent(view.getByRole('button', { name: 'Far, Karl Holm, 1 af 2' }), 'accessibilityAction', { nativeEvent: { actionName: 'vis-else' } });
    const raekke = pager(view).instance;
    fireEvent(pager(view), 'scrollBeginDrag', { nativeEvent: { contentOffset: { x: BREDDE, y: 0 } } });
    rul.mockClear();
    act(() => useStore.getState().moveSnapSib(1));
    expect(useStore.getState()).toMatchObject({ focusId: 'agnes', snapPath: ['else', 'agnes'] });
    expect(pager(view).instance).toBe(raekke);
    expect(rul.mock.calls.filter((_, i) => rul.mock.contexts[i] === raekke)).toEqual([[{ x: BREDDE, animated: false }]]);
    expect(view.getByRole('button', { name: 'Mor, Else Brun, 2 af 2' })).toBeOnTheScreen();
    // Trækket fra før søskendeskiftet er lukket: et sent slut-event på Fars side skifter ikke.
    fireEvent(pager(view), 'momentumScrollEnd', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
    expect(useStore.getState().snapPath[0]).toBe('else');
  } finally {
    rul.mockRestore();
  }
});

test('tryk på et søskendekort glider: fokusrækken får kun det animerede scrollTo (#715)', async () => {
  const rul = jest.spyOn(ScrollView.prototype, 'scrollTo');
  try {
    const view = await visHolm();
    const raekke = fokusRaekke(view).instance;
    rul.mockClear();
    fireEvent.press(within(fokusRaekke(view)).getByText('Agnes Holm'));
    expect(useStore.getState().focusId).toBe('agnes');
    expect(rul.mock.calls.filter((_, i) => rul.mock.contexts[i] === raekke).map((a) => a[0])).toEqual([{ x: 164, animated: true }]);
  } finally {
    rul.mockRestore();
  }
});

test('en ny model med samme sti (fx biografier) synker ikke fladerne', async () => {
  const rul = jest.spyOn(ScrollView.prototype, 'scrollTo');
  try {
    await visHolm();
    rul.mockClear();
    const m = useStore.getState().model!;
    act(() => useStore.setState({ model: { ...m, persons: [...m.persons], byId: { ...m.byId } } }));
    expect(rul).not.toHaveBeenCalled();
  } finally {
    rul.mockRestore();
  }
});

test('»Vis mor« på forælderkortet skifter som stryget', async () => {
  const view = await visHolm();
  const far = view.getByRole('button', { name: 'Far, Karl Holm, 1 af 2' });
  expect(far.props.accessibilityActions).toEqual([{ name: 'vis-else', label: 'Vis mor' }]);
  fireEvent(far, 'accessibilityAction', { nativeEvent: { actionName: 'vis-else' } });
  expect(useStore.getState()).toMatchObject({ focusId: 'ida', snapPath: ['else', 'ida', 'per'] });
});

test('HALV står kun på den reelle halvbror i fokusrækken', async () => {
  const view = await visHolm();
  const raekke = fokusRaekke(view);
  expect(within(raekke).getAllByText('HALV')).toHaveLength(1);
  // Kortenes tekster i rækkefølge: navn, årstal og evt. HALV pr. kort.
  const tekster = within(raekke).getAllByText(/.+/).map((t) => t.props.children);
  expect(tekster).toEqual(['Ida Lindeborg', '* 1700', 'Agnes Holm', '* 1702', 'Mogens Holm', '* 1710', 'HALV']);
});

test.each([
  ['mor uden forældre', holm, 'Hendes forældre er ikke registreret'],
  ['mor som eneste forælder', { ...holm, parentChild: holm.parentChild.filter((pc) => !(pc.child === 'ida' && pc.parent === 'karl')) },
    'Hendes forældre er ikke registreret'],
  ['forælder af ukendt køn', { ...holm, persons: holm.persons.map((p) => p.id === 'else' ? { ...p, koen: null } : p) },
    'Forældrene er ikke registreret'],
])('noten om manglende forældre: %s', async (_navn, db, note) => {
  const view = await visHolm(db);
  if (useStore.getState().snapPath[0] !== 'else') {
    // Under faren (Olav øverst, en mand) er der ingen note.
    expect(view.queryByText(/forældre er ikke registreret|Forældrene er ikke registreret/)).toBeNull();
    act(() => useStore.getState().vaelgForaelder('ida', 'else'));
  }
  expect(useStore.getState().snapPath[0]).toBe('else');
  // Med barnet i fokus står noten én gang, på samme linje som forælderkortets FAR/MOR.
  expect(view.getAllByText(note)).toHaveLength(1);
  expect(within(view.getByTestId('foraelder-etiketlinje')).getByText(note)).toBeOnTheScreen();
  // Står den øverste selv i fokus, står noten over kortet, lige over etikettens højde og ikke højere.
  act(() => useStore.getState().moveSnapGen(-1));
  expect(useStore.getState().snapDepth).toBe(0);
  expect(view.queryByTestId('foraelder-etiketlinje')).toBeNull();
  expect(view.getAllByText(note)).toHaveLength(1);
  const bund = StyleSheet.flatten(view.getByText(note).props.style).marginBottom;
  expect(bund).toBeGreaterThan(ETIKET_OVER_KORT);
  expect(bund).toBeLessThanOrEqual(ETIKET_OVER_KORT + 8);
  // To led nede står noten stadig kun over kortet, ikke ved forælderrækkens FAR/MOR.
  act(() => useStore.getState().moveSnapGen(2));
  expect(useStore.getState()).toMatchObject({ snapPath: ['else', 'ida', 'per'], snapDepth: 2 });
  expect(view.getAllByText(note)).toHaveLength(1);
  expect(within(view.getByTestId('foraelder-etiketlinje')).queryByText(note)).toBeNull();
});

// Linjevalget (mandslinje/kvindelinje) over gitteret.
const MANDSLINJE = 'Mandslinje – far først';
const KVINDELINJE = 'Kvindelinje – mor først';

test('linjevælgeren findes i Slægt i Dit stamtræ, men ikke i Familie', async () => {
  useStore.setState({ model: morTrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(view.queryByTestId('spor-linje')).toBeNull();
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  expect(view.getByTestId('spor-linje')).toBeOnTheScreen();
  expect(view.getByRole('tab', { name: MANDSLINJE, selected: true })).toBeOnTheScreen();
  expect(view.getByRole('tab', { name: KVINDELINJE, selected: false })).toBeOnTheScreen();
  fireEvent.press(view.getByRole('tab', { name: FAMILIE }));
  expect(view.queryByTestId('spor-linje')).toBeNull();
});

test('linjevælgeren findes ikke i Slægtens stamtræ', async () => {
  useStore.setState({ model: morTrae });
  const view = await vis('/slaegt/reventlow/stamtrae?fokus=303');
  expect(view.getByText('Aarbogen')).toBeOnTheScreen();
  expect(view.queryByTestId('spor-linje')).toBeNull();
});

// Et tryk på det allerede valgte gemmer intet; vælgeren må derfor ikke kunne trykkes, før det gemte valg er brugt
// (det sker, når den første model bygges).
test('linjevælgeren vises ikke, før der er en model', async () => {
  useStore.setState({ model: null, status: 'loading', visning: 'generationer', meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(view.getByText('Henter slægtsdata…')).toBeOnTheScreen();
  expect(view.queryByTestId('spor-linje')).toBeNull();
});

test('rækkefølgen er linjevælger, bånd, gitter, og vælgeren ligger uden for båndet', async () => {
  const view = await visHolm();
  expect(view.getAllByTestId(/^(spor-linje|generationer-(baand|gitter))$/).map((el) => el.props.testID))
    .toEqual(['spor-linje', 'generationer-baand', 'generationer-gitter']);
  expect(within(view.getByTestId('generationer-baand')).queryByTestId('spor-linje')).toBeNull();
});

test('tryk på Kvindelinje viser moren først og beholder fokus', async () => {
  const view = await visHolm();
  expect(view.getByRole('button', { name: 'Far, Karl Holm, 1 af 2' })).toBeOnTheScreen();
  fireEvent.press(view.getByRole('tab', { name: KVINDELINJE }));
  expect(view.getByRole('button', { name: 'Mor, Else Brun, 1 af 2' })).toBeOnTheScreen();
  expect(view.getByRole('tab', { name: KVINDELINJE, selected: true })).toBeOnTheScreen();
  expect(useStore.getState()).toMatchObject({ focusId: 'ida', snapPath: ['else', 'ida', 'per'], snapDepth: 1 });
});

// Et rul, der var i gang ved trykket, kan melde sig færdigt bagefter; det må ikke flytte fokus i det nye spor.
const sentLodret = (view: RuteVisning) =>
  fireEvent(lodretSpor(view), 'momentumScrollEnd', { nativeEvent: { contentOffset: { x: 0, y: 2 * 138 } } });
const sentVandret = (view: RuteVisning) =>
  fireEvent(fokusRaekke(view), 'momentumScrollEnd', { nativeEvent: { contentOffset: { x: HSTEP, y: 0 } } });
const begyndRul = (flade: ReturnType<typeof lodretSpor>) =>
  fireEvent(flade, 'scrollBeginDrag', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });

// Et ignoreret slut-event flytter ikke fokus, men gitteret rettes ind, så den røde ramme står om fokuspersonen.
test.each([
  ['den lodrette flade', sentLodret, lodretSpor, 'per', { x: 0, y: 138, animated: false }, { x: 0, y: 138 }],
  ['fokusrækken', sentVandret, fokusRaekke, 'agnes', { x: 0, animated: false }, { x: 0, y: 0 }],
])('sent slut-event efter linjeskift på %s flytter ikke fokus; et nyt træk virker', async (_navn, sent, flade, maal, ret, paaPlads) => {
  const rul = jest.spyOn(ScrollView.prototype, 'scrollTo');
  try {
    const view = await visHolm();
    fireEvent.press(view.getByRole('tab', { name: KVINDELINJE }));
    const kald = () => rul.mock.calls.filter((_, i) => rul.mock.contexts[i] === flade(view).instance).map((args) => args[0]);
    rul.mockClear();
    sent(view);
    expect(useStore.getState().focusId).toBe('ida');
    expect(kald()).toEqual([ret]);
    // Hviler fladen allerede rigtigt, rulles der ikke igen.
    rul.mockClear();
    fireEvent(flade(view), 'momentumScrollEnd', { nativeEvent: { contentOffset: paaPlads } });
    expect(kald()).toEqual([]);
    begyndRul(flade(view));
    sent(view);
    expect(useStore.getState().focusId).toBe(maal);
  } finally {
    rul.mockRestore();
  }
});

test.each([
  ['den lodrette flade', sentLodret, 'per'],
  ['fokusrækken', sentVandret, 'agnes'],
])('uden træk virker %s igen 500 ms efter linjeskiftet', async (_navn, sent, maal) => {
  jest.useFakeTimers();
  const view = await visHolm();
  fireEvent.press(view.getByRole('tab', { name: KVINDELINJE }));
  await act(async () => { jest.advanceTimersByTime(499); });
  sent(view);
  expect(useStore.getState().focusId).toBe('ida');
  await act(async () => { jest.advanceTimersByTime(1); });
  sent(view);
  expect(useStore.getState().focusId).toBe(maal);
});

// #714: båndet står over træet med vejbeskrivelsen.
test('vejbeskrivelsen er båndets eneste tekst og står over træet, ikke i gitteret', async () => {
  const view = await visHolm();
  const baand = view.getByTestId('generationer-baand');
  const tekster = within(baand).getAllByText(/./).map((t) => String(t.props.children));
  expect(tekster).toHaveLength(1);
  expect(tekster[0]).toMatch(/^[▲▼◂▸]/);
  expect(within(view.getByTestId('generationer-gitter')).queryByText(/^[▲▼◂▸] /)).toBeNull();
});

// Kvindelinjens veje gennem fædre bliver lange (»1 op · vælg far · …«); båndet må ikke skifte højde for hvert trin.
test('vejteksten holdes på én linje i Kvindelinje, men ikke i Mandslinje', async () => {
  const view = await visHolm();
  const vejtekst = () => within(view.getByTestId('generationer-vejtekst')).getByText(/^[▲▼◂▸] /);
  expect(vejtekst().props.numberOfLines).toBeUndefined();
  fireEvent.press(view.getByRole('tab', { name: KVINDELINJE }));
  expect(vejtekst().props.numberOfLines).toBe(1);
  // Kun visningen afkortes: skærmlæseren får hele teksten.
  expect(vejtekst()).toHaveTextContent('▼ 1 ned til dig');
  expect(vejtekst().props.accessibilityLabel).toBeUndefined();
});

// 17/12: fokus skifter først, når rækken falder til ro; indtil da toner vejen ud, så den ikke peger fra det forrige kort.
test('vejen toner ud under et træk i søskende- og forælderrækken og kommer igen, når rækken står stille', async () => {
  jest.useFakeTimers();
  const view = await visHolm();
  const synlighed = () => StyleSheet.flatten(view.getByTestId('generationer-vejtekst').props.style).opacity ?? 1;
  const vent = async (ms: number) => { await act(async () => { jest.advanceTimersByTime(ms); }); };
  expect(synlighed()).toBe(1);

  fireEvent(fokusRaekke(view), 'scrollBeginDrag', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
  await vent(300);
  expect(synlighed()).toBe(0);
  // Momentum efter slip: vejen bliver væk, til rækken står stille.
  fireEvent(fokusRaekke(view), 'scrollEndDrag', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
  fireEvent(fokusRaekke(view), 'momentumScrollBegin', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
  await vent(1000);
  expect(synlighed()).toBe(0);
  fireEvent(fokusRaekke(view), 'momentumScrollEnd', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
  await vent(300);
  expect(synlighed()).toBe(1);

  // Slip uden fart giver intet momentum-slut: vejen kommer alligevel igen.
  fireEvent(fokusRaekke(view), 'scrollBeginDrag', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
  fireEvent(fokusRaekke(view), 'scrollEndDrag', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
  await vent(1000);
  expect(synlighed()).toBe(1);

  // Forælderrækken (far/mor) gør det samme.
  fireEvent(pager(view), 'scrollBeginDrag', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
  await vent(300);
  expect(synlighed()).toBe(0);
  fireEvent(pager(view), 'scrollEndDrag', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
  await vent(1000);
  expect(synlighed()).toBe(1);
});

test('bjælken, forklaringen og hjælpeteksten er væk', async () => {
  const view = await visHolm();
  expect(view.queryByText(/Hendes slægt|Vis slægten|slægt ikke i stamtavlen/)).toBeNull();
  expect(view.queryByText('sporet følger faderens linje · moderen står øverst')).toBeNull();
  expect(view.queryByText('↕ generationer · ↔ søskende · ↔ over dig: far / mor')).toBeNull();
});

test.each([
  ['Det er mig', 'mig'],
  ['Det er min forfar', 'forfar'],
])('første gang gemmer »%s« person og rolle og starter træet dér', async (knap, rolle) => {
  const view = await vis('/dit-stamtrae');
  expect(view.getByText('Hvem er du i Aarbogen?')).toBeOnTheScreen();
  expect(view.queryByRole('button', { name: SLAEGT })).toBeNull();
  fireEvent.press(view.getByRole('button', { name: knap }));
  fireEvent.changeText(view.getByPlaceholderText('Søg navn…'), 'Bertel');
  await act(async () => fireEvent.press(view.getByText('Bertel Eksempelsen')));
  expect(view.getByRole('button', { name: 'Gå til person. Viser Bertel Eksempelsen' })).toBeOnTheScreen();
  expect(selectDitFokus(useStore.getState())).toBe('202');
  expect(await AsyncStorage.getItem('daa_me_id')).toBe('202');
  expect(await AsyncStorage.getItem('daa_me_rolle')).toBe(rolle);
});

test('første gang kan man søge efter en person og derefter vælge rollen', async () => {
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('button', { name: 'Søg efter dig selv eller en forfar' }));
  fireEvent.changeText(view.getByPlaceholderText('Søg navn…'), 'Bertel');
  fireEvent.press(view.getByText('Bertel Eksempelsen'));
  expect(await AsyncStorage.getItem('daa_me_id')).toBeNull();
  await act(async () => fireEvent.press(view.getByRole('button', { name: 'Det er min forfar' })));
  expect(view.getByRole('button', { name: 'Gå til person. Viser Bertel Eksempelsen' })).toBeOnTheScreen();
  expect(await AsyncStorage.getItem('daa_me_rolle')).toBe('forfar');
});

test('første gang åbner »Spring over« Slægterne over Dit stamtræ', async () => {
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('button', { name: /Spring over – udforsk en slægts stamtræ/ }));
  expect(view.getByText('Vælg slægt')).toBeOnTheScreen();
  expect(view.getPathname()).toBe('/dit-stamtrae');
  expect(useStore.getState().meId).toBeNull();
});

test.each([['/dit-stamtrae'], ['/slaegt/reventlow'], ['/soeg']])('fejlet indlæsning på %s: besked og »Prøv igen«, ingen personer', async (sti) => {
  const load = jest.fn().mockResolvedValue(undefined);
  useStore.setState({ status: 'error', source: null, model: null, aux: null, load, ditSammenlignAaben: true });
  const view = await vis(sti);
  expect(view.getByRole('header', { name: 'Aarbogen kunne ikke hentes' })).toBeOnTheScreen();
  expect(view.queryByText('Hvem er du i Aarbogen?')).toBeNull();
  expect(view.queryByRole('button', { name: 'Fra: vælg person' })).toBeNull();
  load.mockClear(); // rodens egen indlæsning ved opstart
  fireEvent.press(view.getByRole('button', { name: 'Prøv igen' }));
  expect(load).toHaveBeenCalledTimes(1);
});

test('fejlet indlæsning: slægtslisten viser ikke »0 personer«, og Min side forklarer og kan prøve igen', async () => {
  const load = jest.fn().mockResolvedValue(undefined);
  useStore.setState({ status: 'error', source: null, model: null, aux: null, load });
  const liste = await vis('/slaegter');
  expect(liste.getByRole('button', { name: 'Reventlow' })).toBeOnTheScreen();
  expect(liste.queryByText(/0 personer/)).toBeNull();
  liste.unmount();

  const minSide = await vis('/min-side');
  expect(minSide.getByText(/Aarbogen kunne ikke hentes/)).toBeOnTheScreen();
  load.mockClear();
  fireEvent.press(minSide.getByRole('button', { name: 'Prøv igen' }));
  expect(load).toHaveBeenCalledTimes(1);
});

test('»?til=« åbnet under en fejl venter og bruges, når Aarbogen er hentet', async () => {
  const { model, aux } = useStore.getState();
  useStore.setState({ status: 'error', source: null, model: null, aux: null, load: jest.fn().mockResolvedValue(undefined) });
  const view = await vis('/dit-stamtrae?til=202');
  expect(useStore.getState().ditTilLink).toBeNull();
  await act(async () => useStore.setState({ status: 'ready', source: 'live', model, aux }));
  expect(useStore.getState().ditTilId).toBe('202');
  expect(view.getByRole('button', { name: 'Til: Bertel Eksempelsen. Skift' })).toBeOnTheScreen();
});

test('Min side kan skifte person og rolle, som menuen viser', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  fireEvent.press(view.getByRole('button', { name: 'Fra: Alma Prøvesen. Skift' }));
  fireEvent.changeText(view.getByPlaceholderText('Søg navn…'), 'Carl');
  fireEvent.press(view.getByRole('button', { name: 'Carl Papirsen, ca. 1780–1845' }));
  expect(view.getByRole('button', { name: 'Fra: Carl Papirsen. Skift' })).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Åbn menu' }));
  expect(view.getByText('Det er dig: Alma Prøvesen')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('link', { name: 'Det er mig' }));
  expect(view.getByText('Det er dig: Alma Prøvesen')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Det er min forfar' }));
  fireEvent.changeText(view.getByPlaceholderText('Søg navn…'), 'Bertel');
  await act(async () => fireEvent.press(view.getByText('Bertel Eksempelsen')));
  expect(view.getByText('Din forfar i Aarbogen: Bertel Eksempelsen')).toBeOnTheScreen();
  await act(async () => testRouter.back());
  expect(view.getByRole('button', { name: 'Gå til person. Viser Bertel Eksempelsen' })).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Åbn menu' }));
  expect(view.getByText('Din forfar i Aarbogen: Bertel Eksempelsen')).toBeOnTheScreen();
});

test('arkets Fra-valg bevarer Senest set og bruger det nye startpunkt i svaret', async () => {
  useStore.setState({ model: stitrae, meId: '101', senestSet: ['303'] });
  const view = await vis('/dit-stamtrae?til=202');
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Fra: Alma Prøvesen. Skift' }));
  expect(view.getByText('Vælg Fra')).toBeOnTheScreen();
  expect(view.getByText('Senest set')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Senest set, Carl Papirsen, ca. 1780–1845' }));
  expect(view.getByRole('button', { name: 'Fra: Carl Papirsen. Skift' })).toBeOnTheScreen();
  expect(view.getByText('JA · 2 LED')).toBeOnTheScreen();
  expect(view.getByText('STARTPERSON')).toBeOnTheScreen();
  expect(selectDitFokus(useStore.getState())).toBe('101');
  expect(useStore.getState().meId).toBe('101');

  expect(useStore.getState().senestSet).toEqual(['303']);
});

test('Dit stamtræs Spor markerer den valgte forfar', async () => {
  useStore.setState({ model: stitrae, meId: '101', meRolle: 'forfar' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  expect(view.getByText('★ Din forfar er her')).toBeOnTheScreen();
});

test('Dit stamtræs små tekster i Spor gengives med mindst 11 px', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  fireEvent(view.getByTestId('generationer-gitter'), 'layout', { nativeEvent: { layout: { width: 390, height: 640 } } });
  expect(view.queryByText('↕ generationer · ↔ søskende · ↔ over dig: far / mor')).toBeNull();
  for (const tekst of ['★ DIG', '★ Du er her']) {
    expect(StyleSheet.flatten(view.getByText(tekst).props.style).fontSize).toBeGreaterThanOrEqual(11);
  }
});

test('Slægtskab åbner arket over træet, og Luk viser samme visning og fokus', async () => {
  jest.useFakeTimers();
  const rul = jest.spyOn(ScrollView.prototype, 'scrollTo');
  const rulTilSlut = jest.spyOn(ScrollView.prototype, 'scrollToEnd');
  try {
    useStore.setState({ model: stitrae, meId: '101', anchorId: '303', focusId: '303' });
    const view = await vis('/dit-stamtrae');
    // Slægt (gitteret) har en lodret flade med vandrette rækker; Slægtled findes ikke længere i Dit stamtræ (#714).
    fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
    fireEvent(view.getByTestId('generationer-gitter'), 'layout', { nativeEvent: { layout: { width: 390, height: 640 } } });
    await act(async () => { jest.advanceTimersByTime(80); });
    const traeScroll = () => within(view.getByTestId('generationer-gitter')).UNSAFE_getAllByType(ScrollView);
    const [lodret, vandret] = traeScroll();
    fireEvent.scroll(vandret, { nativeEvent: { contentOffset: { x: 120, y: 0 } } });
    fireEvent.scroll(lodret, { nativeEvent: { contentOffset: { x: 0, y: 37 } } });
    rul.mockClear();
    rulTilSlut.mockClear();
    const instanser = traeScroll().map((rul) => rul.instance);

    fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB, expanded: false }));
    expect(traeScroll()).toHaveLength(instanser.length);
    traeScroll().forEach((scroll, i) => expect(scroll.instance).toBe(instanser[i]));
    expect(within(slaegtskabsark(view)).getByText(FOER_VALG)).toBeOnTheScreen();
    await lukArk(view);
    await act(async () => { jest.advanceTimersByTime(80); });

    expect(traeScroll()).toHaveLength(instanser.length);
    traeScroll().forEach((scroll, i) => expect(scroll.instance).toBe(instanser[i]));
    expect(rul).not.toHaveBeenCalled();
    expect(rulTilSlut).not.toHaveBeenCalled();
    expect(view.getByRole('tab', { name: SLAEGT, selected: true })).toBeOnTheScreen();
    expect(view.getByRole('button', { name: SLAEGTSKAB, expanded: false })).toBeOnTheScreen();
    expect(selectDitFokus(useStore.getState())).toBe('303');
  } finally {
    rul.mockRestore();
    rulTilSlut.mockRestore();
  }
});

test('Slægtskab genåbner arket, når storen allerede står som åben', async () => {
  jest.useFakeTimers();
  useStore.setState({ model: stitrae, meId: '101', anchorId: '303', focusId: '303' });
  const view = await vis('/dit-stamtrae');
  const knap = view.getByRole('button', { name: SLAEGTSKAB, expanded: false });
  const tilstande: boolean[] = [];
  const afmeld = useStore.subscribe((state, forrige) => {
    if (state.ditSammenlignAaben !== forrige.ditSammenlignAaben) tilstande.push(state.ditSammenlignAaben);
  });
  try {
    // Trykket når træet, før en ændring i storen kan vise arket.
    await act(async () => {
      useStore.setState({ ditSammenlignAaben: true });
      fireEvent.press(knap);
    });
    expect(tilstande).toEqual([true, false]);
    expect(useStore.getState().ditSammenlignAaben).toBe(false);
    await act(async () => { jest.advanceTimersByTime(40); });
    expect(tilstande).toEqual([true, false, true]);
    expect(useStore.getState().ditSammenlignAaben).toBe(true);
    expect(within(slaegtskabsark(view)).getByText(FOER_VALG)).toBeOnTheScreen();
  } finally {
    afmeld();
    view.unmount();
    jest.useRealTimers();
  }
});

test('efter Luk kan man skifte visning og genåbne med samme Fra og Til', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae?til=202');
  await lukArk(view);
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  expect(view.getByRole('tab', { name: SLAEGT, selected: true })).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  expect(view.getByRole('button', { name: 'Fra: Alma Prøvesen. Skift' })).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Til: Bertel Eksempelsen. Skift' })).toBeOnTheScreen();
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
});

test('?til= uden identitet: tomt Fra, og Luk viser introduktionen', async () => {
  useStore.setState({ model: stitrae });
  const view = await vis('/dit-stamtrae?til=202');
  expect(view.getPathnameWithParams()).toBe('/dit-stamtrae');
  expect(view.getByText(FOER_VALG)).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Til: Bertel Eksempelsen. Skift' })).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Fra: vælg person' }));
  fireEvent.changeText(view.getByPlaceholderText('Søg navn…'), 'Carl');
  fireEvent.press(view.getByRole('button', { name: 'Carl Papirsen, ca. 1780–1845' }));
  expect(view.getByText('JA · 2 LED')).toBeOnTheScreen();
  await lukArk(view);
  expect(view.getByText('Hvem er du i Aarbogen?')).toBeOnTheScreen();
  expect(useStore.getState().ditVistUdefra).toBe(false);
});

test.each([
  { meId: '101', label: SLAEGTSKAB },
  { meId: null, label: 'Stamtræ' },
])('Luk giver først VoiceOver-fokus til $label efter dismiss', async ({ meId, label }) => {
  const find = jest.fn().mockReturnValue(421);
  const handle = jest.spyOn(jest.requireActual('react-native'), 'findNodeHandle', 'get').mockReturnValue(find);
  const fokus = jest.spyOn(AccessibilityInfo, 'setAccessibilityFocus').mockImplementation(() => {});
  try {
    useStore.setState({ model: stitrae, meId });
    const view = await vis('/dit-stamtrae?til=202');
    const ark = slaegtskabsark(view);
    fokus.mockClear();
    fireEvent.press(within(ark).getByRole('button', { name: 'Luk' }));
    expect(fokus).not.toHaveBeenCalled();
    await act(async () => fireEvent(ark, 'dismiss'));
    expect(find).toHaveBeenCalledWith(expect.objectContaining({
      props: expect.objectContaining({ accessibilityLabel: label }),
    }));
    expect(fokus).toHaveBeenCalledTimes(1);
    expect(fokus).toHaveBeenCalledWith(421);
  } finally {
    handle.mockRestore();
    fokus.mockRestore();
  }
});

test('gemt identitet, der mangler i modellen: Fra er tomt', async () => {
  useStore.setState({ meId: 'uden-for-modellen' });
  const view = await vis('/dit-stamtrae?til=202');
  expect(view.getByRole('button', { name: 'Fra: vælg person' })).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Til: Bertel Eksempelsen. Skift' })).toBeOnTheScreen();
  expect(view.getByText(FOER_VALG)).toBeOnTheScreen();
});

test('manuel genåbning bevarer Fra og Til', async () => {
  useStore.setState({ model: stitrae, meId: '101', focusId: '404', ditStartId: '303', ditTilId: '202' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  expect(view.getByText('JA · 2 LED')).toBeOnTheScreen();
  await lukArk(view);
  expect(view.getByText('Denne generation')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  expect(view.getByRole('button', { name: 'Fra: Carl Papirsen. Skift' })).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Til: Bertel Eksempelsen. Skift' })).toBeOnTheScreen();
  expect(selectDitFokus(useStore.getState())).toBe('404');
});

test('ingen navigation før arket er lukket', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae?til=202');
  const trin = view.getByRole('link', { name: 'FÆLLES ANE, Ditmer Stiborg' });
  fireEvent.press(trin);
  expect(view.getPathname()).toBe('/dit-stamtrae');
  expect(view.queryByRole('header', ARKTITEL)).toBeNull();
  expect(useStore.getState().ditSammenlignPause).toMatchObject({ trinId: '404', fase: 'lukker' });
  await act(async () => fireEvent(slaegtskabsark(view), 'dismiss'));
  expect(view.getPathname()).toBe('/person/404');
  expect(useStore.getState().ditSammenlignPause).toMatchObject({ fase: 'profil' });
});

test('ændret fokus-afhængighed genåbner ikke arket', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  await act(async () => {
    useStore.getState().pauseDitSammenlign('404', 93);
    useStore.getState().markerDitSammenlignProfil();
    router.setParams({ til: '202' });
    useStore.setState({ status: 'loading', loadEpoch: 1 });
  });
  expect(view.getPathnameWithParams()).toBe('/dit-stamtrae?til=202');
  expect(useStore.getState().ditSammenlignAaben).toBe(false);
  expect(useStore.getState().ditSammenlignPause).toEqual({ trinId: '404', scrollY: 93, fase: 'profil' });
});

test('forladTrae ved faneskift rydder pausen for Dit stamtræ', async () => {
  useStore.setState({ model: stitrae, meId: '101', ditStartId: '303', ditTilId: '202' });
  const view = await vis('/dit-stamtrae');
  await act(async () => {
    useStore.getState().pauseDitSammenlign('404', 93);
    useStore.getState().markerDitSammenlignProfil();
  });
  fireEvent.press(view.getByRole('button', { name: /^Søg, tab/ }));
  expect(view.getPathname()).toBe('/soeg');
  expect(useStore.getState()).toMatchObject({ ditSammenlignPause: null, ditStartId: '303', ditTilId: '202' });
  fireEvent.press(view.getByRole('button', { name: /^Stamtræ, tab/ }));
  expect(view.queryByRole('header', ARKTITEL)).toBeNull();
});

test('forladTrae ved faneskift lukker et åbent ark', async () => {
  useStore.setState({ model: stitrae, meId: '101', ditStartId: '303', ditTilId: '202' });
  await vis('/dit-stamtrae');
  await act(async () => useStore.getState().setDitSammenlignAaben(true));
  await act(async () => useStore.getState().forladTrae('dit'));
  expect(useStore.getState()).toMatchObject({ ditSammenlignAaben: false, ditStartId: '303', ditTilId: '202' });
});

test('tilbage fra slægtens træ noterer den sidste person én gang', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  await vis('/slaegt/reventlow');
  await act(async () => router.push('/slaegt/reventlow/stamtrae'));
  await act(async () => {
    useStore.getState().setVisning('generationer', 'slaegt');
    useStore.getState().setFocus('202', 'slaegt', { noter: false });
  });
  const noterSet = overvaagNoterSet();
  await testRouter.back('/slaegt/reventlow');
  await act(async () => {});
  expect(noterSet.mock.calls).toEqual([['202', 'slaegt']]);
});

test('Vis Til lukker arket, vælger Familie og fokuserer Til', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  await act(async () => router.setParams({ til: '202' }));
  const noterSet = overvaagNoterSet();
  fireEvent.press(view.getByRole('button', { name: 'Vis Bertel Eksempelsen i træet' }));
  expect(view.queryByRole('header', ARKTITEL)).toBeNull();
  expect(view.getByRole('tab', { name: FAMILIE, selected: true })).toBeOnTheScreen();
  expect(selectDitFokus(useStore.getState())).toBe('202');
  expect(useStore.getState().senestSet.slice(0, 2)).toEqual(['202', '101']);
  expect(noterSet.mock.calls).toEqual([['101', 'dit'], ['202', 'dit']]);
});

test('Vis Til ved samme fokus ruller igen på begge akser', async () => {
  const rul = jest.spyOn(ScrollView.prototype, 'scrollTo');
  try {
    useStore.setState({ model: morTrae, meId: '101', ditTilId: '101' });
    const view = await vis('/dit-stamtrae');
    const maalFamilie = () => {
      const ruller = view.UNSAFE_getAllByType(ScrollView);
      const soeskende = ruller.find((rul) => rul.props.horizontal && within(rul).queryByText('Hilda Søstersen'))!;
      const familie = ruller.find((rul) => !rul.props.horizontal && within(rul).queryByText('Denne generation'))!;
      fireEvent(familie, 'layout', layout(0, 0, 360, 300));
      fireEvent(familie, 'contentSizeChange', 360, 850);
      fireEvent(view.getByText('Far ▲'), 'layout', layout(0, 150, 360, 90));
      fireEvent(within(soeskende).getByText('Alma Prøvesen'), 'layout', layout(160, 0, 140, 110));
      fireEvent(soeskende, 'layout', layout(0, 260, 300, 120));
      fireEvent(soeskende.parent!, 'layout', layout(0, 260, 300, 120));
      fireEvent(view.getByTestId('skifter-raekke'), 'layout', layout(0, 0, 360, 44));
      return [familie, soeskende];
    };
    const [familie, soeskende] = maalFamilie();
    expect(rul).toHaveBeenCalledWith({ x: expect.any(Number), animated: false });
    expect(rul).toHaveBeenCalledWith({ y: expect.any(Number), animated: false });
    fireEvent.scroll(familie, { nativeEvent: { contentOffset: { x: 0, y: 10 } } });
    fireEvent.scroll(soeskende, { nativeEvent: { contentOffset: { x: 20, y: 0 } } });
    const noterSet = overvaagNoterSet();
    rul.mockClear();

    fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
    fireEvent.press(view.getByRole('button', { name: 'Vis Alma Prøvesen i træet' }));
    maalFamilie();

    expect(rul).toHaveBeenCalledWith({ x: 80, animated: false });
    expect(rul).toHaveBeenCalledWith({ y: 142, animated: false });
    expect(selectDitFokus(useStore.getState())).toBe('101');
    expect(noterSet.mock.calls).toEqual([['101', 'dit']]);
  } finally {
    rul.mockRestore();
  }
});

test.each(['generationer', 'slaegtled'] as const)('profil og tilbage bevarer visning, fokus og Senest set i %s', async (visning) => {
  const modelMedFarmor = buildModel({
    ...morData,
    persons: [...morData.persons, stitrae.byId['505']],
    unions: morData.unions.map((union) => union.id === 'u2' ? { ...union, p2: '505' } : union),
    parentChild: [...morData.parentChild, { child: '303', parent: '505', union: 'u2' }],
  });
  const noterSet = overvaagNoterSet();
  useStore.setState({ model: modelMedFarmor, meId: '101', focusId: visning === 'generationer' ? '303' : '101' });
  // Slægt står i Dit stamtræ, Aarbogen (slaegtled) i Slægtens stamtræ (#714).
  const sti = visning === 'generationer' ? '/dit-stamtrae' : '/slaegt/reventlow/stamtrae';
  const view = await vis(visning === 'generationer' ? sti : `${sti}?fokus=101`);
  if (visning === 'generationer') {
    fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
    sporLayout(view);
    // Forælderkortet åbner profilen (bjælken »Hendes slægt ›« er væk, #715).
    fireEvent.press(view.getByRole('button', { name: 'Far, Ditmer Stiborg, 1 af 2' }));
    expect(view.getPathname()).toBe('/person/404');
  } else {
    noterSet.mockClear(); // Ankomsten via ?fokus= er et særskilt valg.
    fireEvent.press(view.getByText('Carl Papirsen'));
    // Den valgte person i ankerkolonnen kan stadig åbnes efter valget af faderen.
    fireEvent.press(view.getAllByText('Åbn profil ›').at(-1)!);
    expect(view.getPathname()).toBe('/person/101');
  }
  await act(async () => router.back());
  expect(view.getPathname()).toBe(sti);
  const profil = visning === 'generationer' ? '404' : '101';
  expect(useStore.getState()).toMatchObject({ visning, focusId: '303', senestSet: [profil] });
  // Profilbesøg noteres altid i Dit stamtræs Senest set (personsiden bruger 'dit').
  expect(noterSet.mock.calls).toEqual([[profil, 'dit']]);
});

test('faneskift fra Generationer noterer fokus én gang', async () => {
  const noterSet = overvaagNoterSet();
  useStore.setState({ model: stitrae, meId: '101', focusId: '303', geoLoaded: true });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  fireEvent.press(view.getByRole('button', { name: /^Kort, tab/ }));
  expect(view.getPathname()).toBe('/kort-her');
  expect(noterSet.mock.calls).toEqual([['303', 'dit']]);
  fireEvent.press(view.getByRole('button', { name: /^Stamtræ, tab/ }));
  expect(view.getByRole('tab', { name: SLAEGT, selected: true })).toBeOnTheScreen();
  expect(noterSet.mock.calls).toEqual([['303', 'dit']]);
});

test('tilbage fra Slægtens træ i Slægtled noterer i slægtens slot', async () => {
  const noterSet = overvaagNoterSet();
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/slaegt/reventlow');
  await act(async () => router.push('/slaegt/reventlow/stamtrae?fokus=303'));
  noterSet.mockClear(); // Ankomsten via ?fokus= er et særskilt valg.
  fireEvent.press(view.getByRole('button', { name: 'Tilbage' }));
  expect(view.getPathname()).toBe('/slaegt/reventlow');
  expect(noterSet.mock.calls).toEqual([['303', 'slaegt']]);
  expect(useStore.getState().traeer.dit.senestSet).toEqual([]);
});

test('faneskift fra Slægtens træ noterer i slægtens slot, mens slægtsarket bevarer træet', async () => {
  const noterSet = overvaagNoterSet();
  useStore.setState({ model: stitrae, meId: '101', geoLoaded: true });
  const view = await vis('/slaegt/reventlow/stamtrae?fokus=303');
  noterSet.mockClear();
  fireEvent.press(view.getByRole('button', { name: /^Slægter, tab/ }));
  expect(view.getByText('Vælg slægt')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Luk slægtsvælger' }));
  expect(noterSet).not.toHaveBeenCalled();
  fireEvent.press(view.getByRole('button', { name: /^Kort, tab/ }));
  expect(view.getPathname()).toBe('/kort-her');
  expect(noterSet.mock.calls).toEqual([['303', 'slaegt']]);
});

test('tryk på den aktive fane nulstiller til Familie', async () => {
  useStore.setState({ model: stitrae, meId: '101', focusId: '303' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  fireEvent.press(view.getByRole('button', { name: /^Stamtræ, tab/ }));
  expect(view.getByRole('tab', { name: FAMILIE, selected: true })).toBeOnTheScreen();
  expect(view.getByText('Denne generation')).toBeOnTheScreen();
  expect(useStore.getState()).toMatchObject({ focusId: '303', ditSammenlignAaben: false, senestSet: ['303'] });
});

test('første tryk fra en anden fane genoptager visningen', async () => {
  useStore.setState({ model: stitrae, meId: '101', focusId: '303', geoLoaded: true });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  fireEvent.press(view.getByRole('button', { name: /^Kort, tab/ }));
  fireEvent.press(view.getByRole('button', { name: /^Stamtræ, tab/ }));
  expect(view.getByRole('tab', { name: SLAEGT, selected: true })).toBeOnTheScreen();
  expect(selectDitFokus(useStore.getState())).toBe('303');
});

test('Generationer starter på den valgte generation, ikke på stamfaderen', async () => {
  useStore.setState({ model: stitrae, meId: '101', focusId: '303' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  const lodret = () => view.UNSAFE_queryAllByType(ScrollView).find((rul) =>
    !rul.props.horizontal && rul.props.snapToOffsets,
  );
  // Startpositionen gælder kun ved oprettelsen: rullefladen må først oprettes, når rækkerne kan tegnes,
  // ellers klemmes den til toppen af et tomt indhold.
  expect(lodret()).toBeUndefined();
  sporLayout(view);
  const { snapDepth } = useStore.getState();
  expect(snapDepth).toBeGreaterThan(0);
  expect(lodret()!.props.contentOffset).toEqual({ x: 0, y: snapDepth * 138 });
  expect(within(lodret()!).getByText('Carl Papirsen')).toBeOnTheScreen();
});

test('Generationer retter startpositionen, når indholdet har fået sin højde', async () => {
  useStore.setState({ model: stitrae, meId: '101', focusId: '303' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  sporLayout(view);
  const lodret = view.UNSAFE_queryAllByType(ScrollView).find((rul) => !rul.props.horizontal && rul.props.snapToOffsets)!;
  const scrollTo = jest.spyOn(lodret.instance, 'scrollTo').mockImplementation(() => {});
  const { snapDepth } = useStore.getState();
  fireEvent(lodret, 'contentSizeChange', 390, 2000);
  expect(scrollTo).toHaveBeenCalledWith({ x: 0, y: snapDepth * 138, animated: false });
});

test('Vis i stamtræ åbner Familie', async () => {
  useStore.setState({ model: stitrae, meId: '101', focusId: '303' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  sporLayout(view);
  const spor = view.UNSAFE_getAllByType(ScrollView).find((rul) =>
    !rul.props.horizontal && rul.props.snapToOffsets,
  );
  expect(spor).toBeDefined();
  fireEvent.press(within(spor!).getByText('Carl Papirsen'));
  expect(view.getPathname()).toBe('/person/303');
  fireEvent.press(view.getByRole('button', { name: 'Vis i stamtræ' }));
  expect(view.getByText('Denne generation')).toBeOnTheScreen();
  expect(view.getByRole('button', { name: SLAEGTSKAB, expanded: false })).toBeOnTheScreen();
  expect(useStore.getState()).toMatchObject({ focusId: '303', visning: 'familie', ditSammenlignAaben: false });
});

test('profilens Vis i stamtræ tømmer forældrevalgene; profil og tilbage bevarer dem', async () => {
  useStore.setState({ model: stitrae, meId: '101', focusId: '303', foraeldreValg: { '303': '202' } });
  const view = await vis('/dit-stamtrae');
  await act(async () => router.push('/person/303'));
  await act(async () => router.back());
  expect(useStore.getState().foraeldreValg).toEqual({ '303': '202' });
  await act(async () => router.push('/person/303'));
  fireEvent.press(view.getByRole('button', { name: 'Vis i stamtræ' }));
  expect(useStore.getState()).toMatchObject({ focusId: '303', foraeldreValg: {} });
});

test('profilens Vis i stamtræ tømmer valgene i Dit stamtræ, også når slægtens træ er aktivt', async () => {
  useStore.setState({ model: stitrae, meId: '101', aktivtTrae: 'slaegt' });
  const traeer = useStore.getState().traeer;
  useStore.setState({ traeer: { ...traeer, dit: { ...traeer.dit, focusId: '303', foraeldreValg: { '303': '202' } } } });
  const view = await vis('/slaegt/reventlow/stamtrae');
  expect(useStore.getState()).toMatchObject({ aktivtTrae: 'slaegt', traeer: { dit: { foraeldreValg: { '303': '202' } } } });
  await act(async () => router.push('/person/303'));
  fireEvent.press(view.getByRole('button', { name: 'Vis i stamtræ' }));
  const s = useStore.getState();
  expect(s.aktivtTrae === 'dit' ? s.foraeldreValg : s.traeer.dit.foraeldreValg).toEqual({});
  expect(s.aktivtTrae === 'dit' ? s.focusId : s.traeer.dit.focusId).toBe('303');
}, 30000);

test('et ?fokus=-link tømmer slægtens træs forældrevalg', async () => {
  useStore.setState({ model: stitrae, meId: '101', aktivtTrae: 'slaegt', foraeldreValg: { '202': '101' } });
  await vis('/slaegt/reventlow/stamtrae?fokus=202');
  expect(useStore.getState()).toMatchObject({ aktivtTrae: 'slaegt', focusId: '202', foraeldreValg: {} });
});

test('Vis i stamtræ uden identitet viser træet, ikke introduktionen', async () => {
  useStore.setState({ model: stitrae, geoLoaded: true });
  const view = await vis('/dit-stamtrae');
  await act(async () => router.push('/person/202'));
  fireEvent.press(view.getByRole('button', { name: 'Vis i stamtræ' }));
  expect(view.getByText('Denne generation')).toBeOnTheScreen();
  expect(view.queryByText('Hvem er du i Aarbogen?')).toBeNull();
  expect(useStore.getState()).toMatchObject({ focusId: '202', meId: null });
  fireEvent.press(view.getByRole('button', { name: /^Kort, tab/ }));
  fireEvent.press(view.getByRole('button', { name: /^Stamtræ, tab/ }));
  expect(view.getByText('Hvem er du i Aarbogen?')).toBeOnTheScreen();
});

test('viser svarkort og sti med fælles ane, usikkert led og klikbare personer', async () => {
  useStore.setState({ model: stitrae, meId: '101', meRolle: 'forfar' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  expect(view.queryByText('Er vi i familie? ›')).toBeNull();
  fireEvent.press(view.getByRole('button', { name: 'Til: vælg person' }));
  fireEvent.changeText(view.getByPlaceholderText('Søg navn…'), 'Bertel');
  fireEvent.press(view.getByRole('button', { name: 'Bertel Eksempelsen' }));
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
  expect(view.getByText('Onkel & niece')).toBeOnTheScreen();
  expect(view.getByText('Ét led er formodet i Aarbogen.')).toBeOnTheScreen();
  expect(view.getByText('DIN FORFAR')).toBeOnTheScreen();
  expect(view.getByText(/FORMODET$/)).toBeOnTheScreen();
  expect(view.getByTestId('usikkert-led')).toHaveProp('strokeDasharray', [4, 4]);
  expect(within(slaegtskabsark(view)).getByText('ca. 1780–1845')).toBeOnTheScreen();
  expect(view.getByText('FÆLLES ANE')).toBeOnTheScreen();
  await aabnVejprofil(view, 'FÆLLES ANE, Ditmer Stiborg');
  expect(view.getPathname()).toBe('/person/404');
  await act(async () => testRouter.back());
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
});

test('ukendt forbindelse forklares, og Ryd valget bliver i sammenligningen', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae?til=505');
  expect(view.getByText('Ingen blodsforbindelse registreret')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Ryd valget' }));
  expect(view.getByText(FOER_VALG)).toBeOnTheScreen();
  expect(view.getByRole('header', ARKTITEL)).toBeOnTheScreen();
  expect(view.queryByText('Ingen blodsforbindelse registreret')).toBeNull();
});

test.each([
  ['606', 'Din ægtefælle', 2, /ÆGTEFÆLLE TIL ALMA PRØVESEN, Fie Fiktivsen/],
  ['707', 'Gift med Carl Papirsen, sandsynligvis din far', 3, /ÆGTEFÆLLE TIL CARL PAPIRSEN, Grete Prøveborg/],
] as const)('viser vejen for ægteskabsforbindelsen til %s', async (til, svar, antalTrin, navn) => {
  const modelMedAegteskaber = buildModel({
    persons: [
      ...stitrae.persons,
      { ...stitrae.byId['505'], id: '606', name: 'Fie Fiktivsen' },
      { ...stitrae.byId['505'], id: '707', name: 'Grete Prøveborg' },
    ],
    unions: [
      { id: 'u1', p1: '303', p2: null, p2_name: null, year: null },
      { id: 'u2', p1: '404', p2: null, p2_name: null, year: null },
      { id: 'u3', p1: '101', p2: '606', p2_name: null, year: null },
      { id: 'u4', p1: '303', p2: '707', p2_name: null, year: null },
    ],
    parentChild: [{ child: '101', parent: '303', union: 'u1', konfidens: 'formodet' }],
  });
  useStore.setState({ model: modelMedAegteskaber, meId: '101' });
  const view = await vis('/dit-stamtrae?til=' + til);
  const ark = within(slaegtskabsark(view));
  expect(ark.getByText(svar)).toBeOnTheScreen();
  expect(ark.queryByText(/^JA ·/)).toBeNull();
  expect(ark.getAllByRole('link')).toHaveLength(antalTrin);
  expect(within(ark.getByRole('link', { name: navn })).getByTestId('aegteskab-led')).toBeOnTheScreen();
});

test('et ukendt til åbner før valg', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae?til=202');
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
  await act(async () => router.setParams({ til: 'ukendt-id' }));
  expect(view.getPathnameWithParams()).toBe('/dit-stamtrae');
  expect(view.getByText(FOER_VALG)).toBeOnTheScreen();
  expect(useStore.getState().ditTilId).toBeNull();
  expect(view.queryByText('JA · 3 LED')).toBeNull();
});

test('til-link kanoniseres efter load og anvendes ikke igen ved retur fra en personside', async () => {
  useStore.setState({ status: 'loading', model: null, meId: '101' });
  const view = await vis('/dit-stamtrae?til=alias202');
  expect(view.getPathnameWithParams()).toBe('/dit-stamtrae?til=alias202');
  await act(async () => useStore.setState({ status: 'ready', model: stitrae, canonicalIdById: { alias202: '202' } }));
  expect(view.getPathnameWithParams()).toBe('/dit-stamtrae');
  expect(view.getByText('DIG')).toBeOnTheScreen();
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Til: Bertel Eksempelsen. Skift' }));
  fireEvent.changeText(view.getByPlaceholderText('Søg navn…'), 'Carl');
  fireEvent.press(view.getByRole('button', { name: 'Carl Papirsen, ca. 1780–1845' }));
  expect(view.getByText('JA · 1 LED')).toBeOnTheScreen();
  await aabnVejprofil(view, /Carl Papirsen/i);
  await act(async () => testRouter.back());
  expect(view.getByText('JA · 1 LED')).toBeOnTheScreen();
  expect(view.queryByText('JA · 3 LED')).toBeNull();
});

test('et til-link åbner sammenligningen, nulstiller Fra og kan bruges igen', async () => {
  useStore.setState({ model: stitrae, meId: '101', ditStartId: '303' });
  const view = await vis('/dit-stamtrae?til=202&kilde=papir');
  expect(view.getPathnameWithParams()).toBe('/dit-stamtrae?kilde=papir');
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Fra: Alma Prøvesen. Skift' })).toBeOnTheScreen();
  for (let i = 0; i < 2; i++) {
    await lukArk(view);
    await act(async () => router.push('/person/202'));
    await act(async () => fireEvent.press(view.getByText('Er vi i familie?')));
    expect(view.getPathnameWithParams()).not.toContain('til=');
    expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
    const rod = view.getRouterState()?.routes.find((r) => r.name === '__root');
    expect(rod?.state?.routes.map((r) => r.name)).toEqual(['(tabs)']);
  }
  await lukArk(view);
  await act(async () => router.push('/person/202'));
  await act(async () => router.back());
  expect(view.getPathname()).toBe('/dit-stamtrae');
  expect(view.getByText('Denne generation')).toBeOnTheScreen();
  expect(view.queryByText('JA · 3 LED')).toBeNull();
});

test('et korttryk flytter fokus, og Slægtskab fra profilen regnes stadig fra mig', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByText('Far ▲'));
  expect(selectDitFokus(useStore.getState())).toBe('303');
  expect(view.queryByRole('button', { name: 'Fra: Alma Prøvesen. Skift' })).toBeNull();

  // Kortet i fokus er selv knappen til profilen (#718).
  const kort = view.getByHintText('Åbner profilen');
  expect(within(kort).getByText('Carl Papirsen')).toBeOnTheScreen();
  fireEvent.press(kort);
  expect(view.getPathname()).toBe('/person/303');
  await act(async () => fireEvent.press(view.getByText('Er vi i familie?')));
  expect(view.getByRole('link', { name: 'DIG, Alma Prøvesen' })).toBeOnTheScreen();
  expect(view.getByText('JA · 1 LED')).toBeOnTheScreen();
});

test('profilens Vis i stamtræ fra en vejprofil genåbner ikke arket', async () => {
  useStore.setState({ model: stitrae, meId: '101', ditStartId: '303', ditTilId: '202' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  await aabnVejprofil(view, 'FÆLLES ANE, Ditmer Stiborg');
  await act(async () => fireEvent.press(view.getByRole('button', { name: 'Vis i stamtræ' })));
  expect(view.getPathnameWithParams()).toBe('/dit-stamtrae');
  expect(view.queryByRole('header', ARKTITEL)).toBeNull();
  expect(useStore.getState()).toMatchObject({ ditStartId: '303', ditTilId: '202', ditSammenlignPause: null });
  expect(selectDitFokus(useStore.getState())).toBe('404');
  expect(view.getByRole('tab', { name: FAMILIE, selected: true })).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  expect(view.getByRole('button', { name: 'Fra: Carl Papirsen. Skift' })).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Til: Bertel Eksempelsen. Skift' })).toBeOnTheScreen();
});

test('vejtrin åbner profilen, og Tilbage genåbner arket med samme Fra og Til', async () => {
  jest.useFakeTimers();
  const rul = jest.spyOn(ScrollView.prototype, 'scrollTo');
  const find = jest.fn().mockReturnValue(421);
  const handle = jest.spyOn(jest.requireActual('react-native'), 'findNodeHandle', 'get').mockReturnValue(find);
  const fokus = jest.spyOn(AccessibilityInfo, 'setAccessibilityFocus').mockImplementation(() => {});
  try {
    useStore.setState({ model: stitrae, meId: '101', ditStartId: '303', ditTilId: '202' });
    const view = await vis('/dit-stamtrae');
    fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
    const ark = slaegtskabsark(view);
    fireEvent.scroll(within(ark).UNSAFE_getByType(ScrollView), { nativeEvent: { contentOffset: { x: 0, y: 93 } } });
    await aabnVejprofil(view, 'FÆLLES ANE, Ditmer Stiborg');
    expect(view.getPathname()).toBe('/person/404');
    expect(useStore.getState().senestSet[0]).toBe('404');

    await act(async () => router.push('/person/101'));
    await act(async () => testRouter.back());
    expect(view.getPathname()).toBe('/person/404');
    expect(useStore.getState().ditSammenlignAaben).toBe(false);
    await act(async () => testRouter.back());
    expect(view.getPathname()).toBe('/dit-stamtrae');
    expect(view.getByRole('button', { name: 'Fra: Carl Papirsen. Skift' })).toBeOnTheScreen();
    expect(view.getByRole('button', { name: 'Til: Bertel Eksempelsen. Skift' })).toBeOnTheScreen();
    expect(useStore.getState().ditSammenlignPause).toEqual({ trinId: '404', scrollY: 93, fase: 'profil' });

    const arkScroll = within(slaegtskabsark(view)).UNSAFE_getByType(ScrollView);
    fireEvent(arkScroll, 'layout', layout(0, 0, 360, 400));
    fireEvent(arkScroll, 'contentSizeChange', 360, 800);
    await act(async () => { jest.advanceTimersByTime(40); });
    expect(rul).toHaveBeenCalledWith({ y: 93, animated: false });
    expect(find).toHaveBeenCalledWith(expect.objectContaining({
      props: expect.objectContaining({ accessibilityLabel: 'FÆLLES ANE, Ditmer Stiborg' }),
    }));
    expect(fokus).toHaveBeenLastCalledWith(421);
    expect(useStore.getState().ditSammenlignPause).toBeNull();
  } finally {
    rul.mockRestore();
    handle.mockRestore();
    fokus.mockRestore();
  }
});

test('profilens Slægtskab fra en vejprofil starter et nyt forløb', async () => {
  useStore.setState({ model: stitrae, meId: '101', ditStartId: '303', ditTilId: '202' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  await aabnVejprofil(view, /Bertel Eksempelsen$/);
  expect(view.getPathname()).toBe('/person/202');
  await act(async () => router.push('/person/404'));
  await act(async () => fireEvent.press(view.getByRole('button', { name: 'Er vi i familie?' })));
  expect(view.getPathnameWithParams()).toBe('/dit-stamtrae');
  expect(view.getByRole('button', { name: 'Fra: Alma Prøvesen. Skift' })).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Til: Ditmer Stiborg. Skift' })).toBeOnTheScreen();
  expect(useStore.getState().ditSammenlignPause).toBeNull();
});

test('en ny identitet efter fjernet markering starter i træet uden det tidligere svar', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae?til=202');
  await aabnVejprofil(view, 'DIG, Alma Prøvesen');
  await act(async () => fireEvent.press(view.getByText('★ Dette er dig — fjern markering')));
  await act(async () => testRouter.back());
  expect(view.getByText('Hvem er du i Aarbogen?')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Det er mig' }));
  fireEvent.changeText(view.getByPlaceholderText('Søg navn…'), 'Bertel');
  await act(async () => fireEvent.press(view.getByRole('button', { name: 'Bertel Eksempelsen' })));
  expect(view.getByRole('button', { name: 'Gå til person. Viser Bertel Eksempelsen' })).toBeOnTheScreen();
  expect(view.getByRole('tab', { name: SLAEGT })).toBeOnTheScreen();
  await act(async () => router.push('/person/202'));
  await act(async () => fireEvent.press(view.getByText('Er vi i familie?')));
  expect(view.getByText('Det er dig selv')).toBeOnTheScreen();
  expect(view.queryByText('JA · 0 LED')).toBeNull();
  expect(view.queryByText('DIG')).toBeNull();
});

test('samme Slægtskab-link genskaber stien efter markeringen er fjernet og valgt igen på en personside', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae?til=202');
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
  await aabnVejprofil(view, 'DIG, Alma Prøvesen');
  await act(async () => fireEvent.press(view.getByText('★ Dette er dig — fjern markering')));
  expect(useStore.getState().ditTilId).toBeNull();
  await act(async () => fireEvent.press(view.getByText('Det er mig i slægten')));
  await act(async () => router.push('/person/202'));
  await act(async () => fireEvent.press(view.getByText('Er vi i familie?')));
  expect(view.getPathnameWithParams()).toBe('/dit-stamtrae');
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
});

test('Slægtskab fra en personside uden identitet åbner forskerens to-personers side', async () => {
  const view = await vis('/person/202');
  await act(async () => fireEvent.press(view.getByText('Er vi i familie?')));
  expect(view.getPathnameWithParams()).toBe('/slaegtskab?a=202');
});

test('fra en personside er det andet felt tomt, og et nyt valg overlever en genindlæsning (#820, R38-07)', async () => {
  useStore.setState({ model: stitrae, relA: '303', relB: '505' }); // et tidligere valg
  const view = await vis('/person/202');
  await act(async () => fireEvent.press(view.getByText('Er vi i familie?')));
  expect(useStore.getState()).toMatchObject({ relA: '202', relB: null });
  expect(view.getByText('Vælg to personer for at finde slægtskabet.')).toBeOnTheScreen();
  await act(async () => useStore.getState().setRelA('404'));
  await act(async () => useStore.setState((s) => ({ loadEpoch: s.loadEpoch + 1 })));
  expect(useStore.getState()).toMatchObject({ relA: '404', relB: null });
});

test('en valgt person, som modellen ikke kender, tæller som et tomt felt i »Sæt mig« (#820, R38-07)', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/slaegtskab');
  act(() => useStore.setState({ relA: 'findes-ikke', relB: null }));
  fireEvent.press(view.getByText(/^★ Sæt mig .* som første person$/));
  expect(useStore.getState()).toMatchObject({ relA: '101', relB: null });
});

test('personsiden har knappen, der gemmer personen (#820, R38-17)', async () => {
  const view = await vis('/person/202');
  expect(view.getByRole('button', { name: 'Gem Bertel Eksempelsen' })).toBeOnTheScreen();
});

test('»Er vi i familie?« kan findes i menuen og på startskærmen for Dit stamtræ (#820, R38-08)', async () => {
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('button', { name: /^Er vi i familie\? Sammenlign to personer/ }));
  expect(view.getPathname()).toBe('/slaegtskab');
  await act(async () => router.back());
  await act(async () => router.navigate('/'));
  await act(async () => fireEvent.press(view.getByRole('button', { name: 'Åbn menu' })));
  await act(async () => fireEvent.press(view.getByText('Er vi i familie?')));
  expect(view.getPathname()).toBe('/slaegtskab');
});

test('personsiden markerer den valgte forfar med den gemte rolle', async () => {
  useStore.setState({ model: stitrae, meId: '101', meRolle: 'forfar' });
  const view = await vis('/person/101');
  expect(view.getByText('★ Din forfar')).toBeOnTheScreen();
  expect(view.queryByText('Det er dig')).toBeNull();
});

test('Dit stamtræs valgte forbindelse påvirker hverken slægtens træ eller forskerens sammenligning', async () => {
  useStore.setState({ model: stitrae, meId: '101', relB: '505' });
  const view = await vis('/dit-stamtrae?til=202');
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
  await lukArk(view);
  await act(async () => router.navigate('/slaegt/reventlow/stamtrae?fokus=404'));
  expect(view.getByRole('button', { name: 'Gå til person. Viser Ditmer Stiborg' })).toBeOnTheScreen();
  expect(view.queryByText('JA · 3 LED')).toBeNull();
  expect(useStore.getState()).toMatchObject({ aktivtTrae: 'slaegt', focusId: '404', relB: '505' });
  expect(selectDitFokus(useStore.getState())).toBe('101');
  fireEvent.press(view.getByRole('button', { name: /^Stamtræ, tab/ }));
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
  expect(useStore.getState().traeer.slaegt.focusId).toBe('404');
});

test.each([
  ['/about', '/slaegt/reventlow'],
  ['/estates', '/slaegt/reventlow/besiddelser'],
  ['/kort', '/kort-her'],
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
  await testRouter.back('/');
});

test('q fra adressen udfylder søgefeltet', async () => {
  const view = await vis('/soeg?q=Bertel');
  expect(view.getByDisplayValue('Bertel')).toBeOnTheScreen();
});

test('Fra kan skiftes, før Til er valgt, uden at flytte træet', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  fireEvent.press(view.getByRole('button', { name: 'Fra: Alma Prøvesen. Skift' }));
  fireEvent.changeText(view.getByPlaceholderText('Søg navn…'), 'Carl');
  fireEvent.press(view.getByRole('button', { name: 'Carl Papirsen, ca. 1780–1845' }));
  expect(useStore.getState().ditStartId).toBe('303');
  expect(selectDitFokus(useStore.getState())).toBe('101');

  fireEvent.press(view.getByRole('button', { name: 'Til: vælg person' }));
  fireEvent.changeText(view.getByPlaceholderText('Søg navn…'), 'Bertel');
  fireEvent.press(view.getByRole('button', { name: 'Bertel Eksempelsen' }));
  expect(view.getByText('JA · 2 LED')).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Fra: Carl Papirsen. Skift' })).toBeOnTheScreen();
});

test('et til-link nulstiller Fra til dig', async () => {
  useStore.setState({ model: stitrae, meId: '101', ditStartId: '303' });
  const view = await vis('/dit-stamtrae?til=202');
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Fra: Alma Prøvesen. Skift' })).toBeOnTheScreen();
});

test('Gå til person flytter fokus, men ikke sammenligningens Fra', async () => {
  useStore.setState({ model: stitrae, meId: '101', senestSet: ['303'] });
  const view = await vis('/dit-stamtrae?til=202');
  await lukArk(view);
  fireEvent.press(view.getByRole('button', { name: 'Gå til person. Viser Alma Prøvesen' }));
  expect(view.getByText('Gå til person')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Senest set, Carl Papirsen, ca. 1780–1845' }));
  expect(selectDitFokus(useStore.getState())).toBe('303');
  expect(useStore.getState().ditStartId).toBeNull();
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  expect(view.getByRole('button', { name: 'Fra: Alma Prøvesen. Skift' })).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Til: Bertel Eksempelsen. Skift' })).toBeOnTheScreen();
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
});

test('Dit stamtræ skifter mellem Familie og Slægt uden linjeknapper og uden Slægtled', async () => {
  const foerste = 'slaegt:1:lineage:1:scheme:canonical';
  const anden = 'slaegt:1:lineage:2:scheme:canonical';
  useStore.setState({
    meId: '101',
    model: {
      ...stitrae,
      lineage: {
        byPerson: { '101': [foerste], '404': [anden] },
        navn: {},
        list: [
          { linje: foerste, navn: 'Prøvelinjen', count: 1, headId: '101' },
          { linje: anden, navn: 'Papirlinjen', count: 1, headId: '404' },
        ],
      },
    },
  });
  const view = await vis('/dit-stamtrae');
  for (const tekst of ['Kolonner', 'Hele slægten', 'Prøvelinjen', 'Papirlinjen']) {
    expect(view.queryByText(tekst)).toBeNull();
  }
  expect(view.queryByRole('button', { name: /Slægtled/ })).toBeNull();
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  for (const tekst of ['Hele slægten', 'Prøvelinjen', 'Papirlinjen']) {
    expect(view.queryByText(tekst)).toBeNull();
  }
  expect(view.queryByRole('button', { name: 'Til: vælg person' })).toBeNull();
  fireEvent.press(view.getByRole('tab', { name: FAMILIE }));
  expect(view.getByText('Denne generation')).toBeOnTheScreen();
});

test('Til dig går til identiteten, når fokus og Fra er to andre personer', async () => {
  useStore.setState({ model: stitrae, focusId: '303', meId: '101', ditStartId: '404' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('button', { name: 'Gå til person. Viser Carl Papirsen' }));
  fireEvent.press(view.getByRole('button', { name: '★ Til dig, Alma Prøvesen' }));
  expect(selectDitFokus(useStore.getState())).toBe('101');
  expect(useStore.getState().ditStartId).toBe('404');

  fireEvent.press(view.getByRole('button', { name: 'Gå til person. Viser Alma Prøvesen' }));
  const hjem = view.getByRole('button', { name: '★ Til dig, Du står allerede her', disabled: true });
  fireEvent.press(hjem);
  expect(view.getByText('Gå til person')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Luk' }));

  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  fireEvent.press(view.getByRole('button', { name: 'Fra: Ditmer Stiborg. Skift' }));
  const mig = view.getByRole('button', { name: '★ Mig, Alma Prøvesen' });
  expect(mig).toBeEnabled();
  fireEvent.press(mig);
  expect(useStore.getState().ditStartId).toBe('101');
  expect(selectDitFokus(useStore.getState())).toBe('101');
});

test('et til-link viser svaret, når Dit stamtræ står i Spor', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  await act(async () => router.setParams({ til: '202' }));
  expect(view.getByText('JA · 3 LED')).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Fra: Alma Prøvesen. Skift' })).toBeOnTheScreen();
});

test('Næste søskende flytter fokus, og pilen findes ikke ved enden', async () => {
  useStore.setState({ model: morTrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(view.getByText('halvsøskende')).toBeOnTheScreen();
  expect(view.getByText('1. af 2 søskende').props.accessibilityLiveRegion).toBe('polite');
  expect(view.queryByRole('button', { name: /^Forrige søskende:/ })).toBeNull();

  const naeste = view.getByRole('button', { name: 'Næste søskende: Hilda Søstersen' });
  expect(StyleSheet.flatten(naeste.props.style).position).toBe('absolute');
  fireEvent.press(naeste);
  expect(selectDitFokus(useStore.getState())).toBe('808');
  expect(view.getByText('2. af 2 søskende').props.accessibilityLiveRegion).toBe('polite');
  expect(view.getAllByText('formodet')[0]).toBeOnTheScreen();
  expect(view.queryByRole('button', { name: /^Næste søskende:/ })).toBeNull();
  fireEvent.press(view.getByRole('button', { name: 'Forrige søskende: Alma Prøvesen' }));
  expect(selectDitFokus(useStore.getState())).toBe('101');
});

test('enebarn har ingen søskendepile', async () => {
  useStore.setState({ model: stitrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(view.getByText('Denne generation')).toBeOnTheScreen();
  expect(view.queryByRole('button', { name: /^(Forrige|Næste) søskende/ })).toBeNull();
});

test('formodet barn ses og læses op', async () => {
  useStore.setState({ model: morTrae, focusId: '303', meId: '101' });
  const view = await vis('/dit-stamtrae');
  const kort = view.getByRole('button', { name: 'Hilda Søstersen, formodet' });
  expect(within(kort).getByText('formodet')).toBeOnTheScreen();
});

test('børnepilen ruller én kortposition og giver det sidste kort VoiceOver-fokus', async () => {
  const navne = ['Agnes Kladdesen', 'Bastian Kladdesen', 'Clara Kladdesen', 'Dan Kladdesen'];
  const boern = navne.map((name, i) => ({ ...model.byId['101'], id: String(911 + i), name, born: 1800 + i }));
  const flok = buildModel({
    persons: [morTrae.byId['303'], morTrae.byId['606'], ...boern],
    unions: [{ id: 'u1', p1: '303', p2: '606', p2_name: null, year: null }],
    parentChild: boern.flatMap(({ id: child }) => ['303', '606'].map((parent) => ({ child, parent, union: 'u1' }))),
  });
  // React Native eksponerer funktionen via en getter, som Jest skal spionere på.
  const native = jest.requireActual<{ findNodeHandle: unknown }>('react-native');
  const findNodeHandle = jest.fn().mockReturnValue(421);
  const findHandle = jest.spyOn(native, 'findNodeHandle', 'get').mockReturnValue(findNodeHandle);
  const voiceOver = jest.spyOn(AccessibilityInfo, 'setAccessibilityFocus').mockImplementation(() => {});
  const scrollTo = jest.spyOn(ScrollView.prototype, 'scrollTo');
  voiceOver.mockClear();
  scrollTo.mockClear();
  try {
    useStore.setState({ model: flok, focusId: '303', meId: '303' });
    const view = await vis('/dit-stamtrae');
    const raekke = view.UNSAFE_getAllByType(ScrollView).find((rul) => rul.props.horizontal
      && within(rul).queryByText(navne[0]));
    expect(raekke).toBeDefined();
    fireEvent(raekke!, 'layout', { nativeEvent: { layout: { x: 0, y: 0, width: 284, height: 110 } } });
    fireEvent(raekke!, 'contentSizeChange', 608, 110);
    fireEvent(view.getByText(navne[0]), 'layout', { nativeEvent: { layout: { x: 16, y: 0, width: 138, height: 104 } } });
    fireEvent.scroll(raekke!, { nativeEvent: { contentOffset: { x: 178, y: 0 } } });

    fireEvent.press(view.getByRole('button', { name: 'Flere børn' }));
    expect(scrollTo).toHaveBeenLastCalledWith({ x: 324, animated: false });
    expect(view.queryByRole('button', { name: 'Flere børn' })).toBeNull();
    expect(view.getByRole('button', { name: 'Forrige børn' })).toBeOnTheScreen();
    expect(selectDitFokus(useStore.getState())).toBe('303');
    await act(async () => { jest.advanceTimersByTime(20); });
    expect(findNodeHandle).toHaveBeenCalledWith(expect.objectContaining({
      props: expect.objectContaining({ accessibilityLabel: 'Dan Kladdesen' }),
    }));
    expect(voiceOver.mock.calls).toEqual([[421]]);
  } finally {
    findHandle.mockRestore();
    voiceOver.mockClear();
    voiceOver.mockRestore();
    scrollTo.mockClear();
    scrollTo.mockRestore();
  }
});

test('tom tilstand i alle visninger lader læseren søge efter en person', async () => {
  useStore.setState({ model: stitrae, focusId: null, anchorId: '101', meId: '101' });
  const view = await vis('/dit-stamtrae');
  for (const knap of [FAMILIE, SLAEGT]) {
    fireEvent.press(view.getByRole('tab', { name: knap }));
    expect(view.queryByText('Vælg en person med »Gå til person«.')).toBeNull();
    fireEvent.press(view.getByRole('button', { name: 'Søg efter en person' }));
    expect(view.getByText('Gå til person')).toBeOnTheScreen();
    fireEvent.press(view.getByRole('button', { name: 'Luk' }));
  }
});

test('Task 9: Dit stamtræ i kopi-venteposition viser ventetekst og prøv igen ved fejl', async () => {
  const genhentFrisk = jest.fn().mockResolvedValue(undefined);
  useStore.setState({
    source: 'cache', ditVenter: true, friskFejl: false, kopiSkrevet: new Date(2091, 2, 3, 10).getTime(),
    meId: '101', genhentFrisk,
  });
  const view = await vis('/dit-stamtrae');
  expect(view.getByText('Henter dit træ …')).toBeTruthy();
  expect(within(view.getByTestId('dit-venter')).UNSAFE_getByType(ActivityIndicator)).toBeTruthy();
  expect(view.queryByTestId('visningslag-familie')).toBeNull();

  act(() => useStore.setState({ friskFejl: true }));
  expect(view.queryByText('Henter dit træ …')).toBeNull();
  const venteomraade = within(view.getByTestId('dit-venter'));
  expect(venteomraade.getByText('Dit træ kan ikke vises uden forbindelse')).toBeTruthy();
  expect(venteomraade.UNSAFE_queryByType(ActivityIndicator)).toBeNull();
  fireEvent.press(venteomraade.getByRole('button', { name: 'Prøv igen' }));
  expect(genhentFrisk).toHaveBeenCalledTimes(1);

  act(() => useStore.setState({ source: 'live', ditVenter: false, friskFejl: false, fornyetEpoch: 1 }));
  expect(view.queryByTestId('dit-venter')).toBeNull();
  expect(view.getByTestId('visningslag-familie')).toBeTruthy();
});

test('Task 9: Slægtens stamtræ vises, selv når Dit stamtræ er i kopi-venteposition', async () => {
  useStore.setState({ source: 'cache', ditVenter: true });
  const view = await vis('/slaegt/reventlow/stamtrae');
  expect(view.queryByText('Henter dit træ …')).toBeNull();
  expect(view.getByText('Aarbogen')).toBeTruthy();
});

test('Dit stamtræ uden personer viser det i begge visninger', async () => {
  useStore.setState({ model: buildModel({ persons: [], unions: [], parentChild: [] }), focusId: null });
  const view = await vis('/dit-stamtrae');
  for (const knap of [FAMILIE, SLAEGT]) {
    fireEvent.press(view.getByRole('tab', { name: knap }));
    expect(view.getByText('Ingen personer tilgængelige')).toBeOnTheScreen();
    expect(view.queryByRole('button', { name: 'Søg efter en person' })).toBeNull();
  }
});

test('Slægtens stamtræ uden personer viser det uden skifter og knap', async () => {
  useStore.setState({ model: buildModel({ persons: [], unions: [], parentChild: [] }), focusId: null });
  const view = await vis('/slaegt/reventlow/stamtrae');
  expect(view.getByText('Ingen personer tilgængelige')).toBeOnTheScreen();
  expect(view.queryByRole('button', { name: 'Søg efter en person' })).toBeNull();
  expect(view.queryByTestId('skifter-faner')).toBeNull();
  expect(view.queryByRole('button', { name: SLAEGTSKAB })).toBeNull();
});

test('børnerækken hedder »Børn« uden pyntepil', async () => {
  useStore.setState({ model: morTrae, focusId: '303', meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(view.getByText('Børn')).toBeOnTheScreen();
  expect(view.queryByText('Børn og grene')).toBeNull();
  expect(view.getByText('Med Frida Moderen')).toBeOnTheScreen();
  expect(view.getByText('Med Ida Andenborg')).toBeOnTheScreen();
  expect(view.queryByText('Børn & grene ▾')).toBeNull();
  expect(view.queryByRole('button', { name: 'Næste barn' })).toBeNull();
});

// #718: ingen særskilt »Åbn profil«-knap i Familier; kortet i fokus er knappen og viser »›«, som på forsiden.
test('Familie bruger mindst 11 px, og kortet i fokus er selv knappen til profilen', async () => {
  useStore.setState({ meId: '101' });
  const view = await vis('/dit-stamtrae');
  expect(StyleSheet.flatten(view.getByText('I FOKUS').props.style).fontSize).toBeGreaterThanOrEqual(11);
  expect(view.queryByText('Åbn profil ›')).toBeNull();
  expect(view.getByTestId('fokus-aabn-profil', { includeHiddenElements: true })).toHaveTextContent('›');
  const kort = view.getByHintText('Åbner profilen');
  expect(kort.props.accessibilityRole).toBe('button');
  expect(within(kort).getByText('Alma Prøvesen')).toBeOnTheScreen();
  fireEvent(kort, 'accessibilityTap');
  expect(view.getPathname()).toBe('/person/101');
});

// R38-32: et tryk på et kort i en anden generation gjorde intet.
test('Generationer: et tryk på et kort to generationer oppe flytter visningen og vælger personen', async () => {
  useStore.setState({ model: kusineTrae, meId: '101' });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  act(() => useStore.getState().setFocus('606'));
  sporLayout(view);
  const { snapPath, snapDepth } = useStore.getState();
  expect(snapPath[snapDepth]).toBe('606');
  // Ned: datteren Alma i rækken under fokus.
  fireEvent.press(within(view.getByTestId('generationer-gitter')).getByRole('button', { name: /Alma Prøvesen/ }));
  expect(useStore.getState().focusId).toBe('101');
  const { snapPath: sti, snapDepth: dybde } = useStore.getState();
  expect(sti[dybde]).toBe('101');
  // Op: Gorm står to generationer over Alma, uden for forælderrækken.
  fireEvent.press(within(view.getByTestId('generationer-gitter')).getByRole('button', { name: /Gorm Morfarsen/ }));
  expect(useStore.getState().focusId).toBe('707');
});

test('Generationer: et tryk på moster ved siden af mor flytter visningen til hende', async () => {
  useStore.setState({ model: kusineTrae, meId: '101', foraeldreValg: { '101': '606' } });
  const view = await vis('/dit-stamtrae');
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  act(() => useStore.getState().setFocus('101'));
  act(() => useStore.getState().vaelgForaelder('101', '606'));
  sporLayout(view);
  const side = view.getByTestId('foraelder-side-606');
  fireEvent.press(within(side).getByRole('button', { name: /Ida Andenborg/ }));
  expect(useStore.getState().focusId).toBe('909');
});

test('direkte link til en person venter på data i stedet for at melde »ikke fundet« (#820, lav 7)', async () => {
  useStore.setState({ status: 'loading', model: null });
  const view = await vis('/person/101');
  expect(view.getByText('Henter slægtsdata…')).toBeOnTheScreen();
  expect(view.queryByText('Personen blev ikke fundet.')).toBeNull();
  await act(async () => useStore.setState({ status: 'ready', model }));
  expect(view.getAllByText('Alma Prøvesen').length).toBeGreaterThan(0);
  await act(async () => router.push('/person/findes-ikke'));
  expect(view.getByText('Personen blev ikke fundet.')).toBeOnTheScreen();
});

test('en ukendt adresse forklares på dansk og fører til forsiden (#820, lav 7)', async () => {
  const view = await vis('/findes/slet/ikke');
  expect(view.getByText('Siden findes ikke')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Gå til forsiden' }));
  expect(view.getPathname()).toBe('/');
  expect(router.canGoBack()).toBe(false); // ingen ekstra forside bag forsiden, når man trykker Tilbage på Android
});

test('alle hverv kan foldes ud på personsiden (#820, lav 5)', async () => {
  const hverv = Array.from({ length: 12 }, (_, i) => ({ label: `Prøvehverv ${i + 1}`, period: '', rolle: 'embede', _y: i }));
  const aux = { ...buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] }), officesBy: { 101: hverv } };
  useStore.setState({ aux: aux as unknown as ReturnType<typeof useStore.getState>['aux'] });
  const view = await vis('/person/101');
  expect(view.queryByText('Prøvehverv 12')).toBeNull();
  fireEvent.press(view.getByRole('button', { name: 'Vis alle 12 hverv' }));
  expect(view.getByText('Prøvehverv 12')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: 'Vis færre hverv' }));
  expect(view.queryByText('Prøvehverv 12')).toBeNull();
});

describe('flere slægter (opdigtede)', () => {
  const linjeRaekker = [
    { id: 10, source_id: 5, kode: null, navn: 'Reventlow', slaegt_id: 1, slaegtsnavn: 'Reventlow' },
    { id: 11, source_id: 5, kode: 'I', navn: 'Den gamle linje', slaegt_id: 1, parent_lineage_id: 10 },
    { id: 20, source_id: 6, kode: null, navn: 'Ask', slaegt_id: 2, slaegtsnavn: 'Ask' },
    { id: 21, source_id: 6, kode: 'S9', navn: 'Ask', slaegt_id: 2, parent_lineage_id: 20 },
  ] as unknown as RawLineageContext[];
  const ext = [{ person_id: '101', source_id: 5, linje: 'I', nr: 1 }, { person_id: '202', source_id: 6, linje: 'S9', nr: 1 }] as unknown as RawExtId[];
  const raa = { ...model, lineage: buildLineage(ext, linjeRaekker), slaegtsnavne: slaegtsnavnePrSlaegt(linjeRaekker) };
  const saet = (status: string, rolle: 'medlem' | 'redaktion') => {
    const slaegter = [{ id: 1, slug: 'reventlow', navn: 'Reventlow', status: 'active' }, { id: 2, slug: 'ask', navn: 'Ask', status }];
    // Bogens henvisning, som både den friske indlæsning og telefonens kopi har den i aux.
    const sourcesBy = { 202: [{ work: 'Prøvebog', ref: 'Ask, nr. 1', kort: 'S9, nr. 1', udenLinje: 'nr. 1', linjeNavn: 'Ask', personId: '202', sourceId: '6', lineageId: '21' }] };
    const aux = buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [], slaegter, bogKilder: sourcesBy });
    useStore.setState({ rolle, aux, ...slaegtslag({ ...raa, sourcesBy }, aux, rolle) });
  };

  test('skjult og gæst: siden findes ikke, og slægten nævnes hverken i arket eller på personen', async () => {
    saet('inactive', 'medlem');
    const view = await vis('/slaegt/ask');
    expect(view.getByText('Slægten findes ikke her')).toBeOnTheScreen();
    await act(async () => router.push('/slaegter'));
    expect(view.getByRole('button', { name: 'Reventlow' })).toBeOnTheScreen();
    expect(view.queryByRole('button', { name: /Ask/ })).toBeNull();
    await act(async () => router.push('/person/202'));
    expect(view.queryByText(/\bAsk\b|S9/)).toBeNull();
    await act(async () => useStore.setState({ source: 'cache' })); // telefonens kopi har samme aux
    expect(view.queryByText(/\bAsk\b|S9/)).toBeNull();
  }, 30_000);

  test('skjult og redaktør: mærket »Ikke udgivet« i arket, på slægtens side og på personen', async () => {
    saet('inactive', 'redaktion');
    const view = await vis('/slaegter');
    fireEvent.press(view.getByRole('button', { name: 'Ask, ikke udgivet' }));
    expect(view.getPathname()).toBe('/slaegt/ask');
    expect(view.getByText('1 person')).toBeOnTheScreen(); // den eneste linje er slægten selv og tælles ikke
    expect(view.getAllByText('Ikke udgivet').length).toBeGreaterThan(0);
    await act(async () => router.push('/person/202'));
    expect(view.getByRole('link', { name: 'Slægten Ask' })).toBeOnTheScreen();
  }, 30_000);

  test('»Søg i Ask« vælger slægten i søgningen; den kan tages af igen, og linket virker også anden gang', async () => {
    saet('historical', 'medlem');
    const view = await vis('/slaegt/ask');
    for (let gang = 0; gang < 2; gang++) {
      await act(async () => fireEvent.press(view.getByRole('link', { name: 'Søg i Ask ›' })));
      expect(view.getPathname()).toBe('/soeg');
      expect(view.getByText('1 person')).toBeOnTheScreen();
      expect(view.getByText('Bertel Eksempelsen')).toBeOnTheScreen();
      await act(async () => fireEvent.press(view.getByRole('button', { name: 'Fjern Ask' })));
      expect(view.queryByRole('button', { name: 'Fjern Ask' })).toBeNull();
      await act(async () => router.push('/slaegt/ask'));
    }
  }, 30_000);

  test('søgningen: slægten står øverst, og linjerne kan først vælges, når netop én slægt er valgt', async () => {
    saet('historical', 'medlem');
    const view = await vis('/soeg?q=Reventlow');
    expect(view.getByText(/^1 slægt/)).toBeOnTheScreen();
    await act(async () => fireEvent.press(view.getByRole('button', { name: /^Afgræns/ })));
    expect(view.queryByRole('button', { name: 'Den gamle linje' })).toBeNull();
    await act(async () => fireEvent.press(view.getByRole('button', { name: 'Reventlow' })));
    expect(view.getByRole('button', { name: 'Den gamle linje' })).toBeOnTheScreen();
    await act(async () => fireEvent.press(view.getByRole('button', { name: 'Ask' })));
    expect(view.queryByRole('button', { name: 'Den gamle linje' })).toBeNull();
    await act(async () => fireEvent.press(view.getByRole('button', { name: 'Alle slægter' })));
    await act(async () => fireEvent.press(view.getByRole('link', { name: 'Reventlow' })));
    expect(view.getPathname()).toBe('/slaegt/reventlow');
  }, 30_000);

  test.each([['uden linje', true], ['uden feltet (ældre database eller kopi)', false]])('et medlem af slægten %s: navn og våben på personen, og personen på slægtens side', async (_navn, medFelt) => {
    const slaegter = [{ id: 1, slug: 'reventlow', navn: 'Reventlow', status: 'active' }, { id: 2, slug: 'ask', navn: 'Ask', status: 'historical' }];
    const aux = buildAux({
      sources: [], relations: [], estates: [], orgs: [], slaegter, media: [{ id: 32, slags: 'våben', storage_path: 'ask.png' }] as never,
      mediaRelations: [{ subjekt_type: 'media', subjekt_id: 32, objekt_type: 'coat_of_arms', objekt_id: 3, rolle: 'afbildet', periode_raw: null, kvalifikator: { maerke: true } }] as never,
      arms: [{ id: 3, blasonering: 'Tre askeblade', note: '' }],
      vaabenRelationer: [{ subjekt_type: 'slaegt', subjekt_id: 2, objekt_type: 'coat_of_arms', objekt_id: 3, rolle: 'vaaben' }],
    });
    const lineage = medMedlemmerUdenLinje(buildLineage(ext.slice(0, 1), linjeRaekker), medFelt ? [{ person_id: 202, slaegt_id: 2 }] : undefined);
    useStore.setState({ rolle: 'medlem', aux, ...slaegtslag({ ...raa, lineage }, aux, 'medlem') });
    const view = await vis('/person/202');
    const maerke = view.queryByRole('link', { name: 'Slægten Ask' });
    if (!medFelt) { expect(maerke).toBeNull(); return; }
    expect(maerke).toBeOnTheScreen();
    expect(within(maerke!).UNSAFE_queryAllByProps({ uri: 'https://img.invalid/ask.png' }).length).toBeGreaterThan(0);
    await act(async () => router.push('/slaegt/ask'));
    expect(view.getByText('1 person')).toBeOnTheScreen(); // ingen linjer tælles
  }, 30_000);

  test('en uddød slægt får et dødskors på sin egen side, i slægtslisten og på Hjem, og kun den', async () => {
    saet('historical', 'medlem');
    useStore.setState({ slaegter: useStore.getState().slaegter.map((s) => (s.slug === 'ask' ? { ...s, slug: 'revenfeld', navn: 'Revenfeld' } : s)) });
    const kors = () => view.queryAllByTestId('doedskors', { includeHiddenElements: true }).length; // skjult for skærmlæsere; navnet siger det
    const view = await vis('/slaegt/reventlow'); // først: den forrige side bliver liggende bagved
    expect(view.getByRole('header', { name: 'Reventlow' })).toBeOnTheScreen();
    const foer = kors(); // slægtsvælgeren og Hjem ligger bagved og har allerede korset
    await act(async () => router.push('/slaegt/revenfeld'));
    expect(view.getByRole('header', { name: 'Revenfeld, uddød slægt' })).toBeOnTheScreen();
    expect(kors()).toBe(foer + 1);
    await act(async () => router.push('/slaegter'));
    expect(view.getByRole('button', { name: 'Revenfeld, uddød slægt' })).toBeOnTheScreen();
    expect(view.getByRole('button', { name: 'Reventlow' })).toBeOnTheScreen();
    await act(async () => router.push('/'));
    expect(view.getByRole('link', { name: 'Revenfeld, uddød slægt' })).toBeOnTheScreen();
  }, 30_000);

  test('udgivet: Aarbogen starter hos slægtens egen stamfader og skifter med slægten', async () => {
    saet('historical', 'medlem');
    const view = await vis('/slaegt/ask/stamtrae');
    expect(useStore.getState().focusId).toBe('202');
    expect(view.queryByText('Reventlow · Den gamle linje')).toBeNull();
    await act(async () => router.push('/slaegt/reventlow/stamtrae'));
    expect(useStore.getState().focusId).toBe('101');
    expect(view.getByText('Den gamle linje')).toBeOnTheScreen();
    await act(async () => router.back());
    expect(useStore.getState().focusId).toBe('202');
  }, 30_000);

  test('Aarbogen stopper ved den indgiftede, »Hendes slægt« åbner hendes træ, og tilbage husker hende (#792)', async () => {
    const P = (id: string, name: string, koen: 'mand' | 'kvinde') => ({ id, name, born: null, died: null, years: '', title: '', bio: '', privat: false, koen });
    const bygget = buildModel({
      persons: [P('701', 'Søn Prøve', 'mand'), P('702', 'Far Prøve', 'mand'), P('703', 'Mor Ask', 'kvinde'), P('704', 'Farfar Prøve', 'mand'), P('705', 'Morfar Ask', 'mand')],
      unions: [{ id: 'u1', p1: '702', p2: '703', p2_name: null, year: null }],
      parentChild: [{ child: '701', parent: '702', union: 'u1' }, { child: '701', parent: '703', union: 'u1' }, { child: '702', parent: '704', union: 'u2' }, { child: '703', parent: '705', union: 'u3' }],
    });
    const koder = { 701: [5, 'I'], 702: [5, 'I'], 704: [5, 'I'], 703: [6, 'S9'], 705: [6, 'S9'] } as Record<string, [number, string]>;
    const udgaver = Object.entries(koder).map(([person_id, [source_id, linje]], i) => ({ person_id, source_id, linje, nr: i + 1 })) as unknown as RawExtId[];
    saet('historical', 'medlem');
    await act(async () => useStore.setState({ model: { ...bygget, lineage: buildLineage(udgaver, linjeRaekker), slaegtsnavne: slaegtsnavnePrSlaegt(linjeRaekker) } as Model }));
    const view = await vis('/slaegt/reventlow/stamtrae?fokus=701');
    await act(async () => fireEvent.press(view.getByText('Mor Ask')));
    expect(view.queryByText('Morfar Ask')).toBeNull();
    await act(async () => fireEvent.press(view.getByRole('link', { name: 'Hendes slægt: Ask ›' })));
    expect(view.getPathname()).toBe('/slaegt/ask/stamtrae');
    expect(useStore.getState()).toMatchObject({ slaegtTraeSlug: 'ask', focusId: '703', anchorId: '703' });
    expect(view.getByText('Morfar Ask')).toBeOnTheScreen();
    await act(async () => router.back());
    expect(view.getPathname()).toBe('/slaegt/reventlow/stamtrae');
    expect(useStore.getState()).toMatchObject({ slaegtTraeSlug: 'reventlow', focusId: '703', anchorId: '703' });
    expect(view.queryByText('Morfar Ask')).toBeNull();
  }, 30_000);

  test('mens data hentes, er en anden slægt ikke »ukendt«, og den nævnes ikke', async () => {
    useStore.setState({ status: 'loading', model: null });
    const view = await vis('/slaegt/ask');
    expect(view.queryByText('Slægten findes ikke her')).toBeNull();
    expect(view.queryByText(/\bAsk\b/)).toBeNull();
    await act(async () => saet('historical', 'medlem'));
    await act(async () => useStore.setState({ status: 'ready' }));
    expect(view.getByRole('header', { name: 'Ask' })).toBeOnTheScreen();
  }, 30_000);

  test('en slægt uden præsensliste viser ikke Reventlows, heller ikke på en direkte adresse', async () => {
    saet('inactive', 'redaktion');
    const view = await vis('/slaegt/ask/praesens');
    expect(view.getByText('Slægten har ingen præsensliste.')).toBeOnTheScreen();
  }, 30_000);

  test('gemt kopi uden slægten: vent på de friske data, før den kaldes ukendt', async () => {
    saet('inactive', 'medlem');
    useStore.setState({ source: 'cache', friskFejl: false });
    const view = await vis('/slaegt/ask');
    expect(view.queryByText('Slægten findes ikke her')).toBeNull();
    await act(async () => useStore.setState({ friskFejl: true }));
    expect(view.getByText('Slægten findes ikke her')).toBeOnTheScreen();
  }, 30_000);

  test('skjult og gæst: et våben, der kun hører til den skjulte slægt, står ikke hos Reventlow', async () => {
    saet('inactive', 'medlem');
    const aux = buildAux({
      sources: [], relations: [], estates: [], orgs: [], media: [],
      arms: [{ id: 3, blasonering: 'Tre askeblade', note: '' }],
      slaegter: [{ id: 1, slug: 'reventlow', navn: 'Reventlow', status: 'active' }, { id: 2, slug: 'ask', navn: 'Ask', status: 'inactive' }],
      vaabenRelationer: [{ subjekt_type: 'slaegt', subjekt_id: 2, objekt_type: 'coat_of_arms', objekt_id: 3, rolle: 'vaaben' }],
    });
    useStore.setState({ aux });
    const view = await vis('/slaegt/reventlow/vaaben');
    expect(view.queryByText(/askeblade/)).toBeNull();
  }, 30_000);
});
