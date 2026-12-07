import { buildModel, type AppPerson, type GeoPoint } from '@daa/core';
import { filtrerKortPunkter, filtreAktive, godsHoererTilLinjen, STANDARD_KORTFILTRE, type GodsEjere } from '../kortFiltre';

const person = (id: string, name: string): AppPerson => ({
  id, name, born: 1700, died: null, koen: null, years: '', title: '', bio: '', privat: false,
});
const model = {
  ...buildModel({
    persons: [person('1', 'Asta Prøvesen'), person('2', 'Birk Prøvesen')],
    unions: [
      { id: 'f1', p1: '1', p2: '2', p2_name: null, year: null },
      { id: 'f2', p1: 'skjult', p2: '2', p2_name: null, year: null },
    ],
    parentChild: [],
  }),
  lineage: {
    byPerson: { '1': ['udgave-A'], '2': ['B'], skjult: ['A'] },
    list: [], navn: {}, kanonisk: { 'udgave-A': 'A' },
  },
};

const foedselA: GeoPoint = {
  placeId: '10', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: '1',
  estateId: null, unionId: null, year: 1700, stedType: 'by', omtrentlig: false, laantFra: null,
  aar: [], aarUfuldstaendig: false,
};
const foedselB: GeoPoint = { ...foedselA, personId: '2' };
const gods: GeoPoint = { ...foedselA, kind: 'estate', personId: null, estateId: '20', year: null };
const vielse: GeoPoint = { ...foedselA, kind: 'vielse', personId: null, unionId: 'f1', year: null };
const vielseMedSkjult: GeoPoint = { ...vielse, unionId: 'f2' };

test('Besiddelser fra fjerner godser', () => {
  expect(filtrerKortPunkter([foedselA, gods, vielse], model, { ...STANDARD_KORTFILTRE, besiddelser: false }))
    .toEqual([foedselA, vielse]);
});

test('Personer fra fjerner personpunkter og vielser', () => {
  expect(filtrerKortPunkter([foedselA, gods, vielse], model, { ...STANDARD_KORTFILTRE, personer: false }))
    .toEqual([gods]);
});

const ejer = (personId: string) => ({ personId, period: '', periodeRaw: '', _y: 0 });
const godsB: GeoPoint = { ...gods, estateId: '21', placeId: '11' };
const godsUdenEjere: GeoPoint = { ...gods, estateId: '22', placeId: '12' };
const godsSammenlagt: GeoPoint = { ...gods, estateId: '23', placeId: '13' };
const godsSkjultEjer: GeoPoint = { ...gods, estateId: '24', placeId: '14' };
const ejere: GodsEjere = {
  ownersByEstate: {
    '20': [ejer('1')], '21': [ejer('2')], '23gammel': [ejer('1')], '24': [ejer('skjult')],
  },
  estateById: { '23gammel': { id: '23', navn: '', slags: '', stedId: null, art: null, hoererUnder: [], omfattede: [] } },
};
const alleGodser = [gods, godsB, godsUdenEjere, godsSammenlagt, godsSkjultEjer];

test.each(['A', 'udgave-A'])('linje %s viser linjens personpunkter og godser med en ejer fra linjen', (linje) => {
  expect(filtrerKortPunkter([foedselA, foedselB, ...alleGodser], model, { ...STANDARD_KORTFILTRE, linje }, ejere))
    .toEqual([foedselA, gods, godsSammenlagt]);
});

test('et gods med ejere fra flere linjer vises under hver af dem', () => {
  const delt: GodsEjere = { ...ejere, ownersByEstate: { ...ejere.ownersByEstate, '20': [ejer('1'), ejer('2')] } };
  expect(filtrerKortPunkter([gods], model, { ...STANDARD_KORTFILTRE, linje: 'B' }, delt)).toEqual([gods]);
});

test('godser uden ejere eller kun med skjulte ejere vises ikke under en linje, men uden linjefilter', () => {
  expect(filtrerKortPunkter([godsUdenEjere, godsSkjultEjer], model, { ...STANDARD_KORTFILTRE, linje: 'A' }, ejere))
    .toEqual([]);
  expect(filtrerKortPunkter([godsUdenEjere, godsSkjultEjer], model, STANDARD_KORTFILTRE, ejere))
    .toEqual([godsUdenEjere, godsSkjultEjer]);
});

test('godsHoererTilLinjen bruger synlige ejeres kanoniske linje', () => {
  expect(godsHoererTilLinjen(['1'], model, 'A')).toBe(true);
  expect(godsHoererTilLinjen(['1'], model, 'B')).toBe(false);
  expect(godsHoererTilLinjen(['skjult'], model, 'A')).toBe(false);
  expect(godsHoererTilLinjen([], model, 'A')).toBe(false);
});

test('en vielse følger begge synlige partneres linjer', () => {
  expect(filtrerKortPunkter([vielse], model, { ...STANDARD_KORTFILTRE, linje: 'A' })).toEqual([vielse]);
  expect(filtrerKortPunkter([vielse], model, { ...STANDARD_KORTFILTRE, linje: 'B' })).toEqual([vielse]);
});

test('en vielse følger kun den synlige partners linje, når den anden partner er skjult', () => {
  expect(filtrerKortPunkter([vielseMedSkjult], model, { ...STANDARD_KORTFILTRE, linje: 'A' })).toEqual([]);
  expect(filtrerKortPunkter([vielseMedSkjult], model, { ...STANDARD_KORTFILTRE, linje: 'B' }))
    .toEqual([vielseMedSkjult]);
});

test('tæller afvigelser fra standardfiltrene', () => {
  expect(filtreAktive(STANDARD_KORTFILTRE)).toBe(0);
  expect(filtreAktive({ ...STANDARD_KORTFILTRE, linje: 'A', personer: false })).toBe(2);
});

test('periode og linje virker sammen, og udaterede kan skjules', () => {
  const aar = [{ fra: 1710, til: 1710, omtrentlig: false, relationId: null }];
  const inde = { ...foedselA, aar };
  const ude = { ...foedselA, aar: [{ ...aar[0], fra: 1690, til: 1690 }] };
  const blandet = { ...gods, aar: ude.aar, aarUfuldstaendig: true };
  const filtre = { ...STANDARD_KORTFILTRE, linje: 'A', periode: { fra: 1700, til: 1750 } };
  const punkter = [inde, ude, { ...foedselB, aar }, blandet];
  expect(filtreAktive(filtre)).toBe(2);
  expect(filtrerKortPunkter(punkter, model, filtre, ejere)).toEqual([inde, blandet]);
  expect(filtrerKortPunkter(punkter, model, { ...filtre, visUdenAar: false }, ejere)).toEqual([inde]);
});
