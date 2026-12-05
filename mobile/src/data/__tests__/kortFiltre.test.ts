import { buildModel, type AppPerson, type GeoPoint } from '@daa/core';
import { filtrerKortPunkter, filtreAktive, STANDARD_KORTFILTRE } from '../kortFiltre';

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

test.each(['A', 'udgave-A'])('linje %s viser linjens personpunkter og alle godser', (linje) => {
  expect(filtrerKortPunkter([foedselA, foedselB, gods], model, { ...STANDARD_KORTFILTRE, linje }))
    .toEqual([foedselA, gods]);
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
