import { buildGeo, buildModel, lifeJourney, samlKortSteder, type AppPerson, type GeoKind, type GeoPoint } from '@daa/core';
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react-native';
import { Alert } from 'react-native';
import PersonScreen from '../../app/person/[id]';
import { useStore } from '../../store/useStore';
import { buildAux } from '../../data/buildAux';
import { kortSteder, stedetsIndhold, stedetsIndholdFraPunkter, stedsnoegle, type KortSted } from '../../data/kort';
import { VIELSE_NAVNE, VIELSE_TILFAELDE } from '../../../../packages/core/src/__tests__/kortVielseFixtures';
import { passerTilKortPeriode } from '../../data/kortFiltre';
import { begivenhedsTekst, StedIndholdVisning, StedRaekke } from '../kort/StedIndholdVisning';

jest.mock('../BogmaerkeKnap', () => ({ BogmaerkeKnap: () => null }));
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
  [3, 0, 1, 'Sted · 3 personer · 1 gods'],
  [0, 0, 2, 'Sted · 2 godser'],
  [1, 0, 0, 'Sted · 1 person'],
  [3, 1, 2, 'Sted · 3 personer · 1 vielse · 2 godser'],
  [0, 1, 0, 'Sted · 1 vielse'],
  [1, 2, 1, 'Sted · 1 person · 2 vielser · 1 gods'],
])('rækken viser personer %i, vielser %i og godser %i som %s', (personer, vielser, godser, tekst) => {
  const sted = { noegle: 'k', navn: 'Prøveby', lat: 55, lon: 10, slags: 'sted', personer, vielser, godser } as KortSted;
  render(<StedRaekke sted={sted} onTryk={() => {}} />);
  expect(screen.getByText(tekst)).toBeOnTheScreen();
  expect(screen.getByRole('button', { name: `Prøveby, ${tekst}` })).toBeOnTheScreen();
});

describe('vielse som én række i arket', () => {
  const aarPunkt = (patch: Partial<GeoPoint>): GeoPoint => ({
    placeId: '10', navn: 'Testrup Kirke', lat: 55, lon: 10, kind: 'fødsel', personId: '1', estateId: null, unionId: null,
    year: 1700, stedType: 'bygning', omtrentlig: false, laantFra: null, aar: [], aarUfuldstaendig: false, ...patch,
  });
  const navn: Record<string, string> = { 1: 'Ada Prøvesen', 2: 'Bo Prøvesen' };
  const personer: AppPerson[] = ['1', '2'].map((id) => ({
    id, name: navn[id], born: 1700, died: null, koen: null, years: '', title: '', bio: '', privat: false,
  }));
  const model = buildModel({ persons: personer, unions: [{ id: 'f1', p1: '2', p2: '1', p2_name: null, year: 1783 }], parentChild: [] });
  const aux = buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] });
  const vielse = aarPunkt({ kind: 'vielse', personId: null, unionId: 'f1', partnere: ['1', '2'], year: 1783, aar: [{ fra: 1783, til: 1783, omtrentlig: false, relationId: null }], detalje: 'i slotskapellet' });

  function vis(points: GeoPoint[], onPerson = jest.fn()) {
    const [sted] = grupperKortSteder(points, model);
    const indhold = stedetsIndhold(sted.noegle, points, model, aux)!;
    render(<StedIndholdVisning sted={sted} indhold={indhold} hoejde="halv" andreSteder={[]}
      onPerson={onPerson} onGods={() => {}} onSted={() => {}} />);
    return onPerson;
  }

  test('to links med hver sin etiket, og vielsen står ikke igen på personlinjerne', () => {
    const onPerson = vis([vielse]);
    fireEvent.press(screen.getByRole('link', { name: 'Bo Prøvesen, viet 1783 med Ada Prøvesen' }));
    expect(onPerson).toHaveBeenLastCalledWith('2');
    fireEvent.press(screen.getByRole('link', { name: 'Ada Prøvesen, viet 1783 med Bo Prøvesen' }));
    expect(onPerson).toHaveBeenLastCalledWith('1');
    expect(screen.getByText('Ada Prøvesen')).toBeOnTheScreen();
    expect(screen.getByText('Bo Prøvesen')).toBeOnTheScreen();
    expect(screen.getByText('og')).toBeOnTheScreen(); // uden for den anden Pressable, som på web
    expect(screen.getByText('viet 1783 · Testrup Kirke (i slotskapellet)')).toBeOnTheScreen();
    expect(screen.getAllByText(/viet/)).toHaveLength(1);
  });

  test('begivenhedsTekst er uændret (livsrejse-alerten bruger den): verber, partner, årstal, præcisering', () => {
    const sted = { placeId: '10', navn: 'Testrup Kirke', detalje: 'koret' };
    const tekst = (kind: GeoKind, aar: number | null, partnere?: { id: string; navn: string }[]) =>
      begivenhedsTekst({ kind, aar, partnere, etiket: null, sted });
    expect(tekst('vielse', 1783, [{ id: '2', navn: 'Bo Prøvesen' }])).toBe('viet med Bo Prøvesen · Testrup Kirke (koret)');
    expect(tekst('fødsel', 1700)).toBe('født 1700 · Testrup Kirke (koret)');
    expect(tekst('død', null)).toBe('død · Testrup Kirke (koret)');
    expect(tekst('dåb', 1700)).toBe('døbt · Testrup Kirke (koret)');
    expect(tekst('begravelse', 1760)).toBe('begravet · Testrup Kirke (koret)');
    expect(tekst('bisættelse', 1760)).toBe('bisat · Testrup Kirke (koret)');
  });

  test.each(VIELSE_TILFAELDE)('delt fixture, præcis visning pr. række: $navn', (t) => {
    const fModel = buildModel({
      persons: ['p1', 'p2'].map((id) => ({ ...personer[0], id, name: VIELSE_NAVNE[id] })),
      unions: t.punkter.map((p) => ({ id: p.unionId!, p1: p.partnere?.[0] ?? 'p1', p2: p.partnere?.[1] ?? 'skjult', p2_name: null, year: null })),
      parentChild: [],
    });
    const periode = t.periode ?? null;
    const visUdenAar = t.visUdenAar ?? true;
    const samling = samlKortSteder(t.punkter, { periode, visUdenAar });
    const samlet = t.graa ? samling.graa[0] : samling.steder[0];
    const sted = kortSteder(samling, true).find((s) => s.noegle === samlet.noegle)!;
    const punkter = t.punkter.filter((p) => stedsnoegle(p) === samlet.noegle && passerTilKortPeriode(p, { periode, visUdenAar }));
    const indhold = stedetsIndholdFraPunkter(punkter, fModel, aux, periode, undefined, samlet, t.fokusPersonId)!;
    const onPerson = jest.fn();
    render(<StedIndholdVisning sted={sted} indhold={indhold} hoejde="halv" andreSteder={[]}
      onPerson={onPerson} onGods={() => {}} onSted={() => {}} />);
    // Links: kun vielsernes (fixturen har ingen andre begivenheder); navnet står først i etiketten.
    const links = screen.queryAllByRole('link').map((l) => String(l.props.accessibilityLabel).split(',')[0]);
    expect(links).toEqual(t.forventet.flatMap((f) => f.links));
    // Synlige år og præciseringer: rækkernes tekstlinjer (»viet 1783–1790 · …« eller »1783 · …«) i rækkefølge.
    const tekster = screen.queryAllByText(/^(viet|\d{4}|Testby)|^viet/).map((e) => String(e.props.children).toString());
    t.forventet.forEach((f, i) => {
      const linje = tekster[i] ?? '';
      expect(linje.match(/\d{4}(–\d{4})?/)?.[0] ?? '').toBe(f.aarTekst);
      // Hele listen af præciseringer eksakt: linjen er [verbum/år] · præciseringer · [periodeforbehold].
      const dele = linje.split(' · ').filter((d) => !/^(viet( \d{4}(–\d{4})?)?|\d{4}(–\d{4})?|uden årstal|periode omtrentlig)$/.test(d));
      expect(dele).toEqual(f.steder);
    });
    // Hvert link giver det rigtige person-id (partnere i rækkefølge, række for række).
    const ider = t.forventet.flatMap((f) => (f.links.length ? f.partnere : []));
    screen.queryAllByRole('link').forEach((l, j) => {
      fireEvent.press(l);
      expect(onPerson).toHaveBeenLastCalledWith(ider[j]);
    });
    expect(tekster).toHaveLength(t.forventet.length);
  });

  test('en persons eget kort: to vielser med skjult ægtefælle er to »Viet«-rækker uden links', () => {
    const skjult = buildModel({ persons: personer, unions: [
      { id: 'f1', p1: '1', p2: 'skjult', p2_name: null, year: 1783 }, { id: 'f2', p1: '1', p2: 'skjult', p2_name: null, year: 1783 },
    ], parentChild: [] });
    const punkter = ['f1', 'f2'].map((unionId) => ({ ...vielse, unionId, partnere: ['1'] }));
    const samling = samlKortSteder(punkter);
    const [sted] = kortSteder(samling, false);
    const indhold = stedetsIndholdFraPunkter(punkter, skjult, aux, null, undefined, samling.steder[0], '1')!;
    render(<StedIndholdVisning sted={sted} indhold={indhold} hoejde="halv" andreSteder={[]}
      onPerson={() => {}} onGods={() => {}} onSted={() => {}} />);
    expect(screen.getAllByText('Viet')).toHaveLength(2);
    expect(screen.queryByRole('link', { name: /Viet med/ })).toBeNull();
  });

  test('M1: person- og vielsesrækker sorteres samlet efter første viste år', () => {
    vis([
      vielse, aarPunkt({ kind: 'fødsel', personId: '1', year: 1700 }), aarPunkt({ kind: 'død', personId: '1', year: 1790 }),
      aarPunkt({ kind: 'død', personId: '2', year: 1750 }),
    ]);
    const etiketter = screen.getAllByRole('link').map((l) => l.props.accessibilityLabel as string);
    expect(etiketter.filter((e) => !e.includes('viet 1783'))).toEqual(['Ada Prøvesen, født 1700, død 1790', 'Bo Prøvesen, død 1750']);
    expect(etiketter.map((e) => e.split(',')[0])).toEqual(['Ada Prøvesen', 'Bo Prøvesen', 'Ada Prøvesen', 'Bo Prøvesen']);
  });

  test('en person med fødsel og vielse beholder sin personlinje med fødslen (uden vielsen)', () => {
    vis([vielse, aarPunkt({ kind: 'fødsel', personId: '1', year: 1700 })]);
    expect(screen.getByRole('link', { name: 'Ada Prøvesen, født 1700' })).toBeOnTheScreen();
    expect(screen.getAllByText(/viet/)).toHaveLength(1);
  });
});
