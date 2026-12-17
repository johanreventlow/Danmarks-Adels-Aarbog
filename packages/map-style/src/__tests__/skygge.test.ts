import { describe, expect, it } from 'vitest';
import { KLYNGE_MAX_ZOOM, KLYNGE_RADIUS_PX, SKYGGE_ID, SKYGGE_MIN_ZOOM, SKYGGE_PX, skyggeLag } from '../skygge';

describe('skyggeLag', () => {
  const lag = skyggeLag('#7a1f2b');

  it('har id, kilde og type', () => {
    expect(SKYGGE_ID).toBe('kort-skygger');
    expect(lag.id).toBe('kort-skygger');
    expect(lag.source).toBe('kort-skygger');
    expect(lag.type).toBe('circle');
  });

  it('vises først, hvor klyngerne er opløst (PE 17/12)', () => {
    expect(KLYNGE_MAX_ZOOM).toBe(12);
    expect(KLYNGE_RADIUS_PX).toBe(30);
    expect(SKYGGE_MIN_ZOOM).toBe(13);
    expect(lag.minzoom).toBe(KLYNGE_MAX_ZOOM + 1);
    expect(lag).not.toHaveProperty('maxzoom');
  });

  it('har fast størrelse og tydelighed på skærmen', () => {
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
