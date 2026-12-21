import { expect, test } from 'vitest';
import { stedEtiket } from '../index';

const navn = 'Testrup Kirke';

test('stedEtiket: føjer detaljen til stedets navn', () => {
  expect(stedEtiket({ navn, detalje: 'koret' })).toBe('Testrup Kirke (koret)');
});

test('stedEtiket: bruger stedets navn, når detaljen er udeladt', () => {
  expect(stedEtiket({ navn })).toBe(navn);
});

test.each([null, '', '  '])('stedEtiket: bruger stedets navn ved tom detalje %j', (detalje) => {
  expect(stedEtiket({ navn, detalje })).toBe(navn);
});
