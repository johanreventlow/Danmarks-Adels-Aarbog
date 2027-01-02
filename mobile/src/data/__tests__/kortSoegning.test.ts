import { buildModel, EMPTY_GEO, samlKortSteder, type AppPerson, type Geo, type GeoPoint, type SoegGods } from '@daa/core';
import { buildAux } from '../buildAux';
import { kortSteder } from '../kort';
import { kortSoeg, personensPunkter } from '../kortSoegning';

const person = (id: string, name: string): AppPerson => ({
  id, name, born: 1700, died: null, koen: null, years: '', title: '', bio: '', privat: false,
});
const foedsel: GeoPoint = {
  placeId: '10', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: '1',
  estateId: null, unionId: null, year: 1700, stedType: 'by', omtrentlig: false, laantFra: null,
  aar: [], aarUfuldstaendig: false,
};
const godspunkt: GeoPoint = {
  ...foedsel, placeId: '11', navn: 'Prøvegård', lat: 56, kind: 'estate', personId: null, estateId: '20', year: null,
};
const geo: Geo = {
  points: [foedsel, godspunkt], byPerson: { '1': [foedsel] }, byEstate: { '20': godspunkt },
};
const model = {
  ...buildModel({
    persons: [person('1', 'Conrad Prøvesen'), person('2', 'Conrad Testesen')],
    unions: [], parentChild: [],
  }),
  lineage: { byPerson: { '1': ['A'], '2': ['B'] }, list: [], navn: {} },
};
const grupperKortSteder = (points: GeoPoint[], _model?: unknown) => kortSteder(samlKortSteder(points), true);
const steder = grupperKortSteder(geo.points, model);
const gods = (id: string, navn: string): SoegGods => ({ id, navn, slags: 'gård', ownerCount: 2 });
const godser = [gods('20', 'Prøvegård'), gods('21', 'Prøveholm')];

const ejer = (personId: string, periodeRaw: string) => ({ personId, periodeRaw, period: periodeRaw, _y: 0 });
const aux = {
  ...buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] }),
  ownersByEstate: {
    '20': [ejer('1', '1702–1710'), ejer('1', '1712–1720'), ejer('2', '1720–1730')],
    '21': [ejer('2', '1730–1740')],
  },
};

test.each(['', ' \t '])('tom eller blank søgetekst %p giver ingen resultater', (q) => {
  expect(kortSoeg(q, model, geo, godser, steder, null)).toEqual({ slaegter: [], personer: [], godser: [], steder: [] });
});

test('finder personer efter navn og afgrænser dem med linjefiltret', () => {
  expect(kortSoeg('conrad', model, geo, godser, steder, null).personer.map(({ id }) => id)).toEqual(['1', '2']);
  expect(kortSoeg('conrad', model, geo, godser, steder, 'B').personer.map(({ id }) => id)).toEqual(['2']);
});

test('finder stednavne og viser kun godser i godsresultaterne', () => {
  const resultat = kortSoeg('prøve', model, geo, godser, steder, null);
  expect(resultat.steder).toEqual([steder[0]]);
  expect(resultat.godser.map(({ id, sted }) => ({ id, sted }))).toEqual([
    { id: '20', sted: steder[1] }, { id: '21', sted: null },
  ]);
});

test('kobler godser til det viste kortsted via punktets koordinater', () => {
  const andetGods = { ...godspunkt, estateId: '22', navn: 'Prøveslot' };
  const deltModel = { ...model, geo: { ...geo, byEstate: { ...geo.byEstate, '22': andetGods } } };
  const delteSteder = grupperKortSteder([godspunkt, andetGods, { ...foedsel, lat: godspunkt.lat }], deltModel);
  expect(delteSteder[0].navn).toBe('Prøveby');
  expect(kortSoeg('prøvegård', deltModel, deltModel.geo, godser, delteSteder, null).godser[0].sted).toBe(delteSteder[0]);
  expect(kortSoeg('prøvegård', deltModel, deltModel.geo, godser, [], null).godser[0].sted).toBeNull();
});

test('giver højst otte resultater i hver gruppe', () => {
  const personer = Array.from({ length: 10 }, (_, i) => person(String(i), `Prøvenavn ${i}`));
  const mangeGodser = personer.map(({ id }) => gods(id, `Prøvegård ${id}`));
  const mangeSteder = personer.map(({ id }, i) => ({
    ...foedsel, personId: id, navn: `Prøveby ${id}`, lat: 55 + i / 100, placeId: String(i),
  }));
  const storModel = buildModel({ persons: personer, unions: [], parentChild: [] });
  const resultat = kortSoeg('prøve', storModel, geo, mangeGodser, grupperKortSteder(mangeSteder, storModel), null);
  expect(resultat.personer).toHaveLength(8);
  expect(resultat.godser).toHaveLength(8);
  expect(resultat.steder).toHaveLength(8);
});

test('finder et ejet gods for en person uden begivenhedspunkter', () => {
  expect(personensPunkter('2', geo, aux)).toEqual([godspunkt]);
});

test('samler fødested og ejet gods uden dubletter', () => {
  const geoMedGentagelse = { ...geo, byPerson: { '1': [foedsel, { ...foedsel }] } };
  expect(personensPunkter('1', geoMedGentagelse, aux)).toEqual([foedsel, godspunkt]);
});

test('returnerer en tom liste for en person uden punkter og ejede godser', () => {
  expect(personensPunkter('3', EMPTY_GEO, aux)).toEqual([]);
});

test('personfokus bevarer begge faktum-id’er ved forskellige detaljer og samler tomme detaljer', () => {
  const kirke = { ...foedsel, navn: 'Testrup Kirke' };
  const kor = { ...kirke, factId: '41', detalje: 'koret' };
  const kapel = { ...kirke, factId: '42', detalje: 'Gravkapellet' };
  const uden = { ...kirke, factId: '43', detalje: null };
  const punkter = [kor, kapel, uden, { ...uden, factId: '44', detalje: '  ' }];
  const kirkensGeo = { ...EMPTY_GEO, points: punkter, byPerson: { '1': punkter } };
  expect(personensPunkter('1', kirkensGeo, aux)).toEqual([kor, kapel, uden]);

  const kirkesteder = grupperKortSteder(punkter, model);
  expect(kortSoeg('Testrup Kirke', model, kirkensGeo, [], kirkesteder, null).steder)
    .toMatchObject([{ navn: 'Testrup Kirke' }]);
  expect(kortSoeg('Gravkapellet', model, kirkensGeo, [], kirkesteder, null).steder).toEqual([]);
});
