// Vælgeren Mandslinje | Kvindelinje over Slægt-gitteret: faner, trykflade og stor tekst.
import { fireEvent, render, screen } from '@testing-library/react-native';
import { StyleSheet } from 'react-native';
import { SporLinjeVaelger } from '../SporLinjeVaelger';
import { Colors } from '../../../theme/tokens';

function medSkrift(fontScale: number) {
  const native = jest.requireActual<{ useWindowDimensions: unknown }>('react-native');
  jest.spyOn(native, 'useWindowDimensions', 'get')
    .mockReturnValue(() => ({ width: 390, height: 844, scale: 3, fontScale }));
}

afterEach(() => jest.restoreAllMocks());

test('to faner med navn, valgt tilstand og 44 pt trykflade', async () => {
  medSkrift(1);
  const onVaelg = jest.fn();
  await render(<SporLinjeVaelger valgt="mand" onVaelg={onVaelg} />);
  expect(screen.getByTestId('spor-linje').props.accessibilityRole).toBe('tablist');
  const mand = screen.getByRole('tab', { name: 'Mandslinje – far først', selected: true });
  const kvinde = screen.getByRole('tab', { name: 'Kvindelinje – mor først', selected: false });
  for (const f of [mand, kvinde]) expect(StyleSheet.flatten(f.props.style).minHeight).toBeGreaterThanOrEqual(44);
  fireEvent.press(kvinde);
  expect(onVaelg).toHaveBeenCalledWith('kvinde');
});

test('kun den valgte side er fremhævet', async () => {
  medSkrift(1);
  await render(<SporLinjeVaelger valgt="kvinde" onVaelg={jest.fn()} />);
  expect(screen.getByRole('tab', { name: 'Kvindelinje – mor først', selected: true })).toBeOnTheScreen();
  expect(StyleSheet.flatten(screen.getByText('Kvindelinje').props.style).color).toBe(Colors.ink);
  expect(StyleSheet.flatten(screen.getByText('Mandslinje').props.style).color).toBe(Colors.inkMuted);
});

test('normal tekststørrelse: trykfladen rækker ned over båndet', async () => {
  medSkrift(1);
  await render(<SporLinjeVaelger valgt="mand" onVaelg={jest.fn()} />);
  const stil = StyleSheet.flatten(screen.getByTestId('spor-linje').props.style);
  expect(stil).toMatchObject({ minHeight: 44, marginBottom: -14, zIndex: 1 });
  expect(stil.height).toBeUndefined();
});

test('stor tekst: intet overlap, fanerne må brydes, og etiketterne klippes ikke', async () => {
  medSkrift(1.6);
  await render(<SporLinjeVaelger valgt="mand" onVaelg={jest.fn()} />);
  const stil = StyleSheet.flatten(screen.getByTestId('spor-linje').props.style);
  expect(stil).toMatchObject({ marginBottom: 0, flexWrap: 'wrap' });
  expect(stil.height).toBeUndefined();
  for (const navn of ['Mandslinje', 'Kvindelinje']) {
    expect(screen.getByText(navn).props.numberOfLines).toBeUndefined();
  }
});
