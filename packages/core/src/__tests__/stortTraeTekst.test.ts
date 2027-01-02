// Ordene i det store stamtræ. Alle personer er opdigtede.
import { describe, expect, it } from 'vitest';
import { buildModel, computeRelationship, type AppPerson } from '../index';
import { moedeAner, slaegtskabsSaetning, vejeTekst } from '../stortTraeTekst';
import { vejeOp } from '../stortTrae';

const P = (id: string, name: string, koen: 'mand' | 'kvinde', levende?: boolean): AppPerson => ({ id, name, born: null, died: null, years: '', title: '', bio: '', privat: false, koen, levende });
const par = (union: string, far: string, mor: string, boern: string[]) => boern.flatMap((child) => [far, mor].map((parent) => ({ child, parent, union })));
// Ibs far Otto og mor Anna er fætter og kusine; Jens og Inger er fælles for dem.
const M = buildModel({
  persons: [P('ib', 'Ib', 'mand', true), P('soes', 'Gerda', 'kvinde', true), P('otto', 'Otto', 'mand'), P('anna', 'Anna', 'kvinde'), P('hans', 'Hans', 'mand'), P('maren', 'Maren', 'kvinde'), P('peder', 'Peder', 'mand'), P('ellen', 'Ellen', 'kvinde'), P('jens', 'Jens', 'mand'), P('inger', 'Inger', 'kvinde')],
  unions: [['u1', 'otto', 'anna'], ['u2', 'hans', 'maren'], ['u3', 'peder', 'ellen'], ['u4', 'jens', 'inger']].map(([id, p1, p2]) => ({ id, p1, p2, p2_name: null, year: null })),
  parentChild: [...par('u1', 'otto', 'anna', ['ib', 'soes']), ...par('u2', 'hans', 'maren', ['otto']), ...par('u3', 'peder', 'ellen', ['anna']), ...par('u4', 'jens', 'inger', ['hans', 'ellen'])],
});
const saet = (a: string, b: string, mig: string | null) => slaegtskabsSaetning(M, computeRelationship(M, a, b).lines[0], mig);

describe('slaegtskabsSaetning', () => {
  it('siger »din« til læseren selv og ellers navnet; »er« om en nulevende', () => {
    expect(saet('ib', 'otto', 'ib')).toBe('Otto var din far.');
    expect(saet('ib', 'otto', null)).toBe('Otto var Ibs far.');
    expect(saet('ib', 'soes', 'ib')).toBe('Gerda er din søster.');
    expect(saet('hans', 'ellen', null)).toBe('Ellen var Hans’ søster.');
  });
});

describe('flere veje til samme ane', () => {
  it('kun der, hvor vejene mødes: ikke anerne bag', () => {
    expect(moedeAner(M, 'ib', 3).sort()).toEqual(['inger', 'jens']);
    expect(moedeAner(M, 'ib', 2)).toEqual([]);
  });
  it('siger, hvem hver vej går gennem, og hvilken der er usikker', () => {
    const t = vejeTekst({ ...M, indexes: { ...M.indexes, konfByEdge: { 'hans|jens': 'formodet' } } }, vejeOp(M, 'ib', 'jens'), 'ib');
    expect(t.titel).toBe('Jens står to steder i dit stamtræ.');
    expect(t.tekst).toContain('gennem din mor');
    expect(t.tekst).toMatch(/gennem din far, men den er usikker: at Jens er forælder til Hans, er formodet\./);
    expect(t.tekst.match(/usikker/g)).toHaveLength(1);
  });
});
