import { describe, expect, it } from 'vitest';
import { erRelativOrdlyd, kerneord, mistaenkeligeNavn, stedformNorm } from '../stedNavneTjek';

describe('mistaenkeligeNavn', () => {
  it.each([
    ['Adelgade s.st.', 'relativ henvisning'],
    ['Kirkegade smst.', 'relativ henvisning'],
    ['Testgade, samme sted', 'relativ henvisning'],
    ['ved Testby', 'præposition forrest'],
    ['paa Testgård', 'præposition forrest'],
    ['på Testgård', 'præposition forrest'],
    ['fra Testby', 'præposition forrest'],
    ['nær Testby', 'præposition forrest'],
    ['under Testby', 'præposition forrest'],
    ['bisat fra Testby kirke', 'præposition forrest'],
    ['dbt. i Testby', 'præposition forrest'],
    ['i Testby', 'præposition forrest'],
    ['Testby, 86 Aar', 'tal'],
    ['Testby (Testby Sogns kirkebog)', 'parentes eller semikolon'],
    ['Testby; Testgård', 'parentes eller semikolon'],
    ['testby', 'lille forbogstav'],
    ['Testbyvejens Gamle Landsbyskole og Præstegård', 'langt navn'],
    ['Testby K.', 'forkortelse'],
    ['i Kbhvn.', 'forkortelse'],
    ['S. Testby', 'forkortelse'],
  ])('%s → %s', (navn, aarsag) => {
    expect(mistaenkeligeNavn(navn)).toContain(aarsag);
  });

  it('giver flere årsager på ét navn, i fast rækkefølge', () => {
    expect(mistaenkeligeNavn('i Kbhvn.')).toEqual(['præposition forrest', 'lille forbogstav', 'forkortelse']);
    expect(mistaenkeligeNavn('Kiel, 86 Aar')).toEqual(['tal']);
  });

  it.each([
    'København',
    'Testby',
    'Sankt Nicolai Kirke, Kiel',
    'St. Testby',
    'Skt. Testgade',
    'Iversby',
    'Ålborg',
    'Under-Testby',
    'Testby, Testsogn',
    'Ved Testbystranden',
    'Under Testuret',
    'Kgs. Testby',
    'Nr. Testby',
    'Sdr. Testby',
    'Gl. Testgård',
    'Sct. Testgade',
  ])('lader det rene navn %s være i fred', (navn) => {
    expect(mistaenkeligeNavn(navn)).toEqual([]);
  });

  it('flagger ikke et komma, og et navn på præcis 35 tegn er ikke langt', () => {
    expect(mistaenkeligeNavn('Testby, Testsogn')).not.toContain('parentes eller semikolon');
    expect(mistaenkeligeNavn('T'.repeat(35))).toEqual([]);
    expect(mistaenkeligeNavn('T'.repeat(36))).toEqual(['langt navn']);
  });
});

describe('kerneord', () => {
  it.each([
    ['ved Testby', 'Testby'],
    ['Ved Testby', 'Testby'],
    ['paa Testgård', 'Testgård'],
    ['på Testgård', 'Testgård'],
    ['bisat fra Testby kirke', 'Testby kirke'],
    ['dbt. i Testby', 'Testby'],
    ['Kirkegade s.st.', 'Kirkegade'],
    ['Kirkegade smst.', 'Kirkegade'],
    ['Testby (Testby Sogns kirkebog)', 'Testby'],
    ['Testby, 86 Aar', 'Testby'],
    ['Testby; Testgård', 'Testby'],
    ['Iversby', 'Iversby'],
  ])('%s → %s', (navn, forventet) => {
    expect(kerneord(navn)).toBe(forventet);
  });

  it('giver null under tre tegn', () => {
    expect(kerneord('i By')).toBeNull();
    expect(kerneord('Ål')).toBeNull();
    expect(kerneord('')).toBeNull();
  });
});

describe('erRelativOrdlyd', () => {
  it.each([
    ['Testrup Kirke s.st.', true], ['smst.', true], ['(s. m.)', true], ['s.å.', true],
    ['Sankt Testrup', false], [null, false], ['Testrup Kirke\u00a0s.st.', false],
    ['Y Kirke s.st.', true], ['Kirke (smst.)', true], ['smst. (Altenhof)', true], ['Y, s. st.', true],
    ['s.m.', true], ['Kirke s. å.', true], ['KIRKE S.ST.', true], ['Kirke; smst.', true],
    ['Sankt Stefans Kirke', false], ['Smstrup', false], ['Kirkes.st.ed', false], ['', false],
  ])('genkender %s som relativ ordlyd: %s', (tekst, forventet) => {
    expect(erRelativOrdlyd(tekst)).toBe(forventet);
  });
});

describe('stedformNorm', () => {
  it.each([
    ['Test-\nby  Kirke', 'testby kirke'],
    ['  Kor\u00adet\ti\r\nTestby ', 'koret i testby'],
    ['Test-\r\nby', 'testby'],
    ['Testby\u00a0Kirke', 'testby\u00a0kirke'],
    [' \u00a0Testby\u00a0\t', '\u00a0testby\u00a0'],
  ])('normaliserer %s til %s', (tekst, forventet) => {
    expect(stedformNorm(tekst)).toBe(forventet);
  });
});
