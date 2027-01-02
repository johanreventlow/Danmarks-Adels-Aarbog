import { act, fireEvent, render, screen, within } from '@testing-library/react-native';
import { buildModel, EMPTY_GEO, type GeoPoint } from '@daa/core';
import type { ComponentProps } from 'react';
import { BackHandler, FlatList, StyleSheet } from 'react-native';
import KortSkaerm from '../../components/KortSkaerm';
import type { DaaKort, DaaKortRef } from '../../components/kort/DaaKort';
import { KortPiller } from '../../components/kort/KortPiller';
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
let mockStartzoom = 12; // kortet melder sit udsnit, når det er klar; 12 er så tæt på, at alle steder vises

jest.mock('../../components/kort/DaaKort', () => {
  const React = jest.requireActual('react');
  const { View } = jest.requireActual('react-native');
  return {
    DaaKort: React.forwardRef((props: ComponentProps<typeof DaaKort>, ref: React.ForwardedRef<DaaKortRef>) => {
      mockKort = props;
      React.useImperativeHandle(ref, () => ({ flyvTil: mockFlyvTil, visUdsnit: mockVisUdsnit }));
      React.useEffect(() => props.onUdsnitAendret([8, 54.5, 15.2, 57.8], mockStartzoom, false), []);
      return <View testID="grundkort" />;
    }),
  };
});
jest.mock('../../hooks/useMinPlacering', () => ({ useMinPlacering: jest.fn() }));
jest.mock('../../navigation/BogmaerkerProvider', () => ({ useFaellesBogmaerker: () => ({ count: 3 }) }));
let mockOpsat = true;
jest.mock('../../lib/supabase', () => ({ supabase: null, get supabaseEnabled() { return mockOpsat; } }));
jest.mock('../../lib/auth', () => ({ signOut: async () => undefined }));
jest.mock('@expo/vector-icons', () => ({ Ionicons: () => null }));
jest.mock('react-native-webview', () => ({ WebView: () => null }));
jest.mock('react-native-safe-area-context', () => ({ useSafeAreaInsets: () => ({ top: 24, left: 0, right: 9, bottom: 0 }) }));
const mockPush = jest.fn();
const mockBack = jest.fn();
const mockCanGoBack = jest.fn();
jest.mock('expo-router', () => ({
  useRouter: () => ({ push: mockPush, back: mockBack, canGoBack: mockCanGoBack }),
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
  GestureDetector: ({ children, gesture }: { children: React.ReactNode; gesture: { config?: { testId?: string } } }) => {
    const { View } = jest.requireActual('react-native');
    return <View testID={gesture?.config?.testId ?? 'arkets-trækområde'}>{children}</View>;
  },
}));
jest.mock('react-native-worklets', () => ({ scheduleOnRN: (fn: (arg: unknown) => void, arg: unknown) => fn(arg) }));

const foedsel: GeoPoint = {
  placeId: 'by', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: '1',
  estateId: null, unionId: null, year: 2000, stedType: 'by', omtrentlig: false, laantFra: null,
  aar: [], aarUfuldstaendig: false,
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
  mockCanGoBack.mockReturnValue(false);
  placering({ tilstand: 'ukendt' });
  useStore.setState({
    ...useStore.getInitialState(), status: 'ready', source: 'live', model, aux,
    geo: { ...EMPTY_GEO, points: [foedsel, gods, kirke, eng] }, geoLoaded: true,
    load: async () => {}, genhentGeo,
  }, true);
});

afterEach(() => jest.restoreAllMocks());

const conrad = { ...model.byId['2'], id: '3', name: 'Conrad Prøvesen' };
const conradsSted: GeoPoint = {
  ...eng, placeId: 'lund', navn: 'Prøvelund', lat: 55.4, personId: conrad.id, year: 1790,
};
const soegeModel = {
  ...buildModel({ persons: [...model.persons, conrad], unions: [], parentChild: [] }),
  lineage: {
    byPerson: { [conrad.id]: ['lund'] },
    list: [{ linje: 'lund', navn: 'Prøvelundlinjen', count: 1, headId: conrad.id }],
    navn: { lund: 'Prøvelundlinjen' },
  },
};
const soegeGeo = {
  points: [foedsel, gods, kirke, eng, conradsSted],
  byPerson: { '1': [foedsel, kirke, eng], [conrad.id]: [conradsSted] },
  byEstate: { gods },
};
const soegeAux = {
  ...aux,
  estateList: [
    { id: 'gods', navn: 'Prøvegård', slags: 'gård', ownerCount: 1, ejerIds: [conrad.id] },
    { id: 'slot', navn: 'Prøveslot', slags: 'gård', ownerCount: 0, ejerIds: [] },
  ],
  ownersByEstate: { gods: [{ ...aux.ownersByEstate.gods[0], personId: conrad.id }] },
};
const soegefelt = () => screen.getByLabelText('Søg person, sted, gods');

function visSoegning(fane = true) {
  useStore.setState({ model: soegeModel, geo: soegeGeo, aux: soegeAux });
  render(<KortSkaerm fane={fane} />);
}

function slaaLagFra(...navne: string[]) {
  fireEvent.press(screen.getByRole('button', { name: /^Med (Alt|\d)/ }));
  for (const navn of navne) fireEvent(screen.getByRole('switch', { name: navn }), 'valueChange', false);
  fireEvent.press(screen.getByRole('button', { name: 'Luk' }));
}

function soegEfter(q: string) {
  fireEvent(soegefelt(), 'focus');
  fireEvent.changeText(soegefelt(), q);
}

test('kortet viser beskeden om ufuldstændige data én gang (#444)', () => {
  useStore.setState({ ufuldstaendig: true });
  render(<KortSkaerm fane />);
  expect(screen.getAllByText(/^Nogle oplysninger kunne ikke hentes/)).toHaveLength(1);
});

test.each([true, false])('har søgefelt og piller i trækzonen og viser personens steder (fane=%s)', (fane) => {
  visSoegning(fane);
  const traekomraade = within(screen.getByTestId('arkets-trækområde'));
  expect(traekomraade.getByLabelText('Søg person, sted, gods')).toBeOnTheScreen();
  expect(traekomraade.getByRole('button', { name: 'Linje ▾' })).toBeOnTheScreen();

  soegEfter('con');
  expect(hoejde()).toBe('hel');
  fireEvent.press(screen.getByRole('button', { name: /Conrad Prøvesen/ }));
  expect(soegefelt()).toHaveDisplayValue(conrad.name);
  expect(hoejde()).toBe('halv');
  expect(screen.getByRole('header', { name: 'Conrad Prøvesen · 2 steder' })).toBeOnTheScreen();
  expect(mockKort.steder).toHaveLength(2);
  expect(mockVisUdsnit).toHaveBeenLastCalledWith(expect.arrayContaining([
    expect.objectContaining({ noegle: stedsnoegle(conradsSted) }),
    expect.objectContaining({ noegle: stedsnoegle(gods) }),
  ]), mockKort.bundPadding, undefined);

  slaaLagFra('Fødsel', 'Vielse', 'Død', 'Begravelse');
  expect(screen.getByText('Conrad Prøvesen · 1 sted')).toBeOnTheScreen();
  expect(mockKort.steder).toEqual([expect.objectContaining({ noegle: stedsnoegle(gods) })]);
  fireEvent.press(screen.getByRole('button', { name: '× Ryd søgning' }));
  expect(soegefelt()).toHaveDisplayValue('');
  expect(hoejde()).toBe('lille');
});

test('tilbyder personsiden for en person uden kortlagte steder', () => {
  visSoegning();
  soegEfter('eigil');
  fireEvent.press(screen.getByRole('button', { name: /Eigil Eksempelsen/ }));
  expect(screen.getByText('Ingen kortlagte steder registreret for Eigil Eksempelsen')).toBeOnTheScreen();
  fireEvent.press(screen.getByRole('link', { name: 'Åbn personen' }));
  expect(mockPush).toHaveBeenCalledWith('/person/2');
});

test('viser godsets navn og tilbyder godssiden, når det ikke har et punkt', () => {
  visSoegning();
  soegEfter('prøveslot');
  fireEvent.press(screen.getByRole('button', { name: /Prøveslot/ }));
  expect(screen.getByText('Prøveslot er ikke placeret på kortet endnu')).toBeOnTheScreen();
  fireEvent.press(screen.getByRole('link', { name: 'Åbn godset' }));
  expect(mockPush).toHaveBeenCalledWith('/besiddelse/slot');
});

test.each([['Prøveeng', eng], ['Prøvegård', gods]])('åbner og flyver til søgeresultatet %s', (navn, punkt) => {
  visSoegning();
  soegEfter(navn);
  fireEvent.press(screen.getByRole('button', { name: new RegExp(navn) }));
  expect(hoejde()).toBe('halv');
  expect(mockKort.valgt).toBe(stedsnoegle(punkt));
  expect(mockFlyvTil).toHaveBeenLastCalledWith(punkt.lat, punkt.lon, KLYNGE_LOFT_ZOOM);
  expect(screen.getByRole('header', { name: navn })).toBeOnTheScreen();
  expect(screen.queryByLabelText('Søg person, sted, gods')).toBeNull();
});

test('viser resultater fordelt på Personer, Steder og Godser og en tekst ved nul resultater', () => {
  visSoegning();
  soegEfter('prøve');
  expect(screen.getAllByRole('header').map((header) => header.props.children)).toEqual(['Personer', 'Steder', 'Godser']);
  fireEvent.changeText(soegefelt(), 'xyzxyz');
  expect(screen.getByText('Intet her hedder sådan')).toBeOnTheScreen();
});

test('Android Tilbage rydder først fokus, så det valgte sted og folder til sidst arket', () => {
  const back = jest.spyOn(BackHandler, 'addEventListener').mockReturnValue({ remove: jest.fn() });
  const tilbage = () => back.mock.lastCall![1]({ type: 'hardwareBackPress', timeStamp: 0 });
  visSoegning();
  soegEfter('con');
  fireEvent.press(screen.getByRole('button', { name: /Conrad Prøvesen/ }));
  fireEvent.press(screen.getByRole('button', { name: /Prøvelund/ }));
  expect(mockKort.valgt).toBe(stedsnoegle(conradsSted));
  expect(mockKort.steder).toHaveLength(2);

  act(() => expect(tilbage()).toBe(true));
  expect(mockKort.valgt).toBe(stedsnoegle(conradsSted));
  expect(mockKort.steder).toHaveLength(3);
  act(() => expect(tilbage()).toBe(true));
  expect(mockKort.valgt).toBeNull();
  expect(soegefelt()).toHaveDisplayValue('');
  expect(hoejde()).toBe('halv');
  act(() => expect(tilbage()).toBe(true));
  expect(hoejde()).toBe('lille');
  act(() => expect(tilbage()).toBe(false));
});

test('slægtens ←-knap går altid direkte tilbage, også med søgning og valgt sted (som på iPhone)', () => {
  mockCanGoBack.mockReturnValue(true);
  visSoegning(false);
  soegEfter('prøveeng');
  fireEvent.press(screen.getByRole('button', { name: /Prøveeng/ }));
  expect(mockKort.valgt).toBe(stedsnoegle(eng));
  fireEvent.press(screen.getByRole('button', { name: 'Tilbage' }));
  expect(mockBack).toHaveBeenCalledTimes(1);
});

test('linjefilteret tager linjens godser med og forklarer, hvad kortet viser', () => {
  visSoegning();
  expect(screen.queryByText(/Prøvelundlinjen ·/)).toBeNull();
  fireEvent.press(screen.getByRole('button', { name: 'Linje ▾' }));
  fireEvent.press(screen.getByRole('button', { name: /Prøvelundlinjen/ }));
  expect(mockKort.steder.map(({ navn }) => navn).sort()).toEqual(['Prøvegård', 'Prøvelund']);
  expect(screen.getByText('Prøvelundlinjen · 2 steder, heraf 1 gods')).toBeOnTheScreen();

  soegEfter('prøve');
  expect(screen.getByRole('button', { name: /Prøvegård/ })).toBeOnTheScreen();
  expect(screen.queryByRole('button', { name: /Prøveslot/ })).toBeNull();
});

test('listen scroller i halv og fuld højde; i lille højde trækker et træk i listen arket op', () => {
  render(<KortSkaerm fane />);
  const liste = () => screen.UNSAFE_getAllByType(FlatList)[0];
  expect(hoejde()).toBe('lille');
  expect(liste().props.scrollEnabled).toBe(false);
  fireEvent(screen.getByLabelText('Arkets højde'), 'accessibilityAction', { nativeEvent: { actionName: 'increment' } });
  expect(hoejde()).toBe('halv');
  expect(liste().props.scrollEnabled).toBe(true);
  fireEvent(screen.getByLabelText('Arkets højde'), 'accessibilityAction', { nativeEvent: { actionName: 'increment' } });
  expect(hoejde()).toBe('hel');
  expect(liste().props.scrollEnabled).toBe(true);
});

test('en åbnet, tom søgning koster ikke et Android-tilbage-tryk, når arket er foldet', () => {
  const back = jest.spyOn(BackHandler, 'addEventListener').mockReturnValue({ remove: jest.fn() });
  visSoegning(false);
  fireEvent(soegefelt(), 'focus');
  expect(hoejde()).toBe('hel');
  fireEvent(screen.getByLabelText('Arkets højde'), 'accessibilityAction', { nativeEvent: { actionName: 'decrement' } });
  fireEvent(screen.getByLabelText('Arkets højde'), 'accessibilityAction', { nativeEvent: { actionName: 'decrement' } });
  expect(hoejde()).toBe('lille');
  act(() => expect(back.mock.lastCall![1]({ type: 'hardwareBackPress', timeStamp: 0 })).toBe(false));
});

test('ny model med samme personer tilpasser ikke kortet igen', () => {
  visSoegning();
  soegEfter('con');
  fireEvent.press(screen.getByRole('button', { name: /Conrad Prøvesen/ }));
  expect(mockVisUdsnit).toHaveBeenCalledTimes(2);
  act(() => useStore.setState({ model: { ...soegeModel, byId: { ...soegeModel.byId } } }));
  expect(mockVisUdsnit).toHaveBeenCalledTimes(2);
});

test('lille højde giver det målte hoved og en række plads', () => {
  visSoegning();
  const hovedetsHoejde = 166;
  fireEvent(screen.getByLabelText('Arkets højde'), 'layout', { nativeEvent: { layout: { height: hovedetsHoejde } } });
  expect(hoejde()).toBe('lille');
  expect(mockKort.bundPadding).toBe(hovedetsHoejde + 44);
});

test('logud rydder fokus på en levende person samt søgning og filtre', async () => {
  useStore.setState({
    session: { user: { id: 'testredaktoer' } } as ReturnType<typeof useStore.getState>['session'],
    rolle: 'redaktion', modelIdentitet: 'testredaktoer:redaktion',
  });
  visSoegning();
  slaaLagFra('Godser');
  expect(screen.getByRole('button', { name: 'Med 4 af 5 slags ▾' })).toBeOnTheScreen();
  soegEfter('liv');
  fireEvent.press(screen.getByRole('button', { name: /Liv Prøvesen/ }));
  expect(soegefelt()).toHaveDisplayValue('Liv Prøvesen');
  expect(mockKort.steder).toHaveLength(2);

  await act(async () => { await useStore.getState().doSignOut(); });
  expect(screen.queryByDisplayValue('Liv Prøvesen')).toBeNull();
  expect(screen.queryByText(/Liv Prøvesen/)).toBeNull();
  expect(soegefelt()).toHaveDisplayValue('');
  expect(mockKort.steder).toEqual([]);
  expect(screen.getByRole('button', { name: 'Med Alt ▾' })).toBeOnTheScreen();
  expect(hoejde()).toBe('lille');
});

test('går til lille igen, når Personer slås fra og det valgte personsted forsvinder', () => {
  visSoegning();
  const { filtre, onFiltre } = screen.UNSAFE_getByType(KortPiller).props;
  act(() => mockKort.onStedTryk(stedsnoegle(eng)));
  expect(hoejde()).toBe('halv');
  expect(mockKort.valgt).toBe(stedsnoegle(eng));
  // Pillerne er skjult på stedets ark. Afprøv skærmens filterhændelse med et aktivt valg.
  act(() => onFiltre({ ...filtre, lag: ['gods'] }));
  expect(mockKort.valgt).toBeNull();
  expect(hoejde()).toBe('lille');
  expect(screen.getByText('Steder i udsnittet')).toBeOnTheScreen();
});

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
  expect(screen.getByText('Ingen registrerede steder inden for 50 km')).toBeOnTheScreen();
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

  const load = jest.fn().mockResolvedValue(undefined);
  act(() => useStore.setState({ status: 'error', source: null, model: null, load }));
  expect(screen.getByText('Aarbogen kunne ikke hentes')).toBeOnTheScreen();
  fireEvent.press(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(load).toHaveBeenCalledTimes(1);
});

test('et byg uden databaseadresse: kortet siger hvorfor og har ingen »Prøv igen«', () => {
  mockOpsat = false;
  try {
    useStore.setState({ status: 'error', source: null, model: null });
    render(<KortSkaerm fane />);
    expect(screen.getByText(/mobile\/\.env mangler/)).toBeOnTheScreen();
    expect(screen.queryByRole('button', { name: 'Prøv igen' })).toBeNull();
  } finally { mockOpsat = true; }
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
  act(() => { expect(back.mock.lastCall![1]({ type: 'hardwareBackPress', timeStamp: 0 })).toBe(true); });
  expect(mockKort.valgt).toBeNull();
  expect(screen.getByText('Steder i udsnittet')).toBeOnTheScreen();
});

test('slægtens kort viser perioden og nulstiller den ved identitetsskift', () => {
  const dateret = { ...foedsel, aar: [{ fra: 1710, til: 1710, omtrentlig: false, relationId: null }] };
  useStore.setState({ geo: { ...EMPTY_GEO, points: [dateret, eng] } });
  render(<KortSkaerm />);
  fireEvent.press(screen.getByRole('button', { name: 'Alle år ▾' }));
  fireEvent.press(screen.getByRole('button', { name: '1700-tallet' }));
  fireEvent.press(screen.getByRole('button', { name: 'Vis periode' }));
  expect(screen.getByText('1700–1799 · 2 steder')).toBeOnTheScreen();
  expect(mockKort.steder.map(({ daempet }) => daempet)).toEqual([false, true]);
  act(() => useStore.setState({ modelIdentitet: 'nyt-stamtrae' }));
  expect(screen.getByRole('button', { name: 'Alle år ▾' })).toBeOnTheScreen();
  expect(mockKort.steder.map(({ daempet }) => daempet)).toEqual([false, false]);
});

test('et gods uden for perioden åbner ikke et andet gods på samme koordinat', () => {
  const ude = { ...gods, aar: [{ fra: 1810, til: 1820, omtrentlig: false, relationId: 'r1' }] };
  const inde = { ...gods, estateId: 'andet', navn: 'Prøveholt',
    aar: [{ fra: 1710, til: 1720, omtrentlig: false, relationId: 'r2' }] };
  useStore.setState({ aux: soegeAux, geo: { ...EMPTY_GEO, points: [ude, inde], byEstate: { gods: ude, andet: inde } } });
  render(<KortSkaerm />);
  fireEvent.press(screen.getByRole('button', { name: 'Alle år ▾' }));
  fireEvent.press(screen.getByRole('button', { name: '1700-tallet' }));
  fireEvent.press(screen.getByRole('button', { name: 'Vis periode' }));
  soegEfter('prøvegård');
  fireEvent.press(screen.getByRole('button', { name: /Prøvegård/ }));
  expect(screen.getByText('Prøvegård vises ikke med de valgte filtre')).toBeOnTheScreen();
});

function iFiltre(aendring: Partial<ComponentProps<typeof KortPiller>['filtre']>) {
  const { filtre, onFiltre } = screen.UNSAFE_getByType(KortPiller).props;
  act(() => onFiltre({ ...filtre, ...aendring }));
}

test('alle lag slukket giver beskeden om de valgte lag', () => {
  render(<KortSkaerm fane />);
  slaaLagFra('Fødsel', 'Vielse', 'Død', 'Begravelse', 'Godser');
  expect(screen.getByText('Ingen steder med de valgte lag.')).toBeOnTheScreen();
});

test('en periode uden steder giver periodebeskeden, selv med lag slukket', () => {
  render(<KortSkaerm fane />);
  iFiltre({ periode: { fra: 1500, til: 1510 }, visUdenAar: false, lag: ['gods'] });
  expect(screen.getByText('Ingen steder kortlagt i den valgte periode.')).toBeOnTheScreen();
  expect(screen.queryByText('Ingen steder med de valgte lag.')).toBeNull();
});

test('en linje og et lag, der giver tomt kort, viser lagbeskeden', () => {
  visSoegning();
  iFiltre({ linje: 'lund', lag: ['begravelse'] });
  expect(screen.getByText('Ingen steder med de valgte lag.')).toBeOnTheScreen();
});

test('med Godser slukket giver søgning efter et gods intet godsresultat', () => {
  visSoegning();
  soegEfter('prøvegård');
  expect(screen.getByRole('button', { name: /Prøvegård/ })).toBeOnTheScreen();
  iFiltre({ lag: ['foedsel', 'vielse', 'doed', 'begravelse'] });
  expect(screen.queryByRole('button', { name: /Prøvegård/ })).toBeNull();
});

test.each([false, true])('lukker arket, når laget for stedets eneste punkt slås fra (gråt sted=%s)', (graa) => {
  visSoegning();
  const uden: GeoPoint = { ...foedsel, placeId: 'uden', navn: 'Prøveudenaar', lat: 55.3, year: null };
  act(() => useStore.setState({ geo: { ...soegeGeo, points: [...soegeGeo.points, uden] } }));
  const { filtre, onFiltre } = screen.UNSAFE_getByType(KortPiller).props;
  const medPeriode = graa ? { ...filtre, periode: { fra: 1500, til: 1510 }, visUdenAar: true } : filtre;
  act(() => onFiltre(medPeriode));
  // Et punkt uden år bliver gråt, når perioden vises med dem; et med år falder helt ud.
  const sted = stedsnoegle(graa ? uden : eng);
  act(() => mockKort.onStedTryk(sted));
  expect(mockKort.valgt).toBe(sted);
  expect(mockKort.steder.find(({ noegle }) => noegle === sted)?.daempet).toBe(graa);
  act(() => onFiltre({ ...medPeriode, lag: ['vielse', 'doed', 'begravelse', 'gods'] }));
  expect(mockKort.valgt).toBeNull();
  expect(hoejde()).toBe('lille');
});

test('fokus på en person, hvis steder et linjefilter skjuler, siger filtre og ikke »endnu«', () => {
  visSoegning();
  soegEfter('liv');
  fireEvent.press(screen.getByRole('button', { name: /Liv Prøvesen/ }));
  iFiltre({ linje: 'lund' });
  expect(screen.getByText('Ingen steder med de valgte filtre')).toBeOnTheScreen();
  expect(screen.queryByText(/kortlagt endnu/)).toBeNull();
});

test('fokus på en person, hvis steder slukkede lag skjuler, siger lag', () => {
  visSoegning();
  soegEfter('liv');
  fireEvent.press(screen.getByRole('button', { name: /Liv Prøvesen/ }));
  iFiltre({ lag: ['gods'] });
  expect(screen.getByText('Ingen steder med de valgte lag.')).toBeOnTheScreen();
});

test('i fokus-tilstand står listerækken for en vielse som én vielse (seglet tæller rækker, R19)', () => {
  const vielse: GeoPoint = {
    ...foedsel, placeId: 'kapel', navn: 'Prøvekapel', lat: 55.2, kind: 'vielse', unionId: 'u', partnere: ['1', '2'],
  };
  const gift = buildModel({
    persons: model.persons,
    unions: [{ id: 'u', p1: '1', p2: '2', p2_name: null, year: null }], parentChild: [],
  });
  useStore.setState({
    model: gift, aux: soegeAux,
    geo: { points: [vielse], byPerson: { '1': [vielse] }, byEstate: {} },
  });
  render(<KortSkaerm fane />);
  soegEfter('liv');
  fireEvent.press(screen.getByRole('button', { name: /Liv Prøvesen/ }));
  expect(screen.getByRole('button', { name: /Prøvekapel/ })).toHaveTextContent('PrøvekapelSted · 1 vielse');
});

test('Android: Tilbage rydder en søgning, der er skrevet i et allerede åbnet felt (#820, lav 18)', () => {
  const back = jest.spyOn(BackHandler, 'addEventListener').mockReturnValue({ remove: jest.fn() });
  visSoegning();
  fireEvent(soegefelt(), 'focus');
  soegEfter('con');
  act(() => expect(back.mock.lastCall![1]({ type: 'hardwareBackPress', timeStamp: 0 })).toBe(true));
  expect(soegefelt()).toHaveDisplayValue('');
});

describe('det fælles kort med flere slægter', () => {
  const slaegter = [{ id: '1', slug: 'ask', navn: 'Ask' }, { id: '2', slug: 'birk', navn: 'Birk' }];
  const paaFyn = { ...foedsel, placeId: 'fynby', navn: 'Prøvenæs', lat: 55.3, lon: 10.4 };
  const fynsGods = { ...gods, lat: 55.25, lon: 10.5 };
  const jyskGods: GeoPoint = { ...gods, placeId: 'jg', estateId: 'jysk', navn: 'Prøveholm', lat: 57.05, lon: 9.9 };
  const punkter = [paaFyn, fynsGods, jyskGods];
  const flere = {
    model, slaegter, aux: soegeAux,
    geo: { points: punkter, byPerson: { '1': [paaFyn] }, byEstate: { gods: fynsGods, jysk: jyskGods } },
  };
  const visFlere = (zoom: number) => {
    mockStartzoom = zoom;
    useStore.setState(flere as never);
    render(<KortSkaerm fane />);
  };
  const zoomTil = (zoom: number) => act(() => mockKort.onUdsnitAendret(DANMARK_BBOX, zoom, false));
  afterEach(() => { mockStartzoom = 12; });

  test('langt ude står landsdelene med antal godser, og kortet siger, at resten venter', () => {
    visFlere(5);
    expect(screen.getByRole('header', { name: 'Landsdele' })).toBeOnTheScreen();
    expect(screen.getByText('Kun godser vises på afstand. Zoom ind for at se resten.')).toBeOnTheScreen();
    expect(mockKort.overblik).toEqual({ kunGodser: true, landsdele: [
      expect.objectContaining({ id: 'nordjylland', antal: 1 }), expect.objectContaining({ id: 'fyn', antal: 1 }),
    ] });
    fireEvent.press(screen.getByRole('button', { name: 'Vis alle slags steder' }));
    expect(mockKort.overblik).toMatchObject({ kunGodser: false, landsdele: [{ id: 'nordjylland', antal: 1 }, { id: 'fyn', antal: 2 }] });
    expect(screen.queryByText(/^Kun godser vises/)).toBeNull();
  });

  test('en valgt landsdel bliver stående, til man vælger hele Danmark', () => {
    visFlere(5);
    fireEvent.press(screen.getByRole('button', { name: 'Fyn, 1 gods' }));
    expect(mockVisUdsnit).toHaveBeenLastCalledWith([expect.objectContaining({ navn: 'Prøvegård' })], mockKort.bundPadding, 6.6);
    expect(screen.getByRole('header', { name: 'Fyn · 1 gods' })).toBeOnTheScreen();
    zoomTil(10);
    expect(screen.getByRole('header', { name: 'Fyn · 2 steder' })).toBeOnTheScreen();
    expect(screen.queryByText('Prøveholm')).toBeNull();
    const kald = mockVisUdsnit.mock.calls.length;
    act(() => mockKort.onLandsdelTryk('fyn')); // samme landsdel igen flytter kortet dertil igen
    expect(mockVisUdsnit).toHaveBeenCalledTimes(kald + 1);
    fireEvent.press(screen.getByRole('button', { name: 'Vis hele Danmark' }));
    zoomTil(5);
    expect(screen.getByRole('header', { name: 'Landsdele' })).toBeOnTheScreen();
  });

  test('»Andre steder« tegnes på kortet på enhver afstand: de har intet landsdelstal', () => {
    mockStartzoom = 5;
    const iWien = { ...foedsel, placeId: 'wien', navn: 'Prøvestad', lat: 48.2, lon: 16.4 };
    const godsIRom = { ...gods, placeId: 'rg', estateId: 'rom', navn: 'Prøvevilla', lat: 41.9, lon: 12.5 };
    useStore.setState({ ...flere, geo: { points: [...punkter, iWien, godsIRom], byPerson: { '1': [paaFyn, iWien] }, byEstate: { gods: fynsGods, jysk: jyskGods, rom: godsIRom } } } as never);
    render(<KortSkaerm fane />);
    fireEvent.press(screen.getByRole('button', { name: 'Andre steder, 1 gods' }));
    expect(mockKort.overblik).toBeNull();
    expect(screen.getByRole('header', { name: 'Andre steder · 2 steder' })).toBeOnTheScreen();
    expect(screen.queryByText(/^Kun godser vises/)).toBeNull();
    fireEvent.press(screen.getByRole('button', { name: 'Vis hele Danmark' }));
    expect(mockKort.overblik).not.toBeNull();
  });

  test('Android: Tilbage går fra landsdelen til hele Danmark', () => {
    const back = jest.spyOn(BackHandler, 'addEventListener').mockReturnValue({ remove: jest.fn() });
    visFlere(5);
    act(() => mockKort.onLandsdelTryk('fyn'));
    act(() => expect(back.mock.lastCall![1]({ type: 'hardwareBackPress', timeStamp: 0 })).toBe(true));
    expect(screen.getByRole('header', { name: 'Landsdele' })).toBeOnTheScreen();
  });

  test('en periode ændrer ikke, hvilke slags steder der vises, men et valgt lag gør', () => {
    visFlere(5);
    iFiltre({ periode: { fra: 1500, til: 1600 } });
    expect(mockKort.overblik).toMatchObject({ kunGodser: true });
    iFiltre({ periode: null, lag: ['foedsel'] });
    expect(mockKort.overblik).toMatchObject({ kunGodser: false, landsdele: [{ id: 'fyn', antal: 1 }] });
  });

  test('en valgt slægt viser alle sine steder på enhver afstand, og »Ryd« giver alle slægter igen', () => {
    visFlere(5);
    iFiltre({ slaegter: ['ask'] });
    expect(mockKort.overblik).toBeNull();
    expect(screen.queryByRole('header', { name: 'Landsdele' })).toBeNull();
    expect(screen.getByRole('button', { name: 'Slægter: Ask' })).toBeOnTheScreen();
    fireEvent.press(screen.getByRole('button', { name: 'Vis alle slægter' }));
    expect(mockKort.overblik).not.toBeNull();
  });

  test('en slægt kan findes i kortets søgefelt og bliver da den valgte', () => {
    visFlere(5);
    soegEfter('birk');
    fireEvent.press(screen.getByRole('button', { name: /^Birk/ }));
    expect(screen.getByRole('button', { name: 'Slægter: Birk' })).toBeOnTheScreen();
    expect(soegefelt()).toHaveDisplayValue('');
  });
});

describe('en persons aner og Tilbage', () => {
  // Liv (1) ← Conrad (3); Conrad er født på Prøvelund.
  const anemodel = buildModel({
    persons: [...model.persons, { ...conrad, born: 1970, died: null }], unions: [{ id: 'f1', p1: '3', p2: null, p2_name: null, year: null }],
    parentChild: [{ parent: '3', child: '1', union: 'f1' }],
  });
  const noegler = () => mockKort.steder.map(({ navn }) => navn).sort();
  beforeEach(() => useStore.setState({ model: anemodel, meId: '1', geo: { ...EMPTY_GEO, points: [foedsel, gods, kirke, eng, conradsSted], byPerson: { '3': [conradsSted] } } }));
  const visAner = () => {
    render(<KortSkaerm fane />);
    fireEvent.press(screen.getByRole('button', { name: 'Alle slægter ▾' }));
    fireEvent.press(screen.getByRole('button', { name: 'Dine aner' }));
  };

  it('»Dine aner« viser læserens og anernes steder, men ikke andres gods', () => {
    visAner();
    expect(noegler()).toContain('Prøvelund');
    expect(noegler()).not.toContain('Prøvegård');
    expect(screen.getByText(/^Dine aner · /)).toBeOnTheScreen();
    fireEvent.press(screen.getByRole('button', { name: 'Egne steder' }));
    expect(noegler()).not.toContain('Prøvelund');
  });

  it('en valgt linje ryddes, når man skifter fra egne steder til aner', () => {
    useStore.setState({ model: { ...anemodel, lineage: { ...soegeModel.lineage, byPerson: {} } } });
    visAner();
    fireEvent.press(screen.getByRole('button', { name: 'Egne steder' }));
    iFiltre({ linje: 'lund' });
    fireEvent.press(screen.getByRole('button', { name: 'Aner' }));
    expect(noegler()).toContain('Prøvelund');
    expect(screen.UNSAFE_getByType(KortPiller).props.filtre.linje).toBeNull();
  });

  it('Tilbage genskaber valget og udsnittet', () => {
    visAner();
    act(() => mockKort.onUdsnitAendret([9, 55, 11, 56], 10, true, [10, 55.5]));
    act(() => mockKort.onStedTryk(stedsnoegle(conradsSted)));
    expect(mockKort.valgt).toBe(stedsnoegle(conradsSted));
    fireEvent.press(screen.getByRole('button', { name: 'Tilbage til det forrige på kortet' }));
    expect(mockKort.valgt).toBeNull();
    expect(mockFlyvTil).toHaveBeenLastCalledWith(55.5, 10, 10);
    fireEvent.press(screen.getByRole('button', { name: 'Tilbage til det forrige på kortet' }));
    expect(noegler()).toContain('Prøvegård');
    expect(screen.queryByRole('button', { name: 'Tilbage til det forrige på kortet' })).toBeNull();
  });

  it('uden et udgangspunkt er der ingen genvej til aner', () => {
    useStore.setState({ meId: null });
    render(<KortSkaerm fane />);
    expect(screen.queryByRole('button', { name: 'Alle slægter ▾' })).toBeNull();
  });
});
