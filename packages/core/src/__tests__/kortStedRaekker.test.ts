import { describe, expect, it } from 'vitest';
import { BEGIVENHED_VERBUM, kortStedEgenskaber, kortStedRaekker, kortStedTalTekst, samlKortSteder } from '../kortSteder';
import type { GeoPoint } from '../types';
import { VIELSE_NAVNE, VIELSE_TILFAELDE } from './kortVielseFixtures';

let taeller = 0;
// Fabrik med opdigtede værdier.
function punkt(over: Partial<GeoPoint> = {}): GeoPoint {
  taeller += 1;
  return {
    placeId: 'pl' + taeller, navn: 'Testby', lat: 55.1, lon: 11.2, kind: 'fødsel', personId: 'p1', estateId: null,
    unionId: null, year: null, aar: [], aarUfuldstaendig: false, stedType: null, omtrentlig: false, laantFra: null,
    ...over,
  };
}
const aar = (fra: number | null, til: number | null = fra) => [{ fra, til, omtrentlig: false, relationId: null }];
const navne: Record<string, string> = { p1: 'Anna Test', p2: 'Bent Test', p3: 'Carl Test', p4: 'Dora Test' };
const navn = (id: string) => navne[id] ?? 'Ukendt person';
const vielse = (o: Partial<GeoPoint> = {}) => punkt({
  kind: 'vielse', personId: null, unionId: 'f1', partnere: ['p1', 'p2'], aar: aar(1783), ...o,
});
const sted = (ps: GeoPoint[], medBegivenheder = false) => samlKortSteder(ps, { medBegivenheder }).steder[0];

describe('BEGIVENHED_VERBUM', () => {
  it('har mobilens verber uændret', () => {
    expect(BEGIVENHED_VERBUM).toEqual({
      estate: 'gods', fødsel: 'født', dåb: 'døbt', død: 'død', begravelse: 'begravet', bisættelse: 'bisat', vielse: 'viet',
    });
  });
});

describe('kortStedRaekker (uden fokus)', () => {
  it('en vielse med to synlige partnere bliver én række, navne alfabetisk', () => {
    const r = kortStedRaekker(sted([vielse({ partnere: ['p2', 'p1'] })]), { navn });
    expect(r).toHaveLength(1);
    expect(r[0]).toMatchObject({ art: 'vielse', fra: 1783, til: 1783 });
    expect(r[0].art === 'vielse' && r[0].partnere).toEqual([{ id: 'p1', navn: 'Anna Test' }, { id: 'p2', navn: 'Bent Test' }]);
  });

  it('samme par gift to gange på samme sted (to unionId) er én række med år-spænd', () => {
    const r = kortStedRaekker(sted([
      vielse({ unionId: 'f1', aar: aar(1783) }), vielse({ unionId: 'f2', aar: aar(1790) }),
    ]), { navn });
    expect(r.filter((x) => x.art === 'vielse')).toHaveLength(1);
    expect(r[0]).toMatchObject({ fra: 1783, til: 1790 });
  });

  it('en vielse med én synlig partner er en personrække med vielsens lag', () => {
    const r = kortStedRaekker(sted([vielse({ partnere: ['p1'] })]), { navn });
    expect(r).toHaveLength(1);
    expect(r[0]).toMatchObject({ art: 'person', id: 'p1', lag: ['vielse'], fra: 1783 });
  });

  it('en vielse uden partnere grupperes på unionId og vises uden navne', () => {
    const r = kortStedRaekker(sted([vielse({ partnere: undefined })]), { navn });
    expect(r).toHaveLength(1);
    expect(r[0]).toMatchObject({ art: 'vielse', partnere: [] });
  });

  it('en person med både fødsel og vielse står i personrække og vielsesrække', () => {
    const r = kortStedRaekker(sted([punkt({ aar: aar(1749) }), vielse()]), { navn });
    expect(r.map((x) => x.art).sort()).toEqual(['person', 'vielse']);
    const p = r.find((x) => x.art === 'person');
    expect(p).toMatchObject({ id: 'p1', lag: ['foedsel'], fra: 1749 });
  });

  it('sorterer efter første år (uden år sidst), så navn; gods sidst', () => {
    const r = kortStedRaekker(sted([
      punkt({ personId: 'p3' }), punkt({ personId: 'p2', aar: aar(1700) }), punkt({ personId: 'p4', aar: aar(1700) }),
      punkt({ kind: 'estate', personId: null, estateId: 'g1', navn: 'Testgaard' }),
    ]), { navn });
    expect(r.map((x) => (x.art === 'person' ? x.id : x.art === 'gods' ? x.navn : '?'))).toEqual(['p2', 'p4', 'p3', 'Testgaard']);
  });

  it('V2: rækken bygges af originalerne, der har passeret periodefilteret, og viser spændet fra aar', () => {
    const f1 = vielse({ unionId: 'f1', year: 1783, aar: aar(1782, 1784), detalje: 'i kirken' });
    const f2 = vielse({ unionId: 'f2', year: 1790, aar: aar(1790), detalje: 'på slottet' });
    const alle = samlKortSteder([f1, f2]).steder[0];
    expect(kortStedRaekker(alle, { navn })[0]).toMatchObject({ fra: 1782, til: 1790, steder: ['Testby (i kirken)', 'Testby (på slottet)'] });
    const periode = samlKortSteder([f1, f2], { periode: { fra: 1780, til: 1785 } }).steder[0];
    const r = kortStedRaekker(periode, { navn });
    expect(r).toHaveLength(1);
    expect(r[0]).toMatchObject({ art: 'vielse', fra: 1782, til: 1784, steder: ['Testby (i kirken)'] });
  });

  it('V3: to vielser med skjulte ægtefæller bliver to rækker (nøgle unionId), uden links', () => {
    const r = kortStedRaekker(sted([
      vielse({ unionId: 'f1', partnere: ['p1'], aar: aar(1783) }), vielse({ unionId: 'f2', partnere: ['p1'], aar: aar(1790) }),
    ]), { navn, fokusPersonId: 'p1' });
    expect(r).toHaveLength(2);
    expect(r.map((x) => x.art === 'vielse' && [x.fra, x.partnere.length])).toEqual([[1783, 0], [1790, 0]]);
  });

  it('V3: uden fokus og uden synlige partnere holdes to unioner adskilt', () => {
    const r = kortStedRaekker(sted([
      vielse({ unionId: 'f1', partnere: [], aar: aar(1783) }), vielse({ unionId: 'f2', partnere: [], aar: aar(1790) }),
    ]), { navn });
    expect(r).toHaveLength(2);
  });

  it('præciseringen står på vielsesrækken; personrækken viser kun egne præciseringer', () => {
    const r = kortStedRaekker(sted([
      vielse({ detalje: 'i slotskapellet' }), punkt({ aar: aar(1749) }),
    ], true), { navn });
    const v = r.find((x) => x.art === 'vielse');
    expect(v && v.art === 'vielse' && v.steder).toEqual(['Testby (i slotskapellet)']);
    const p = r.find((x) => x.art === 'person');
    expect(p && p.art === 'person' && p.steder).toEqual([]);
  });
});

describe('kortStedRaekker (fokus)', () => {
  it('egne begivenheder bliver begivenhedsrækker med tekst pr. art', () => {
    const r = kortStedRaekker(sted([
      punkt({ kind: 'fødsel', aar: aar(1749) }), punkt({ kind: 'død', aar: aar(1815) }),
      punkt({ kind: 'begravelse', lat: 55.1 }),
    ]), { navn, fokusPersonId: 'p1' });
    expect(r.every((x) => x.art === 'begivenhed')).toBe(true);
    expect(r.map((x) => x.art === 'begivenhed' && x.tekst)).toEqual(['Født 1749', 'Død 1815', 'Begravet']);
  });

  it('V1: fødsel og dåb på samme sted bliver to rækker (også uden detalje), præcisering følger begivenheden', () => {
    const f = [punkt({ kind: 'fødsel', aar: aar(1700) }), punkt({ kind: 'dåb', aar: aar(1701) })];
    const r1 = kortStedRaekker(sted(f), { navn, fokusPersonId: 'p1' });
    expect(r1.map((x) => x.art === 'begivenhed' && x.tekst)).toEqual(['Født 1700', 'Døbt']);
    const med = [f[0], { ...f[1], detalje: 'i kirken' }];
    const r2 = kortStedRaekker(sted(med), { navn, fokusPersonId: 'p1' });
    expect(r2.map((x) => x.art === 'begivenhed' && x.steder)).toEqual([[], ['Testby (i kirken)']]);
  });

  it('F2/F3: samme begivenhed fra to udgaver er én række med hele spændet og alle præciseringer', () => {
    const r = kortStedRaekker(sted([
      punkt({ kind: 'fødsel', aar: aar(1699, 1701) }), punkt({ kind: 'fødsel', aar: aar(1700), detalje: 'i kirken' }),
      punkt({ kind: 'dåb', aar: aar(1701) }),
    ]), { navn, fokusPersonId: 'p1' });
    expect(r.map((x) => x.art === 'begivenhed' && [x.noegle, x.tekst, x.fra, x.til, x.steder])).toEqual([
      ['b:fødsel', 'Født 1699–1701', 1699, 1701, ['Testby (i kirken)']],
      ['b:dåb', 'Døbt', 1701, 1701, []],
    ]);
  });

  it('V1: uden fokus samles fødsel og dåb i én personrække med begge lag-år', () => {
    const r = kortStedRaekker(sted([punkt({ kind: 'fødsel', aar: aar(1700) }), punkt({ kind: 'dåb', aar: aar(1701) })]), { navn });
    expect(r).toHaveLength(1);
    expect(r[0]).toMatchObject({ art: 'person', fra: 1700, til: 1701 });
  });

  it('en vielse med fokuspersonen viser ægtefællen alene', () => {
    const r = kortStedRaekker(sted([vielse()]), { navn, fokusPersonId: 'p1' });
    expect(r).toHaveLength(1);
    expect(r[0].art === 'vielse' && r[0].partnere).toEqual([{ id: 'p2', navn: 'Bent Test' }]);
  });

  it('privatliv: er ægtefællen ikke synlig, står der ingen navne', () => {
    const r = kortStedRaekker(sted([vielse({ partnere: ['p1'] })]), { navn, fokusPersonId: 'p1' });
    expect(r).toHaveLength(1);
    expect(r[0]).toMatchObject({ art: 'vielse', partnere: [] });
  });

  it('andre personers punkter er almindelige personrækker', () => {
    const r = kortStedRaekker(sted([punkt({ personId: 'p3' })]), { navn, fokusPersonId: 'p1' });
    expect(r[0]).toMatchObject({ art: 'person', id: 'p3' });
  });
});

describe('seglets tal = antal rækker i boksen (22/12)', () => {
  const tal = (ps: GeoPoint[]) => {
    const s = samlKortSteder(ps).steder[0];
    return { antal: s.antal, pr: s.antalPr };
  };

  it('et sted med kun én vielse er 1 (ikke 2)', () => {
    expect(tal([vielse()])).toEqual({ antal: 1, pr: { personer: 0, vielser: 1, godser: 0 } });
  });

  it('vielse + fødsel for en tredje person = 2 (1 person · 1 vielse)', () => {
    expect(tal([vielse(), punkt({ personId: 'p3', aar: aar(1749) })])).toEqual({
      antal: 2, pr: { personer: 1, vielser: 1, godser: 0 },
    });
  });

  it('en person født og død på stedet er 1', () => {
    expect(tal([punkt({ kind: 'fødsel' }), punkt({ kind: 'død' })])).toEqual({
      antal: 1, pr: { personer: 1, vielser: 0, godser: 0 },
    });
  });

  it('godser tæller 1 pr. gods; samme par gift to gange er 1 vielse', () => {
    expect(tal([
      punkt({ kind: 'estate', personId: null, estateId: 'g1', navn: 'Testgaard' }), vielse({ unionId: 'f1' }), vielse({ unionId: 'f2' }),
    ])).toEqual({ antal: 2, pr: { personer: 0, vielser: 1, godser: 1 } });
  });

  it('klyngernes sum (summen af stedernes antal-egenskab) følger rækkerne', () => {
    const a = [punkt({ kind: 'fødsel' }), punkt({ kind: 'død' })];
    const b = [punkt({ kind: 'fødsel', lat: 56.5 }), punkt({ kind: 'død', lat: 56.5 })];
    const samling = samlKortSteder([...a, ...b]);
    expect(samling.steder.reduce((sum, s) => sum + kortStedEgenskaber(s, false, true).antal, 0)).toBe(2);
  });
});

describe('kortStedTalTekst', () => {
  it('kun ikke-tomme dele, ental og flertal', () => {
    expect(kortStedTalTekst({ personer: 3, vielser: 1, godser: 2 })).toBe('3 personer · 1 vielse · 2 godser');
    expect(kortStedTalTekst({ personer: 1, vielser: 2, godser: 1 })).toBe('1 person · 2 vielser · 1 gods');
    expect(kortStedTalTekst({ personer: 0, vielser: 1, godser: 0 })).toBe('1 vielse');
  });
});

describe('delt vielsesfixture (samme tilfælde køres på mobilens ark)', () => {
  it.each(VIELSE_TILFAELDE)('$navn', (t) => {
    const samling = samlKortSteder(t.punkter, { periode: t.periode ?? null, visUdenAar: t.visUdenAar });
    const s = t.graa ? samling.graa[0] : samling.steder[0];
    const raekker = kortStedRaekker(s, { fokusPersonId: t.fokusPersonId, navn: (id) => VIELSE_NAVNE[id] ?? 'Ukendt person' });
    const vielser = raekker.flatMap((r) => (r.art === 'vielse'
      ? [{ noegle: r.noegle, partnere: r.partnere.map((p) => p.id), fra: r.fra, til: r.til, steder: r.steder }] : []));
    expect(vielser).toEqual(t.forventet.map((f) => ({ noegle: f.noegle, partnere: f.partnere, fra: f.fra, til: f.til, steder: f.steder })));
  });
});
