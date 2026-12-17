import { describe, expect, it } from 'vitest';
import { buildGeo } from '../buildGeo';
import { effektivKoordinat } from '../effektivKoordinat';
import { samlKortSteder } from '../kortSteder';
import { kortSkygger, skyggeRadiusM } from '../skygge';
import type { GeoPoint, RawPlace } from '../types';

const sted = (id: number, over: Partial<RawPlace>): RawPlace => ({
  id, navn: `Sted${id}`, lat: null, lon: null, ...over,
});
const kort = (...ps: RawPlace[]) => new Map(ps.map((p) => [String(p.id), p]));

describe('skyggeRadiusM', () => {
  it('slår typen op, ellers 2000', () => {
    expect(skyggeRadiusM('bydel')).toBe(1000);
    expect(skyggeRadiusM('by')).toBe(2000);
    expect(skyggeRadiusM('kirke')).toBe(2000);
    expect(skyggeRadiusM('sogn')).toBe(3000);
    expect(skyggeRadiusM('gods')).toBe(3000);
    expect(skyggeRadiusM('herred')).toBe(8000);
    expect(skyggeRadiusM('amt')).toBe(8000);
    expect(skyggeRadiusM('mærkelig')).toBe(2000);
    expect(skyggeRadiusM(null)).toBe(2000);
    expect(skyggeRadiusM(undefined)).toBe(2000);
  });
});

describe('effektivKoordinat skyggeM', () => {
  const lån = (type: string | undefined) => {
    const m = kort(
      sted(1, { navn: 'Testby', type, lat: 55, lon: 10, koord_sikkerhed: 'sikker' }),
      sted(2, { navn: 'Prøvegård', parent_id: 1 }),
    );
    return effektivKoordinat('2', m)!.skyggeM;
  };
  it('lånt: radius efter långiverens type', () => {
    expect(lån('by')).toBe(2000);
    expect(lån('sogn')).toBe(3000);
    expect(lån('herred')).toBe(8000);
    expect(lån('amt')).toBe(8000);
    expect(lån('ukendt')).toBe(2000);
  });
  const eget = (over: Partial<RawPlace>) =>
    effektivKoordinat('1', kort(sted(1, { lat: 55, lon: 10, ...over })))!;
  it('eget omtrentligt uden QID: radius efter eget type', () => {
    expect(eget({ type: 'kirke', koord_sikkerhed: 'omtrentlig' }).skyggeM).toBe(2000);
    expect(eget({ type: 'gods', koord_sikkerhed: 'omtrentlig' }).skyggeM).toBe(3000);
    expect(eget({ type: null, koord_sikkerhed: 'omtrentlig' }).skyggeM).toBe(2000);
  });
  it('eget omtrentligt sat af redaktøren: 300 uanset type', () => {
    expect(eget({ type: 'bygning', koord_sikkerhed: 'omtrentlig', koord_kilde: 'redaktoer' }).skyggeM).toBe(300);
    expect(eget({ type: 'gods', koord_sikkerhed: 'omtrentlig', koord_kilde: 'redaktoer' }).skyggeM).toBe(300);
    expect(eget({ type: 'gods', koord_sikkerhed: 'omtrentlig', koord_kilde: 'wikidata' }).skyggeM).toBe(3000);
    expect(eget({ type: 'kirke', koord_sikkerhed: 'sikker', koord_kilde: 'redaktoer' }).skyggeM).toBeNull();
  });
  it('områder får altid skygge efter typen, også med sikkert punkt og QID', () => {
    expect(eget({ type: 'by', koord_sikkerhed: 'sikker', wikidata_qid: 'Q1' }).skyggeM).toBe(2000);
    expect(eget({ type: 'bydel', koord_sikkerhed: 'sikker' }).skyggeM).toBe(1000);
    expect(eget({ type: 'sogn', koord_sikkerhed: 'sikker' }).skyggeM).toBe(3000);
    expect(eget({ type: 'herred', koord_sikkerhed: 'sikker' }).skyggeM).toBe(8000);
    expect(eget({ type: 'amt', koord_sikkerhed: 'sikker' }).skyggeM).toBe(8000);
    expect(eget({ type: 'by', koord_sikkerhed: 'omtrentlig', koord_kilde: 'redaktoer' }).skyggeM).toBe(2000);
  });
  it('områder får hult segl, også med sikkert punkt; gods og kirke med sikkert punkt får fuldt (PE 17/12)', () => {
    for (const type of ['bydel', 'by', 'sogn', 'herred', 'amt']) {
      expect(eget({ type, koord_sikkerhed: 'sikker', wikidata_qid: 'Q1' }).omtrentlig).toBe(true);
    }
    expect(eget({ type: 'gods', koord_sikkerhed: 'sikker' }).omtrentlig).toBe(false);
    expect(eget({ type: 'kirke', koord_sikkerhed: 'sikker' }).omtrentlig).toBe(false);
    expect(eget({ type: null, koord_sikkerhed: 'sikker' }).omtrentlig).toBe(false);
  });
  it('omtrentlig by med QID: områdereglen vinder (2000)', () => {
    const r = eget({ type: 'by', koord_sikkerhed: 'omtrentlig', wikidata_qid: 'Q1' });
    expect(r.skyggeM).toBe(2000);
    expect(r.omtrentlig).toBe(true);
  });
  it('kirke uden punkt låner fra sikker by: 2000 og hult', () => {
    const m = kort(
      sted(1, { navn: 'Testby', type: 'by', lat: 55, lon: 10, koord_sikkerhed: 'sikker', wikidata_qid: 'Q1' }),
      sted(2, { navn: 'Prøvekirke', type: 'kirke', parent_id: 1 }),
    );
    const r = effektivKoordinat('2', m)!;
    expect(r.skyggeM).toBe(2000);
    expect(r.omtrentlig).toBe(true);
  });
  it('punkter (gods, kirke, bygning, gade) med sikkert punkt: ingen skygge', () => {
    for (const type of ['gods', 'kirke', 'bygning', 'gade', null]) {
      expect(eget({ type, koord_sikkerhed: 'sikker' }).skyggeM).toBeNull();
    }
  });
  it('lånt fra et redaktørpunkt: långiverens type, ikke 300', () => {
    const m = kort(
      sted(1, { navn: 'Testby', type: 'by', lat: 55, lon: 10, koord_sikkerhed: 'omtrentlig', koord_kilde: 'redaktoer' }),
      sted(2, { navn: 'Prøvegård', parent_id: 1 }),
    );
    expect(effektivKoordinat('2', m)!.skyggeM).toBe(2000);
  });
  it('eget omtrentligt med QID: ingen skygge', () => {
    const r = eget({ type: 'gods', koord_sikkerhed: 'omtrentlig', wikidata_qid: 'Q1' });
    expect(r.skyggeM).toBeNull();
    expect(r.omtrentlig).toBe(true);
  });
});

describe('buildGeo skyggeM for gods', () => {
  const geo = (places: RawPlace[], estate: { sted_id?: number; godssted_id?: number }) =>
    buildGeo({
      facts: [], persons: [], unions: [], places,
      estates: [{ id: 1, navn: 'Prøvegods', slags: null, ...estate }],
    }).byEstate['1'];

  it('via sogn med et omtrentligt redaktørpunkt: sognets 3000, ikke 300', () => {
    const p = geo([sted(1, { type: 'sogn', lat: 55, lon: 10, koord_sikkerhed: 'omtrentlig', koord_kilde: 'redaktoer' })], { sted_id: 1 });
    expect(p.skyggeM).toBe(3000);
  });

  it('via sogn med eget sikkert punkt: 3000', () => {
    const p = geo([sted(1, { type: 'sogn', lat: 55, lon: 10, koord_sikkerhed: 'sikker' })], { sted_id: 1 });
    expect(p.skyggeM).toBe(3000);
  });
  it('via sogn der selv låner fra by: 2000', () => {
    const p = geo([
      sted(1, { type: 'by', lat: 55, lon: 10, koord_sikkerhed: 'sikker' }),
      sted(2, { type: 'sogn', parent_id: 1 }),
    ], { sted_id: 2 });
    expect(p.skyggeM).toBe(2000);
  });
  it('godssted der låner fra sogn: 3000', () => {
    const p = geo([
      sted(1, { type: 'sogn', lat: 55, lon: 10, koord_sikkerhed: 'sikker' }),
      sted(2, { type: 'gods', parent_id: 1 }),
    ], { godssted_id: 2 });
    expect(p.skyggeM).toBe(3000);
  });
  it('godssted eget sikkert: null', () => {
    const p = geo([sted(1, { type: 'gods', lat: 55, lon: 10, koord_sikkerhed: 'sikker' })], { godssted_id: 1 });
    expect(p.skyggeM).toBeNull();
  });
});

const gp = (over: Partial<GeoPoint>): GeoPoint => ({
  placeId: '1', navn: 'Testby', lat: 55, lon: 10, kind: 'fødsel', personId: 'p1', estateId: null,
  unionId: null, year: null, aar: [], aarUfuldstaendig: false, stedType: null, omtrentlig: false,
  laantFra: null, ...over,
});

describe('samlKortSteder skyggeM', () => {
  it('sogn-sted med sikkert fødselspunkt + gods via sognet: 3000', () => {
    const geo = buildGeo({
      facts: [{ id: 1, subjekt_type: 'person', subjekt_id: 'p1', faktatype: 'fødsel', sted_id: 1 }],
      persons: [{ id: 'p1', born: 1900, died: 1950 } as never],
      unions: [],
      places: [sted(1, { type: 'sogn', lat: 55, lon: 10, koord_sikkerhed: 'sikker' })],
      estates: [{ id: 1, navn: 'Prøvegods', slags: null, sted_id: 1 }],
    });
    const { steder } = samlKortSteder(geo.points);
    expect(steder).toHaveLength(1);
    expect(steder[0].skyggeM).toBe(3000);
  });
  it('flettede punkter: største skyggeM', () => {
    const { steder } = samlKortSteder([gp({ skyggeM: 2000 }), gp({ personId: 'p2', skyggeM: 3000 })]);
    expect(steder[0].skyggeM).toBe(3000);
  });
  it('sammenflettede dubletter: største skyggeM', () => {
    const { steder } = samlKortSteder([gp({ skyggeM: 2000 }), gp({ skyggeM: 3000 }), gp({ skyggeM: null })]);
    expect(steder[0].skyggeM).toBe(3000);
  });
  it('uden usikre punkter: null', () => {
    const { steder } = samlKortSteder([gp({})]);
    expect(steder[0].skyggeM).toBeNull();
  });
});

describe('kortSkygger', () => {
  it('r22 ved ækvator', () => {
    const [r] = kortSkygger([{ lat: 0, lon: 0, skyggeM: 1000 }]);
    expect(r.r22).toBeCloseTo(1000 / 0.018661, 2);
  });
  it('lat 60 giver dobbelt r22', () => {
    const a = kortSkygger([{ lat: 0, lon: 5, skyggeM: 1000 }])[0].r22;
    const b = kortSkygger([{ lat: 60, lon: 5, skyggeM: 1000 }])[0].r22;
    expect(b / a).toBeCloseTo(2, 5);
  });
  it('udelader null/undefined skyggeM og polare lat; bevarer lat/lon', () => {
    const ud = kortSkygger([
      { lat: 1, lon: 2, skyggeM: null },
      { lat: 1, lon: 2 },
      { lat: 90, lon: 2, skyggeM: 1000 },
      { lat: -89.95, lon: 2, skyggeM: 1000 },
      { lat: 55.5, lon: 10.25, skyggeM: 2000 },
    ]);
    expect(ud).toHaveLength(1);
    expect(ud[0].lat).toBe(55.5);
    expect(ud[0].lon).toBe(10.25);
  });
});
