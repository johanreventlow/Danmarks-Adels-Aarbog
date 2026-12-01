import { describe, expect, it } from 'vitest';
import { protomapsKilde } from '../kilde';

describe('protomapsKilde', () => {
  it('giver null ved manglende eller blank nøgle', () => {
    for (const n of [undefined, null, '', '  ']) expect(protomapsKilde(n)).toBeNull();
  });
  it('koder nøglen i URL-en', () => {
    const k = protomapsKilde('a b');
    expect(k?.type).toBe('vector');
    expect(k?.url).toBe('https://api.protomaps.com/tiles/v4.json?key=a%20b');
    expect(k?.url?.endsWith('key=a%20b')).toBe(true);
  });
  it('trimmer nøglen', () => expect(protomapsKilde('  k ')?.url).toMatch(/key=k$/));
  it('krediterer Protomaps og OpenStreetMap', () => {
    const a = protomapsKilde('k')?.attribution ?? '';
    expect(a).toContain('OpenStreetMap');
    expect(a).toContain('Protomaps');
  });
});
