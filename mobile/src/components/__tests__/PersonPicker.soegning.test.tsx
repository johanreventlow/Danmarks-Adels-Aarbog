// Vælgeren bruger kernens søgning (#820, R38-04): navnet, som man siger det, stavemåder og årstal; nul træf siges.
import { fireEvent, render } from '@testing-library/react-native';

const mockPerson = (id: string, name: string, born: number | null, died: number | null, years: string) =>
  ({ id, name, born, died, years, title: '', bio: '', privat: false });
const mockState = { slaegter: [], model: { persons: [
  mockPerson('1', 'Christian Ditlev Prøvesen', 1748, 1827, '* 1748 † 1827'),
  mockPerson('2', 'Detlev Prøvesen', 1700, 1760, '* 1700 † 1760'),
  mockPerson('3', 'Detlev Prøvesen', 1650, 1710, '* 1650 † 1710'),
] } };
jest.mock('../../store/useStore', () => ({ useStore: (sel: (s: typeof mockState) => unknown) => sel(mockState) }));

import { PersonPicker } from '../PersonPicker';

const soeg = (q: string, raad?: string) => {
  const v = render(<PersonPicker visible title="Vælg" onClose={() => {}} onPick={() => {}} raadVedIngen={raad} />);
  fireEvent.changeText(v.getByPlaceholderText('Søg navn…'), q);
  return v;
};

test('mellemnavnet kan udelades, og en titel spærrer ikke', () => {
  expect(soeg('christian prøvesen').getByLabelText('Christian Ditlev Prøvesen, * 1748 † 1827')).toBeTruthy();
  expect(soeg('grev christian').getByLabelText('Christian Ditlev Prøvesen, * 1748 † 1827')).toBeTruthy();
});

test('stavemåden tåles, og et årstal skiller to med samme navn', () => {
  expect(soeg('Detlef').getAllByText('Detlev Prøvesen')).toHaveLength(2);
  const v = soeg('Detlef f. 1700');
  expect(v.getAllByText('Detlev Prøvesen')).toHaveLength(1);
  expect(v.getByText('* 1700 † 1760')).toBeTruthy();
});

test('nul træf: teksten siger, at nulevende er skjult; rådet gives kun, hvor det passer', () => {
  expect(soeg('xyz').getByText('Ingen hedder »xyz«')).toBeTruthy();
  expect(soeg('xyz').getByText('Nulevende personer vises ikke offentligt.')).toBeTruthy();
  expect(soeg('xyz', 'Begynd med en afdød forælder.').getByText('Nulevende personer vises ikke offentligt. Begynd med en afdød forælder.')).toBeTruthy();
});
