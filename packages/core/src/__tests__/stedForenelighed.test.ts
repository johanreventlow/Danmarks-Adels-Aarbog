// #731: forenelige steder og forælderkæden. Alle navne og id'er er opdigtede.
import { describe, it, expect, vi } from 'vitest';
import { medForfaedre, navnIndeholder, stederForenelige, type ForaeldreRaekke } from '../stedForenelighed';
import type { StedForFakta, StedForFaktum } from '../editionFacts';

const sted = (stedId: number, navn: string, o: Partial<StedForFaktum> = {}): StedForFaktum => ({ stedId, navn, detalje: null, ...o });

describe('navnIndeholder', () => {
  it.each([
    ['Prøveholm Slot', 'prøveholm', true],
    ['Lundø', 'Lund', false],
    ['Lund', 'Lund Kirke', false],
    ['Prøveholm (Slot)', 'Slot', true],
    ['Testrup-Nord', 'Testrup', true],
    ['Testrup Gamle Kirke', 'Testrup Kirke', false],
    ['Lundø Lund', 'Lund', true],
    ['Lund', '', false],
    ['Lund', '   ', false],
    ['Ørslev Å', 'å', true],
  ])('(%s, %s) = %s', (helhed, del, vent) => expect(navnIndeholder(helhed, del)).toBe(vent));
});

describe('stederForenelige', () => {
  it('samme stedId', () => expect(stederForenelige(sted(1, 'A'), sted(1, 'B'))).toBe(true));
  it('forfader, begge veje', () => {
    const barn = sted(1, 'Alfa', { forfaedre: [2, 3] });
    const foraeldre = sted(3, 'Beta');
    expect(stederForenelige(barn, foraeldre)).toBe(true);
    expect(stederForenelige(foraeldre, barn)).toBe(true);
  });
  it('navn i navn, begge veje', () => {
    expect(stederForenelige(sted(1, 'Nordby'), sted(2, 'Nordby Slot'))).toBe(true);
    expect(stederForenelige(sted(2, 'Nordby Slot'), sted(1, 'Nordby'))).toBe(true);
  });
  it('ellers falsk', () => expect(stederForenelige(sted(1, 'Lund'), sted(2, 'Lundø'))).toBe(false));
  it('direkte forælder er forenelig begge veje', () => {
    const barn = sted(1, 'Alfa', { forfaedre: [2] });
    const foraeldre = sted(2, 'Beta');
    expect(stederForenelige(barn, foraeldre)).toBe(true);
    expect(stederForenelige(foraeldre, barn)).toBe(true);
  });
  it('kaedeUkendt på en af dem er forenelig', () => {
    expect(stederForenelige(sted(1, 'A', { kaedeUkendt: true }), sted(2, 'B'))).toBe(true);
    expect(stederForenelige(sted(1, 'A'), sted(2, 'B', { kaedeUkendt: true }))).toBe(true);
  });
});

describe('medForfaedre', () => {
  const kort = (...e: [string, StedForFaktum][]): StedForFakta => Object.fromEntries(e);
  const raekker = (m: Record<number, number | null>) => async (ids: number[]): Promise<ForaeldreRaekke[]> =>
    ids.filter((i) => i in m).map((i) => ({ id: i, parent_id: m[i] }));

  it('ét stedId pr. type: hent kaldes ikke', async () => {
    const hent = vi.fn();
    const k = kort(['1', sted(5, 'A', { faktatype: 'død' })], ['2', sted(5, 'A', { faktatype: 'død' })]);
    expect(await medForfaedre(k, hent)).toEqual(k);
    expect(hent).not.toHaveBeenCalled();
  });
  it('to forskellige steder af hver sin type: hent kaldes ikke', async () => {
    const hent = vi.fn();
    const k = kort(['1', sted(5, 'A', { faktatype: 'død', parentId: 9 })], ['2', sted(6, 'B', { faktatype: 'fødsel', parentId: 9 })]);
    expect(await medForfaedre(k, hent)).toEqual(k);
    expect(hent).not.toHaveBeenCalled();
  });
  it('to forskellige af samme type: forfaedre i to led', async () => {
    const hent = vi.fn(raekker({ 20: 30, 30: null, 21: 30 }));
    const k = kort(['1', sted(10, 'A', { faktatype: 'død', parentId: 20 })], ['2', sted(11, 'B', { faktatype: 'død', parentId: 21 })]);
    const ud = await medForfaedre(k, hent);
    expect(ud['1'].forfaedre).toEqual([20, 30]);
    expect(ud['2'].forfaedre).toEqual([21, 30]);
    expect(ud['1'].kaedeUkendt).toBeUndefined();
  });
  it('muterer ikke inputtet, og tal som strenge normaliseres', async () => {
    const k = kort(['1', sted(10, 'A', { faktatype: 'død', parentId: 20 })], ['2', sted(11, 'B', { faktatype: 'død', parentId: 21 })]);
    const kopi = JSON.parse(JSON.stringify(k));
    const ud = await medForfaedre(k, async (ids) => ids.map((i) => ({ id: String(i), parent_id: i === 20 || i === 21 ? '30' : null })));
    expect(k).toEqual(kopi);
    expect(ud['1'].forfaedre).toEqual([20, 30]);
  });
  it('cyklus A→B→A afslutter', async () => {
    const hent = vi.fn(raekker({ 1: 2, 2: 1, 3: null }));
    const k = kort(['1', sted(1, 'A', { faktatype: 'død', parentId: 2 })], ['2', sted(3, 'C', { faktatype: 'død', parentId: null })]);
    const ud = await medForfaedre(k, hent);
    expect(ud['1'].forfaedre).toEqual([2]);
    expect(hent.mock.calls.length).toBeLessThanOrEqual(5);
  });
  it('højst 5 kald, 6 led, og loftet giver ikke kaedeUkendt', async () => {
    const hent = vi.fn(async (ids: number[]) => ids.map((i) => ({ id: i, parent_id: i + 1 })));
    const k = kort(['1', sted(100, 'A', { faktatype: 'død', parentId: 101 })], ['2', sted(500, 'B', { faktatype: 'død', parentId: null })]);
    const ud = await medForfaedre(k, hent);
    expect(hent).toHaveBeenCalledTimes(5);
    expect(ud['1'].forfaedre).toEqual([101, 102, 103, 104, 105, 106]);
    expect(ud['1'].kaedeUkendt).toBeUndefined();
  });
  it('manglende led: kaedeUkendt kun på det berørte sted, kendte led bevares', async () => {
    // 20 mangler i svaret; 21 har forælder 30 (toppen)
    const k = kort(['1', sted(10, 'A', { faktatype: 'død', parentId: 20 })], ['2', sted(11, 'B', { faktatype: 'død', parentId: 21 })]);
    const ud = await medForfaedre(k, raekker({ 21: 30, 30: null }));
    expect(ud['1']).toEqual({ ...k['1'], forfaedre: [20], kaedeUkendt: true });
    expect(ud['2']).toEqual({ ...k['2'], forfaedre: [21, 30] });
  });
  it('parent_id = null er en normal top, ikke et manglende led', async () => {
    const k = kort(['1', sted(10, 'A', { faktatype: 'død', parentId: 20 })], ['2', sted(11, 'B', { faktatype: 'død', parentId: 21 })]);
    const ud = await medForfaedre(k, raekker({ 20: null, 21: null }));
    expect(ud['1'].kaedeUkendt).toBeUndefined();
    expect(ud['1'].forfaedre).toEqual([20]);
  });
  it('første kald lykkes, andet giver null: alle får kaedeUkendt og intet andet ændres', async () => {
    const k = kort(['1', sted(10, 'A', { faktatype: 'død', parentId: 20 })], ['2', sted(11, 'B', { faktatype: 'død', parentId: 21 })]);
    let n = 0;
    const ud = await medForfaedre(k, async (ids) => (++n === 1 ? ids.map((i) => ({ id: i, parent_id: i + 10 })) : null));
    expect(ud).toEqual({ '1': { ...k['1'], kaedeUkendt: true }, '2': { ...k['2'], kaedeUkendt: true } });
  });
  it('detaljen overlever', async () => {
    const k = kort(['1', sted(10, 'A', { faktatype: 'død', parentId: 20, detalje: 'koret' })], ['2', sted(11, 'B', { faktatype: 'død', parentId: 21 })]);
    const ud = await medForfaedre(k, raekker({ 20: null, 21: null }));
    expect(ud['1'].detalje).toBe('koret');
  });
  it.each([
    ['null', async () => null],
    ['kast', async () => { throw new Error('net'); }],
  ])('hent giver %s: alle får kaedeUkendt', async (_n, hent) => {
    const k = kort(['1', sted(10, 'A', { faktatype: 'død', parentId: 20 })], ['2', sted(11, 'B', { faktatype: 'død', parentId: 21 })], ['3', sted(12, 'C', { faktatype: 'fødsel' })]);
    const ud = await medForfaedre(k, hent);
    expect(ud).toEqual({
      '1': { ...k['1'], kaedeUkendt: true }, '2': { ...k['2'], kaedeUkendt: true }, '3': { ...k['3'], kaedeUkendt: true },
    });
  });
});
