import { fireEvent, render, screen } from '@testing-library/react-native';
import { PeriodeArk } from '../kort/PeriodeArk';

jest.mock('react-native-safe-area-context', () => ({ useSafeAreaInsets: () => ({ bottom: 0 }) }));

function aabn() {
  const onVaelg = jest.fn();
  const onLuk = jest.fn();
  render(<PeriodeArk
    spaend={[
      { fra: 1592, til: 1599, omtrentlig: false, relationId: null },
      { fra: 1700, til: 1717, omtrentlig: false, relationId: null },
    ]}
    periode={null} visUdenAar antalUdenAar={() => 3} onVaelg={onVaelg} onLuk={onLuk}
  />);
  return { onVaelg, onLuk };
}

it('viser århundreder i data, årtier og det seneste år som sidste Til', () => {
  const { onVaelg } = aabn();
  expect(screen.getByRole('button', { name: '1500-tallet' })).toBeOnTheScreen();
  expect(screen.queryByRole('button', { name: '1600-tallet' })).toBeNull();
  expect(screen.getByRole('button', { name: '1700-tallet' })).toBeOnTheScreen();
  fireEvent.press(screen.getByRole('button', { name: 'Fra 1590' }));
  fireEvent.press(screen.getByRole('button', { name: '1700' }));
  fireEvent.press(screen.getByRole('button', { name: 'Til 1717' }));
  expect(screen.queryByRole('button', { name: '1690' })).toBeNull();
  fireEvent.press(screen.getByRole('button', { name: '1710' }));
  const udenAar = screen.getByRole('checkbox', { name: 'Vis også dem uden årstal (3)', checked: true });
  fireEvent.press(udenAar);
  expect(onVaelg).not.toHaveBeenCalled();
  fireEvent.press(screen.getByRole('button', { name: 'Vis periode' }));
  expect(onVaelg).toHaveBeenCalledWith({ fra: 1700, til: 1710 }, false);
});

it('vælger et helt århundrede og kan nulstille hele perioden', () => {
  const { onVaelg } = aabn();
  fireEvent.press(screen.getByRole('button', { name: '1700-tallet' }));
  fireEvent.press(screen.getByRole('button', { name: 'Vis periode' }));
  expect(onVaelg).toHaveBeenCalledWith({ fra: 1700, til: 1799 }, true);
  fireEvent.press(screen.getByRole('button', { name: 'Hele perioden' }));
  expect(onVaelg).toHaveBeenLastCalledWith(null, true);
});
