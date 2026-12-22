import { describe, expect, it } from 'vitest';
import { visDato } from '../visDato';

describe('visDato', () => {
  it.each([
    ['3 Juni 1977', '3. juni 1977'], ['03 JUN 1977', '3. juni 1977'], ['3. juni 1977', '3. juni 1977'],
    ['03.06.1977', '3. juni 1977'], ['13. febr. 1601', '13. feb. 1601'], ['13 FEB 1601', '13. feb. 1601'],
    ['3 Decbr. 1601', '3. dec. 1601'], ['6 MAY 1800', '6. maj 1800'], ['7 OCT 1800', '7. okt. 1800'],
    ['12\nSept. 1701', '12. sept. 1701'], ['† 7. dec. 1602', '7. dec. 1602'], ['29. febr. 1500', '29. feb. 1500'],
    ['1712 (25. marts)', '25. marts 1712'], ['1977 (juni)', 'juni 1977'], ['JUN 1977', 'juni 1977'], ['1977', '1977'],
    ['ABT 1767', 'ca. 1767'], ['o. 1767', 'ca. 1767'], ['omkr. 1767', 'ca. 1767'], ['omkring 1767', 'ca. 1767'],
    ['circa 1767', 'ca. 1767'], ['* ca. 1767', 'ca. 1767'], ['ABT JUN 1977', 'ca. juni 1977'],
    ['AFT 1834', 'efter 1834'], ['eft. 1834', 'efter 1834'], ['† efter 1834', 'efter 1834'],
    ['AFT 19 JAN 1671', 'efter 19. jan. 1671'], ['BEF 1606', 'før 1606'], ['† før 1606', 'før 1606'],
    ['11 Juni', '11. juni'], ['19 Febr.', '19. feb.'], ['* 5 MAY', '5. maj'], ['før 27 Maj', 'før 27. maj'],
    ['29 Febr.', '29. feb.'],
    ['senest 1414', 'senest 1414'], ['tidligst 1414', 'tidligst 1414'],
  ])('hele teksten: %j → %j', (raw, vist) => {
    expect(visDato(raw)).toBe(vist);
    expect(visDato(vist)).toBe(vist);
  });

  it.each([
    ['døbt 03 Juni 1977 i X Kirke', 'døbt 3. juni 1977 i X Kirke'],
    ['døbt 3 Juni 1977, begr. 9 Juli 1977', 'døbt 3. juni 1977, begr. 9. juli 1977'],
    ['døbt omkr. 1767 i X Kirke', 'døbt omkr. 1767 i X Kirke'],
    ['døbt 03.06.1977 i X Kirke', 'døbt 03.06.1977 i X Kirke'],
    ['Kammerherre 1712 (25. marts)', 'Kammerherre 1712 (25. marts)'],
  ])('inde i tekst: %j → %j', (raw, vist) => expect(visDato(raw)).toBe(vist));

  it.each([
    '1475?', '147(5?)', '1475 (?)', '3 Juni 1977?', '3 Juni 1977 (?)', 'døbt 3 Juni 1977? i X', '1342/1353',
    '3 Juni 1977/78', '1708-1712', '-1353', '(-1358)', '23-24 April 1602', '23.–24. April 1602', '31. april 1500',
    '29 FEB 1701', '03.13.1977', 'ung', '† lille', 's.d.', '10. s.m.', '6 Febr. s. A.', '…', '',
    '30 Febr.', '11 Juni?', '11-14 Juni', '12 Mand', '1768, 23 Juli', '26 Sept. s. A.', '2 Maj (Okt.)',
    'BET 1700 AND 1705', 'kort før 1761',
    'ſenest 1414', 'tidligſt 1414', '* † 1767', '*† 1767',
  ])('ordret: %j', (raw) => expect(visDato(raw)).toBe(raw));
});
