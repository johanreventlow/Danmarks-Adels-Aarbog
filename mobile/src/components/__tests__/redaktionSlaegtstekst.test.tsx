// En linjetekst på telefonen, åbnet på en direkte adresse (7b L4): kun i en udgivet slægt. Opdigtede data.
import { act, fireEvent, render } from '@testing-library/react-native';

const mockParams = { subjektType: 'lineage', subjektId: '21', navn: 'Ask' };
jest.mock('expo-router', () => ({ useLocalSearchParams: () => mockParams }));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/NarrativEditor', () => { const { Text } = jest.requireActual('react-native'); return { NarrativEditor: () => <Text>editor</Text> }; });
jest.mock('../redaktion/MaterialeSektion', () => ({ MaterialeSektion: () => null }));
jest.mock('../../lib/media', () => ({ useMediaAndThumbUris: () => ({ thumbUris: {} }) }));
const mockLinjer = jest.fn();
jest.mock('../../data/redaktionRead', () => ({ fetchLineages: () => mockLinjer() }));
type Tilstand = { slaegter: { id?: string; slug: string; navn: string; ikkeUdgivet?: boolean }[]; slaegterFejl: boolean };
const mockTilstand: Tilstand = { slaegter: [], slaegterFejl: false };
jest.mock('../../store/useStore', () => ({
  useStore: (sel: (s: unknown) => unknown) => sel({ rolle: 'redaktion', session: { user: { id: 'u1' } }, ...mockTilstand }),
}));

import SlaegtNarrativ from '../../app/redaktion/entitet/slaegt-narrativ';

const REVENTLOW = { id: '1', slug: 'reventlow', navn: 'Reventlow' };
const ASK = { id: '2', slug: 'ask', navn: 'Ask' };
beforeEach(() => {
  Object.assign(mockParams, { subjektType: 'lineage', subjektId: '21' });
  Object.assign(mockTilstand, { slaegter: [{ ...ASK, ikkeUdgivet: true }, REVENTLOW], slaegterFejl: false });
  mockLinjer.mockResolvedValue([
    { id: 11, source_id: 5, kode: 'I', navn: 'Nordre Linje', slaegt_id: 1 }, { id: 21, source_id: 5, kode: 'S9', navn: 'Ask', slaegt_id: 2 },
  ]);
});

it('en linje i en slægt, der ikke er udgivet, kan ikke redigeres', async () => {
  const view = render(<SlaegtNarrativ />);
  await view.findByText(/slægten er udgivet/);
  expect(view.queryByText('editor')).toBeNull();
});

it('en linje i en udgivet slægt kan, og den bliver åben, mens slægterne hentes igen', async () => {
  mockParams.subjektId = '11';
  const view = render(<SlaegtNarrativ />);
  await view.findByText('editor');
  Object.assign(mockTilstand, { slaegter: [{ slug: 'reventlow', navn: 'Reventlow' }], slaegterFejl: true });
  view.rerender(<SlaegtNarrativ />);
  expect(view.getByText('editor')).toBeTruthy();
});

it('kan slægterne ikke hentes, siger siden det; det samme gælder linjerne', async () => {
  Object.assign(mockTilstand, { slaegter: [{ slug: 'reventlow', navn: 'Reventlow' }], slaegterFejl: true });
  const view = render(<SlaegtNarrativ />);
  await view.findByText(/Slægterne kunne ikke hentes/);
  expect(view.queryByText('editor')).toBeNull();
  view.unmount();
  Object.assign(mockTilstand, { slaegter: [ASK, REVENTLOW], slaegterFejl: false });
  mockLinjer.mockRejectedValueOnce(new Error('Eksempelfejl'));
  const uden = render(<SlaegtNarrativ />);
  await uden.findByText(/Linjerne kunne ikke hentes/);
  fireEvent.press(uden.getByText('Prøv igen'));
  await uden.findByText('editor');
});

it('»Generelt om Reventlow« venter ikke på linjerne', async () => {
  Object.assign(mockParams, { subjektType: 'slaegt', subjektId: '1' });
  const view = render(<SlaegtNarrativ />);
  expect(view.getByText('editor')).toBeTruthy();
  await act(async () => {});
});
