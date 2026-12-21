import type { KortLag } from '@daa/core';
import { fireEvent, render, screen } from '@testing-library/react-native';
import { LagArk } from '../kort/LagArk';
import { KORT_FORKLARING_SKYGGE } from '../geoMapHtml';

jest.mock('react-native-safe-area-context', () => ({ useSafeAreaInsets: () => ({ bottom: 0 }) }));

const alle: KortLag[] = ['foedsel', 'vielse', 'doed', 'begravelse', 'gods'];
const lagtal = { foedsel: 7, vielse: 3, doed: 5, begravelse: 2, gods: 11 };

function visArk(valgte: KortLag[] = alle) {
  const onValgte = jest.fn();
  render(<LagArk synlig valgte={valgte} lagtal={lagtal} onValgte={onValgte} onLuk={jest.fn()} />);
  return onValgte;
}

it('viser de fem lag i rækkefølge med navn og tal', () => {
  visArk();
  const navne = ['Fødsel', 'Vielse', 'Død', 'Begravelse', 'Godser'];
  expect(screen.getAllByRole('switch').map((k) => k.props.accessibilityLabel)).toEqual(navne);
  for (const navn of navne) expect(screen.getByText(navn)).toBeTruthy();
  for (const tal of Object.values(lagtal)) {
    expect(screen.getAllByText(String(tal))).toHaveLength(1);
  }
});

it('en kontakt slukker kun sit eget lag', () => {
  const onValgte = visArk();
  fireEvent(screen.getByRole('switch', { name: 'Død' }), 'valueChange', false);
  expect(onValgte).toHaveBeenCalledWith(['foedsel', 'vielse', 'begravelse', 'gods']);
});

it('tænder et slukket lag i fast rækkefølge', () => {
  const onValgte = visArk(['gods']);
  fireEvent(screen.getByRole('switch', { name: 'Fødsel' }), 'valueChange', true);
  expect(onValgte).toHaveBeenCalledWith(['foedsel', 'gods']);
});

it('det sidste lag kan slukkes', () => {
  const onValgte = visArk(['gods']);
  fireEvent(screen.getByRole('switch', { name: 'Godser' }), 'valueChange', false);
  expect(onValgte).toHaveBeenCalledWith([]);
});

it('viser forklaringen', () => {
  visArk();
  expect(screen.getByText(KORT_FORKLARING_SKYGGE)).toBeTruthy();
});
