// Flyttet fra web/src/data/__tests__/soeg.test.ts (mobil-paritet, bid 9); adressens grammatik testes fortsat i web.
import { describe, expect, it } from 'vitest';
import { buildModel, type AppPerson } from '../index';
import type { Model } from '../types';
import { byggStaveordbog, delAarstal, hoererTil, ingenTitel, levetid, matchNavn, personForslag, personTraef, roererPerioden, slaegtsvalg, soeg, stavemaader, STANDARD_FILTRE, valgteSlaegter } from '../soeg';
import { modelForSlaegt } from '../slaegtsregister';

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

describe('søgning, som man siger det (#820, R38-02/04/09)', () => {
  const model = buildModel({
    persons: [P('1', 'Johan Ludvig Prøvesen', 1751, 1801), P('2', 'Christian Ditlev Prøvesen', 1748, 1827),
      P('3', 'Otto Albert Prøvesen', 1700, 1760), P('4', 'Otto Christian Prøvesen', 1710, 1770),
      { ...P('5', 'Ivar Prøvesen', null, null), floruit: '1349–1391' }, P('6', 'Anna Baron', 1800, 1870)],
    unions: [], parentChild: [],
  }) as unknown as Model;
  const ids = (q: string) => soeg(model, [], { ...STANDARD_FILTRE, q }).personer.map((p) => p.id);

  it.each([
    'johan f. 1751', 'johan f.1751', 'johan født 1751', 'johan f. ca. 1751', 'johan d. 1801', 'johan død i 1801', 'johan *1751', 'johan †1801',
    'johan ludvig 1751-1801', 'johan ludvig 1751–1801', 'johan 1751 – 1801', 'johan ludvig (1751-1801)', 'Johan Ludvig Prøvesen * 1751 † 1801',
    'johan *1751†1801', 'Johan Ludvig Prøvesen * ca. 1751 † efter 1801', 'johan f. før 1751', 'prøvesen, 1751,', '1751-1801', 'johan 1751/1801',
  ])('årstal skrevet som »%s« finder Johan Ludvig', (q) => { expect(ids(q)).toEqual(['1']); });

  it('mærket er kun et mærke foran et årstal', () => {
    expect(delAarstal('otto d. y.')).toEqual({ navn: 'otto d. y.', aar: [] });
    expect(delAarstal('ingrid 1751')).toEqual({ navn: 'ingrid', aar: [1751] });
    expect(delAarstal('reventlow 17480')).toEqual({ navn: 'reventlow 17480', aar: [] });
    expect(delAarstal('(')).toEqual({ navn: '(', aar: [] });
  });

  it('en titel foran navnet spærrer ikke', () => {
    expect(ids('grev christian ditlev')).toEqual(['2']);
    expect(ids('hr. otto')).toEqual(['3', '4']); // »hr« inde i »Christian« er ikke titlen
    expect(ids('lensgreve von prøvesen 1748')).toEqual(['2']);
  });
  it('et halvt skrevet navn, der ligner en titel, giver navnet først', () => {
    const m = buildModel({ persons: [P('1', 'Otto Albert Prøvesen'), P('2', 'Otto Detlef Prøvesen'), P('3', 'Otto Tilemann Prøvesen')], unions: [], parentChild: [] }) as unknown as Model;
    expect(personTraef(m, 'otto de')[0].id).toBe('2');
    expect(personTraef(m, 'otto til')[0].id).toBe('3');
  });
  it('en titel, der er en del af navnet, tæller som navn; kun titler giver ikke alle', () => {
    expect(ids('anna baron')).toEqual(['6']);
    expect(ids('baron')).toEqual(['6']);
    expect(ids('grev')).toEqual([]);
  });
  it('står der kun »Nævnes 1349–1391«, rammer et årstal i det', () => {
    expect(ids('ivar 1363')).toEqual(['5']);
    expect(ids('Ivar Prøvesen Nævnes 1363')).toEqual(['5']);
    expect(ids('ivar 1400')).toEqual([]);
  });
  it('stavemåder skifter hverken titel eller årstal ud', () => {
    expect(stavemaader(['Grete Holck', 'Otto Reventlow'], 'greve otto revenlow 1700')).toEqual(['greve otto Reventlow 1700']);
  });

  it('personForslag: alle navnebrødre med, sorteret efter fødeår, og det samlede antal', () => {
    const mange = buildModel({
      persons: Array.from({ length: 22 }, (_, i) => P(String(i + 1), 'Detlef Prøvesen', i === 0 ? null : 1700 - i, null)), unions: [], parentChild: [],
    }) as unknown as Model;
    const r = personForslag(mange, 'detlev prøvesen');
    expect(r.iAlt).toBe(22);
    expect(r.forslag).toHaveLength(22);
    expect(r.forslag[0].id).toBe('22');
    expect(r.forslag[21].id).toBe('1'); // uden årstal: sidst, men til at nå
    expect(personForslag(mange, 'detlef 1690').forslag.map((f) => f.id)).toEqual(['11']);
    expect(personForslag(mange, 'detlef', 5)).toMatchObject({ iAlt: 22, forslag: { length: 5 } });
    expect(personForslag(mange, '  ')).toEqual({ forslag: [], iAlt: 0 });
  });
  it('personTraef uden søgeord giver alle i alfabetisk orden og kræver kun personerne', () => {
    expect(personTraef({ persons: model.persons }, '').map((p) => p.id)).toEqual(['6', '2', '5', '1', '3', '4']);
  });
});

describe('valg af slægt', () => {
  // Ask: a1 ⚭ k (uden slægt), barn nn. Birk: b1, gift med a2 (Ask). fri hører ikke til nogen.
  const model = {
    ...buildModel({
      persons: [P('a1', 'Asger Ask'), P('a2', 'Ane Ask'), P('k', 'Karen Holm'), P('nn', 'N. N.'), P('b1', 'Bent Birk'), P('fri', 'Anna')],
      unions: [{ id: 'u1', p1: 'a1', p2: 'k', p2_name: null, year: null }, { id: 'u2', p1: 'b1', p2: 'a2', p2_name: null, year: null }],
      parentChild: [{ union: 'u1', parent: 'a1', child: 'nn' }, { union: 'u1', parent: 'k', child: 'nn' }],
    }),
    lineage: { byPerson: { a1: ['slaegt:1:lineage:5'], a2: ['slaegt:1:lineage:6'], nn: ['slaegt:1:lineage:5'], b1: ['slaegt:2:lineage:7'] }, list: [], navn: {} },
    navneformer: { 2: ['Byrk'] },
  } as unknown as Model;
  const slaegter = [{ id: '1', slug: 'ask', navn: 'Ask' }, { id: '2', slug: 'birk', navn: 'Birk' }];
  const godser = [{ id: 'e1', navn: 'Askholm', slags: 'gods', ownerCount: 1, ejerIds: ['k'] }, { id: 'e2', navn: 'Birkholm', slags: 'gods', ownerCount: 1, ejerIds: ['b1'] }];
  const f = (x: Partial<typeof STANDARD_FILTRE>) => ({ ...STANDARD_FILTRE, ...x });
  const s = (x: Partial<typeof STANDARD_FILTRE>, liste: typeof slaegter = slaegter) => soeg(model, godser, f(x), undefined, liste);
  const ider = (x: Partial<typeof STANDARD_FILTRE>) => s(x).personer.map((p) => p.id).sort();

  it('de samme personer som på slægtens forside, også ægtefællen uden slægt, men ikke en fra en anden slægt', () => {
    expect(ider({ slaegter: ['ask'] })).toEqual(['a1', 'a2', 'k', 'nn']);
    expect(ider({ slaegter: ['ask'] })).toEqual(modelForSlaegt(model, '1').persons.map((p) => p.id).sort());
    expect(ider({ slaegter: ['ask', 'birk'] })).toEqual(['a1', 'a2', 'b1', 'k', 'nn']);
    expect(ider({})).toHaveLength(6);
  });
  it('en ukendt slægt giver intet, aldrig stille alle; med kun én synlig slægt er alle med', () => {
    expect(ider({ slaegter: ['findes-ikke'] })).toEqual([]);
    expect(s({ slaegter: ['ask'] }, [slaegter[0]]).personer).toHaveLength(6);
  });
  it('besiddelserne følger slægten, også når ejeren er en ægtefælle', () => {
    expect(s({ type: 'besiddelser', slaegter: ['ask'] }).godser.map((g) => g.id)).toEqual(['e1']);
    expect(s({ q: 'holm', slaegter: ['birk'] }).godser.map((g) => g.id)).toEqual(['e2']);
  });
  it('slægterne er selv med i resultatet, også på en anden skrivemåde, men ikke under en afgrænsning', () => {
    const navne = (x: Partial<typeof STANDARD_FILTRE>) => s(x).slaegter.map((r) => [r.slaegt.navn, r.maerker]);
    expect(navne({ q: 'bir' })).toEqual([['Birk', [[0, 3]]]]);
    expect(navne({ q: 'byrk' })).toEqual([['Birk', []]]);
    for (const x of [{}, { q: 'ask', slaegter: ['ask'] }, { q: 'ask', fra: 1700 }, { q: 'ask 1700' }, { q: 'ask', type: 'personer' as const }]) expect(navne(x)).toEqual([]);
  });
  it('et gammelt link med kun en linje viser linjens slægt', () => {
    expect(valgteSlaegter(model, f({ linje: 'slaegt:2:lineage:7' }), slaegter)).toEqual(['birk']);
    expect(valgteSlaegter(model, f({ linje: 'x' }), slaegter)).toEqual([]);
    expect(valgteSlaegter(model, f({ slaegter: ['ask'] }), slaegter)).toEqual(['ask']);
  });
  it('mange slægter: de valgte først, derefter højst otte fund', () => {
    const mange = Array.from({ length: 20 }, (_, i) => ({ id: String(i), slug: `s${i}`, navn: `Slægt ${i}` }));
    const v = slaegtsvalg(mange, ['s15'], '');
    expect([v.vist.map((x) => x.slug).slice(0, 2), v.vist.length, v.flere]).toEqual([['s15', 's0'], 9, 11]);
    expect(slaegtsvalg(mange, ['s15'], 'slægt 19').vist.map((x) => x.slug)).toEqual(['s15', 's19']);
    expect(slaegtsvalg(slaegter, [], 'birk').vist).toEqual(slaegter);
  });
  it('et kort navn får at vide, hvor det hører til; et fuldt navn og en uden familie gør ikke', () => {
    expect(['nn', 'a1', 'fri'].map((id) => hoererTil(model, id))).toEqual(['barn af Asger Ask', null, null]);
    const gift = { ...model, byId: { ...model.byId, k: { ...model.byId.k, name: 'NN' } } };
    expect(hoererTil(gift, 'k')).toBe('gift med Asger Ask');
    const skjult = { ...gift, byId: { k: gift.byId.k } };
    expect(hoererTil(skjult, 'k')).toBeNull(); // manden er ikke i læserens model og nævnes ikke
  });
});
