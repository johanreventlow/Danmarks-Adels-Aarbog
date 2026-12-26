// Slægterne på læserens sider. Opdigtede slægter og personer.
import { describe, expect, it } from 'vitest';
import { EMPTY_GEO, slaegtensPersoner, slaegtsnavnePrSlaegt, STANDARDSLAEGT, type GeoPoint } from '@daa/core';
import { besiddelsensSlaegter, ikkeUdgivne, synligeVaaben, personSlaegter, slaegtensGeo, slaegtOgLinje, standardSlaegtId, traeSlug, vaabensSlaegter } from '../slaegter';
import { SLAEGTER, STANDARD_SLAEGT, type Slaegt } from '../nav';
import type { EstateItem } from '../public';
import type { Model } from '../types';

const R: Slaegt = { id: '1', slug: 'reventlow', navn: 'Reventlow' };
const ASK: Slaegt = { id: '2', slug: 'ask', navn: 'Ask' };
const BIRK: Slaegt = { id: '3', slug: 'birk', navn: 'Birk', ikkeUdgivet: true };
const ALLE = [ASK, BIRK, R];

// r: Reventlow · a: Ask · b: Birk (ikke udgivet) · ra: født i Reventlow og Ask. Uden linje: gr ⚭ r · ga ⚭ a · gb ⚭ b · begge ⚭ r og a · fri.
const linje = (s: number) => `slaegt:${s}:lineage:${s}0`;
const model = {
  byId: Object.fromEntries(['r', 'a', 'b', 'ra', 'gr', 'ga', 'gb', 'begge', 'fri'].map((id) => [id, { id }])),
  lineage: { byPerson: { r: [linje(1)], a: [linje(2)], b: [linje(3)], ra: [linje(1), linje(2)] }, list: [], navn: {}, raekker: [] },
  slaegtsnavne: { 1: 'Reventlow', 2: 'Ask', 3: 'Birk' },
  indexes: {
    spousesBy: Object.fromEntries(Object.entries({ r: ['gr', 'begge'], a: ['ga', 'begge'], b: ['gb'], gr: ['r'], ga: ['a'], gb: ['b'], begge: ['r', 'a'] })
      .map(([k, v]) => [k, v.map((id) => ({ id }))])),
    parentsByChild: {}, childIdx: {}, medforaeldreBy: {},
  },
} as unknown as Model;

describe('personens slægter', () => {
  const navne = (id: string, slaegter: readonly Slaegt[] = ALLE) => personSlaegter(model, id, slaegter).map((s) => [s.navn, s.slaegt?.slug ?? null]);
  it('egne slægter i slægternes orden; en ægtefælle uden linje har ingen', () => {
    expect(navne('ra')).toEqual([['Ask', 'ask'], ['Reventlow', 'reventlow']]);
    expect(navne('ga')).toEqual([]);
  });
  it('en slægt, listen ikke har bekræftet, nævnes aldrig; standardslægten har altid sin', () => {
    expect(navne('a', SLAEGTER)).toEqual([]);
    expect(navne('ra', SLAEGTER)).toEqual([['Reventlow', 'reventlow']]);
    expect(navne('ra', [ASK, R])).toEqual([['Ask', 'ask'], ['Reventlow', 'reventlow']]);
    expect(navne('b', [ASK, R])).toEqual([]);
  });
  it('mærket »ikke udgivet« følger personen, og en ægtefælle familien', () => {
    expect(ikkeUdgivne(model, 'b', ALLE)).toEqual(['Birk']);
    expect(ikkeUdgivne(model, 'gb', ALLE)).toEqual(['Birk']);
    expect(ikkeUdgivne(model, 'begge', ALLE)).toEqual([]);
    expect(ikkeUdgivne(model, 'r', ALLE)).toEqual([]);
  });
  it('slægt og linje under et navn: kun når der er flere, og ikke samme navn to gange', () => {
    expect(slaegtOgLinje(model, 'a', 'Den unge linje', [R])).toBe('Den unge linje');
    expect(slaegtOgLinje(model, 'a', 'Den unge linje', ALLE)).toBe('Ask · Den unge linje');
    expect(slaegtOgLinje(model, 'a', 'Ask', ALLE)).toBe('Ask');
    expect(slaegtOgLinje(model, 'a', 'Ask til Skov', ALLE)).toBe('Ask til Skov'); // linjen siger allerede slægten
    expect(slaegtOgLinje(model, 'a', 'Askholm', ALLE)).toBe('Ask · Askholm');
    expect(slaegtOgLinje(model, 'ra', 'Ask til Skov', ALLE)).toBe('Ask, Reventlow · Ask til Skov'); // født i to: begge nævnes
    expect(slaegtOgLinje(model, 'fri', null, ALLE)).toBeNull();
  });
});

describe('»Vis i stamtræet«', () => {
  const mål = (id: string, slaegter: readonly Slaegt[] = ALLE) => traeSlug(model, id, slaegter);
  it('egen slægt; født i to: den første i alfabetet', () => {
    expect(mål('a')).toBe('ask');
    expect(mål('ra')).toBe('ask');
  });
  it('ægtefælle uden linje: familiens slægt, når der er præcis én; ellers træet uden slægt', () => {
    expect(mål('ga')).toBe('ask');
    expect(mål('begge')).toBeNull();
    expect(mål('fri')).toBeNull();
  });
  it('læseren bliver i den slægt, hun står i, når personen er på dens sider', () => {
    expect(traeSlug(model, 'ra', ALLE, { slug: 'reventlow', personer: new Set(['ra']) })).toBe('reventlow');
    expect(traeSlug(model, 'a', ALLE, { slug: 'reventlow', personer: new Set(['r']) })).toBe('ask');
  });
  it('med én slægt, også mens listen hentes, er alt som før', () => {
    for (const liste of [[R], SLAEGTER]) for (const id of ['r', 'gr', 'fri', 'a']) expect(mål(id, liste)).toBe('reventlow');
  });
});

describe('standardslægtens id, før listen er hentet', () => {
  it('findes på navnet, eller som den eneste slægt', () => {
    expect(standardSlaegtId(model)).toBe('1');
    expect(standardSlaegtId({ lineage: { byPerson: { x: [linje(7)] }, list: [], navn: {} } })).toBe('7');
    expect(standardSlaegtId({ slaegtsnavne: { 7: 'Ask' }, lineage: { byPerson: { x: [linje(7)] }, list: [], navn: {} } })).toBeNull(); // en ny slægts kreds
    expect(standardSlaegtId({ lineage: { byPerson: { x: [linje(7), linje(8)] }, list: [], navn: {} } })).toBeNull();
  });
  it('en skjult slægts rod forveksles ikke', () =>
    expect(standardSlaegtId({ slaegtsnavne: slaegtsnavnePrSlaegt([{ id: 1, slaegt_id: 9, slaegtsnavn: 'Ask' }, { id: 2, slaegt_id: 4, slaegtsnavn: 'Reventlow' }]) })).toBe('4'));
});

it('våben: gennem slægten eller en linje; en linje uden kendt slægt giver en kobling uden slægt', () => {
  const m = vaabensSlaegter({
    koblinger: [{ vaabenId: 'v1', ejerType: 'slaegt', ejerId: '1' }, { vaabenId: 'v1', ejerType: 'lineage', ejerId: '20' }, { vaabenId: 'v2', ejerType: 'lineage', ejerId: '99' }] as never,
    linjer: [{ id: '20', slaegtId: '2' }, { id: '99' }],
  });
  expect([...m.get('v1')!]).toEqual(['1', '2']);
  expect([...m.get('v2')!]).toEqual([]);
});

it('våbenkort: kun synlige slægters; standardslægtens bliver, når listen ikke kunne hentes', () => {
  const v = (id: string) => ({ id, navn: id });
  const data = { vaaben: ['r1', 'a1', 'fri'].map(v), grundlag: {
    koblinger: [{ vaabenId: 'r1', ejerType: 'slaegt', ejerId: '1' }, { vaabenId: 'a1', ejerType: 'slaegt', ejerId: '2' }], linjer: [], medierPrVaaben: {},
  } } as never;
  const vis = (slaegter: readonly Slaegt[], standardId: string | null, kun: string | null = null) =>
    synligeVaaben(data, slaegter, standardId, kun).map((x) => [x.id, x.slaegtSlug ?? null]);
  expect(vis([ASK, R], null)).toEqual([['r1', null], ['a1', 'ask'], ['fri', null]]);
  expect(vis([ASK, R], null, 'ask')).toEqual([['a1', 'ask']]);
  expect(vis([R], null)).toEqual([['r1', null], ['fri', null]]);
  expect(vis(SLAEGTER, '1')).toEqual([['r1', null], ['fri', null]]); // listen fejlede: id'et kendes fra modellen
});

describe('besiddelser', () => {
  const af = (ejerIds?: string[], m: Model = model) => besiddelsensSlaegter({ ejerIds } as unknown as EstateItem, m, ALLE).map((s) => s.slug);
  it('følger ejernes egen slægt (også en, der er lagt sammen); uden ejere står de hos standardslægten', () => {
    expect(af(['gammel'], { ...model, canonicalIdById: { gammel: 'a' } })).toEqual(['ask']);
    expect(af(['ra'])).toEqual(['ask', 'reventlow']);
    expect(af(['r', 'a'])).toEqual(['ask', 'reventlow']);
    for (const ingen of [['fri'], [], undefined]) expect(af(ingen)).toEqual(['reventlow']);
  });
  it('en ejer uden slægt følger familien', () => {
    expect(af(['ga'])).toEqual(['ask']);
    expect(af(['begge'])).toEqual(['ask', 'reventlow']);
  });
  it('far i én slægt og barn i en anden: hver sine, selv om de står på hinandens sider', () => {
    const m = { ...model, indexes: { ...model.indexes, childIdx: { r: ['a'] }, parentsByChild: { a: ['r'] } } } as unknown as Model;
    expect(slaegtensPersoner(m, '2').has('r')).toBe(true);
    expect(af(['r'], m)).toEqual(['reventlow']);
    expect(af(['a'], m)).toEqual(['ask']);
  });
});

it('kortet på en slægts side: dens personer, vielser og besiddelser', () => {
  const p = (x: Partial<GeoPoint>) => ({ personId: null, estateId: null, ...x }) as GeoPoint;
  const geo = { ...EMPTY_GEO, points: [p({ placeId: '1', personId: 'a' }), p({ placeId: '2', personId: 'r' }), p({ placeId: '3', partnere: ['r', 'a'] }), p({ placeId: '4', estateId: '7' }), p({ placeId: '5', estateId: '8' })] };
  expect(slaegtensGeo(geo, new Set(['a']), new Set(['7'])).points.map((x) => x.placeId)).toEqual(['1', '3', '4']);
});

it('standardslægten er den samme i web (nav.ts, som startpakken bruger) og i kernen', () => {
  expect(SLAEGTER).toEqual([STANDARDSLAEGT]);
  expect(STANDARD_SLAEGT).toBe(STANDARDSLAEGT.slug);
});
