import { describe, expect, it } from 'vitest';
import { kortAfstand, valgteSlaegtersGeo } from '../kortvalg';
import { buildModel } from '../buildModel';
import type { Geo, GeoPoint } from '../types';

const person = (id: string) => ({ id, name: `Prøve ${id}`, born: 1700, died: 1750, years: '', title: '', bio: '', privat: false });
const punkt = (p: Partial<GeoPoint>): GeoPoint => ({
  placeId: 'x', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: null, estateId: null, unionId: null, year: null,
  stedType: 'by', omtrentlig: false, laantFra: null, aar: [], aarUfuldstaendig: false, ...p,
});
const model = {
  ...buildModel({ persons: ['a', 'b'].map(person), unions: [], parentChild: [] }),
  lineage: { byPerson: { a: ['slaegt:1:lineage:11'], b: ['slaegt:2:lineage:21'] }, list: [], navn: {} },
};
const slaegter = [{ id: '1', slug: 'ask', navn: 'Ask' }, { id: '2', slug: 'birk', navn: 'Birk' }];
const besiddelser = [{ id: 'ga', ejerIds: ['a'] }, { id: 'gb', ejerIds: ['b'] }, { id: 'ingen', ejerIds: [] }];
const gods = (estateId: string) => punkt({ kind: 'estate', estateId, placeId: estateId });
const [pa, pb] = ['a', 'b'].map((personId) => punkt({ personId }));
const geo: Geo = {
  points: [pa, pb, ...['ga', 'gb', 'ingen'].map(gods)], byPerson: { a: [pa], b: [pb] },
  byEstate: Object.fromEntries(['ga', 'gb', 'ingen'].map((id) => [id, gods(id)])),
};
const ider = (g: Geo) => g.points.map((p) => p.estateId ?? p.personId);

describe('valgteSlaegtersGeo', () => {
  it('uden valg er alt med, også besiddelsen uden slægt', () => {
    expect(valgteSlaegtersGeo(geo, model, besiddelser, [], slaegter)).toBe(geo);
  });
  it('en eller flere slægter: deres personer og besiddelser; den uden slægt er ikke med', () => {
    expect(ider(valgteSlaegtersGeo(geo, model, besiddelser, ['ask'], slaegter))).toEqual(['a', 'ga']);
    expect(ider(valgteSlaegtersGeo(geo, model, besiddelser, ['ask', 'birk'], slaegter))).toEqual(['a', 'b', 'ga', 'gb']);
  });
  it('med én synlig slægt deles intet op', () => {
    expect(valgteSlaegtersGeo(geo, model, besiddelser, ['ask'], slaegter.slice(0, 1))).toBe(geo);
  });
});

it('kortAfstand: landsdele, så godser, så alt', () => {
  expect([5, 6.4, 6.5, 8.9, 9, 15].map(kortAfstand)).toEqual(['landsdele', 'landsdele', 'godser', 'godser', 'alt', 'alt']);
});
