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

describe('ingenForbindelseTekst: hvad siden siger, når to personer ingen fælles ane har (#444 §2)', () => {
  const NY = 'Ingen forbindelse registreret';
  const FALDBACK = 'Der er ikke registreret en fælles ane for Anna Testsen og Bent Prøvesen. Forbindelsen regnes kun gennem forældre og børn, som de er registreret; ægteskab tæller ikke.';
  const mk = (navn: Record<string, string>, byPerson: Record<string, string[]>, list: { linje: string; headId: string }[] = []) => {
    const m = buildModel({
      persons: [P('A', 'kvinde'), P('B', 'mand'), P('C', 'mand'), P('D', 'mand'), P('E', 'mand')].map((p, i) => ({ ...p, name: ['Anna Testsen', 'Bent Prøvesen', 'Carl Opdigtet', 'Dan Eksempel', 'Erik Fiktiv'][i] })),
      unions: [],
      parentChild: [],
    });
    m.lineage = { byPerson, navn, list: list.map((l) => ({ ...l, count: 2, navn: navn[l.linje] })) };
    return m;
  };
  const linjer = { nord: 'Den nordlige linje', syd: 'Den sydlige linje', tek: 'Teknisk' };

  it('ægtefæller: egen overskrift og tekst', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk(linjer, {});
    m.indexes.spousesBy.A = [{ id: 'B', name: 'Bent Prøvesen' }];
    expect(ingenForbindelseTekst(m, 'A', 'B')).toEqual({ art: 'aegtefaeller', overskrift: 'Ægtefæller', tekst: 'Der er ikke registreret en fælles ane for Anna Testsen og Bent Prøvesen.' });
  });
  it('ægtefælle registreret kun i den anden retning tæller også', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk(linjer, {});
    m.indexes.spousesBy.B = [{ id: 'A', name: 'Anna Testsen' }];
    expect(ingenForbindelseTekst(m, 'A', 'B').art).toBe('aegtefaeller');
  });
  it('ægtefælle vinder over forskellige linjer', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk(linjer, { A: ['nord'], B: ['syd'] });
    m.indexes.spousesBy.A = [{ id: 'B', name: 'x' }];
    expect(ingenForbindelseTekst(m, 'A', 'B').art).toBe('aegtefaeller');
  });
  it('forskellige linjer: samme overskrift som før, linjerne nævnt med lille begyndelsesbogstav', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk(linjer, { A: ['nord'], B: ['syd'] });
    expect(ingenForbindelseTekst(m, 'A', 'B')).toEqual({
      art: 'linjer', overskrift: NY,
      tekst: 'Anna Testsen hører til den nordlige linje og Bent Prøvesen til den sydlige linje. Det er ikke registreret, hvordan linjerne hænger sammen.',
    });
  });
  it('linjenavn uden »Den« bevares ordret, kun »Linjen …« får lille begyndelsesbogstav', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk({ g: 'Linjen Gallentin', syd: 'Den sydlige linje' }, { A: ['g'], B: ['syd'] });
    expect(ingenForbindelseTekst(m, 'A', 'B').tekst).toContain('Anna Testsen hører til linjen Gallentin og Bent Prøvesen til den sydlige linje.');
  });
  it('samme linje: faldbag', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk(linjer, { A: ['nord'], B: ['nord'] });
    expect(ingenForbindelseTekst(m, 'A', 'B')).toEqual({ art: 'ingen', overskrift: NY, tekst: FALDBACK });
  });
  it('stamfader til en underlinje: begge er i den fælles linje, så faldbag', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    // A er stamfader til »syd« og medlem af »nord«; B er kun i »nord«. linjeNavnFor(A) = »syd«, men de deler »nord«.
    const m = mk(linjer, { A: ['nord', 'syd'], B: ['nord'] }, [{ linje: 'syd', headId: 'A' }]);
    expect(ingenForbindelseTekst(m, 'A', 'B').art).toBe('ingen');
  });
  it('stamfader hvis byPerson ikke nævner hans egen linje: stadig faldbag mod medlem af moderlinjen', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk(linjer, { A: ['nord'], B: ['syd'] }, [{ linje: 'syd', headId: 'A' }]);
    // A grundlagde »syd«, B er i »syd«: samme linje.
    expect(ingenForbindelseTekst(m, 'A', 'B').art).toBe('ingen');
  });
  it('samme linje under to udgavers nøgler og navne: faldbag (lineage.kanonisk)', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk({ 'nord:udg1': 'Den nordlige linje', 'nord:udg2': 'Nordlinjen', syd: 'Den sydlige linje' }, { A: ['nord:udg1'], B: ['nord:udg2'], C: ['syd'] }, [{ linje: 'nord', headId: 'D' }]);
    m.lineage!.kanonisk = { 'nord:udg1': 'nord', 'nord:udg2': 'nord', syd: 'syd' };
    expect(ingenForbindelseTekst(m, 'A', 'B').art).toBe('ingen');
    expect(ingenForbindelseTekst(m, 'A', 'C').art).toBe('linjer');
  });
  it('person uden linje: faldbag', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    expect(ingenForbindelseTekst(mk(linjer, { A: ['nord'] }), 'A', 'B').art).toBe('ingen');
    expect(ingenForbindelseTekst(mk(linjer, { B: ['nord'] }), 'A', 'B').art).toBe('ingen');
  });
  it('uden lineage i modellen: faldbag', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk(linjer, {});
    m.lineage = undefined;
    expect(ingenForbindelseTekst(m, 'A', 'B').art).toBe('ingen');
  });
  it('teknisk linje nævnes aldrig: faldbag', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk({ ...linjer, 'legacy-source:9': 'Teknisk' }, { A: ['legacy-source:9'], B: ['syd'] });
    expect(ingenForbindelseTekst(m, 'A', 'B')).toEqual({ art: 'ingen', overskrift: NY, tekst: FALDBACK });
  });
  it('to forskellige linjer, men samme navn: faldbag', async () => {
    const { ingenForbindelseTekst } = await import('../slaegtskab');
    const m = mk({ x: 'Den nordlige linje', y: 'Den nordlige linje' }, { A: ['x'], B: ['y'] });
    expect(ingenForbindelseTekst(m, 'A', 'B').art).toBe('ingen');
  });
});
