import { describe, it, expect } from 'vitest';
import { byggFamilier, compareParentOrder, normalizeKonfidens, type FamilieMedlem } from '../familier';

// Kun opdigtede id'er.
const m = (family_id: number, person_id: number, rolle: string | null, ordinal: number | null = 1, konfidens: string | null = null): FamilieMedlem =>
  ({ family_id, person_id, rolle, ordinal, konfidens });
const union = (fid: number, p1: string, p2: string | null = null) => ({ id: 'f' + fid, p1, p2, p2_name: null, year: null });
const kant = (child: string, parent: string, fid: number, konfidens: string | null = null) => ({ child, parent, union: 'f' + fid, konfidens });

describe('byggFamilier', () => {
  it('giver familierne i stigende id-orden, uanset rækkernes orden', () => {
    const { unions } = byggFamilier([m(100, 1, 'partner'), m(30, 2, 'partner'), m(4, 3, 'partner')], {});
    expect(unions).toEqual([union(4, '3'), union(30, '2'), union(100, '1')]);
  });

  it('sætter far før mor, også når mor står først og har lavere ordinal', () => {
    const r = byggFamilier(
      [m(7, 1, 'partner', 1), m(7, 2, 'partner', 2), m(7, 3, 'barn')],
      { '1': 'kvinde', '2': 'mand' },
    );
    expect(r.unions).toEqual([union(7, '2', '1')]);
    expect(r.parentChild).toEqual([kant('3', '2', 7), kant('3', '1', 7)]);
  });

  it('ordner to forældre af samme eller ukendt køn efter ordinal (null tæller som 0)', () => {
    expect(byggFamilier([m(1, 1, 'partner', 2), m(1, 2, 'partner', 1)], { '1': 'mand', '2': 'mand' }).unions).toEqual([union(1, '2', '1')]);
    expect(byggFamilier([m(1, 1, 'partner', 1), m(1, 2, 'partner', null)], {}).unions).toEqual([union(1, '2', '1')]);
  });

  it('ordner børn efter ordinal', () => {
    const r = byggFamilier([m(1, 1, 'partner'), m(1, 2, 'barn', 2), m(1, 3, 'barn', 1), m(1, 4, 'barn', 0)], {});
    expect(r.parentChild.map((k) => k.child)).toEqual(['4', '3', '2']);
  });

  it('læser roller uden hensyn til store bogstaver og tager kun blodslægt med', () => {
    const r = byggFamilier(
      [m(1, 1, 'Partner'), m(1, 2, 'BARN'), m(1, 3, 'adopteret_barn'), m(1, 4, 'plejebarn'), m(1, 5, 'stedbarn'), m(1, 6, null)],
      {},
    );
    expect(r.unions).toEqual([union(1, '1')]);
    expect(r.parentChild).toEqual([kant('2', '1', 1)]);
  });

  it('giver hverken familie eller kant for et barn uden forældre', () => {
    expect(byggFamilier([m(1, 2, 'barn')], {})).toEqual({ unions: [], parentChild: [] });
  });

  it('tager konfidens fra barnets række og gør en ukendt værdi til null', () => {
    const r = byggFamilier(
      [m(1, 1, 'partner', 1, 'omstridt'), m(1, 2, 'barn', 1, 'formodet'), m(1, 3, 'barn', 2, 'måske')],
      {},
    );
    expect(r.parentChild).toEqual([kant('2', '1', 1, 'formodet'), kant('3', '1', 1)]);
  });
});

describe('hjælperne', () => {
  it('compareParentOrder rangerer mand, kvinde, ukendt', () => {
    const p = (person_id: number) => ({ person_id, ordinal: 1 });
    expect([p(3), p(2), p(1)].sort((a, b) => compareParentOrder(a, b, { '1': 'mand', '2': 'kvinde' })).map((x) => x.person_id)).toEqual([1, 2, 3]);
  });

  it('normalizeKonfidens kender kun de fire værdier', () => {
    expect(['omstridt', 'formodet', 'sandsynlig', 'sikker', 'Sikker', '', null, undefined].map(normalizeKonfidens))
      .toEqual(['omstridt', 'formodet', 'sandsynlig', 'sikker', null, null, null, null]);
  });
});
