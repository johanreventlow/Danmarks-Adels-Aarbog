import { describe, expect, it } from 'vitest';
import { SKYGGE_ID, SKYGGE_PX, skyggeLag } from '../skygge';

describe('skyggeLag', () => {
  const lag = skyggeLag('#7a1f2b');

  it('har id, kilde, type og ingen zoomgrænser', () => {
    expect(SKYGGE_ID).toBe('kort-skygger');
    expect(lag.id).toBe('kort-skygger');
    expect(lag.source).toBe('kort-skygger');
    expect(lag.type).toBe('circle');
    expect(lag).not.toHaveProperty('minzoom');
    expect(lag).not.toHaveProperty('maxzoom');
  });

  it('har fast størrelse og tydelighed på skærmen ved alle zoomniveauer', () => {
    expect(SKYGGE_PX).toBe(30);
    expect(lag.paint?.['circle-color']).toBe('#7a1f2b');
    expect(lag.paint?.['circle-radius']).toBe(30);
    expect(lag.paint?.['circle-blur']).toBe(1);
    expect(lag.paint?.['circle-opacity']).toBe(0.35);
    expect(lag.paint).not.toHaveProperty('circle-stroke-width');
  });

  it('er ren JSON', () => {
    expect(JSON.parse(JSON.stringify(lag))).toEqual(lag);
  });
});
