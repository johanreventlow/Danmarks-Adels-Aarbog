// Flyttet fra web/src/data/__tests__/soeg.test.ts (mobil-paritet, bid 9); adressens grammatik testes fortsat i web.
import { describe, expect, it } from 'vitest';
import { buildModel, type AppPerson } from '../index';
import type { Model } from '../types';
import { byggStaveordbog, ingenTitel, levetid, matchNavn, roererPerioden, soeg, stavemaader, STANDARD_FILTRE } from '../soeg';

const P = (id: string, name: string, born: number | null = null, died: number | null = null): AppPerson =>
  ({ id, name, born, died, years: '', title: '', bio: '', privat: false, koen: null });

describe('matchNavn', () => {
  it('rang efter hvor søgeordet står; fremhævning af den bogstavrette forekomst', () => {
    expect(matchNavn('Conradina Augusta', 'conrad')).toEqual({ rang: 0, maerker: [[0, 6]] });
    expect(matchNavn('Greve Conrad de Reventlow', 'conrad')).toEqual({ rang: 1, maerker: [[6, 12]] });
    expect(matchNavn('Hans Falconrad', 'conrad')).toEqual({ rang: 2, maerker: [[8, 14]] });
  });
  it('flere søgeord hver for sig, også med titel imellem', () => {
    expect(matchNavn('Greve Conrad de Reventlow', 'conrad reventlow')).toEqual({ rang: 3, maerker: [[6, 12], [16, 25]] });
  });
  it('foldet match uden fremhævning', () => {
    expect(matchNavn('Detlef Reventlow', 'detlev')).toEqual({ rang: 4, maerker: [] });
    expect(matchNavn('Detlef Reventlow', 'reventlov')).toEqual({ rang: 4, maerker: [] });
    expect(matchNavn('Detlef Reventlow', 'holck')).toBeNull();
  });
});

describe('levetid', () => {
  it('åbent endepunkt regnes et menneskeliv fra det kendte; uden årstal kan personen ikke placeres', () => {
    expect(levetid({ born: 1640, died: 1708 })).toEqual([1640, 1708]);
    expect(levetid({ born: null, died: 1708 })).toEqual([1608, 1708]);
    expect(levetid({ born: 1640, died: null })).toEqual([1640, 1740]);
    expect(levetid({ born: null, died: null })).toBeNull();
  });
  it('spændet tæller med, når det rører perioden', () => {
    const p = { born: 1640, died: 1708 };
    expect(roererPerioden(p, 1700, 1900)).toBe(true);
    expect(roererPerioden(p, 1708, null)).toBe(true);
    expect(roererPerioden(p, 1709, null)).toBe(false);
    expect(roererPerioden(p, null, 1639)).toBe(false);
    expect(roererPerioden({ born: null, died: null }, 1600, 1700)).toBeNull();
    expect(roererPerioden({ born: null, died: null }, null, null)).toBe(true);
  });
  it('en usikker dato tæller i hele sin bredde (fixturens »† 1406/1410«)', () => {
    const p = { born: null, died: 1406, doedSpaend: [1406, 1410] as [number, number] };
    expect(levetid(p)).toEqual([1306, 1410]);
    expect(roererPerioden(p, 1408, 1409)).toBe(true);
    expect(roererPerioden({ born: null, died: 1406 }, 1408, 1409)).toBe(false); // uden spændet: kun 1406
  });
});

describe('soeg', () => {
  const model = buildModel({
    persons: [P('1', 'Greve Conrad de Reventlow', 1640, 1708), P('2', 'Conrad Georg Reventlow', 1749, 1815),
      P('3', 'Anna Conradina', null, null), P('4', 'Detlef Reventlow', 1700, null)],
    unions: [], parentChild: [],
  }) as unknown as Model;
  model.lineage = { byPerson: { 1: ['L5'], 2: ['L5'], 4: ['L3'] }, list: [], navn: { L5: 'V. linje', L3: 'III. linje' } } as never;
  const godser = [{ id: 'e1', navn: 'Conradsborg', slags: 'gods', ownerCount: 2 }, { id: 'e2', navn: 'Clausholm', slags: 'gods', ownerCount: 4 }];
  const f = (x: Partial<typeof STANDARD_FILTRE>) => ({ ...STANDARD_FILTRE, ...x });

  it('bedste match først; personer og godser; linjens navn følger med', () => {
    const r = soeg(model, godser, f({ q: 'conrad' }));
    expect(r.personer.map((p) => p.id)).toEqual(['2', '3', '1']);
    expect(r.personer.find((p) => p.id === '1')?.linje).toBe('V. linje');
    expect(r.godser.map((g) => g.navn)).toEqual(['Conradsborg']);
  });
  it('linje og levetid filtrerer kun personer; godser udelades så; personer uden årstal tælles', () => {
    expect(soeg(model, godser, f({ q: 'conrad', linje: 'L5' })).personer.map((p) => p.id)).toEqual(['2', '1']);
    const r = soeg(model, godser, f({ q: 'conrad', fra: 1700, til: 1720 }));
    expect(r.personer.map((p) => p.id)).toEqual(['1']);
    expect(r.udenAar).toBe(1);
    expect(r.godser).toEqual([]);
  });
  it('bm=1 i et delt link hos en læser uden bogmærker filtrerer ikke', () => {
    expect(soeg(model, godser, f({ q: 'conrad', bm: true })).personer).toHaveLength(3);
  });
  it('uden søgeord: kun personer, medmindre besiddelser vælges; type=godser fra før 7a forstås', () => {
    expect(soeg(model, godser, f({})).godser).toEqual([]);
    expect(soeg(model, godser, f({ type: 'besiddelser' })).godser.map((g) => g.navn)).toEqual(['Clausholm', 'Conradsborg']);
  });
  it('linjefiltret er kanonisk: én chip finder personer fra alle udgaver, også via en ældre udgavenøgle (I-1)', () => {
    const m = { ...model, lineage: {
      byPerson: { 1: ['K:2018'], 2: ['K:1939'], 4: ['L:2018'] }, navn: { 'K:2018': 'V. linje', 'K:1939': 'V. linje', K: 'V. linje' },
      list: [{ linje: 'K', count: 2, headId: '1', navn: 'V. linje' }], kanonisk: { 'K:2018': 'K', 'K:1939': 'K', 'L:2018': 'L' },
    } } as Model;
    expect(soeg(m, godser, f({ q: 'conrad', linje: 'K' })).personer.map((p) => p.id)).toEqual(['2', '1']);
    expect(soeg(m, godser, f({ q: 'conrad', linje: 'K:2018' })).personer.map((p) => p.id)).toEqual(['2', '1']);
  });
  it('bogmærker og sortering efter fødeår', () => {
    expect(soeg(model, godser, f({ bm: true }), new Set(['4', '2'])).personer.map((p) => p.id)).toEqual(['2', '4']);
    expect(soeg(model, godser, f({ sort: 'foedt' })).personer.map((p) => p.id)).toEqual(['1', '4', '2', '3']);
  });
});

describe('stavemaader', () => {
  const navne = ['Conrad Reventlow', 'Detlef Reventlow', 'Anna Holck', 'Adelheid de Reventlou', 'Conradt Holck'];
  it('review 37 Y7: en forudbygget ordbog giver samme forslag som navnelisten', () => {
    const ordbog = byggStaveordbog(navne);
    for (const q of ['Revenlow', 'Reventlow', 'Reventlou', 'conrad reventlou', 'Conrad', 'Xyzzy']) {
      expect(stavemaader(ordbog, q)).toEqual(stavemaader(navne, q));
    }
  });
  it('»Revenlow« (ingen træffere) foreslår de nærmeste ord', () => {
    expect(stavemaader(navne, 'Revenlow')).toEqual(['Reventlow', 'Reventlou']); // nærmeste først
  });
  it('»Reventlow« og »Reventlou« peger på hinanden (foldning alene gør dem ikke ens)', () => {
    expect(matchNavn('Adelheid de Reventlou', 'reventlow')).toBeNull();
    expect(stavemaader(navne, 'Reventlow')).toEqual(['Reventlou']);
    expect(stavemaader(navne, 'Reventlou')).toEqual(['Reventlow']);
  });
  it('kun det første ord med naboer skiftes; ord, søgningen allerede rammer, foreslås ikke', () => {
    expect(stavemaader(navne, 'conrad reventlou')).toEqual(['conrad Reventlow']);
    expect(stavemaader(navne, 'Conrad')).toEqual([]); // Conradt indeholder søgeordet og findes allerede
    expect(stavemaader(navne, 'Xyzzy')).toEqual([]);
  });
  it('det søgeord, der intet rammer, skiftes først; korte ord får ingen naboer', () => {
    const flere = [...navne, 'Otto Reventlow', 'Otte Holck', 'Ida Holck'];
    expect(stavemaader(flere, 'Otto Revenlow')).toEqual(['Otto Reventlow', 'Otto Reventlou']);
    expect(stavemaader(flere, 'Otto')).toEqual([]);
    expect(stavemaader(flere, 'Ida')).toEqual([]);
  });
  it('kønsvarianter er andre navne, ikke stavemåder', () => {
    const ns = ['Christian Holck', 'Christina Holck', 'Christine Holck', 'Benedict Holck', 'Benedicte Holck', 'Frederik Holck', 'Fredrik Holck', 'Friderike Holck'];
    expect(stavemaader(ns, 'Christian')).toEqual([]);
    expect(stavemaader(ns, 'Benedicte')).toEqual([]);
    expect(stavemaader(ns, 'Frederik')).toEqual(['Fredrik']);
  });
});

describe('besiddelser i søgningen (delt med mobilen, bid 9)', () => {
  const model = buildModel({ persons: [P('1', 'Detlev Reventlow', 1700, 1760)], unions: [], parentChild: [] }) as unknown as Model;
  const godser = [{ id: 'e1', navn: 'Ålholm', slags: 'gods', ownerCount: 1 }, { id: 'e2', navn: 'Æbelø', slags: 'gods', ownerCount: 0 }];
  it('en anden stavemåde (aa/å) finder godset uden fremhævning; en bogstavret søgning fremhæver', () => {
    expect(soeg(model, godser, { ...STANDARD_FILTRE, q: 'aalholm' }).godser).toEqual([{ id: 'e1', navn: 'Ålholm', slags: 'gods', ejere: 1, maerker: [], rang: 4 }]);
    expect(soeg(model, godser, { ...STANDARD_FILTRE, q: 'æbel' }).godser.map((g) => [g.navn, g.maerker])).toEqual([['Æbelø', [[0, 4]]]]);
  });
  it('Detlef finder Detlev (navnevarianter)', () => {
    expect(soeg(model, godser, { ...STANDARD_FILTRE, q: 'detlef' }).personer.map((p) => p.id)).toEqual(['1']);
  });
});

describe('årstal i søgeordet (#444): født eller død det år', () => {
  const model = buildModel({
    persons: [P('1', 'Christian Reventlow', 1748, 1827), P('2', 'Christian Reventlow', 1671, 1738),
      P('3', 'Anna Reventlow', 1700, 1748), P('4', 'Christian Holck', 1748, null), P('5', 'Ida Reventlow', null, null),
      { ...P('6', 'Frederik Reventlow', 1747, 1800), foedtSpaend: [1747, 1749] }],
    unions: [], parentChild: [],
  }) as unknown as Model;
  const godser = [{ id: 'e1', navn: 'Christiansholm', slags: 'gods', ownerCount: 1 }];
  const ids = (q: string) => soeg(model, godser, { ...STANDARD_FILTRE, q }).personer.map((p) => p.id).sort();

  it('navn + årstal: kun den, der er født eller død det år', () => {
    expect(ids('christian reventlow 1748')).toEqual(['1']);
    expect(ids('reventlow 1748')).toEqual(['1', '3', '6']); // født 1748, død 1748, født 1747/49
    expect(ids('reventlow 1738')).toEqual(['2']);
  });
  it('årstallet kan stå først, og alene finder det alle født eller død det år', () => {
    expect(ids('1748 christian')).toEqual(['1', '4']);
    expect(ids('1748')).toEqual(['1', '3', '4', '6']);
  });
  it('to årstal: født det ene og død det andet', () => {
    expect(ids('christian 1748 1827')).toEqual(['1']);
    expect(ids('christian 1748 1738')).toEqual([]);
  });
  it('personer uden årstal og levende i året rammes ikke; godser udelades, når der søges på år', () => {
    expect(ids('reventlow 1760')).toEqual([]);
    const r = soeg(model, godser, { ...STANDARD_FILTRE, q: 'christian 1748' });
    expect(r.godser).toEqual([]);
    expect(r.udenAar).toBe(0);
  });
  it('fremhævningen gælder kun navnet', () => {
    const r = soeg(model, godser, { ...STANDARD_FILTRE, q: 'christian 1827' });
    expect(r.personer.map((p) => [p.id, p.maerker])).toEqual([['1', [[0, 9]]]]);
  });
  it('overskriften ved intet fundet: årstallet står ikke i »hedder« (#444)', () => {
    const t = (x: Partial<typeof STANDARD_FILTRE>) => ingenTitel({ ...STANDARD_FILTRE, ...x });
    expect(t({ q: 'revenlow' })).toBe('Ingen hedder »revenlow«');
    expect(t({ q: 'zz', type: 'besiddelser' })).toBe('Ingen besiddelse hedder »zz«');
    expect(t({ q: 'reventlow 1760' })).toBe('Ingen hedder »reventlow« og er født eller død 1760');
    expect(t({ q: 'christian 1748 1738', type: 'personer' })).toBe('Ingen person hedder »christian« og er født eller død 1748 og 1738');
    expect(t({ q: '1760' })).toBe('Ingen er født eller død 1760');
    expect(t({ q: '', linje: 'K' })).toBe('Ingen passer til afgrænsningen');
  });
  it('to- og femcifrede tal er ikke årstal', () => {
    expect(ids('reventlow 17')).toEqual([]);
    expect(ids('reventlow 17480')).toEqual([]);
  });
});
