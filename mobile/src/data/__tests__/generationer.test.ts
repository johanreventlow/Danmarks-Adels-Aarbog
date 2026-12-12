import { entydigtSlaegtled, kunAarstal } from '../selectors';

test.each([
  { lokale: [], led: null },
  { lokale: [null], led: null },
  { lokale: [7], led: 7 },
  { lokale: [7, null], led: 7 },
  { lokale: [7, 7], led: 7 },
  { lokale: [7, 8], led: null },
  { lokale: [7, 8, null], led: null },
])('entydigtSlaegtled giver $led for $lokale', ({ lokale, led }) => {
  expect(entydigtSlaegtled({ '101': lokale.map((lokal) => ({ lokal })) }, '101')).toBe(led);
});

test.each([
  { born: 1830, died: 1837, forventet: '* 1830 † 1837' },
  { born: 1830, died: null, forventet: '* 1830' },
  { born: null, died: 1837, forventet: '† 1837' },
  { born: null, died: null, forventet: 'ca. 1830' },
])('kunAarstal giver $forventet', ({ born, died, forventet }) => {
  expect(kunAarstal({ born, died, years: 'ca. 1830' })).toBe(forventet);
});
