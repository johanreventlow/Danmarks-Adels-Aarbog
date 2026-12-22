import { groupSameAs, validateGroups, collapseSameAs } from '../collapseSameAs';
import { buildModel } from '../buildModel';
import { computeRelationship } from '../relationship';
import { aarSpaend, fmtYears, parseYear } from '../fields';
import type { Db, AppPerson } from '../types';

const known = (...ids: string[]) => new Set(ids);

const P = (id: string, o: Partial<AppPerson> = {}): AppPerson => ({
  id,
  name: id,
  born: null,
  died: null,
  years: '',
  title: '',
  bio: '',
  privat: false,
  ...o,
});
const db = (persons: AppPerson[], parentChild: Db['parentChild']): Db => ({ persons, unions: [], parentChild });

describe('groupSameAs', () => {
  it('par: objekt = kanonisk', () => {
    const { groups, quarantined } = groupSameAs([{ alias: 'A', canonical: 'B' }], known('A', 'B'));
    expect(quarantined).toEqual([]);
    expect([...groups.entries()]).toEqual([['B', expect.arrayContaining(['A', 'B'])]]);
  });
  it('kæde A→B, B→C → C kanonisk', () => {
    const { groups } = groupSameAs(
      [
        { alias: 'A', canonical: 'B' },
        { alias: 'B', canonical: 'C' },
      ],
      known('A', 'B', 'C'),
    );
    expect([...groups.keys()]).toEqual(['C']);
    expect(groups.get('C')!.sort()).toEqual(['A', 'B', 'C']);
  });
  it('tvetydig sink A→B, A→C → karantæne', () => {
    const { groups, quarantined } = groupSameAs(
      [
        { alias: 'A', canonical: 'B' },
        { alias: 'A', canonical: 'C' },
      ],
      known('A', 'B', 'C'),
    );
    expect(groups.size).toBe(0);
    expect(quarantined[0].reason).toMatch(/sink/i);
  });
  it('retnings-cyklus A→B, B→A → karantæne', () => {
    const { groups, quarantined } = groupSameAs(
      [
        { alias: 'A', canonical: 'B' },
        { alias: 'B', canonical: 'A' },
      ],
      known('A', 'B'),
    );
    expect(groups.size).toBe(0);
    expect(quarantined[0].reason).toMatch(/sink|cyklus/i);
  });
  it('ufuldstændig komponent (endpoint mangler) → karantæne', () => {
    const { groups, quarantined } = groupSameAs([{ alias: 'A', canonical: 'B' }], known('B'));
    expect(groups.size).toBe(0);
    expect(quarantined[0].reason).toMatch(/ufuldstændig|mangler/i);
  });
  it('duplikerede kanter normaliseres', () => {
    const { groups } = groupSameAs(
      [
        { alias: 'A', canonical: 'B' },
        { alias: 'A', canonical: 'B' },
      ],
      known('A', 'B'),
    );
    expect(groups.get('B')!.sort()).toEqual(['A', 'B']);
  });
});

describe('validateGroups', () => {
  it('Conrad: tomt + ikke-tomt forældre-sæt → accepteret', () => {
    const g = new Map([['V1', ['III58', 'V1']]]);
    const d = db([P('III58'), P('V1'), P('far')], [{ child: 'III58', parent: 'far', union: 'f1' }]);
    const { accepted, quarantined } = validateGroups(g, d);
    expect(quarantined).toEqual([]);
    expect(accepted.has('V1')).toBe(true);
  });
  it('konkurrerende ikke-tomme forældre → karantæne', () => {
    const g = new Map([['B', ['A', 'B']]]);
    const d = db(
      [P('A'), P('B'), P('p1'), P('p2')],
      [
        { child: 'A', parent: 'p1', union: 'f1' },
        { child: 'B', parent: 'p2', union: 'f2' },
      ],
    );
    const { accepted, quarantined } = validateGroups(g, d);
    expect(accepted.size).toBe(0);
    expect(quarantined[0].reason).toMatch(/konkurrerende forældre/i);
  });
  it('selv-forælder efter merge → karantæne', () => {
    const g = new Map([['B', ['A', 'B']]]);
    const d = db([P('A'), P('B')], [{ child: 'A', parent: 'B', union: 'f1' }]); // A barn af B; A=B → selv-forælder
    const { accepted, quarantined } = validateGroups(g, d);
    expect(accepted.size).toBe(0);
    expect(quarantined[0].reason).toMatch(/selv/i);
  });
  it('global cyklus via uberørt node → karantæne', () => {
    // X barn af Y; Y barn af B; A barn af X; A=B (merge) → B er ane til sig selv gennem X,Y
    const g = new Map([['B', ['A', 'B']]]);
    const d = db(
      [P('A'), P('B'), P('X'), P('Y')],
      [
        { child: 'X', parent: 'Y', union: 'f1' },
        { child: 'Y', parent: 'B', union: 'f2' },
        { child: 'A', parent: 'X', union: 'f3' },
      ],
    );
    const { accepted, quarantined } = validateGroups(g, d);
    expect(accepted.size).toBe(0);
    expect(quarantined[0].reason).toMatch(/cyklus/i);
  });
  it('kendt-forskelligt køn → karantæne', () => {
    const g = new Map([['B', ['A', 'B']]]);
    const d = db([P('A', { koen: 'mand' }), P('B', { koen: 'kvinde' })], []);
    const { quarantined } = validateGroups(g, d);
    expect(quarantined[0].reason).toMatch(/køn/i);
  });
  it('ikke-overlappende levetider → karantæne', () => {
    const g = new Map([['B', ['A', 'B']]]);
    const d = db([P('A', { born: 1600, died: 1650 }), P('B', { born: 1700, died: 1750 })], []);
    const { quarantined } = validateGroups(g, d);
    expect(quarantined[0].reason).toMatch(/levetid|vital/i);
  });
  // §6.5-hul (review-fund): kun fødselsår kendt (intet dødsår) → levetids-tjekket springes over,
  // men fødsler >80 år fra hinanden kan ikke være samme person.
  it('fødsler årtier fra hinanden uden dødsår → karantæne', () => {
    const g = new Map([['B', ['A', 'B']]]);
    const d = db([P('A', { born: 1644 }), P('B', { born: 1750 })], []);
    const { accepted, quarantined } = validateGroups(g, d);
    expect(accepted.size).toBe(0);
    expect(quarantined[0].reason).toMatch(/fødsler|vital/i);
  });
  // §6.1-hul (review-fund): to partnere i en union der kanoniserer til samme id → selv-ægtefælle.
  it('selv-ægtefælle efter merge → karantæne', () => {
    const g = new Map([['B', ['A', 'B']]]);
    const d: Db = {
      persons: [P('A'), P('B')],
      unions: [{ id: 'u1', p1: 'A', p2: 'B', p2_name: null, year: null }], // A gift med B; A=B → selv-ægtefælle
      parentChild: [],
    };
    const { accepted, quarantined } = validateGroups(g, d);
    expect(accepted.size).toBe(0);
    expect(quarantined[0].reason).toMatch(/ægtefælle/i);
  });
  // D1 (Codex-fund): en interagerende gruppe (P→Q) der selv rejektes (køn) må ikke maskere
  // konkurrerende forældre for en anden gruppe (A→B): A har forælder P, B har forælder Q. Hvis
  // P/Q optimistisk kanoniseres sammen ser A/B's forældre ens ud og A→B slipper igennem — men når
  // P→Q rejektes er P≠Q, så A→B har to forskellige forældre-familier og SKAL karantæneres.
  it('rejekteret forældre-gruppe maskerer ikke konkurrerende forældre (fixed-point)', () => {
    const g = new Map([
      ['B', ['A', 'B']],
      ['Q', ['P', 'Q']],
    ]);
    const d = db(
      [P('A'), P('B'), P('P', { koen: 'mand' }), P('Q', { koen: 'kvinde' })],
      [
        { child: 'A', parent: 'P', union: 'f1' },
        { child: 'B', parent: 'Q', union: 'f2' },
      ],
    );
    const { accepted, quarantined } = validateGroups(g, d);
    // Q rejektes (køn), OG B rejektes (konkurrerende forældre efter P/Q af-mergedes).
    expect(accepted.has('B')).toBe(false);
    expect(quarantined.some((q) => /konkurrerende forældre/i.test(q.reason))).toBe(true);
  });
});

describe('collapseSameAs (fuld)', () => {
  const ext = new Map([
    ['III58', { linje: 'III', nr: 58 }],
    ['V1', { linje: 'V', nr: 1 }],
    ['far', { linje: 'III', nr: 40 }],
  ]);
  it('Conrad: fletter datoer + arver forælder + mergedFrom + regen years', () => {
    const rawDb: Db = {
      persons: [
        P('III58', { name: 'Conrad', born: null }),
        P('V1', { name: 'Conrad de Reventlow', born: 1644, died: 1708 }),
        P('far', { name: 'Iwan' }),
      ],
      unions: [],
      parentChild: [{ child: 'III58', parent: 'far', union: 'f1' }],
    };
    const r = collapseSameAs(rawDb, [{ alias: 'III58', canonical: 'V1' }], ext);
    expect(r.canonicalIdById['III58']).toBe('V1');
    const v1 = r.db.persons.find((p) => p.id === 'V1')!;
    expect(v1.born).toBe(1644); // coalesce
    expect(v1.years).toContain('1644'); // regenereret
    expect(r.db.persons.some((p) => p.id === 'III58')).toBe(false); // foldet væk
    expect(r.db.parentChild.find((pc) => pc.child === 'V1')?.parent).toBe('far'); // arvet forælder
    expect(r.mergedFrom['V1']).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ linje: 'III', nr: 58 }),
        expect.objectContaining({ linje: 'V', nr: 1 }),
      ]),
    );
  });
  it('nr_label følger med i mergedFrom (»41b« for en foldet person)', () => {
    const rawDb: Db = { persons: [P('A'), P('B')], unions: [], parentChild: [] };
    const extL = new Map([
      ['A', { linje: 'II', nr: 41, nr_label: '41b' }],
      ['B', { linje: 'V', nr: 3 }],
    ]);
    const r = collapseSameAs(rawDb, [{ alias: 'A', canonical: 'B' }], extL);
    expect(r.mergedFrom['B']).toEqual(
      expect.arrayContaining([
        { personId: 'A', linje: 'II', nr: 41, nr_label: '41b' },
        { personId: 'B', linje: 'V', nr: 3, nr_label: null },
      ]),
    );
  });
  it('privat = OR', () => {
    const rawDb: Db = {
      persons: [P('A', { privat: false }), P('B', { privat: true })],
      unions: [],
      parentChild: [],
    };
    const r = collapseSameAs(rawDb, [{ alias: 'A', canonical: 'B' }], new Map());
    expect(r.db.persons.find((p) => p.id === 'B')!.privat).toBe(true);
  });
  it('bio = union, kanonisk først, dedup eksakte (spec §8)', () => {
    const rawDb: Db = {
      persons: [P('A', { bio: 'se linje V' }), P('B', { bio: 'fuld biografi' }), P('c', { bio: 'fuld biografi' })],
      unions: [],
      parentChild: [],
    };
    // A→B og c→B: kanonisk B's bio først, alias A's stub efter, c's dublet-bio fjernet.
    const r = collapseSameAs(rawDb, [{ alias: 'A', canonical: 'B' }, { alias: 'c', canonical: 'B' }], new Map());
    expect(r.db.persons.find((p) => p.id === 'B')!.bio).toBe('fuld biografi\n\nse linje V');
  });
  it('kant-dedup familie-bevidst: samme (forælder,barn,familie) → én; forskellig familie bevares', () => {
    const rawDb: Db = {
      persons: [P('A'), P('B'), P('c')],
      unions: [],
      parentChild: [
        { child: 'c', parent: 'A', union: 'f1' },
        { child: 'c', parent: 'B', union: 'f1' },
        { child: 'c', parent: 'B', union: 'f2' },
      ],
    };
    const r = collapseSameAs(rawDb, [{ alias: 'A', canonical: 'B' }], new Map());
    const cEdges = r.db.parentChild.filter((pc) => pc.child === 'c' && pc.parent === 'B');
    expect(cEdges.map((e) => e.union).sort()).toEqual(['f1', 'f2']); // f1 deduplikeret, f2 bevaret
  });
  // D2 (Codex-fund): når to parentChild-rækker kanoniserer til samme (forælder,barn,familie) med
  // forskellig konfidens, skal den STÆRKESTE overleve dedup — ikke first-wins (buildModel ser kun
  // den overlevende række og kan ikke genskabe den stærkere).
  it('kant-dedup beholder stærkeste konfidens ved kollision', () => {
    const rawDb: Db = {
      persons: [P('A'), P('B'), P('c')],
      unions: [],
      parentChild: [
        { child: 'c', parent: 'A', union: 'f1', konfidens: 'formodet' },
        { child: 'c', parent: 'B', union: 'f1', konfidens: 'sikker' },
      ],
    };
    const r = collapseSameAs(rawDb, [{ alias: 'A', canonical: 'B' }], new Map());
    const edges = r.db.parentChild.filter((pc) => pc.child === 'c' && pc.parent === 'B');
    expect(edges).toHaveLength(1);
    expect(edges[0].konfidens).toBe('sikker');
  });
  it('karantæneret gruppe foldes ikke (begge poster forbliver)', () => {
    const rawDb: Db = { persons: [P('A'), P('B'), P('C')], unions: [], parentChild: [] };
    const r = collapseSameAs(
      rawDb,
      [
        { alias: 'A', canonical: 'B' },
        { alias: 'A', canonical: 'C' },
      ],
      new Map(),
    );
    expect(r.db.persons.map((p) => p.id).sort()).toEqual(['A', 'B', 'C']);
    expect(r.quarantined.length).toBe(1);
  });
});

// Ende-til-ende: den projicerede graf gennem MOTOREN (buildModel → computeRelationship). Verificerer
// featurens FORMÅL ("er vi i familie?") — spec §10 relationship-regression + at den arvede forælder-
// kant overlever buildModel's umulig-forælder-guard med de regenererede år.
describe('collapse → buildModel → relationship (integration)', () => {
  // Conrad: alias A255 (III-58, har forælder 'far', ingen datoer) + kanonisk C392 (V-1, datoer,
  // ingen forælder). X nedstammer fra alias-siden, Y fra kanonisk-siden.
  const rawDb: Db = {
    persons: [
      P('A255'),
      P('C392', { born: 1644, died: 1708 }),
      P('far', { born: 1620, died: 1690 }),
      P('X'),
      P('Y'),
    ],
    unions: [
      { id: 'fFar', p1: 'far', p2: null, p2_name: null, year: null },
      { id: 'fA', p1: 'A255', p2: null, p2_name: null, year: null },
      { id: 'fC', p1: 'C392', p2: null, p2_name: null, year: null },
    ],
    parentChild: [
      { child: 'A255', parent: 'far', union: 'fFar' },
      { child: 'X', parent: 'A255', union: 'fA' },
      { child: 'Y', parent: 'C392', union: 'fC' },
    ],
  };
  const edges = [{ alias: 'A255', canonical: 'C392' }];

  it('UFOLDET: X og Y er disjunkte (ikke i familie)', () => {
    const model = buildModel(rawDb);
    expect(computeRelationship(model, 'X', 'Y').found).toBe(false);
  });

  it('FOLDET: X og Y bliver søskende via den samlede Conrad', () => {
    const model = buildModel(collapseSameAs(rawDb, edges, new Map()).db);
    const r = computeRelationship(model, 'X', 'Y');
    expect(r.found).toBe(true);
    expect(r.label).toBe('Søskende');
    expect(r.lcaId).toBe('C392'); // den ene, samlede Conrad — ikke to disjunkte
  });

  it('FOLDET: den arvede forælder-kant (255→far → 392→far) overlever buildModel-guarden', () => {
    const model = buildModel(collapseSameAs(rawDb, edges, new Map()).db);
    expect(model.indexes.parentsByChild['C392']).toContain('far'); // kant bevaret
    expect(model.byId['C392'].years).toContain('1644'); // regenererede år brugt af guarden
    expect(computeRelationship(model, 'C392', 'far').label).toBe('Forælder & barn');
  });
  // Regression (review-fund): cyklus-attribution må kun ramme grupper der faktisk ER i cyklussen.
  // Her skaber N's merge cyklussen P↔N; M er en accepteret gruppe på DFS-stakken FØR cyklussen,
  // men uden for den. Fejl-attribution over-karantænerer M (uskyldig gruppe foldes ikke). Fikset
  // søger kun cyklus-udsnittet, så KUN N karantæneres og M foldes korrekt. Projektionen forbliver
  // acyklisk under begge (restart-loopet fanger N), men M skal folde.
  it('cyklus-attribution over-karantænerer ikke en uskyldig gruppe uden for cyklussen', () => {
    const rawDb: Db = {
      persons: [P('a1'), P('M'), P('a2'), P('N'), P('P')],
      unions: [],
      parentChild: [
        { child: 'M', parent: 'P', union: 'f1' }, // M barn af P (M accepteret, uden for cyklus)
        { child: 'P', parent: 'N', union: 'f2' }, // P barn af N
        { child: 'a2', parent: 'P', union: 'f3' }, // a2 barn af P → N barn af P (lukker cyklus N↔P)
      ],
    };
    const r = collapseSameAs(
      rawDb,
      [
        { alias: 'a1', canonical: 'M' },
        { alias: 'a2', canonical: 'N' },
      ],
      new Map(),
    );
    // N's cyklus-skabende merge karantæneres.
    expect(r.quarantined.some((q) => /cyklus/i.test(q.reason))).toBe(true);
    expect(r.canonicalIdById['a2']).toBeUndefined(); // N ikke foldet
    // M er uskyldig og skal folde (a1 → M).
    expect(r.canonicalIdById['a1']).toBe('M');
    // Den projicerede forældre-graf forbliver acyklisk.
    const parents = new Map<string, string[]>();
    for (const pc of r.db.parentChild) (parents.get(pc.child) ?? parents.set(pc.child, []).get(pc.child)!).push(pc.parent);
    const seen = new Map<string, number>();
    const hasCycle = (n: string): boolean => {
      if (seen.get(n) === 1) return true;
      if (seen.get(n) === 2) return false;
      seen.set(n, 1);
      for (const p of parents.get(n) ?? []) if (hasCycle(p)) return true;
      seen.set(n, 2);
      return false;
    };
    expect([...parents.keys()].some((n) => hasCycle(n))).toBe(false);
  });
});

describe('collapseSameAs — floruit', () => {
  const ext = new Map<string, { linje: string | null; nr: number | null }>();
  // 2026-11-24: før vandt et alias' livsdatoer over den kanoniske posts floruit; nu er leveårene ÉN udgaves udsagn.
  it('den kanoniske posts floruit vinder over et alias\' livsdatoer', () => {
    const rawDb: Db = {
      persons: [P('K', { floruit: '1600' }), P('A', { born: 1640, died: 1708 })],
      unions: [],
      parentChild: [],
    };
    const r = collapseSameAs(rawDb, [{ alias: 'A', canonical: 'K' }], ext);
    const k = r.db.persons.find((p) => p.id === 'K')!;
    expect(k.years).toBe('Nævnes 1600');
    expect(k.born).toBeNull();
  });
  // 2026-11-24: før blev floruit flettet som forening over alle poster; nu bruges den første post med et udsagn.
  it('floruit fra den første post med et udsagn (ingen forening)', () => {
    const rawDb: Db = {
      persons: [P('K'), P('A', { floruit: '1349–1360' }), P('B', { floruit: '1380–1391' })],
      unions: [],
      parentChild: [],
    };
    const r = collapseSameAs(
      rawDb,
      [
        { alias: 'A', canonical: 'K' },
        { alias: 'B', canonical: 'K' },
      ],
      ext,
    );
    const k = r.db.persons.find((p) => p.id === 'K')!;
    expect(k.floruit).toBe('1349–1360');
    expect(k.years).toBe('Nævnes 1349–1360');
  });
});

// Projektejeren 2026-11-21: Conrads børn »† lille«/»† ung« forsvandt i børnelisten, fordi en sammenfoldet persons år
// kun blev genberegnet af tallene. Bogens ordlyd for en side uden årstal skal overleve sammenfoldningen.
describe('collapseSameAs — dødstekst uden årstal', () => {
  const ext = new Map<string, { linje: string | null; nr: number | null }>();
  const fold = (persons: AppPerson[]) =>
    collapseSameAs({ persons, unions: [], parentChild: [] }, [{ alias: 'A', canonical: 'K' }], ext).db.persons.find((p) => p.id === 'K')!;

  it('»† lille« fra den kanoniske post bevares', () => {
    expect(fold([P('K', { years: '† lille', doedTekst: '† lille' }), P('A')]).years).toBe('† lille');
  });
  it('»† ung« fra aliaset bevares, når den kanoniske intet har', () => {
    expect(fold([P('K'), P('A', { years: '† ung', doedTekst: '† ung' })]).years).toBe('† ung');
  });
  // 2026-11-24: før blev fødsel og død hentet fra hver sin post, og et alias' dødsår vandt over den kanoniske tekst.
  it('fødselsår fra et alias flettes ikke ind ved den kanoniske dødstekst', () => {
    expect(fold([P('K', { doedTekst: '† lille' }), P('A', { born: 1701, foedtTekst: '* 1701' })]).years).toBe('† lille');
  });
  it('den kanoniske dødstekst vinder over et alias\' årstal', () => {
    expect(fold([P('K', { doedTekst: '† ung' }), P('A', { born: 1700, died: 1720 })]).years).toBe('† ung');
  });
});

// Projektejeren 2026-11-24: leveårene ved navnet er ÉN udgaves udsagn — den nyeste, der siger noget om datoerne. De
// flettes ikke felt for felt (Siwert, id 97, fik »* 1500« fra en 1939-dublet og »† 1575« fra en anden, mens 2018-20
// kun skriver »† efter 1575«). Forbehold (»efter«, »o.«, »147(5?)«) bevares; ældre udgavers fakta står på personsiden.
describe('collapseSameAs — leveår fra én udgave', () => {
  const ext = new Map<string, { linje: string | null; nr: number | null }>();
  const fold = (persons: AppPerson[], aliaser = ['A']) =>
    collapseSameAs({ persons, unions: [], parentChild: [] }, aliaser.map((a) => ({ alias: a, canonical: 'K' })), ext)
      .db.persons.find((p) => p.id === 'K')!;
  const fra = (id: string, foedt: string | null, doed: string | null, o: Partial<AppPerson> = {}) =>
    P(id, { born: parseYear(foedt), died: parseYear(doed), foedtTekst: foedt, doedTekst: doed,
      foedtSpaend: aarSpaend(foedt), doedSpaend: aarSpaend(doed), years: fmtYears(foedt, doed), ...o });

  it('Siwert: 2018-20s »† efter 1575« vinder; 1939-dubletternes fødsel og død flettes ikke ind', () => {
    const k = fold([fra('K', null, '† efter 1575'), fra('A', null, 'o. 1575'), fra('B', 'o. 1500', null)], ['A', 'B']);
    expect(k.years).toBe('† efter 1575');
    expect(k.born).toBeNull();
    expect(k.foedtSpaend).toBeNull();
    expect(k.died).toBe(1575);
  });
  it('person 77: »† 1. aug. 147(5?)« vises som »† 147(5?)« og regnes som 1475', () => {
    const k = fold([fra('K', null, '† 1. aug. 147(5?)'), fra('A', null, '1. Aug. 147(5?)')]);
    expect(k.years).toBe('† 147(5?)');
    expect(k.died).toBe(1475);
  });
  it('fuld dato forkortes til årstal som før', () => {
    expect(fold([fra('K', '17. aug. 1840', '3. jan. 1900'), fra('A', '1840', null)]).years).toBe('* 1840 † 1900');
  });
  it('den nyeste udgaves floruit vinder over en ældre udgaves livsdatoer', () => {
    const k = fold([P('K', { floruit: '1523–1569' }), fra('A', 'o. 1500', 'o. 1575')]);
    expect(k.years).toBe('Nævnes 1523–1569');
    expect(k.born).toBeNull();
  });
  it('siger den nyeste udgave intet om datoerne, bruges den ældres udsagn samlet', () => {
    const k = fold([P('K'), fra('A', 'o. 1500', 'o. 1575')]);
    expect(k.years).toBe('* ca. 1500 † ca. 1575');
    expect(k.born).toBe(1500);
  });
});

describe('collapseSameAs — levende', () => {
  it('levende på én række gør den foldede person levende (OR, som privat)', () => {
    const ext = new Map<string, { linje: string | null; nr: number | null }>();
    const r = collapseSameAs({ persons: [P('K', { levende: true }), P('A', { levende: false })], unions: [], parentChild: [] },
      [{ alias: 'A', canonical: 'K' }], ext);
    expect(r.db.persons.find((p) => p.id === 'K')!.levende).toBe(true);
    const r2 = collapseSameAs({ persons: [P('K'), P('A', { levende: true })], unions: [], parentChild: [] },
      [{ alias: 'A', canonical: 'K' }], ext);
    expect(r2.db.persons.find((p) => p.id === 'K')!.levende).toBe(true);
  });
});

// #731: ældre udgavers vielser, der har en ren kanonisk familie for samme par, udelades på kortet.
describe('aeldreFamilier (#731)', () => {
  const U = (id: string, p1: string, p2: string | null) => ({ id, p1, p2, p2_name: null, year: null });
  const kald = (unions: Db['unions'], edges = [{ alias: 'A', canonical: 'A18' }]) =>
    collapseSameAs({ persons: [P('A'), P('A18'), P('B'), P('B18')], unions, parentChild: [] }, edges, new Map()).aeldreFamilier;

  it('alias-familie med samme kanoniske par → kun den ældre families id', () => {
    expect([...kald([U('f1', 'A', 'B'), U('f2', 'A18', 'B')])]).toEqual(['f1']);
  });
  it('også når p1/p2 er byttet om', () => {
    expect([...kald([U('f1', 'B', 'A'), U('f2', 'A18', 'B')])]).toEqual(['f1']);
  });
  it('kun den ene part har et alias', () => {
    const r = kald([U('f1', 'A', 'B18'), U('f2', 'A18', 'B18')], [{ alias: 'A', canonical: 'A18' }]);
    expect([...r]).toEqual(['f1']);
  });
  it('p2 = null er aldrig et par', () => {
    expect(kald([U('f1', 'A', null), U('f2', 'A18', null)]).size).toBe(0);
  });
  it('ingen ren kanonisk familie → tom mængde', () => {
    const r = kald([U('f1', 'A18', 'B'), U('f2', 'A', 'B18')], [{ alias: 'A', canonical: 'A18' }, { alias: 'B', canonical: 'B18' }]);
    expect(r.size).toBe(0);
  });
});
