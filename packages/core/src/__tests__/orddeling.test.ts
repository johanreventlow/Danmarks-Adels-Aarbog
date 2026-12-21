import { describe, expect, it } from 'vitest';
import { rensOrddeling } from '../orddeling';
import { parseNarrativ } from '../mentions';

const SHY = '­';

describe('rensOrddeling (#600)', () => {
  it('samler et ord delt med blød bindestreg + mellemrum', () => {
    expect(rensOrddeling(`grevskaberne Reventlow og Christians${SHY} sæde (1851)`))
      .toBe('grevskaberne Reventlow og Christianssæde (1851)');
  });

  it('samler flere forekomster og flere mellemrum', () => {
    expect(rensOrddeling(`Christians${SHY} borg og Delmen${SHY}  horst`)).toBe('Christiansborg og Delmenhorst');
  });

  it('samler over ét linjeskift', () => {
    expect(rensOrddeling(`kommis${SHY}\nsionen`)).toBe('kommissionen');
    expect(rensOrddeling(`kommis${SHY} \r\n sionen`)).toBe('kommissionen');
  });

  it('bevarer et afsnitsskift efter bindestregen', () => {
    expect(rensOrddeling(`slut${SHY}\n\nNyt afsnit`)).toBe('slut\n\nNyt afsnit');
    expect(rensOrddeling(`slut${SHY} \n \nNyt afsnit`)).toBe('slut\n \nNyt afsnit');
  });

  it('fjerner en blød bindestreg uden luft og rører ikke almindelige bindestreger', () => {
    expect(rensOrddeling(`Strau${SHY}bingen`)).toBe('Straubingen');
    expect(rensOrddeling('Holsten-Gottorp, 1851-1874')).toBe('Holsten-Gottorp, 1851-1874');
  });

  it('returnerer samme streng, når der ingen blød bindestreg er', () => {
    const s = 'Hr. Claus, var 1320 Foged';
    expect(rensOrddeling(s)).toBe(s);
  });
});

describe('parseNarrativ bruger rensOrddeling (#600)', () => {
  it('samler ord i tekst og i link-etiketter', () => {
    const seg = parseNarrativ(`til grevskabet Christians${SHY} sæde og [[estate:12|Peder${SHY} strup]]`);
    expect(seg).toEqual([
      { kind: 'text', text: 'til grevskabet Christianssæde og ' },
      { kind: 'link', maalType: 'estate', maalId: 12, label: 'Pederstrup' },
    ]);
  });
});
