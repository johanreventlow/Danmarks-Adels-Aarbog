import { act, render, screen } from '@testing-library/react-native';
import { AccessibilityInfo } from 'react-native';
import { buildModel, type AppPerson, type Db, type Model } from '@daa/core';
import RelateScreen from '../../app/slaegtskab';
import { useStore } from '../../store/useStore';

let mockParams: { a?: string; b?: string } = {};
jest.mock('expo-router', () => ({ useLocalSearchParams: () => mockParams, useFocusEffect: (f: () => void) => jest.requireActual('react').useEffect(f, [f]) }));
jest.mock('react-native-safe-area-context', () => ({ useSafeAreaInsets: () => ({ top: 0, bottom: 0, left: 0, right: 0 }) }));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../PersonPicker', () => ({ PersonPicker: () => null }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));

afterEach(() => useStore.setState(useStore.getInitialState(), true));

const P = (id: string, name: string): AppPerson =>
  ({ id, name, born: null, died: null, years: '', title: '', bio: '', privat: false, koen: null });
const personer = [P('A', 'Anna Testsen'), P('B', 'Bent Prøvesen'), P('F', 'Frede Opdigtet')];

function vis(model: Model) {
  useStore.setState({ status: 'ready', source: 'live', model, relA: 'A', relB: 'B' });
  render(<RelateScreen />);
}
const model = (db: Partial<Db> = {}) => buildModel({ persons: personer, unions: [], parentChild: [], ...db });

const GAMMEL = 'Ingen påvist forbindelse';
const NY = 'Aarbogen viser ingen forbindelse';

it('ægtepar uden fælles ane: »Ægtefæller« og teksten i stedet for den gamle etiket', () => {
  vis(model({ unions: [{ id: 'u1', p1: 'A', p2: 'B', p2_name: null, year: null }] }));

  expect(screen.getByText('Ægtefæller')).toBeOnTheScreen();
  const tekst = screen.getByText('Aarbogen viser ingen fælles ane for Anna Testsen og Bent Prøvesen.');
  expect(tekst.props.numberOfLines).toBeUndefined();
  expect(screen.queryByText(GAMMEL)).toBeNull();
});

it('to personer i hver sin linje: sætningen nævner begge linjer', () => {
  const m = model();
  const navn = { nord: 'Den nordlige linje', syd: 'Den sydlige linje' };
  m.lineage = {
    byPerson: { A: ['nord'], B: ['syd'] },
    navn,
    list: [],
  };
  vis(m);

  expect(screen.getByText(NY)).toBeOnTheScreen();
  expect(screen.getByText('Anna Testsen hører til den nordlige linje og Bent Prøvesen til den sydlige linje. Aarbogen viser ikke, hvordan linjerne hænger sammen.')).toBeOnTheScreen();
  expect(screen.queryByText(GAMMEL)).toBeNull();
});

it('ingen fælles ane i øvrigt: overskrift og forklaring', () => {
  vis(model());

  expect(screen.getByText(NY)).toBeOnTheScreen();
  expect(screen.getByText('Aarbogen viser ingen fælles ane for Anna Testsen og Bent Prøvesen. Forbindelsen regnes kun gennem forældre og børn, som bogen angiver dem; ægteskab tæller ikke.')).toBeOnTheScreen();
  expect(screen.queryByText(GAMMEL)).toBeNull();
});

it('med fælles ane: etiketten er uændret, og der vises ingen forklaring', () => {
  vis(model({ parentChild: [{ child: 'A', parent: 'F', union: 'u0' }, { child: 'B', parent: 'F', union: 'u0' }] }));

  expect(screen.getByText('Søskende')).toBeOnTheScreen();
  expect(screen.getByText('Fælles ane: Frede Opdigtet')).toBeOnTheScreen();
  expect(screen.queryByText(NY)).toBeNull();
  expect(screen.queryByText(/Aarbogen viser ingen/)).toBeNull();
});

it('svaret siges til skærmlæseren, når det er nyt, og ikke igen ved samme svar (R38-30)', () => {
  const sig = jest.spyOn(AccessibilityInfo, 'announceForAccessibilityWithOptions').mockImplementation(() => {});
  sig.mockClear();
  const m = model({ unions: [{ id: 'u1', p1: 'A', p2: 'B', p2_name: null, year: null }] });
  useStore.setState({ status: 'ready', source: 'live', model: m, relA: 'A', relB: null });
  render(<RelateScreen />);
  expect(sig).not.toHaveBeenCalled();
  act(() => useStore.setState({ relB: 'B' }));
  expect(sig.mock.calls).toEqual([['Ægtefæller. Aarbogen viser ingen fælles ane for Anna Testsen og Bent Prøvesen.', { queue: true }]]);
  act(() => useStore.setState({ model: { ...m } }));
  expect(sig).toHaveBeenCalledTimes(1);
  expect(screen.getByRole('button', { name: 'Første person: Anna Testsen. Skift' })).toBeOnTheScreen();
  sig.mockRestore();
});

it('åbnet fra et link siges kun linkets svar, ikke det forrige pars (R38-30)', () => {
  const sig = jest.spyOn(AccessibilityInfo, 'announceForAccessibilityWithOptions').mockImplementation(() => {});
  sig.mockClear();
  mockParams = { a: 'A', b: 'F' };
  try {
    useStore.setState({ status: 'ready', source: 'live', relA: 'A', relB: 'B',
      model: model({ unions: [{ id: 'u1', p1: 'A', p2: 'B', p2_name: null, year: null }] }) });
    render(<RelateScreen />);
    expect(sig).toHaveBeenCalledTimes(1);
    expect(sig.mock.calls[0][0]).toContain('Frede Opdigtet');
  } finally { mockParams = {}; sig.mockRestore(); }
});
