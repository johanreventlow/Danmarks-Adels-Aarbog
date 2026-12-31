// #820, R38-12: en fejlet hentning må ikke blive til »ingen indledning registreret«.
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { AccessibilityInfo } from 'react-native';
import { SLAEGTER } from '../../data/slaegter';
import { useStore } from '../../store/useStore';
import AboutScreen from '../../app/(tabs)/(slaegter)/slaegt/[slug]/om';

const mockFetchAbout = jest.fn();
jest.mock('../../data/about', () => ({ fetchAbout: (id: string) => mockFetchAbout(id), indledningKilde: () => 'Kilde: prøve' }));
const mockSlug = { slug: 'reventlow' };
jest.mock('expo-router', () => ({ useLocalSearchParams: () => mockSlug }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
jest.mock('../LoadGate', () => ({ LoadGate: ({ children }: { children: React.ReactNode }) => children }));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../NarrativRenderer', () => ({ NarrativRenderer: () => null }));

const model = (navne: Record<string, string>) => ({ persons: [], byId: {}, slaegtsnavne: navne }) as never;
beforeEach(() => {
  mockFetchAbout.mockReset();
  mockSlug.slug = 'reventlow';
  useStore.setState({ status: 'ready', slaegter: SLAEGTER, slaegterFejl: true, model: model({ 7: 'Reventlow', 8: 'Ask' }) });
});

it('henter kun slægtens egne tekster: id fra listen, ellers fra modellen, når listen er tom eller fejlede', async () => {
  mockFetchAbout.mockResolvedValue([]);
  render(<AboutScreen />);
  await screen.findByText(/endnu ikke lagt en indledning ind/);
  expect(mockFetchAbout.mock.calls).toEqual([['7']]);
  screen.unmount();
  mockFetchAbout.mockClear();
  mockSlug.slug = 'ask';
  useStore.setState({ slaegter: [{ id: '8', slug: 'ask', navn: 'Ask' }, { id: '7', slug: 'reventlow', navn: 'Reventlow' }], slaegterFejl: false });
  render(<AboutScreen />);
  await screen.findByText(/endnu ikke lagt en indledning ind/);
  expect(mockFetchAbout.mock.calls).toEqual([['8']]);
});

it('viser slægtens andre skrivemåder, og kun denne slægts', async () => {
  mockFetchAbout.mockResolvedValue([]);
  useStore.setState({ model: { ...(model({ 7: 'Reventlow', 8: 'Ask' }) as object), navneformer: { 7: ['Prøvetlou'], 8: ['Asch'] } } as never });
  render(<AboutScreen />);
  await screen.findByText(/endnu ikke lagt en indledning ind/);
  expect(screen.getByText('Skrives også Prøvetlou')).toBeOnTheScreen();
});

it('kendes slægtens id ikke, hentes intet; siden siger det og kan prøve igen', () => {
  const load = jest.fn(async () => {});
  useStore.setState({ model: model({ 8: 'Ask' }), load });
  render(<AboutScreen />);
  expect(screen.getByText('Slægterne kunne ikke hentes.')).toBeOnTheScreen();
  expect(mockFetchAbout).not.toHaveBeenCalled();
  fireEvent.press(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(load).toHaveBeenCalledTimes(1);
});

it('siger, at indledningen ikke kunne hentes, og prøver igen', async () => {
  mockFetchAbout.mockRejectedValueOnce(new Error('net')).mockResolvedValueOnce([]);
  render(<AboutScreen />);
  expect(await screen.findByText('Indledningen kunne ikke hentes.')).toBeOnTheScreen();
  expect(screen.queryByText(/endnu ikke lagt en indledning ind/)).toBeNull();
  fireEvent.press(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(await screen.findByText(/endnu ikke lagt en indledning ind/)).toBeOnTheScreen(); // tomt svar er stadig tomt
  expect(mockFetchAbout).toHaveBeenCalledTimes(2);
});

it('hænger hentningen, kommer der besked, og et sent svar vises', async () => {
  jest.useFakeTimers();
  const sig = jest.spyOn(AccessibilityInfo, 'announceForAccessibilityWithOptions').mockImplementation(() => {});
  try {
    let svar: (v: unknown[]) => void = () => {};
    mockFetchAbout.mockReset().mockReturnValueOnce(new Promise((r) => { svar = r; })).mockReturnValue(new Promise(() => {}));
    render(<AboutScreen />);
    act(() => { jest.advanceTimersByTime(10_500); });
    expect(screen.getByText(/længere end normalt/)).toBeOnTheScreen();
    fireEvent.press(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(mockFetchAbout).toHaveBeenCalledTimes(2);
    await act(async () => { svar([]); });
    expect(screen.getByText(/endnu ikke lagt en indledning ind/)).toBeOnTheScreen();
    sig.mockClear();
    act(() => { jest.advanceTimersByTime(20_000); });
    expect(sig).not.toHaveBeenCalled(); // det nye forsøgs ur melder ikke noget, når teksten står der
  } finally { jest.useRealTimers(); }
});
