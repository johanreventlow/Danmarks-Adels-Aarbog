import { render } from '@testing-library/react-native';
import { Bundlinje } from '../Bundlinje';

test('bundlinjen bevarer Familier som valgt, mens Slægtskab er udvidet', () => {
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
  expect(view.getByRole('button', { name: 'Find familieforbindelse', expanded: false })).toBeOnTheScreen();
  expect(view.getByText('Familier')).toBeOnTheScreen();
  expect(view.queryByText('Find familieforbindelse')).toBeNull();

  view.rerender(
    <Bundlinje visning="familie" onVisning={onVisning} slaegtskab={{ aaben: true, onPress }} />,
  );

  const slaegtskab = view.getByRole('button', { name: 'Find familieforbindelse', expanded: true });
  expect(slaegtskab.props.accessibilityState.selected).toBeUndefined();
  expect(view.getByRole('button', { name: visningsnavne[0], selected: true })).toBeOnTheScreen();
  expect(view.getByText('Familier')).toBeOnTheScreen();
  for (const name of visningsnavne.slice(1)) {
    expect(view.getByRole('button', { name, selected: false })).toBeOnTheScreen();
  }
});
