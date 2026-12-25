// #552: skærmens to egne kildefelter til en persons oplysning siger, hvad siden viser. Opdigtede navne.
import { buildModel } from '@daa/core';
import { fireEvent, render, screen } from '@testing-library/react-native';

let mockKanSes: boolean | undefined = true;
let mockPrivat: Promise<boolean> = Promise.resolve(false); // den gemte værdi af »Privat«
beforeEach(() => { mockKanSes = true; mockPrivat = Promise.resolve(false); });

jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1' }),
  useFocusEffect: () => undefined,
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({ SkrivePreviewSheet: () => null }));
// dele, der henter for sig selv og ikke har kildefelter til personens oplysninger
jest.mock('../redaktion/ForaeldrePaastandePanel', () => ({ ForaeldrePaastandePanel: () => null }));
jest.mock('../redaktion/NarrativEditor', () => ({ NarrativEditor: () => null }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../data/load', () => ({ loadFromSupabase: jest.fn(() => new Promise(() => undefined)) }));
jest.mock('../../lib/supabase', () => ({
  sessionsloesKlient: () => null,
  supabase: { auth: { getSession: () => new Promise(() => undefined), onAuthStateChange: jest.fn() } },
}));
// kun de tre hentninger, felterne venter på, svarer; resten bliver stående som »henter«
jest.mock('../../data/redaktionRead', () => {
  const rigtig = jest.requireActual('../../data/redaktionRead');
  const aldrig = () => new Promise(() => undefined);
  return {
    ...Object.fromEntries(Object.entries(rigtig).map(([navn, v]) => [navn, navn.startsWith('fetch') ? aldrig : v])),
    fetchPersonEvidence: () => Promise.resolve({ koen: 'ukendt', felter: {}, kanSes: mockKanSes }),
    fetchForaeldreUkendtMarkering: () => Promise.resolve(null),
    fetchPersonPrivat: () => mockPrivat,
  };
});

import PersonEditor from '../../app/redaktion/person/[id]';
import { useStore } from '../../store/useStore';

const visPerson = async () => {
  useStore.setState({
    session: { user: { id: 'u1', email: 'u1@example.dk' } } as never, rolle: 'redaktion', model: null,
    redaktionModel: buildModel({
      persons: [{ id: '-1', name: 'Eksempel Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
      unions: [], parentChild: [],
    }) as never, redaktionStatus: 'ready',
  });
  await render(<PersonEditor />);
  expect(await screen.findByPlaceholderText('Kilde (fx DAA 1939 s.97)')).toBeTruthy();
};
const siger = (felt: string, tekst: string) => {
  expect(screen.getByPlaceholderText(felt).props.accessibilityHint).toBe(tekst);
  expect(screen.getAllByText(tekst).length).toBeGreaterThan(0);
};

test('to_tekster_ved_kildefelt: »forældre ukendt« og »+ Ny …«', async () => {
  await visPerson();
  expect(screen.getAllByText('Læserne ser oplysningen. Noten vises ikke på siden — skriv intet fortroligt.')).toHaveLength(1);
  siger('Kilde (fx DAA 1939 s.97)', 'Læserne ser oplysningen. Noten vises ikke på siden — skriv intet fortroligt.');
  const nye = await screen.findAllByText(/^\+ Ny /);
  await fireEvent.press(nye[0]); // navnet, som ikke får et mærke hos læserne
  siger('Kilde (valgfri)', 'Noten vises ikke på siden — skriv intet fortroligt.');
  await fireEvent.press(screen.getByText('Annullér'));
  await fireEvent.press((await screen.findAllByText(/^\+ Ny .*(titel|død)/i))[0]);
  siger('Kilde (valgfri)', 'Læserne ser oplysningen. Noten vises ikke på siden — skriv intet fortroligt.');
  expect(screen.getAllByText('Læserne ser oplysningen. Noten vises ikke på siden — skriv intet fortroligt.')).toHaveLength(2);
});

test.each([['kan ikke ses (levende, ikke publiceret eller ukendt)', false, () => Promise.resolve(false)],
  ['vides det ikke', undefined, () => Promise.resolve(false)], ['er lige gjort privat', true, () => Promise.resolve(true)],
  ['kan ses, men »Privat« hentes endnu', true, () => new Promise<boolean>(() => undefined)]] as const)(
  'personen %s: det loves ikke, at læserne ser oplysningen', async (_navn, kanSes, privat) => {
  mockKanSes = kanSes;
  mockPrivat = privat();
  await visPerson();
  siger('Kilde (fx DAA 1939 s.97)', 'Noten vises ikke på siden — skriv intet fortroligt.');
  await fireEvent.press((await screen.findAllByText(/^\+ Ny .*(titel|død)/i))[0]);
  siger('Kilde (valgfri)', 'Noten vises ikke på siden — skriv intet fortroligt.');
  expect(screen.queryByText(/^Læserne ser oplysningen/)).toBeNull();
});
