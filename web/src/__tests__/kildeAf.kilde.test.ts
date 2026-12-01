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

  // #388's scriptbundne rettelser har citation med kilde, men kvalitet NULL; påstanden er redaktørens egen.
  // Læselaget (redaktionRead) gør NULL til undefined, så Oplysning-typen kender kun undefined.
  test('redaktørens egen bundne citation uden kvalitet viser noten, men er ikke en vurdering', () => {
    expect(kildeAf(opl([{ ...daa, kvalitet: undefined, citatTekst: 'nr. 5' }], false))).toBe('DAA 1939, s. 55 · nr. 5');
    expect(kildeAf(opl([{ ...daa, citatTekst: 'nr. 5' }], false))).toBe('DAA 1939, s. 55 · nr. 5');
  });

  test('fritekst-kilde uændret', () => {
    expect(kildeAf(opl([{ sourceId: null, citatTekst: 'Familiepapirer' }], false))).toBe('Familiepapirer');
  });
});
