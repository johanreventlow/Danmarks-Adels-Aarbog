import { expect, test } from 'vitest';
import type { Model } from '@daa/core';
import type { Change } from '../../data/redaktionWrite';
import type { RedPerson } from '../../data/redaktionRead';
import { aarstalslinjer, type AarstalsGrundlag } from '../aarstalstjek';

const p = (id: string, navn: string, born: number | null, doed: number | null = null): RedPerson =>
  ({ id, navn, aar: '', born, doed, levende: false, privat: false, efternavnAfledt: false, staged: false });
const persons = [p('1', 'Far Prøve', 1692), p('2', 'Mor Prøve', 1700, 1740), p('3', 'Barn Prøve', 1730), p('4', 'Ny Prøve', 1868)];
// Modellen: familie 10 med far, mor og ét barn.
const model = { indexes: { unionById: { f10: { id: 'f10', p1: '1', p2: '2' } }, childrenByUnion: { 1: { f10: ['3'] } } } } as unknown as Model;
const grundlag: AarstalsGrundlag = { persons, model, familier: [] };
const dato = (id: string, felt: string, vaerdi: string, over: { art?: 'opretFakta' | 'fakta'; payload?: Record<string, unknown> } = {}): Change =>
  ({ art: 'redigerOplysning', subjektType: 'person', subjektId: id, felt, vaerdi, ...over });
const barn = (barnId: string): Change => ({ art: 'tilfoejBarn', subjektType: 'person', subjektId: '1', payload: { familyId: '10', barnId } });

test('egne år: født efter død giver en linje, også når datoen står i sit eget felt', () => {
  expect(aarstalslinjer(dato('2', 'doed', '3. maj 1690'), grundlag)[0]).toBe('Mor Prøve er født 1700 og død 1690.');
  expect(aarstalslinjer(dato('2', 'doed', 'Prøveby', { payload: { dateRaw: '1690' } }), grundlag)).toHaveLength(2);
  expect(aarstalslinjer(dato('2', 'doed', '1741'), grundlag)).toEqual([]);
  // Den første oplysning i et tomt felt har sin egen handling.
  expect(aarstalslinjer(dato('1', 'doed', '1690', { art: 'fakta' }), grundlag)[0]).toBe('Far Prøve er født 1692 og død 1690.');
  // En rettet læsefejl.
  expect(aarstalslinjer({ art: 'retLaesefejl', subjektType: 'person', subjektId: '1', felt: 'doed', payload: { ny: { date_raw: '1690' } } }, grundlag)[0]).toBe('Far Prøve er født 1692 og død 1690.');
});

test('usikre og ulæselige datoer og andre felter giver intet spørgsmål', () => {
  for (const v of ['før 1690', 'ca. 1690', '1690?', 's.å.', '31. februar 1690', '']) expect(aarstalslinjer(dato('2', 'doed', v), grundlag)).toEqual([]);
  expect(aarstalslinjer(dato('2', 'titel', 'greve 1600'), grundlag)).toEqual([]);
});

test('ny fødsel holdes op mod både forældre og børn', () => {
  expect(aarstalslinjer(dato('3', 'foedt', '1780'), grundlag)).toEqual([
    'Barn Prøve er født 1780, men forælderen Far Prøve er født 1692.', 'Barn Prøve er født 1780, men forælderen Mor Prøve er født 1700 og død 1740.']);
  expect(aarstalslinjer(dato('1', 'foedt', '1735'), grundlag)).toEqual(['Barn Prøve er født 1730, men forælderen Far Prøve er født 1735.']);
});

test('koblinger: nyt barn, ny part og flyttet barn', () => {
  expect(aarstalslinjer(barn('4'), grundlag)).toHaveLength(2);
  expect(aarstalslinjer(barn('3'), grundlag)).toEqual([]);
  expect(aarstalslinjer({ art: 'tilfoejPartner', subjektType: 'person', subjektId: '1', payload: { familyId: '10', personId: '4' } }, grundlag)).toHaveLength(1);
  const flyt: Change = { art: 'flytBarn', subjektType: 'person', subjektId: '1', familyId: '9', tilFamilyId: '10', personId: '4', rolle: 'barn' };
  expect(aarstalslinjer(flyt, grundlag)).toHaveLength(2);
  expect(aarstalslinjer({ ...flyt, rolle: 'adopteret' }, grundlag)).toEqual([]);
});

test('ny person: egne år og den familie, personen kobles til bagefter', () => {
  const opret = (foedtRaw: string, doedRaw = ''): Change => ({ art: 'opretPerson', subjektType: 'person', subjektId: '', payload: { navn: 'Helt Ny', foedtRaw, doedRaw } });
  expect(aarstalslinjer(opret('1890', '1740'), grundlag)).toEqual(['Helt Ny er født 1890 og død 1740.']);
  expect(aarstalslinjer(opret('1868'), grundlag, barn(''))[0]).toBe('Helt Ny er født 1868, men forælderen Far Prøve er født 1692.');
  expect(aarstalslinjer(opret('1731'), grundlag, barn(''))).toEqual([]);
});

test('den åbne persons familie går forud for modellen', () => {
  const aabenFamilie = { personId: '3', familie: { somPartner: [], somBarn: [] } }; // koblingen er netop fjernet
  expect(aarstalslinjer(dato('3', 'foedt', '1780'), { ...grundlag, aabenFamilie })).toEqual([]);
});
