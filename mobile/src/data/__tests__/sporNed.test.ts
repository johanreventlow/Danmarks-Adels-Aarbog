// Spor (spec 2026-11-29-spor-linjen): ned følger barnet, der fører slægten videre; pillen beskriver stryg-vejen (#715); den røde
// streg er en faldlinje ud fra forælder→barn-kanterne. Opdigtede personer.
import { buildModel, type Db } from '@daa/core';
import type { NavTilstand } from '../navigation';
import { buildSnapPath, nedBarn, sporHale } from '../selectors';
import type { AppPerson, Model } from '../types';
import { findVej, vejRute, vejTilMig } from '../vejviser';

const mk = (id: string, name: string, born: number, koen: 'mand' | 'kvinde' | null = null): AppPerson =>
  ({ id, name, born, died: null, years: `* ${born}`, title: '', bio: '', privat: false, koen } as AppPerson);
type Kant = [barn: string, forælder: string];
const byg = (persons: AppPerson[], kanter: Kant[]): Model => {
  const foraeldre = [...new Set(kanter.map(([, f]) => f))];
  const db: Db = {
    persons,
    unions: foraeldre.map((f) => ({ id: `u${f}`, p1: f, p2: null, p2_name: null, year: null })),
    parentChild: kanter.map(([child, parent]) => ({ child, parent, union: `u${parent}` })),
  };
  return { ...buildModel(db), canonicalIdById: {}, parentsUnknownByPerson: {} } as Model;
};

const tilst = (m: Model, id: string, rod: string): NavTilstand => {
  const s = buildSnapPath(m, id, rod, 'mand');
  return { snapPath: s.path, snapDepth: s.depth, foraeldreValg: {}, sporLinje: 'mand' };
};
const rute = (m: Model, t: NavTilstand, me: string) => {
  const vej = findVej(m, t, me);
  return vej ? vejRute(m, t, vej) : null;
};

// Far (10) → Ada (22, datter, først i bogen) → 30 → 32; Bo (20, søn) → 31; Cy (21, søn uden børn).
const model = byg(
  [mk('10', 'Far', 1660, 'mand'), mk('22', 'Ada', 1690, 'kvinde'), mk('20', 'Bo', 1700, 'mand'), mk('21', 'Cy', 1710, 'mand'),
    mk('30', 'Ada-barn', 1720), mk('32', 'Ada-barnebarn', 1750), mk('31', 'Bo-barn', 1730)],
  [['22', '10'], ['20', '10'], ['21', '10'], ['30', '22'], ['31', '20'], ['32', '30']],
);

describe('ned følger barnet, der fører slægten videre', () => {
  test('søn med børn før datter med længere kæde; barnløs søn tæller ikke', () => expect(nedBarn(model, '10', 'mand')).toBe('20'));
  test('uden sønner med børn: datteren', () => {
    const m = byg([mk('1', 'F', 1700, 'mand'), mk('2', 'S', 1730, 'mand'), mk('3', 'D', 1731, 'kvinde'), mk('4', 'DB', 1760)],
      [['2', '1'], ['3', '1'], ['4', '3']]);
    expect(nedBarn(m, '1', 'mand')).toBe('3');
  });
  test('ingen børn med børn: første i bogen', () => {
    const m = byg([mk('1', 'F', 1700), mk('2', 'A', 1730), mk('3', 'B', 1731)], [['2', '1'], ['3', '1']]);
    expect(nedBarn(m, '1', 'mand')).toBe('2');
  });
  test('to sønner med lige dybde: første i bogen', () => {
    const m = byg([mk('1', 'F', 1700), mk('2', 'A', 1730, 'mand'), mk('3', 'B', 1731, 'mand'), mk('4', 'AB', 1760), mk('5', 'BB', 1761)],
      [['2', '1'], ['3', '1'], ['4', '2'], ['5', '3']]);
    expect(nedBarn(m, '1', 'mand')).toBe('2');
  });
  test('cyklus i data: halen gentager ikke og hænger ikke', () => {
    const m = byg([mk('1', 'A', 1700), mk('2', 'B', 1730)], [['2', '1'], ['1', '2']]);
    const hale = sporHale(m, '1', 'mand');
    expect(new Set(hale).size).toBe(hale.length);
    expect(hale).not.toContain('1');
  });
  test('sporet følger reglen', () => expect(buildSnapPath(model, '10', '10', 'mand').path).toEqual(['10', '20', '31']));
  test('vej til mig regner sidelæns fra landingsbarnet, også mod venstre', () => {
    const t = tilst(model, '10', '10');
    expect(findVej(model, t, '32')!.trin.map((x) => x.handling.type)).toEqual(['down', 'left', 'down', 'down']);
    expect(vejTilMig(model, t, '32')).toMatchObject({ status: 'vej', pil: '▼', tekst: '1 ned · 1 til siden · 2 ned' });
  });
});

describe('vejviser-tekst og faldlinje', () => {
  const p = tilst(model, '10', '10'); // ['10','20','31']
  const skiftIkke = { skift: null };
  test('søskende: kun til siden; fokus er mig: fremme', () => {
    const bo = tilst(model, '20', '10');
    expect(vejTilMig(model, bo, '22')).toMatchObject({ status: 'vej', pil: '◂', tekst: '1 til siden' });
    expect(vejTilMig(model, bo, '20')).toEqual({ status: 'fremme' });
  });
  test('faldlinje fra forælderen til barnet på vejen, ikke gennem søskende', () =>
    expect(rute(model, p, '30')).toEqual({ lodret: [], skraa: { gap: 0, fra: 1, til: 0 }, fortsaetter: { d: 1, idx: 0 }, ...skiftIkke }));
  test('fra en søskendes barn: lodret op, så faldlinje', () => {
    const q = tilst(model, '30', '10'); // ['10','22','30','32'], dybde 2
    expect(rute(model, q, '31')).toEqual({ lodret: [0, 1], skraa: { gap: 0, fra: 0, til: 1 }, fortsaetter: { d: 1, idx: 1 }, ...skiftIkke });
    expect(vejTilMig(model, q, '31')).toMatchObject({ status: 'vej', pil: '▲', tekst: '1 op · 1 til siden · 1 ned' });
  });
  test('mig er ane til fokus: kun lodret', () => {
    expect(rute(model, { ...p, snapDepth: 2 }, '10')).toEqual({ lodret: [0, 1], skraa: null, fortsaetter: null, ...skiftIkke });
  });
  test('ingen fælles rod: ingen vej', () => {
    const m = byg([mk('1', 'A', 1700), mk('2', 'B', 1730), mk('9', 'Fremmed', 1720)], [['2', '1']]);
    const t = tilst(m, '1', '1');
    expect(rute(m, t, '9')).toBeNull();
    expect(vejTilMig(m, t, '9')).toEqual({ status: 'ingen' });
  });
});
