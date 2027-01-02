import { expect, it } from 'vitest';
import { kortSti, laesKortAdresse } from '../kortAdresse';

it('læser og skriver det samme valg', () => {
  for (const sti of ['/kort', '/kort?slaegt=ask,birk', '/kort?person=7', '/kort?person=7&kreds=aner&fra=1700&til=1799']) {
    expect(kortSti(laesKortAdresse(sti.slice(5)), null)).toBe(sti);
  }
});

it('afviser det, der ikke giver mening', () => {
  const tomt = { slugs: [], person: null, periode: null };
  expect(laesKortAdresse('?person=<b>&fra=1800&til=1700')).toEqual(tomt);
  expect(laesKortAdresse('?fra=1700')).toEqual(tomt);
  expect(laesKortAdresse('?slaegt=a,b,b,c,d,e').slugs).toEqual(['a', 'b', 'c', 'd']);
  expect(laesKortAdresse('?person=7&kreds=x&slaegt=a')).toEqual({ ...tomt, person: { id: '7', kreds: 'egne' } });
});

it('læserens egen person skrives aldrig', () => {
  expect(kortSti({ slugs: [], person: { id: '7', kreds: 'aner' }, periode: null }, '7')).toBe('/kort');
});
