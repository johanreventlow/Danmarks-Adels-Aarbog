import { describe, expect, it } from 'vitest';
import { fletDubletter, kortStedEgenskaber, lagFor, samlKortSteder, stedsnoegle, type KortStedSamlet } from '../kortSteder';
import type { GeoKind, GeoPoint } from '../types';

let taeller = 0;
// Fabrik med opdigtede værdier.
function punkt(over: Partial<GeoPoint> = {}): GeoPoint {
  taeller += 1;
  return {
    placeId: 'pl' + taeller,
    navn: 'Testby',
    lat: 55.1,
    lon: 11.2,
    kind: 'fødsel',
    personId: 'p1',
    estateId: null,
    unionId: null,
    year: null,
    aar: [],
    aarUfuldstaendig: false,
    stedType: null,
    omtrentlig: false,
    laantFra: null,
    ...over,
  };
}
const aar = (fra: number | null, til: number | null = fra) => [{ fra, til, omtrentlig: false, relationId: null }];

describe('lagFor', () => {
  it('afbilder alle GeoKind på lag', () => {
    const forventet: Record<GeoKind, string> = {
      fødsel: 'foedsel',
      dåb: 'foedsel',
      vielse: 'vielse',
      død: 'doed',
      begravelse: 'begravelse',
      bisættelse: 'begravelse',
      estate: 'gods',
    };
    for (const [k, v] of Object.entries(forventet)) expect(lagFor(k as GeoKind)).toBe(v);
  });
});

describe('stedsnoegle', () => {
  it('runder til 5 decimaler og normaliserer negativ nul', () => {
    expect(stedsnoegle({ lat: -0.000001, lon: 10 })).toBe('0.00000,10.00000');
  });
});

describe('samlKortSteder', () => {
  it('fødsel og dåb for samme person på samme sted er ét punkt', () => {
    const r = samlKortSteder([punkt({ kind: 'fødsel' }), punkt({ kind: 'dåb' })]);
    expect(r.lagtal.foedsel).toBe(1);
    expect(r.steder[0].antal).toBe(1);
    expect(r.steder[0].punkter.length).toBe(1);
  });

  it('samme person og lag på to koordinater bevares', () => {
    const r = samlKortSteder([punkt({ lat: 55.1 }), punkt({ lat: 56.2 })]);
    expect(r.steder.length).toBe(2);
  });

  it('vielse fra to familierækker med samme par er én', () => {
    const r = samlKortSteder([
      punkt({ kind: 'vielse', personId: null, unionId: 'f1', partnere: ['a', 'b'] }),
      punkt({ kind: 'vielse', personId: null, unionId: 'f2', partnere: ['a', 'b'] }),
    ]);
    expect(r.lagtal.vielse).toBe(1);
    expect(r.steder[0].antal).toBe(1);
  });

  it('vielse med én synlig partner tæller 1', () => {
    const r = samlKortSteder([punkt({ kind: 'vielse', personId: null, unionId: 'f1', partnere: ['a'] })]);
    expect(r.steder[0].antal).toBe(1);
  });

  it('fletning: aar forenes, omtrentlig og aarUfuldstaendig OR, year første ikke-null', () => {
    const [m] = fletDubletter([
      punkt({ kind: 'fødsel', aar: aar(1700), year: null }),
      punkt({ kind: 'dåb', aar: aar(1701), year: 1701, omtrentlig: true, aarUfuldstaendig: true }),
    ]);
    expect(m.aar.map((a) => a.fra)).toEqual([1700, 1701]);
    expect(m.omtrentlig).toBe(true);
    expect(m.aarUfuldstaendig).toBe(true);
    expect(m.year).toBe(1701);
  });

  it('tal = personer + godser, ikke begivenheder', () => {
    const r = samlKortSteder([
      punkt({ kind: 'fødsel' }),
      punkt({ kind: 'død' }),
      punkt({ kind: 'begravelse' }),
      punkt({ kind: 'estate', personId: null, estateId: 'g1', navn: 'Testgods' }),
    ]);
    expect(r.steder[0].antal).toBe(2);
    expect(r.steder[0].lag).toEqual(['foedsel', 'doed', 'begravelse', 'gods']);
  });

  it('slået-fra lag tæller ikke, og en person tæller kun via synlige lag', () => {
    const r = samlKortSteder([punkt({ kind: 'død', personId: 'p1' }), punkt({ kind: 'fødsel', personId: 'p2' })], {
      lag: ['foedsel'],
    });
    expect(r.steder[0].antal).toBe(1);
    expect(r.lagtal.doed).toBe(1); // lagtal gælder alle lag, uafhængigt af lag-valget
  });

  it('periode: blandet sted viser kun punkter i vinduet', () => {
    const p1 = punkt({ kind: 'fødsel', personId: 'p1', aar: aar(1720) });
    const p2 = punkt({ kind: 'død', personId: 'p2' });
    const r = samlKortSteder([p1, p2], { periode: { fra: 1700, til: 1750 } });
    expect(r.steder[0].punkter).toEqual([p1]);
    expect(r.steder[0].antal).toBe(1);
    expect(r.graa).toEqual([]);
  });

  it('periode: sted uden punkter i vinduet er gråt', () => {
    const pts = [punkt({ kind: 'død' })];
    const r = samlKortSteder(pts, { periode: { fra: 1700, til: 1750 } });
    expect(r.graa.length).toBe(1);
    expect(r.steder).toEqual([]);
    const r2 = samlKortSteder(pts, { periode: { fra: 1700, til: 1750 }, visUdenAar: false });
    expect(r2.graa).toEqual([]);
    expect(r2.steder).toEqual([]);
  });

  it('periode: punkt uden for vinduet forsvinder helt', () => {
    const r = samlKortSteder([punkt({ aar: aar(1800) })], { periode: { fra: 1700, til: 1750 } });
    expect(r.steder).toEqual([]);
    expect(r.graa).toEqual([]);
    expect(r.lagtal.foedsel).toBe(0);
  });

  it('lagtal uden vindue tæller også punkter uden år', () => {
    const r = samlKortSteder([punkt({ aar: aar(1800) }), punkt({ personId: 'p2' }), punkt({ kind: 'død' })]);
    expect(r.lagtal.foedsel).toBe(2);
    expect(r.lagtal.doed).toBe(1);
  });

  it('omtrentlig: én usikker gør stedet nogle; alle usikre giver alle', () => {
    const a = punkt({ personId: 'p1', omtrentlig: true });
    const b = punkt({ personId: 'p2' });
    expect(samlKortSteder([a, b]).steder[0].omtrentlig).toBe('nogle');
    expect(samlKortSteder([a]).steder[0].omtrentlig).toBe('alle');
    expect(samlKortSteder([b]).steder[0].omtrentlig).toBe('ingen');
  });

  it('gråt sted med et usikkert punkt har omtrentlig ≠ ingen', () => {
    const r = samlKortSteder([punkt({ omtrentlig: true })], { periode: { fra: 1700, til: 1750 } });
    expect(r.graa[0].omtrentlig).not.toBe('ingen');
  });

  it('navn: ét gods giver godsets navn, ellers hyppigste stednavn, resten i ogsaa', () => {
    const r = samlKortSteder([
      punkt({ kind: 'estate', personId: null, estateId: 'g1', navn: 'Testgods' }),
      punkt({ personId: 'p1', navn: 'Testby' }),
      punkt({ kind: 'død', personId: 'p2', navn: 'Testby' }),
      punkt({ kind: 'død', personId: 'p3', navn: 'Anden by' }),
    ]);
    expect(r.steder[0].navn).toBe('Testgods');
    expect(r.steder[0].ogsaa.sort()).toEqual(['Anden by', 'Testby']);

    const r2 = samlKortSteder([
      punkt({ personId: 'p1', navn: 'Testby' }),
      punkt({ kind: 'død', personId: 'p2', navn: 'Testby' }),
      punkt({ kind: 'død', personId: 'p3', navn: 'Anden by' }),
    ]);
    expect(r2.steder[0].navn).toBe('Testby');
    expect(r2.steder[0].ogsaa).toEqual(['Anden by']);
  });

  it('godsnavne står ikke i ogsaa (boksen lister dem ved navn)', () => {
    const r = samlKortSteder([
      punkt({ kind: 'estate', personId: null, estateId: 'g1', navn: 'Testgods' }),
      punkt({ kind: 'estate', personId: null, estateId: 'g2', navn: 'Andetgods' }),
      punkt({ kind: 'død', personId: 'p2', navn: 'Anden by' }),
    ]);
    expect(r.steder[0].ogsaa).not.toContain('Testgods');
    expect(r.steder[0].ogsaa).not.toContain('Andetgods');
    expect(r.steder[0].navn).toBe('Anden by');
    expect(r.steder[0].ogsaa).toEqual([]);
  });

  it('navne fra en droppet dublet står i ogsaa', () => {
    const r = samlKortSteder([
      punkt({ kind: 'fødsel', personId: 'p1', navn: 'Testby' }),
      punkt({ kind: 'dåb', personId: 'p1', navn: 'Testby kirke' }),
    ]);
    expect(r.steder[0].punkter.length).toBe(1);
    expect(r.steder[0].navn).toBe('Testby');
    expect(r.steder[0].ogsaa).toEqual(['Testby kirke']);
  });

  it('navn ved lige mange: det navn, der står først i input, vinder (ikke fletningens rækkefølge)', () => {
    const r = samlKortSteder([
      punkt({ kind: 'fødsel', personId: 'p1', navn: 'Cby' }),
      punkt({ kind: 'død', personId: 'p2', navn: 'Xby' }),
      punkt({ kind: 'død', personId: 'p3', navn: 'Yby' }),
      punkt({ kind: 'dåb', personId: 'p1', navn: 'Yby' }),
      punkt({ kind: 'begravelse', personId: 'p3', navn: 'Xby' }),
    ]);
    expect(r.steder[0].navn).toBe('Xby');
    expect(r.steder[0].ogsaa).toEqual(['Cby', 'Yby']);
  });

  it('lag: [] giver ingen steder, men lagtal tæller stadig alle lag', () => {
    const r = samlKortSteder([punkt({ kind: 'fødsel' }), punkt({ kind: 'død', personId: 'p2' })], { lag: [] });
    expect(r.steder).toEqual([]);
    expect(r.graa).toEqual([]);
    expect(r.lagtal).toEqual({ foedsel: 1, vielse: 0, doed: 1, begravelse: 0, gods: 0 });
    expect(r.udenAar).toBe(0);
  });

  it('lagtal er uafhængigt af lag-valget, men følger perioden', () => {
    const pts = [
      punkt({ kind: 'fødsel', personId: 'p1', aar: aar(1720) }),
      punkt({ kind: 'død', personId: 'p1', aar: aar(1780), lat: 56.2 }),
    ];
    const periode = { fra: 1700, til: 1750 };
    const alle = samlKortSteder(pts, { periode });
    const kunDoed = samlKortSteder(pts, { periode, lag: ['doed'] });
    expect(kunDoed.lagtal).toEqual(alle.lagtal);
    expect(alle.lagtal.foedsel).toBe(1);
    expect(alle.lagtal.doed).toBe(0);
  });

  describe('udenAar', () => {
    const periode = { fra: 1700, til: 1750 };
    it('tæller samme person på to grå steder én gang', () => {
      const pts = [punkt({ personId: 'p1', lat: 55.1 }), punkt({ personId: 'p1', kind: 'død', lat: 56.2 })];
      const r = samlKortSteder(pts, { periode });
      expect(r.graa.length).toBe(2);
      expect(r.udenAar).toBe(1);
    });
    it('tæller forskellige personer og godser hver for sig', () => {
      const pts = [
        punkt({ personId: 'p1' }),
        punkt({ personId: 'p2', lat: 56.2 }),
        punkt({ kind: 'estate', personId: null, estateId: 'g1', lat: 57.3 }),
      ];
      expect(samlKortSteder(pts, { periode }).udenAar).toBe(3);
    });
    it('beregnes også når visUdenAar er slået fra, og afhænger af de valgte lag', () => {
      const pts = [punkt({ personId: 'p1' }), punkt({ personId: 'p2', kind: 'død', lat: 56.2 })];
      expect(samlKortSteder(pts, { periode, visUdenAar: false }).udenAar).toBe(2);
      expect(samlKortSteder(pts, { periode, visUdenAar: false, lag: ['doed'] }).udenAar).toBe(1);
    });
    it('en vielse uden år tæller begge partnere', () => {
      const r = samlKortSteder([punkt({ kind: 'vielse', personId: null, unionId: 'f1', partnere: ['a', 'b'] })], { periode });
      expect(r.udenAar).toBe(2);
    });
    it('én person med udateret fødsel og vielse tæller 1', () => {
      const r = samlKortSteder([
        punkt({ kind: 'fødsel', personId: 'a', lat: 55.1 }),
        punkt({ kind: 'vielse', personId: null, unionId: 'f1', partnere: ['a'], lat: 56.2 }),
      ], { periode });
      expect(r.udenAar).toBe(1);
    });
    it('er 0 uden periode, og tæller ikke punkter på steder, der har punkter i perioden', () => {
      const udaterede = [punkt({ personId: 'p1' })];
      expect(samlKortSteder(udaterede).udenAar).toBe(0);
      const blandet = [punkt({ personId: 'p1', aar: aar(1720) }), punkt({ personId: 'p2' })];
      expect(samlKortSteder(blandet, { periode }).udenAar).toBe(0);
    });
  });
});

describe('fletDubletter', () => {
  it('ændrer hverken inputlisten eller dens punkter', () => {
    const pts = [
      punkt({ kind: 'fødsel', personId: 'p1', aar: aar(1720), omtrentlig: false }),
      punkt({ kind: 'dåb', personId: 'p1', aar: aar(1721), omtrentlig: true }),
    ];
    const foer = structuredClone(pts);
    const ud = fletDubletter(pts);
    expect(ud.length).toBe(1);
    expect(pts).toEqual(foer);
    expect(ud[0]).not.toBe(pts[0]);
  });
});

describe('kortStedEgenskaber', () => {
  const sted = (over: Partial<KortStedSamlet> = {}): KortStedSamlet => ({
    noegle: '55.10000,11.20000', lat: 55.1, lon: 11.2, navn: 'Testby', ogsaa: [], lag: ['foedsel'], antal: 3, antalPr: { personer: 3, vielser: 0, godser: 0 },
    omtrentlig: 'ingen', punkter: [], originaler: [], ...over,
  });

  it('giver webbens feature-felter', () => {
    const e = kortStedEgenskaber(sted({ lag: ['foedsel', 'vielse'], omtrentlig: 'nogle' }), false, true);
    expect(e).toMatchObject({
      noegle: '55.10000,11.20000', navn: 'Testby', antal: 3, art: 'samlet', variant: 'hul', graa: false, visTal: true,
      l_foedsel: true, l_vielse: true, l_doed: false, l_begravelse: false, l_gods: false,
    });
  });

  it('bruger stedets eneste lag som art og graa varianter for graa steder', () => {
    const e = kortStedEgenskaber(sted({ lag: ['gods'] }), true, false);
    expect(e).toMatchObject({ art: 'gods', variant: 'graa', graa: true, visTal: false, l_gods: true });
    expect(kortStedEgenskaber(sted({ omtrentlig: 'alle' }), true, false).variant).toBe('graa-hul');
    expect(kortStedEgenskaber(sted({ omtrentlig: 'alle' }), false, false).variant).toBe('hul');
    expect(kortStedEgenskaber(sted(), false, false).variant).toBe('fuld');
  });
});
