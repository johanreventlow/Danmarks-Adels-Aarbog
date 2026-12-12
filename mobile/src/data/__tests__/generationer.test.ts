import { kunAarstal } from '../selectors';

test.each([
  { born: 1830, died: 1837, forventet: '* 1830 † 1837' },
  { born: 1830, died: null, forventet: '* 1830' },
  { born: null, died: 1837, forventet: '† 1837' },
  { born: null, died: null, forventet: 'ca. 1830' },
])('kunAarstal giver $forventet', ({ born, died, forventet }) => {
  expect(kunAarstal({ born, died, years: 'ca. 1830' })).toBe(forventet);
});
