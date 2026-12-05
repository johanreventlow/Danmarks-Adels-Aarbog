import { act, fireEvent, render, screen, within } from '@testing-library/react-native';
import { buildModel, EMPTY_GEO, type GeoPoint } from '@daa/core';
import type { ComponentProps } from 'react';
import { BackHandler, StyleSheet } from 'react-native';
import KortSkaerm from '../../components/KortSkaerm';
import type { DaaKort, DaaKortRef } from '../../components/kort/DaaKort';
import { DANMARK_BBOX, KLYNGE_LOFT_ZOOM } from '../../components/kort/daaKortProtokol';
import { AabnMenu } from '../../components/TabTopBar';
import { buildAux } from '../../data/buildAux';
import { stedsnoegle } from '../../data/kort';
import { useMinPlacering } from '../../hooks/useMinPlacering';
import { useStore } from '../../store/useStore';
import { Colors, Radius, Space } from '../../theme/tokens';

const mockFlyvTil = jest.fn<void, Parameters<DaaKortRef['flyvTil']>>();
const mockVisUdsnit = jest.fn<void, Parameters<DaaKortRef['visUdsnit']>>();
let mockKort: ComponentProps<typeof DaaKort>;

jest.mock('../../components/kort/DaaKort', () => {
  const React = jest.requireActual('react');
  const { View } = jest.requireActual('react-native');
  return {
    DaaKort: React.forwardRef((props: ComponentProps<typeof DaaKort>, ref: React.ForwardedRef<DaaKortRef>) => {
      mockKort = props;
      React.useImperativeHandle(ref, () => ({ flyvTil: mockFlyvTil, visUdsnit: mockVisUdsnit }));
      return <View testID="grundkort" />;
    }),
  };
});
jest.mock('../../hooks/useMinPlacering', () => ({ useMinPlacering: jest.fn() }));
jest.mock('../../navigation/BogmaerkerProvider', () => ({ useFaellesBogmaerker: () => ({ count: 3 }) }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
jest.mock('../../lib/auth', () => ({ signOut: async () => undefined }));
jest.mock('@expo/vector-icons', () => ({ Ionicons: () => null }));
jest.mock('react-native-webview', () => ({ WebView: () => null }));
jest.mock('react-native-safe-area-context', () => ({ useSafeAreaInsets: () => ({ top: 24, left: 0, right: 9, bottom: 0 }) }));
const mockPush = jest.fn();
jest.mock('expo-router', () => ({
  useRouter: () => ({ push: mockPush, canGoBack: () => false }),
  useFocusEffect: jest.requireActual('react').useEffect,
}));
jest.mock('react-native-reanimated', () => ({
  __esModule: true,
  default: { View: jest.requireActual('react-native').View, createAnimatedComponent: (component: unknown) => component },
  useSharedValue: (initial: number) => {
    const React = jest.requireActual('react');
    const value = React.useRef(initial);
    return React.useMemo(() => ({
      get: () => value.current,
      set: (px: number) => { value.current = px; },
    }), [value]);
  },
  useAnimatedStyle: (read: () => object) => read(),
  withSpring: (px: number, _options: object, end: (finished: boolean) => void) => {
    end(true);
    return px;
  },
}));
jest.mock('react-native-gesture-handler', () => ({
  ...jest.requireActual('react-native-gesture-handler'),
  GestureDetector: ({ children }: { children: React.ReactNode }) => {
    const { View } = jest.requireActual('react-native');
    return <View testID="arkets-trækområde">{children}</View>;
  },
}));
jest.mock('react-native-worklets', () => ({ scheduleOnRN: (fn: (arg: unknown) => void, arg: unknown) => fn(arg) }));

const foedsel: GeoPoint = {
  placeId: 'by', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: '1',
  estateId: null, unionId: null, year: 2000, stedType: 'by', omtrentlig: false, laantFra: null,
};
const gods: GeoPoint = {
  ...foedsel, placeId: 'gaard', navn: 'Prøvegård', kind: 'estate', estateId: 'gods', personId: null, year: null,
};
const kirke: GeoPoint = {
  ...foedsel, placeId: 'kirke', navn: 'Prøvekirke', kind: 'dåb', year: null, omtrentlig: true, laantFra: 'Prøvesogn',
};
const eng: GeoPoint = { ...foedsel, placeId: 'eng', navn: 'Prøveeng', lat: 55.06 };
const model = buildModel({
  persons: [
    { id: '1', name: 'Liv Prøvesen', born: 2000, died: null, years: '', title: '', bio: '', privat: false },
    { id: '2', name: 'Eigil Eksempelsen', born: 1790, died: 1850, years: '', title: '', bio: '', privat: false },
  ],
  unions: [], parentChild: [],
});
const periode = '(1814–23, i fællesskab)';
const aux = {
  ...buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] }),
  ownersByEstate: { gods: [{ personId: '2', periodeRaw: periode, period: periode, _y: 1814 }] },
};
const find = jest.fn(async () => {});
const genhentGeo = jest.fn(async () => {});
const aabnMenu = jest.fn();
const hoejde = () => screen.getByLabelText('Arkets højde').props.accessibilityValue.text;
const lokalPlacering = { tilstand: 'klar', lat: 54.955, lon: 10, noejagtighedM: 20, omtrentlig: false } as const;

function placering(vaerdi: ReturnType<typeof useMinPlacering>['placering'], harTilladelse = false) {
  jest.mocked(useMinPlacering).mockReturnValue({ placering: vaerdi, harTilladelse, find });
}

beforeEach(() => {
  jest.clearAllMocks();
  placering({ tilstand: 'ukendt' });
  useStore.setState({
    ...useStore.getInitialState(), status: 'ready', source: 'live', model, aux,
    geo: { ...EMPTY_GEO, points: [foedsel, gods, kirke, eng] }, geoLoaded: true,
    load: async () => {}, genhentGeo,
  }, true);
});

afterEach(() => jest.restoreAllMocks());

test('viser placeringstilbud og steder i kortudsnittet, som følger kortets bevægelser', () => {
  render(<KortSkaerm fane />);
  expect(screen.getByText('Vis steder nær mig')).toBeOnTheScreen();
  expect(screen.getByText('Steder i udsnittet')).toBeOnTheScreen();
  expect(screen.getByText('Prøvegård')).toBeOnTheScreen();
  expect(mockKort.bundPadding).toBe(150);
  act(() => mockKort.onUdsnitAendret([9, 55.05, 11, 55.07], 12, false));
  expect(screen.queryByText('Prøvegård')).toBeNull();
  expect(screen.getByText('Prøveeng')).toBeOnTheScreen();
  expect(find).not.toHaveBeenCalled();
});

test('viser ingen steder i nærheden i udlandet og kan gå tilbage til Danmarksudsnittets liste', () => {
  placering({ ...lokalPlacering, lat: 53.15 }, true);
  render(<KortSkaerm fane />);
  expect(screen.getByText('Ingen steder fra Aarbogen inden for 50 km')).toBeOnTheScreen();
  expect(screen.getByText('Vis Danmark')).toBeOnTheScreen();
  expect(mockFlyvTil).not.toHaveBeenCalled();
  expect(mockVisUdsnit).toHaveBeenCalledTimes(1);
  mockVisUdsnit.mockClear();
  fireEvent.press(screen.getByRole('button', { name: 'Vis Danmark' }));
  expect(mockVisUdsnit).toHaveBeenCalledTimes(1);
  expect(screen.getByText('Steder i udsnittet')).toBeOnTheScreen();
});

test('åbner stedets ark i halv højde med ejere, bogens periode og begivenheder og lukker med ×', () => {
  render(<KortSkaerm fane />);
  act(() => mockKort.onStedTryk(stedsnoegle(gods)));
  expect(hoejde()).toBe('halv');
  expect(mockKort.bundPadding).toBeGreaterThan(150);
  expect(mockKort.valgt).toBe(stedsnoegle(gods));
  expect(mockFlyvTil).toHaveBeenLastCalledWith(gods.lat, gods.lon);
  expect(screen.getByRole('button', { name: 'Vis vej' })).toBeOnTheScreen();
  expect(screen.getByRole('header', { name: 'Prøvegård' })).toBeOnTheScreen();
  expect(screen.getByText('1 ejer i Aarbogen')).toBeOnTheScreen();
  expect(screen.getByText(periode)).toBeOnTheScreen();
  expect(screen.getByText('Liv Prøvesen')).toBeOnTheScreen();
  expect(screen.getByText('født 2000')).toBeOnTheScreen();
  expect(screen.getByText('døbt')).toBeOnTheScreen();
  expect(screen.getByText('Omtrentlig placering — ved Prøvesogn')).toBeOnTheScreen();
  fireEvent.press(screen.getByRole('button', { name: 'Luk valgt sted' }));
  expect(hoejde()).toBe('lille');
  expect(mockKort.valgt).toBeNull();
  expect(screen.getByText('Steder i udsnittet')).toBeOnTheScreen();
});

test('stedets lukkeknap har en synlig trykflade på mindst 44 pt og sin egen række', () => {
  render(<KortSkaerm fane />);
  act(() => mockKort.onStedTryk(stedsnoegle(gods)));
  const luk = screen.getByRole('button', { name: 'Luk valgt sted' });
  const visVej = screen.getByRole('button', { name: 'Vis vej' });
  const raekke = (knap: typeof luk) => {
    let parent = knap.parent;
    while (parent && typeof parent.type !== 'string') parent = parent.parent;
    return parent!;
  };
  const stil = StyleSheet.flatten(luk.props.style);
  expect(stil.width ?? stil.minWidth).toBeGreaterThanOrEqual(44);
  expect(stil.height ?? stil.minHeight).toBeGreaterThanOrEqual(44);
  expect(luk).toHaveStyle({ borderRadius: Radius.round, backgroundColor: Colors.surfaceSunken });
  expect(within(raekke(luk)).getByRole('header', { name: 'Prøvegård' })).toBeOnTheScreen();
  expect(within(raekke(luk)).queryByRole('button', { name: 'Vis vej' })).toBeNull();
  expect(raekke(visVej)).toHaveStyle({ marginTop: Space[3] });
  expect(visVej).toHaveStyle({ alignSelf: 'flex-start', backgroundColor: Colors.bordeaux });
});

test('listeoverskriften og det valgte steds overskrift kan bruges til at trække arket', () => {
  render(<KortSkaerm fane />);
  const traekomraade = () => within(screen.getByTestId('arkets-trækområde'));
  expect(traekomraade().getByRole('header', { name: 'Steder i udsnittet' })).toBeOnTheScreen();
  act(() => mockKort.onStedTryk(stedsnoegle(gods)));
  expect(traekomraade().getByRole('header', { name: 'Prøvegård' })).toBeOnTheScreen();
  expect(traekomraade().queryByText('Begivenheder her')).toBeNull();
});

test('åbner et sted på kortet i halv højde fra et skjult ark', () => {
  render(<KortSkaerm fane />);
  fireEvent(screen.getByLabelText('Arkets højde'), 'accessibilityAction', { nativeEvent: { actionName: 'decrement' } });
  expect(hoejde()).toBe('skjult');
  expect(screen.queryByText('Steder i udsnittet')).toBeNull();
  fireEvent.press(screen.getByRole('button', { name: 'Min placering' }));
  expect(hoejde()).toBe('skjult');
  act(() => mockKort.onStedTryk(stedsnoegle(gods)));
  expect(hoejde()).toBe('halv');
  expect(screen.getByRole('header', { name: 'Prøvegård' })).toBeOnTheScreen();
});

test('viser klyngens to steder og åbner stedet ved tryk på en række', () => {
  render(<KortSkaerm fane />);
  act(() => mockKort.onKlyngeTryk([stedsnoegle(gods), stedsnoegle(eng)]));
  expect(screen.getByText('Steder i klyngen')).toBeOnTheScreen();
  expect(screen.getByText('Prøvegård')).toBeOnTheScreen();
  expect(screen.getByText('Prøveeng')).toBeOnTheScreen();
  fireEvent.press(screen.getByRole('button', { name: /Prøveeng/ }));
  expect(mockKort.valgt).toBe(stedsnoegle(eng));
  expect(mockFlyvTil).toHaveBeenLastCalledWith(eng.lat, eng.lon, KLYNGE_LOFT_ZOOM);
});

test('fjerner den levende person fra ark og kort ved logud og genåbner ikke valget med et offentligt sted', async () => {
  useStore.setState({
    session: { user: { id: 'testredaktoer' } } as ReturnType<typeof useStore.getState>['session'],
    rolle: 'redaktion', modelIdentitet: 'testredaktoer:redaktion',
  });
  render(<KortSkaerm fane />);
  act(() => mockKort.onStedTryk(stedsnoegle(gods)));
  expect(screen.getByText('Liv Prøvesen')).toBeOnTheScreen();
  expect(mockKort.steder).toEqual(expect.arrayContaining([expect.objectContaining({ noegle: stedsnoegle(gods), antal: 2 })]));

  await act(async () => { await useStore.getState().doSignOut(); });
  expect(useStore.getState().geo).toBe(EMPTY_GEO);
  expect(screen.queryByText('Liv Prøvesen')).toBeNull();
  expect(mockKort.steder).toEqual([]);
  expect(mockKort.valgt).toBeNull();
  expect(hoejde()).toBe('lille');

  act(() => useStore.setState({
    source: 'live', status: 'ready', geoLoaded: true, model, aux,
    geo: { ...EMPTY_GEO, points: [gods] },
  }));
  expect(mockKort.valgt).toBeNull();
  expect(screen.queryByText('Liv Prøvesen')).toBeNull();
  expect(mockKort.steder).toEqual([expect.objectContaining({ noegle: stedsnoegle(gods), antal: 1 })]);
});

test('grundkortet er monteret fra koldstart, arket viser genforsøg og har en offlinebesked', () => {
  useStore.setState({ source: null, status: 'loading', geoLoaded: false, geo: EMPTY_GEO });
  render(<KortSkaerm fane />);
  expect(screen.getByText('Henter steder…')).toBeOnTheScreen();
  expect(screen.getByTestId('grundkort')).toBeOnTheScreen();

  act(() => useStore.setState({ source: 'live', status: 'ready' }));
  expect(screen.getByText('Henter steder…')).toBeOnTheScreen();
  expect(screen.getByTestId('grundkort')).toBeOnTheScreen();

  act(() => useStore.setState({ geoFejl: true }));
  expect(screen.getByText('Kunne ikke hente steder')).toBeOnTheScreen();
  fireEvent.press(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(genhentGeo).toHaveBeenCalledTimes(1);

  act(() => useStore.setState({ source: 'seed' }));
  expect(screen.getByText('Kortet kræver internet')).toBeOnTheScreen();
});

test('viser menu, bogmærketæller og Min placering, som finder position og flyver til den', () => {
  const vis = () => <AabnMenu.Provider value={aabnMenu}><KortSkaerm fane /></AabnMenu.Provider>;
  const { rerender } = render(vis());
  fireEvent.press(screen.getByRole('button', { name: 'Åbn menu' }));
  expect(aabnMenu).toHaveBeenCalledTimes(1);
  const bogmaerker = screen.getByRole('link', { name: 'Bogmærker' });
  expect(bogmaerker.props.accessibilityHint).toBe('3 gemt');
  expect(screen.getByText('3')).toBeOnTheScreen();
  fireEvent.press(bogmaerker);
  expect(mockPush).toHaveBeenCalledWith('/min-side/bogmaerker');
  fireEvent.press(screen.getByRole('button', { name: 'Min placering' }));
  expect(find).toHaveBeenCalledWith();

  placering(lokalPlacering, true);
  rerender(vis());
  expect(mockFlyvTil).toHaveBeenLastCalledWith(lokalPlacering.lat, lokalPlacering.lon, 11);
  expect(mockKort.minPlacering).toEqual({ lat: lokalPlacering.lat, lon: lokalPlacering.lon, noejagtighedM: 20 });
});

test('Min placering svæver over arkets faste højde og forsvinder ved hel højde', () => {
  render(<KortSkaerm fane />);
  const knap = () => screen.getByRole('button', { name: 'Min placering' });
  const greb = () => screen.getByLabelText('Arkets højde');
  for (const actionName of ['decrement', 'increment', 'increment']) {
    fireEvent(greb(), 'accessibilityAction', { nativeEvent: { actionName } });
    expect(knap()).toHaveStyle({
      bottom: mockKort.bundPadding + Space[3], right: 9 + Space[3], width: 44, height: 44,
    });
  }
  expect(hoejde()).toBe('halv');
  fireEvent.press(greb());
  expect(hoejde()).toBe('hel');
  expect(screen.queryByRole('button', { name: 'Min placering' })).toBeNull();
});

test('starter ved positionen på zoom 11 med eksisterende tilladelse i Danmarksudsnittet', () => {
  placering(lokalPlacering, true);
  render(<KortSkaerm fane />);
  expect(mockFlyvTil).toHaveBeenCalledWith(lokalPlacering.lat, lokalPlacering.lon, 11);
  expect(mockVisUdsnit).not.toHaveBeenCalled();
});

test('starter med Danmarks bbox og flyver til den tilladte position, når den bliver klar', () => {
  placering({ tilstand: 'ukendt' }, true);
  const { rerender } = render(<KortSkaerm fane />);
  const [vest, syd, oest, nord] = DANMARK_BBOX;
  expect(mockVisUdsnit).toHaveBeenCalledWith([
    expect.objectContaining({ lat: syd, lon: vest }), expect.objectContaining({ lat: nord, lon: oest }),
  ]);
  expect(find).toHaveBeenCalledWith(false);
  placering(lokalPlacering, true);
  rerender(<KortSkaerm fane />);
  expect(mockFlyvTil).toHaveBeenCalledWith(lokalPlacering.lat, lokalPlacering.lon, 11);
});

test('en brugerbevægelse afbryder startcentrering, og Min placering kan stadig flyve', () => {
  placering({ tilstand: 'ukendt' }, true);
  const { rerender } = render(<KortSkaerm fane />);
  expect(find).toHaveBeenCalledWith(false);
  placering({ tilstand: 'spoerger' }, true);
  rerender(<KortSkaerm fane />);
  act(() => mockKort.onUdsnitAendret([9, 55, 11, 57], 9, true));

  placering(lokalPlacering, true);
  rerender(<KortSkaerm fane />);
  expect(mockFlyvTil).not.toHaveBeenCalled();

  fireEvent.press(screen.getByRole('button', { name: 'Min placering' }));
  expect(find).toHaveBeenLastCalledWith();
  placering({ tilstand: 'spoerger', sidste: lokalPlacering }, true);
  rerender(<KortSkaerm fane />);
  expect(mockFlyvTil).not.toHaveBeenCalled();
  expect(mockKort.minPlacering).toEqual({ lat: lokalPlacering.lat, lon: lokalPlacering.lon, noejagtighedM: 20 });
  expect(screen.getByText('I nærheden')).toBeOnTheScreen();
  const ny = { ...lokalPlacering, lat: 55.01 };
  placering(ny, true);
  rerender(<KortSkaerm fane />);
  expect(mockFlyvTil).toHaveBeenCalledWith(ny.lat, ny.lon, 11);
});

test('slægtens kort starter i Danmarksudsnittet med kendt position og kan flyve ved manuelt tryk', () => {
  placering(lokalPlacering, true);
  const { rerender } = render(<KortSkaerm fane={false} />);
  expect(mockFlyvTil).not.toHaveBeenCalled();
  const [vest, syd, oest, nord] = DANMARK_BBOX;
  expect(mockVisUdsnit).toHaveBeenCalledWith([
    expect.objectContaining({ lat: syd, lon: vest }), expect.objectContaining({ lat: nord, lon: oest }),
  ]);
  expect(screen.getByText('Steder i udsnittet')).toBeOnTheScreen();
  expect(screen.queryByText('I nærheden')).toBeNull();

  fireEvent.press(screen.getByRole('button', { name: 'Min placering' }));
  expect(find).toHaveBeenCalledWith();
  placering({ ...lokalPlacering }, true);
  rerender(<KortSkaerm fane={false} />);
  expect(mockFlyvTil).toHaveBeenCalledWith(lokalPlacering.lat, lokalPlacering.lon, 11);
});

test('runder afstanden ved en omtrentlig position og fjerner kompasretningen', () => {
  // OS kan have givet grov tilladelse selv om målingen har en lille nøjagtighedsradius.
  placering({ ...lokalPlacering, omtrentlig: true }, true);
  render(<KortSkaerm fane />);
  expect(screen.getByText('ca. 5 km')).toBeOnTheScreen();
  expect(screen.queryByText(/ca\. 5 km [NØSV]/)).toBeNull();
});

test('viser stedets godsside og 10 km-liste i hel højde, og Android Tilbage rydder først valget', () => {
  const back = jest.spyOn(BackHandler, 'addEventListener').mockReturnValue({ remove: jest.fn() });
  render(<KortSkaerm fane />);
  act(() => mockKort.onStedTryk(stedsnoegle(gods)));
  expect(screen.queryByText('Andre steder inden for 10 km')).toBeNull();
  fireEvent.press(screen.getByLabelText('Arkets højde'));
  expect(hoejde()).toBe('hel');
  expect(screen.getByText('Andre steder inden for 10 km')).toBeOnTheScreen();
  expect(screen.getByText('Prøveeng')).toBeOnTheScreen();
  fireEvent.press(screen.getByRole('link', { name: 'Åbn godset' }));
  expect(mockPush).toHaveBeenCalledWith('/besiddelse/gods');
  fireEvent.press(screen.getByRole('link', { name: /Liv Prøvesen/ }));
  expect(mockPush).toHaveBeenCalledWith('/person/1');
  act(() => { expect(back.mock.lastCall![1]()).toBe(true); });
  expect(mockKort.valgt).toBeNull();
  expect(screen.getByText('Steder i udsnittet')).toBeOnTheScreen();
});
