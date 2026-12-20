import { buildGeo, buildModel, lifeJourney, samlKortSteder, type AppPerson, type GeoPoint } from '@daa/core';
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react-native';
import { Alert } from 'react-native';
import PersonScreen from '../../app/person/[id]';
import { useStore } from '../../store/useStore';
import { buildAux } from '../../data/buildAux';
import { kortSteder, stedetsIndhold, type KortSted } from '../../data/kort';
import { StedIndholdVisning, StedRaekke } from '../kort/StedIndholdVisning';

jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
jest.mock('expo-router', () => ({ useLocalSearchParams: () => ({ id: '1' }), useRouter: () => ({ push: jest.fn() }) }));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../Lightbox', () => ({ Lightbox: () => null }));
jest.mock('react-native-safe-area-context', () => ({ useSafeAreaInsets: () => ({ top: 0, bottom: 0, left: 0, right: 0 }) }));
jest.mock('../GeoMap', () => ({
  GeoMap: ({ points, onPointPress }: React.ComponentProps<typeof import('../GeoMap').GeoMap>) => {
    const { Pressable } = jest.requireActual('react-native');
    return <Pressable accessibilityRole="button" accessibilityLabel={points[0].navn}
      onPress={() => onPointPress?.(points[0])} />;
  },
}));
jest.mock('@expo/vector-icons', () => ({ Ionicons: () => null }));
jest.mock('../kort/KortArk', () => ({ arkKanRulle: () => true }));

const grupperKortSteder = (points: GeoPoint[], _model?: unknown) => kortSteder(samlKortSteder(points), true);

function kirkensData(laant: boolean) {
  const person: AppPerson = {
    id: '1', name: 'Ada Prøvesen', born: 1700, died: null, koen: null, years: '', title: '', bio: '', privat: false,
  };
  const persons = [person];
  const model = buildModel({ persons, unions: [], parentChild: [] });
  const aux = buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] });
  const geo = buildGeo({
    persons, unions: [], estates: [],
    places: [
      { id: 10, navn: 'Testrup Kirke', lat: laant ? null : 55, lon: laant ? null : 10, parent_id: 11, type: 'bygning' },
      { id: 11, navn: 'Testrup Sogn', lat: 55, lon: 10, type: 'sogn' },
    ],
    facts: [21, 22, 23].map((id) => ({ id, subjekt_type: 'person', subjekt_id: 1, faktatype: 'dåb', sted_id: 10 })),
    detaljer: { '21': 'koret', '22': 'Gravkapellet' },
  });
  const journey = lifeJourney(geo, '1');
  expect(journey.map(({ placeId, laantFra }) => [placeId, laantFra]))
    .toEqual(Array(3).fill(['10', laant ? 'Testrup Sogn' : null]));
  return { model, aux, geo, journey };
}

test.each([false, true])('viser alle tre begivenheders stednavne ved kirken, lånt koordinat=%p', (laant) => {
  const { model, aux, journey } = kirkensData(laant);
  const [sted] = grupperKortSteder(journey, model);
  const indhold = stedetsIndhold(sted.noegle, journey, model, aux)!;
  const noop = () => {};
  render(<StedIndholdVisning sted={sted} indhold={indhold} hoejde="halv" andreSteder={[]}
    onPerson={noop} onGods={noop} onSted={noop} />);
  expect(screen.getByText('døbt · Testrup Kirke (koret)')).toBeOnTheScreen();
  expect(screen.getByText('døbt · Testrup Kirke (Gravkapellet)')).toBeOnTheScreen();
  expect(screen.getByText('døbt')).toBeOnTheScreen();
});

// Livsrejsens punkt-tryk sker i fuldskærmskortet (spec 2026-12-20): minikortet åbner laget, og det sidste
// GeoMap-mock (explorer) bærer punkt-trykket.
function trykILivsrejsen(navn: string) {
  fireEvent.press(screen.getByRole('button', { name: 'Forstør kortet' }));
  const knapper = screen.getAllByRole('button', { name: navn });
  fireEvent.press(knapper[knapper.length - 1]);
}

test.each([false, true])('tryk i livsrejsen viser alle tre begivenheder, lånt koordinat=%p', async (laant) => {
  const { model, aux, geo } = kirkensData(laant);
  const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
  useStore.setState({ model, aux, geo, noterSet: jest.fn() });

  try {
    render(<PersonScreen />);
    await act(async () => {});
    trykILivsrejsen('Testrup Kirke');
    expect(alert).toHaveBeenCalledWith('Testrup Kirke', [
      'døbt · Testrup Kirke (koret)',
      'døbt · Testrup Kirke (Gravkapellet)',
      'døbt',
    ].join('\n'));
  } finally {
    cleanup();
    alert.mockRestore();
    useStore.setState(useStore.getInitialState(), true);
  }
});

test.each([false, true])('tryk viser alle stedets begivenheder, også fra et andet placeId, og åbner når blot ét har detalje (%p)', async (kirkeHarDetalje) => {
  const { model, aux, geo, journey } = kirkensData(true);
  const kirke = { ...journey[0], detalje: kirkeHarDetalje ? 'koret' : ' ' };
  const sogn = {
    ...kirke, placeId: '11', navn: 'Testrup Sogn', laantFra: null, kind: 'død' as const, detalje: 'prøvehuset',
  };
  const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
  useStore.setState({ model, aux, geo: { ...geo, byPerson: { '1': [kirke, sogn] } }, noterSet: jest.fn() });

  try {
    render(<PersonScreen />);
    await act(async () => {});
    trykILivsrejsen('Testrup Kirke');
    expect(alert).toHaveBeenCalledTimes(1);
    const tekst = String(alert.mock.calls[0][1]);
    expect(tekst).toContain('prøvehuset');
    expect(tekst.includes('(koret)')).toBe(kirkeHarDetalje);
  } finally {
    cleanup();
    alert.mockRestore();
    useStore.setState(useStore.getInitialState(), true);
  }
});

test.each([
  [3, 1, 'Sted · 3 personer · 1 gods'],
  [0, 2, 'Sted · 2 godser'],
  [1, 0, 'Sted · 1 person'],
])('rækken viser personer %i og godser %i som %s', (personer, godser, tekst) => {
  const sted = { noegle: 'k', navn: 'Prøveby', lat: 55, lon: 10, slags: 'sted', personer, godser } as KortSted;
  render(<StedRaekke sted={sted} onTryk={() => {}} />);
  expect(screen.getByText(tekst)).toBeOnTheScreen();
  expect(screen.getByRole('button', { name: `Prøveby, ${tekst}` })).toBeOnTheScreen();
});
