import { kildeAf } from '../Redaktion';
import type { Oplysning } from '../data/redaktionRead';

// #389: redaktørbundet kilde — udgave foran titel, note efter ·, »(vurdering)« kun for en sekundær egen DAA-påstand.
const daa = { sourceId: 3, sourceTitel: 'Dansk Adels Aarbog', sourceUdgave: 'DAA 1939', sourceSlags: 'DAA-udgave', sideTrykt: '55' };
const opl = (kilder: Oplysning['kilder'], uforanderlig?: boolean): Oplysning =>
  ({ assertionId: 1, vaerdi: 'test', kilder, erKonklusion: true, ...(uforanderlig === undefined ? {} : { uforanderlig }) });

describe('kildeAf — bundet kilde (#389)', () => {
  test('bogens ord med note: udgave, side og note', () => {
    expect(kildeAf(opl([{ ...daa, kvalitet: 'primær', citatTekst: 'nr. 5' }], false))).toBe('DAA 1939, s. 55 · nr. 5');
  });

  test('min vurdering på en DAA-udgave: (vurdering)', () => {
    expect(kildeAf(opl([{ ...daa, kvalitet: 'sekundær' }], false))).toBe('DAA 1939, s. 55 (vurdering)');
  });

  test('importeret påstand (uforanderlig sand eller mangler) er aldrig en vurdering', () => {
    expect(kildeAf(opl([{ ...daa, kvalitet: 'sekundær' }], true))).toBe('DAA 1939, s. 55');
    expect(kildeAf(opl([{ ...daa, kvalitet: 'sekundær' }]))).toBe('DAA 1939, s. 55');
  });

  test('bundet ikke-DAA-kilde (sekundær) er ikke en vurdering', () => {
    expect(kildeAf(opl([{ sourceId: 8, sourceTitel: 'Slægtsbog', sourceSlags: 'bog', sideTrykt: '7', kvalitet: 'sekundær' }], false)))
      .toBe('Slægtsbog, s. 7');
  });

  test('importeret primær citation med bogens tekst viser ingen note', () => {
    const tekst = 'Bogens fulde ordlyd, opdigtet eksempel.';
    expect(kildeAf(opl([{ ...daa, kvalitet: 'primær', citatTekst: tekst }], true))).toBe('DAA 1939, s. 55');
    expect(kildeAf(opl([{ ...daa, kvalitet: 'primær', citatTekst: tekst }]))).toBe('DAA 1939, s. 55');
  });

  // #388's 22 scriptbundne rettelser i prod: redaktørens egen påstand, bundet til DAA 1939, kvalitet NULL og en citat_tekst,
  // der gentager hele kildeangivelsen. Noten kræver kvalitet (valg A 1/12), ellers stod kilden dobbelt. Læselaget
  // (redaktionRead) gør NULL til undefined, så Oplysning-typen kender kun undefined.
  test('#388-formen: bundet citation uden kvalitet viser ingen note og er ikke en vurdering', () => {
    const gentaget = 'Dansk Adels Aarbog – DAA 1939, s. 53, nr. 2';
    expect(kildeAf(opl([{ ...daa, sideTrykt: '53', kvalitet: undefined, citatTekst: gentaget }], false))).toBe('DAA 1939, s. 53');
    expect(kildeAf(opl([{ ...daa, sideTrykt: '53', citatTekst: gentaget }], false))).toBe('DAA 1939, s. 53');
  });

  test('note kræver redaktørens egen påstand OG kvalitet', () => {
    expect(kildeAf(opl([{ ...daa, kvalitet: 'sekundær', citatTekst: 'nr. 5' }], false))).toBe('DAA 1939, s. 55 · nr. 5 (vurdering)');
    expect(kildeAf(opl([{ ...daa, kvalitet: 'primær', citatTekst: 'nr. 5' }], true))).toBe('DAA 1939, s. 55');
  });

  test('fritekst-kilde uændret', () => {
    expect(kildeAf(opl([{ sourceId: null, citatTekst: 'Familiepapirer' }], false))).toBe('Familiepapirer');
  });
});
