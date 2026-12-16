import { describe, expect, it } from 'vitest';
import { SKYGGE_ID, skyggeLag } from '../skygge';

describe('skyggeLag', () => {
  const lag = skyggeLag('#7a1f2b');

  it('har id, kilde, type og minzoom', () => {
    expect(SKYGGE_ID).toBe('kort-skygger');
    expect(lag.id).toBe('kort-skygger');
    expect(lag.source).toBe('kort-skygger');
    expect(lag.type).toBe('circle');
    expect(lag.minzoom).toBe(8);
  });

  it('har paint-værdierne fra kontrakten', () => {
    expect(lag.paint?.['circle-color']).toBe('#7a1f2b');
    expect(lag.paint?.['circle-radius']).toEqual([
      'interpolate',
      ['exponential', 2],
      ['zoom'],
      0,
      0,
      22,
      ['get', 'r22'],
    ]);
    expect(lag.paint?.['circle-blur']).toBe(0.7);
    expect(lag.paint?.['circle-opacity']).toEqual(['interpolate', ['linear'], ['zoom'], 12, 0.12, 15, 0]);
    expect(lag.paint).not.toHaveProperty('circle-stroke-width');
  });

  it('er ren JSON', () => {
    expect(JSON.parse(JSON.stringify(lag))).toEqual(lag);
  });
});
