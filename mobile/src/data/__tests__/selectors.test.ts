import { buildBidirectionalColumns, buildModel } from '@daa/core';
import { buildSearch, buildSnapPath, childrenOf, parentsOf, siblingsOf, searchPool, treeFocusA } from '../selectors';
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
    const r = buildSnapPath(model, '3', '1', 'mand');
    // 3's forælder er 1 → up=[1,3]; 3 har ingen børn → path=[1,3], depth=1 (fokus=3)
    expect(r.path).toEqual(['1', '3']);
    expect(r.depth).toBe(1);
  });
  test('fra roden: depth 0 + ned ad første barn', () => {
    const r = buildSnapPath(model, '1', '1', 'mand');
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
    expect(buildSnapPath(m, '1', null, 'mand').path).toEqual(['1', '2']);
  });
});
