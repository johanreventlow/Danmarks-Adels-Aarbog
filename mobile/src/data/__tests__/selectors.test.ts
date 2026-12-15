import { buildBidirectionalColumns, buildModel } from '@daa/core';
import { buildSearch, buildSnapPath, childrenOf, parentsOf, routeToMe, ruteTekst, siblingsOf, searchPool, treeFocusA, wayToMe } from '../selectors';
import type { AppPerson, Db } from '../types';
import type { SearchItem } from '../selectors';

// NB: initialOf bruger efternavn (sidst token) — testfixture bruger Æbeltoft som efternavn
// for at POOL-grupperne reelt inkluderer 'Æ' sidst i dansk orden (brief antog fornavn-gruppering).
const POOL: SearchItem[] = [
  { id: '1', name: 'Conrad Reventlow', years: '1644–1708', born: 1644 },
  { id: '2', name: 'Anne Reventlow', years: '1680–1740', born: 1680 },
  { id: '3', name: 'Ingrid Æbeltoft', years: '1600–1650', born: 1600 },
];

test('searchPool: query filtrerer på navn (case-insensitiv)', () => {
  const r = searchPool(POOL, { query: 'anne', sort: 'alpha', activeLetter: null });
  expect(r.matches.map((m) => m.id)).toEqual(['2']);
});

test('searchPool: born-sort sorterer på fødeår, alfabet-bar skjult', () => {
  const r = searchPool(POOL, { query: '', sort: 'born', activeLetter: null });
  expect(r.matches.map((m) => m.born)).toEqual([1600, 1644, 1680]);
  expect(r.showLetters).toBe(false);
});

test('searchPool: dansk alfabet — Æ sidst i grupper', () => {
  const r = searchPool(POOL, { query: '', sort: 'alpha', activeLetter: null });
  expect(r.groups[r.groups.length - 1].letter).toBe('Æ');
});

test('buildSearch-wrapper giver samme matches som searchPool på model.persons', () => {
  const model = { persons: [{ id: '9', name: 'Test Person', years: '1700', born: 1700 }] } as never;
  const viaWrapper = buildSearch(model, { query: '', sort: 'alpha', activeLetter: null });
  const viaPool = searchPool([{ id: '9', name: 'Test Person', years: '1700', born: 1700 }],
    { query: '', sort: 'alpha', activeLetter: null });
  expect(viaWrapper.matches).toEqual(viaPool.matches);
});

const mk = (id: string, name: string, born: number | null = null): AppPerson => ({
  id,
  name,
  born,
  died: null,
  years: born ? `* ${born}` : '',
  title: '',
  bio: '',
  privat: false,
});

const db: Db = {
  persons: [
    mk('1', 'Conrad Reventlow', 1644),
    mk('2', 'Anne Ahlefeldt', 1650),
    mk('3', 'Bent Østergaard', 1670),
    mk('4', 'Åse Bang', 1700),
  ],
  unions: [{ id: 'f1', p1: '1', p2: '2', p2_name: null, year: null }],
  parentChild: [
    { child: '3', parent: '1', union: 'f1' },
    { child: '4', parent: '1', union: 'f1' },
  ],
};
const model = buildModel(db);

describe('buildSearch — §9.1 alfabet-hop', () => {
  test('alfabetisk uden query: bygger forekommende bogstaver i dansk orden (Å sidst)', () => {
    const r = buildSearch(model, { query: '', sort: 'alpha', activeLetter: null });
    // efternavne: Reventlow(R), Ahlefeldt(A), Østergaard(Ø), Bang(B)
    expect(r.showLetters).toBe(true);
    expect(r.letters.map((l) => l.label)).toEqual(['Alle', 'A', 'B', 'R', 'Ø']);
  });

  test('grupper har sticky-bogstaver i dansk orden', () => {
    const r = buildSearch(model, { query: '', sort: 'alpha', activeLetter: null });
    expect(r.groups.map((g) => g.letter)).toEqual(['A', 'B', 'R', 'Ø']);
  });

  test('activeLetter filtrerer på efternavns-initial', () => {
    const r = buildSearch(model, { query: '', sort: 'alpha', activeLetter: 'Ø' });
    expect(r.matches.map((m) => m.name)).toEqual(['Bent Østergaard']);
  });

  test('fødeår-sort skjuler alfabet-bar og sorterer efter born', () => {
    const r = buildSearch(model, { query: '', sort: 'born', activeLetter: null });
    expect(r.showLetters).toBe(false);
    expect(r.groups).toEqual([]);
    expect(r.matches.map((m) => m.born)).toEqual([1644, 1650, 1670, 1700]);
  });

  test('query skjuler alfabet-bar og filtrerer på navn', () => {
    const r = buildSearch(model, { query: 'reven', sort: 'alpha', activeLetter: null });
    expect(r.showLetters).toBe(false);
    expect(r.matches.map((m) => m.name)).toEqual(['Conrad Reventlow']);
  });
});

describe('treeFocusA — variant A fokus', () => {
  test('søskende = forælderens børn; børn = fokus-personens børn', () => {
    const v = treeFocusA(model, '3');
    expect(v.parent?.id).toBe('1');
    expect(v.siblings.map((s) => s.id).sort()).toEqual(['3', '4']);
  });

  test('rod uden forælder: kun personen selv som "søskende"', () => {
    const v = treeFocusA(model, '1');
    expect(v.parent).toBeNull();
    expect(v.siblings.map((s) => s.id)).toEqual(['1']);
  });
});

describe('buildSnapPath — variant C lodret linje', () => {
  test('aner-til-fokus + første-barn-hale; depth peger på fokus', () => {
    const r = buildSnapPath(model, '3', '1');
    // 3's forælder er 1 → up=[1,3]; 3 har ingen børn → path=[1,3], depth=1 (fokus=3)
    expect(r.path).toEqual(['1', '3']);
    expect(r.depth).toBe(1);
  });
  test('fra roden: depth 0 + ned ad første barn', () => {
    const r = buildSnapPath(model, '1', '1');
    expect(r.depth).toBe(0);
    expect(r.path[0]).toBe('1');
    expect(r.path[1]).toBe('3'); // første barn
  });
});

// Kernen (buildBidirectionalColumns) bor i @daa/core; her testes MOBILENS traverse-injektion
// (childrenOf via childrenByUnion, parentsOf via parentsByChild) — de rene kerne-scenarier
// dækkes af packages/core/src/__tests__/tree.test.ts.
describe('buildBidirectionalColumns — variant B med mobilens childrenOf/parentsOf', () => {
  test('anker med børn, ingen forældre: [Fokus, Børn]', () => {
    const cols = buildBidirectionalColumns(model, '1', [], [], childrenOf, parentsOf);
    expect(cols.map((c) => c.key)).toEqual(['anchor:0', 'descendant:1']);
    expect(cols[1].label).toBe('Børn');
    expect(cols[1].people.map((p) => p.id).sort()).toEqual(['3', '4']);
    expect(cols[1].selectedId).toBeNull();
  });
  test('anker med forælder, ingen børn: [Forældre, Fokus]', () => {
    const cols = buildBidirectionalColumns(model, '3', [], [], childrenOf, parentsOf);
    expect(cols.map((c) => c.key)).toEqual(['ancestor:1', 'anchor:0']);
    expect(cols[0].label).toBe('Forældre');
    expect(cols[0].people.map((p) => p.id)).toEqual(['1']);
  });
  test('efterkommer-drill markerer selected + stopper ved barnløs', () => {
    const cols = buildBidirectionalColumns(model, '1', [], ['3'], childrenOf, parentsOf);
    expect(cols.find((c) => c.key === 'descendant:1')!.selectedId).toBe('3');
    expect(cols.some((c) => c.key === 'descendant:2')).toBe(false); // 3 er barnløs
  });
  test('kolonne-keys er kollisionsfri', () => {
    const cols = buildBidirectionalColumns(model, '1', [], ['3'], childrenOf, parentsOf);
    const keys = cols.map((c) => c.key);
    expect(new Set(keys).size).toBe(keys.length);
  });
});

// Wayfinder-fixture: 1 ┬ 2 ┬ 4
//                     │   └ 7
//                     └ 3 ── 5      (6 = isoleret, egen rod)
const wayDb: Db = {
  persons: [
    mk('1', 'Rod Reventlow', 1644),
    mk('2', 'Andet led A', 1670),
    mk('3', 'Andet led B', 1672),
    mk('4', 'Tredje led A', 1700),
    mk('7', 'Tredje led B', 1702),
    mk('5', 'Tredje led C', 1704),
    mk('6', 'Fremmed slægt', 1680),
  ],
  unions: [{ id: 'u1', p1: '1', p2: null, p2_name: null, year: null }],
  parentChild: [
    { child: '2', parent: '1', union: 'u1' },
    { child: '3', parent: '1', union: 'u1' },
    { child: '4', parent: '2', union: 'u1' },
    { child: '7', parent: '2', union: 'u1' },
    { child: '5', parent: '3', union: 'u1' },
  ],
};
const wayModel = buildModel(wayDb);
// snapPath for fokus=4: anekæde [1,2,4] + tom hale → depth 2
const path124 = buildSnapPath(wayModel, '4', '1'); // { path:['1','2','4'], depth:2 }
// snapPath for fokus=1: [1] + førstefødt-hale [2,4] → depth 0
const path1 = buildSnapPath(wayModel, '1', '1');    // { path:['1','2','4'], depth:0 }

describe('wayToMe — vej til mig i Spor', () => {
  test('fokus == mig → arrived', () => {
    expect(wayToMe(wayModel, path124.path, path124.depth, '4')).toMatchObject({ step: 'arrived', remaining: 0 });
  });

  test('mig er ane til fokus → up, antal generationer', () => {
    expect(wayToMe(wayModel, path124.path, path124.depth, '1')).toMatchObject({ step: 'up', remaining: 2 });
  });

  test('mig er fætter (forgrening m. søskendeskift) → up først, 3 spring', () => {
    // fokus=4 (depth2), mig=5: op til depth1, skift 2→3 (right), ned til 5
    expect(wayToMe(wayModel, path124.path, path124.depth, '5')).toMatchObject({ step: 'up', remaining: 3 });
  });

  test('mig er førstefødt-efterkommer på linjen → down', () => {
    // fokus=1 (depth0), mig=4: ned, ned
    expect(wayToMe(wayModel, path1.path, path1.depth, '4')).toMatchObject({ step: 'down', remaining: 2 });
  });

  test('mig er efterkommer men ikke på førstefødt-hale → down først, søskende-trin tælles', () => {
    // fokus=1 (depth0), mig=7: ned (→2), ned (→førstefødt 4), right (4→7)
    expect(wayToMe(wayModel, path1.path, path1.depth, '7')).toMatchObject({ step: 'down', remaining: 3 });
  });

  test('mig uden fælles ane → null', () => {
    expect(wayToMe(wayModel, path124.path, path124.depth, '6')).toBeNull();
  });

  test('mig findes ikke i model → null', () => {
    expect(wayToMe(wayModel, path124.path, path124.depth, 'ukendt')).toBeNull();
  });

  test('mig kræver søskendeskift mod tidligere-født → left', () => {
    // fokus=3 (depth1, snapPath [1,3,5]), mig=2: søskendeskift 3→2 (tidligere-født) = left
    const path3 = buildSnapPath(wayModel, '3', '1');
    expect(wayToMe(wayModel, path3.path, path3.depth, '2')).toMatchObject({ step: 'left', remaining: 1 });
  });

  test('mig under ikke-førstefødt gren, dybere end synlig hale → down, 3', () => {
    // fokus=1 (depth0, hale [1,2,4]), mig=5 under søskende 3: ned, søskendeskift, ned
    expect(wayToMe(wayModel, path1.path, path1.depth, '5')).toMatchObject({ step: 'down', remaining: 3 });
  });
});

describe('ruteTekst — vejviser-pillen beskriver stryg i rækkefølge', () => {
  test.each([
    [['down', 'down'], '2 ned til dig'],
    [['up', 'up'], '2 op til dig'],
    [['right'], '1 til siden'],
    [['left', 'left'], '2 til siden'],
    [['up', 'right', 'down'], '1 op · 1 til siden · 1 ned'],
    [['up', 'left'], '1 op · 1 til siden'],
    [['down', 'down', 'right'], '2 ned · 1 til siden'],
    [['down', 'left', 'right', 'down'], '1 ned · 2 til siden · 1 ned'],
  ] as const)('%j → %s', (plan, tekst) => {
    expect(ruteTekst([...plan])).toBe(tekst);
  });

  test('wayToMe bærer teksten: fætter går op, til siden og ned (ikke gennem den fælles ane)', () => {
    expect(wayToMe(wayModel, path124.path, path124.depth, '5')).toMatchObject({ tekst: '1 op · 1 til siden · 1 ned' });
  });

  test('wayToMe: ane til mig → kun ned', () => {
    expect(wayToMe(wayModel, path1.path, path1.depth, '4')).toMatchObject({ tekst: '2 ned til dig' });
  });
});

describe('routeToMe — hele rute-planen til mig (rute-tegning)', () => {
  test('fokus == mig → tom plan', () => {
    expect(routeToMe(wayModel, path124.path, path124.depth, '4')).toEqual([]);
  });

  test('mig er ane → op, op', () => {
    expect(routeToMe(wayModel, path124.path, path124.depth, '1')).toEqual(['up', 'up']);
  });

  test('mig er fætter (forgrening) → op, højre, ned', () => {
    expect(routeToMe(wayModel, path124.path, path124.depth, '5')).toEqual(['up', 'right', 'down']);
  });

  test('mig er førstefødt-efterkommer → ned, ned', () => {
    expect(routeToMe(wayModel, path1.path, path1.depth, '4')).toEqual(['down', 'down']);
  });

  test('mig under ikke-førstefødt gren → ned, ned, højre', () => {
    expect(routeToMe(wayModel, path1.path, path1.depth, '7')).toEqual(['down', 'down', 'right']);
  });

  test('søskendeskift mod tidligere-født → left', () => {
    const path3 = buildSnapPath(wayModel, '3', '1');
    expect(routeToMe(wayModel, path3.path, path3.depth, '2')).toEqual(['left']);
  });

  test('mig uden fælles ane → null', () => {
    expect(routeToMe(wayModel, path124.path, path124.depth, '6')).toBeNull();
  });

  test('mig ligger på snapPath under fokus (scrollet op) → ren lodret, ingen falske søskendeskift', () => {
    // snapPath = mig's egen linje [1,3,5]; fokus=1 (depth0); mig=5 ligger på stien i dybde 2.
    // (3 er IKKE 1's førstefødte — gammel logik lagde fejlagtigt et søskendeskift ind.)
    expect(routeToMe(wayModel, ['1', '3', '5'], 0, '5')).toEqual(['down', 'down']);
  });
});

describe('childrenOf — samme barn i to ægteskaber (review 37 M4)', () => {
  const dupDb: Db = {
    persons: [mk('1', 'Forælder', 1600), mk('2', 'Barn A', 1630), mk('3', 'Barn B', 1632)],
    unions: [
      { id: 'u1', p1: '1', p2: null, p2_name: null, year: null },
      { id: 'u2', p1: '1', p2: null, p2_name: null, year: null },
    ],
    parentChild: [
      { child: '2', parent: '1', union: 'u1' },
      { child: '3', parent: '1', union: 'u1' },
      { child: '2', parent: '1', union: 'u2' },
    ],
  };
  const m = buildModel(dupDb);
  test('barnet optræder kun én gang, i førstegangs-rækkefølge', () => {
    expect(childrenOf(m, '1').map((c) => c.id)).toEqual(['2', '3']);
  });
  test('slægtsspor og søskende får ingen dubletter', () => {
    expect(siblingsOf(m, '2').map((c) => c.id)).toEqual(['2', '3']);
    expect(buildSnapPath(m, '1', null).path).toEqual(['1', '2']);
  });
});
