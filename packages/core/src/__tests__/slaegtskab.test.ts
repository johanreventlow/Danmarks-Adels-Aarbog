// Batch 7 (mobil-paritet): slægtskabslinjen over navnet bor nu i core. Web's egen test
// (web/src/data/__tests__/slaegtskab.test.ts) dækker reglerne gennem re-eksporten; her prøves den delte sti.
import { describe, expect, it } from 'vitest';
import { buildModel, type AppPerson, type Db } from '../index';
import { slaegtskabsKontekst } from '../slaegtskab';

const P = (id: string, koen: AppPerson['koen'] = null): AppPerson =>
  ({ id, name: id, born: null, died: null, years: '', title: '', bio: '', privat: false, koen });
const db: Db = {
  persons: [P('F', 'mand'), P('B', 'mand'), P('X', 'kvinde')],
  unions: [{ id: 'f1', p1: 'B', p2: 'X', p2_name: null, year: null }],
  parentChild: [{ child: 'B', parent: 'F', union: 'f0' }],
};
const m = buildModel(db);

describe('slaegtskabsKontekst (core)', () => {
  it('skjult uden mig; dig; blod; gift med en blodslægtning; ingen', () => {
    expect(slaegtskabsKontekst(m, null, 'F')).toEqual({ art: 'skjult' });
    expect(slaegtskabsKontekst(m, 'B', 'B')).toEqual({ art: 'dig' });
    expect(slaegtskabsKontekst(m, 'B', 'X')).toEqual({ art: 'min-aegtefaelle' });
    expect(slaegtskabsKontekst(m, 'B', 'F')).toMatchObject({ art: 'blod', ord: 'din far', sikkerhed: 'sikker', veje: 1 });
    expect(slaegtskabsKontekst(m, 'F', 'X')).toMatchObject({ art: 'gift', aegtefaelleId: 'B', ord: 'din søn' });
  });
});

describe('linjeNavnFor (core)', () => {
  // C er født i den mecklenborgske linje og stamfader til den grevelige; D er kun medlem.
  const lm = buildModel({ persons: [P('C', 'mand'), P('D', 'mand'), P('T', 'mand')], unions: [], parentChild: [] });
  lm.lineage = {
    byPerson: { C: ['mek', 'grev'], D: ['mek'], T: ['legacy-source:9'] },
    list: [
      { linje: 'grev', count: 2, headId: 'C', navn: 'Den grevelige linje af 1673' },
      { linje: 'mek', count: 2, headId: 'X', navn: 'Den mecklenborgske linje' },
      { linje: 'legacy-source:9', count: 1, headId: 'T', navn: 'Teknisk' },
    ],
    navn: { grev: 'Den grevelige linje af 1673', mek: 'Den mecklenborgske linje', 'legacy-source:9': 'Teknisk' },
  };
  it('stamfaderen vises ved den linje, han grundlagde; andre ved deres første linje', async () => {
    const { linjeNavnFor } = await import('../slaegtskab');
    expect(linjeNavnFor(lm, 'C')).toBe('Den grevelige linje af 1673');
    expect(linjeNavnFor(lm, 'D')).toBe('Den mecklenborgske linje');
  });
  it('en teknisk nøgle vises aldrig, heller ikke for dens stamfader', async () => {
    const { linjeNavnFor } = await import('../slaegtskab');
    expect(linjeNavnFor(lm, 'T')).toBeNull();
  });
});

describe('trinLed: forbindelsen mellem to trin i ord (#444 §2)', () => {
  // Fælles ane G (mand) med sønnen F og datteren T; F har datteren A, T har barnet B (ukendt køn), B har sønnen C.
  const tm = buildModel({
    persons: [P('G', 'mand'), P('F', 'mand'), P('T', 'kvinde'), P('A', 'kvinde'), P('B'), P('C', 'mand')],
    unions: [],
    parentChild: [
      { child: 'F', parent: 'G', union: 'u1' }, { child: 'T', parent: 'G', union: 'u1' },
      { child: 'A', parent: 'F', union: 'u2' }, { child: 'B', parent: 'T', union: 'u3' }, { child: 'C', parent: 'B', union: 'u4' },
    ],
  });
  it('op mod den fælles ane: far/mor til forrige; ned: søn/datter af forrige; ukendt køn: forælder/barn', async () => {
    const { computeRelationship } = await import('../relationship');
    const { vejTrin } = await import('../slaegtskab');
    const t = vejTrin(computeRelationship(tm, 'A', 'C').lines[0]);
    expect(t.map((x) => x.id)).toEqual(['A', 'F', 'G', 'T', 'B', 'C']);
    expect(t.map((x) => x.led)).toEqual([null, 'far til A', 'far til F', 'datter af G', 'barn af T', 'søn af B']);
    const op = vejTrin(computeRelationship(tm, 'C', 'G').lines[0]);
    expect(op.map((x) => x.led)).toEqual([null, 'forælder til C', 'mor til B', 'far til T']);
  });
});
