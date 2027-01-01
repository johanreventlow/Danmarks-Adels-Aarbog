// Kortredaktørens rækker (#602): et gods vises ved sognets EFFEKTIVE punkt (eget, ellers lånt fra dets forælder).
import { describe, expect, it, vi } from 'vitest';
import type { KortGods, KortListe, KortSted } from '../../../data/kortredaktoer';
import { byggRaekker, filtrerOgSorter } from '../kortRaekke';

vi.mock('../../../supabase', () => ({ supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

const sted = (id: string, navn: string, over: Partial<KortSted> = {}): KortSted => ({
  id, navn, type: 'by', parent_id: null, lat: null, lon: null, koord_kilde: null, koord_sikkerhed: null,
  wikidata_qid: null, fakta: 0, godser: 0, godssted_for: [], laast_7b: false, ...over,
});
const gods = (id: string, navn: string, over: Partial<KortGods> = {}): KortGods => ({
  id, navn, slags: 'gård', sted_id: null, ejerforhold: 1, laast_7b: false, ...over,
});

describe('byggRaekker: godser', () => {
  it('et gods i et sogn med eget punkt er »lånt« ved sognet', () => {
    const liste: KortListe = {
      steder: [sted('1', 'Testsogn', { type: 'sogn', lat: 55, lon: 10 })],
      godser: [gods('9', 'Testgård', { sted_id: '1' })],
    };
    const g = byggRaekker(liste).find((r) => r.kind === 'gods')!;
    expect(g).toMatchObject({ status: 'laant', laantFra: 'Testsogn', center: [10, 55] });
  });

  it('et gods i et sogn, der selv låner sin forælders punkt, er »lånt« — ikke »mangler«', () => {
    const liste: KortListe = {
      steder: [
        sted('1', 'Testherred', { type: 'herred', lat: 56, lon: 11 }),
        sted('2', 'Testsogn', { type: 'sogn', parent_id: '1' }),
      ],
      godser: [gods('9', 'Testgård', { sted_id: '2' })],
    };
    const g = byggRaekker(liste).find((r) => r.kind === 'gods')!;
    expect(g).toMatchObject({ status: 'laant', laantFra: 'Testherred', center: [11, 56] });
  });

  it('et gods uden sted, eller i et sogn uden punkt og uden punkt hos forælderen, mangler', () => {
    const liste: KortListe = {
      steder: [sted('2', 'Testsogn', { type: 'sogn' })],
      godser: [gods('8', 'Testgård A', { sted_id: '2' }), gods('9', 'Testgård B')],
    };
    const gs = byggRaekker(liste).filter((r) => r.kind === 'gods');
    expect(gs.map((r) => r.status)).toEqual(['mangler', 'mangler']);
    expect(gs.every((r) => r.center === null)).toBe(true);
  });
});

it('navneform_i_kortredaktoeren: søgningen bruger navneformerne og de fælles regler', () => {
  const raekker = byggRaekker({ steder: [sted('1', 'Prøveby'), sted('2', 'Testby')], godser: [gods('9', 'Testgård')] });
  const fundet = (q: string) => filtrerOgSorter(raekker, 'alle', q, new Map([['1', ['Gammelprøve']]])).map((r) => r.noegle);
  expect(fundet('gammelprøve')).toEqual(['sted:1']);
  expect(fundet('test')).toEqual(['gods:9', 'sted:2']);
  expect(fundet('')).toHaveLength(3);
});
