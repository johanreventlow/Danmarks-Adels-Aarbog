import { describe, expect, it } from 'vitest';
import {
  KLYNGE_MAX_ZOOM, KLYNGE_RADIUS_PX, SKYGGE_ID, SKYGGE_MIN_ZOOM, SKYGGE_PX_Z13, SKYGGE_PX_Z17, skyggeLag,
} from '../skygge';

describe('skyggeLag', () => {
  const lag = skyggeLag('#7a1f2b');

  it('har id, kilde og type', () => {
    expect(SKYGGE_ID).toBe('kort-skygger');
    expect(lag.id).toBe('kort-skygger');
    expect(lag.source).toBe('kort-skygger');
    expect(lag.type).toBe('circle');
  });

  it('klynger og slør efter projektejerens afprøvning (PE 18.–19/12)', () => {
    expect(KLYNGE_MAX_ZOOM).toBe(11);
    expect(KLYNGE_RADIUS_PX).toBe(30);
    expect(SKYGGE_MIN_ZOOM).toBe(10);
    expect(lag.minzoom).toBe(SKYGGE_MIN_ZOOM);
    expect(lag).not.toHaveProperty('maxzoom');
  });

  it('vokser jævnt fra zoom 13 til 17 og er svagt og blødt', () => {
    expect(SKYGGE_PX_Z13).toBe(80);
    expect(SKYGGE_PX_Z17).toBe(120);
    expect(lag.paint?.['circle-color']).toBe('#7a1f2b');
    expect(lag.paint?.['circle-radius']).toEqual(['interpolate', ['linear'], ['zoom'], 13, 80, 17, 120]);
    expect(lag.paint?.['circle-blur']).toBe(0.8);
    expect(lag.paint?.['circle-opacity']).toBe(0.25);
    expect(lag.paint).not.toHaveProperty('circle-stroke-width');
  });

  it('er ren JSON', () => {
    expect(JSON.parse(JSON.stringify(lag))).toEqual(lag);
  });
});
