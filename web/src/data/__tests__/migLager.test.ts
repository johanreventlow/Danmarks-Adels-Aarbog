// @vitest-environment jsdom
// Review 37 W11: »Det er mig«-markeringen ligger i localStorage, som kan kaste (privat vindue,
// blokerede site-data, fuld kvote). Læsning og skrivning må aldrig vælte siden.
import { afterEach, describe, expect, it, vi } from 'vitest';
import { gemMig, laesMigId, laesMigRolle, MIG_KEY, MIG_ROLLE_KEY } from '../migLager';

afterEach(() => {
  vi.restoreAllMocks();
  window.localStorage.clear();
});

describe('migLager (W11)', () => {
  it('læser og skriver den gemte markering', () => {
    gemMig('42', 'mig');
    expect(window.localStorage.getItem(MIG_KEY)).toBe('42');
    expect(laesMigId()).toBe('42');
    gemMig(null, 'mig');
    expect(window.localStorage.getItem(MIG_KEY)).toBeNull();
    expect(laesMigId()).toBeNull();
  });

  it('en forfar huskes som forfar og glemmes med markeringen', () => {
    gemMig('42', 'forfar');
    expect([laesMigId(), laesMigRolle()]).toEqual(['42', 'forfar']);
    gemMig('43', 'mig');
    expect(laesMigRolle()).toBe('mig');
    gemMig('42', 'forfar');
    gemMig(null, 'mig');
    expect(window.localStorage.getItem(MIG_ROLLE_KEY)).toBeNull();
  });

  it('en kastende getItem giver ingen markering i stedet for en fejl', () => {
    vi.spyOn(Storage.prototype, 'getItem').mockImplementation(() => { throw new Error('SecurityError'); });
    expect(laesMigId()).toBeNull();
    expect(laesMigRolle()).toBe('mig');
  });

  it('en kastende setItem/removeItem sluges (markeringen huskes blot ikke)', () => {
    vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => { throw new Error('QuotaExceededError'); });
    vi.spyOn(Storage.prototype, 'removeItem').mockImplementation(() => { throw new Error('SecurityError'); });
    expect(() => gemMig('42', 'mig')).not.toThrow();
    expect(() => gemMig(null, 'mig')).not.toThrow();
  });
});
