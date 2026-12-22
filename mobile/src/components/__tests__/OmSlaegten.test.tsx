// #820, R38-12: en fejlet hentning må ikke blive til »ingen indledning registreret«.
import { fireEvent, render, screen } from '@testing-library/react-native';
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
