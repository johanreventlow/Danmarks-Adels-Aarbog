// R38-31: knapperne må ikke ligge inde i baggrundens trykflade; så kan VoiceOver ikke nå dem.
import { fireEvent, render, screen } from '@testing-library/react-native';
import { StatusBar } from 'expo-status-bar';
import { Modal } from 'react-native';
import { Lightbox } from '../Lightbox';

jest.mock('../SignedImage', () => ({ SignedImage: () => null }));

const items = [1, 2, 3].map((n) => ({ id: String(n), uri: `https://e2e.invalid/${n}.jpg`, titel: `Prøvebillede ${n}` }));
type Knude = ReturnType<typeof screen.getByRole>;
const trykbarForaelder = (k: Knude) => {
  for (let n = k.parent; n; n = n.parent) if (typeof n.type === 'string' && n.props.accessible === true) return true;
  return false;
};

it('bladre- og lukkeknapperne står uden for andre trykflader og virker', () => {
  const onClose = jest.fn(); const onNavigate = jest.fn();
  render(<Lightbox items={items} index={1} onClose={onClose} onNavigate={onNavigate} />);
  const [forrige, naeste, luk] = ['Forrige billede', 'Næste billede', 'Luk billedevisning'].map((name) => screen.getByRole('button', { name }));
  expect([forrige, naeste, luk].map(trykbarForaelder)).toEqual([false, false, false]);
  fireEvent.press(forrige); fireEvent.press(naeste);
  expect(onNavigate.mock.calls).toEqual([[0], [2]]);
  expect(onClose).not.toHaveBeenCalled();
  fireEvent.press(luk);
  expect(onClose).toHaveBeenCalledTimes(1);
});

it('et tryk på billedet lukker stadig', () => {
  const onClose = jest.fn();
  render(<Lightbox items={items} index={0} onClose={onClose} onNavigate={jest.fn()} />);
  fireEvent.press(screen.getByLabelText('Prøvebillede 1'));
  expect(onClose).toHaveBeenCalledTimes(1);
});

// Begge dele skal til: iOS lader skærmen nedenunder bestemme skriftens farve, hvis laget er gennemsigtigt.
it('ur og batteri er lyse på den mørke baggrund', () => {
  render(<Lightbox items={items} index={0} onClose={jest.fn()} onNavigate={jest.fn()} />);
  expect(screen.UNSAFE_getByType(StatusBar).props.style).toBe('light');
  expect(screen.UNSAFE_getByType(Modal).props.transparent).toBeFalsy();
});
