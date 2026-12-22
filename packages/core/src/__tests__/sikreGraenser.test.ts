import { expect, test } from 'vitest';
import { sikreGraenser } from '../aarSpaend';
import { aarSpaend } from '../fields';

// De grænser, bogens tekst kan bevise (#820, R38-10). null = ukendt.
test.each([
  ['† 1406/1410', [1406, 1410]],
  ['17. aug. 1840 på Aalstrup', [1840, 1840]],
  ['faldt mellem 3. og 5. juni 1697', [1697, 1697]],
  ['mellem 1363 og 1364 (før 10. maj)', [1363, 1364]],
  ['† 1496, før 10. okt.', [1496, 1496]],
  ['9. (10.?) maj 1700', [1700, 1700]],
  ['1700/01', [1700, 1701]],
  ['1698-99', [1698, 1699]],
  ['-1616', [1616, 1616]],
  ['levede 1363, var død Aaret efter (1364)', [1363, 1364]],
  ['levede 1626, men død ikke længe efter', [1626, null]],
  ['skal være bleven dræbt i krigen (sidst i live 1547, ukendt præcis dato)', [1547, null]],
  ['† efter 17. jan. 1670', [1670, null]],
  ['AFT 1575', [1575, null]],
  ['kort før 1761, 12 maj', [null, 1761]],
  ['var † 1616', [null, 1616]],
  ['var død 1616 (3. maj)', [null, 1616]],
  ['BEF 1616', [null, 1616]],
  ['o.\n1500', [null, null]],
  ['†ca. 1575', [null, null]],
  ['ca 1575', [null, null]],
  ['omtr. 1575', [null, null]],
  ['ikke før 1575', [null, null]],
  ['1678 (?)', [null, null]],
  // Et forbehold foran et spænd gælder begge år.
  ['ca. 1475/1480', [null, null]],
  ['formentlig 1475 eller 1480', [null, null]],
  ['efter 1475-1480', [1475, null]],
  ['før 1475/1480', [null, 1480]],
  // »var« alene er »var død«; »var i live« er det modsatte.
  ['var endnu i live 1480', [1480, null]],
  ['1480 (ca.)', [null, null]],
  ['1480 eller senere', [null, null]],
  ['1480erne', [null, null]],
  ['1400-tallet', [null, null]],
  ['147(5?)', [null, null]],
] as const)('død: %s', (tekst, ventet) => {
  expect(sikreGraenser(tekst, aarSpaend(tekst), 'doed')).toEqual(ventet);
});

test('levede og nævnt betyder ved en fødsel, at personen var født senest det år', () => {
  expect(sikreGraenser('nævnt 1490', [1490, 1490], 'foedt')).toEqual([null, 1490]);
  expect(sikreGraenser('nævnt 1490', [1490, 1490], 'doed')).toEqual([1490, null]);
});

test('uden tekst eller uden årstal i teksten gælder spændet; uden spænd er alt ukendt', () => {
  expect(sikreGraenser(null, [1640, 1641], 'doed')).toEqual([1640, 1641]);
  expect(sikreGraenser('† s.å.', [1650, 1650], 'doed')).toEqual([1650, 1650]);
  expect(sikreGraenser('ung', null, 'doed')).toEqual([null, null]);
});
