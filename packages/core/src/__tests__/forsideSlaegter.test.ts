import { describe, expect, it } from 'vitest';
import { forsideSlaegter, laesSlugs, skiftFulgt } from '../forsideSlaegter';

const ALLE = ['ask', 'birk', 'bøg', 'eg', 'el', 'gran', 'hassel', 'pil'].map((slug) => ({ slug }));
const slugs = (fulgte: string[], besoegte: string[]) => forsideSlaegter(ALLE, fulgte, besoegte).map((s) => s.slug);

describe('forsideSlaegter', () => {
  it('fulgte først, så senest besøgte, så listen; højst seks og ingen to gange', () => {
    expect(slugs(['pil'], ['gran', 'pil', 'eg'])).toEqual(['pil', 'gran', 'eg', 'ask', 'birk', 'bøg']);
  });
  it('en ny læser får de første seks; en slægt, læseren ikke kan se, springes over', () => {
    expect(slugs([], [])).toEqual(['ask', 'birk', 'bøg', 'eg', 'el', 'gran']);
    expect(slugs(['skjult'], ['væk', 'el'])[0]).toBe('el');
  });
  it('følger man flere end seks, vises de første seks fulgte', () => {
    expect(slugs(['pil', 'hassel', 'gran', 'el', 'eg', 'bøg', 'birk'], [])).toEqual(['pil', 'hassel', 'gran', 'el', 'eg', 'bøg']);
  });
});

it('skiftFulgt og laesSlugs', () => {
  expect(skiftFulgt(['ask'], 'pil')).toEqual(['ask', 'pil']);
  expect(skiftFulgt(['ask', 'pil'], 'ask')).toEqual(['pil']);
  expect(laesSlugs(null)).toEqual([]);
  expect(laesSlugs('reventlow')).toEqual(['reventlow']);
  expect(laesSlugs('ask,pil,ask,')).toEqual(['ask', 'pil']);
});
