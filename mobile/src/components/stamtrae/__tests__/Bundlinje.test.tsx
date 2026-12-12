import { render } from '@testing-library/react-native';
import { Bundlinje } from '../Bundlinje';

test('bundlinjen flytter markeringen fra Familier til Beregn slægtskab, når sammenligningen åbner', () => {
  const visningsnavne = [
    'Familier – familien omkring personen',
    'Generationer – op og ned gennem generationerne',
    'Slægtled – slægtleddene side om side',
  ];
  const onVisning = jest.fn();
  const onPress = jest.fn();
  const view = render(
    <Bundlinje visning="familie" onVisning={onVisning} slaegtskab={{ aaben: false, onPress }} />,
  );

  expect(view.getByRole('button', { name: visningsnavne[0], selected: true })).toBeOnTheScreen();
  expect(view.getByRole('button', { name: 'Beregn slægtskab', expanded: false })).toBeOnTheScreen();
  expect(view.getByText('Familier')).toBeOnTheScreen();
  expect(view.queryByText('Beregn slægtskab')).toBeNull();

  view.rerender(
    <Bundlinje visning="familie" onVisning={onVisning} slaegtskab={{ aaben: true, onPress }} />,
  );

  expect(view.getByRole('button', { name: 'Beregn slægtskab', selected: true, expanded: true })).toBeOnTheScreen();
  expect(view.getByText('Beregn slægtskab')).toBeOnTheScreen();
  for (const name of visningsnavne) {
    expect(view.getByRole('button', { name, selected: false })).toBeOnTheScreen();
  }
  expect(view.queryByText('Familier')).toBeNull();
});
