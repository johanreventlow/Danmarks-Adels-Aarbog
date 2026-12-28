// #794: et barn, som udgaverne knytter til hver sin mor, står under begge ægteskaber. Stamtræets børnekort og
// personskærmens børnerækker skal sige hvorfor, som web gør. Opdigtede personer og år.
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
jest.mock('expo-router', () => ({
  useRouter: () => ({ push: jest.fn(), canGoBack: () => false }), useNavigation: () => ({ addListener: () => () => {} }),
  useFocusEffect: () => {}, useLocalSearchParams: () => ({ id: mockId }), usePathname: () => '/',
}));

let mockId = '20';
afterEach(() => { mockId = '20'; });

// Animationer uden native worklets (som i slaegtsnavigation.test.tsx).
jest.mock('react-native-worklets', () => ({ scheduleOnRN: jest.fn(), runOnUISync: jest.fn() }));
jest.mock('react-native-reanimated', () => {
  const { View } = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: { View, createAnimatedComponent: (c: unknown) => c },
    useSharedValue: (value: number) => ({ value }), useAnimatedStyle: () => ({}),
    withTiming: (v: number) => v, withSpring: (v: number) => v, withDelay: (_d: number, v: number) => v, cancelAnimation: jest.fn(),
    Keyframe: class { duration() { return this; } reduceMotion() { return this; } },
    LayoutAnimationConfig: ({ children }: { children: unknown }) => children,
    ReduceMotion: { System: 'system' },
  };
});
jest.mock('react-native-safe-area-context', () => ({ useSafeAreaInsets: () => ({ top: 0, bottom: 0, left: 0, right: 0 }) }));
jest.mock('../LivsrejseKort', () => ({ LivsrejseKort: () => null }));
jest.mock('../Lightbox', () => ({ Lightbox: () => null }));
jest.mock('../BogmaerkeKnap', () => ({ BogmaerkeKnap: () => null }));

import { buildModel, byggFokusRaekker, collapseSameAs, type AppPerson, type Db } from '@daa/core';
import { fireEvent, render, screen, within } from '@testing-library/react-native';
import PersonSkaerm from '../../app/person/[id]';
import type { Model } from '../../data/types';
import { useStore } from '../../store/useStore';
import { BoerneRaekke } from '../TraeSkaerm';

const P = (id: string, name: string, koen: 'mand' | 'kvinde', born: number): AppPerson =>
  ({ id, name, born, died: null, years: String(born), title: '', bio: '', privat: false, koen });
const raa: Db = {
  persons: [
    P('10', 'Holger Opdigt', 'mand', 1600), P('20', 'Holger Opdigt', 'mand', 1600),
    P('11', 'Ingeborg Prøvesen', 'kvinde', 1605), P('21', 'Sidsel Testrup', 'kvinde', 1610),
    P('12', 'Margrethe Opdigt', 'kvinde', 1630), P('22', 'Margrethe Opdigt', 'kvinde', 1630),
    P('23', 'Karen Opdigt', 'kvinde', 1640),
  ],
  unions: [
    { id: 'f1', p1: '10', p2: '11', p2_name: null, year: null },
    { id: 'f2', p1: '20', p2: '21', p2_name: null, year: null },
  ],
  parentChild: [
    { child: '12', parent: '10', union: 'f1' }, { child: '12', parent: '11', union: 'f1' },
    { child: '22', parent: '20', union: 'f2' }, { child: '22', parent: '21', union: 'f2' },
    { child: '23', parent: '20', union: 'f2' }, { child: '23', parent: '21', union: 'f2' },
  ],
};
const foldet = collapseSameAs(raa, [{ alias: '10', canonical: '20' }, { alias: '12', canonical: '22' }], new Map(),
  { 10: '3', 11: '3', 12: '3', 20: '1', 21: '1', 22: '1', 23: '1' });
const model = {
  ...buildModel(foldet.db),
  canonicalIdById: foldet.canonicalIdById,
  udgaver: [{ sourceId: '1', label: 'DAA 2018-20', aar: 2018 }, { sourceId: '3', label: 'DAA 1939', aar: 1939 }],
} as unknown as Model;
const LINJE = 'DAA 1939: med Ingeborg Prøvesen · DAA 2018-20: med Sidsel Testrup';

const formodetFar = { ...model, indexes: { ...model.indexes, konfByEdge: { ...model.indexes.konfByEdge, '22|20': 'formodet' } } } as Model;
const visGruppe = (m: Model, foraelderId: string, gruppe: number) => render(
  <BoerneRaekke boern={byggFokusRaekker(m, foraelderId)!.boerneGrupper[gruppe].boern} foraelderId={foraelderId} model={m} onFocus={jest.fn()} />);

describe('udgaverne er uenige om moderen', () => {
  it.each([0, 1])('stamtræet, ægteskab %i: barnets kort har mærket, og VoiceOver læser udgavernes udsagn', async (gruppe) => {
    await visGruppe(model, '20', gruppe);
    const barn = screen.getByRole('button', { name: `Margrethe Opdigt, * 1630, Udgaverne er uenige, ${LINJE}` });
    expect(within(barn).getByText('Udgaverne er uenige')).toBeTruthy();
    // Søsteren (ingen uenighed) står kun under sin mor, uden mærke.
    expect(screen.queryAllByRole('button', { name: 'Karen Opdigt, 1640' })).toHaveLength(gruppe);
  });

  it('stamtræet, en udgave-uenig mor i fokus: mærket står i stedet for »omstridt«', async () => {
    await visGruppe(model, '11', 0);
    expect(screen.getByText('Udgaverne er uenige')).toBeTruthy();
    expect(screen.queryByText('omstridt')).toBeNull();
  });

  it('stamtræet, formodet far, som udgaverne er enige om: »formodet« bliver stående', async () => {
    await visGruppe(formodetFar, '20', 0);
    expect(screen.getByRole('button', { name: `Margrethe Opdigt, * 1630, formodet, Udgaverne er uenige, ${LINJE}` })).toBeTruthy();
    expect(screen.getByText('formodet')).toBeTruthy();
  });

  it('personskærmen viser beskeden om ufuldstændige data én gang (#444)', async () => {
    useStore.setState({ model, status: 'ready', source: 'live', ufuldstaendig: true });
    await render(<PersonSkaerm />);
    expect(screen.getAllByText(/^Nogle oplysninger kunne ikke hentes/)).toHaveLength(1);
    useStore.setState({ ufuldstaendig: false });
  });

  it('personskærmen: barnet har mærket og udgavernes udsagn under begge ægteskaber', async () => {
    useStore.setState({ model });
    await render(<PersonSkaerm />);
    const raekker = screen.getAllByRole('link', { name: /Margrethe Opdigt/ });
    expect(raekker).toHaveLength(2);
    for (const r of raekker) {
      expect(within(r).getByText('Udgaverne er uenige')).toBeTruthy();
      expect(within(r).getByText(LINJE)).toBeTruthy();
    }
    expect(within(screen.getByRole('link', { name: /Karen Opdigt/ })).queryByText(/uenige/)).toBeNull();
  });

  it('personskærmen, formodet far, som udgaverne er enige om: »formodet« bliver stående', async () => {
    useStore.setState({ model: formodetFar });
    await render(<PersonSkaerm />);
    for (const r of screen.getAllByRole('link', { name: /Margrethe Opdigt/ })) expect(within(r).getByText('formodet')).toBeTruthy();
  });

  it('barnets personskærm: forældrene får udgaven eller konfidensordet, og uenigheden står under (#820, R38-13)', async () => {
    mockId = '22';
    useStore.setState({ model: formodetFar });
    await render(<PersonSkaerm />);
    expect(screen.getByText('formodet')).toBeTruthy(); // faderen er udgaverne enige om
    expect(screen.getByText('ifølge DAA 1939')).toBeTruthy();
    expect(screen.getByText('ifølge DAA 2018-20')).toBeTruthy();
    expect(screen.getByLabelText(`Udgaverne er uenige om moderen. ${LINJE}`)).toBeTruthy();
  });

  it('»Ingen post i DAA 1939« ved barnet, som den valgte udgave ikke har en post om', async () => {
    const kilde = (sourceId: string, udgave: string) => ({ ref: 'V, nr. 1', work: udgave, udgave, sourceId });
    const nr = (sourceId: string) => ({ sourceId, linje: 'V', nr: 1, nrLabel: null });
    useStore.setState({ model: {
      ...model, sourcesBy: { '20': [kilde('1', 'DAA 2018-20'), kilde('3', 'DAA 1939')] }, bogNrBy: { '20': [nr('1'), nr('3')] },
      udgaveForPersonRaekke: { '12': '3', '22': '1', '23': '1' },
    } as unknown as Model });
    await render(<PersonSkaerm />);
    expect(screen.queryByText('Ingen post i DAA 1939')).toBeNull();
    await fireEvent.press(screen.getByRole('radio', { name: 'DAA 1939' }));
    expect(screen.getAllByText('Ingen post i DAA 1939')).toHaveLength(1);
    expect(within(screen.getByRole('link', { name: /Karen Opdigt/ })).getByText('Ingen post i DAA 1939')).toBeTruthy();
  });

  it('en sikker forælder får intet forbehold', async () => {
    mockId = '23';
    useStore.setState({ model });
    await render(<PersonSkaerm />);
    expect(screen.queryByText(/ifølge|formodet|sandsynlig|omstridt|uenige/)).toBeNull();
  });
});
