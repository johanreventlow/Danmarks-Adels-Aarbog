// Vejviseren (#715): én vej fra fokus op til en fælles ane og ned til dig, udledt ved at simulere navigationens egne
// overgange. Opdigtede personer.
import { buildModel, type Db, type Konfidens } from '@daa/core';
import { anvendHandling, buildSnapPath, type Handling, type NavTilstand } from '../navigation';
import type { AppPerson, Model } from '../types';
import { findVej, restFra, ruteTekst, VEJ_BUDGET, vejRute, vejTilMig, type Restvej, type Vej, type VejTrin } from '../vejviser';

const mk = (id: string, name: string, born: number, koen: 'mand' | 'kvinde' | null = null): AppPerson =>
  ({ id, name, born, died: null, years: `* ${born}`, title: '', bio: '', privat: false, koen } as AppPerson);
// En familie = ét ægteskab; listens orden afgør barnets første (fødsels)familie. konf: `${barn}|${forælder}`.
type Fam = { id: string; foraeldre: string[]; boern: string[]; konf?: Record<string, Konfidens> };
const byg = (persons: AppPerson[], fams: Fam[]): Model => {
  const db: Db = {
    persons,
    unions: fams.map((f) => ({ id: f.id, p1: f.foraeldre[0] ?? null, p2: f.foraeldre[1] ?? null, p2_name: null, year: null })),
    parentChild: fams.flatMap((f) => f.boern.flatMap((child) => f.foraeldre.map((parent) => {
      const k = f.konf?.[`${child}|${parent}`];
      return k ? { child, parent, union: f.id, konfidens: k } : { child, parent, union: f.id };
    }))),
  };
  return { ...buildModel(db), canonicalIdById: {}, parentsUnknownByPerson: {} } as Model;
};
const fra = (m: Model, id: string, valg: Record<string, string> = {}): NavTilstand => {
  const s = buildSnapPath(m, id, null, 'mand', valg);
  return { snapPath: s.path, snapDepth: s.depth, foraeldreValg: valg, sporLinje: 'mand' };
};
const handlinger = (v: Vej | null) => v?.trin.map((x) => x.handling) ?? null;
const skift = (barn: string, foraelder: string): Handling => ({ type: 'skift', barn, foraelder });
const UP: Handling = { type: 'up' };
const DOWN: Handling = { type: 'down' };
const LEFT: Handling = { type: 'left' };
const RIGHT: Handling = { type: 'right' };
const noegle = (t: NavTilstand) => JSON.stringify([t.snapDepth, t.snapPath, Object.entries(t.foraeldreValg).sort()]);

// Følg rådet: udfør første handling, beregn igen (med resten eller uden), indtil fokus er dig. Fejler ved gentaget
// tilstand, ved flere skridt end den første vej lovede, eller hvis rådet ikke giver den forventede tilstand.
type Finder = (m: Model, t: NavTilstand, me: string, opts?: { rest?: Restvej }) => Vej | null;
const foelg = (m: Model, t0: NavTilstand, me: string, medRest = true, finder: Finder = findVej): Handling[] => {
  let t = t0;
  let vej = finder(m, t, me);
  if (!vej) throw new Error('ingen vej fra start');
  const max = vej.trin.length;
  const set = new Set([noegle(t)]);
  const ud: Handling[] = [];
  while (t.snapPath[t.snapDepth] !== me) {
    if (ud.length >= max) throw new Error(`flere skridt end ${max}`);
    if (!vej || !vej.trin.length) throw new Error('rådet slap op før målet');
    const { handling, efter } = vej.trin[0];
    const ny = anvendHandling(m, t, handling);
    if (!ny) throw new Error('rådet kan ikke udføres');
    expect(ny).toEqual(efter);
    if (set.has(noegle(ny))) throw new Error('gentaget tilstand');
    set.add(noegle(ny));
    ud.push(handling);
    const rest = medRest ? restFra(vej, ny) : null;
    if (medRest && !rest) throw new Error('restFra gav null efter rådet');
    t = ny;
    vej = finder(m, t, me, rest ? { rest } : undefined);
  }
  return ud;
};
// Restvej bygget ved at udføre handlingerne (til hysterese-tests).
const byggRest = (m: Model, start: NavTilstand, hs: Handling[], personer: string[]): Restvej => {
  const trin: VejTrin[] = [];
  let cur = start;
  for (const h of hs) {
    const ny = anvendHandling(m, cur, h);
    if (!ny) throw new Error(`kan ikke udføre ${JSON.stringify(h)}`);
    trin.push({ handling: h, efter: ny });
    cur = ny;
  }
  return { start, trin, personer };
};

// Familien: Olav + Gudrun → Karl; Karl + Else → Jens, Sofie; Niels + Anna → Ingrid; Per + Ingrid → Ida, Tove;
// Jens + Ida → Hans, Maren; Lars + Ida → Mads; Tove → Kirsten. Fars linje er barnets første forælder.
const bygFamilie = (): Model => byg(
  [mk('olav', 'Olav Holm', 1580, 'mand'), mk('gudrun', 'Gudrun Holm', 1582, 'kvinde'), mk('karl', 'Karl Holm', 1610, 'mand'),
    mk('else', 'Else Brun', 1612, 'kvinde'), mk('jens', 'Jens Holm', 1640, 'mand'), mk('sofie', 'Sofie Holm', 1642, 'kvinde'),
    mk('niels', 'Niels Lindeborg', 1585, 'mand'), mk('anna', 'Anna Lindeborg', 1587, 'kvinde'),
    mk('ingrid', 'Ingrid Lindeborg', 1617, 'kvinde'), mk('per', 'Per Vang', 1615, 'mand'), mk('ida', 'Ida Vang', 1645, 'kvinde'),
    mk('tove', 'Tove Vang', 1647, 'kvinde'), mk('lars', 'Lars Dal', 1641, 'mand'), mk('hans', 'Hans Holm', 1670, 'mand'),
    mk('mads', 'Mads Dal', 1671, 'mand'), mk('maren', 'Maren Holm', 1672, 'kvinde'), mk('kirsten', 'Kirsten Vang', 1675, 'kvinde')],
  [
    { id: 'fO', foraeldre: ['olav', 'gudrun'], boern: ['karl'] },
    { id: 'fK', foraeldre: ['karl', 'else'], boern: ['jens', 'sofie'] },
    { id: 'fN', foraeldre: ['niels', 'anna'], boern: ['ingrid'] },
    { id: 'fP', foraeldre: ['per', 'ingrid'], boern: ['ida', 'tove'] },
    { id: 'fJ', foraeldre: ['jens', 'ida'], boern: ['hans', 'maren'] },
    { id: 'fL', foraeldre: ['lars', 'ida'], boern: ['mads'] },
    { id: 'fT', foraeldre: ['tove'], boern: ['kirsten'] },
  ],
);
const fam = bygFamilie();

// Dagens Spor-fixtur (sporNed.test): Far (10) → Ada (22, først i bogen) → 30 → 32; Bo (20, søn) → 31; Cy (21).
const bygSpor = (): Model => byg(
  [mk('10', 'Far', 1660, 'mand'), mk('22', 'Ada', 1690, 'kvinde'), mk('20', 'Bo', 1700, 'mand'), mk('21', 'Cy', 1710, 'mand'),
    mk('30', 'Ada-barn', 1720), mk('32', 'Ada-barnebarn', 1750), mk('31', 'Bo-barn', 1730)],
  [{ id: 'u10', foraeldre: ['10'], boern: ['22', '20', '21'] }, { id: 'u22', foraeldre: ['22'], boern: ['30'] },
    { id: 'u20', foraeldre: ['20'], boern: ['31'] }, { id: 'u30', foraeldre: ['30'], boern: ['32'] }],
);

// Anetab, synlig startkant: Stamfar → Zfar, Amor, Mig (bogens orden); Zfar + Amor → Fok. Begge veje er 3 handlinger.
const bygSynlig = (): Model => byg(
  [mk('st', 'Stamfar Holm', 1600, 'mand'), mk('zfar', 'Zakarias Holm', 1630, 'mand'), mk('amor', 'Agnete Holm', 1632, 'kvinde'),
    mk('mig', 'Mette Holm', 1634, 'kvinde'), mk('fok', 'Frode Holm', 1660, 'mand')],
  [{ id: 'fS', foraeldre: ['st'], boern: ['zfar', 'amor', 'mig'] }, { id: 'fF', foraeldre: ['zfar', 'amor'], boern: ['fok'] }],
);
// Anetab, lige veje: Stamfar → Zfar, Mig, Amor; Zfar + Amor → Fok; Fok står også under Vilhelm (visningskant), og
// Vilhelms side ligger mellem far- og morsiden, så begge veje koster skift, op og ét søskendetrin.
const bygLige = (opts: { omvendt?: boolean; omstridt?: string } = {}): Model => byg(
  [mk('st', 'Stamfar Holm', 1600, 'mand'), mk('zfar', 'Zakarias Holm', 1630, 'mand'), mk('mig', 'Mette Holm', 1632, 'kvinde'),
    mk('amor', 'Agnete Holm', 1634, 'kvinde'), mk('vv', 'Vilhelm Brun', 1600, 'mand'), mk('fok', 'Frode Holm', 1660, 'mand')],
  [{ id: 'fS', foraeldre: ['st'], boern: ['zfar', 'mig', 'amor'] },
    { id: 'fF', foraeldre: opts.omvendt ? ['amor', 'zfar'] : ['zfar', 'amor'], boern: ['fok'],
      konf: opts.omstridt ? { [opts.omstridt]: 'omstridt' } : undefined },
    { id: 'fV', foraeldre: ['vv'], boern: ['fok'] }],
);
const fraVilhelm: NavTilstand = { snapPath: ['vv', 'fok'], snapDepth: 1, foraeldreValg: {}, sporLinje: 'mand' };

// Fars vej 20 led op til Top, mors vej 1 led.
const bygLang = (): Model => {
  const ps = [mk('top', 'Torben Top', 1000, 'mand'), mk('mor', 'Marie Top', 1570, 'kvinde'), mk('fok', 'Frode Top', 1600, 'mand')];
  const fams: Fam[] = [{ id: 'ftop', foraeldre: ['top'], boern: ['c19', 'mor'] }];
  for (let i = 19; i >= 1; i--) {
    ps.push(mk(`c${i}`, `Carl ${i}`, 1000 + 30 * (20 - i), 'mand'));
    if (i > 1) fams.push({ id: `fc${i}`, foraeldre: [`c${i}`], boern: [`c${i - 1}`] });
  }
  fams.push({ id: 'ff', foraeldre: ['c1', 'mor'], boern: ['fok'] });
  return byg(ps, fams);
};

describe('dagens scenarier (den gamle planToMe)', () => {
  const m = bygSpor();
  test.each<[string, string, string, Handling[]]>([
    ['ane', '32', '10', [UP, UP, UP]], ['efterkommer', '10', '31', [DOWN, DOWN]],
    ['fætter', '30', '31', [UP, RIGHT, DOWN]], ['halesag', '10', '32', [DOWN, LEFT, DOWN, DOWN]],
  ])('%s', (_n, fokus, me, forventet) => {
    expect(handlinger(findVej(m, fra(m, fokus), me))).toEqual(forventet);
  });
  test('fætter = op, højre, ned; halesag = ned, venstre, ned, ned', () => {
    expect(handlinger(findVej(m, fra(m, '30'), '31'))).toEqual([UP, RIGHT, DOWN]);
    expect(handlinger(findVej(m, fra(m, '10'), '32'))).toEqual([DOWN, LEFT, DOWN, DOWN]);
  });
  test('fokus er dig: tom vej', () => {
    expect(findVej(m, fra(m, '30'), '30')).toMatchObject({ trin: [], personer: ['30'] });
  });
});

describe('gennem begge forældre', () => {
  test('mor → mormor: skift, op', () =>
    expect(handlinger(findVej(fam, fra(fam, 'ida'), 'ingrid'))).toEqual([skift('ida', 'ingrid'), UP]));
  test('kusine via mor: skift, op, højre, ned', () => {
    const v = findVej(fam, fra(fam, 'hans'), 'kirsten');
    expect(handlinger(v)).toEqual([skift('hans', 'ida'), UP, RIGHT, DOWN]);
    expect(v!.personer).toEqual(['hans', 'ida', 'per', 'tove', 'kirsten']);
  });
  test('skift højere oppe: op, op, skift, op', () =>
    expect(handlinger(findVej(fam, fra(fam, 'hans'), 'gudrun'))).toEqual([UP, UP, skift('karl', 'gudrun'), UP]));
  test('to skift i to led: skift, op, skift, op', () =>
    expect(handlinger(findVej(fam, fra(fam, 'hans'), 'ingrid'))).toEqual([skift('hans', 'ida'), UP, skift('ida', 'ingrid'), UP]));
  test('to skift over tre sider', () => {
    const m = byg(
      [mk('karl', 'Karl Holm', 1670, 'mand'), mk('gudrun', 'Gudrun Holm', 1671, 'kvinde'), mk('sigrid', 'Sigrid Holm', 1672, 'kvinde'),
        mk('ida', 'Ida Holm', 1700, 'kvinde')],
      [{ id: 'u1', foraeldre: ['karl', 'gudrun', 'sigrid'], boern: ['ida'] }],
    );
    expect(handlinger(findVej(m, fra(m, 'ida'), 'sigrid'))).toEqual([skift('ida', 'gudrun'), skift('ida', 'sigrid'), UP]);
  });
  test('dig = den skjulte mor: skift, op', () =>
    expect(handlinger(findVej(fam, fra(fam, 'hans'), 'ida'))).toEqual([skift('hans', 'ida'), UP]));
  test('dig i den bevarede hale: ét ned', () => {
    const t1 = anvendHandling(fam, fra(fam, 'mads'), skift('mads', 'ida'))!;
    const t = anvendHandling(fam, t1, UP)!;
    expect(t.snapPath[t.snapDepth]).toBe('ida');
    expect(handlinger(findVej(fam, t, 'mads'))).toEqual([DOWN]);
  });
  test('skjult fælles ane: skift, så søskendetrin', () =>
    expect(handlinger(findVej(fam, fra(fam, 'hans'), 'mads'))).toEqual([skift('hans', 'ida'), RIGHT]));
  test('fælles ane = fokus: ned, ned, højre', () =>
    expect(handlinger(findVej(fam, fra(fam, 'per'), 'mads'))).toEqual([DOWN, DOWN, RIGHT]));
  test('fælles ane = dig: skift, op, op', () =>
    expect(handlinger(findVej(fam, fra(fam, 'hans'), 'per'))).toEqual([skift('hans', 'ida'), UP, UP]));
  test('forældre uden fælles ane med et fælles barn: ingen vej (ikke ned og op igen)', () => {
    expect(findVej(fam, fra(fam, 'jens'), 'ida')).toBeNull();
    expect(findVej(fam, fra(fam, 'ida'), 'jens')).toBeNull();
  });
});

describe('kvindelinje', () => {
  test('mål over far, mens mor vises: pil og side peger mod højre', () => {
    const m = byg(
      [mk('olav', 'Olav Holm', 1640, 'mand'), mk('karl', 'Karl Holm', 1670, 'mand'), mk('else', 'Else Brun', 1672, 'kvinde'),
        mk('ida', 'Ida Holm', 1700, 'kvinde')],
      [{ id: 'fo', foraeldre: ['olav'], boern: ['karl'] }, { id: 'fk', foraeldre: ['karl', 'else'], boern: ['ida'] }],
    );
    const s = buildSnapPath(m, 'ida', null, 'kvinde', {});
    const t: NavTilstand = { snapPath: s.path, snapDepth: s.depth, foraeldreValg: {}, sporLinje: 'kvinde' };
    expect(t.snapPath).toEqual(['else', 'ida']);
    const v = vejTilMig(m, t, 'olav');
    if (v.status !== 'vej') throw new Error(`ventede en vej, fik ${v.status}`);
    expect(v.pil).toBe('▸');
    expect(v.tekst).toMatch(/^Vælg far/);
    expect(vejRute(m, t, v.vej).skift?.side).toBe('hoejre');
  });
});

describe('kun gyldige kanter', () => {
  // Axel → Tea (gyldig) og Xenius (står under Axel i et andet ægteskab, men hans gyldige forælder er Bent). Halen under
  // Axel går gennem Xenius (søn med børn).
  const bygLanding = (xGyldig: boolean): Model => byg(
    [mk('a', 'Axel Holm', 1600, 'mand'), mk('b', 'Bent Brun', 1600, 'mand'), mk('x', 'Xenius Holm', 1628, 'mand'),
      mk('t', 'Tea Holm', 1630, 'kvinde'), mk('y', 'Yrsa Holm', 1660, 'kvinde')],
    xGyldig
      ? [{ id: 'fA', foraeldre: ['a'], boern: ['t', 'x'] }, { id: 'fX', foraeldre: ['x'], boern: ['y'] }]
      : [{ id: 'fB', foraeldre: ['b'], boern: ['x'] }, { id: 'fA', foraeldre: ['a'], boern: ['t'] },
          { id: 'fA2', foraeldre: ['a'], boern: ['x'] }, { id: 'fX', foraeldre: ['x'], boern: ['y'] }],
  );
  test('landingskant ugyldig: ingen ned til Xenius som råd', () => {
    const m = bygLanding(false);
    const t = fra(m, 'a');
    expect(t.snapPath).toEqual(['a', 'x', 'y']);
    const v = findVej(m, t, 't');
    expect(v === null || v.trin[0].handling.type !== 'down').toBe(true);
    expect(v).toBeNull();
  });
  test('samme træ med gyldig landingskant: ned, højre', () => {
    const m = bygLanding(true);
    expect(handlinger(findVej(m, fra(m, 'a'), 't'))).toEqual([DOWN, RIGHT]);
  });
  test('søskendetrin forbi en søskende bag en visningskant: ingen vej; med gyldig kant: højre, højre', () => {
    // Wilma (født før Xenius) er Axels gyldige barn; rækken er Wilma, Xenius, Tea.
    const medWilma = (xGyldig: boolean): Model => {
      const m = bygLanding(xGyldig);
      return byg([...m.persons, mk('w', 'Wilma Holm', 1626, 'kvinde')],
        [{ id: 'fW', foraeldre: ['a'], boern: ['w'] }, ...(xGyldig
          ? [{ id: 'fA', foraeldre: ['a'], boern: ['t', 'x'] }, { id: 'fX', foraeldre: ['x'], boern: ['y'] }]
          : [{ id: 'fB', foraeldre: ['b'], boern: ['x'] }, { id: 'fA', foraeldre: ['a'], boern: ['t'] },
              { id: 'fA2', foraeldre: ['a'], boern: ['x'] }, { id: 'fX', foraeldre: ['x'], boern: ['y'] }])]);
    };
    const t: NavTilstand = { snapPath: ['a', 'w'], snapDepth: 1, foraeldreValg: {}, sporLinje: 'mand' };
    expect(findVej(medWilma(false), t, 't')).toBeNull();
    expect(handlinger(findVej(medWilma(true), t, 't'))).toEqual([RIGHT, RIGHT]);
  });
  test('visningskant til et mål, der også nås gyldigt: første trin er det gyldige skift', () => {
    // Vagn → Birthe → Carl; Carl står også direkte under Vagn i et andet ægteskab (visningskant).
    const m = byg(
      [mk('v', 'Vagn Holm', 1580, 'mand'), mk('b', 'Birthe Holm', 1610, 'kvinde'), mk('c', 'Carl Holm', 1640, 'mand')],
      [{ id: 'fV', foraeldre: ['v'], boern: ['b'] }, { id: 'fB', foraeldre: ['b'], boern: ['c'] }, { id: 'fV2', foraeldre: ['v'], boern: ['c'] }],
    );
    const t: NavTilstand = { snapPath: ['v', 'c'], snapDepth: 1, foraeldreValg: {}, sporLinje: 'mand' };
    expect(handlinger(findVej(m, t, 'v'))).toEqual([skift('c', 'b'), UP, UP]);
  });
});

describe('rangering', () => {
  test('anetab: to lige veje giver en stabil vej (id-følgen afgør)', () => {
    const a = findVej(bygLige(), fraVilhelm, 'mig');
    expect(handlinger(a)).toEqual([skift('fok', 'amor'), UP, LEFT]);
    expect(findVej(bygLige(), fraVilhelm, 'mig')).toEqual(a);
    expect(findVej(bygLige({ omvendt: true }), fraVilhelm, 'mig')).toEqual(a);
  });
  test('omstridt kant taber ved lige antal handlinger', () => {
    const v = findVej(bygLige({ omstridt: 'fok|amor' }), fraVilhelm, 'mig');
    expect(handlinger(v)).toEqual([skift('fok', 'zfar'), UP, RIGHT]);
    expect(v!.omstridte).toBe(0);
  });
  test('fars vej 20 trin, mors 3: mors', () => {
    const m = bygLang();
    const t = fra(m, 'fok');
    expect(t.snapDepth).toBe(20);
    expect(handlinger(findVej(m, t, 'top'))).toEqual([skift('fok', 'mor'), UP, UP]);
  });
  test('lige lange, lige sikre veje: den, der følger den viste startkant', () => {
    const m = bygSynlig();
    expect(handlinger(findVej(m, fra(m, 'fok'), 'mig'))).toEqual([UP, RIGHT, RIGHT]);
  });
});

describe('følg rådet', () => {
  const sager: Array<[string, () => Model, (m: Model) => NavTilstand, string]> = [
    ['kusine via mor', () => fam, (m) => fra(m, 'hans'), 'kirsten'],
    ['skift højere oppe', () => fam, (m) => fra(m, 'hans'), 'gudrun'],
    ['to skift', () => fam, (m) => fra(m, 'hans'), 'ingrid'],
    ['skjult fælles ane', () => fam, (m) => fra(m, 'hans'), 'mads'],
    ['fra morfar ned', () => fam, (m) => fra(m, 'per'), 'mads'],
    ['halesag', bygSpor, (m) => fra(m, '10'), '32'],
    ['fætter', bygSpor, (m) => fra(m, '30'), '31'],
    ['fars lange vej', bygLang, (m) => fra(m, 'fok'), 'top'],
    ['lige veje', () => bygLige(), () => fraVilhelm, 'mig'],
    ['synlig startkant', bygSynlig, (m) => fra(m, 'fok'), 'mig'],
  ];
  test.each(sager)('%s: når dig uden gentagelse, med og uden rest', (_n, mf, tf, me) => {
    const m = mf();
    const t = tf(m);
    const forventet = handlinger(findVej(m, t, me));
    expect(foelg(m, t, me, true)).toEqual(forventet);
    expect(foelg(m, t, me, false)).toHaveLength(forventet!.length);
  });
  test('hjælperen er ærlig: gentaget tilstand og for mange skridt fejler', () => {
    const t0 = fra(fam, 'hans');
    const trinAf = (t: NavTilstand, h: Handling, n: number): VejTrin[] =>
      Array.from({ length: n }, () => ({ handling: h, efter: anvendHandling(fam, t, h)! }));
    const vej = (t: NavTilstand, h: Handling, n: number): Vej => ({ start: t, personer: [], trin: trinAf(t, h, n), omstridte: 0 });
    const pendul: Finder = (_m, t) => vej(t, t.snapDepth === t0.snapDepth ? UP : DOWN, 5);
    expect(() => foelg(fam, t0, 'mads', false, pendul)).toThrow('gentaget tilstand');
    const omvej: Finder = (_m, t) => vej(t, UP, 1);
    expect(() => foelg(fam, t0, 'mads', false, omvej)).toThrow('flere skridt');
  });
});

describe('restFra', () => {
  test('fra start: hele vejen; fra en fremmed tilstand: null', () => {
    const t = fra(fam, 'hans');
    const v = findVej(fam, t, 'kirsten')!;
    expect(restFra(v, t)).toEqual({ start: t, trin: v.trin, personer: v.personer });
    expect(restFra(v, fra(fam, 'sofie'))).toBeNull();
  });
  test('efter et trin: resten og de personer, der ikke er passeret; idempotent', () => {
    const t = fra(fam, 'hans');
    const v = findVej(fam, t, 'kirsten')!;
    const t2 = v.trin[1].efter; // efter skift og op: fokus Ida
    const r = restFra(v, t2)!;
    expect(r).toEqual({ start: t2, trin: v.trin.slice(2), personer: ['ida', 'per', 'tove', 'kirsten'] });
    expect(restFra(r, t2)).toEqual(r);
  });
  test('ved en mellemliggende søskende: forælderen er første person; idempotent', () => {
    const m = bygSynlig();
    const v = findVej(m, fra(m, 'fok'), 'mig')!;
    const t2 = v.trin[1].efter; // første højre: fokus Amor (ikke på vejen)
    expect(t2.snapPath[t2.snapDepth]).toBe('amor');
    const r = restFra(v, t2)!;
    expect(r.personer).toEqual(['st', 'mig']);
    expect(r.trin).toEqual(v.trin.slice(2));
    expect(restFra(r, t2)).toEqual(r);
  });
  test('midt i et skift over to sider: fokus er stadig første person; idempotent', () => {
    const m = byg(
      [mk('karl', 'Karl Holm', 1670, 'mand'), mk('gudrun', 'Gudrun Holm', 1671, 'kvinde'), mk('sigrid', 'Sigrid Holm', 1672, 'kvinde'),
        mk('ida', 'Ida Holm', 1700, 'kvinde')],
      [{ id: 'u1', foraeldre: ['karl', 'gudrun', 'sigrid'], boern: ['ida'] }],
    );
    const v = findVej(m, fra(m, 'ida'), 'sigrid')!;
    const t1 = v.trin[0].efter;
    const r = restFra(v, t1)!;
    expect(r).toEqual({ start: t1, trin: v.trin.slice(1), personer: ['ida', 'sigrid'] });
    expect(restFra(r, t1)).toEqual(r);
  });
  test('strukturel lighed: samme valg i anden nøgleorden matcher', () => {
    const t = fra(fam, 'hans');
    const v = findVej(fam, t, 'ingrid')!;
    const t3 = v.trin[2].efter; // efter andet skift: valg for Hans og Ida
    expect(Object.keys(t3.foraeldreValg)).toHaveLength(2);
    const omordnet = { ...t3, snapPath: [...t3.snapPath], foraeldreValg: Object.fromEntries(Object.entries(t3.foraeldreValg).reverse()) };
    expect(restFra(v, omordnet)).not.toBeNull();
    expect(restFra(v, { ...t3, foraeldreValg: {} })).toBeNull();
  });
});

describe('hysterese', () => {
  test('lige lang ny vej: resten beholdes', () => {
    const m = bygLige();
    const rest = byggRest(m, fraVilhelm, [skift('fok', 'zfar'), UP, RIGHT], ['fok', 'zfar', 'st', 'mig']);
    const v = findVej(m, fraVilhelm, 'mig', { rest })!;
    expect(handlinger(v)).toEqual([skift('fok', 'zfar'), UP, RIGHT]);
    expect(v.personer).toEqual(['fok', 'zfar', 'st', 'mig']);
  });
  test('strengt kortere ny vej: der skiftes', () => {
    const m = bygLang();
    const t = fra(m, 'fok');
    const far = ['fok', ...Array.from({ length: 19 }, (_x, i) => `c${i + 1}`), 'top'];
    const rest = byggRest(m, t, Array.from({ length: 20 }, () => UP), far);
    expect(handlinger(findVej(m, t, 'top', { rest }))).toEqual([skift('fok', 'mor'), UP, UP]);
  });
  test('en rest, der ikke passer til tilstanden, ignoreres', () => {
    const m = bygLige();
    const rest = byggRest(m, fraVilhelm, [skift('fok', 'zfar'), UP, RIGHT], ['fok', 'zfar', 'st', 'mig']);
    const andet = fra(m, 'fok');
    expect(findVej(m, andet, 'mig', { rest })).toEqual(findVej(m, andet, 'mig'));
  });
});

// Tæller opslag i kanterne, så arbejde uden om tælleren kan ses.
const medOpslagstaeller = (m: Model) => {
  const n = { v: 0 };
  const px = <T extends object>(o: T): T => new Proxy(o, { get(mål, k, r) { n.v++; return Reflect.get(mål, k, r); } });
  const model = { ...m, indexes: { ...m.indexes, parentsByChild: px(m.indexes.parentsByChild), childrenByUnion: px(m.indexes.childrenByUnion) } } as Model;
  return { model, n };
};

describe('budget', () => {
  test('lavt budget før navigation: null', () => {
    expect(findVej(bygFamilie(), fra(fam, 'hans'), 'kirsten', { budget: 3 })).toBeNull();
  });
  test('kæden restFra → findVej(budget: 0) efter en mellemlanding giver samme restvej', () => {
    const m = bygFamilie();
    const t0 = fra(m, 'hans');
    const v = findVej(m, t0, 'kirsten')!;
    const t1 = v.trin[0].efter;
    const rest = restFra(v, t1)!;
    const v2 = findVej(m, t1, 'kirsten', { rest, budget: 0 })!;
    expect(v2.trin).toEqual(v.trin.slice(1));
    expect(v2.personer).toEqual(rest.personer);
    expect(restFra(v2, t1)).toEqual(rest);
  });
  test('lavt budget efter en mellemlanding (kold cache): resten', () => {
    const t0 = fra(fam, 'hans');
    const v = findVej(fam, t0, 'kirsten')!;
    const t1 = v.trin[0].efter;
    const rest = restFra(v, t1)!;
    expect(findVej(bygFamilie(), t1, 'kirsten', { rest, budget: 5 })!.trin).toEqual(v.trin.slice(1));
  });
  test('lavt og derefter normalt budget med samme cache: normalt resultat', () => {
    for (const lavt of [1, 4, 9, 16, 30]) {
      const m = bygFamilie();
      const t = fra(m, 'hans');
      findVej(m, t, 'kirsten', { budget: lavt });
      findVej(m, t, 'gudrun', { budget: lavt });
      expect(findVej(m, t, 'kirsten')).toEqual(findVej(bygFamilie(), t, 'kirsten'));
      expect(findVej(m, t, 'gudrun')).toEqual(findVej(bygFamilie(), t, 'gudrun'));
    }
  });
  test('tæt anetab over 12 generationer: resultat eller null; arbejdet holdes inden for budgettet (kold cache)', () => {
    const ps: AppPerson[] = [];
    const fams: Fam[] = [];
    for (let g = 0; g <= 12; g++) {
      ps.push(mk(`m${g}`, `Mogens ${g}`, 1000 + 30 * g, 'mand'), mk(`k${g}`, `Karen ${g}`, 1001 + 30 * g, 'kvinde'));
      if (g < 12) fams.push({ id: `f${g}`, foraeldre: [`m${g}`, `k${g}`], boern: [`m${g + 1}`, `k${g + 1}`] });
    }
    const { model, n } = medOpslagstaeller(byg(ps, fams));
    const t: NavTilstand = { snapPath: Array.from({ length: 13 }, (_x, g) => `m${g}`), snapDepth: 12, foraeldreValg: {}, sporLinje: 'mand' };
    const tael = { n: 0, max: VEJ_BUDGET };
    const v = findVej(model, t, 'k0', { tael });
    expect(tael.n).toBeLessThanOrEqual(VEJ_BUDGET);
    expect(n.v).toBeLessThanOrEqual(10 * VEJ_BUDGET);
    // Stierne opregnes dovent, kortest først: grænsen nås, men den bedste fuldt simulerede vej gælder.
    expect(v).not.toBeNull();
    const slut = v!.trin[v!.trin.length - 1].efter;
    expect(slut.snapPath[slut.snapDepth]).toBe('k0');
  });
  test('hale-tung: ét søskendetrin udløser en dyb hale; arbejdet holdes inden for budgettet', () => {
    const ps: AppPerson[] = [mk('p', 'Poul Holm', 1600, 'mand'), mk('f', 'Frida Holm', 1630, 'kvinde'), mk('s', 'Svend Holm', 1632, 'mand')];
    const fams: Fam[] = [{ id: 'fp', foraeldre: ['p'], boern: ['f', 's'] }];
    const soenner: string[] = [];
    for (let i = 0; i < 50; i++) {
      const id = `s${i}`;
      soenner.push(id);
      ps.push(mk(id, `Søn ${i}`, 1660, 'mand'));
      const boern = Array.from({ length: 200 }, (_x, j) => `s${i}_${j}`);
      boern.forEach((b) => ps.push(mk(b, `Barn ${b}`, 1690)));
      fams.push({ id: `f${id}`, foraeldre: [id], boern });
    }
    fams.push({ id: 'fs', foraeldre: ['s'], boern: soenner });
    const t: NavTilstand = { snapPath: ['p', 'f'], snapDepth: 1, foraeldreValg: {}, sporLinje: 'mand' };
    // Efterkommerdybden er rutens uafhængige forberedelse og tæller ikke: vejen er ét højre, også med lavt budget.
    const tael = { n: 0, max: 300 };
    expect(handlinger(findVej(byg(ps, fams), t, 's', { tael }))).toEqual([RIGHT]);
    expect(tael.n).toBeLessThanOrEqual(300);
  });
  test('stor børnegruppe på tværs af udgaver: bogens orden beregnes én gang; resultatet afhænger ikke af cachen', () => {
    const ps: AppPerson[] = [mk('p', 'Poul Holm', 1600, 'mand')];
    const boern = Array.from({ length: 1000 }, (_x, i) => `c${i}`);
    boern.forEach((b, i) => ps.push(mk(b, `Barn ${i}`, 1630 + (i % 40))));
    let opslag = 0;
    const bygStor = (): Model => {
      const base = byg(ps, [{ id: 'fp', foraeldre: ['p'], boern }]);
      const bogNr = Object.fromEntries(boern.map((b, i) => [b, [{ sourceId: i % 2 ? '1' : '2', linje: 'I', nr: i + 2, nrLabel: null }]]));
      const bogNrBy = new Proxy(bogNr, { get(mål, k, r) { opslag++; return Reflect.get(mål, k, r); } });
      return { ...base, bogNrBy, udgaver: [{ sourceId: '2', label: 'DAA 2018-20', aar: 2018 }, { sourceId: '1', label: 'DAA 1939', aar: 1939 }] };
    };
    const t: NavTilstand = { snapPath: ['p', 'c0'], snapDepth: 1, foraeldreValg: {}, sporLinje: 'mand' };
    const m = bygStor();
    const v = findVej(m, t, 'c999')!;
    expect(v).not.toBeNull();
    expect(v.trin.every((x) => x.handling.type === 'left' || x.handling.type === 'right')).toBe(true);
    const slut = v.trin[v.trin.length - 1].efter;
    expect(slut.snapPath[slut.snapDepth]).toBe('c999');
    const foer = opslag;
    expect(findVej(m, t, 'c999')).toEqual(v);
    expect(opslag).toBe(foer); // varm: rækkefølgen er gemt pr. model.indexes
    // Lavt budget: samme svar kold og varm.
    expect(findVej(bygStor(), t, 'c999', { budget: 300 })).toBeNull();
    expect(findVej(m, t, 'c999', { budget: 300 })).toBeNull();
  });
});

// ~6.600 opdigtede personer: Stamfar g0_0; hver mand i led 0-6 har en indgiftet hustru, tre sønner og to døtre
// (fødselsorden søn 0, datter, søn 1, søn 2, yngste datter). Led 7 er blade.
const bygStorSlaegt = (): Model => {
  const ps: AppPerson[] = [];
  const fams: Fam[] = [];
  let led = ['g0_0'];
  ps.push(mk('g0_0', 'Stamfar', 1500, 'mand'));
  for (let g = 0; g < 7; g++) {
    const naeste: string[] = [];
    led.forEach((far, i) => {
      const hustru = `w_${far}`;
      const [datter, datter2] = [`d_${far}`, `e_${far}`];
      const soenner = [0, 1, 2].map((k) => `g${g + 1}_${i * 3 + k}`);
      ps.push(mk(hustru, `Hustru ${far}`, 1502 + 30 * g, 'kvinde'), mk(datter, `Datter ${far}`, 1531 + 30 * g, 'kvinde'),
        mk(datter2, `Yngste ${far}`, 1535 + 30 * g, 'kvinde'));
      soenner.forEach((s, k) => ps.push(mk(s, `Søn ${s}`, 1530 + 30 * g + 2 * k, 'mand')));
      fams.push({ id: `f_${far}`, foraeldre: [far, hustru], boern: [...soenner, datter, datter2] });
      naeste.push(...soenner);
    });
    led = naeste;
  }
  return byg(ps, fams);
};

describe('budget tæller søgning, ikke forberedelse (fix runde 1)', () => {
  test('kold cache, stor slægt: blad → blad på tværs af grene giver en vej inden for budgettet', () => {
    const m = bygStorSlaegt();
    expect(m.persons.length).toBeGreaterThan(6500);
    const t = fra(m, 'g7_0');
    const tael = { n: 0, max: VEJ_BUDGET };
    const v = findVej(m, t, 'g7_2186', { tael });
    expect(v).not.toBeNull();
    const slut = v!.trin[v!.trin.length - 1].efter;
    expect(slut.snapPath[slut.snapDepth]).toBe('g7_2186');
    expect(tael.n).toBeLessThanOrEqual(VEJ_BUDGET);
    // Første og andet kald (kold og varm cache) giver samme vej.
    expect(findVej(m, t, 'g7_2186')).toEqual(v);
  });
  test('samme svar med kold og varm cache for ethvert budget', () => {
    const t = fra(fam, 'hans');
    for (const me of ['kirsten', 'gudrun', 'mads']) {
      const varm = bygFamilie();
      findVej(varm, t, me); // varmer dine opstigninger, bogens orden og haler
      for (let b = 0; b <= 80; b++) {
        expect(findVej(varm, t, me, { budget: b })).toEqual(findVej(bygFamilie(), t, me, { budget: b }));
      }
    }
  });
  test('samme svar med kold og varm cache i den store slægt omkring grænsen (fuld søgning koster ~135)', () => {
    const t = fra(bygStorSlaegt(), 'g7_0');
    const varm = bygStorSlaegt();
    findVej(varm, t, 'g7_2186');
    const svar = new Set<string>();
    for (const b of [20, 60, 100, 120, 130, 140]) {
      const v = findVej(varm, t, 'g7_2186', { budget: b });
      expect(v).toEqual(findVej(bygStorSlaegt(), t, 'g7_2186', { budget: b }));
      svar.add(v ? 'vej' : 'null');
    }
    expect(svar).toEqual(new Set(['null', 'vej'])); // sweepet krydser grænsen
  });
});

// Pillen og den røde streg (#715): samme vej bærer begge.
describe('ruteTekst', () => {
  const t0 = fra(bygSpor(), '10');
  const trinAf = (...hs: Handling[]): VejTrin[] => hs.map((handling) => ({ handling, efter: t0 }));
  test.each<[Handling[], string]>([
    [[DOWN, DOWN], '2 ned til dig'],
    [[UP, UP], '2 op til dig'],
    [[RIGHT], '1 til siden'],
    [[LEFT, LEFT], '2 til siden'],
    [[UP, RIGHT, DOWN], '1 op · 1 til siden · 1 ned'],
    [[UP, LEFT], '1 op · 1 til siden'],
    [[DOWN, DOWN, RIGHT], '2 ned · 1 til siden'],
    [[DOWN, LEFT, RIGHT, DOWN], '1 ned · 2 til siden · 1 ned'],
    [[], ''],
  ])('%j → %s', (hs, tekst) => {
    expect(ruteTekst(bygSpor(), t0, trinAf(...hs))).toBe(tekst);
  });

  // Barn med far, tre mødre og en forælder uden kendt køn.
  const bygSider = (): Model => byg(
    [mk('karl', 'Karl Holm', 1600, 'mand'), mk('anna', 'Anna Dal', 1602, 'kvinde'), mk('berit', 'Berit Dal', 1604, 'kvinde'),
      mk('else', 'Else Brun', 1606, 'kvinde'), mk('xu', 'Xenia Ukendt', 1608), mk('barn', 'Barn Holm', 1630, 'mand')],
    [{ id: 'f1', foraeldre: ['karl', 'anna', 'berit', 'else', 'xu'], boern: ['barn'] }],
  );
  test('skift først: rolle og navn; flere sider med samme rolle får position', () => {
    const m = bygSider();
    const t = fra(m, 'barn');
    expect(t.snapPath).toEqual(['karl', 'barn']);
    const v = findVej(m, t, 'else')!;
    expect(ruteTekst(m, t, v.trin)).toBe('Vælg mor · Anna Dal, 2 af 5');
    const fraBerit = fra(m, 'barn', { barn: 'berit' });
    expect(ruteTekst(m, fraBerit, findVej(m, fraBerit, 'else')!.trin)).toBe('Vælg mor · Else Brun, 4 af 5');
  });
  test('far, to mødre: pillen tæller blandt alle sider som forælderkortet (#715)', () => {
    const m = byg(
      [mk('far', 'Far Holm', 1600, 'mand'), mk('ida', 'Ida Lindeborg', 1602, 'kvinde'), mk('sofie', 'Else Brun', 1606, 'kvinde'),
        mk('barn', 'Barn Holm', 1630, 'mand')],
      [{ id: 'f1', foraeldre: ['far', 'ida', 'sofie'], boern: ['barn'] }],
    );
    const t = fra(m, 'barn', { barn: 'ida' });
    expect(ruteTekst(m, t, findVej(m, t, 'sofie')!.trin)).toBe('Vælg mor · Else Brun, 3 af 3');
  });
  test('far, og forælder uden kendt køn', () => {
    const m = bygSider();
    const fraAnna = fra(m, 'barn', { barn: 'anna' });
    expect(ruteTekst(m, fraAnna, findVej(m, fraAnna, 'karl')!.trin)).toBe('Vælg far · Karl Holm');
    const fraElse = fra(m, 'barn', { barn: 'else' });
    expect(ruteTekst(m, fraElse, findVej(m, fraElse, 'xu')!.trin)).toBe('Vælg forælder · Xenia Ukendt');
  });
  test('skift højere oppe er et løb for sig og tæller ikke som »til siden«', () => {
    const t = fra(fam, 'hans');
    const v = findVej(fam, t, 'gudrun')!;
    expect(ruteTekst(fam, t, v.trin)).toBe('2 op · vælg mor · 1 op');
  });
});

describe('vejTilMig', () => {
  test('skift først: pil mod den side, forælderen står på, og målforælderen', () => {
    const t = fra(fam, 'hans');
    expect(vejTilMig(fam, t, 'kirsten')).toMatchObject({
      status: 'vej', pil: '▸', tekst: 'Vælg mor · Ida Vang', maalForaelder: 'ida',
    });
    const iMor = anvendHandling(fam, t, skift('hans', 'ida'))!;
    expect(vejTilMig(fam, iMor, 'jens')).toMatchObject({ status: 'vej', pil: '◂', tekst: 'Vælg far · Jens Holm', maalForaelder: 'jens' });
  });
  test('uden skift: pil efter første handling, ingen målforælder', () => {
    const m = bygSpor();
    expect(vejTilMig(m, fra(m, '30'), '31')).toMatchObject({ status: 'vej', pil: '▲', tekst: '1 op · 1 til siden · 1 ned', maalForaelder: null });
    expect(vejTilMig(m, fra(m, '10'), '31')).toMatchObject({ pil: '▼', tekst: '2 ned til dig' });
    expect(vejTilMig(m, fra(m, '20'), '22')).toMatchObject({ pil: '◂', tekst: '1 til siden' });
    expect(vejTilMig(m, fra(m, '22'), '20')).toMatchObject({ pil: '▸' });
  });
  test('fremme og ingen vej', () => {
    const m = bygSpor();
    expect(vejTilMig(m, fra(m, '20'), '20')).toEqual({ status: 'fremme' });
    const alene = byg([mk('1', 'A', 1700), mk('2', 'B', 1730), mk('9', 'Fremmed', 1720)], [{ id: 'u', foraeldre: ['1'], boern: ['2'] }]);
    expect(vejTilMig(alene, fra(alene, '1'), '9')).toEqual({ status: 'ingen' });
    expect(vejTilMig(alene, fra(alene, '1'), 'ukendt')).toEqual({ status: 'ingen' });
  });
  test('en gemt rest beholdes (samme vej)', () => {
    const t = fra(fam, 'hans');
    const v = findVej(fam, t, 'kirsten')!;
    const t2 = v.trin[0].efter;
    const rest = restFra(v, t2)!;
    expect(vejTilMig(fam, t2, 'kirsten', rest)).toMatchObject({ status: 'vej', tekst: '1 op · 1 til siden · 1 ned' });
  });
});

// Wayfinder-fixturen fra de gamle selektortests: 1 ┬ 2 ┬ 4 / │ └ 7 / └ 3 ── 5 (6 = isoleret, egen rod).
describe('vej til mig i Spor (de gamle wayToMe/routeToMe-scenarier)', () => {
  const wm = byg(
    [mk('1', 'Rod Reventlow', 1644), mk('2', 'Andet led A', 1670), mk('3', 'Andet led B', 1672), mk('4', 'Tredje led A', 1700),
      mk('7', 'Tredje led B', 1702), mk('5', 'Tredje led C', 1704), mk('6', 'Fremmed slægt', 1680)],
    [{ id: 'u1', foraeldre: ['1'], boern: ['2', '3'] }, { id: 'u2', foraeldre: ['2'], boern: ['4', '7'] },
      { id: 'u3', foraeldre: ['3'], boern: ['5'] }],
  );
  test.each<[string, string, string, Handling[], string]>([
    ['mig er ane til fokus', '4', '1', [UP, UP], '▲'],
    ['fætter: op, højre, ned', '4', '5', [UP, RIGHT, DOWN], '▲'],
    ['førstefødt-efterkommer', '1', '4', [DOWN, DOWN], '▼'],
    ['efterkommer uden for førstefødt-halen', '1', '7', [DOWN, DOWN, RIGHT], '▼'],
    ['søskendeskift mod tidligere-født', '3', '2', [LEFT], '◂'],
    ['under ikke-førstefødt gren, dybere end halen', '1', '5', [DOWN, RIGHT, DOWN], '▼'],
  ])('%s', (_n, fokus, me, hs, pil) => {
    const t = fra(wm, fokus);
    expect(handlinger(findVej(wm, t, me))).toEqual(hs);
    expect(vejTilMig(wm, t, me)).toMatchObject({ status: 'vej', pil });
  });
  test('fokus er dig: fremme; uden fælles ane eller ukendt: ingen vej', () => {
    expect(vejTilMig(wm, fra(wm, '4'), '4')).toEqual({ status: 'fremme' });
    expect(vejTilMig(wm, fra(wm, '4'), '6')).toEqual({ status: 'ingen' });
    expect(vejTilMig(wm, fra(wm, '4'), 'ukendt')).toEqual({ status: 'ingen' });
  });
  test('mig ligger på stien under fokus (scrollet op): ren lodret', () => {
    const t: NavTilstand = { snapPath: ['1', '3', '5'], snapDepth: 0, foraeldreValg: {}, sporLinje: 'mand' };
    expect(handlinger(findVej(wm, t, '5'))).toEqual([DOWN, DOWN]);
    expect(vejTilMig(wm, t, '5')).toMatchObject({ tekst: '2 ned til dig' });
  });
  test('ane til mig → kun ned; fætter går op, til siden og ned', () => {
    expect(vejTilMig(wm, fra(wm, '1'), '4')).toMatchObject({ tekst: '2 ned til dig' });
    expect(vejTilMig(wm, fra(wm, '4'), '5')).toMatchObject({ tekst: '1 op · 1 til siden · 1 ned' });
  });
});

describe('vejRute', () => {
  const rute =(m: Model, t: NavTilstand, me: string) => vejRute(m, t, findVej(m, t, me)!);
  test('skift lige over fokus: intet lodret over fokus, skiftet markeres i rækken over', () => {
    const t = fra(fam, 'hans'); // [olav, karl, jens, hans], dybde 3
    expect(rute(fam, t, 'kirsten')).toEqual({
      lodret: [], skraa: null, fortsaetter: null,
      skift: { d: 2, maalForaelder: 'ida', rolle: 'mor', side: 'hoejre' },
    });
  });
  test('skiftet mod far står til venstre', () => {
    const iMor = anvendHandling(fam, fra(fam, 'hans'), skift('hans', 'ida'))!;
    expect(rute(fam, iMor, 'jens').skift).toEqual({ d: iMor.snapDepth - 1, maalForaelder: 'jens', rolle: 'far', side: 'venstre' });
  });
  test('skift højere oppe: lodret til skiftet, og den fravalgte kant er ikke rød', () => {
    const t = fra(fam, 'hans');
    expect(rute(fam, t, 'gudrun')).toEqual({
      lodret: [1, 2], skraa: null, fortsaetter: null,
      skift: { d: 0, maalForaelder: 'gudrun', rolle: 'mor', side: 'hoejre' },
    });
  });
  test('uden skift: som den gamle faldlinje', () => {
    const m = bygSpor();
    const p = fra(m, '10'); // ['10','20','31']
    expect(rute(m, p, '30')).toEqual({ lodret: [], skraa: { gap: 0, fra: 1, til: 0 }, fortsaetter: { d: 1, idx: 0 }, skift: null });
    const q = fra(m, '30'); // ['10','22','30','32'], dybde 2
    expect(rute(m, q, '31')).toEqual({ lodret: [0, 1], skraa: { gap: 0, fra: 0, til: 1 }, fortsaetter: { d: 1, idx: 1 }, skift: null });
    expect(rute(m, { ...p, snapDepth: 2 }, '10')).toEqual({ lodret: [0, 1], skraa: null, fortsaetter: null, skift: null });
    expect(rute(m, p, '31')).toEqual({ lodret: [0, 1], skraa: null, fortsaetter: null, skift: null });
  });
  test('fokus er dig: tom rute', () => {
    const m = bygSpor();
    expect(rute(m, fra(m, '30'), '30')).toEqual({ lodret: [], skraa: null, fortsaetter: null, skift: null });
  });
});

test('mandslinjens budgetforbrug er uændret', () => {
  const m = bygFamilie();
  const tael = { n: 0, max: VEJ_BUDGET };
  findVej(m, fra(m, 'hans'), 'ingrid', { tael });
  expect(tael.n).toBe(55); // målt før linjevalget kom til
});
