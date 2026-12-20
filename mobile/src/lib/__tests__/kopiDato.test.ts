import { formaterKopiDato } from '../kopiDato';

test.each([
  [new Date(2091, 2, 3, 0, 15).getTime(), '3. marts'],
  [new Date(2091, 10, 28, 12).getTime(), '28. november'],
  [null, null],
])('formaterer kopiens skrivedato %s som %s', (skrevet, forventet) => {
  expect(formaterKopiDato(skrevet)).toBe(forventet);
});
