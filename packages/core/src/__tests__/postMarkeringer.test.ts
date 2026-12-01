import { describe, test, expect } from 'vitest';
import { byggPostMarkeringer, postSted, postFrase, type Koordinat } from '../postMarkeringer';

describe('byggPostMarkeringer', () => {
  test('beholder kun henviser_til og fejlpost_af, id som strenge uden præcisionstab', () => {
    expect(
      byggPostMarkeringer([
        { subjekt_id: 1, objekt_id: 2, rolle: 'henviser_til' },
        { subjekt_id: 3, objekt_id: 4, rolle: 'samme_som' },
        { subjekt_id: '9007199254740993', objekt_id: 5, rolle: 'fejlpost_af' },
        { subjekt_id: 6, objekt_id: 7, rolle: null },
      ]),
    ).toEqual([
      { fra: '1', til: '2', rolle: 'henviser_til' },
      { fra: '9007199254740993', til: '5', rolle: 'fejlpost_af' },
    ]);
  });

  test('fjerner dubletter', () => {
    const r = { subjekt_id: 1, objekt_id: 2, rolle: 'henviser_til' };
    expect(byggPostMarkeringer([r, { ...r, subjekt_id: '1' }])).toHaveLength(1);
  });
});

describe('postSted / postFrase', () => {
  const k = (side: string | null, nr: string | null): Koordinat => ({ sourceId: '1', nr, side, provenance: null });
  test('side går forud for nr', () => {
    expect(postSted(k('15', 'IV-1'))).toBe('s. 15');
    expect(postFrase(k('15', 'IV-1'))).toBe('på s. 15');
  });
  test('nr når side mangler', () => {
    expect(postSted(k(null, 'III-104'))).toBe('III-104');
    expect(postFrase(k(null, 'III-104'))).toBe('som III-104');
  });
  test('null når begge mangler', () => {
    expect(postSted(k(null, null))).toBeNull();
    expect(postFrase(k(null, null))).toBeNull();
  });
});
