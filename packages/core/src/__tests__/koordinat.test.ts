import { describe, expect, it } from 'vitest';
import { formatKoordinat, muligvisByttet, parseKoordinat } from '../koordinat';

describe('parseKoordinat', () => {
  it('forstår punktum, komma-decimal, semikolon og blanktegn', () => {
    expect(parseKoordinat('54.265224, 10.391033')).toEqual({ lat: 54.265224, lon: 10.391033 });
    expect(parseKoordinat('54,265224 10,391033')).toEqual({ lat: 54.265224, lon: 10.391033 });
    expect(parseKoordinat('54,2, 10,3')).toEqual({ lat: 54.2, lon: 10.3 });
    expect(parseKoordinat('54.2;10.3')).toEqual({ lat: 54.2, lon: 10.3 });
    expect(parseKoordinat('  -0.5   0 ')).toEqual({ lat: -0.5, lon: 0 });
  });
  it('afviser tvetydigt, uden for interval og ikke-tal', () => {
    expect('fejl' in parseKoordinat('54,2,10,3')).toBe(true);
    expect('fejl' in parseKoordinat('91, 10')).toBe(true);
    expect('fejl' in parseKoordinat('50, 181')).toBe(true);
    expect('fejl' in parseKoordinat('abc')).toBe(true);
    expect('fejl' in parseKoordinat('')).toBe(true);
    expect('fejl' in parseKoordinat('54.2')).toBe(true);
  });
});

describe('formatKoordinat', () => {
  it('seks decimaler og punktum', () => {
    expect(formatKoordinat(55.123456789, 10.876543)).toBe('55.123457, 10.876543');
    expect(formatKoordinat(0, -0.5)).toBe('0.000000, -0.500000');
  });
});

describe('muligvisByttet', () => {
  it('flager koordinater uden for Danmark/Nordeuropa', () => {
    expect(muligvisByttet(10.3, 55.1)).toBe(true);
    expect(muligvisByttet(55.1, 10.3)).toBe(false);
  });
});
