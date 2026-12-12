import { kunAarstal, slaegtledTekst } from '../selectors';

const k = (linje: string, lokal: number | null, gennem: number | null = null) => ({ linje, lokal, gennem });

test.each([
  { navn: 'ingen koordinater', coords: [], linje: 'V', forventet: null },
  { navn: 'kun 1939 uden tal', coords: [k('1939', null)], linje: '1939', forventet: null },
  { navn: 'linje uden gennemgående tal', coords: [k('III', 12)], linje: 'III', forventet: '12. slægtled' },
  { navn: 'udgået linje: årbogens »1. (12.)«', coords: [k('V', 1, 12)], linje: 'V', forventet: '1. (12.) slægtled' },
  { navn: 'person i to linjer: viser den valgte', coords: [k('III', 12), k('V', 1, 12)], linje: 'III', forventet: '12. slægtled' },
  { navn: 'person i to linjer: anden linje', coords: [k('III', 12), k('V', 1, 12)], linje: 'V', forventet: '1. (12.) slægtled' },
  { navn: '1939-koordinat ignoreres', coords: [k('V', 6, 17), k('1939', null)], linje: 'V', forventet: '6. (17.) slægtled' },
  { navn: 'uenige tal i samme linje', coords: [k('V', 6), k('V', 7)], linje: 'V', forventet: null },
  { navn: 'ingen linje', coords: [k('V', 6)], linje: null, forventet: null },
])('slaegtledTekst: $navn', ({ coords, linje, forventet }) => {
  expect(slaegtledTekst(coords, linje)).toBe(forventet);
});

test.each([
  { born: 1830, died: 1837, forventet: '* 1830 † 1837' },
  { born: 1830, died: null, forventet: '* 1830' },
  { born: null, died: 1837, forventet: '† 1837' },
  { born: null, died: null, forventet: 'ca. 1830' },
])('kunAarstal giver $forventet', ({ born, died, forventet }) => {
  expect(kunAarstal({ born, died, years: 'ca. 1830' })).toBe(forventet);
});
