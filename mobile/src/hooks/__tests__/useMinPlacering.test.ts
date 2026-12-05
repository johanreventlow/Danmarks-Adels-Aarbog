import { act, renderHook, waitFor } from '@testing-library/react-native';
import * as Location from 'expo-location';
import { useMinPlacering } from '../useMinPlacering';

jest.mock('expo-location', () => ({
  Accuracy: { Balanced: 3 },
  getForegroundPermissionsAsync: jest.fn(),
  requestForegroundPermissionsAsync: jest.fn(),
  hasServicesEnabledAsync: jest.fn(),
  getCurrentPositionAsync: jest.fn(),
}), { virtual: true });

const tilladelse = {
  granted: true,
  status: 'granted' as Location.PermissionStatus,
  canAskAgain: true,
  expires: 'never' as const,
};
const position: Location.LocationObject = {
  coords: { latitude: 55.12345, longitude: 10.5, accuracy: 80, altitude: null, altitudeAccuracy: null, heading: null, speed: null },
  timestamp: 0,
};

beforeEach(() => {
  jest.resetAllMocks();
  jest.mocked(Location.getForegroundPermissionsAsync).mockResolvedValue(tilladelse);
  jest.mocked(Location.requestForegroundPermissionsAsync).mockResolvedValue(tilladelse);
  jest.mocked(Location.hasServicesEnabledAsync).mockResolvedValue(true);
  jest.mocked(Location.getCurrentPositionAsync).mockResolvedValue(position);
});

afterEach(() => jest.useRealTimers());

it('læser tilladelse ved mount uden at spørge eller hente position', async () => {
  const { result } = renderHook(useMinPlacering);
  await waitFor(() => expect(result.current.harTilladelse).toBe(true));
  expect(result.current.placering).toEqual({ tilstand: 'ukendt' });
  expect(Location.requestForegroundPermissionsAsync).not.toHaveBeenCalled();
  expect(Location.getCurrentPositionAsync).not.toHaveBeenCalled();
});

it('henter startplaceringen med en eksisterende grov tilladelse uden at spørge igen', async () => {
  jest.mocked(Location.getForegroundPermissionsAsync).mockResolvedValue({
    ...tilladelse, android: { accuracy: 'coarse' },
  });
  const { result } = renderHook(useMinPlacering);
  await waitFor(() => expect(result.current.harTilladelse).toBe(true));
  await act(() => result.current.find(false));
  expect(Location.requestForegroundPermissionsAsync).not.toHaveBeenCalled();
  expect(result.current.placering).toMatchObject({ tilstand: 'klar', omtrentlig: true });
});

it('viser afvist og opdaterer harTilladelse ved afslag', async () => {
  jest.mocked(Location.requestForegroundPermissionsAsync).mockResolvedValue({ ...tilladelse, granted: false });
  const { result } = renderHook(useMinPlacering);
  await act(() => result.current.find());
  expect(result.current.placering).toEqual({ tilstand: 'afvist' });
  expect(result.current.harTilladelse).toBe(false);
  expect(Location.getCurrentPositionAsync).not.toHaveBeenCalled();
});

it('viser slaaetFra når placeringstjenesterne er slået fra', async () => {
  jest.mocked(Location.hasServicesEnabledAsync).mockResolvedValue(false);
  const { result } = renderHook(useMinPlacering);
  await act(() => result.current.find());
  expect(result.current.placering).toEqual({ tilstand: 'slaaetFra' });
  expect(Location.getCurrentPositionAsync).not.toHaveBeenCalled();
});

it('opgiver efter 10 sekunder og ignorerer svar fra det udløbne forsøg', async () => {
  jest.useFakeTimers();
  let svar!: (position: Location.LocationObject) => void;
  jest.mocked(Location.getCurrentPositionAsync).mockImplementationOnce(() => new Promise((resolve) => { svar = resolve; }));
  const { result } = renderHook(useMinPlacering);
  let soegning!: Promise<void>;
  await act(async () => { soegning = result.current.find(); });
  await act(() => jest.advanceTimersByTimeAsync(9999));
  expect(result.current.placering).toEqual({ tilstand: 'spoerger' });
  await act(async () => {
    await jest.advanceTimersByTimeAsync(1);
    await soegning;
  });
  expect(result.current.placering).toEqual({ tilstand: 'ingenPosition' });
  await act(() => result.current.find());
  await act(async () => svar({ ...position, coords: { ...position.coords, latitude: 54 } }));
  expect(result.current.placering).toMatchObject({ tilstand: 'klar', lat: 55.12345 });
});

it('beholder sidste klare placering under ny søgning og rydder den ved fejl', async () => {
  const { result } = renderHook(useMinPlacering);
  await act(() => result.current.find());
  const sidste = result.current.placering;
  expect(sidste.tilstand).toBe('klar');

  let afvis!: (fejl: Error) => void;
  jest.mocked(Location.getCurrentPositionAsync).mockImplementationOnce(
    () => new Promise((_resolve, reject) => { afvis = reject; }),
  );
  let soegning!: Promise<void>;
  await act(async () => { soegning = result.current.find(); });
  expect(result.current.placering).toEqual({ tilstand: 'spoerger', sidste });

  await act(async () => {
    afvis(new Error('Position utilgængelig'));
    await soegning;
  });
  expect(result.current.placering).toEqual({ tilstand: 'ingenPosition' });
});

it.each([
  ['iOS med reduceret nøjagtighed', { ios: { scope: 'whenInUse', accuracy: 'reduced' } } as const, 80, true],
  ['Android med grov placering', { android: { accuracy: 'coarse' } } as const, null, true],
  ['målt nøjagtighed over 1000 m', {}, 1001, true],
  ['målt nøjagtighed på 1000 m', {}, 1000, false],
] as const)('klassificerer %s', async (_navn, detaljer, accuracy, omtrentlig) => {
  jest.mocked(Location.requestForegroundPermissionsAsync).mockResolvedValue({ ...tilladelse, ...detaljer });
  jest.mocked(Location.getCurrentPositionAsync).mockResolvedValue({ ...position, coords: { ...position.coords, accuracy } });
  const { result } = renderHook(useMinPlacering);
  await act(() => result.current.find());
  expect(result.current.placering).toEqual({ tilstand: 'klar', lat: 55.12345, lon: 10.5, noejagtighedM: accuracy, omtrentlig });
});
