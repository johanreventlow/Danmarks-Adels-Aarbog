import { describe, expect, it } from 'vitest';
import { egetStartAar, embedeNoegleTaeller } from '../embedeOrden';

describe('egetStartAar', () => {
  it('læser periodens første årstal', () => {
    expect(egetStartAar('1762 (17. maj)-1768')).toBe(1762);
    expect(egetStartAar('før 1675')).toBe(1675);
    expect(egetStartAar("fra 1690'erne")).toBe(1690);
  });
  it('relative og tomme perioder har intet eget startår', () => {
    expect(egetStartAar('s.å. (14. dec.)')).toBeNull();
    expect(egetStartAar('s.å.-1847')).toBeNull(); // kun slutåret; ikke 1847
    expect(egetStartAar('s.d.-1752')).toBeNull();
    expect(egetStartAar('S. m. (3. jan.)')).toBeNull();
    expect(egetStartAar(null)).toBeNull();
    expect(egetStartAar('  ')).toBeNull();
  });
});

describe('embedeNoegleTaeller', () => {
  it('»s.å.« og tom periode arver fra embedet lige før i samme post', () => {
    const n = embedeNoegleTaeller();
    expect(n('1', '1753 (14. febr.)')).toBe(17530214);
    expect(n('1', 's.å. (25. april)')).toBe(17530425);
    expect(n('1', '1758 (6. dec.)')).toBe(17581206);
    expect(n('1', null)).toBe(17581206);
    expect(n('1', 's.å.-1847')).toBe(17581206);
    expect(n('1', '1758')).toBe(17581206); // samme år uden dag: bliver stående efter den forrige
    expect(n('1', '1760')).toBe(17600000);
  });
  it('arver ikke på tværs af udgaveposter, og uden forgænger er året ukendt', () => {
    const n = embedeNoegleTaeller();
    expect(n('1', '1833 (19. marts)')).toBe(18330319);
    expect(n('2', 's.å. (17. aug.)')).toBeNull();
    expect(n('2', null)).toBeNull();
  });
  it('læser dagen foran året, men ikke en dato, der kan høre til slutåret', () => {
    const n = embedeNoegleTaeller();
    expect(n('1', '7. april 1779')).toBe(17790407);
    expect(n('2', '1753-58 (6. dec.)')).toBe(17530000);
    expect(n('3', '1727 (20. jan.)-1730 (12. okt.)')).toBe(17270120);
    expect(n('4', '1727 (24. ukendt)')).toBe(17270000);
  });
});
