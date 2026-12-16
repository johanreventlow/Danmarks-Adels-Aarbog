import { fireEvent, render } from '@testing-library/react-native';
import { StyleSheet, type StyleProp, type ViewStyle } from 'react-native';
import { Skifter } from '../Skifter';

// Som i KortArk.test.tsx: reanimated uden native worklets.
jest.mock('react-native-reanimated', () => {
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

const FAMILIE = 'Familie – familien omkring personen';
const SLAEGT = 'Slægt – op og ned gennem slægten';
const SLAEGTSKAB = 'Find familieforbindelse';

function layout(width: number) {
  return { nativeEvent: { layout: { width, height: 50, x: 0, y: 0 } } };
}

function vis(props: Partial<Parameters<typeof Skifter>[0]> = {}) {
  const onVisning = jest.fn();
  const onPress = jest.fn();
  const view = render(
    <Skifter visning="familie" onVisning={onVisning} slaegtskab={{ aaben: false, onPress }} {...props} />,
  );
  return { view, onVisning, onPress };
}

test('skifteren er to faner, og den valgte er markeret', () => {
  const { view } = vis();
  // Beholderen er ikke selv et tilgængelighedselement (så ville iOS skjule fanerne); rollen står på den.
  expect(view.getByTestId('skifter-faner').props.accessibilityRole).toBe('tablist');
  expect(view.getByRole('tab', { name: FAMILIE, selected: true })).toBeOnTheScreen();
  expect(view.getByRole('tab', { name: SLAEGT, selected: false })).toBeOnTheScreen();
  expect(view.getByText('Familie')).toBeOnTheScreen();
  expect(view.getByText('Slægt')).toBeOnTheScreen();
  expect(view.queryByRole('button', { name: /Slægtled/ })).toBeNull();
});

test('et tryk på Slægt vælger generationer', () => {
  const { view, onVisning } = vis();
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  expect(onVisning).toHaveBeenCalledWith('generationer');
});

test('I familie? er en knap med navn og udvidet-tilstand', () => {
  const { view, onVisning, onPress } = vis();
  expect(view.getByRole('button', { name: SLAEGTSKAB, expanded: false })).toBeOnTheScreen();
  expect(view.getByText('I familie?')).toBeOnTheScreen();
  fireEvent.press(view.getByRole('button', { name: SLAEGTSKAB }));
  expect(onPress).toHaveBeenCalledTimes(1);

  view.rerender(<Skifter visning="familie" onVisning={onVisning} slaegtskab={{ aaben: true, onPress }} />);
  const knap = view.getByRole('button', { name: SLAEGTSKAB, expanded: true });
  expect(knap.props.accessibilityState.selected).toBeUndefined();
  expect(view.getByRole('tab', { name: FAMILIE, selected: true })).toBeOnTheScreen();
});

test('I familie? viser kun ikonet, når navnet ikke kan være der', () => {
  const { view } = vis();
  fireEvent(view.getByTestId('skifter-faner'), 'layout', layout(220));
  fireEvent(view.getByTestId('ifamilie-maal', { includeHiddenElements: true }), 'layout', layout(130));
  fireEvent(view.getByTestId('skifter-raekke'), 'layout', layout(320));
  expect(view.queryByText('I familie?')).toBeNull();
  expect(view.getByRole('button', { name: SLAEGTSKAB })).toBeOnTheScreen();

  fireEvent(view.getByTestId('skifter-raekke'), 'layout', layout(400));
  expect(view.getByText('I familie?')).toBeOnTheScreen();
});

// Review F1: rækken spænder hele bredden, så kun pillerne må tage tryk; resten går videre til træet.
test('rækken bag skifteren lader tryk ved siden af pillerne gå til træet', () => {
  const { view } = vis();
  expect(view.getByTestId('skifter-raekke').props.pointerEvents).toBe('box-none');
});

// Review F2: ved meget stor tekst må fanernes navne afkortes, men knappen med kun ikon må ikke klemmes.
test('ved meget stor tekst afkortes fanenavnene, og ikonknappen beholder sin trykflade', () => {
  const { view } = vis();
  fireEvent(view.getByTestId('skifter-faner'), 'layout', layout(330));
  fireEvent(view.getByTestId('ifamilie-maal', { includeHiddenElements: true }), 'layout', layout(130));
  fireEvent(view.getByTestId('skifter-raekke'), 'layout', layout(375));
  expect(view.queryByText('I familie?')).toBeNull();

  const flad = (s: unknown) => StyleSheet.flatten(s as StyleProp<ViewStyle>);
  const knap = flad(view.getByRole('button', { name: SLAEGTSKAB }).props.style);
  expect(knap.flexShrink).toBe(0);
  expect(knap.minWidth).toBeGreaterThanOrEqual(44);
  expect(flad(view.getByTestId('skifter-faner').props.style).flexShrink).toBe(1);
  for (const navn of ['Familie', 'Slægt']) {
    const tekst = view.getByText(navn);
    expect(tekst.props.numberOfLines).toBe(1);
    expect(flad(tekst.props.style).flexShrink).toBe(1);
  }
});
