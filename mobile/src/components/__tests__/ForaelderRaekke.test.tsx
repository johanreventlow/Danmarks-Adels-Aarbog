// Forælderrækken som sider (#715): bladring mellem far og mor, træk-kontrakten og tilgængelighed. Opdigtede personer.
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
const mockPush = jest.fn();
jest.mock('expo-router', () => ({ useRouter: () => ({ push: mockPush }) }));

import { buildModel, traeTitel, type Db } from '@daa/core';
import { act, fireEvent, render, screen, within } from '@testing-library/react-native';
import { useRef } from 'react';
import { AccessibilityInfo, Animated, ScrollView, StyleSheet, type ScrollViewInstance } from 'react-native';
import { ForaelderRaekke } from '../ForaelderRaekke';
import { boernIBogensOrden, buildSnapPath } from '../../data/selectors';
import type { AppPerson, Model } from '../../data/types';
import { useStore } from '../../store/useStore';
import { Colors } from '../../theme/tokens';

const B = 390;
const mk = (id: string, name: string, born: number, koen: 'mand' | 'kvinde' | null = null): AppPerson =>
  ({ id, name, born, died: null, years: `* ${born}`, title: '', bio: '', privat: false, koen } as AppPerson);

// Olav → Karl, Jens ; Niels → Else, Anna ; Karl + Else (+ evt. Bodil) → Ida → Per.
function byg({ bodil = false, udenMor = false } = {}): Model {
  const db: Db = {
    persons: [mk('olav', 'Olav Holm', 1640, 'mand'), mk('karl', 'Karl Holm', 1670, 'mand'), mk('jens', 'Jens Holm', 1672, 'mand'),
      mk('niels', 'Niels Brun', 1640, 'mand'), mk('else', 'Else Brun', 1672, 'kvinde'), mk('anna', 'Anna Brun', 1674, 'kvinde'),
      mk('bodil', 'Bodil Sand', 1673, 'kvinde'), mk('ida', 'Ida Lindeborg', 1700, 'kvinde'), mk('per', 'Per Lindeborg', 1730, 'mand')],
    unions: [
      { id: 'uo', p1: 'olav', p2: null, p2_name: null, year: null },
      { id: 'un', p1: 'niels', p2: null, p2_name: null, year: null },
      { id: 'uk', p1: 'karl', p2: 'else', p2_name: null, year: null },
      { id: 'ui', p1: 'ida', p2: null, p2_name: null, year: null },
    ],
    parentChild: [
      { child: 'karl', parent: 'olav', union: 'uo' }, { child: 'jens', parent: 'olav', union: 'uo' },
      { child: 'else', parent: 'niels', union: 'un' }, { child: 'anna', parent: 'niels', union: 'un' },
      { child: 'ida', parent: 'karl', union: 'uk' },
      ...(udenMor ? [] : [{ child: 'ida', parent: 'else', union: 'uk' }]),
      ...(bodil ? [{ child: 'ida', parent: 'bodil', union: 'uk' }] : []),
      { child: 'per', parent: 'ida', union: 'ui' },
    ],
  };
  return { ...buildModel(db), canonicalIdById: {}, parentsUnknownByPerson: {} } as Model;
}

function start(model: Model, valg: Record<string, string> = {}) {
  const snap = buildSnapPath(model, 'ida', null, 'mand', valg);
  useStore.setState({
    model, aktivtTrae: 'dit', visning: 'generationer', focusId: 'ida', anchorId: 'ida',
    snapPath: snap.path, snapDepth: snap.depth, foraeldreValg: valg, sporLinje: 'mand',
  });
}

const vaelg = jest.fn();
const traekStatus = jest.fn();

// Som VariantC: props fra storen, stiversion tælles op ved hver ny sti.
function Ramme({ maal = null, note = null }: { maal?: string | null; note?: string | null }) {
  const snapPath = useStore((s) => s.snapPath);
  const snapDepth = useStore((s) => s.snapDepth);
  const model = useStore((s) => s.model)!;
  const v = useRef({ snapPath, snapDepth, n: 0 });
  if (v.current.snapPath !== snapPath || v.current.snapDepth !== snapDepth) v.current = { snapPath, snapDepth, n: v.current.n + 1 };
  const barn = snapPath[snapDepth];
  const d = snapDepth - 1;
  const vistRaekke = d === 0 ? [snapPath[0]] : boernIBogensOrden(model, snapPath[d - 1]).map((p) => p.id);
  return (
    <ForaelderRaekke model={model} barn={barn} vist={snapPath[d]} vistRaekke={vistRaekke} bredde={B} traeNoegle="dit"
      stiVersion={v.current.n} maalForaelder={maal} note={note} onTraekStatus={traekStatus}
      onVaelg={(f) => { vaelg(f); useStore.getState().vaelgForaelder(barn, f); }} onSoeskende={jest.fn()} />
  );
}

const sider = () => screen.UNSAFE_getByType(ScrollView);
const vist = () => useStore.getState().snapPath[useStore.getState().snapDepth - 1];
const begynd = () => fireEvent(sider(), 'scrollBeginDrag', { nativeEvent: { contentOffset: { x: 0, y: 0 } } });
const momentum = (x: number) => fireEvent(sider(), 'momentumScrollEnd', { nativeEvent: { contentOffset: { x, y: 0 } } });
const slip = (x: number, target?: number) => fireEvent(sider(), 'scrollEndDrag', {
  nativeEvent: { contentOffset: { x, y: 0 }, ...(target === undefined ? {} : { targetContentOffset: { x: target, y: 0 } }) },
});

beforeEach(() => {
  useStore.setState(useStore.getInitialState(), true);
  vaelg.mockClear();
  traekStatus.mockClear();
  mockPush.mockClear();
});
afterEach(() => jest.restoreAllMocks());

describe('sider og prikker', () => {
  test('to sider → to prikker, den viste er aktiv; rækken kan bladres', async () => {
    start(byg());
    await render(<Ramme />);
    const prikker = screen.getAllByTestId(/^foraelder-prik/);
    expect(prikker).toHaveLength(2);
    expect(prikker.map((p) => p.props.testID)).toEqual(['foraelder-prik-aktiv', 'foraelder-prik']);
    expect(StyleSheet.flatten(prikker[0].props.style)).toMatchObject({ backgroundColor: Colors.inkMuted });
    expect(StyleSheet.flatten(prikker[1].props.style)).toMatchObject({
      backgroundColor: Colors.surfaceSunken, borderColor: Colors.inkMutedOnInverse,
    });
    expect(sider().props).toMatchObject({ pagingEnabled: true, scrollEnabled: true, contentOffset: { x: 0, y: 0 } });
  });

  test('FAR/MOR står over kortet, og kortet har titlen som søskendekortene', async () => {
    const model = byg();
    model.byId.karl = { ...model.byId.karl, title: 'Greve' };
    expect(traeTitel(model, 'karl')).toBe('Greve');
    start(model);
    await render(<Ramme />);
    const kort = screen.getByRole('button', { name: 'Far, Karl Holm, 1 af 2' });
    expect(within(kort).queryByText('FAR')).toBeNull();
    expect(within(kort).getByText('Greve')).toBeOnTheScreen();
    expect(StyleSheet.flatten(kort.props.style).paddingBottom).toBeUndefined();
    const etiket = screen.getByTestId('foraelder-etiket', { includeHiddenElements: true });
    const linje = screen.getByTestId('foraelder-etiketlinje');
    expect(StyleSheet.flatten(linje.props.style)).toMatchObject({ position: 'absolute', top: -14 });
    expect(within(etiket).getByText('FAR', { includeHiddenElements: true })).toBeTruthy();
  });

  test('én forælder → ingen prikker, intet stryg', async () => {
    start(byg({ udenMor: true }));
    await render(<Ramme />);
    expect(screen.queryAllByTestId(/^foraelder-prik/)).toHaveLength(0);
    expect(sider().props.scrollEnabled).toBe(false);
  });

  test('vejviserens målforælder giver prikken en glorie', async () => {
    start(byg());
    await render(<Ramme maal="else" />);
    expect(within(screen.getByTestId('foraelder-prik-glorie')).getByTestId('foraelder-prik')).toBeOnTheScreen();
  });

  test('skjult side: forælderen centreret med sine søskende, ikke sit eget barn', async () => {
    start(byg());
    await render(<Ramme />);
    const side = screen.getByTestId('foraelder-side-else', { includeHiddenElements: true });
    expect(within(side).getByText('Anna Brun', { includeHiddenElements: true })).toBeTruthy();
    expect(within(side).getByText('Else Brun', { includeHiddenElements: true })).toBeTruthy();
    expect(within(side).queryByText('Ida Lindeborg', { includeHiddenElements: true })).toBeNull();
    const viste = screen.getByTestId('foraelder-side-karl');
    expect(within(viste).getByText('Jens Holm')).toBeOnTheScreen();
  });

  test('skjulte sider er skjult for skærmlæseren', async () => {
    start(byg());
    await render(<Ramme />);
    const skjult = screen.getByTestId('foraelder-side-else', { includeHiddenElements: true });
    expect(skjult.props).toMatchObject({ accessibilityElementsHidden: true, importantForAccessibility: 'no-hide-descendants' });
    expect(screen.queryByText('Else Brun')).toBeNull();
    expect(screen.getByRole('button', { name: 'Far, Karl Holm, 1 af 2' })).toBeOnTheScreen();
  });

  test('tryk på forælderkortet åbner profilen', async () => {
    start(byg());
    await render(<Ramme />);
    fireEvent.press(screen.getByRole('button', { name: 'Far, Karl Holm, 1 af 2' }));
    expect(mockPush).toHaveBeenCalledWith('/person/karl');
  });

  test('kortet viser og læser udgavernes uenighed', async () => {
    const model = byg();
    model.udgaver = [{ sourceId: '1', aar: 2018, label: 'DAA 2018-20' }];
    model.indexes.udgaveUenigByEdge = { 'ida|karl': { unions: ['uk'], sourceIds: ['1'] } };
    start(model);
    await render(<Ramme />);
    const kort = screen.getByRole('button', { name: 'Far, Karl Holm, 1 af 2, Udgaverne er uenige, DAA 2018-20' });
    expect(within(kort).getByText('Udgaverne er uenige')).toBeOnTheScreen();
  });
});

describe('træk-kontrakten', () => {
  test('træk til nabosiden vælger den én gang', async () => {
    start(byg());
    await render(<Ramme />);
    begynd();
    expect(traekStatus).toHaveBeenLastCalledWith('vandret');
    slip(B * 0.7);
    expect(traekStatus).toHaveBeenLastCalledWith('slip');
    expect(vaelg).not.toHaveBeenCalled(); // Android: slip uden mål afgør intet
    momentum(B);
    expect(vaelg.mock.calls).toEqual([['else']]);
    expect(vist()).toBe('else');
  });

  test('slut-event uden forudgående træk gør intet', async () => {
    start(byg());
    await render(<Ramme />);
    momentum(B);
    expect(vaelg).not.toHaveBeenCalled();
    expect(vist()).toBe('karl');
  });

  test('hurtigt træk forbi nabosiden vælger kun nabosiden', async () => {
    start(byg({ bodil: true }));
    await render(<Ramme />);
    begynd();
    momentum(2 * B);
    expect(vaelg.mock.calls).toEqual([['bodil']]);
  });

  test('dobbelt slut-event for samme træk giver ét kald', async () => {
    start(byg());
    await render(<Ramme />);
    begynd();
    slip(B * 0.6, B); // iOS: målet kendes ved slip
    momentum(B);
    expect(vaelg.mock.calls).toEqual([['else']]);
  });

  test('sent slut-event fra forrige træk, også efter næste træk er begyndt, gør intet', async () => {
    start(byg());
    await render(<Ramme />);
    begynd();
    momentum(B);
    expect(vist()).toBe('else');
    momentum(B);
    begynd();
    momentum(B);
    expect(vaelg.mock.calls).toEqual([['else']]);
    expect(vist()).toBe('else');
  });

  test('programmatisk rul giver intet skift', async () => {
    start(byg());
    await render(<Ramme />);
    begynd();
    momentum(B);
    vaelg.mockClear();
    momentum(B); // synken efter skiftet
    momentum(0);
    expect(vaelg).not.toHaveBeenCalled();
    expect(vist()).toBe('else');
  });

  test('træk, der ender mellem sider, ruller tilbage til den viste side', async () => {
    start(byg());
    await render(<Ramme />);
    const rul = jest.spyOn(sider().instance as ScrollViewInstance, 'scrollTo');
    begynd();
    momentum(B * 0.5);
    expect(vaelg).not.toHaveBeenCalled();
    expect(rul).toHaveBeenLastCalledWith({ x: 0, animated: true });
  });

  test('iOS-mål mellem sider ved slip afgør intet; hvilepositionen afgør', async () => {
    start(byg());
    await render(<Ramme />);
    const rul = jest.spyOn(sider().instance as ScrollViewInstance, 'scrollTo');
    rul.mockClear(); // mock-komponentens scrollTo deles af alle instanser
    begynd();
    slip(B * 0.4, B * 0.4);
    expect(rul).not.toHaveBeenCalled();
    expect(vaelg).not.toHaveBeenCalled();
    momentum(B);
    expect(vaelg.mock.calls).toEqual([['else']]);
  });

  test('skift ved iOS-slip: synken afbryder ikke decelerationen, og contentOffset står fast', async () => {
    start(byg());
    await render(<Ramme />);
    const rul = jest.spyOn(sider().instance as ScrollViewInstance, 'scrollTo');
    rul.mockClear();
    begynd();
    slip(B * 0.6, B);
    expect(vaelg.mock.calls).toEqual([['else']]);
    expect(rul).not.toHaveBeenCalled();
    expect(sider().props.contentOffset).toEqual({ x: 0, y: 0 });
    momentum(B); // decelerationen lander på den viste side: intet
    expect(vaelg.mock.calls).toEqual([['else']]);
    expect(rul).not.toHaveBeenCalled();
  });

  test('skift via skærmlæserhandling ruller stadig rækken', async () => {
    start(byg());
    await render(<Ramme />);
    const rul = jest.spyOn(sider().instance as ScrollViewInstance, 'scrollTo');
    rul.mockClear();
    fireEvent(screen.getByRole('button', { name: 'Far, Karl Holm, 1 af 2' }), 'accessibilityAction', { nativeEvent: { actionName: 'vis-else' } });
    expect(rul.mock.calls).toEqual([[{ x: B, animated: false }]]);
  });

  test('synken ruller forælderrækken til den nye side uden animation', async () => {
    start(byg());
    await render(<Ramme />);
    const rul = jest.spyOn(sider().instance as ScrollViewInstance, 'scrollTo');
    begynd();
    momentum(B);
    expect(rul).toHaveBeenLastCalledWith({ x: B, animated: false });
  });

  test('et andet fokus eller træk i et andet træ skifter ikke', async () => {
    start(byg());
    await render(<Ramme />);
    begynd();
    act(() => useStore.setState({ aktivtTrae: 'slaegt' }));
    momentum(B);
    expect(vaelg).not.toHaveBeenCalled();
  });
});

describe('tilgængelighed', () => {
  test('»Vis mor« vælger moren, og det nye kort får fokus via sin ref', async () => {
    const native = jest.requireActual<{ findNodeHandle: unknown }>('react-native');
    const find = jest.fn().mockReturnValue(77);
    jest.spyOn(native, 'findNodeHandle', 'get').mockReturnValue(find);
    const fokus = jest.spyOn(AccessibilityInfo, 'setAccessibilityFocus').mockImplementation(() => {});
    start(byg());
    await render(<Ramme />);
    const kort = screen.getByRole('button', { name: 'Far, Karl Holm, 1 af 2' });
    expect(kort.props.accessibilityActions).toEqual([{ name: 'vis-else', label: 'Vis mor' }]);
    fireEvent(kort, 'accessibilityAction', { nativeEvent: { actionName: 'vis-else' } });
    expect(vist()).toBe('else');
    expect(find).toHaveBeenLastCalledWith(expect.objectContaining({
      props: expect.objectContaining({ accessibilityLabel: 'Mor, Else Brun, 2 af 2' }),
    }));
    expect(fokus.mock.calls).toEqual([[77]]);
    expect(screen.getByRole('button', { name: 'Mor, Else Brun, 2 af 2' }).props.accessibilityActions)
      .toEqual([{ name: 'vis-karl', label: 'Vis far' }]);
  });

  test('flere sider med samme rolle: handlingen nævner navn og position', async () => {
    start(byg({ bodil: true }), { ida: 'bodil' });
    await render(<Ramme />);
    const kort = screen.getByRole('button', { name: 'Mor, Bodil Sand, 2 af 3' });
    expect(kort.props.accessibilityActions).toEqual([
      { name: 'vis-karl', label: 'Vis far' },
      { name: 'vis-else', label: 'Vis mor, Else Brun, 3 af 3' },
    ]);
  });
});

test('et sent slut-event efter linjeskift vælger ingen forælder', async () => {
  start(byg());
  await render(<Ramme />);
  begynd();
  act(() => useStore.getState().setSporLinje('kvinde'));
  momentum(B); // side 1 var mor, er nu far
  expect(vaelg).not.toHaveBeenCalled();
  expect(vist()).toBe('else');
  expect(useStore.getState().foraeldreValg).toEqual({});
});

test('sent slut-event efter linjeskift: rækken rulles tilbage til den viste side uden valg', async () => {
  start(byg());
  await render(<Ramme />);
  const rul = jest.spyOn(sider().instance as ScrollViewInstance, 'scrollTo');
  begynd();
  act(() => useStore.getState().setSporLinje('kvinde'));
  rul.mockClear(); // synken ved skiftet er ikke det, der prøves
  momentum(B); // det gamle stryg lander på side 1, mens den viste mor er side 0
  expect(rul.mock.calls).toEqual([[{ x: 0, animated: false }]]);
  expect(vaelg).not.toHaveBeenCalled();
  expect(vist()).toBe('else');
});

test('almindeligt skift: hviler rækken på den viste side, rulles der ikke en ekstra gang', async () => {
  start(byg());
  await render(<Ramme />);
  const rul = jest.spyOn(sider().instance as ScrollViewInstance, 'scrollTo');
  rul.mockClear();
  begynd();
  momentum(B);
  momentum(B);
  expect(rul.mock.calls).toEqual([[{ x: B, animated: false }]]);
});

test('kvindelinje: mor er side 1, far side 2, og swipe til far virker', async () => {
  start(byg());
  useStore.getState().setSporLinje('kvinde');
  await render(<Ramme />);
  expect(screen.getByRole('button', { name: 'Mor, Else Brun, 1 af 2' })).toBeOnTheScreen();
  begynd();
  momentum(B);
  expect(vist()).toBe('karl');
});

test('noten står på etikettens linje', async () => {
  start(byg());
  await render(<Ramme note="Hendes forældre er ikke registreret" />);
  const linje = screen.getByTestId('foraelder-etiketlinje');
  expect(StyleSheet.flatten(linje.props.style).top).toBe(-14);
  expect(within(linje).getByTestId('foraelder-note')).toHaveTextContent('Hendes forældre er ikke registreret');
});

test('forælderrækken bevarer sin instans over et skift', async () => {
  start(byg());
  await render(<Ramme />);
  const foer = sider().instance;
  begynd();
  momentum(B);
  expect(sider().instance).toBe(foer);
});

describe('forælderen falmer', () => {
  const kortOpacitet = () => {
    const kort = screen.getByRole('button', { name: /^Far, Karl Holm/ });
    return StyleSheet.flatten(kort.props.style).opacity;
  };
  const gaa = (ms: number) => act(() => { jest.advanceTimersByTime(ms); });
  const timingKald = (spy: jest.SpyInstance) => spy.mock.calls.map((c) => [c[1].toValue, c[1].duration]);
  let timing: jest.SpyInstance;

  beforeEach(() => {
    jest.useFakeTimers();
    timing = jest.spyOn(Animated, 'timing');
  });
  afterEach(() => jest.useRealTimers());

  test('i ro 0.45 og ingen animation', async () => {
    start(byg());
    await render(<Ramme />);
    expect(kortOpacitet()).toBe(0.45);
    expect(timing).not.toHaveBeenCalled();
  });

  test('vandret træk → 0.75 over 150 ms', async () => {
    start(byg());
    await render(<Ramme />);
    act(() => begynd());
    expect(timingKald(timing)).toEqual([[0.75, 150]]);
  });

  test('slip: ingen ændring før 1000 ms, derefter 0.45 over 300 ms', async () => {
    start(byg());
    await render(<Ramme />);
    act(() => begynd());
    timing.mockClear();
    act(() => slip(0));
    gaa(999);
    expect(timing).not.toHaveBeenCalled();
    gaa(1);
    expect(timingKald(timing)).toEqual([[0.45, 300]]);
  });

  test('nyt vandret træk ved 500 ms rydder timeren', async () => {
    start(byg());
    await render(<Ramme />);
    act(() => begynd());
    act(() => slip(0));
    gaa(500);
    timing.mockClear();
    act(() => begynd());
    expect(timingKald(timing)).toEqual([[0.75, 150]]);
    timing.mockClear();
    gaa(2000);
    expect(timing).not.toHaveBeenCalled();
  });

  test('dobbelt slip giver én timer', async () => {
    start(byg());
    await render(<Ramme />);
    act(() => begynd());
    act(() => slip(0));
    gaa(600);
    act(() => slip(0));
    timing.mockClear();
    gaa(400);
    expect(timingKald(timing)).toEqual([[0.45, 300]]);
    gaa(5000);
    expect(timing).toHaveBeenCalledTimes(1);
  });

  test('målforælder holder 0.75 uden timer', async () => {
    start(byg());
    await render(<Ramme maal="else" />);
    expect(kortOpacitet()).toBe(0.75);
    act(() => begynd());
    act(() => slip(0));
    timing.mockClear();
    gaa(3000);
    expect(timing).not.toHaveBeenCalled();
    expect(kortOpacitet()).toBe(0.75);
  });

  test('reduceret bevægelse: værdien sættes uden timing', async () => {
    jest.spyOn(AccessibilityInfo, 'isReduceMotionEnabled').mockResolvedValue(true);
    start(byg());
    await render(<Ramme />);
    await act(async () => { await Promise.resolve(); });
    act(() => begynd());
    expect(kortOpacitet()).toBe(0.75);
    act(() => slip(0));
    gaa(1000);
    expect(kortOpacitet()).toBe(0.45);
    expect(timing).not.toHaveBeenCalled();
  });

  test('lodret træk (intet vandret) animerer ikke', async () => {
    start(byg());
    await render(<Ramme />);
    gaa(3000);
    expect(timing).not.toHaveBeenCalled();
    expect(kortOpacitet()).toBe(0.45);
  });

  test('unmount rydder timeren', async () => {
    start(byg());
    const { unmount } = await render(<Ramme />);
    act(() => begynd());
    act(() => slip(0));
    timing.mockClear();
    unmount();
    gaa(2000);
    expect(timing).not.toHaveBeenCalled();
  });

  test('prikkerne ligger uden for det animerede kort og dæmpes aldrig', async () => {
    start(byg());
    await render(<Ramme />);
    act(() => begynd());
    let n: { props: { style?: unknown }; parent: unknown } | null = screen.getByTestId('foraelder-prik-aktiv');
    while (n) {
      const o = (StyleSheet.flatten(n.props.style as object) as { opacity?: number } | undefined)?.opacity;
      expect(o === undefined || o === 1).toBe(true);
      n = n.parent as typeof n;
    }
  });
});
