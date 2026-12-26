// »Start fra« i stamtræet (plan 2026-11-29-stamtrae-fokus, Task 3): genveje over søgningen, mens feltet er tomt.
import { fireEvent, render } from '@testing-library/react-native';

const mockState = { slaegter: [], model: { persons: [{ id: '1', name: 'Anna Testesen', years: '' }, { id: '2', name: 'Bent Prøvesen', years: '' }] } };
jest.mock('../../store/useStore', () => ({ useStore: (sel: (s: typeof mockState) => unknown) => sel(mockState) }));

import { PersonPicker } from '../PersonPicker';

const forslag = [{ id: '1', etiket: '▲ Slægtens stamfader' }];

test('forslag vises med tomt søgefelt og vælger personen', () => {
  const onPick = jest.fn();
  const v = render(<PersonPicker visible title="Start fra" onClose={() => {}} onPick={onPick} forslag={forslag} />);
  fireEvent.press(v.getByText('▲ Slægtens stamfader'));
  expect(onPick).toHaveBeenCalledWith('1');
});

test('forslagene forsvinder, når man søger', () => {
  const v = render(<PersonPicker visible title="Start fra" onClose={() => {}} onPick={() => {}} forslag={forslag} />);
  fireEvent.changeText(v.getByPlaceholderText('Søg navn…'), 'Bent');
  expect(v.queryByText('▲ Slægtens stamfader')).toBeNull();
  expect(v.getByText('Bent Prøvesen')).toBeTruthy();
});

test('uden forslag åbner tastaturet straks som før; med forslag gør det ikke', () => {
  const uden = render(<PersonPicker visible title="Vælg" onClose={() => {}} onPick={() => {}} />);
  expect(uden.getByPlaceholderText('Søg navn…').props.autoFocus).toBe(true);
  const med = render(<PersonPicker visible title="Start fra" onClose={() => {}} onPick={() => {}} forslag={forslag} />);
  expect(med.getByPlaceholderText('Søg navn…').props.autoFocus).toBe(false);
});

test('forslag med samme gruppe står som én blok med gruppens navn én gang', () => {
  const onPick = jest.fn();
  const v = render(<PersonPicker visible title="Start fra" onClose={() => {}} onPick={onPick} forslag={[
    { gruppe: 'Den holstenske linje', id: '1', etiket: '▲ Stamfader', undertekst: 'Anna Testesen' },
    { gruppe: 'Den holstenske linje', id: '2', etiket: '▼ Yngste', undertekst: 'Bent Prøvesen' },
  ]} />);
  expect(v.getAllByText('Den holstenske linje')).toHaveLength(1);
  fireEvent.press(v.getByText('▼ Yngste'));
  expect(onPick).toHaveBeenCalledWith('2');
});
