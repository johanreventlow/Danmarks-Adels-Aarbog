// Stamtræets fokus (spec 2026-11-29-stamtrae-fokus): startkæden, »Senest set« og slægtens stamfader. Opdigtede personer.
import { describe, expect, it } from 'vitest';
import { buildModel, type AppPerson, type Db } from '../index';
import type { Model } from '../types';
import { noterSenestSet, parseSenestSet, slaegtensStamfader, synligeSenestSet, vaelgStartFokus } from '../stamtraeFokus';

const P = (id: string, name: string): AppPerson =>
  ({ id, name, born: null, died: null, years: '', title: '', bio: '', privat: false, koen: null });
const model = (ids: string[], kanter: [string, string][] = [], canon: Record<string, string> = {}): Model => {
  const db: Db = {
    persons: ids.map((i) => P(i, `Person ${i}`)),
    unions: [...new Set(kanter.map(([, f]) => f))].map((f) => ({ id: `u${f}`, p1: f, p2: null, p2_name: null, year: null })),
    parentChild: kanter.map(([child, parent]) => ({ child, parent, union: `u${parent}` })),
  };
  return { ...buildModel(db), canonicalIdById: canon };
};

describe('vaelgStartFokus', () => {
  it('første kandidat, der findes', () => expect(vaelgStartFokus(['x', 'b', 'c'], (i) => i !== 'x')).toBe('b'));
  it('ingen findes → null', () => expect(vaelgStartFokus(['x', 'y'], () => false)).toBeNull());
  it('null og undefined springes over', () => expect(vaelgStartFokus([null, undefined, 'c'], () => true)).toBe('c'));
});

describe('noterSenestSet', () => {
  it('kendt id flyttes forrest', () => expect(noterSenestSet(['a', 'b', 'c', 'd', 'e'], 'c')).toEqual(['c', 'a', 'b', 'd', 'e']));
  it('nyt id forrest, listen afkortes til 5', () => expect(noterSenestSet(['a', 'b', 'c', 'd', 'e'], 'f')).toEqual(['f', 'a', 'b', 'c', 'd']));
});

describe('parseSenestSet', () => {
  it('ugyldig JSON → tom', () => expect(parseSenestSet('{')).toEqual([]));
  it('ikke en liste → tom', () => expect(parseSenestSet('"a"')).toEqual([]));
  it('ikke-strenge filtreres fra', () => expect(parseSenestSet('[1,"a"]')).toEqual(['a']));
  it('null → tom', () => expect(parseSenestSet(null)).toEqual([]));
  it('afkortes til 5', () => expect(parseSenestSet(JSON.stringify(['1', '2', '3', '4', '5', '6']))).toHaveLength(5));
});

describe('synligeSenestSet', () => {
  it('kanoniserer, fjerner dubletter og ukendte', () =>
    expect(synligeSenestSet(['alias', 'kanon', 'skjult'], model(['kanon', 'x'], [], { alias: 'kanon' }))).toEqual(['kanon']));
  it('modelskift: personen forsvinder', () =>
    expect(synligeSenestSet(['alias', 'kanon', 'skjult'], model(['x'], [], { alias: 'kanon' }))).toEqual([]));
});

describe('slaegtensStamfader', () => {
  it('første person uden forældre', () => expect(slaegtensStamfader(model(['2', '1', '3'], [['2', '1'], ['3', '2']]))).toBe('1'));
  it('tom model → null', () => expect(slaegtensStamfader(model([]))).toBeNull());
});
