import { describe, test, expect } from 'vitest';
import { buildGeo } from '../buildGeo';
import { EMPTY_GEO } from '../tomGeo';
import type { AppPerson, Geo, GeoDato, GeoEjerskab, RawEstate, RawFact, RawPlace, Union } from '../types';

// Hjælpere ---------------------------------------------------------------
const person = (id: string, born: number | null = null, died: number | null = null): AppPerson => ({
  id,
  name: 'P' + id,
  born,
  died,
  years: '',
  title: '',
  bio: '',
  privat: false,
});
const base = {
  facts: [] as RawFact[],
  estates: [] as RawEstate[],
  places: [] as RawPlace[],
  persons: [] as AppPerson[],
  unions: [] as Union[],
};
// To kendte steder MED koordinater + ét uden (skal filtreres fra).
const places: RawPlace[] = [
  { id: 1, navn: 'Christianssæde', lat: 54.86, lon: 11.28 },
  { id: 2, navn: 'København', lat: 55.68, lon: 12.57 },
  { id: 3, navn: 'Uberiget sted', lat: null, lon: null },
];

test('buildGeo: gods-punkt fra estate.sted_id (byEstate + points)', () => {
  const geo = buildGeo({
    ...base,
    places,
    estates: [{ id: 10, navn: 'Christianssæde', slags: 'gods', sted_id: 1 }],
  });
  expect(geo.points).toHaveLength(1);
  expect(geo.byEstate['10']).toMatchObject({
    kind: 'estate',
    estateId: '10',
    navn: 'Christianssæde',
    lat: 54.86,
    lon: 11.28,
    personId: null,
  });
});

test('buildGeo: koordinatløst sted filtreres fra (uberiget)', () => {
  const geo = buildGeo({
    ...base,
    places,
    estates: [{ id: 11, navn: 'Ukendt', slags: 'gods', sted_id: 3 }], // sted 3 mangler lat/lon
  });
  expect(geo.points).toHaveLength(0);
  expect(geo.byEstate['11']).toBeUndefined();
});

test('buildGeo: fødsel/død-punkter på person med år fra born/died; ikke-geo-fakta ignoreres', () => {
  const geo = buildGeo({
    ...base,
    places,
    persons: [person('p1', 1644, 1708)],
    facts: [
      { subjekt_type: 'person', subjekt_id: 'p1', faktatype: 'fødsel', sted_id: 1 },
      { subjekt_type: 'person', subjekt_id: 'p1', faktatype: 'død', sted_id: 2 },
      { subjekt_type: 'person', subjekt_id: 'p1', faktatype: 'titel', sted_id: 2 }, // ikke geo-type
    ],
  });
  const kinds = geo.byPerson['p1'].map((pt) => pt.kind).sort();
  expect(kinds).toEqual(['død', 'fødsel']);
  const fodsel = geo.byPerson['p1'].find((pt) => pt.kind === 'fødsel');
  const dod = geo.byPerson['p1'].find((pt) => pt.kind === 'død');
  expect(fodsel).toMatchObject({ year: 1644, navn: 'Christianssæde', personId: 'p1' });
  expect(dod).toMatchObject({ year: 1708, navn: 'København' });
});

test('buildGeo: RLS — fakta for person UDEN for synlig db.persons giver intet punkt', () => {
  const geo = buildGeo({
    ...base,
    places,
    persons: [person('p1')], // p2 (privat/filtreret) er IKKE med
    facts: [{ subjekt_type: 'person', subjekt_id: 'p2', faktatype: 'fødsel', sted_id: 1 }],
  });
  expect(geo.points).toHaveLength(0);
  expect(geo.byPerson['p2']).toBeUndefined();
});

test('buildGeo: samme_som-collapse — alias-fakta havner på kanonisk person', () => {
  const geo = buildGeo(
    {
      ...base,
      places,
      persons: [person('canon', 1644)],
      facts: [{ subjekt_type: 'person', subjekt_id: 'alias', faktatype: 'fødsel', sted_id: 1 }],
    },
    { alias: 'canon' }, // canonicalIdById
  );
  expect(geo.byPerson['canon']).toHaveLength(1);
  expect(geo.byPerson['canon'][0]).toMatchObject({ personId: 'canon', year: 1644 });
  expect(geo.byPerson['alias']).toBeUndefined();
});

test('buildGeo: vielse (family-fakta) indekseres på begge synlige partnere', () => {
  const geo = buildGeo({
    ...base,
    places,
    persons: [person('a'), person('b')],
    unions: [{ id: 'f7', p1: 'a', p2: 'b', p2_name: null, year: 1670 }],
    facts: [{ subjekt_type: 'family', subjekt_id: '7', faktatype: 'vielse', sted_id: 2 }],
  });
  expect(geo.points).toHaveLength(1);
  expect(geo.points[0]).toMatchObject({ kind: 'vielse', unionId: 'f7', year: 1670, personId: null });
  expect(geo.byPerson['a'][0].kind).toBe('vielse');
  expect(geo.byPerson['b'][0].kind).toBe('vielse');
});

test('vielsespunktet bærer de synlige partnere, sorteret', () => {
  const geo = buildGeo({
    ...base,
    places,
    persons: [person('p1'), person('p2')],
    unions: [{ id: 'f7', p1: 'p2', p2: 'p1', p2_name: null, year: 1670 }],
    facts: [
      { subjekt_type: 'family', subjekt_id: '7', faktatype: 'vielse', sted_id: 2 },
      { subjekt_type: 'person', subjekt_id: 'p1', faktatype: 'fødsel', sted_id: 2 },
    ],
  });
  const vielse = geo.points.find((p) => p.kind === 'vielse')!;
  expect(vielse.partnere).toEqual(['p1', 'p2']);
  expect(geo.points.find((p) => p.kind === 'fødsel')!.partnere).toBeUndefined();
});

test('en usynlig partner står ikke på vielsespunktet', () => {
  const geo = buildGeo({
    ...base,
    places,
    persons: [person('p1')],
    unions: [{ id: 'f7', p1: 'p1', p2: 'p2', p2_name: null, year: null }],
    facts: [{ subjekt_type: 'family', subjekt_id: '7', faktatype: 'vielse', sted_id: 2 }],
  });
  expect(geo.points[0].partnere).toEqual(['p1']);
});

test('buildGeo: vielse — begge partnere private → intet punkt (RLS, ingen læk i points)', () => {
  const geo = buildGeo({
    ...base,
    places,
    persons: [], // både a og b er private/filtreret fra
    unions: [{ id: 'f7', p1: 'a', p2: 'b', p2_name: null, year: null }],
    facts: [{ subjekt_type: 'family', subjekt_id: '7', faktatype: 'vielse', sted_id: 2 }],
  });
  expect(geo.points).toHaveLength(0);
  expect(geo.byPerson['a']).toBeUndefined();
  expect(geo.byPerson['b']).toBeUndefined();
});

test('buildGeo: vielse — p1===p2 (foldet til én person) afdupliceres i byPerson', () => {
  const geo = buildGeo({
    ...base,
    places,
    persons: [person('a')],
    unions: [{ id: 'f7', p1: 'a', p2: 'a', p2_name: null, year: null }],
    facts: [{ subjekt_type: 'family', subjekt_id: '7', faktatype: 'vielse', sted_id: 2 }],
  });
  expect(geo.points).toHaveLength(1);
  expect(geo.byPerson['a']).toHaveLength(1); // ikke 2
});

test('buildGeo: vielse — usynlig partner udelades af byPerson, men punktet består', () => {
  const geo = buildGeo({
    ...base,
    places,
    persons: [person('a')], // b er privat/filtreret
    unions: [{ id: 'f7', p1: 'a', p2: 'b', p2_name: null, year: null }],
    facts: [{ subjekt_type: 'family', subjekt_id: '7', faktatype: 'vielse', sted_id: 2 }],
  });
  expect(geo.points).toHaveLength(1);
  expect(geo.byPerson['a']).toHaveLength(1);
  expect(geo.byPerson['b']).toBeUndefined();
});

test('buildGeo: EMPTY_GEO er tomt', () => {
  expect(EMPTY_GEO.points).toHaveLength(0);
  expect(Object.keys(EMPTY_GEO.byPerson)).toHaveLength(0);
  expect(Object.keys(EMPTY_GEO.byEstate)).toHaveLength(0);
});

const kortsted: RawPlace = { id: 21, navn: 'Prøveby', lat: 55, lon: 12 };
const kortgods: RawEstate = { id: 70, navn: 'Prøvegård', slags: 'gods', sted_id: 21 };
const kortperson: AppPerson = { ...person('p1', 1700, 1770), foedtSpaend: [1700, 1701], doedSpaend: [1770, 1770] };
const foedsel: RawFact = { id: 1, subjekt_type: 'person', subjekt_id: 'p1', faktatype: 'fødsel', sted_id: 21 };
const vielse: RawFact = { id: 81, subjekt_type: 'family', subjekt_id: '7', faktatype: 'vielse', sted_id: 21 };
const par: Union = { id: 'f7', p1: 'p1', p2: 'skjult', p2_name: null, year: null };
const dato: GeoDato = {
  date_min: '1720-03-20', date_max: '1720-03-20', date_qualifier: null,
  date_certainty: null, date_raw: null, omstridt: false,
};
const kortgrundlag = {
  ...base, places: [kortsted], estates: [kortgods], persons: [kortperson], unions: [par],
};

test('buildGeo: alle punkter er uden spænd, når de nye input udelades', () => {
  const geo = buildGeo({ ...kortgrundlag, facts: [foedsel, vielse] });
  expect(geo.points.map(({ aar, aarUfuldstaendig }) => ({ aar, aarUfuldstaendig })))
    .toEqual(Array(3).fill({ aar: [], aarUfuldstaendig: false }));
});

test('buildGeo: fødsel og død får årsspænd, når datoer er tilvalgt', () => {
  const geo = buildGeo({
    ...kortgrundlag, facts: [foedsel, { ...foedsel, id: 2, faktatype: 'død' }], datoer: {},
  });
  expect(geo.byPerson.p1).toMatchObject([
    { year: 1700, aar: [{ fra: 1700, til: 1701, omtrentlig: true, relationId: null }] },
    { year: 1770, aar: [{ fra: 1770, til: 1770, omtrentlig: false, relationId: null }] },
  ]);
});

test('buildGeo: dåb henter datoen på fakta-id', () => {
  const geo = buildGeo({ ...kortgrundlag, facts: [{ ...foedsel, faktatype: 'dåb' }], datoer: { 1: dato } });
  expect(geo.byPerson.p1[0]).toMatchObject({
    year: null, aar: [{ fra: 1720, til: 1720, omtrentlig: false, relationId: null }],
  });
});

test('buildGeo: et personfaktum uden id får intet nyt årsspænd', () => {
  const geo = buildGeo({ ...kortgrundlag, facts: [{ ...foedsel, id: undefined }], datoer: {} });
  expect(geo.byPerson.p1[0]).toMatchObject({ year: 1700, aar: [] });
});

test('buildGeo: vielser i samme familie bruger hver deres fakta-id', () => {
  const vielseUdenId = { ...vielse, id: undefined };
  const geo = buildGeo({
    ...kortgrundlag,
    facts: [vielse, { ...vielse, id: '82' }, vielseUdenId],
    datoer: { 7: dato, 81: dato, 82: { ...dato, date_min: '1724-08-03', date_max: '1724-08-03' } },
  });
  expect(geo.byPerson.p1.map((punkt) => punkt.aar)).toEqual([
    [{ fra: 1720, til: 1720, omtrentlig: false, relationId: null }],
    [{ fra: 1724, til: 1724, omtrentlig: false, relationId: null }],
    [],
  ]);
  expect(geo.byPerson.skjult).toBeUndefined();
});

test('buildGeo: et datoopslag gør ikke en vielse med to usynlige partnere synlig', () => {
  const geo = buildGeo({ ...kortgrundlag, persons: [], facts: [vielse], datoer: { 81: dato } });
  expect(geo.points.map((punkt) => punkt.kind)).toEqual(['estate']);
});

const ejerskab: GeoEjerskab = {
  personId: 'p1', estateId: '70', relationId: 'r1', ejerperiode_type: 'closed',
  ejerperiode_start_min: '1720-01-01', ejerperiode_start_max: '1720-12-31',
  ejerperiode_end_min: '1730-01-01', ejerperiode_end_max: '1730-12-31',
};
const udateretEjerskab: GeoEjerskab = {
  personId: 'p2', estateId: '70', relationId: 'r2', ejerperiode_type: null,
  ejerperiode_start_min: null, ejerperiode_start_max: null, ejerperiode_end_min: null, ejerperiode_end_max: null,
};

test('buildGeo: et udateret ejerskab for en synlig ejer gør godsets år ufuldstændige', () => {
  const geo = buildGeo({
    ...kortgrundlag, persons: [kortperson, person('p2')], ejerskaber: [ejerskab, udateretEjerskab],
  });
  expect(geo.byEstate['70']).toMatchObject({
    aar: [{ fra: 1720, til: 1730, omtrentlig: false, relationId: 'r1' }],
    aarUfuldstaendig: true,
  });
});

test('buildGeo: af en del af registret gør en ejer uden for den godsets år ufuldstændige (#622)', () => {
  const del = { ...kortgrundlag, persons: [kortperson], ejerskaber: [ejerskab, { ...ejerskab, personId: 'andet', relationId: 'r9' }] };
  expect(buildGeo(del).byEstate['70'].aarUfuldstaendig).toBe(false);
  expect(buildGeo({ ...del, ejereKanMangle: true }).byEstate['70']).toMatchObject({ aar: [{ relationId: 'r1' }], aarUfuldstaendig: true });
});

test('buildGeo: et sammenlagt gods får ejerskaber under det kanoniske id og kun for synlige ejere', () => {
  const geo = buildGeo({
    ...kortgrundlag,
    ejerskaber: [
      ejerskab,
      { ...ejerskab, estateId: '69', relationId: 'r3', ejerperiode_start_min: '1740-01-01', ejerperiode_end_max: '1750-12-31' },
      udateretEjerskab,
      { ...ejerskab, personId: 'p2', estateId: '69', relationId: 'r4' },
    ],
    estateIdKanonisk: (id) => id === '69' ? '70' : id,
  });
  expect(geo.byEstate['70']).toMatchObject({
    aar: [
      { fra: 1720, til: 1730, omtrentlig: false, relationId: 'r1' },
      { fra: 1740, til: 1750, omtrentlig: false, relationId: 'r3' },
    ],
    aarUfuldstaendig: false,
  });
});

test('buildGeo: et ejerskab på et foldet alias tæller på den kanoniske ejer', () => {
  const geo = buildGeo({ ...kortgrundlag, ejerskaber: [{ ...ejerskab, personId: 'alias1' }] }, { alias1: 'p1' });
  expect(geo.byEstate['70'].aar).toEqual([{ fra: 1720, til: 1730, omtrentlig: false, relationId: 'r1' }]);
});

// Kort spor 2: effektiv koordinat (opdigtede steder) --------------------------
const steder2: RawPlace[] = [
  { id: 100, navn: 'Landet', lat: 56, lon: 10, type: 'land' },
  { id: 101, navn: 'Regionen', lat: null, lon: null, type: 'region' },
  { id: 102, navn: 'Bydel', lat: 55.1, lon: 12.1, type: 'bydel', koord_sikkerhed: 'sikker' },
  { id: 103, navn: 'Huset', lat: null, lon: null, type: 'bygning', parent_id: 102 },
  { id: 104, navn: 'Stedløs under land', lat: null, lon: null, type: 'by', parent_id: 100 },
  { id: 105, navn: 'Sogn', lat: 55.5, lon: 11.5, type: 'sogn', koord_sikkerhed: 'omtrentlig' },
  { id: 106, navn: 'Godssted', lat: 55.9, lon: 11.9, type: 'gods', koord_sikkerhed: 'sikker' },
  { id: 107, navn: 'Koordinatløst godssted', lat: null, lon: null, type: 'gods' },
  { id: 108, navn: 'Gammelt sted', lat: 54.5, lon: 10.5 }, // gamle data uden nye felter
  { id: 109, navn: 'Barnebarn', lat: null, lon: null, type: 'bygning', parent_id: 103 },
];
const efterFakta = (stedId: number) =>
  buildGeo({
    ...base,
    places: steder2,
    persons: [person('p1', 1800, 1870)],
    facts: [{ subjekt_type: 'person', subjekt_id: 'p1', faktatype: 'fødsel', sted_id: stedId }],
  });
const gods = (e: Partial<RawEstate>) =>
  buildGeo({ ...base, places: steder2, estates: [{ id: 50, navn: 'Gods X', slags: 'gods', ...e }] });

test('effektiv: sted uden koordinat låner forælderens punkt, mærket omtrentlig + laantFra', () => {
  const pt = efterFakta(103).points[0];
  expect(pt).toMatchObject({
    lat: 55.1,
    lon: 12.1,
    navn: 'Huset',
    stedType: 'bygning',
    omtrentlig: true,
    laantFra: 'Bydel',
  });
});

test('effektiv: lån er kun ét led (ikke bedsteforælderen)', () => {
  expect(efterFakta(109).points).toHaveLength(0);
});

test('effektiv: land giver intet punkt, også med koordinater', () => {
  expect(efterFakta(100).points).toHaveLength(0);
});

test('effektiv: sted uden koordinat under et land giver intet punkt', () => {
  expect(efterFakta(104).points).toHaveLength(0);
});

test('effektiv: eget punkt er ikke lånt; omtrentlig følger koord_sikkerhed, og et område er altid hult (PE 17/12)', () => {
  expect(efterFakta(102).points[0]).toMatchObject({ omtrentlig: true, laantFra: null, stedType: 'bydel' });
  expect(efterFakta(105).points[0]).toMatchObject({ omtrentlig: true, laantFra: null });
});

test('effektiv: gamle data uden nye felter virker som før', () => {
  expect(efterFakta(108).points[0]).toMatchObject({ lat: 54.5, omtrentlig: false, laantFra: null, stedType: null });
});

test('gods: godssted med koordinat giver godsstedets punkt, ikke omtrentligt', () => {
  const pt = gods({ godssted_id: 106, sted_id: 105 }).byEstate['50'];
  expect(pt).toMatchObject({
    lat: 55.9,
    navn: 'Gods X',
    placeId: '106',
    stedType: 'gods',
    omtrentlig: false,
    laantFra: null,
  });
});

test('gods: koordinatløst godssted + sogn med koordinat giver sognets punkt, omtrentligt', () => {
  const pt = gods({ godssted_id: 107, sted_id: 105 }).byEstate['50'];
  expect(pt).toMatchObject({ lat: 55.5, navn: 'Gods X', omtrentlig: true, laantFra: 'Sogn' });
});

test('gods: godssted af typen region giver intet punkt (intet fald tilbage til sognet)', () => {
  const geo = gods({ godssted_id: 101, sted_id: 105 });
  expect(geo.points).toHaveLength(0);
  expect(geo.byEstate['50']).toBeUndefined();
});

test('gods: uden godssted_id (gamle data) via sted_id, altid omtrentlig med laantFra = stedets navn', () => {
  const pt = gods({ sted_id: 106 }).byEstate['50'];
  expect(pt).toMatchObject({ lat: 55.9, navn: 'Gods X', omtrentlig: true, laantFra: 'Godssted' });
});

const testkirke: RawPlace = { id: 25, navn: 'Testrup Kirke', lat: 55, lon: 12, type: 'bygning' };
const daab: RawFact = { id: 7, subjekt_type: 'person', subjekt_id: 'p1', faktatype: 'dåb', sted_id: 25 };

test('buildGeo: detaljer følger fakta ved samme sted', () => {
  const geo = buildGeo({
    ...base,
    places: [testkirke],
    persons: [person('p1')],
    facts: [daab, { ...daab, id: '8' }, { ...daab, id: 9 }, { ...daab, id: 10 }],
    detaljer: { '7': 'koret', '8': 'kapellet', '10': '  ' },
  });
  expect(geo.byPerson.p1).toMatchObject([
    { placeId: '25', navn: 'Testrup Kirke', factId: '7', detalje: 'koret' },
    { placeId: '25', navn: 'Testrup Kirke', factId: '8', detalje: 'kapellet' },
    { placeId: '25', navn: 'Testrup Kirke', factId: '9', detalje: null },
    { placeId: '25', navn: 'Testrup Kirke', factId: '10', detalje: null },
  ]);
});

test('buildGeo: vielsens faktum-id og detalje er tilgængelige for begge partnere', () => {
  const geo = buildGeo({
    ...base,
    places: [testkirke],
    persons: [person('a'), person('b')],
    unions: [{ id: 'f3', p1: 'a', p2: 'b', p2_name: null, year: null }],
    facts: [{ id: 7, subjekt_type: 'family', subjekt_id: '3', faktatype: 'vielse', sted_id: 25 }],
    detaljer: { '7': 'koret' },
  });
  expect(geo.points).toHaveLength(1);
  const punkt = { kind: 'vielse', navn: 'Testrup Kirke', factId: '7', detalje: 'koret' };
  expect(geo.points[0]).toMatchObject(punkt);
  expect(geo.byPerson.a).toMatchObject([punkt]);
  expect(geo.byPerson.b).toMatchObject([punkt]);
});

test('buildGeo: lånte koordinater bevarer begivenhedens detalje', () => {
  const geo = buildGeo({
    ...base,
    places: [{ ...testkirke, lat: null, lon: null, parent_id: 26 },
      { id: 26, navn: 'Testrup Sogn', lat: 55, lon: 12, type: 'sogn' }],
    persons: [person('p1')],
    facts: [daab],
    detaljer: { '7': 'koret' },
  });
  expect(geo.points[0]).toMatchObject({
    placeId: '25', navn: 'Testrup Kirke', lat: 55, lon: 12, laantFra: 'Testrup Sogn',
    factId: '7', detalje: 'koret',
  });
});

test('buildGeo: manglende detaljeopslag og faktum-id giver null som standard', () => {
  const geo = buildGeo({
    ...base,
    places: [testkirke],
    persons: [person('p1')],
    facts: [daab, { ...daab, id: undefined }],
  });
  expect(geo.byPerson.p1).toMatchObject([
    { factId: '7', detalje: null },
    { factId: null, detalje: null },
  ]);
});

test('buildGeo: godspunkter får null som faktum-id og detalje', () => {
  const geo = buildGeo({
    ...base,
    places: [testkirke],
    estates: [{ id: 7, navn: 'Testrup Gods', slags: 'gods', sted_id: 25 }],
    detaljer: { '7': 'koret', '25': 'kapellet' },
  });
  expect(geo.byEstate['7']).toMatchObject({ factId: null, detalje: null });
});

// #731: kortet viser kun den kanoniske posts sted (nyeste udgave), ikke også ældre udgavers.
describe('#731: kortet viser kun nyeste udgaves sted', () => {
  const doed = (id: number, pid: number, sted: number): RawFact => ({ id, subjekt_type: 'person', subjekt_id: pid, faktatype: 'død', sted_id: sted });
  const fakt = (id: number, pid: number, type: string, sted: number): RawFact => ({ id, subjekt_type: 'person', subjekt_id: pid, faktatype: type, sted_id: sted });
  const steder = (g: Geo) => (g.byPerson['10'] ?? []).map((p) => p.placeId);
  const byg = (facts: RawFact[], o = {}) => buildGeo({ ...base, places, persons: [person('10')], facts, ...o }, { '20': '10', '30': '10' });

  test('#731: kun den kanoniske posts sted', () => expect(steder(byg([doed(1, 20, 2), doed(2, 10, 1)]))).toEqual(['1']));
  test('#731: tre poster, kun den kanoniske', () => expect(steder(byg([doed(1, 20, 2), doed(2, 30, 2), doed(3, 10, 1)]))).toEqual(['1']));
  test('#731: kanonisk uden sted falder tilbage', () => expect(steder(byg([doed(1, 20, 2)]))).toEqual(['2']));
  test('#731: kanonisk sted uden punkt giver intet punkt', () => expect(steder(byg([doed(1, 20, 2), doed(2, 10, 3)]))).toEqual([]));
  test('#731: flere fakta i den kanoniske post bevares', () => expect(steder(byg([doed(1, 10, 1), doed(2, 10, 2)]))).toEqual(['1', '2']));

  test('#731: kanonisk relativ_henvisning tæller ikke som sted', () => {
    const pl = [...places, { id: 4, navn: 'ovenfor', lat: null, lon: null, type: 'relativ_henvisning' }];
    const g = buildGeo({ ...base, places: pl, persons: [person('10')], facts: [doed(1, 20, 2), doed(2, 10, 4)] }, { '20': '10' });
    expect(steder(g)).toEqual(['2']);
  });
  test('#731: stednavn med kun mellemrum tæller ikke som sted', () => {
    const pl = [...places, { id: 4, navn: '  ', lat: 56, lon: 10 }];
    expect(steder(buildGeo({ ...base, places: pl, persons: [person('10')], facts: [doed(1, 20, 2), doed(2, 10, 4)] }, { '20': '10' }))).toContain('2');
  });
  test('#731: anden begivenhedstype hos aliaset røres ikke', () =>
    expect(steder(byg([fakt(1, 10, 'død', 1), fakt(2, 20, 'fødsel', 2)])).sort()).toEqual(['1', '2']));

  describe('arv af år og detalje (D1.4)', () => {
    const dato = (aar: number): GeoDato => ({ date_min: `${aar}-01-01`, date_max: `${aar}-12-31` } as GeoDato);
    const beg = (id: number, pid: number, sted: number) => fakt(id, pid, 'begravelse', sted);
    const punkt = (g: Geo) => g.byPerson['10']![0];
    test('samme sted: alias-dato og -detalje arves', () => {
      const g = byg([beg(1, 10, 1), beg(2, 20, 1)], { datoer: { '2': dato(1700) }, detaljer: { '2': 'i kirken' } });
      expect(g.byPerson['10']).toHaveLength(1);
      expect(punkt(g).aar).toHaveLength(1);
      expect(punkt(g).detalje).toBe('i kirken');
    });
    test('andet sted: intet arves', () => {
      const g = byg([beg(1, 10, 1), beg(2, 20, 2)], { datoer: { '2': dato(1700) }, detaljer: { '2': 'i kirken' } });
      expect(punkt(g).aar).toEqual([]);
      expect(punkt(g).detalje).toBeNull();
    });
    test('to aliaser med forskellig dato: aar er []', () => {
      const g = byg([beg(1, 10, 1), beg(2, 20, 1), beg(3, 30, 1)], { datoer: { '2': dato(1700), '3': dato(1701) } });
      expect(punkt(g).aar).toEqual([]);
    });
    test('to beholdte fakta samme sted, ét udateret: det udaterede arver ikke', () => {
      const g = byg([beg(1, 10, 1), beg(2, 10, 1), beg(3, 20, 1)], { datoer: { '3': dato(1700) }, detaljer: { '3': 'i kirken' } });
      expect(g.byPerson['10']).toHaveLength(2);
      for (const p of g.byPerson['10']!) { expect(p.aar).toEqual([]); expect(p.detalje).toBeNull(); }
    });
    test('uenige detaljer fra to aliaser: null', () => {
      const g = byg([beg(1, 10, 1), beg(2, 20, 1), beg(3, 30, 1)], { detaljer: { '2': 'a', '3': 'b' } });
      expect(punkt(g).detalje).toBeNull();
    });
    test('egen dato bevares', () => {
      const g = byg([beg(1, 10, 1), beg(2, 20, 1)], { datoer: { '1': dato(1699), '2': dato(1700) } });
      expect(punkt(g).aar).toHaveLength(1);
      expect(punkt(g).aar[0].fra).toBe(1699);
    });
  });

  describe('vielse (D1.5)', () => {
    const vielse = (id: number, fam: number, sted: number | null): RawFact => ({ id, subjekt_type: 'family', subjekt_id: fam, faktatype: 'vielse', sted_id: sted });
    const U = (id: string, p1: string, p2: string | null, year: number | null = null): Union => ({ id, p1, p2, p2_name: null, year });
    const g2 = (facts: RawFact[], aeldre?: string[], o = {}, unions = [U('f1', '10', '11'), U('f2', '10', '11')]) =>
      buildGeo({ ...base, places, persons: [person('10'), person('11')], unions, facts, aeldreFamilier: aeldre ? new Set(aeldre) : undefined, ...o });
    test('to familier, samme par: ét punkt hos begge og i points', () => {
      const g = g2([vielse(1, 1, 2), vielse(2, 2, 1)], ['f1']);
      expect(g.points.map((p) => p.placeId)).toEqual(['1']);
      expect(g.byPerson['10']).toHaveLength(1);
      expect(g.byPerson['11']).toHaveLength(1);
    });
    test('kanonisk vielse uden sted: den ældres vises', () => {
      const g = g2([vielse(1, 1, 2), vielse(2, 2, null)], ['f1']);
      expect(g.points.map((p) => p.placeId)).toEqual(['2']);
    });
    test('uden aeldreFamilier: begge som i dag', () => {
      expect(g2([vielse(1, 1, 2), vielse(2, 2, 1)]).points).toHaveLength(2);
    });
    test('kanonisk vielse på sted uden punkt: intet punkt', () => {
      expect(g2([vielse(1, 1, 2), vielse(2, 2, 3)], ['f1']).points).toEqual([]);
    });
    test('år og detalje arves kun ved samme sted', () => {
      const same = g2([vielse(1, 1, 1), vielse(2, 2, 1)], ['f1'], { detaljer: { '1': 'slottet' }, datoer: { '1': { date_min: '1700-01-01', date_max: '1700-12-31' } } },
        [U('f1', '10', '11', 1700), U('f2', '10', '11')]);
      expect(same.points).toHaveLength(1);
      expect(same.points[0].year).toBe(1700);
      expect(same.points[0].detalje).toBe('slottet');
      expect(same.points[0].aar).toHaveLength(1);
      const andet = g2([vielse(1, 1, 2), vielse(2, 2, 1)], ['f1'], { detaljer: { '1': 'slottet' }, datoer: { '1': { date_min: '1700-01-01', date_max: '1700-12-31' } } },
        [U('f1', '10', '11', 1700), U('f2', '10', '11')]);
      expect(andet.points[0].year).toBeNull();
      expect(andet.points[0].detalje).toBeNull();
      expect(andet.points[0].aar).toEqual([]);
    });
    test('kun den ene partner synlig og p1/p2 byttet mellem familierne: stadig ét punkt', () => {
      const g = g2([vielse(1, 1, 2), vielse(2, 2, 1)], ['f1'], { persons: [person('10')] }, [U('f1', '10', '11'), U('f2', '11', '10')]);
      expect(g.points.map((p) => p.placeId)).toEqual(['1']);
      expect(g.byPerson['10']).toHaveLength(1);
    });
    test('en ældre familie plus to rene kanoniske vielser: begge kanoniske bevares', () => {
      const g = g2([vielse(1, 1, 2), vielse(2, 2, 1), vielse(3, 3, 2)], ['f1'], {}, [U('f1', '10', '11'), U('f2', '10', '11'), U('f3', '10', '11')]);
      expect(g.points.map((p) => p.placeId).sort()).toEqual(['1', '2']);
    });
    test('privat par giver stadig intet punkt', () => {
      const g = buildGeo({ ...base, places, persons: [], unions: [U('f1', '10', '11'), U('f2', '10', '11')], facts: [vielse(1, 1, 2), vielse(2, 2, 1)], aeldreFamilier: new Set(['f1']) });
      expect(g.points).toEqual([]);
    });
  });
});
