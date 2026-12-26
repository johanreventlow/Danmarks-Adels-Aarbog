// Redaktionens liste over linjer på telefonen: pr. slægt, også når slægten ikke er udgivet (7b L4). Opdigtede data.
import { fireEvent, render } from '@testing-library/react-native';

const mockPush = jest.fn();
jest.mock('expo-router', () => ({ useRouter: () => ({ push: mockPush }) }));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../../data/redaktionRead', () => ({
  SLAEGT_SUBJEKT_ID: 1,
  fetchLineages: async () => [
    { id: 11, source_id: 5, kode: 'I', navn: 'Nordre Linje', slaegt_id: 1 },
    { id: 20, source_id: 5, kode: null, navn: 'Ask', slaegt_id: 2 }, { id: 21, source_id: 5, kode: 'S9', navn: 'Ask', slaegt_id: 2 },
  ],
}));
const mockSlaegter = [{ id: '2', slug: 'ask', navn: 'Ask', ikkeUdgivet: true }, { id: '1', slug: 'reventlow', navn: 'Reventlow' }];
const mockFejl = { vaerdi: false };
jest.mock('../../store/useStore', () => ({ useStore: (sel: (s: unknown) => unknown) => sel({ rolle: 'redaktion', slaegter: mockSlaegter, slaegterFejl: mockFejl.vaerdi }) }));

import SlaegtListe from '../../app/redaktion/entitet/slaegt';

it('kun linjer i udgivne slægter; rødder er ikke med, og den tekniske linje hedder som slægten', async () => {
  const view = render(<SlaegtListe />);
  await view.findByText('Nordre Linje');
  expect(view.getByText('Generelt om Reventlow')).toBeTruthy();
  expect(view.queryByText(/^Ask$|S9|null/)).toBeNull();
  view.unmount();
  mockSlaegter[0].ikkeUdgivet = false;
  const efter = render(<SlaegtListe />);
  await efter.findByText('Nordre Linje');
  expect(efter.getAllByRole('header').map((h) => h.props.children)).toEqual(['Ask', 'Reventlow']);
  fireEvent.press(efter.getAllByText('Ask')[1]);
  expect(mockPush).toHaveBeenCalledWith(expect.objectContaining({ params: { subjektType: 'lineage', subjektId: '21', navn: 'Ask' } }));
});

it('kan slægterne ikke hentes, vises linjerne ikke, og siden siger hvorfor', async () => {
  mockSlaegter.splice(0, 2, { slug: 'reventlow', navn: 'Reventlow' } as never);
  mockFejl.vaerdi = true;
  const view = render(<SlaegtListe />);
  await view.findByText(/Slægterne kunne ikke hentes/);
  expect(view.queryByText('Nordre Linje')).toBeNull();
  expect(view.getByText('Generelt om Reventlow')).toBeTruthy();
});
