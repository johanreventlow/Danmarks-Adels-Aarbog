// #389 (projektejeren 1/12): redaktionens vurdering står som »jf. …« med et ⓘ, der viser forklaringen ved tryk.
// Opdigtede kildeetiketter.
import { fireEvent, render } from '@testing-library/react-native';
import { FaktaKilde, VURDERING_INFO_NAVN } from '../FaktaKilde';

const FORKLARING = 'Redaktionens vurdering med henvisning til bogen — bogen siger ikke dette ordret.';

test('bogens ord: kun etiketten, intet ⓘ', () => {
  const v = render(<FaktaKilde source={{ kind: 'import', label: 'DAA 1939, s. 56', recordRef: null }} />);
  expect(v.getByText('DAA 1939, s. 56')).toBeTruthy();
  expect(v.queryByLabelText(VURDERING_INFO_NAVN)).toBeNull();
});

test('vurdering: »jf. …« og et ⓘ, der skifter forklaringen ved tryk', () => {
  const v = render(<FaktaKilde source={{ kind: 'import', label: 'jf. DAA 1939, s. 55', recordRef: null, vurdering: true }} />);
  expect(v.getByText('jf. DAA 1939, s. 55')).toBeTruthy();
  const knap = v.getByRole('button', { name: VURDERING_INFO_NAVN });
  expect(v.queryByText(FORKLARING)).toBeNull();
  fireEvent.press(knap);
  expect(v.getByText(FORKLARING)).toBeTruthy();
  fireEvent.press(knap);
  expect(v.queryByText(FORKLARING)).toBeNull();
});
