import { describe, expect, it } from 'vitest';
import { livsdatoFelter } from '../livsdatoFelter';

// Én kilde til personens årstal ud fra visning_foedt/visning_doed: web-modellen og forside-filens Vercel-funktion
// (#607 pkt 1c) skal læse datoerne ens, ellers kan filen udelade en person, browseren regner for forsideværdig.
describe('livsdatoFelter', () => {
  it('læser år, spænd og tekst', () => {
    expect(livsdatoFelter('3. marts 1700', '† 1706/1720')).toEqual({
      born: 1700, died: 1706, foedtSpaend: [1700, 1700], doedSpaend: [1706, 1720],
      foedtTekst: '3. marts 1700', doedTekst: '† 1706/1720',
    });
  });

  it('opløser »† s.å.« mod fødslen, så dødsspændet ikke er åbent', () => {
    const f = livsdatoFelter('4. maj 1801', '† 9. juni s.å.');
    expect(f.died).toBeNull();
    expect(f.doedSpaend).toEqual([1801, 1801]);
  });

  it('uden datoer: alt null', () => {
    expect(livsdatoFelter(null, undefined)).toEqual({
      born: null, died: null, foedtSpaend: null, doedSpaend: null, foedtTekst: null, doedTekst: null,
    });
  });
});
