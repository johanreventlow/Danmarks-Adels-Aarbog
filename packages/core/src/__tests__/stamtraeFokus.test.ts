// Stamtræets fokus (spec 2026-11-29-stamtrae-fokus): startkæden, »Senest set« og slægtens stamfader. Opdigtede personer.
import { describe, expect, it } from 'vitest';
import { buildModel, type AppPerson, type Db } from '../index';
import type { Model } from '../types';
import { linjernesStamfaedre, linjernesYngste, noterSenestSet, parseSenestSet, slaegtensStamfader, synligeSenestSet, vaelgStartFokus, visCentrer } from '../stamtraeFokus';

describe('visCentrer (#532: samme regel på web og mobil)', () => {
  it('kun på kortet i fokus, og kun når det ikke allerede er midten', () => {
    expect(visCentrer('a', 'a', 'm')).toBe(true);
    expect(visCentrer('a', 'a', 'a')).toBe(false); // fokus er midten: intet at centrere
    expect(visCentrer('b', 'a', 'm')).toBe(false); // valgt kort på stien, men ikke i fokus
    expect(visCentrer('a', null, 'm')).toBe(false);
  });
});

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

describe('linjernes stamfædre (projektejeren 29/11: slægten har ingen fælles stamfar i data)', () => {
  const medLinjer = (): Model => ({
    ...model(['9', '1', '2', '3'], [['3', '2']]),
    lineage: {
      byPerson: {}, navn: { 'slaegt:1:lineage:1:scheme:canonical': 'Første linje', 'slaegt:1:lineage:2:scheme:canonical': 'Anden linje' },
      list: [
        { linje: 'legacy-source:3:II', count: 1, headId: '9', navn: null },
        { linje: 'slaegt:1:lineage:1:scheme:canonical', count: 1, headId: '2', navn: 'Første linje' },
        { linje: 'slaegt:1:lineage:2:scheme:canonical', count: 1, headId: '1', navn: null },
        { linje: 'slaegt:1:lineage:3:scheme:canonical', count: 1, headId: 'ukendt', navn: 'Uden person' },
      ],
    },
  } as Model);
  it('én pr. synlig linje i listens orden, med navn; tekniske linjer og ukendte personer udelades', () =>
    expect(linjernesStamfaedre(medLinjer())).toEqual([
      { id: '2', linje: 'Første linje', noegle: 'slaegt:1:lineage:1:scheme:canonical' },
      { id: '1', linje: 'Anden linje', noegle: 'slaegt:1:lineage:2:scheme:canonical' },
    ]));
  it('slægtens startperson er den første linjes stamfader, ikke en tilfældig person uden forældre', () =>
    expect(slaegtensStamfader(medLinjer())).toBe('2'));
  it('uden linjer: første person uden forældre', () => expect(slaegtensStamfader(model(['2', '1'], [['2', '1']]))).toBe('1'));
});

describe('linjernes yngste', () => {
  const P2 = (id: string, born: number | null) => ({ id, name: `Person ${id}`, born, died: null, years: '', title: '', bio: '', privat: false, koen: null });
  const L1 = 'slaegt:1:lineage:1:scheme:canonical', L2 = 'slaegt:1:lineage:2:scheme:canonical';
  const m = (): Model => ({
    ...buildModel({ persons: [P2('1', 1500), P2('2', 1900), P2('3', 1950), P2('4', null), P2('5', 1700), P2('a6', 1980)], unions: [], parentChild: [] }),
    canonicalIdById: { a6: '6' },
    lineage: {
      // per-udgave-nøgler peger på den kanoniske linje (som i data)
      byPerson: { '1': [L1], '2': [L1], '3': [L1], '4': [L1], '5': [L2], a6: [L2] },
      navn: {}, kanonisk: {},
      list: [{ linje: L1, count: 4, headId: '1', navn: 'Første' }, { linje: L2, count: 2, headId: '5', navn: 'Anden' }],
    },
  } as unknown as Model);
  it('senest fødte pr. linje blandt personer i modellen; uden fødselsår springes over', () =>
    expect(linjernesYngste(m())).toEqual({ [L1]: '3', [L2]: '5' }));
});
