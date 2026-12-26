import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { useStore } from '../../store/useStore';
import BesiddelserSkaerm from '../BesiddelserSkaerm';

jest.mock('expo-router', () => ({ useRouter: () => ({ push: jest.fn(), canGoBack: () => false }) }));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('react-native-webview', () => ({ WebView: () => null }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));

afterEach(() => useStore.setState(useStore.getInitialState(), true));

it('viser hentefejl med genforsøg på godskortet og tom-besked efter en tom succes', () => {
  const genhentGeo = jest.fn(async () => {});
  useStore.setState({ status: 'ready', source: 'live', geoLoaded: true, geoFejl: true, genhentGeo });
  render(<BesiddelserSkaerm slug="reventlow" />);
  fireEvent.press(screen.getByText('Kort'));

  expect(screen.getByText('Kunne ikke hente steder')).toBeOnTheScreen();
  expect(screen.queryByText('Ingen besiddelser er kortlagt endnu.')).toBeNull();
  fireEvent.press(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(genhentGeo).toHaveBeenCalledTimes(1);

  act(() => useStore.setState({ geoFejl: false }));
  expect(screen.getByText('Ingen besiddelser er kortlagt endnu.')).toBeOnTheScreen();
});
