import { act, fireEvent, render, screen } from '@testing-library/react-native';

jest.mock('../TopBar', () => ({ TopBar: () => null }));
import { CenterMsg } from '../CenterMsg';

test('»Prøv igen« viser, at der hentes, til hentningen er færdig (R39-13)', async () => {
  let faerdig = () => {};
  const hent = jest.fn(() => new Promise<void>((r) => { faerdig = r; }));
  await render(<CenterMsg title="Person" onProevIgen={hent}>Personen blev ikke fundet.</CenterMsg>);
  await fireEvent.press(screen.getByText('Prøv igen'));
  await fireEvent.press(screen.getByText('Henter …'));
  expect(hent).toHaveBeenCalledTimes(1);
  await act(async () => { faerdig(); });
  expect(screen.getByText('Prøv igen')).toBeTruthy();
});
