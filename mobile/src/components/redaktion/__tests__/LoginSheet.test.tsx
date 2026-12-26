// Login-felterne må ikke blive stående efter brug: den næste, der åbner arket, må ikke få dem foræret (#552).
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { Modal } from 'react-native';

const mockSignIn = jest.fn();
jest.mock('../../../data/redaktionWrite', () => ({ oversaetLaeseFejl: (s: string) => s }));
jest.mock('../../../store/useStore', () => ({ useStore: (sel: (s: unknown) => unknown) => sel({ doSignIn: mockSignIn }) }));

import { LoginSheet } from '../LoginSheet';

beforeEach(() => { mockSignIn.mockReset().mockResolvedValue(undefined); });

const udfyld = () => {
  fireEvent.changeText(screen.getByPlaceholderText('E-mail'), 'eksempel@example.dk');
  fireEvent.changeText(screen.getByPlaceholderText('Adgangskode'), 'opdigtet-kode');
};
const felter = () => [screen.getByPlaceholderText('E-mail').props.value, screen.getByPlaceholderText('Adgangskode').props.value];
const tryk = () => act(async () => { fireEvent.press(screen.getAllByText('Log ind').at(-1)!); });

test('efter et vellykket login er begge felter tomme', async () => {
  render(<LoginSheet visible onClose={() => {}} />);
  udfyld();
  await tryk();
  expect(felter()).toEqual(['', '']);
});

test('afvises login, bliver e-mailen stående', async () => {
  mockSignIn.mockRejectedValue(new Error('Forkert kode'));
  render(<LoginSheet visible onClose={() => {}} />);
  udfyld();
  await tryk();
  expect(felter()[0]).toBe('eksempel@example.dk');
});

test('lukkes arket, ryddes adgangskoden, men ikke e-mailen', async () => {
  const luk = jest.fn();
  const view = render(<LoginSheet visible onClose={luk} />);
  udfyld();
  await act(async () => { view.UNSAFE_getByType(Modal).props.onRequestClose(); });
  expect(luk).toHaveBeenCalled();
  view.rerender(<LoginSheet visible={false} onClose={luk} />);
  view.rerender(<LoginSheet visible onClose={luk} />);
  expect(felter()).toEqual(['eksempel@example.dk', '']);
});
