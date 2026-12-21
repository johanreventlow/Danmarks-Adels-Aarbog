import { act, fireEvent, render, screen, within } from '@testing-library/react-native';
import { useState, type ReactNode } from 'react';
import { BackHandler, Text } from 'react-native';
import { Gesture, PointerType, State, type GestureStateChangeEvent, type PanGestureHandlerEventPayload } from 'react-native-gesture-handler';
import { KortArk, type ArkHoejde } from '../kort/KortArk';

let mockPan: ReturnType<typeof Gesture.Pan>;
let mockIndholdsPan: ReturnType<typeof Gesture.Pan>;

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
  GestureDetector: ({ children, gesture }: { children: ReactNode; gesture: typeof mockPan }) => {
    const testId = (gesture as unknown as { config?: { testId?: string } }).config?.testId;
    if (testId) mockIndholdsPan = gesture;
    else mockPan = gesture;
    return jest.requireActual('react').createElement(
      jest.requireActual('react-native').View, { testID: testId ?? 'arkets-trækområde' }, children,
    );
  },
}));
jest.mock('react-native-worklets', () => ({ scheduleOnRN: (fn: (arg: unknown) => void, arg: unknown) => fn(arg) }));
jest.mock('react-native-safe-area-context', () => ({ useSafeAreaInsets: () => ({ top: 24 }) }));
jest.mock('expo-router', () => ({ useFocusEffect: jest.requireActual('react').useEffect }));

function Ark({ start = 'lille', hoved, onTilbage = () => false, onFastHoejdePx = () => {} }: {
  start?: ArkHoejde;
  hoved?: ReactNode;
  onTilbage?: () => boolean;
  onFastHoejdePx?: (px: number) => void;
}) {
  const [hoejde, setHoejde] = useState(start);
  return (
    <KortArk hoejde={hoejde} hoved={hoved} onHoejde={setHoejde} onFastHoejdePx={onFastHoejdePx} onTilbage={onTilbage}>
      <Text>Engly</Text>
    </KortArk>
  );
}

const haandtag = () => screen.getByLabelText('Arkets højde');
const aktuelHoejde = () => haandtag().props.accessibilityValue.text;

afterEach(() => jest.restoreAllMocks());

it('skifter højde ved tryk: lille → halv → hel → skjult → lille', () => {
  render(<Ark />);
  expect(aktuelHoejde()).toBe('lille');
  for (const hoejde of ['halv', 'hel', 'skjult', 'lille']) {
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
    ['decrement', 'skjult'], ['decrement', 'skjult'], ['increment', 'lille'], ['increment', 'halv'],
    ['increment', 'hel'], ['increment', 'hel'], ['decrement', 'halv'], ['decrement', 'lille'],
  ]) {
    fireEvent(haandtag(), 'accessibilityAction', { nativeEvent: { actionName } });
    expect(aktuelHoejde()).toBe(hoejde);
  }
});

it('trækker ned fra lille til skjult og melder højden for det synlige greb', () => {
  const onFastHoejdePx = jest.fn();
  render(<Ark hoved={<Text>Steder</Text>} onFastHoejdePx={onFastHoejdePx} />);
  const start: GestureStateChangeEvent<PanGestureHandlerEventPayload> = {
    handlerTag: 1, state: State.ACTIVE, oldState: State.BEGAN, numberOfPointers: 1, pointerType: PointerType.TOUCH,
    x: 0, y: 0, absoluteX: 0, absoluteY: 0, translationX: 0, translationY: 0, velocityX: 0, velocityY: 0,
  };
  act(() => {
    const { onStart, onUpdate, onEnd } = mockPan.handlers;
    onStart?.(start);
    onUpdate?.({ ...start, translationY: 100 });
    onEnd?.({ ...start, state: State.END, oldState: State.ACTIVE, translationY: 100 }, true);
  });
  expect(aktuelHoejde()).toBe('skjult');
  expect(onFastHoejdePx).toHaveBeenLastCalledWith(56);
  expect(screen.queryByText('Steder')).toBeNull();
  expect(screen.queryByText('Engly')).toBeNull();
  fireEvent.press(haandtag());
  expect(aktuelHoejde()).toBe('lille');
  expect(screen.getByText('Engly')).toBeOnTheScreen();
});

it('lader Android håndtere tilbage i skjult højde uden et valg', () => {
  const back = jest.spyOn(BackHandler, 'addEventListener').mockReturnValue({ remove: jest.fn() });
  render(<Ark />);
  fireEvent(haandtag(), 'accessibilityAction', { nativeEvent: { actionName: 'decrement' } });
  act(() => expect(back.mock.lastCall![1]({ type: 'hardwareBackPress', timeStamp: 0 })).toBe(false));
  expect(aktuelHoejde()).toBe('skjult');
});

it('giver tilbage til indholdet først, folder derefter ned og slipper tilbage ved lille', () => {
  const remove = jest.fn();
  const addEventListener = jest.spyOn(BackHandler, 'addEventListener').mockReturnValue({ remove });
  const onTilbage = jest.fn().mockReturnValueOnce(true).mockReturnValue(false);
  const { unmount } = render(<Ark start="hel" onTilbage={onTilbage} />);
  const tilbage = () => addEventListener.mock.lastCall![1]({ type: 'hardwareBackPress', timeStamp: 0 });
  act(() => expect(tilbage()).toBe(true));
  expect(aktuelHoejde()).toBe('hel');
  act(() => expect(tilbage()).toBe(true));
  expect(aktuelHoejde()).toBe('lille');
  act(() => expect(tilbage()).toBe(false));
  expect(onTilbage).toHaveBeenCalledTimes(3);
  unmount();
  expect(remove).toHaveBeenCalled();
});

it.each([['lille', true], ['halv', false], ['hel', false]] as const)(
  'listen trækker arket i højden %s: %s', (start, traekker) => {
    render(<Ark start={start} />);
    const config = (mockIndholdsPan as unknown as { config: { enabled?: boolean } }).config;
    expect(config.enabled !== false).toBe(traekker);
  },
);

it('melder lille højde som 150 pt til kortet', () => {
  const onFastHoejdePx = jest.fn();
  render(<Ark onFastHoejdePx={onFastHoejdePx} />);
  expect(onFastHoejdePx).toHaveBeenLastCalledWith(150);
});

it('har et greb på mindst 56 pt og lader hovedet trække, mens listen kan scrolle', () => {
  render(<Ark hoved={<Text>Steder</Text>} />);
  const traekomraade = within(screen.getByTestId('arkets-trækområde'));
  expect(traekomraade.getByText('Steder')).toBeOnTheScreen();
  expect(traekomraade.getByLabelText('Arkets højde').props.style.minHeight).toBeGreaterThanOrEqual(56);
  expect(traekomraade.queryByText('Engly')).toBeNull();
});
