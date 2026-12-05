import { act, fireEvent, render, screen, within } from '@testing-library/react-native';
import { useState } from 'react';
import { BackHandler, Text } from 'react-native';
import { KortArk, type ArkHoejde } from '../kort/KortArk';

jest.mock('react-native-reanimated', () => ({
  __esModule: true,
  default: { View: jest.requireActual('react-native').View, createAnimatedComponent: (component: unknown) => component },
  useSharedValue: (initial: number) => {
    const value = jest.requireActual('react').useRef(initial);
    return jest.requireActual('react').useMemo(() => ({
      get: () => value.current,
      set: (px: number) => { value.current = px; },
    }), [value]);
  },
  useAnimatedStyle: (read: () => object) => read(),
  cancelAnimation: jest.fn(),
  withSpring: (px: number, _options: object, end: (finished: boolean) => void) => {
    end(true);
    return px;
  },
}));
jest.mock('react-native-gesture-handler', () => ({
  ...jest.requireActual('react-native-gesture-handler'),
  GestureDetector: ({ children }: { children: React.ReactNode }) => jest.requireActual('react').createElement(
    jest.requireActual('react-native').View, { testID: 'arkets-trækområde' }, children,
  ),
}));
jest.mock('react-native-worklets', () => ({ scheduleOnRN: (fn: (arg: unknown) => void, arg: unknown) => fn(arg) }));
jest.mock('react-native-safe-area-context', () => ({ useSafeAreaInsets: () => ({ top: 24 }) }));
jest.mock('expo-router', () => ({ useFocusEffect: jest.requireActual('react').useEffect }));

function Ark({ start = 'lille', onTilbage = () => false, onFastHoejdePx = () => {} }: {
  start?: ArkHoejde;
  onTilbage?: () => boolean;
  onFastHoejdePx?: (px: number) => void;
}) {
  const [hoejde, setHoejde] = useState(start);
  return (
    <KortArk hoejde={hoejde} onHoejde={setHoejde} onFastHoejdePx={onFastHoejdePx} onTilbage={onTilbage}>
      <Text>Engly</Text>
    </KortArk>
  );
}

const haandtag = () => screen.getByLabelText('Arkets højde');
const aktuelHoejde = () => haandtag().props.accessibilityValue.text;

afterEach(() => jest.restoreAllMocks());

it('skifter højde ved tryk: lille → halv → hel → lille', () => {
  render(<Ark />);
  expect(aktuelHoejde()).toBe('lille');
  for (const hoejde of ['halv', 'hel', 'lille']) {
    fireEvent.press(haandtag());
    expect(aktuelHoejde()).toBe(hoejde);
  }
  expect(screen.getByText('Engly')).toBeTruthy();
});

it('giver skærmlæseren op/ned-handlinger og stopper ved yderhøjderne', () => {
  render(<Ark />);
  expect(haandtag().props.accessibilityActions).toEqual([
    { name: 'increment', label: 'Større' },
    { name: 'decrement', label: 'Mindre' },
  ]);
  for (const [actionName, hoejde] of [
    ['decrement', 'lille'], ['increment', 'halv'], ['increment', 'hel'],
    ['increment', 'hel'], ['decrement', 'halv'], ['decrement', 'lille'],
  ]) {
    fireEvent(haandtag(), 'accessibilityAction', { nativeEvent: { actionName } });
    expect(aktuelHoejde()).toBe(hoejde);
  }
});

it('giver tilbage til indholdet først, folder derefter ned og slipper tilbage ved lille', () => {
  const remove = jest.fn();
  const addEventListener = jest.spyOn(BackHandler, 'addEventListener').mockReturnValue({ remove });
  const onTilbage = jest.fn().mockReturnValueOnce(true).mockReturnValue(false);
  const { unmount } = render(<Ark start="hel" onTilbage={onTilbage} />);
  const tilbage = () => addEventListener.mock.lastCall![1]();
  act(() => expect(tilbage()).toBe(true));
  expect(aktuelHoejde()).toBe('hel');
  act(() => expect(tilbage()).toBe(true));
  expect(aktuelHoejde()).toBe('lille');
  act(() => expect(tilbage()).toBe(false));
  expect(onTilbage).toHaveBeenCalledTimes(3);
  unmount();
  expect(remove).toHaveBeenCalled();
});

it('melder lille højde som 150 pt til kortet', () => {
  const onFastHoejdePx = jest.fn();
  render(<Ark onFastHoejdePx={onFastHoejdePx} />);
  expect(onFastHoejdePx).toHaveBeenLastCalledWith(150);
});

it('lader indholdets egne scrollbevægelser gå fri af arkets træk', () => {
  render(<Ark />);
  const traekomraade = within(screen.getByTestId('arkets-trækområde'));
  expect(traekomraade.getByLabelText('Arkets højde')).toBeTruthy();
  expect(traekomraade.queryByText('Engly')).toBeNull();
});
