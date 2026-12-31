import { expect, test } from 'vitest';
import { SLAGS, slagsFor } from '../slags';

test('seksten_noegler_uaendret', () => {
  expect(SLAGS.map((s) => s.key)).toEqual(['person', 'family', 'slaegt', 'narrative', 'estate', 'steder', 'majorat', 'org', 'arms',
    'source', 'media', 'foraeldre-konflikter', 'kildepersonaer', 'sammenlign', 'feed', 'slettede-personer']);
  expect(SLAGS.filter((s) => !s.iMenu).map((s) => s.key)).toEqual(['narrative']);
});

test('hver_noegle_har_en_plads', () => {
  expect(new Set(SLAGS.map((s) => s.plads))).toEqual(new Set(['personer', 'godser', 'steder', 'billeder', 'overblik', 'mere']));
  for (const s of SLAGS) expect([s.key, slagsFor(s.key)]).toEqual([s.key, s]);
  expect(slagsFor('findes-ikke')).toBeUndefined();
});
