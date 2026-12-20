import { act, fireEvent, render, within } from '@testing-library/react-native';
import { StyleSheet, type StyleProp, type TextStyle, type ViewStyle } from 'react-native';
import { Colors } from '@/theme/tokens';
import { runOnUISync } from 'react-native-worklets';
import { Skifter } from '../Skifter';

const mockGlidSlut: ((faerdig: boolean) => void)[] = [];

// runOnUISync kører arbejdet straks (som på UI-tråden); jest.fn, så testen kan se, at glidningen går den vej.
jest.mock('react-native-worklets', () => ({
  runOnUISync: jest.fn((fn: (...args: unknown[]) => unknown, ...args: unknown[]) => fn(...args)),
  scheduleOnRN: (fn: (...args: unknown[]) => unknown, ...args: unknown[]) => fn(...args),
}));

// Som i KortArk.test.tsx: reanimated uden native worklets.
jest.mock('react-native-reanimated', () => {
  const React = jest.requireActual('react');
  const { View } = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: { View, createAnimatedComponent: (component: unknown) => component },
    useSharedValue: (value: number) => React.useRef({ value }).current,
    // Doven som på UI-tråden: stilen læser de delte værdier, når den bruges, ikke kun ved rendering.
    useAnimatedStyle: (read: () => Record<string, unknown>) => new Proxy({}, {
      get: (_, noegle) => read()[noegle as string],
      ownKeys: () => Reflect.ownKeys(read()),
      getOwnPropertyDescriptor: (_, noegle) => ({ enumerable: true, configurable: true, value: read()[noegle as string] }),
    }),
    // Glidningens slut-callbacks gemmes, så testen selv kan afslutte glidningen.
    withTiming: (value: number, _config: unknown, slut?: (faerdig: boolean) => void) => {
      if (slut) mockGlidSlut.push(slut);
      return value;
    },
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

  const flad = (s: unknown) => StyleSheet.flatten(s as StyleProp<ViewStyle>)!;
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

// Telefontest 16/12: hak ved skift Familie → Slægt. Knoppen må ikke vente på, at den nye visning er tegnet:
// den skal sætte i gang ved selve trykket, før forælderen når at skifte visning.
test('knoppen flytter sig ved trykket, før visningen skifter', () => {
  const { view, onVisning } = vis();
  const ramme = (x: number, width: number) => ({ nativeEvent: { layout: { x, y: 0, width, height: 44 } } });
  fireEvent(view.getByRole('tab', { name: FAMILIE }), 'layout', ramme(3, 100));
  fireEvent(view.getByRole('tab', { name: SLAEGT }), 'layout', ramme(105, 90));
  const knop = () => StyleSheet.flatten(view.getByTestId('skifter-knop').props.style);
  expect(knop()).toMatchObject({ left: 3, width: 100 });

  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  // Forælderen har endnu ikke givet visning="generationer" tilbage.
  expect(knop()).toMatchObject({ left: 105, width: 90 });
  expect(onVisning).not.toHaveBeenCalled();
});

// Telefontest 16/12 (videoklip): knoppen stod stille i 5 billeder og sprang så. Reanimated (iOS, uden
// IOS_SYNCHRONOUSLY_UPDATE_UI_PROPS) sætter sine opdateringer på pause, mens React lægger den tunge Slægt-visning
// ind. Glidningen startes derfor synkront på UI-tråden, og skærmen får først besked, når knoppen er fremme.
test('skærmen skifter først, når knoppen er nået frem', () => {
  const { view, onVisning } = vis();
  const ramme = (x: number, width: number) => ({ nativeEvent: { layout: { x, y: 0, width, height: 44 } } });
  fireEvent(view.getByRole('tab', { name: FAMILIE }), 'layout', ramme(3, 100));
  fireEvent(view.getByRole('tab', { name: SLAEGT }), 'layout', ramme(105, 90));
  const ui = jest.mocked(runOnUISync);
  ui.mockClear();
  mockGlidSlut.length = 0;

  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  expect(ui).toHaveBeenCalledTimes(1);
  expect(onVisning).not.toHaveBeenCalled();
  mockGlidSlut.forEach((slut) => slut(true));
  expect(onVisning).toHaveBeenCalledTimes(1);
  expect(onVisning).toHaveBeenCalledWith('generationer');
});

test('en afbrudt glidning skifter ikke skærmen; det næste tryk gør', () => {
  const { view, onVisning } = vis();
  const ramme = (x: number, width: number) => ({ nativeEvent: { layout: { x, y: 0, width, height: 44 } } });
  fireEvent(view.getByRole('tab', { name: FAMILIE }), 'layout', ramme(3, 100));
  fireEvent(view.getByRole('tab', { name: SLAEGT }), 'layout', ramme(105, 90));
  mockGlidSlut.length = 0;

  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  const foerste = [...mockGlidSlut];
  mockGlidSlut.length = 0;
  fireEvent.press(view.getByRole('tab', { name: FAMILIE }));
  foerste.forEach((slut) => slut(false));
  expect(onVisning).not.toHaveBeenCalled();
  mockGlidSlut.forEach((slut) => slut(true));
  expect(onVisning).toHaveBeenCalledTimes(1);
  expect(onVisning).toHaveBeenCalledWith('familie');
});

// Telefontest 16/12 (videoklip 2): når knoppen var fremme, stod farverne stadig som før, til skærmen skiftede, og
// så sprang tekst og ikon. Fanerne står derfor altid gråt på lyst, og knoppen bærer sin egen lyse kopi af fanerne,
// beskåret til knoppen: farven følger knoppen, ikke visningen.
test('fanernes farver følger knoppen, ikke visningen', () => {
  const { view } = vis();
  const ramme = (x: number, width: number) => ({ nativeEvent: { layout: { x, y: 0, width, height: 44 } } });
  fireEvent(view.getByRole('tab', { name: FAMILIE }), 'layout', ramme(3, 100));
  fireEvent(view.getByRole('tab', { name: SLAEGT }), 'layout', ramme(105, 90));
  fireEvent(view.getByTestId('skifter-faner'), 'layout', layout(198));

  const farve = (el: { props: Record<string, unknown> }) => StyleSheet.flatten(el.props.style as StyleProp<TextStyle>)!.color;
  // Fanerne selv: grå, også den valgte.
  expect(farve(within(view.getByRole('tab', { name: FAMILIE })).getByText('Familie'))).toBe(Colors.inkMuted);
  expect(farve(within(view.getByRole('tab', { name: SLAEGT })).getByText('Slægt'))).toBe(Colors.inkMuted);
  // Knoppens kopi: lys på bordeaux, skjult for skærmlæseren og uden tryk.
  const kopi = view.getByTestId('skifter-knop-kopi', { includeHiddenElements: true });
  expect(kopi.props.pointerEvents).toBe('none');
  for (const navn of ['Familie', 'Slægt']) {
    expect(farve(within(kopi).getByText(navn, { includeHiddenElements: true }))).toBe(Colors.onBordeaux);
  }
  expect(StyleSheet.flatten(view.getByTestId('skifter-knop').props.style).overflow).toBe('hidden');
});

// Telefon 16/12: fanernes grå tekst lå oven på knoppen og dækkede dens lyse kopi. Knoppen tegnes øverst.
test('knoppen ligger oven på fanerne', () => {
  const { view } = vis();
  const ramme = (x: number, width: number) => ({ nativeEvent: { layout: { x, y: 0, width, height: 44 } } });
  fireEvent(view.getByRole('tab', { name: FAMILIE }), 'layout', ramme(3, 100));
  fireEvent(view.getByRole('tab', { name: SLAEGT }), 'layout', ramme(105, 90));
  const boern = view.getByTestId('skifter-faner').children as { props: { testID?: string } }[];
  expect(boern.at(-1)!.props.testID).toBe('skifter-knop');
});

// Telefon 16/12: knoppen sad fast på Familie. En ny tegning under glidningen (visningen stadig 'familie') trak knoppen
// tilbage og afbrød glidningen, og det ventende skift blokerede derefter nye tryk.
test('en ny tegning under glidningen trækker ikke knoppen tilbage', () => {
  const { view, onVisning, onPress } = vis();
  const ramme = (x: number, width: number) => ({ nativeEvent: { layout: { x, y: 0, width, height: 44 } } });
  fireEvent(view.getByRole('tab', { name: FAMILIE }), 'layout', ramme(3, 100));
  fireEvent(view.getByRole('tab', { name: SLAEGT }), 'layout', ramme(105, 90));
  const knop = () => StyleSheet.flatten(view.getByTestId('skifter-knop').props.style);
  mockGlidSlut.length = 0;

  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  view.rerender(<Skifter visning="familie" onVisning={onVisning} slaegtskab={{ aaben: true, onPress }} />);
  expect(knop()).toMatchObject({ left: 105, width: 90 });
});

test('en afbrudt glidning låser ikke skifteren', () => {
  const { view, onVisning } = vis();
  const ramme = (x: number, width: number) => ({ nativeEvent: { layout: { x, y: 0, width, height: 44 } } });
  fireEvent(view.getByRole('tab', { name: FAMILIE }), 'layout', ramme(3, 100));
  fireEvent(view.getByRole('tab', { name: SLAEGT }), 'layout', ramme(105, 90));
  mockGlidSlut.length = 0;

  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  mockGlidSlut.splice(0).forEach((slut) => slut(false)); // fx afbrudt af systemet
  fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
  mockGlidSlut.splice(0).forEach((slut) => slut(true));
  expect(onVisning).toHaveBeenCalledWith('generationer');
});

test('udebliver glidningens slut-signal, skifter skærmen alligevel kort efter', () => {
  jest.useFakeTimers();
  try {
    const { view, onVisning } = vis();
    const ramme = (x: number, width: number) => ({ nativeEvent: { layout: { x, y: 0, width, height: 44 } } });
    fireEvent(view.getByRole('tab', { name: FAMILIE }), 'layout', ramme(3, 100));
    fireEvent(view.getByRole('tab', { name: SLAEGT }), 'layout', ramme(105, 90));
    mockGlidSlut.length = 0;

    fireEvent.press(view.getByRole('tab', { name: SLAEGT }));
    expect(onVisning).not.toHaveBeenCalled();
    act(() => { jest.advanceTimersByTime(600); });
    expect(onVisning).toHaveBeenCalledTimes(1);
    expect(onVisning).toHaveBeenCalledWith('generationer');
    mockGlidSlut.splice(0).forEach((slut) => slut(true)); // et sent signal melder ikke igen
    expect(onVisning).toHaveBeenCalledTimes(1);
  } finally {
    jest.useRealTimers();
  }
});
