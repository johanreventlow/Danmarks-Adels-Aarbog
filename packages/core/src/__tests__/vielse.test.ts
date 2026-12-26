import { describe, expect, it } from 'vitest';
import { datoTeksterUenige, fmtDagDato, fmtVielse, parKilderPrFamilie, vielsePraecision, vielseVisningPrAegtefaelle, vielsesStederPrFamilie, type VielsesSted } from '../vielse';
import type { StedForFakta, StedForFaktum } from '../editionFacts';

describe('fmtVielse — vielsesdato med ⚭', () => {
  it('kendt dag → »⚭ D. måned ÅÅÅÅ«, dag uden foranstillet nul', () => {
    expect(fmtVielse('1670-11-18', '1670-11-18')).toBe('⚭ 18. nov. 1670');
    expect(fmtVielse('1681-05-01', '1681-05-01')).toBe('⚭ 1. maj 1681');
    expect(fmtVielse('1754-09-12', '1754-09-12')).toBe('⚭ 12. sept. 1754');
    expect(fmtVielse('1667-07-21', '1667-07-21')).toBe('⚭ 21. juli 1667');
  });
  it('alle tolv månedsnavne som i Aarbogen', () => {
    const navne = ['jan.', 'feb.', 'marts', 'april', 'maj', 'juni', 'juli', 'aug.', 'sept.', 'okt.', 'nov.', 'dec.'];
    navne.forEach((n, i) => {
      const d = `1700-${String(i + 1).padStart(2, '0')}-05`;
      expect(fmtVielse(d, d)).toBe(`⚭ 5. ${n} 1700`);
    });
  });
  it('interval inden for ét år → kun året, aldrig en forkert dag', () => {
    expect(fmtVielse('1652-01-01', '1652-12-31')).toBe('⚭ 1652');
  });
  it('interval over flere år eller manglende ende → intet', () => {
    expect(fmtVielse('1652-03-01', '1653-02-28')).toBe('');
    expect(fmtVielse(null, null)).toBe('');
    expect(fmtVielse('1670-11-18', null)).toBe('');
    expect(fmtVielse(null, '1670-11-18')).toBe('');
  });
  it('ugyldig streng → intet', () => {
    expect(fmtVielse('ukendt', 'ukendt')).toBe('');
  });
});

describe('fmtVielse — »ca.« bevares (prod: »Gift ca. 1688«, kvalifikatoren er tom)', () => {
  it('rå tekst med »ca.« → »⚭ ca. ÅÅÅÅ«', () => {
    expect(fmtVielse('1688-01-01', '1688-12-31', { raw: 'Gift ca. 1688' })).toBe('⚭ ca. 1688');
    expect(fmtVielse('1632-01-01', '1632-12-31', { raw: 'Gift omkring 1632' })).toBe('⚭ ca. 1632');
  });
  it('kvalifikator about → »ca.«, aldrig en dag', () => {
    expect(fmtVielse('1700-05-05', '1700-05-05', { qualifier: 'about' })).toBe('⚭ ca. 1700');
  });
  it('anden kvalifikator end exact (før/efter) → intet, aldrig en for præcis dato', () => {
    expect(fmtVielse('1618-01-01', '1618-12-31', { qualifier: 'after' })).toBe('');
    expect(fmtVielse('1759-09-25', '1759-09-25', { qualifier: 'exact' })).toBe('⚭ 25. sept. 1759');
  });
  it('stednavn med »før« i sig er ikke en kvalifikator', () => {
    expect(fmtVielse('1759-09-25', '1759-09-25', { raw: 'Gift 25. sept. 1759 i Egernførde' })).toBe('⚭ 25. sept. 1759');
  });
});

describe('vielsePraecision — dag slår år slår ca.-år', () => {
  it('rangerer formaterede tekster', () => {
    expect(vielsePraecision('⚭ 21. juli 1667')).toBeGreaterThan(vielsePraecision('⚭ 1667'));
    expect(vielsePraecision('⚭ 1667')).toBeGreaterThan(vielsePraecision('⚭ ca. 1667'));
    expect(vielsePraecision('⚭ ca. 1667')).toBeGreaterThan(vielsePraecision(''));
  });
});

describe('fmtDagDato — ISO-dag som i Aarbogen', () => {
  it('»26. nov. 1943«, dag uden foranstillet nul', () => {
    expect(fmtDagDato('1943-11-26')).toBe('26. nov. 1943');
    expect(fmtDagDato('1936-11-02')).toBe('2. nov. 1936');
  });
  it('ugyldig eller tom → tom streng', () => {
    expect(fmtDagDato('1943')).toBe('');
    expect(fmtDagDato('')).toBe('');
    expect(fmtDagDato('1943-13-01')).toBe('');
  });
});

// #737: vielsesstedet ved siden af datoen. Alle navne, datoer og steder er opdigtede.
const NY = { sourceId: 'S2', label: 'DAA 2018-20', aar: 2018 };
const GAMMEL = { sourceId: 'S1', label: 'DAA 1939', aar: 1939 };
const udgaver = [GAMMEL, NY]; // rækkefølgen må ikke afgøre, hvem der er nyeste
const sted = (stedId: number, navn: string, ekstra: Partial<StedForFaktum> = {}): StedForFaktum =>
  ({ stedId, navn, detalje: null, faktatype: 'vielse', ...ekstra });
const vs = (s: StedForFaktum, ...kilder: string[]): VielsesSted => ({ sted: s, kilder });
const aeg = (...familyIds: string[]) => familyIds.map((familyId) => ({ spouseId: 'm1', familyId }));

describe('vielsesStederPrFamilie', () => {
  it('samler stedet og kilderne pr. familie; to forskellige steder i samme familie giver intet', () => {
    const kort: StedForFakta = { '1': sted(10, 'Nordby'), '2': sted(11, 'Sydby'), '3': sted(12, 'Vestby'), '4': sted(13, 'Østby') };
    const ud = vielsesStederPrFamilie(
      [{ id: 1, subjekt_id: 100 }, { id: 2, subjekt_id: 200 }, { id: 3, subjekt_id: 200 }, { id: 4, subjekt_id: 300 }],
      kort, { '1': ['S1'], '2': ['S2'] });
    expect(ud['100']).toEqual({ sted: kort['1'], kilder: ['S1'] });
    expect(ud['200']).toBeUndefined();
    expect(ud['300']).toEqual({ sted: kort['4'], kilder: [] });
  });
});

describe('vielseVisningPrAegtefaelle', () => {
  it('dato og sted: »⚭ dato · sted«, ingen note ved ét sted', () => {
    const ud = vielseVisningPrAegtefaelle(aeg('1'), { '1': '⚭ 18. nov. 1670' }, { '1': vs(sted(10, 'Nordby'), 'S2') }, udgaver);
    expect(ud.m1).toEqual({ tekst: '⚭ 18. nov. 1670 · Nordby', noter: [] });
  });
  it('kun sted: stedet vises alligevel', () => {
    const ud = vielseVisningPrAegtefaelle(aeg('1'), {}, { '1': vs(sted(10, 'Nordby'), 'S2') }, udgaver);
    expect(ud.m1).toEqual({ tekst: '⚭ Nordby', noter: [] });
  });
  it('kun dato (ingen steder): som før', () => {
    expect(vielseVisningPrAegtefaelle(aeg('1'), { '1': '⚭ 1670' }, {}, udgaver).m1).toEqual({ tekst: '⚭ 1670', noter: [] });
  });
  it('uenige steder, samme dato: nyeste udgaves sted, note med »har samme dato, men angiver stedet«', () => {
    const ud = vielseVisningPrAegtefaelle(aeg('1', '2'),
      { '1': '⚭ 18. nov. 1670', '2': '⚭ 18. nov. 1670' },
      { '1': vs(sted(10, 'Gammelby'), 'S1'), '2': vs(sted(11, 'Nyby'), 'S2') }, udgaver);
    expect(ud.m1).toEqual({ tekst: '⚭ 18. nov. 1670 · Nyby', noter: ['DAA 1939 har samme dato, men angiver stedet: Gammelby'] });
  });
  it('uenige steder, anden dato eller ingen dato: »angiver stedet«', () => {
    const ud = vielseVisningPrAegtefaelle(aeg('1', '2'),
      { '1': '⚭ 1670', '2': '⚭ 18. nov. 1670' },
      { '1': vs(sted(10, 'Gammelby'), 'S1'), '2': vs(sted(11, 'Nyby'), 'S2') }, udgaver);
    expect(ud.m1.noter).toEqual(['DAA 1939 angiver stedet: Gammelby']);
    const uden = vielseVisningPrAegtefaelle(aeg('1', '2'), {}, { '1': vs(sted(10, 'Gammelby'), 'S1'), '2': vs(sted(11, 'Nyby'), 'S2') }, udgaver);
    expect(uden.m1).toEqual({ tekst: '⚭ Nyby', noter: ['DAA 1939 angiver stedet: Gammelby'] });
  });
  it('over-/underordnet sted og samme sted giver ingen note', () => {
    const under = vielseVisningPrAegtefaelle(aeg('1', '2'), {},
      { '1': vs(sted(10, 'Egn', { forfaedre: [] }), 'S1'), '2': vs(sted(11, 'Nyby', { forfaedre: [10] }), 'S2') }, udgaver);
    expect(under.m1).toEqual({ tekst: '⚭ Nyby', noter: [] });
    const samme = vielseVisningPrAegtefaelle(aeg('1', '2'), {}, { '1': vs(sted(10, 'Nyby'), 'S1'), '2': vs(sted(10, 'Nyby'), 'S2') }, udgaver);
    expect(samme.m1.noter).toEqual([]);
  });
  it('ukendt forælderkæde er ikke uenighed', () => {
    const ud = vielseVisningPrAegtefaelle(aeg('1', '2'), {},
      { '1': vs(sted(10, 'Gammelby', { kaedeUkendt: true }), 'S1'), '2': vs(sted(11, 'Nyby', { kaedeUkendt: true }), 'S2') }, udgaver);
    expect(ud.m1.noter).toEqual([]);
  });
  it('nyeste udgave uden sted: den næste, der har et, bruges', () => {
    const ud = vielseVisningPrAegtefaelle(aeg('1', '2'), { '2': '⚭ 1670' }, { '1': vs(sted(10, 'Gammelby'), 'S1') }, udgaver);
    expect(ud.m1).toEqual({ tekst: '⚭ 1670 · Gammelby', noter: [] });
  });
  it('udgaven kan ikke afgøres og stederne er uenige: ingen sted og ingen note (gæt ikke)', () => {
    const ud = vielseVisningPrAegtefaelle(aeg('1', '2'), { '1': '⚭ 1670' },
      { '1': vs(sted(10, 'Gammelby')), '2': vs(sted(11, 'Nyby'), 'S2') }, udgaver);
    expect(ud.m1).toEqual({ familyId: '1', tekst: '⚭ 1670', noter: [] });
  });
  it('kilder i flere udgaver tæller ikke som en kendt udgave', () => {
    const ud = vielseVisningPrAegtefaelle(aeg('1', '2'), {},
      { '1': vs(sted(10, 'Gammelby'), 'S1', 'S2'), '2': vs(sted(11, 'Nyby'), 'S2') }, udgaver);
    expect(ud.m1).toBeUndefined();
  });
  it('datoen vælges som hidtil (mest præcise) og pr. ægtefælle', () => {
    const ud = vielseVisningPrAegtefaelle([{ spouseId: 'a', familyId: '1' }, { spouseId: 'b', familyId: '2' }, { spouseId: null, familyId: '3' }],
      { '1': '⚭ 1670', '2': '⚭ 1680', '3': '⚭ 1690' }, {}, udgaver);
    expect(ud).toEqual({ a: { tekst: '⚭ 1670', noter: [] }, b: { tekst: '⚭ 1680', noter: [] } });
  });
});

// En anden udgaves uenige vielsesdato. Alle datoer og steder er opdigtede.
describe('uenig vielsesdato', () => {
  const k = (...vielse: string[]) => ({ vielse, skilsmisse: [] });
  const begge = { '1': k('S1'), '2': k('S2') };
  const vis = (d1: string, d2: string, kilder: Record<string, ReturnType<typeof k>> = begge, steder = {}) =>
    vielseVisningPrAegtefaelle(aeg('1', '2'), { '1': d1, '2': d2 }, steder, udgaver, kilder).m1;

  it('lige præcise datoer: nyeste udgaves vises, den anden bliver en note', () => {
    expect(vis('⚭ 24. okt. 1670', '⚭ 26. okt. 1670')).toEqual({ tekst: '⚭ 26. okt. 1670', noter: ['DAA 1939 skriver: ⚭ 24. okt. 1670'] });
    expect(vis('⚭ 1671', '⚭ 1670')).toEqual({ tekst: '⚭ 1670', noter: ['DAA 1939 skriver: ⚭ 1671'] });
  });
  it('den ældre udgave har den præcise dato: den vises, og den nyeste nævnes ved uenighed', () => {
    expect(vis('⚭ 24. okt. 1670', '⚭ 1672')).toEqual({ tekst: '⚭ 24. okt. 1670', noter: ['DAA 2018-20 skriver: ⚭ 1672'] });
  });
  it('forenelige datoer giver ingen note', () => {
    expect(vis('⚭ 1670', '⚭ 26. okt. 1670').noter).toEqual([]);
    expect(vis('⚭ ca. 1671', '⚭ 1670').noter).toEqual([]);
    expect(vis('', '⚭ 1670').noter).toEqual([]);
  });
  it('ukendt eller tvetydig udgave: ingen note (gæt ikke)', () => {
    expect(vis('⚭ 1671', '⚭ 1670', {}).noter).toEqual([]);
    expect(vis('⚭ 1671', '⚭ 1670', { '1': k('S1', 'S2'), '2': k('S2') }).noter).toEqual([]);
    expect(vis('⚭ 1671', '⚭ 1670', { '1': k('S1') }).noter).toEqual([]);
  });
  it('både dato og sted er uenige: én note', () => {
    const steder = { '1': vs(sted(10, 'Gammelby'), 'S1'), '2': vs(sted(11, 'Nyby'), 'S2') };
    expect(vis('⚭ 1671', '⚭ 1670', begge, steder)).toEqual({ tekst: '⚭ 1670 · Nyby', noter: ['DAA 1939 skriver: ⚭ 1671 · Gammelby'] });
  });
  it('datoTeksterUenige: tekst uden år og »ca.«', () => {
    expect(datoTeksterUenige('skilt', 'skilt 1883')).toBe(false);
    expect(datoTeksterUenige('⚭ ca. 1670', '⚭ 1673')).toBe(true);
  });
  it('parKilderPrFamilie: den valgte påstands kilder; har den ingen, faktummets øvrige påstandes', () => {
    expect(parKilderPrFamilie(
      [{ id: 1, subjekt_id: 100, faktatype: 'vielse' }, { id: 2, subjekt_id: 100, faktatype: 'skilsmisse' }],
      [{ target_id: 1, valgt_assertion_id: 11 }, { target_id: 2, valgt_assertion_id: 12 }],
      [{ id: 11, target_id: 1 }, { id: 10, target_id: 1 }, { id: 12, target_id: 2 }, { id: 13, target_id: 2 }],
      [{ assertion_id: 11, source_id: 1 }, { assertion_id: 11, source_id: 1 }, { assertion_id: 10, source_id: 7 },
        { assertion_id: 12, source_id: null }, { assertion_id: 13, source_id: 3 }, { assertion_id: 99, source_id: 7 }])).toEqual({ '100': { vielse: ['1'], skilsmisse: ['3'] } });
  });
});

// #552: redaktionens »Ret vielsen« skal kunne åbne den familie, den viste dato kommer fra.
describe('vielseVisningPrAegtefaelle — familien bag den viste dato', () => {
  const to = [{ spouseId: 'm1', familyId: '1' }, { spouseId: 'm1', familyId: '2' }];
  it('to familier: familyId peger på den, datoen kommer fra', () => {
    expect(vielseVisningPrAegtefaelle(to, { '1': '⚭ 1670', '2': '⚭ 18. nov. 1670' }, {}, []).m1.familyId).toBe('2');
  });
  it('står stedet eller en note i en anden familie end datoen: intet familyId', () => {
    const steder = { '2': { sted: { stedId: 10, navn: 'Nordby' } as never, kilder: [] } };
    expect(vielseVisningPrAegtefaelle(to, { '1': '⚭ 1. maj 1670' }, steder, []).m1).not.toHaveProperty('familyId');
    expect(vielseVisningPrAegtefaelle(to, { '2': '⚭ 1. maj 1670' }, steder, []).m1.familyId).toBe('2');
  });
  it('to familier uden dato: intet familyId', () => {
    expect(vielseVisningPrAegtefaelle(to, {}, { '1': { sted: { stedId: 10, navn: 'Nordby' } as never, kilder: [] } }, []).m1).not.toHaveProperty('familyId');
  });
  it('én familie: som før', () => {
    expect(vielseVisningPrAegtefaelle(to.slice(0, 1), { '1': '⚭ 1670' }, {}, []).m1).toEqual({ tekst: '⚭ 1670', noter: [] });
  });
});

// #883 B0: er et barn skjult, ser gæsten vielsen uden kilde, så udgaven er ukendt.
describe('vielseVisningPrAegtefaelle — en vielse uden kilde', () => {
  const udgaver = [{ sourceId: 'S1', titel: 'DAA 1939', aar: 1939 }, { sourceId: 'S2', titel: 'DAA 2018-20', aar: 2018 }] as never;
  const to = [{ spouseId: 'm1', familyId: '1' }, { spouseId: 'm1', familyId: '2' }];
  const sted = (navn: string, id: number, ...kilder: string[]) => ({ sted: { stedId: id, navn, type: 'by', forfaedre: [] } as never, kilder });
  const kilder = { '2': { vielse: ['S2'], skilsmisse: [] } }; // familie 1 er uden kilde
  it('én familie: dato og sted vises uden note', () => {
    expect(vielseVisningPrAegtefaelle(to.slice(0, 1), { '1': '⚭ 24. okt. 1708' }, { '1': sted('Nordby', 10) }, udgaver).m1).toEqual({ tekst: '⚭ 24. okt. 1708 · Nordby', noter: [] });
  });
  // Låser, hvad siden gør i dag. Prod-scriptets »uenige_par« tæller, om det rammer nogen (planen, opgave 4).
  it('to familier: den mest præcise dato vises, også uden kilde og uden note', () => {
    expect(vielseVisningPrAegtefaelle(to, { '1': '⚭ 3. maj 1709', '2': '⚭ 1708' }, {}, udgaver, kilder).m1).toEqual({ tekst: '⚭ 3. maj 1709', noter: [], familyId: '1' });
  });
  it('to familier med uenige steder, det ene uden kilde: intet sted (gæt ikke)', () => {
    expect(vielseVisningPrAegtefaelle(to, { '2': '⚭ 1708' }, { '1': sted('Nordby', 10), '2': sted('Sydby', 11, 'S2') }, udgaver, kilder).m1.tekst).toBe('⚭ 1708');
  });
});
