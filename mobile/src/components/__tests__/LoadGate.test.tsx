import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { AccessibilityInfo, Platform, Text } from 'react-native';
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

const UFULDSTAENDIG = 'Nogle oplysninger kunne ikke hentes, så der kan mangle noget. Luk appen helt, og åbn den igen for at prøve igen.';

test('ufuldstændige live-data får en besked, der læses op, ikke afkortes og ikke har en knap', () => {
  useStore.setState({ status: 'ready', source: 'live', ufuldstaendig: false });
  render(<LoadGate><Text>Prøveindhold</Text></LoadGate>);
  expect(screen.queryByText(UFULDSTAENDIG)).toBeNull();

  act(() => useStore.setState({ ufuldstaendig: true }));
  const tekst = screen.getByText(UFULDSTAENDIG);
  expect(tekst.props.numberOfLines).toBeUndefined();
  expect(screen.getByRole('alert')).toBeOnTheScreen();
  expect(screen.getByRole('alert').props.accessibilityLiveRegion).toBe('polite');
  expect(screen.getByText('Prøveindhold')).toBeOnTheScreen();
  expect(screen.queryByRole('button')).toBeNull();
});

test.each(['cache', 'seed'] as const)('ingen besked om ufuldstændige data ved %s', (source) => {
  useStore.setState({ status: 'ready', source, ufuldstaendig: true });
  render(<LoadGate><Text>Prøveindhold</Text></LoadGate>);
  expect(screen.queryByText(UFULDSTAENDIG)).toBeNull();
});

test.each([['ios', 1], ['android', 0]] as const)(
  'VoiceOver (%s): beskeden læses højst én gang, når den dukker op, uanset antal skærme', (os, antal) => {
    jest.replaceProperty(Platform, 'OS', os);
    const laes = jest.spyOn(AccessibilityInfo, 'announceForAccessibilityWithOptions').mockImplementation(() => {});
    laes.mockClear();
    useStore.setState({ status: 'ready', source: 'live', ufuldstaendig: false });
    render(<><LoadGate><Text>Et</Text></LoadGate><LoadGate><Text>To</Text></LoadGate></>);
    expect(laes).not.toHaveBeenCalled();

    act(() => useStore.setState({ ufuldstaendig: true }));
    act(() => useStore.setState({ query: 'uvedkommende ændring' }));
    expect(laes).toHaveBeenCalledTimes(antal);
    if (antal) expect(laes).toHaveBeenCalledWith(UFULDSTAENDIG, { queue: true });
    jest.restoreAllMocks();
  });

test('en hentning, der hænger, giver besked efter 10 sekunder, og »Prøv igen« starter en ny (#820, R38-14)', () => {
  jest.useFakeTimers();
  try {
    const statusVedLoad: string[] = [];
    const load = jest.fn(async () => { statusVedLoad.push(useStore.getState().status); useStore.setState({ status: 'loading' }); });
    useStore.setState({ status: 'loading', load });
    render(<LoadGate><Text>Prøveindhold</Text></LoadGate>);
    act(() => { jest.advanceTimersByTime(9_000); });
    expect(screen.queryByText('Det tager længere end normalt.')).toBeNull();
    act(() => { jest.advanceTimersByTime(1_500); });
    expect(screen.getByText('Det tager længere end normalt.')).toBeOnTheScreen();

    fireEvent.press(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(statusVedLoad).toEqual(['idle']); // ellers deler load() den hentning, der hænger
    expect(screen.queryByText('Det tager længere end normalt.')).toBeNull();
    act(() => { jest.advanceTimersByTime(10_500); });
    expect(screen.getByText('Det tager længere end normalt.')).toBeOnTheScreen();
  } finally { jest.useRealTimers(); }
});
