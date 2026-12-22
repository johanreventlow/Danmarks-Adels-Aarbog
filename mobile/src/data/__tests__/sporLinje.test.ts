// Mandslinje og kvindelinje: standardforælder, sideorden, »ned« og vejviseren. Opdigtede personer.
import { buildModel, type Db } from '@daa/core';
import { foraeldreSider, standardForaelder } from '../foraeldreSider';
import { anvendHandling, type NavTilstand } from '../navigation';
import { buildSnapPath, nedBarn, opstigning, sporHale } from '../selectors';
import { parseSporLinje } from '../sporLinje';
import type { AppPerson, Model } from '../types';
import { findVej, restFra } from '../vejviser';

type Koen = 'mand' | 'kvinde' | null;
const P = (id: string, born: number, koen: Koen): AppPerson =>
  ({ id, name: id, born, died: null, years: `* ${born}`, title: '', bio: '', privat: false, koen } as AppPerson);
type Fam = { id: string; foraeldre: string[]; boern: string[] };
const byg = (persons: AppPerson[], fams: Fam[]): Model => {
  const db: Db = {
    persons,
    unions: fams.map((f) => ({ id: f.id, p1: f.foraeldre[0] ?? null, p2: f.foraeldre[1] ?? null, p2_name: null, year: null })),
    parentChild: fams.flatMap((f) => f.boern.flatMap((child) => f.foraeldre.map((parent) => ({ child, parent, union: f.id })))),
  };
  return { ...buildModel(db), canonicalIdById: {}, parentsUnknownByPerson: {} } as Model;
};

// Olav → Karl; Gro → Else → Ida. Karl + Else → Ida. Ida → Per (→ Tor → Ulf) og Maja (→ Liv). Karls mor kan føjes til.
const slaegt = (karlsMor = false): Model => byg(
  [P('olav', 1580, 'mand'), P('gro', 1582, 'kvinde'), P('karl', 1610, 'mand'), P('else', 1612, 'kvinde'),
    P('ida', 1640, 'kvinde'), P('per', 1660, 'mand'), P('maja', 1665, 'kvinde'), P('tor', 1690, 'mand'),
    P('liv', 1695, 'kvinde'), P('ulf', 1720, 'mand'), ...(karlsMor ? [P('bodil', 1585, 'kvinde')] : [])],
  [
    { id: 'fO', foraeldre: karlsMor ? ['olav', 'bodil'] : ['olav'], boern: ['karl'] },
    { id: 'fG', foraeldre: ['gro'], boern: ['else'] },
    { id: 'fK', foraeldre: ['karl', 'else'], boern: ['ida'] },
    { id: 'fI', foraeldre: ['ida'], boern: ['per', 'maja'] },
    { id: 'fP', foraeldre: ['per'], boern: ['tor'] },
    { id: 'fM', foraeldre: ['maja'], boern: ['liv'] },
    { id: 'fT', foraeldre: ['tor'], boern: ['ulf'] },
  ],
);
const m = slaegt();
const fra = (model: Model, id: string, sporLinje: 'mand' | 'kvinde'): NavTilstand => {
  const s = buildSnapPath(model, id, null, sporLinje);
  return { snapPath: s.path, snapDepth: s.depth, foraeldreValg: {}, sporLinje };
};

test.each<[string | null, string]>([['kvinde', 'kvinde'], ['mand', 'mand'], [null, 'mand'], ['x', 'mand']])(
  'parseSporLinje(%s) = %s', (v, forventet) => {
    expect(parseSporLinje(v)).toBe(forventet);
  });

test('standardforælder og opstigning', () => {
  expect(standardForaelder(m, 'ida', 'mand')).toBe('karl');
  expect(standardForaelder(m, 'ida', 'kvinde')).toBe('else');
  expect(opstigning(m, 'ida', 'mand')).toEqual(['olav', 'karl', 'ida']);
  expect(opstigning(m, 'ida', 'kvinde')).toEqual(['gro', 'else', 'ida']); // stopper ved Gro
});

test('uden mor bruges parentId; uden forældre begynder sporet ved personen', () => {
  expect(standardForaelder(m, 'karl', 'kvinde')).toBe('olav');
  expect(standardForaelder(m, 'gro', 'kvinde')).toBeNull();
  expect(buildSnapPath(m, 'gro', null, 'kvinde').depth).toBe(0);
});

test('efter skift til far følger opstigningen over ham igen kvindelinjen', () => {
  expect(opstigning(slaegt(true), 'ida', 'kvinde', { ida: 'karl' })).toEqual(['bodil', 'karl', 'ida']);
  const mm = slaegt(true);
  const t = anvendHandling(mm, fra(mm, 'ida', 'kvinde'), { type: 'skift', barn: 'ida', foraelder: 'karl' })!;
  expect(t.snapPath.slice(0, 3)).toEqual(['bodil', 'karl', 'ida']);
  expect(t).toMatchObject({ snapDepth: 2, sporLinje: 'kvinde', foraeldreValg: { ida: 'karl' } });
});

test('sideordenen vender', () => {
  expect(foraeldreSider(m, 'ida', null, 'mand').map((s) => s.rolle)).toEqual(['far', 'mor']);
  expect(foraeldreSider(m, 'ida', null, 'kvinde').map((s) => s.rolle)).toEqual(['mor', 'far']);
});

test('to mødre: standardforælderen er første side', () => {
  const to = byg(
    [P('far', 1600, 'mand'), P('mor2', 1602, 'kvinde'), P('mor1', 1604, 'kvinde'), P('barn', 1630, 'mand')],
    [{ id: 'f1', foraeldre: ['far', 'mor2', 'mor1'], boern: ['barn'] }],
  );
  const sider = foraeldreSider(to, 'barn', null, 'kvinde');
  expect(sider.map((s) => s.rolle)).toEqual(['mor', 'mor', 'far']);
  expect(standardForaelder(to, 'barn', 'kvinde')).toBe(sider[0].id);
});

test.each(['mand', 'kvinde'] as const)('en forælder uden kendt køn står sidst i %slinjen', (sporLinje) => {
  const ukendt = byg(
    [P('a_ukendt', 1600, null), P('far', 1601, 'mand'), P('mor', 1602, 'kvinde'), P('barn', 1630, 'mand')],
    [{ id: 'f1', foraeldre: ['a_ukendt', 'far', 'mor'], boern: ['barn'] }],
  );
  expect(foraeldreSider(ukendt, 'barn', null, sporLinje).at(-1)!.id).toBe('a_ukendt');
});

test('kvindelinjens standardforælder er første side for alle børn med mor', () => {
  const medMor = m.persons.filter((p) => foraeldreSider(m, p.id, null, 'kvinde').some((s) => s.rolle === 'mor'));
  expect(medMor.map((p) => p.id).sort()).toEqual(['else', 'ida', 'liv', 'maja', 'per']);
  for (const b of medMor) expect(standardForaelder(m, b.id, 'kvinde')).toBe(foraeldreSider(m, b.id, null, 'kvinde')[0].id);
});

test('ned: datter med børn før søn med længere kæde', () => {
  expect(nedBarn(m, 'ida', 'mand')).toBe('per');
  expect(nedBarn(m, 'ida', 'kvinde')).toBe('maja');
});

test('halecachen blander ikke linjerne', () => {
  const tael = { n: 0, max: 1e6 };
  expect(sporHale(m, 'ida', 'mand', tael)[0]).toBe('per');
  expect(sporHale(m, 'ida', 'kvinde', tael)[0]).toBe('maja');
});

test('en restvej fra den anden linje afvises', () => {
  const t = fra(m, 'ida', 'mand');
  const vej = findVej(m, t, 'ulf')!;
  expect(restFra(vej, t)).not.toBeNull();
  expect(restFra(vej, { ...t, sporLinje: 'kvinde' })).toBeNull();
});

test.each(['mand', 'kvinde'] as const)('hver vej kan udføres i %slinjen', (sporLinje) => {
  for (const start of m.persons) for (const til of m.persons) {
    let t = fra(m, start.id, sporLinje);
    const vej = findVej(m, t, til.id);
    if (!vej) continue;
    for (const { handling } of vej.trin) t = anvendHandling(m, t, handling)!;
    expect(t.snapPath[t.snapDepth]).toBe(til.id);
    expect(t.sporLinje).toBe(sporLinje);
  }
});

// Så testen ovenfor ikke kan bestå uden veje.
test.each(['mand', 'kvinde'] as const)('der findes vej til anerne i %slinjen', (sporLinje) => {
  for (const start of ['ida', 'per', 'tor', 'ulf', 'maja', 'liv']) {
    for (const til of ['olav', 'karl', 'gro', 'else']) {
      expect([start, til, findVej(m, fra(m, start, sporLinje), til) !== null]).toEqual([start, til, true]);
    }
  }
});
