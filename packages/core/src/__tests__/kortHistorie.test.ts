import { describe, expect, it } from 'vitest';
import { buildModel } from '../buildModel';
import { anekreds, godsHistorie, godsPeriodeAar, kortetsVaaben, kortkreds, kredsensGeo, moedeTekst, punktSlaegter, stedetsForbindelser, stedetsSlaegter } from '../kortHistorie';
import type { Geo, GeoPoint } from '../types';

const person = (id: string, koen: 'mand' | 'kvinde' = 'mand', died: number | null = 1750) => ({ id, name: `Prøve ${id}`, born: 1700, died, years: '', title: '', bio: '', privat: false, koen });
const punkt = (p: Partial<GeoPoint>): GeoPoint => ({
  placeId: 'x', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: null, estateId: null, unionId: null, year: null,
  stedType: 'by', omtrentlig: false, laantFra: null, aar: [], aarUfuldstaendig: false, ...p,
});
const aar = (fra: number | null, til = fra, omtrentlig = false) => [{ fra, til, omtrentlig, relationId: null }];
// jeg ← far + mor; far ← farfar + farmor (formodet); mor ← farmor (sikker). soester er fars søster.
const grund = buildModel({
  persons: [person('jeg'), person('far'), person('mor', 'kvinde'), person('farfar'), person('farmor', 'kvinde'), person('soester', 'kvinde'), person('fremmed')],
  unions: [{ id: 'f1', p1: 'far', p2: 'mor', year: null }, { id: 'f2', p1: 'farfar', p2: 'farmor', year: null }, { id: 'f3', p1: 'farmor', p2: null, year: null }],
  parentChild: [
    { parent: 'far', child: 'jeg', union: 'f1' }, { parent: 'mor', child: 'jeg', union: 'f1' },
    { parent: 'farfar', child: 'far', union: 'f2' }, { parent: 'farmor', child: 'far', union: 'f2', konfidens: 'formodet' },
    { parent: 'farfar', child: 'soester', union: 'f2' }, { parent: 'farmor', child: 'mor', union: 'f3' },
  ],
} as unknown as Parameters<typeof buildModel>[0]);
const model = {
  ...grund,
  lineage: { byPerson: { far: ['slaegt:1:lineage:11'], farfar: ['slaegt:1:lineage:11'], mor: ['slaegt:2:lineage:21'] }, list: [], navn: {} },
};
const slaegter = [{ id: '1', slug: 'ask', navn: 'Ask' }, { id: '2', slug: 'birk', navn: 'Birk' }];

describe('kredsen om en person', () => {
  it('tæller led op og vælger den sikre af to lige lange veje', () => {
    const k = anekreds(model, 'jeg');
    expect([...k.keys()].sort()).toEqual(['far', 'farfar', 'farmor', 'jeg', 'mor']);
    expect(k.get('farmor')).toEqual({ led: 2, usikker: false, barn: 'mor' });
    expect(anekreds(model, 'far').get('farmor')!.usikker).toBe(true);
    expect(anekreds(model, 'findes-ikke').size).toBe(0);
  });
  it('egne, aner og aner med familier', () => {
    expect([...kortkreds(model, 'jeg', 'egne')]).toEqual(['jeg']);
    expect(kortkreds(model, 'jeg', 'aner').has('soester')).toBe(false);
    expect(kortkreds(model, 'jeg', 'familier').has('soester')).toBe(true);
    expect(kortkreds(model, 'jeg', 'familier').has('fremmed')).toBe(false);
  });
  it('steder: kredsens begivenheder, vielser og ejede godser', () => {
    const p = [punkt({ personId: 'far' }), punkt({ personId: 'fremmed' }), punkt({ kind: 'vielse', partnere: ['far', 'mor'] }), punkt({ kind: 'estate', estateId: 'g' }), punkt({ kind: 'estate', estateId: 'h' })];
    const geo: Geo = { points: p, byPerson: {}, byEstate: { g: p[3], h: p[4] } };
    const ud = kredsensGeo(geo, kortkreds(model, 'jeg', 'aner'), [{ id: 'g', ejerIds: ['farfar'] }, { id: 'h', ejerIds: ['fremmed'] }], model);
    expect(ud.points).toEqual([p[0], p[2], p[3]]);
  });
});

describe('stedetsForbindelser', () => {
  it('nærmeste først, i tidsorden, med vejen ned til udgangspunktet; andre nævnes ikke', () => {
    const f = stedetsForbindelser(model, anekreds(model, 'jeg'), [
      punkt({ kind: 'død', personId: 'farfar', aar: aar(1750) }), punkt({ kind: 'fødsel', personId: 'farfar', aar: aar(1700, 1700, true) }),
      punkt({ kind: 'vielse', partnere: ['far', 'mor'], aar: aar(1730) }), punkt({ personId: 'fremmed' }),
    ], [{ personId: 'farfar', periode: '1720-†' }, { personId: 'fremmed', periode: '' }]);
    expect(f.map((x) => [x.id, x.ord, x.gjorde])).toEqual([
      ['far', 'far', 'blev viet her i 1730'], ['mor', 'mor', 'blev viet her i 1730'],
      ['farfar', 'farfar', 'blev født her omkring 1700, døde her i 1750 og står som ejer (1720-†)'],
    ].map((r) => (r[0] === 'farfar' ? [r[0], f[2].ord, r[2]] : r)));
    expect(f[2].vej).toEqual(['jeg', 'far', 'farfar']);
  });
  it('fødsel og dåb samme sted nævnes hver for sig med egne år', () => {
    expect(stedetsForbindelser(model, anekreds(model, 'jeg'), [punkt({ personId: 'far', aar: aar(1700) }), punkt({ kind: 'dåb', personId: 'far', aar: aar(1701) })], [])[0].gjorde)
      .toBe('blev født her i 1700 og blev døbt her i 1701');
  });
  it('en formodet vej er usikker', () => {
    expect(stedetsForbindelser(model, anekreds(model, 'far'), [punkt({ personId: 'farmor' })], [])[0]).toMatchObject({ usikker: true, gjorde: 'blev født her' });
  });
});

describe('slægter, der mødes', () => {
  const af = punktSlaegter(model, slaegter, [{ id: 'g', ejerIds: ['far', 'mor'] }]);
  const tekst = (p: GeoPoint[]) => moedeTekst(p, af, stedetsSlaegter(p, af, ['ask', 'birk']));
  it('siger, hvad mødet består i', () => {
    expect(tekst([punkt({ kind: 'vielse', partnere: ['far', 'mor'], aar: aar(1730) })])).toBe('Gift med hinanden her i 1730');
    expect(tekst([punkt({ kind: 'estate', estateId: 'g' })])).toBe('Begge har ejet godset');
    expect(tekst([punkt({ kind: 'død', personId: 'far' }), punkt({ kind: 'begravelse', personId: 'mor' })])).toBe('Begge har døde eller begravede her');
    expect(tekst([punkt({ kind: 'fødsel', personId: 'far' }), punkt({ kind: 'død', personId: 'mor' })])).toBe('Forskellige begivenheder');
  });
  it('én slægt er intet møde, og en ægtefælle uden slægt giver ingen', () => {
    expect(tekst([punkt({ personId: 'far' })])).toBeNull();
    expect(tekst([punkt({ kind: 'vielse', partnere: ['far', 'fremmed'] })])).toBeNull();
  });
});

describe('kortetsVaaben', () => {
  const g = [{ id: 'g', ejerIds: ['far', 'mor'] }];
  const steder = [[punkt({ kind: 'estate', estateId: 'g' })], [punkt({ personId: 'far' })], [punkt({ personId: 'fremmed' })]];
  it('de valgte slægter', () => {
    expect(kortetsVaaben(steder, model, slaegter, g, { slugs: ['birk', 'ask'] })).toEqual({ slugs: ['birk', 'ask'], prSted: [['birk', 'ask'], ['ask'], []] });
  });
  it('en kreds: kun dens egnes slægter, den hyppigste først', () => {
    expect(kortetsVaaben(steder, model, slaegter, g, { kreds: new Set(['far']) })).toEqual({ slugs: ['ask'], prSted: [['ask'], ['ask'], []] });
  });
});

describe('godsHistorie', () => {
  const ejer = (personId: string, periode: string) => ({ personId, navn: `Prøve ${personId}`, years: '', linje: null, periode, aar: null });
  const vis = (r: ReturnType<typeof ejer>[]) => godsHistorie(r, model, slaegter).perioder.map((p) => [p.slags === 'hul' ? 'hul' : p.navn, godsPeriodeAar(p)]);
  it('samler samme slægt, viser huller og sætter navn på en ejer uden slægt', () => {
    expect(vis([ejer('farfar', '1700-1720'), ejer('far', '1720-†'), ejer('mor', '1780-1790'), ejer('fremmed', '1790-1800')]))
      .toEqual([['Ask', '1700–1750'], ['hul', '1750–1780'], ['Birk', '1780–1790'], ['Prøve fremmed', '1790–1800']]);
  });
  it('en ukendt slutning er ikke et hul', () => {
    expect(vis([ejer('far', '1700'), ejer('mor', '1780-1790')])).toEqual([['Ask', 'fra 1700'], ['Birk', '1780–1790']]);
  });
  it('en ejer uden slutår sletter ikke, hvad en tidligere ejer dækker', () => {
    expect(vis([ejer('far', '1700-1800'), ejer('mor', '1710'), ejer('fremmed', '1720-1730'), ejer('jeg', '1740-1750')]).map(([n]) => n)).not.toContain('hul');
  });
  it('tæller ejere uden årstal, og andelene summerer til 1', () => {
    const h = godsHistorie([ejer('far', '1700-1700'), ejer('mor', '1701-1801'), ejer('fremmed', '')], model, slaegter);
    expect(h.udenAar).toBe(1);
    expect(h.perioder.every((p) => p.andel > 0.01)).toBe(true);
    expect(h.perioder.reduce((a, p) => a + p.andel, 0)).toBeCloseTo(1);
    expect(godsHistorie([], model, slaegter)).toEqual({ perioder: [], udenAar: 0 });
  });
});
