// Navigation som rene overgange (#715). Opdigtede personer.
import { buildModel, type Db } from '@daa/core';
import {
  anvendHandling, BudgetUdtoemt, buildSnapPath, debiter, naboSkift, skiftTil, type NavTilstand,
} from '../navigation';
import { foraeldreSider } from '../foraeldreSider';
import { useStore } from '../../store/useStore';
import type { AppPerson, Model } from '../types';

const mk = (id: string, name: string, born: number, koen: 'mand' | 'kvinde' | null = null): AppPerson =>
  ({ id, name, born, died: null, years: `* ${born}`, title: '', bio: '', privat: false, koen } as AppPerson);

// Olav → Karl (far) ; Karl + Else (mor, uden forældre) → Ida (+ Jens) → Per → Tove. Ét ægteskab med to forældre.
const byg = (): Model => {
  const db: Db = {
    persons: [mk('olav', 'Olav Holm', 1640, 'mand'), mk('karl', 'Karl Holm', 1670, 'mand'), mk('else', 'Else Brun', 1672, 'kvinde'),
      mk('ida', 'Ida Lindeborg', 1700, 'kvinde'), mk('jens', 'Jens Holm', 1702, 'mand'), mk('per', 'Per Lindeborg', 1730, 'mand'),
      mk('tove', 'Tove Lindeborg', 1760, 'kvinde')],
    unions: [
      { id: 'uo', p1: 'olav', p2: null, p2_name: null, year: null },
      { id: 'uk', p1: 'karl', p2: 'else', p2_name: null, year: null },
      { id: 'ui', p1: 'ida', p2: null, p2_name: null, year: null },
      { id: 'up', p1: 'per', p2: null, p2_name: null, year: null },
    ],
    parentChild: [
      { child: 'karl', parent: 'olav', union: 'uo' },
      { child: 'ida', parent: 'karl', union: 'uk' }, { child: 'ida', parent: 'else', union: 'uk' },
      { child: 'jens', parent: 'karl', union: 'uk' }, { child: 'jens', parent: 'else', union: 'uk' },
      { child: 'per', parent: 'ida', union: 'ui' }, { child: 'tove', parent: 'per', union: 'up' },
    ],
  };
  return { ...buildModel(db), canonicalIdById: {}, parentsUnknownByPerson: {} } as Model;
};
const model = byg();
const fraIda = (valg = {}): NavTilstand => {
  const s = buildSnapPath(model, 'ida', null, 'mand', valg);
  return { snapPath: s.path, snapDepth: s.depth, foraeldreValg: valg, sporLinje: 'mand' };
};

describe('buildSnapPath med forældrevalg', () => {
  test('uden valg = dagens sti; ægteskabet er ét, så barnets parentId er den første forælder', () => {
    const p = buildSnapPath(model, 'ida', null, 'mand');
    expect(p.path[p.depth]).toBe('ida');
    expect(p.path.slice(p.depth)).toEqual(['ida', 'per', 'tove']);
  });
  test('valg af moren stiger op ad moren', () => {
    const p = buildSnapPath(model, 'ida', null, 'mand', { ida: 'else' });
    expect(p.path).toEqual(['else', 'ida', 'per', 'tove']);
    expect(p.depth).toBe(1);
  });
  test('valg der ikke er en gyldig forælder ignoreres', () => {
    expect(buildSnapPath(model, 'ida', null, 'mand', { ida: 'tove' })).toEqual(buildSnapPath(model, 'ida', null, 'mand'));
  });
});

describe('skift', () => {
  const far = fraIda({ ida: 'karl' });
  test('Far → Mor bevarer barn og hale; stier af forskellig længde', () => {
    expect(far.snapPath).toEqual(['olav', 'karl', 'ida', 'per', 'tove']);
    const mor = anvendHandling(model, far, { type: 'skift', barn: 'ida', foraelder: 'else' })!;
    expect(mor.snapPath).toEqual(['else', 'ida', 'per', 'tove']);
    expect(mor.snapPath[mor.snapDepth]).toBe('ida');
    expect(mor.foraeldreValg).toEqual({ ida: 'else' });
  });
  test('Far → Mor → Far = oprindelig sti', () => {
    const mor = anvendHandling(model, far, { type: 'skift', barn: 'ida', foraelder: 'else' })!;
    const igen = anvendHandling(model, mor, { type: 'skift', barn: 'ida', foraelder: 'karl' })!;
    expect(igen.snapPath).toEqual(far.snapPath);
    expect(igen.snapDepth).toBe(far.snapDepth);
  });
  test('afvist for et andet barn og for en ikke-naboside', () => {
    expect(anvendHandling(model, far, { type: 'skift', barn: 'per', foraelder: 'else' })).toBeNull();
    expect(anvendHandling(model, far, { type: 'skift', barn: 'ida', foraelder: 'karl' })).toBeNull();
    expect(anvendHandling(model, far, { type: 'skift', barn: 'ida', foraelder: 'tove' })).toBeNull();
  });
  test('naboSkift giver nabosiden; ingen side ud over kanten', () => {
    expect(naboSkift(model, far, 'hoejre')).toEqual({ type: 'skift', barn: 'ida', foraelder: 'else' });
    expect(naboSkift(model, far, 'venstre')).toBeNull();
  });
  test('skiftTil(Else) fra Far = ét skift; fra Mor tilbage til Far = ét skift', () => {
    expect(skiftTil(model, far, 'else')).toEqual([{ type: 'skift', barn: 'ida', foraelder: 'else' }]);
    expect(skiftTil(model, far, 'karl')).toEqual([]);
    expect(skiftTil(model, far, 'tove')).toBeNull();
  });
});

// Ida med de givne forældre (id, køn) i ét ægteskab; Olav er ikke forælder (bruges som visningskant).
const bygIda = (foraeldre: Array<[string, 'mand' | 'kvinde']>): Model => {
  const db: Db = {
    persons: [mk('olav', 'Olav Holm', 1640, 'mand'), mk('ida', 'Ida Lindeborg', 1700, 'kvinde'), mk('per', 'Per Lindeborg', 1730, 'mand'),
      ...foraeldre.map(([id, k], i) => mk(id, `Forælder ${id}`, 1670 + i, k))],
    unions: [{ id: 'u1', p1: foraeldre[0][0], p2: foraeldre[1]?.[0] ?? null, p2_name: null, year: null },
      { id: 'ui', p1: 'ida', p2: null, p2_name: null, year: null }],
    parentChild: [...foraeldre.map(([id]) => ({ child: 'ida', parent: id, union: 'u1' })), { child: 'per', parent: 'ida', union: 'ui' }],
  };
  return { ...buildModel(db), canonicalIdById: {}, parentsUnknownByPerson: {} } as Model;
};
const sideIds = (m: Model, vist: string | null) => foraeldreSider(m, 'ida', vist, 'mand').map((s) => s.id);
const udenFor = (vist: string): NavTilstand => ({ snapPath: [vist, 'ida', 'per'], snapDepth: 1, foraeldreValg: {}, sporLinje: 'mand' });

describe('tre sider (far + to mødre)', () => {
  const m3 = bygIda([['karl', 'mand'], ['gudrun', 'kvinde'], ['sigrid', 'kvinde']]);
  const t = udenFor('karl');
  test('siderne står far, mor, mor', () => expect(sideIds(m3, 'karl')).toEqual(['karl', 'gudrun', 'sigrid']));
  test('skiftTil(sidste mor) fra Far = to skift, ét sideskridt ad gangen', () => {
    expect(skiftTil(m3, t, 'sigrid')).toEqual([
      { type: 'skift', barn: 'ida', foraelder: 'gudrun' }, { type: 'skift', barn: 'ida', foraelder: 'sigrid' }]);
  });
  test('direkte skift til side på afstand 2 afvises', () => {
    expect(anvendHandling(m3, t, { type: 'skift', barn: 'ida', foraelder: 'sigrid' })).toBeNull();
  });
});

describe('visningskant', () => {
  test('kanten sorterer før målet: eneste gyldige forælder er moren; ét skridt, og kanten er ikke en side bagefter', () => {
    const m = bygIda([['else', 'kvinde']]);
    const t = udenFor('olav');
    expect(sideIds(m, 'olav')).toEqual(['olav', 'else']);
    const skridt = skiftTil(m, t, 'else')!;
    expect(skridt).toHaveLength(1);
    const ny = anvendHandling(m, t, skridt[0])!;
    expect(sideIds(m, ny.snapPath[ny.snapDepth - 1])).toEqual(['else']);
  });
  test('kanten midt i rækken, to gyldige forældre: skiftTil(Else) fra kanten går uden fejl', () => {
    const m = bygIda([['karl', 'mand'], ['else', 'kvinde']]);
    expect(sideIds(m, 'olav')).toEqual(['karl', 'olav', 'else']);
    const skridt = skiftTil(m, udenFor('olav'), 'else')!;
    expect(skridt).toEqual([{ type: 'skift', barn: 'ida', foraelder: 'else' }]);
  });
  test('kanten sorterer efter målet: skiftTil(Karl) fra kanten er ét skridt', () => {
    const m = bygIda([['karl', 'mand'], ['else', 'kvinde']]);
    expect(skiftTil(m, udenFor('olav'), 'karl')).toEqual([{ type: 'skift', barn: 'ida', foraelder: 'karl' }]);
  });
});

describe('op/ned/venstre/højre = storens moveSnapGen/moveSnapSib', () => {
  const store = useStore;
  const samme = (h: 'up' | 'down' | 'left' | 'right', t: NavTilstand) => {
    store.setState({ model, snapPath: t.snapPath, snapDepth: t.snapDepth, focusId: t.snapPath[t.snapDepth] });
    if (h === 'up') store.getState().moveSnapGen(-1);
    else if (h === 'down') store.getState().moveSnapGen(1);
    else store.getState().moveSnapSib(h === 'left' ? -1 : 1);
    const ny = anvendHandling(model, t, { type: h }) ?? t;
    expect({ p: ny.snapPath, d: ny.snapDepth }).toEqual({ p: store.getState().snapPath, d: store.getState().snapDepth });
  };
  test.each(['up', 'down', 'left', 'right'] as const)('%s fra Ida og fra Per', (h) => {
    samme(h, fraIda({ ida: 'karl' }));
    const per = buildSnapPath(model, 'per', null, 'mand');
    samme(h, { snapPath: per.path, snapDepth: per.depth, foraeldreValg: {}, sporLinje: 'mand' });
    const jens = buildSnapPath(model, 'jens', null, 'mand');
    samme(h, { snapPath: jens.path, snapDepth: jens.depth, foraeldreValg: {}, sporLinje: 'mand' });
  });
});

describe('budget', () => {
  test('debiter er no-op uden tæller og kaster ved overskridelse', () => {
    expect(() => debiter(undefined)).not.toThrow();
    const t = { n: 0, max: 2 };
    debiter(t); debiter(t);
    expect(() => debiter(t)).toThrow(BudgetUdtoemt);
  });
  test('anvendHandling debiterer 1', () => {
    const t = { n: 0, max: 5 };
    anvendHandling(model, fraIda(), { type: 'up' }, t);
    expect(t.n).toBe(1);
  });
  test('tælleren føres videre: skift debiterer sider og opstigning; søskendetrinnets bogorden og hale er gratis', () => {
    const m = byg(); // kold cache
    const t = fraIda({ ida: 'karl' });
    const hoejre = { n: 0, max: 1000 };
    expect(anvendHandling(m, t, { type: 'right' }, hoejre)).toEqual(anvendHandling(m, t, { type: 'right' }));
    expect(hoejre.n).toBe(1);
    const s = { type: 'skift', barn: 'ida', foraelder: 'else' } as const;
    const skiftTael = { n: 0, max: 1000 };
    expect(anvendHandling(m, t, s, skiftTael)).toEqual(anvendHandling(m, t, s));
    expect(skiftTael.n).toBeGreaterThan(1);
  });
  test('lavt budget kaster gennem hjælperne', () => {
    expect(() => anvendHandling(byg(), fraIda({ ida: 'karl' }), { type: 'skift', barn: 'ida', foraelder: 'else' }, { n: 0, max: 2 }))
      .toThrow(BudgetUdtoemt);
    expect(() => skiftTil(byg(), fraIda({ ida: 'karl' }), 'else', { n: 0, max: 2 })).toThrow(BudgetUdtoemt);
  });
});
