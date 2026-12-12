import { entydigtSlaegtled } from '../selectors';

test.each([
  { lokale: [], led: null },
  { lokale: [7], led: 7 },
  { lokale: [7, 7], led: 7 },
  { lokale: [7, 8], led: null },
])('entydigtSlaegtled giver $led for $lokale', ({ lokale, led }) => {
  expect(entydigtSlaegtled({ '101': lokale.map((lokal) => ({ lokal })) }, '101')).toBe(led);
});
