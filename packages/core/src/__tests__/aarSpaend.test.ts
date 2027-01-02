import { expect, test } from 'vitest';
import {
  aartierFordeling, begivenhedsSpaend, datoRaekkerTilGeoDatoer, ejerskabsSpaend, flytPeriode,
  type AppPerson, type GeoDato, type GeoEjerskab,
} from '../index';

const person: AppPerson = {
  id: 'p1', name: 'Prøveperson', born: null, died: null, years: '', title: '', bio: '', privat: false,
};
const tomDato: GeoDato = {
  date_min: null, date_max: null, date_qualifier: null, date_certainty: null, date_raw: null, omstridt: false,
};
const eksaktDato = { ...tomDato, date_min: '1720-03-20', date_max: '1720-03-20' };

test.each([
  ['1640', [1640, 1640], false],
  ['ca. 1640', [1640, 1640], true],
  ['ABT 1767', [1767, 1767], true],
  ['ABT. 1767', [1767, 1767], true],
  ['før 1640', [1640, 1640], true],
  ['efter 1640', [1640, 1640], true],
  ['1640?', [1640, 1640], true],
  ['1406/1410', [1406, 1410], true],
] as const)('fødsel bruger livsdatoens spænd og forbehold (%s)', (foedtTekst, [fra, til], omtrentlig) => {
  expect(begivenhedsSpaend('fødsel', undefined, { ...person, foedtTekst, foedtSpaend: [fra, til] }))
    .toEqual({ fra, til, omtrentlig, relationId: null });
});

test('død bruger personens dødsspænd', () => {
  expect(begivenhedsSpaend('død', undefined, { ...person, foedtSpaend: [1640, 1640], doedSpaend: [1700, 1700] }))
    .toEqual({ fra: 1700, til: 1700, omtrentlig: false, relationId: null });
});

test.each(['vielse', 'dåb'] as const)('%s bruger den valgte påstands dato', (kind) => {
  expect(begivenhedsSpaend(kind, eksaktDato, person))
    .toEqual({ fra: 1720, til: 1720, omtrentlig: false, relationId: null });
});

test('en eksakt ISO-dato i råteksten har et sikkert år', () => {
  const dato = { ...eksaktDato, date_qualifier: 'exact', date_raw: '1720-03-20' };
  expect(begivenhedsSpaend('vielse', dato, undefined))
    .toEqual({ fra: 1720, til: 1720, omtrentlig: false, relationId: null });
});

test.each([
  { date_qualifier: 'about' },
  { date_certainty: 'uncertain' },
  { date_certainty: 'ambiguous' },
  { date_raw: 'Gift ca. 1720' },
  { omstridt: true },
])('valgt påstand med %j giver et omtrentligt spænd', (forbehold) => {
  expect(begivenhedsSpaend('vielse', { ...eksaktDato, ...forbehold }, undefined))
    .toEqual({ fra: 1720, til: 1720, omtrentlig: true, relationId: null });
});

test('påstandens årsspænd kan have én åben ende', () => {
  const dato = { ...tomDato, date_max: '1720-12-31', date_qualifier: 'before' };
  expect(begivenhedsSpaend('dåb', dato, person))
    .toEqual({ fra: null, til: 1720, omtrentlig: true, relationId: null });
});

test('en påstand mellem to forskellige år giver et omtrentligt spænd', () => {
  const dato = { ...eksaktDato, date_max: '1722-03-20', date_qualifier: 'between' };
  expect(begivenhedsSpaend('vielse', dato, undefined))
    .toEqual({ fra: 1720, til: 1722, omtrentlig: true, relationId: null });
});

test('dåb med s.å. opløses mod fødslen', () => {
  const dato = { ...tomDato, date_raw: 'døbt 20. marts s.å.' };
  expect(begivenhedsSpaend('dåb', dato, { ...person, foedtTekst: '14. jan. 1720' }))
    .toEqual({ fra: 1720, til: 1720, omtrentlig: false, relationId: null });
});

test('dåb med s.d. opløses som på personsiden, når fødslen har året først', () => {
  const dato = { ...tomDato, date_raw: 'døbt s.d.' };
  expect(begivenhedsSpaend('dåb', dato, { ...person, foedtTekst: '1720 (14. jan.)' }))
    .toEqual({ fra: 1720, til: 1720, omtrentlig: false, relationId: null });
});

test.each([undefined, 'ca. 1720', 'ABT 1720', '21. marts 1720', '1720 (juni)'])('dåb med s.å. forkaster en ubrugelig reference (%s)', (foedtTekst) => {
  const dato = { ...tomDato, date_raw: 'døbt 20. marts s.å.' };
  expect(begivenhedsSpaend('dåb', dato, { ...person, foedtTekst })).toBeNull();
});

test.each(['begravelse', 'bisættelse'] as const)('%s med s.å. opløses mod døden', (kind) => {
  const dato = { ...tomDato, date_raw: 'bisat 7. febr. s.å.' };
  expect(begivenhedsSpaend(kind, dato, { ...person, doedTekst: '2. jan. 1790' }))
    .toEqual({ fra: 1790, til: 1790, omtrentlig: false, relationId: null });
});

const ejerskab: GeoEjerskab = {
  relationId: 'r1', personId: 'p1', estateId: 'g1',
  ejerperiode_start_min: null, ejerperiode_start_max: null,
  ejerperiode_end_min: null, ejerperiode_end_max: null, ejerperiode_type: null,
};

test.each(['closed', 'floruit'])('%s bruger startens tidligste og slutningens seneste år', (ejerperiode_type) => {
  expect(ejerskabsSpaend({
    ...ejerskab, ejerperiode_type,
    ejerperiode_start_min: '1667-01-01', ejerperiode_start_max: '1667-12-31',
    ejerperiode_end_min: '1668-01-01', ejerperiode_end_max: '1668-12-31',
  }, person)).toEqual({ fra: 1667, til: 1668, omtrentlig: false, relationId: 'r1' });
});

test('until_event med årsgrænse ved ejerens død', () => {
  const ejer = { ...person, doedSpaend: [1699, 1700] satisfies [number, number] };
  const periode = { ...ejerskab, ejerperiode_type: 'until_event', ejerperiode_start_min: '1667-01-01' };
  expect(ejerskabsSpaend(periode, ejer)).toEqual({ fra: 1667, til: 1700, omtrentlig: true, relationId: 'r1' });
});

test('open_start bruger det tidligste fødselsår', () => {
  const ejer = { ...person, foedtSpaend: [1380, 1381] satisfies [number, number] };
  const periode = { ...ejerskab, ejerperiode_type: 'open_start', ejerperiode_end_max: '1421-12-31' };
  expect(ejerskabsSpaend(periode, ejer)).toEqual({ fra: 1380, til: 1421, omtrentlig: true, relationId: 'r1' });
});

test.each(['open_end', 'ongoing'])('%s bruger det seneste dødsår eller en åben ende', (ejerperiode_type) => {
  const ejer = { ...person, doedSpaend: [1759, 1760] satisfies [number, number] };
  const periode = { ...ejerskab, ejerperiode_type, ejerperiode_start_min: '1716-01-01' };
  expect(ejerskabsSpaend(periode, ejer)).toEqual({ fra: 1716, til: 1760, omtrentlig: true, relationId: 'r1' });
  expect(ejerskabsSpaend(periode, person)).toEqual({ fra: 1716, til: null, omtrentlig: true, relationId: 'r1' });
});

test('»-1490-†« starter ved ejerens fødsel (regel D) og er omtrentlig', () => {
  const ejer = { ...person, foedtSpaend: [1470, 1471] satisfies [number, number], doedSpaend: [1510, 1510] satisfies [number, number] };
  const periode = { ...ejerskab, ejerperiode_type: 'until_event', ejerperiode_start_max: '1490-12-31' };
  expect(ejerskabsSpaend(periode, ejer)).toEqual({ fra: 1470, til: 1510, omtrentlig: true, relationId: 'r1' });
});

test('uden fødselsår bruges »senest«-starten (-1492-1493), og spændet er omtrentligt', () => {
  const periode = { ...ejerskab, ejerperiode_type: 'closed', ejerperiode_start_max: '1492-12-31',
    ejerperiode_end_min: '1493-01-01', ejerperiode_end_max: '1493-12-31' };
  expect(ejerskabsSpaend(periode, person)).toEqual({ fra: 1492, til: 1493, omtrentlig: true, relationId: 'r1' });
});

test('uden ejerperiode bruges ejerens levetid', () => {
  expect(ejerskabsSpaend(ejerskab, { ...person, foedtSpaend: [1640, 1642], doedSpaend: [1698, 1700] }))
    .toEqual({ fra: 1640, til: 1700, omtrentlig: true, relationId: 'r1' });
});

test.each([null, 'until_event'])('ejerskab uden nogen kendt ende (%s) giver intet spænd', (ejerperiode_type) => {
  expect(ejerskabsSpaend({ ...ejerskab, ejerperiode_type }, person)).toBeNull();
});

test('kun kendte fakta med en valgt påstand får en dato', () => {
  const { omstridt: _omstridt, ...dato } = eksaktDato;
  expect(datoRaekkerTilGeoDatoer(
    [{ id: 1 }, { id: '2' }, { id: 3 }, { id: 4 }, { id: 5 }],
    [
      { target_id: '1', valgt_assertion_id: 10, status: 'omstridt' },
      { target_id: 2, valgt_assertion_id: '11', status: 'afklaret' },
      { target_id: 3, valgt_assertion_id: null, status: 'omstridt' },
      { target_id: 4, valgt_assertion_id: 12, status: 'afklaret' },
      { target_id: 5, valgt_assertion_id: 10, status: null },
      { target_id: 6, valgt_assertion_id: 10, status: 'afklaret' },
    ],
    [{ id: '10', ...dato }, { id: 11, ...dato }],
  )).toEqual({ 1: { ...dato, omstridt: true }, 2: { ...dato, omstridt: false } });
});

test('aartierFordeling: tæller hvert årti, et spænd rører, og holder tomme årtier med', () => {
  expect(aartierFordeling([{ fra: 1699, til: 1701 }, { fra: null, til: 1725 }, { fra: null, til: null }]))
    .toEqual([[1690, 1], [1700, 1], [1710, 0], [1720, 1]]);
  expect(aartierFordeling([])).toEqual([]);
});

test('flytPeriode: håndtagene står mindst ét årti fra hinanden og kan ikke krydse', () => {
  expect(flytPeriode({ fra: 1700, til: 1799 }, 'fra', 1750)).toEqual({ fra: 1750, til: 1799 });
  expect(flytPeriode({ fra: 1700, til: 1799 }, 'fra', 1850)).toEqual({ fra: 1790, til: 1799 });
  expect(flytPeriode({ fra: 1700, til: 1799 }, 'til', 1750)).toEqual({ fra: 1700, til: 1749 });
  expect(flytPeriode({ fra: 1700, til: 1799 }, 'til', 1600)).toEqual({ fra: 1700, til: 1709 });
});
