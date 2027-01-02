import { expect, test, vi } from 'vitest';
import type { PersonFamilie } from '@daa/core';

vi.mock('../../data/redaktionRead', () => ({ fetchPersonFamilie: vi.fn(), fetchSammeSomPar: vi.fn() }));
import { aarbogFor, kunPaaAndenPost, sammePerson } from '../andrePosterData';

const par = [{ aId: '1', bId: '2' }, { aId: '3', bId: '2' }, { aId: '11', bId: '12' }, { aId: '21', bId: '22' }];
const p = (personId: string) => ({ personId, navn: `Eksempel ${personId}`, aar: '', konfidens: null, ordinal: null });
const familie = (...somPartner: [string, string[], string[]][]): PersonFamilie => ({ somBarn: [],
  somPartner: somPartner.map(([familyId, partnere, boern]) => ({ familyId, type: 'vielse', partnere: partnere.map(p), boern: boern.map((b) => ({ ...p(b), rolle: 'barn' })) })) });
const vist = (her: PersonFamilie, anden: PersonFamilie) => kunPaaAndenPost(her, anden, par).map((u) => [u.familyId, u.boern.map((b) => b.personId)]);

test('sammePerson finder også en post, der kun er koblet gennem en tredje', () => {
  expect([...sammePerson(par, '1')].sort()).toEqual(['1', '2', '3']);
  expect([...sammePerson(par, '99')]).toEqual(['99']);
});

test('samme ægtefælle og barn i den anden årbog vises ikke; et barn, der mangler her, gør', () => {
  const her = familie(['a', ['11'], ['21']]);
  expect(vist(her, familie(['b', ['12'], ['22']]))).toEqual([]);
  expect(vist(her, familie(['b', ['12'], ['22', '30']]))).toEqual([['b', ['30']]]);
});

test('et forhold med en anden part vises; et tomt forhold uden part gør ikke', () => {
  const her = familie(['a', [], []]);
  expect(vist(her, familie(['b', ['40'], []], ['c', [], ['30']], ['d', [], []]))).toEqual([['b', []], ['c', ['30']]]);
});

test('aarbogFor giver årbogens navn og plads; en post uden årbog giver null', () => {
  const model = { udgaver: [{ sourceId: '8', label: 'DAA Eksempel', aar: 1950 }], udgaveForPersonRaekke: { 1: '8', 2: '8' },
    bogNrBy: { 1: [{ sourceId: '8', linje: 'V', nr: 12, nrLabel: null }] } } as never;
  expect(aarbogFor(model, '1')).toEqual({ navn: 'DAA Eksempel', plads: 'linje V, nr. 12' });
  expect(aarbogFor(model, '2')).toEqual({ navn: 'DAA Eksempel', plads: '' });
  expect(aarbogFor(model, '3')).toBeNull();
  expect(aarbogFor(null, '1')).toBeNull();
});
