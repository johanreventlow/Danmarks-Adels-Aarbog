import { grenLinjer, kunAarstal, slaegtledTekst } from '../selectors';

const k = (linje: string, lokal: number | null, gennem: number | null = null) => ({ sourceId: '1', linje, lokal, gennem });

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

test('slaegtledTekst kobler kildekoordinaten til den kanoniske linjenøgle', () => {
  const kildeKode = { '1:III': 'slaegt:9:lineage:3:scheme:canonical', '1:V': 'slaegt:9:lineage:5:scheme:canonical' };
  const coords = [k('III', 12), k('V', 1, 12), { sourceId: '3', linje: '1939', lokal: null, gennem: null }];
  expect(slaegtledTekst(coords, 'slaegt:9:lineage:5:scheme:canonical', kildeKode)).toBe('1. (12.) slægtled');
  expect(slaegtledTekst(coords, 'slaegt:9:lineage:3:scheme:canonical', kildeKode)).toBe('12. slægtled');
  // Den trykte kode alene matcher ikke en kanonisk nøgle, når afbildningen findes.
  expect(slaegtledTekst(coords, 'V', kildeKode)).toBeNull();
});

test('slaegtledTekst tager den nyeste udgaves tal, når udgaverne tæller forskelligt', () => {
  const kildeKode = { '1:IV': 'lensgrevelig', '3:V': 'lensgrevelig', '1:III': 'meckl', '3:III': 'meckl' };
  const udgaver = [{ sourceId: '1', aar: 2018 }, { sourceId: '3', aar: 1939 }];
  // Linjehoved: 2018-20 »1. (14.)«, 1939 »1« uden gennemgående tal → årbogens nyeste form.
  const hoved = [{ sourceId: '1', linje: 'IV', lokal: 1, gennem: 14 }, { sourceId: '3', linje: 'V', lokal: 1, gennem: null }];
  expect(slaegtledTekst(hoved, 'lensgrevelig', kildeKode, udgaver)).toBe('1. (14.) slægtled');
  // 1939 ligger 7 led under 2018-20 → 2018-20 vinder.
  const forskudt = [{ sourceId: '3', linje: 'III', lokal: 5, gennem: null }, { sourceId: '1', linje: 'III', lokal: 12, gennem: null }];
  expect(slaegtledTekst(forskudt, 'meckl', kildeKode, udgaver)).toBe('12. slægtled');
  // Kun 1939 har tal i linjen → 1939's tal.
  expect(slaegtledTekst([{ sourceId: '3', linje: 'III', lokal: 5, gennem: null }], 'meckl', kildeKode, udgaver)).toBe('5. slægtled');
  // Uenighed inden for nyeste udgave → intet tal.
  const uenig = [{ sourceId: '1', linje: 'III', lokal: 12, gennem: null }, { sourceId: '1', linje: 'III', lokal: 13, gennem: null }];
  expect(slaegtledTekst(uenig, 'meckl', kildeKode, udgaver)).toBeNull();
});

test('grenLinjer finder linjer med gennemgående slægtled via kanonisk nøgle', () => {
  const coords = [
    { sourceId: '1', linje: 'III', gennem: null }, { sourceId: '1', linje: 'V', gennem: 12 }, { sourceId: '3', linje: 'V', gennem: null },
  ];
  expect([...grenLinjer(coords, { '1:III': 'meckl', '1:V': 'grevelig', '3:V': 'lensgrevelig' })]).toEqual(['grevelig']);
  expect([...grenLinjer(undefined)]).toEqual([]);
});
