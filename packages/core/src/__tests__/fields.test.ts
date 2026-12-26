import { aarSpaend, fmtVisningsAar, fmtYears, kortLivsdato, parseYear, stripParen } from '../fields';
import { oploesRelativDato } from '../relativeDates';

// Rene felt-hjælpere (port fra design-HTML). Datalag-dækning: årstals-udtræk og
// leveår-formatering rammer mange rå-felter, så randtilfældene skal være fastlåst.

describe('parseYear — første 3-4-cifrede årstal', () => {
  test('rent årstal', () => {
    expect(parseYear('1640')).toBe(1640);
    expect(parseYear('999')).toBe(999);
  });
  test('årstal indlejret i tekst (præfiks/suffiks ignoreres)', () => {
    expect(parseYear('* 1640')).toBe(1640);
    expect(parseYear('født ca. 1640 i København')).toBe(1640);
    expect(parseYear('1640–1708')).toBe(1640); // første match
  });
  test('for kort til at være årstal → null', () => {
    expect(parseYear('85')).toBeNull();
    expect(parseYear('')).toBeNull();
    expect(parseYear('uden tal')).toBeNull();
  });
  test('null/undefined → null', () => {
    expect(parseYear(null)).toBeNull();
    expect(parseYear(undefined)).toBeNull();
  });
  test('5-cifret klump: tager de første 4 cifre', () => {
    expect(parseYear('12345')).toBe(1234);
  });
});

describe('fmtYears — leveår-visning', () => {
  test('begge år → »* født † død«', () => {
    expect(fmtYears('1671', '1738')).toBe('* 1671 † 1738');
    expect(fmtYears('21. juni 1671', '1. okt. 1738')).toBe('* 21. juni 1671 † 1. okt. 1738');
  });
  test('død med ord i stedet for år: ét tegn, aldrig »† †«', () => {
    expect(fmtYears(null, '† ung')).toBe('† ung');
    expect(fmtYears('1688', '† lille')).toBe('* 1688 † lille');
  });
  test('kun fødsel → "* år"', () => {
    expect(fmtYears('1640', null)).toBe('* 1640');
  });
  test('kun død → "† år"', () => {
    expect(fmtYears(null, '1708')).toBe('† 1708');
  });
  test('begge tomme → tom streng', () => {
    expect(fmtYears(null, null)).toBe('');
    expect(fmtYears('', '')).toBe('');
  });
  test('eksisterende symboler/whitespace renses bort før formatering', () => {
    expect(fmtYears('* 1640', '† 1708')).toBe('* 1640 † 1708');
    expect(fmtYears('  1640 ', '1708')).toBe('* 1640 † 1708');
  });
});

describe('stripParen — fjern omkransende parenteser/whitespace', () => {
  test('parenteser fjernes', () => {
    expect(stripParen('(1640–1708)')).toBe('1640–1708');
    expect(stripParen('  (ejer 1690) ')).toBe('ejer 1690');
  });
  test('uden parenteser bevares ordret', () => {
    expect(stripParen('ejer')).toBe('ejer');
  });
  test('null/undefined → tom streng', () => {
    expect(stripParen(null)).toBe('');
    expect(stripParen(undefined)).toBe('');
  });
});

describe('aarSpaend', () => {
  it('alle årstal i datoen; dage og måneder tæller ikke', () => {
    expect(aarSpaend('† 1406/1410')).toEqual([1406, 1410]);
    expect(aarSpaend('17. aug. 1840 på Aalstrup')).toEqual([1840, 1840]);
    expect(aarSpaend('mellem 1. og 4. juni 1697')).toEqual([1697, 1697]);
    expect(aarSpaend('† s.å.')).toBeNull();
    expect(aarSpaend(null)).toBeNull();
  });
  it('»s.å.« opløst mod fødslen giver fødselsåret', () => {
    expect(aarSpaend(oploesRelativDato('† s.å.', '* 12. maj 1650'))).toEqual([1650, 1650]);
  });
});

describe('fmtVisningsAar — livsdatoer vinder over floruit', () => {
  test('livsdatoer vises som fmtYears, floruit ignoreres', () => {
    expect(fmtVisningsAar('* 1640', '† 1708', '1660')).toBe('* 1640 † 1708');
  });
  test('fmtVisningsAar skriver datoer ens', () => {
    expect(fmtVisningsAar('03 JUN 1977', '† 14. febr. 1999', null)).toBe('* 3. juni 1977 † 14. feb. 1999');
    expect(fmtVisningsAar('ABT 1767', 'AFT 1834', null)).toBe('* ca. 1767 † efter 1834');
    expect(fmtVisningsAar(null, '† ung', null)).toBe('† ung');
    expect(fmtVisningsAar(null, '(-1358)', null)).toBe('† (-1358)');
    expect(fmtVisningsAar(null, null, '1712 (25. marts)')).toBe('Nævnes 25. marts 1712');
  });
  test('kun floruit-interval → Nævnes', () => {
    expect(fmtVisningsAar(null, null, '1349–1391')).toBe('Nævnes 1349–1391');
  });
  test('kun floruit-år → Nævnes', () => {
    expect(fmtVisningsAar(null, null, '1671')).toBe('Nævnes 1671');
  });
  test('intet → tom streng', () => {
    expect(fmtVisningsAar(null, null, null)).toBe('');
    expect(fmtVisningsAar(undefined, undefined, undefined)).toBe('');
  });
  test('delvis livsdato vinder også over floruit', () => {
    expect(fmtVisningsAar(null, '(-1358)', '1319–1363')).toBe(fmtYears(null, '(-1358)'));
  });
});

// Projektejeren 2026-11-24: en sammenfoldet persons overskrift viser kun årstallet, men bogens forbehold skal med.
// »† efter 1575« må ikke blive »† 1575«, og »147(5?)« (usikkert sidste ciffer, person 77) ikke »147«.
describe('kortLivsdato — årstal med bogens forbehold', () => {
  test('dag og måned falder bort', () => {
    expect(kortLivsdato('17. aug. 1840')).toBe('1840');
    expect(kortLivsdato('* 1. april 1603')).toBe('1603');
    expect(kortLivsdato('10 Juni\n1683')).toBe('1683');
  });
  test('forbehold foran årstallet bevares', () => {
    expect(kortLivsdato('† efter 1575')).toBe('efter 1575');
    expect(kortLivsdato('o. 1500')).toBe('ca. 1500');
    expect(kortLivsdato('* ca. 1484')).toBe('ca. 1484');
    expect(kortLivsdato('† før 1606')).toBe('før 1606');
    expect(kortLivsdato('† senest 1414')).toBe('senest 1414');
    expect(kortLivsdato('efter 4 Decbr. 1676 (saaret ved Lund)')).toBe('efter 1676');
    expect(kortLivsdato('† efter 17. jan. 1670')).toBe('efter 1670');
    expect(kortLivsdato('eft. 1672')).toBe('efter 1672');
    expect(kortLivsdato('kort før 1761, 25 Juli')).toBe('før 1761');
    expect(kortLivsdato('o.\n1655')).toBe('ca. 1655');
    expect(kortLivsdato('formentlig † 1677')).toBe('formentlig 1677');
    expect(kortLivsdato('† formentlig dec. 1530')).toBe('formentlig 1530');
    expect(kortLivsdato('* vist nok 1587')).toBe('vist nok 1587');
    expect(kortLivsdato('Var † 1485')).toBe('senest 1485');
    expect(kortLivsdato('levede 1363, var død Aaret efter (1364)')).toBe('1363/1364');
    expect(kortLivsdato('levede 14 April 1459, var død 24 Marts 1460')).toBe('1459/1460');
    expect(kortLivsdato('levede 1626, men død ikke længe efter')).toBe('efter 1626');
  });
  test('kortLivsdato beholder engelske forbehold', () => {
    expect(kortLivsdato('ABT 1767')).toBe('ca. 1767');
    expect(kortLivsdato('AFT 19 JAN 1671')).toBe('efter 1671');
    expect(kortLivsdato('BEF 1606')).toBe('før 1606');
    expect(kortLivsdato('omkring 1767')).toBe('ca. 1767');
    expect(kortLivsdato('1712 (25. marts)')).toBe('1712');
  });
  // En tekst, visDato ikke forstår, vises ordret; forbeholdet skal så oversættes her.
  test('forbehold bevares også, når resten af teksten ikke kan læses', () => {
    expect(kortLivsdato('ABT 1767 (?)')).toBe('ca. 1767?');
    expect(kortLivsdato('AFT 1767/68')).toBe('efter 1767/68');
    expect(kortLivsdato('BEF 1606 i Kiel')).toBe('før 1606');
    expect(kortLivsdato('circa 1767 (?)')).toBe('ca. 1767?');
    expect(kortLivsdato('omkring 1767 (?)')).toBe('ca. 1767?');
    expect(kortLivsdato('o. 1500 (?)')).toBe('ca. 1500?');
  });
  test('to mulige år bevares begge (#820)', () => {
    expect(kortLivsdato('1599 eller 1600')).toBe('1599 eller 1600');
    expect(kortLivsdato('† 1599 el. 1600')).toBe('1599 eller 1600');
    expect(kortLivsdato('* 3. maj 1599 eller 4. juni 1600')).toBe('1599 eller 1600');
    expect(kortLivsdato('ca. 1599 (eller 1600)')).toBe('ca. 1599 eller 1600');
    expect(kortLivsdato('1599 (?) eller før 1606')).toBe('1599? eller før 1606');
    expect(kortLivsdato('1599 – 1600')).toBe('1599–1600');
  });
  test('to datoer i samme år giver ét årstal', () => {
    expect(kortLivsdato('3. maj 1599 eller 4. juni 1599')).toBe('1599');
    expect(kortLivsdato('mellem 3. maj 1599 og 4. juni 1599')).toBe('1599');
    expect(kortLivsdato('3. eller 4. maj 1599')).toBe('1599');
    expect(kortLivsdato('mellem 3. maj og 4. juni 1599')).toBe('1599');
  });
  test('»mellem« med dag og måned beholder begge år', () => {
    expect(kortLivsdato('† mellem 14. juni 1363 og 2. maj 1364')).toBe('1363/1364');
    expect(kortLivsdato('† mellem 1469 (2. maj) og 1473 (8. maj)')).toBe('1469/1473');
  });
  test('et »eller« om andet end året tilføjer intet år', () => {
    expect(kortLivsdato('1712 i Kiel eller Slesvig')).toBe('1712');
    expect(kortLivsdato('1712 i Kiel, eller efter kirkebogen i Slesvig 1713')).toBe('1712');
    expect(kortLivsdato('1496 - 10. okt.')).toBe('1496');
  });
  test.each([
    ['levede 1363 eller 1364, var død 1370', '1363/1370'],
    ['levede 1599 eller 1600', '1599/1600'],
    ['mellem 14. juni og 2. maj 1364, og begravet 1365', '1364'],
    ['1599 på vejen mellem Kiel og Slesvig (bisat 1601 og flyttet 1605)', '1599'],
    ['mellem jul og nytår 1599 (kirkebogen og epitafiet 1600)', '1599'],
    ['3. eller 4. maj 1599 eller 1600', '1599 eller 1600'],
    ['12./13. jan. 1599 eller 1600', '1599 eller 1600'],
    ['1712 (25. marts) eller 1713', '1712 eller 1713'],
    ['1599? eller 1600', '1599 eller 1600'],
    ['1599 – 3. maj 1600', '1599–1600'],
    ['1599- 1600', '1599-1600'],
    ['1599 eller 1600/01', '1599 eller 1600/01'],
    ['mellem ca. 1363 og 1364', 'ca. 1363/1364'],
    ['mellem 159(8?) og 1600', '159(8?)/1600'],
    ['1599 eller gift 1620', '1599'],
    ['1599 eller over 100 år gammel', '1599'],
    ['1599 - 1200 daler', '1599'],
  ])('to år læses kun, når teksten siger det: %s', (tekst, ventet) => {
    expect(kortLivsdato(tekst)).toBe(ventet);
  });
  test('en lang tekst uden årspar læses hurtigt', () => {
    const foer = performance.now();
    kortLivsdato('mellem 1599 '.repeat(2000));
    kortLivsdato('3. maj '.repeat(3000));
    expect(performance.now() - foer).toBeLessThan(1000);
  });
  test('forbehold skrevet med punktum bevares', () => {
    expect(kortLivsdato('AFT. 1767 i Kiel')).toBe('efter 1767');
    expect(kortLivsdato('BEF. 1767/68')).toBe('før 1767/68');
    expect(kortLivsdato('abt. 1767 (?)')).toBe('ca. 1767?');
  });
  test('forbehold om dagen, ikke året, giver rent årstal', () => {
    expect(kortLivsdato('† 1496, før 10. okt.')).toBe('1496');
    expect(kortLivsdato('† før 1261 (22. aug.)')).toBe('før 1261');
    expect(kortLivsdato('† 1567, kort før 13. april')).toBe('1567');
    expect(kortLivsdato('† mellem 16. jan. og 23. april 1483')).toBe('1483');
    expect(kortLivsdato('† 1622 i Egernførde')).toBe('1622');
  });
  test('usikre og flertydige år bevares', () => {
    expect(kortLivsdato('† 1. aug. 147(5?)')).toBe('147(5?)');
    expect(kortLivsdato('† 1342/1353')).toBe('1342/1353');
    expect(kortLivsdato('1472—73')).toBe('1472—73');
    expect(kortLivsdato('1617-18')).toBe('1617-18');
    expect(kortLivsdato('† 12./13. jan. 1732')).toBe('1732');
    expect(kortLivsdato('1678 (?)')).toBe('1678?');
    expect(kortLivsdato('† mellem 1363 og 1364 (før 14. juni)')).toBe('1363/1364');
  });
  // Et årti er ikke et år: »1550'erne« må ikke blive til »1550«. Bogens apostrof bevares, som den står.
  test.each([
    ["† formentlig i 1550'erne", "formentlig 1550'erne"],
    ['† formentlig i 1550’erne', 'formentlig 1550’erne'],
    ["i 1550'erne", "1550'erne"],
    ['† i 1550’erne', '1550’erne'],
    ["o. 1550'erne", "ca. 1550'erne"],
    ['o. 1550’erne', 'ca. 1550’erne'],
    ['† i 1550erne', '1550erne'],
    ["1550'erne (?)", "1550'erne?"],
    ["i slutningen af 1550'erne", "1550'erne"],
    ["1540 eller 1550'erne", "1540 eller 1550'erne"],
    ["mellem 1540 og 1550'erne", "1540/1550'erne"],
    ["mellem 1550'erne og 1570", "1550'erne/1570"],
    ["1540 – 1550'erne", "1540–1550'erne"],
    ["levede i 1550'erne, men død ikke længe efter", "efter 1550'erne"],
  ])('et årti bliver ikke til et år: %s', (tekst, ventet) => {
    expect(kortLivsdato(tekst)).toBe(ventet);
  });
  test('tekst uden årstal bevares ordret', () => {
    expect(kortLivsdato('† lille')).toBe('lille');
    expect(kortLivsdato('ung')).toBe('ung');
    expect(kortLivsdato('+ ung')).toBe('ung'); // 1939-OCR'ens † som »+«
  });
});

describe('parseYear/aarSpaend — usikkert sidste ciffer', () => {
  test('»147(5?)« er 1475, ikke 147', () => {
    expect(parseYear('† 1. aug. 147(5?)')).toBe(1475);
    expect(aarSpaend('† 1. aug. 147(5?)')).toEqual([1475, 1475]);
  });
});
