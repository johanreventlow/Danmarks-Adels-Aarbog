import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { AccessibilityInfo, Platform, Text } from 'react-native';
import { SKAL_OPDATERES, useStore } from '../../store/useStore';
import { LoadGate } from '../LoadGate';

let mockOpsat = true;
jest.mock('../../lib/supabase', () => ({ supabase: null, get supabaseEnabled() { return mockOpsat; } }));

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

test('ingen besked om ufuldstændige data ved en lokal kopi', () => {
  useStore.setState({ status: 'ready', source: 'cache', ufuldstaendig: true });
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

test('trækker indlæsningen ud, kommer der besked og »Prøv igen« på alle skærme, og den siges én gang (#820, R38-14)', () => {
  const sig = jest.spyOn(AccessibilityInfo, 'announceForAccessibilityWithOptions').mockImplementation(() => {});
  sig.mockClear();
  const proevIgen = jest.fn();
  useStore.setState({ status: 'loading', langsomt: false, proevIgen });
  render(<><LoadGate><Text>A</Text></LoadGate><LoadGate><Text>B</Text></LoadGate></>);
  expect(screen.queryByText('Det tager længere end normalt.')).toBeNull();
  act(() => useStore.setState({ langsomt: true }));
  expect(screen.getAllByText('Det tager længere end normalt.')).toHaveLength(2);
  expect(sig).toHaveBeenCalledTimes(1);
  fireEvent.press(screen.getAllByRole('button', { name: 'Prøv igen' })[0]);
  expect(proevIgen).toHaveBeenCalledTimes(1);
  sig.mockRestore();
});

test('uden data og uden kopi: besked, årsag og »Prøv igen« i stedet for indhold, sagt én gang (#820, R38-15)', () => {
  const sig = jest.spyOn(AccessibilityInfo, 'announceForAccessibilityWithOptions').mockImplementation(() => {});
  sig.mockClear();
  const load = jest.fn().mockResolvedValue(undefined);
  useStore.setState({ status: 'loading', load });
  render(<><LoadGate header={<Text>Hoved</Text>}><Text>A</Text></LoadGate><LoadGate><Text>B</Text></LoadGate></>);
  act(() => useStore.setState({ status: 'error', source: null, error: 'TypeError: Failed to fetch' }));
  expect(screen.getAllByRole('header', { name: 'Aarbogen kunne ikke hentes' })).toHaveLength(2);
  expect(screen.getAllByText('TypeError: Failed to fetch')).toHaveLength(2);
  expect(screen.getByText('Hoved')).toBeOnTheScreen();
  expect(screen.queryByText('A')).toBeNull();
  expect(sig).toHaveBeenCalledTimes(1);
  fireEvent.press(screen.getAllByRole('button', { name: 'Prøv igen' })[0]);
  expect(load).toHaveBeenCalledTimes(1);
  sig.mockRestore();
});

test('er appen for gammel til databasen, siger skærmen det i stedet for at bede læseren tjekke nettet (#622)', () => {
  useStore.setState({ status: 'error', source: null, error: SKAL_OPDATERES });
  render(<LoadGate><Text>A</Text></LoadGate>);
  expect(screen.getAllByText('Appen skal opdateres.')).toHaveLength(1);
  expect(screen.queryByText(/forbindelse til internettet/)).toBeNull();
  expect(screen.getByRole('button', { name: 'Prøv igen' })).toBeOnTheScreen();
});

test('et byg uden databaseadresse siger det og har ingen »Prøv igen«', () => {
  mockOpsat = false;
  try {
    useStore.setState({ status: 'error', source: null, error: 'Supabase ikke konfigureret' });
    render(<LoadGate><Text>A</Text></LoadGate>);
    expect(screen.getByText(/mobile\/\.env mangler/)).toBeOnTheScreen();
    expect(screen.queryByRole('button', { name: 'Prøv igen' })).toBeNull();
  } finally { mockOpsat = true; }
});
