import { describe, expect, it } from 'vitest';
import { buildModel } from '../buildModel';
import { buildGenCoords, GRADE_FORAELDER_UKENDT } from '../generations';
import { lineageContextKey, type LineageSchemeRows } from '../lineage';
import { byggLinjeRaekker } from '../linjeRaekker';
import { slaegtledTalTekst, slaegtledVisning } from '../slaegtledVisning';
import { buildBidirectionalColumns, type GenCoords, type ParentsUnknownMap, type Traverse } from '../tree';
import type { AppPerson, LinjeEntry, Model, ParentChild, RawExtId, RawLineage, RawSource } from '../types';
import { byggUdgaveModel } from '../udgaver';

const grevelig = 'Den grevelige linje af 1673';
const mecklenburgsk = 'Den mecklenburgske linje';
const v = lineageContextKey({ slaegtId: '1', lineageId: '100' });
const iii = lineageContextKey({ slaegtId: '1', lineageId: '101' });
const linjer: LinjeEntry[] = [
  { linje: v, navn: grevelig, headId: '1', count: 3 },
  { linje: iii, navn: mecklenburgsk, headId: '0', count: 2 },
];

const kilde = (id: number, aar: number | null, udgave: string, slags = 'DAA-udgave'): RawSource =>
  ({ id, aar, udgave, slags, titel: null, ekstern: null });
const kilder = [kilde(-2, 2018, 'DAA 2018-20'), kilde(-3, 1939, 'DAA 1939')];
const skema = (sourceId: number) => ({ id: -sourceId, slaegt_id: 1, source_id: sourceId, kind: 'stamtavle' });
const skemaer: LineageSchemeRows = {
  schemes: [skema(-2), skema(-3)],
  entries: [
    { id: 22, scheme_id: 2, code: 'V', label: `V. ${grevelig}` },
    { id: 23, scheme_id: 2, code: 'III', label: `III. ${mecklenburgsk}` },
    { id: 33, scheme_id: 3, code: 'IV', label: 'IV. Den danske grevelige Linje af 1673' },
  ],
  mappings: [
    { entry_id: 22, lineage_id: 100, relation_kind: 'canonical' },
    { entry_id: 33, lineage_id: 100, relation_kind: 'canonical' },
    { entry_id: 23, lineage_id: 101, relation_kind: 'canonical' },
    { entry_id: 22, lineage_id: 999, relation_kind: 'alias' },
  ],
};
const raekke = (person_id: string, slaegtled_lokal: number | null, slaegtled_gennem: number | null = null,
  linje = 'V', source_id = -2): RawExtId =>
  ({ person_id, source_id, linje, nr: 1, provenance: 'placement', slaegtled_lokal, slaegtled_gennem });

const extIds = [
  raekke('0', 11, null, 'III'),
  raekke('1', 12, null, 'III'),
  raekke('1', 1, 12),
  raekke('2', 2, 13),
  raekke('2', 1, 12, 'IV', -3),
  raekke('4', 3, 14),
];
const person = (id: string, name: string, koen: AppPerson['koen'] = 'mand'): AppPerson =>
  ({ id, name, koen, born: null, died: null, years: '', title: '', bio: '', privat: false });
const personer = [
  person('0', 'Viggo Prøvesen'), person('1', 'Conrad Prøvesen'), person('2', 'Emil Prøvesen'),
  person('3', 'Alma Prøvesen', 'kvinde'), person('4', 'Aksel Prøvesen'),
  person('5', 'Birk Prøvesen'), person('6', 'Ebbe Prøvesen'),
];
const familie: ParentChild[] = [
  { child: '1', parent: '0', union: 'f0' },
  { child: '2', parent: '1', union: 'f1' },
  { child: '4', parent: '2', union: 'f2' },
  { child: '4', parent: '3', union: 'f2' },
];
const foraeldreUkendt = { grade: GRADE_FORAELDER_UKENDT, kilde: 'Stamtavlen' };

const fixture = ({
  rows = extIds, sources = kilder, schemeRows = skemaer, list = linjer,
  people = personer, parentChild = familie,
}: {
  rows?: RawExtId[];
  sources?: RawSource[];
  schemeRows?: LineageSchemeRows;
  list?: LinjeEntry[];
  people?: AppPerson[];
  parentChild?: ParentChild[];
} = {}) => {
  const lineageRows: RawLineage[] = schemeRows.entries.map((entry) => ({
    id: entry.id,
    source_id: schemeRows.schemes.find((s) => s.id === entry.scheme_id)!.source_id!,
    kode: entry.code,
    navn: entry.label,
  }));
  const bareModel = buildModel({ persons: people, unions: [], parentChild });
  const model: Model = {
    ...bareModel,
    lineage: { byPerson: {}, navn: {}, list },
    linjeRaekkerBy: byggLinjeRaekker(rows, sources, {}, schemeRows),
    udgaver: byggUdgaveModel(sources, rows).udgaver,
  };
  return { model, bareModel, coords: buildGenCoords(rows, lineageRows, {}) };
};

const childrenOf: Traverse = (model, id) => [...(model.indexes.childIdx[id] ?? [])].map((p) => model.byId[p]);
const parentsOf: Traverse = (model, id) => (model.indexes.parentsByChild[id] ?? []).map((p) => model.byId[p]);

function vis(
  model: Model, coords: GenCoords | undefined, anchorId: string,
  { up = [], down = [], parentsUnknown }: { up?: string[]; down?: string[]; parentsUnknown?: ParentsUnknownMap } = {},
) {
  const cols = buildBidirectionalColumns(model, anchorId, up, down, childrenOf, parentsOf, coords, parentsUnknown);
  return slaegtledVisning(model, cols, coords, anchorId);
}

const medEkstraUdgave = (aar: number | null, lokal: number | null, slags?: string) => fixture({
  sources: [...kilder, kilde(-4, aar, 'Ekstra kilde', slags)],
  schemeRows: {
    schemes: [...skemaer.schemes, skema(-4)],
    entries: [...skemaer.entries, { id: 44, scheme_id: 4, code: 'V', label: `V. ${grevelig}` }],
    mappings: [...skemaer.mappings, { entry_id: 44, lineage_id: 100, relation_kind: 'canonical' }],
  },
  rows: [...extIds, raekke('4', lokal, 18, 'V', -4)],
});

describe('slaegtledVisning', () => {
  it('linjestamfar som anker: bånd og ankertal i hans linje', () => {
    const { model, coords } = fixture();
    const out = vis(model, coords, '1');
    expect(out.baand).toEqual({ linje: v, navn: grevelig });
    expect(out.kolonner['anchor:0']).toEqual({
      slaegtskab: null, tal: { lokal: 1, gennem: 12, linje: v }, afvigendeLinjenavn: null,
    });
  });

  it('1939 IV og 2018-20 V er samme linje; nyeste udgave vinder', () => {
    const { model, coords } = fixture();
    const out = vis(model, coords, '2');
    expect(out.baand?.linje).toBe(v);
    expect(out.kolonner['anchor:0'].tal).toEqual({ lokal: 2, gennem: 13, linje: v });
  });

  it('forælder uden koordinat springes over', () => {
    const { model, coords } = fixture();
    expect(vis(model, coords, '4').kolonner['ancestor:1']).toEqual({
      slaegtskab: 'Forældre', tal: { lokal: 2, gennem: 13, linje: v }, afvigendeLinjenavn: null,
    });
  });

  it('to udgaver med samme aar giver intet tal', () => {
    const { model, coords } = medEkstraUdgave(2018, 5);
    expect(vis(model, coords, '4').kolonner['anchor:0'].tal).toBeNull();
  });

  it('ukendt aar regnes som ældst', () => {
    const { model, coords } = medEkstraUdgave(null, 9);
    expect(vis(model, coords, '4').kolonner['anchor:0'].tal?.lokal).toBe(3);
  });

  it('en udgave uden lokal deltager ikke i valget af nyeste tal', () => {
    const { model, coords } = medEkstraUdgave(2020, null);
    expect(vis(model, coords, '4').kolonner['anchor:0'].tal).toEqual({ lokal: 3, gennem: 14, linje: v });
  });

  it('uenige lokale tal i den nyeste udgave giver intet tal, selv med en ældre udgave', () => {
    const { model, coords } = fixture({ rows: [...extIds, raekke('2', 8, 19)] });
    expect(vis(model, coords, '2').kolonner['anchor:0'].tal).toBeNull();
  });

  it('uenige gennemgående tal i samme udgave giver lokal alene', () => {
    const { model, coords } = fixture({ rows: [...extIds, raekke('2', 2, 19)] });
    expect(vis(model, coords, '2').kolonner['anchor:0'].tal).toEqual({ lokal: 2, gennem: null, linje: v });
  });

  it('kun gennem uenigt giver lokal alene', () => {
    const { model, coords } = fixture({
      rows: [...extIds, raekke('5', 3, 15)], parentChild: [...familie, { child: '5', parent: '2', union: 'f2' }],
    });
    const tal = vis(model, coords, '2').kolonner['descendant:1'].tal;
    expect(tal).toEqual({ lokal: 3, gennem: null, linje: v });
    expect(slaegtledTalTekst(tal!)).toBe('3. slægtled');
  });

  it('blandet kolonne: valget afgør', () => {
    const { model, coords } = fixture({
      rows: [...extIds, raekke('5', 13, null, 'III')],
      parentChild: [...familie, { child: '5', parent: '2', union: 'f2' }],
    });
    expect(vis(model, coords, '2').kolonner['descendant:1']).toEqual({
      slaegtskab: 'Børn', tal: null, afvigendeLinjenavn: null,
    });
    expect(vis(model, coords, '2', { down: ['5'] }).kolonner['descendant:1']).toEqual({
      slaegtskab: 'Børn', tal: { lokal: 13, gennem: null, linje: iii }, afvigendeLinjenavn: mecklenburgsk,
    });
  });

  it('kilde uden for udgaver tæller ikke', () => {
    const { model, coords } = medEkstraUdgave(2020, 7, 'Anden kilde');
    expect(vis(model, coords, '4').kolonner['anchor:0'].tal?.lokal).toBe(3);
  });

  it('en tvetydig skemakobling giver hverken bånd eller tal', () => {
    const { model, coords } = fixture({
      schemeRows: {
        ...skemaer,
        mappings: [...skemaer.mappings, { entry_id: 22, lineage_id: 101, relation_kind: 'canonical' }],
      },
    });
    const out = vis(model, coords, '4');
    expect(out.baand).toBeNull();
    expect(out.kolonner['anchor:0'].tal).toBeNull();
  });

  it('flere poster for samme lineage-id giver hverken bånd eller tal', () => {
    const { model, coords } = fixture({
      list: [...linjer, { ...linjer[0], linje: lineageContextKey({ slaegtId: '2', lineageId: '100' }) }],
    });
    const out = vis(model, coords, '4');
    expect(out.baand).toBeNull();
    expect(out.kolonner['anchor:0'].tal).toBeNull();
  });

  it('flere linjer uden headId giver intet bånd', () => {
    const { model, coords } = fixture({
      rows: [...extIds, raekke('6', 13, null, 'III'), raekke('6', 2)],
    });
    const out = vis(model, coords, '6');
    expect(out.baand).toBeNull();
    expect(out.kolonner['anchor:0'].tal).toBeNull();
    expect(Object.values(out.kolonner).map((col) => col.afvigendeLinjenavn)).toEqual([null]);
  });

  it('anker med bånd fra en unummereret linje viser intet tal fra en anden linje', () => {
    const { model, coords } = fixture({
      rows: extIds.map((r) => r.person_id === '1' && r.linje === 'V' ? raekke('1', null) : r),
    });
    const out = vis(model, coords, '1');
    expect(out.baand).toEqual({ linje: v, navn: grevelig });
    expect(out.kolonner['anchor:0'].tal).toBeNull();
  });

  it('anker uden bånd følger kolonnereglen', () => {
    const { model, coords } = fixture({
      list: [{ ...linjer[0], navn: null }, linjer[1]],
    });
    const out = vis(model, coords, '2');
    expect(out.baand).toBeNull();
    expect(out.kolonner['anchor:0'].tal).toEqual({ lokal: 2, gennem: 13, linje: v });
  });

  it('kolonne i anden linje viser sit navn', () => {
    const { model, coords } = fixture();
    const { kolonner } = vis(model, coords, '2', { up: ['1', '0'] });
    expect(kolonner['ancestor:1'].tal).toEqual({ lokal: 1, gennem: 12, linje: v });
    expect(kolonner['ancestor:1'].afvigendeLinjenavn).toBeNull();
    expect(kolonner['ancestor:2'].tal).toEqual({ lokal: 11, gennem: null, linje: iii });
    expect(kolonner['ancestor:2'].afvigendeLinjenavn).toBe(mecklenburgsk);
  });

  it('kandidatkolonne uden slægtskabsbetegnelse bruger den markerede anes kilde', () => {
    const { model, coords } = fixture({
      rows: [
        ...extIds.filter((r) => r.person_id !== '2' && !(r.person_id === '1' && r.linje === 'V')),
        raekke('1', 9, 20), raekke('1', 1, 12, 'IV', -3), raekke('2', 2, 13, 'IV', -3),
      ],
      parentChild: familie.filter((r) => r.child !== '2'),
    });
    const { kolonner } = vis(model, coords, '4', { up: ['2'], parentsUnknown: { '2': foraeldreUkendt } });
    expect(kolonner['ancestor:2:cand']).toEqual({
      slaegtskab: null, tal: { lokal: 1, gennem: 12, linje: v }, afvigendeLinjenavn: null,
    });
  });

  it('kandidatkoordinater uden rå lineage-id tæller ikke', () => {
    const { model, coords } = fixture({
      parentChild: familie.filter((r) => r.child !== '2'),
    });
    for (const id of ['1', '2']) {
      coords[id] = coords[id].map((c) => c.linje === 'V' ? { ...c, lineageId: null } : c);
    }
    const { kolonner } = vis(model, coords, '2', { parentsUnknown: { '2': foraeldreUkendt } });
    expect(kolonner['ancestor:1:cand'].tal).toBeNull();
  });

  it('kandidatkolonne uden enighed om hele tallet viser ingen talrække', () => {
    const { model, coords } = fixture({
      rows: [...extIds, raekke('5', 1, 16)],
      parentChild: familie.filter((r) => r.child !== '2'),
    });
    const { kolonner } = vis(model, coords, '2', { parentsUnknown: { '2': foraeldreUkendt } });
    expect(kolonner['ancestor:1:cand']).toEqual({ slaegtskab: null, tal: null, afvigendeLinjenavn: null });
  });

  it('en kolonne med kun uforbundne beholder sin betegnelse', () => {
    const { model, coords } = fixture({ rows: [...extIds, raekke('5', 4, 15)] });
    const { kolonner } = vis(model, coords, '4', { parentsUnknown: { '5': foraeldreUkendt } });
    expect(kolonner['descendant:1:unconn']).toEqual({ slaegtskab: 'Børn', tal: null, afvigendeLinjenavn: null });
  });

  it('ud over fjerde led udelades betegnelsen, når tal findes', () => {
    const people = ['Alma', 'Bodil', 'Conrad', 'Dagmar', 'Ebbe', 'Freja']
      .map((name, i) => person(String(i), `${name} Testesen`));
    const { model, coords } = fixture({
      people,
      rows: people.map((p, i) => raekke(p.id, i + 1)),
      parentChild: people.slice(1).map((p, i) => ({ child: p.id, parent: people[i].id, union: `f${i}` })),
    });
    const up = ['4', '3', '2', '1'];
    expect(vis(model, coords, '5', { up }).kolonner['ancestor:5']).toEqual({
      slaegtskab: null, tal: { lokal: 1, gennem: null, linje: v }, afvigendeLinjenavn: null,
    });
    expect(vis(model, undefined, '5', { up }).kolonner['ancestor:5'].slaegtskab).toBe('2× Tipoldeforældre');
  });

  it('model uden linjedata', () => {
    const { bareModel } = fixture();
    const out = vis(bareModel, undefined, '2');
    expect(out.baand).toBeNull();
    expect(out.kolonner).toEqual({
      'ancestor:1': { slaegtskab: 'Forældre', tal: null, afvigendeLinjenavn: null },
      'anchor:0': { slaegtskab: null, tal: null, afvigendeLinjenavn: null },
      'descendant:1': { slaegtskab: 'Børn', tal: null, afvigendeLinjenavn: null },
    });
  });

  it('offline-seedets form', () => {
    const { bareModel } = fixture();
    const out = vis({
      ...bareModel,
      lineage: { byPerson: { '2': ['I'] }, navn: { I: 'I' }, list: [{ linje: 'I', headId: '2', navn: 'I', count: 1 }] },
      linjeRaekkerBy: {},
      udgaver: [],
    }, {}, '2');
    expect(out.baand).toBeNull();
    expect(out.kolonner['ancestor:1'].slaegtskab).toBe('Forældre');
    expect(Object.values(out.kolonner).map((col) => col.tal)).toEqual([null, null, null]);
  });

  it('slaegtledTalTekst', () => {
    expect(slaegtledTalTekst({ lokal: 4, gennem: 15 })).toBe('4. (15.) slægtled');
    expect(slaegtledTalTekst({ lokal: 14, gennem: 25 })).toBe('14. (25.) slægtled');
  });
});
