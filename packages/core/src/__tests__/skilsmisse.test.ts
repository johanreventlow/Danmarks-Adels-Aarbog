import { describe, expect, it } from 'vitest';
import { buildModel } from '../buildModel';
import { byggSkilsmisser, fmtSkilt, parSkilsmisse, skilsmisseNoterPrAegtefaelle } from '../skilsmisse';
import type { AppPerson } from '../types';

const persons: AppPerson[] = ['a', 'b', 'c'].map((id) => ({
  id, name: id, born: null, died: null, years: '', title: '', bio: '', privat: false,
}));
const basis = buildModel({ persons, unions: [
  { id: 'f350', p1: 'a', p2: 'b', p2_name: null, year: null },
  { id: 'f351', p1: 'b', p2: 'a', p2_name: null, year: null },
  { id: 'f360', p1: 'a', p2: 'c', p2_name: null, year: null },
], parentChild: [] });

describe('skilsmisse', () => {
  it('byggSkilsmisser nøgler på familie-id og bærer datoerne', () => {
    expect(byggSkilsmisser([{ id: 9, subjekt_id: 350 }], [{ target_id: 9, valgt_assertion_id: 4 }],
      [{ id: 4, date_min: '1901-10-12', date_max: '1901-10-12' }])).toEqual({ '350': { dateMin: '1901-10-12', dateMax: '1901-10-12' } });
  });
  it('byggSkilsmisser: ukendt fact ignoreres; manglende/skjult påstand giver skilt uden dato (fail-closed)', () => {
    expect(byggSkilsmisser([{ id: 9, subjekt_id: 350 }],
      [{ target_id: 8, valgt_assertion_id: 4 }, { target_id: 9, valgt_assertion_id: 5 }, { target_id: 9, valgt_assertion_id: null }],
      [{ id: 4, date_min: '1900-01-01', date_max: '1900-01-01' }])).toEqual({ '350': { dateMin: null, dateMax: null } });
  });
  it('byggSkilsmisser: fakta uden konklusion og fakta med omstridt konklusion er skilt, men uden dato', () => {
    expect(byggSkilsmisser([{ id: 9, subjekt_id: 350 }, { id: 10, subjekt_id: 360 }],
      [{ target_id: 10, valgt_assertion_id: 4, status: 'omstridt' }],
      [{ id: 4, date_min: '1901-10-12', date_max: '1901-10-12' }])).toEqual({
      '350': { dateMin: null, dateMax: null }, '360': { dateMin: null, dateMax: null } });
  });
  it('byggSkilsmisser: datoen fra den afklarede påstand overskrives ikke af et udateret fakta i samme familie', () => {
    const facts = [{ id: 9, subjekt_id: 350 }, { id: 10, subjekt_id: 350 }];
    const assertions = [{ id: 4, date_min: '1901-10-12', date_max: '1901-10-12' }, { id: 5, date_min: null, date_max: null }];
    const ventet = { '350': { dateMin: '1901-10-12', dateMax: '1901-10-12' } };
    expect(byggSkilsmisser(facts, [{ target_id: 9, valgt_assertion_id: 4, status: 'afklaret' }, { target_id: 10, valgt_assertion_id: 5, status: 'afklaret' }], assertions)).toEqual(ventet);
    expect(byggSkilsmisser(facts, [{ target_id: 10, valgt_assertion_id: 5, status: 'afklaret' }, { target_id: 9, valgt_assertion_id: 4, status: 'afklaret' }], assertions)).toEqual(ventet);
  });
  it('fmtSkilt: dag, år og ord', () => {
    const s = { dateMin: '1901-10-12', dateMax: '1901-10-12' };
    expect(fmtSkilt(s, 'dag')).toBe('skilt 12. okt. 1901');
    expect(fmtSkilt(s, 'aar')).toBe('skilt 1901');
    expect(fmtSkilt(s, 'ord')).toBe('skilt');
    expect(fmtSkilt({ dateMin: '1901-01-01', dateMax: '1901-12-31' }, 'dag')).toBe('skilt 1901');
    expect(fmtSkilt({ dateMin: '1900-01-01', dateMax: '1901-12-31' }, 'aar')).toBe('skilt');
    expect(fmtSkilt({ dateMin: 'xx', dateMax: 'xx' }, 'dag')).toBe('skilt');
    expect(fmtSkilt({ dateMin: null, dateMax: null }, 'dag')).toBe('skilt');
  });
  it('parSkilsmisse: skilt hvis bare én af parrets familier har skilsmissen (samme_som-kopi)', () => {
    const model = { ...basis, skilsmisser: { '350': { dateMin: null, dateMax: null } } };
    expect(parSkilsmisse(model, 'a', 'b')).toEqual({ dateMin: null, dateMax: null });
    expect(parSkilsmisse(model, 'b', 'a')).toEqual({ dateMin: null, dateMax: null });
  });
  it('parSkilsmisse: foldet alias-partner i unionen findes via kanoniske id er', () => {
    const model = {
      ...basis, canonicalIdById: { a1939: 'a' },
      indexes: { ...basis.indexes, unionById: { ...basis.indexes.unionById,
        f351: { id: 'f351', p1: 'b', p2: 'a1939', p2_name: null, year: null } } },
      skilsmisser: { '351': { dateMin: '2001-05-01', dateMax: '2001-05-01' } },
    };
    expect(parSkilsmisse(model, 'a', 'b')).toEqual({ dateMin: '2001-05-01', dateMax: '2001-05-01' });
    expect(parSkilsmisse(model, 'a1939', 'b')).toEqual({ dateMin: '2001-05-01', dateMax: '2001-05-01' });
  });
  it('parSkilsmisse: gennemløber kun familierne én gang pr. model (#860 R39-17)', () => {
    let gennemloeb = 0;
    const unionById = new Proxy(basis.indexes.unionById, { ownKeys: (t) => { gennemloeb++; return Reflect.ownKeys(t); } });
    const model = { ...basis, indexes: { ...basis.indexes, unionById }, skilsmisser: { '360': { dateMin: null, dateMax: null } } };
    expect([parSkilsmisse(model, 'a', 'b'), parSkilsmisse(model, 'c', 'a'), parSkilsmisse(model, 'b', 'c')])
      .toEqual([null, { dateMin: null, dateMax: null }, null]);
    expect(gennemloeb).toBe(1);
  });
  it('parSkilsmisse: null når ingen familie er skilt; undefined når skilsmisser er null eller mangler', () => {
    expect(parSkilsmisse({ ...basis, skilsmisser: { '350': { dateMin: null, dateMax: null } } }, 'a', 'c')).toBeNull();
    expect(parSkilsmisse({ ...basis, skilsmisser: {} }, 'a', 'b')).toBeNull();
    expect(parSkilsmisse({ ...basis, skilsmisser: null }, 'a', 'b')).toBeUndefined();
    expect(parSkilsmisse(basis, 'a', 'b')).toBeUndefined();
  });
});

describe('skilsmisseNoterPrAegtefaelle', () => {
  const dag = (d: string) => ({ dateMin: d, dateMax: d });
  const udgaver = [{ sourceId: 'S1', label: 'DAA 1939', aar: 1939 }, { sourceId: 'S2', label: 'DAA 2018-20', aar: 2018 }];
  const aegteskaber = [{ spouseId: 'b', familyId: '350' }, { spouseId: 'b', familyId: '351' }, { spouseId: 'c', familyId: '360' }];
  const kilder = { '350': { vielse: [], skilsmisse: ['S2'] }, '351': { vielse: [], skilsmisse: ['S1'] } };
  const model = { ...basis, skilsmisser: { '350': dag('1901-10-12'), '351': { dateMin: '1896-01-01', dateMax: '1896-12-31' } } };
  it('uenig dato i den anden udgave bliver en note', () => {
    expect(skilsmisseNoterPrAegtefaelle(model, 'a', aegteskaber, udgaver, kilder)).toEqual({ b: ['DAA 1939 skriver: skilt 1896'] });
  });
  it('forenelig eller ukendt dato, ukendt udgave og ikke-hentede skilsmisser giver ingen note', () => {
    const med = (s: typeof model.skilsmisser['350']) => ({ ...model, skilsmisser: { ...model.skilsmisser, '351': s } });
    expect(skilsmisseNoterPrAegtefaelle(med({ dateMin: '1901-01-01', dateMax: '1901-12-31' }), 'a', aegteskaber, udgaver, kilder)).toEqual({});
    expect(skilsmisseNoterPrAegtefaelle(model, 'a', aegteskaber, udgaver, {})).toEqual({});
    expect(skilsmisseNoterPrAegtefaelle({ ...model, skilsmisser: null }, 'a', aegteskaber, udgaver, kilder)).toEqual({});
  });
});
