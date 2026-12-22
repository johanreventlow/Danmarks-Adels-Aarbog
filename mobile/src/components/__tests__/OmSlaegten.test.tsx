// #820, R38-12: en fejlet hentning må ikke blive til »ingen indledning registreret«.
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { AccessibilityInfo } from 'react-native';
import AboutScreen from '../../app/(tabs)/(slaegter)/slaegt/[slug]/om';

const mockFetchAbout = jest.fn();
jest.mock('../../data/about', () => ({ fetchAbout: () => mockFetchAbout(), indledningKilde: () => 'Kilde: prøve' }));
jest.mock('../LoadGate', () => ({ LoadGate: ({ children }: { children: React.ReactNode }) => children }));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../NarrativRenderer', () => ({ NarrativRenderer: () => null }));

it('siger, at indledningen ikke kunne hentes, og prøver igen', async () => {
  mockFetchAbout.mockRejectedValueOnce(new Error('net')).mockResolvedValueOnce([]);
  render(<AboutScreen />);
  expect(await screen.findByText('Indledningen kunne ikke hentes.')).toBeOnTheScreen();
  expect(screen.queryByText(/registreret endnu/)).toBeNull();
  fireEvent.press(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(await screen.findByText(/registreret endnu/)).toBeOnTheScreen(); // tomt svar er stadig tomt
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
    expect(screen.getByText(/registreret endnu/)).toBeOnTheScreen();
    sig.mockClear();
    act(() => { jest.advanceTimersByTime(20_000); });
    expect(sig).not.toHaveBeenCalled(); // det nye forsøgs ur melder ikke noget, når teksten står der
  } finally { jest.useRealTimers(); }
});
