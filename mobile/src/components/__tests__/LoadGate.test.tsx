import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { Text } from 'react-native';
import { useStore } from '../../store/useStore';
import { LoadGate } from '../LoadGate';

jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));

beforeEach(() => useStore.setState(useStore.getInitialState(), true));

test('kopien får et dateret banner ved frisk fejl og kan prøve den friske hentning igen', () => {
  const genhentFrisk = jest.fn().mockResolvedValue(undefined);
  const load = jest.fn().mockResolvedValue(undefined);
  const besked = 'Viser data fra 3. marts · kunne ikke hente nyt';
  useStore.setState({
    status: 'ready', source: 'cache', friskFejl: false, kopiSkrevet: new Date(2091, 2, 3, 10).getTime(),
    genhentFrisk, load,
  });
  render(<LoadGate><Text>Prøveindhold</Text></LoadGate>);
  expect(screen.queryByText(besked)).toBeNull();
  expect(screen.queryByRole('button', { name: 'Prøv igen' })).toBeNull();

  act(() => useStore.setState({ friskFejl: true }));
  expect(screen.getByText(besked)).toBeTruthy();
  expect(screen.getByText('Prøveindhold')).toBeTruthy();
  fireEvent.press(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(genhentFrisk).toHaveBeenCalledTimes(1);
  expect(load).not.toHaveBeenCalled();

  act(() => useStore.setState({ source: 'live' }));
  expect(screen.queryByText(besked)).toBeNull();
});

test('kopien får et banner uden dato, når tidsstemplet mangler', () => {
  useStore.setState({ status: 'ready', source: 'cache', friskFejl: true, kopiSkrevet: null });

  render(<LoadGate><Text>Prøveindhold</Text></LoadGate>);

  expect(screen.getByText('Viser gemte data · kunne ikke hente nyt')).toBeOnTheScreen();
});
