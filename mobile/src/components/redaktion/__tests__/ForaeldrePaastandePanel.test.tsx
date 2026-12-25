// R39-12 (#860): et opslag, der fejler, må ikke ligne »ingen uenighed om forældrene«. Opdigtede data.
import { fireEvent, render, screen } from '@testing-library/react-native';
import { ForaeldrePaastandePanel } from '../ForaeldrePaastandePanel';

const mockSlot = jest.fn();
const mockFamilie = jest.fn();
jest.mock('../../../data/redaktionRead', () => ({
  fetchForaeldreSlot: (...a: unknown[]) => mockSlot(...a), fetchBarnFamilie: (...a: unknown[]) => mockFamilie(...a),
}));

const slot = { factId: 1, status: 'omstridt', paastande: [
  { assertionId: 2, familyId: 3, foraeldre: [{ personId: 4, navn: 'Prøvefar' }], udgave: 'Bog A', side: null, citat: null, valgt: false }] };
const INGEN: never[] = [];
const vis = () => render(<ForaeldrePaastandePanel personId="900300" onChange={() => undefined} sammeSom={INGEN} />);

beforeEach(() => { mockSlot.mockReset().mockResolvedValue(slot); mockFamilie.mockReset().mockResolvedValue(null); jest.spyOn(console, 'warn').mockImplementation(() => undefined); });
afterEach(() => { jest.restoreAllMocks(); });

test.each([['påstandene', mockSlot], ['personens egen familie', mockFamilie]])('fejler %s, siges det, og Prøv igen henter feltet', async (_navn, opslag) => {
  opslag.mockRejectedValueOnce(new Error('eksempelfejl'));
  vis();
  expect(await screen.findByText(/Kunne ikke hente kildernes forældre/)).toBeTruthy();
  expect(screen.queryByText('Vælg denne')).toBeNull();
  fireEvent.press(screen.getByText('Prøv igen'));
  expect(await screen.findByText('Vælg denne')).toBeTruthy();
  expect(screen.queryByText(/Kunne ikke hente/)).toBeNull();
});
