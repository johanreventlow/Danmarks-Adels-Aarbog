import { describe, expect, it } from 'vitest';
import { egetStartAar, embedeAarTaeller } from '../embedeOrden';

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

describe('embedeAarTaeller', () => {
  it('»s.å.« og tom periode arver årstallet fra embedet lige før i samme post', () => {
    const aar = embedeAarTaeller();
    expect(aar('1', '1753 (14. febr.)')).toBe(1753);
    expect(aar('1', 's.å. (25. april)')).toBe(1753);
    expect(aar('1', '1758 (6. dec.)')).toBe(1758);
    expect(aar('1', null)).toBe(1758);
    expect(aar('1', 's.å.-1847')).toBe(1758);
  });
  it('arver ikke på tværs af udgaveposter, og uden forgænger er året ukendt', () => {
    const aar = embedeAarTaeller();
    expect(aar('1', '1833 (19. marts)')).toBe(1833);
    expect(aar('2', 's.å. (17. aug.)')).toBeNull();
    expect(aar('2', null)).toBeNull();
  });
});
