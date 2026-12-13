import { buildModel, type AppPerson } from '@daa/core';
import { act, fireEvent, render, screen, within } from '@testing-library/react-native';
import type { ComponentProps } from 'react';
import { AccessibilityInfo, Modal, Platform, ScrollView } from 'react-native';
import { SammenlignArk } from '../SammenlignArk';

const mockPush = jest.fn();
jest.mock('expo-router', () => ({ useRouter: () => ({ push: mockPush }) }));
jest.mock('@/store/useStore', () => ({
  useStore: (select: (state: { model: typeof mockModel }) => unknown) => select({ model: mockModel }),
}));

const person = (id: string, name: string, years: string): AppPerson => ({
  id, name, years, koen: 'mand', born: null, died: null, title: '', bio: '', privat: false,
});
const mockModel = buildModel({
  persons: [
    person('birk', 'Birk Prøvesen', '1830–1890'),
    person('asger', 'Asger Prøvesen', '1800–1860'),
    person('anna', 'Anna Eksempelsen', '1831–1891'),
  ],
  unions: [{ id: 'par', p1: 'birk', p2: 'anna', p2_name: null, year: null }],
  parentChild: [{ child: 'birk', parent: 'asger', union: 'foraeldre', konfidens: 'formodet' }],
});

function props(overrides: Partial<ComponentProps<typeof SammenlignArk>> = {}): ComponentProps<typeof SammenlignArk> {
  return {
    visible: true, fraId: 'birk', tilId: 'asger', startEtiket: 'Dig', offlineTilMangler: false,
    fraForslag: [{ id: 'birk', etiket: '★ Mig' }],
    onVaelgFra: jest.fn(), onVaelgTil: jest.fn(), onTrin: jest.fn(),
    onVisTil: jest.fn(), onLuk: jest.fn(), ...overrides,
  };
}

const fra = 'Fra: Birk Prøvesen. Skift';
const til = 'Til: Asger Prøvesen. Skift';
const skift = (name: string) => fireEvent.press(screen.getByRole('button', { name }));
const modal = () => screen.UNSAFE_getByType(Modal);

afterEach(() => {
  mockPush.mockClear();
  jest.restoreAllMocks();
  jest.useRealTimers();
});

test('arket viser titel uden indledning, Fra og Til med Skift', async () => {
  await render(<SammenlignArk {...props()} />);
  expect(screen.getByRole('header', { name: 'Find familieforbindelse' })).toBeOnTheScreen();
  const indhold = within(screen.UNSAFE_getByType(ScrollView));
  expect(indhold.queryByRole('header', { name: 'Find familieforbindelse' })).toBeNull();
  expect(indhold.queryByRole('button', { name: 'Luk' })).toBeNull();
  expect(indhold.queryByText('Er vi i familie?')).toBeNull();
  expect(within(screen.getByRole('button', { name: fra })).getByText('FRA')).toBeOnTheScreen();
  expect(within(screen.getByRole('button', { name: til })).getByText('TIL')).toBeOnTheScreen();
  expect(within(screen.getByRole('button', { name: fra })).getByText('Skift')).toBeOnTheScreen();
  expect(within(screen.getByRole('button', { name: til })).getByText('Skift')).toBeOnTheScreen();
});

test('før valg uden Til', async () => {
  await render(<SammenlignArk {...props({ tilId: null })} />);
  expect(screen.getByText('Vælg Fra og Til for at se slægtskabet.')).toBeOnTheScreen();
  expect(screen.getByRole('button', { name: 'Til: vælg person' })).toBeOnTheScreen();
  expect(screen.queryByRole('button', { name: 'Ryd valget' })).toBeNull();
});

test('svar og vejtrin ved blodsforbindelse', async () => {
  await render(<SammenlignArk {...props()} />);
  expect(screen.getByText('Far & søn')).toBeOnTheScreen();
  expect(screen.getByText('JA · 1 LED')).toBeOnTheScreen();
  expect(screen.getAllByRole('link')).toHaveLength(2);
  expect(screen.getByRole('link', { name: /FORMODET, Asger Prøvesen, 1800–1860/ })).toBeOnTheScreen();
});

test('ægteskab viser et klikbart ægtefælletrin med rude og uden ledtæller', async () => {
  const p = props({ tilId: 'anna' });
  await render(<SammenlignArk {...p} />);
  expect(screen.getByText('Din ægtefælle')).toBeOnTheScreen();
  expect(screen.queryByText(/^JA ·/)).toBeNull();
  expect(screen.getAllByRole('link')).toHaveLength(2);
  const trin = screen.getByRole('link', { name: /ÆGTEFÆLLE TIL BIRK PRØVESEN, Anna Eksempelsen/ });
  expect(within(trin).getByTestId('aegteskab-led')).toBeOnTheScreen();
  fireEvent.press(trin);
  expect(p.onTrin).toHaveBeenCalledWith('anna', 0);
});

test('Skift viser søgevælgeren inde i arket og Annullér vender tilbage', async () => {
  const find = jest.fn().mockReturnValue(421);
  jest.spyOn(jest.requireActual('react-native'), 'findNodeHandle', 'get').mockReturnValue(find);
  const fokus = jest.spyOn(AccessibilityInfo, 'setAccessibilityFocus').mockImplementation(() => {});
  jest.useFakeTimers();
  await render(<SammenlignArk {...props()} />);
  await act(async () => { skift(til); });
  expect(screen.getByPlaceholderText('Søg navn…')).toBeOnTheScreen();
  expect(screen.queryByText('FRA')).toBeNull();
  expect(screen.UNSAFE_getAllByType(Modal)).toHaveLength(1);
  await act(async () => { skift('Annullér'); });
  expect(screen.queryByPlaceholderText('Søg navn…')).toBeNull();
  await act(async () => { jest.advanceTimersByTime(20); });
  expect(find).toHaveBeenCalledWith(expect.objectContaining({
    props: expect.objectContaining({ accessibilityLabel: til }),
  }));
  expect(fokus).toHaveBeenLastCalledWith(421);
});

test('vejtrin kalder onTrin med rulleposition, og routeren kaldes aldrig', async () => {
  const p = props();
  await render(<SammenlignArk {...p} />);
  fireEvent.scroll(screen.UNSAFE_getByType(ScrollView), { nativeEvent: { contentOffset: { x: 0, y: 93 } } });
  fireEvent.press(screen.getByRole('link', { name: /Asger Prøvesen/ }));
  expect(p.onTrin).toHaveBeenCalledWith('asger', 93);
  expect(mockPush).not.toHaveBeenCalled();
});

test('Vis Til findes kun ved gyldigt Til, også med tomt Fra', async () => {
  const p = props({ fraId: null, tilId: 'ukendt' });
  const view = await render(<SammenlignArk {...p} />);
  expect(screen.queryByRole('button', { name: /^Vis .* i træet$/ })).toBeNull();
  await view.rerender(<SammenlignArk {...p} tilId="asger" />);
  expect(screen.getByText('Vælg Fra og Til for at se slægtskabet.')).toBeOnTheScreen();
  skift('Vis Asger Prøvesen i træet');
  expect(p.onVisTil).toHaveBeenCalledWith('asger');
});

test('Ryd valget kalder onVaelgTil(null)', async () => {
  const p = props();
  await render(<SammenlignArk {...p} />);
  const ryd = screen.getByRole('button', { name: 'Ryd valget' });
  expect(within(ryd).getByText('×')).toBeOnTheScreen();
  fireEvent.press(ryd);
  expect(p.onVaelgTil).toHaveBeenCalledWith(null);
});

test('Fra-søgningen viser ★ Mig, og Luk er synlig under søgning', async () => {
  await render(<SammenlignArk {...props()} />);
  await act(async () => { skift(fra); });
  expect(screen.getByRole('button', { name: '★ Mig' })).toBeOnTheScreen();
  expect(screen.getByRole('header', { name: 'Find familieforbindelse' })).toBeOnTheScreen();
  expect(screen.getByRole('button', { name: 'Luk' })).toBeOnTheScreen();
});

test('Til-søgningen viser genveje ved tom søgning og sætter Til ved valg', async () => {
  const p = props({ tilId: null });
  await render(<SammenlignArk {...p} />);
  await act(async () => { skift('Til: vælg person'); });
  expect(screen.getByPlaceholderText('Søg navn…')).toHaveDisplayValue('');
  await act(async () => { skift('★ Mig'); });
  expect(p.onVaelgTil).toHaveBeenCalledWith('birk');
  expect(p.onVaelgFra).not.toHaveBeenCalled();
  expect(screen.queryByPlaceholderText('Søg navn…')).toBeNull();
});

test('Luk og onRequestClose kalder onLuk', async () => {
  const p = props();
  await render(<SammenlignArk {...p} />);
  skift('Luk');
  fireEvent(modal(), 'requestClose');
  expect(p.onLuk).toHaveBeenCalledTimes(2);
  expect(modal().props).toMatchObject({ presentationStyle: 'pageSheet', allowSwipeDismissal: true });
});

test('offlineforklaring ved manglende Til', async () => {
  const p = props({ tilId: null, offlineTilMangler: true });
  await render(<SammenlignArk {...p} />);
  expect(screen.getByText(/eksempeldata/i)).toBeOnTheScreen();
  skift('Ryd valget');
  expect(p.onVaelgTil).toHaveBeenCalledWith(null);
});

test('fokus går til titlen ved visning', async () => {
  const find = jest.fn().mockReturnValue(421);
  jest.spyOn(jest.requireActual('react-native'), 'findNodeHandle', 'get').mockReturnValue(find);
  const fokus = jest.spyOn(AccessibilityInfo, 'setAccessibilityFocus').mockImplementation(() => {});
  await render(<SammenlignArk {...props()} />);
  fireEvent(modal(), 'show');
  expect(find).toHaveBeenCalledWith(expect.objectContaining({
    props: expect.objectContaining({ accessibilityRole: 'header' }),
  }));
  expect(fokus).toHaveBeenCalledWith(421);
});

test('iOS læser et ændret svar op præcis én gang efter personvalg', async () => {
  jest.replaceProperty(Platform, 'OS', 'ios');
  const announce = jest.spyOn(AccessibilityInfo, 'announceForAccessibility').mockImplementation(() => {});
  const p = props({ onVaelgTil: jest.fn() });
  const view = await render(<SammenlignArk {...p} />);
  expect(announce).not.toHaveBeenCalled();
  await act(async () => { skift(til); });
  await act(async () => { skift('Birk Prøvesen, 1830–1890'); });
  expect(p.onVaelgTil).toHaveBeenCalledWith('birk');
  await view.rerender(<SammenlignArk {...p} tilId="birk" />);
  expect(announce.mock.calls).toEqual([['Det er dig selv']]);
});

test('genoptagelse venter på måling og ruller før trinfokus og kvittering', async () => {
  jest.useFakeTimers();
  const find = jest.fn().mockReturnValue(421);
  jest.spyOn(jest.requireActual('react-native'), 'findNodeHandle', 'get').mockReturnValue(find);
  const raekkefoelge: string[] = [];
  jest.spyOn(AccessibilityInfo, 'setAccessibilityFocus').mockImplementation(() => { raekkefoelge.push('fokus'); });
  const rul = jest.spyOn(ScrollView.prototype, 'scrollTo').mockImplementation(() => { raekkefoelge.push('rul'); });
  const p = props({
    fokusTrinId: 'asger', startScrollY: 93, onGenoptaget: () => { raekkefoelge.push('kvitter'); },
  });
  await render(<SammenlignArk {...p} />);
  fireEvent(modal(), 'show');
  expect(raekkefoelge).toEqual([]);
  const scroll = screen.UNSAFE_getByType(ScrollView);
  const layout = { nativeEvent: { layout: { x: 0, y: 0, width: 300, height: 400 } } };
  await act(async () => {
    fireEvent(scroll, 'layout', layout);
    fireEvent(scroll, 'contentSizeChange', 300, 800);
  });
  await act(async () => { jest.advanceTimersByTime(40); });
  expect(rul).toHaveBeenCalledWith({ y: 93, animated: false });
  expect(find).toHaveBeenCalledWith(expect.objectContaining({
    props: expect.objectContaining({ accessibilityLabel: expect.stringContaining('Asger Prøvesen') }),
  }));
  expect(raekkefoelge).toEqual(['rul', 'fokus', 'kvitter']);
});

test('Android kvitterer én gang ved lukning og annullerer ved genåbning', async () => {
  jest.replaceProperty(Platform, 'OS', 'android');
  jest.useFakeTimers();
  const p = props({ onLukket: jest.fn() });
  const view = await render(<SammenlignArk {...p} visible={false} />);
  await act(async () => { jest.advanceTimersByTime(40); });
  expect(p.onLukket).not.toHaveBeenCalled();
  await view.rerender(<SammenlignArk {...p} />);
  await view.rerender(<SammenlignArk {...p} visible={false} />);
  await view.rerender(<SammenlignArk {...p} />);
  await act(async () => { jest.advanceTimersByTime(40); });
  expect(p.onLukket).not.toHaveBeenCalled();
  await view.rerender(<SammenlignArk {...p} visible={false} />);
  await act(async () => { jest.advanceTimersByTime(40); });
  expect(p.onLukket).toHaveBeenCalledTimes(1);
});
