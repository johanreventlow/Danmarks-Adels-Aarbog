// Kør fra repo-roden: npx vitest run --root tools/maal-ensartede-datoer. Alle datoer er opdigtede.
import { describe, expect, it } from 'vitest';
import { andreOrdOgTegn, tjekVist } from './tjek';

describe('tjekVist', () => {
  it.each([
    ['ABT 1767', '1767'], ['3 Juni 1977', '4. juni 1977'], ['1475?', '1475'],
    ['X 1712 (25. marts)', 'X 1712 (25. marts), 25. marts 1712'],
  ])('fanger %j → %j', (kilde, vist) => expect(tjekVist(kilde, vist)).not.toEqual([]));

  it.each([
    ['ABT 1767', 'ca. 1767'], ['03 JUN 1977', '3. juni 1977'], ['1712 (25. marts)', '25. marts 1712'],
  ])('godtager %j → %j', (kilde, vist) => expect(tjekVist(kilde, vist)).toEqual([]));

  it.each([
    ['AFT 1834', 'før 1834'], ['1767', 'ca. 1767'], ['3 Juni 1977', '3. juli 1977'], ['3 Juni 1977', '3. juni 1978'],
    ['3 Juni 1977', 'juni 1977'], ['JUN 1977', '1. juni 1977'], ['1977', '1977, 1977'],
    ['3 Juni 1977 og 5 Juli 1978', '3. juli 1977 og 5. juni 1978'],
    ['3 Juni\n1977', '4. juni 1977'], ['11 Juni', '13. juni'], ['11 Juni', '11. juli'], ['før 27 Maj', '27. maj'], ['11 Juni', '11. juni 1977'],
  ])('fanger også %j → %j', (kilde, vist) => expect(tjekVist(kilde, vist)).not.toEqual([]));

  it.each([
    ['03.06.1977', '3. juni 1977'], ['13. febr. 1601', '13. feb. 1601'], ['† efter 1834', 'efter 1834'], ['o. 1767', 'ca. 1767'],
    ['11 Juni', '11. juni'], ['19 Febr.', '19. feb.'], ['1977 (juni)', 'juni 1977'], ['BEF 1606', 'før 1606'], ['AFT 19 JAN 1671', 'efter 19. jan. 1671'],
    ['døbt 03 May 1977 i X Kirke', 'døbt 3. maj 1977 i X Kirke'],
    // linjeskift og dobbelte mellemrum er skrivemåde
    ['3 Juni\n1977', '3. juni 1977'], ['Kammerherre, 1702\n(30  Maj)', 'Kammerherre, 30. maj 1702'],
    // datofeltet, der står i teksten, udelades: færre forekomster er i orden
    ['døbt 3 Juni 1977, 3 Juni 1977', 'døbt 3. juni 1977'],
  ])('godtager også %j → %j', (kilde, vist) => expect(tjekVist(kilde, vist)).toEqual([]));

  it('korte leveår: kun årstal og forbehold', () => {
    expect(tjekVist('ABT 3 JUN 1767', 'ca. 1767', { kunAarOgForbehold: true })).toEqual([]);
    expect(tjekVist('ABT 3 JUN 1767', '1767', { kunAarOgForbehold: true })).not.toEqual([]);
    expect(tjekVist('3 JUN 1767', '1768', { kunAarOgForbehold: true })).not.toEqual([]);
  });
});

describe('andreOrdOgTegn', () => {
  it('ser bort fra månedsord, forbehold og tegnsætning', () => {
    expect(andreOrdOgTegn('døbt ABT 3 JUN 1701 (i X-by)')).toEqual(andreOrdOgTegn('døbt ca. 3. juni 1701 i X-by'));
  });
  it.each([
    ['døbt 3 Juni 1701', '3. juni 1701'], ['3 Juni 1701 - 1702', '3. juni 1701 1702'], ['1701/02', '1701 02'],
  ])('skelner %j fra %j', (a, b) => expect(andreOrdOgTegn(a)).not.toEqual(andreOrdOgTegn(b)));
});
