import { expect, it } from 'vitest';
import { stederIHjemomraadet } from '../udsnit';

it('hjemområdet rummer Danmark, Holsten og Skåne, men ikke fjerne steder', () => {
  const sted = (navn: string, lat: number, lon: number) => ({ navn, lat, lon });
  const steder = [sted('Skagen', 57.7, 10.6), sted('Hamborg', 53.55, 10), sted('Rønne', 55.1, 14.7), sted('Lissabon', 38.7, -9.1), sted('Moskva', 55.75, 37.6), sted('Oslo', 59.9, 10.75)];
  expect(stederIHjemomraadet(steder).map((s) => s.navn)).toEqual(['Skagen', 'Hamborg', 'Rønne']);
});
