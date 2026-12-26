// #552 (spec 2026-12-23-redaktion-samlet-interface-design.md, afsnit 6.1): redaktionens oplysning på læserens linjer.
// »18« er 2018-20 (nyeste), »39« er 1939; R er redaktørens valgte påstand. Alle personer, kilder og værdier er opdigtede.
import { describe, expect, it } from 'vitest';
import { byggOp, byggUdgaveFakta, type StedForFakta, type Udgave, type UdgaveFaktaInput, type UdgaveFaktaLinje } from '../editionFacts';
import type { PublicPersonFactRow } from '../personFacts';
import type { Koordinat } from '../postMarkeringer';

let bogId = -1;
let redId = 900001;
const row = (o: Partial<PublicPersonFactRow>): PublicPersonFactRow => {
  const id = bogId--;
  return {
    person_id: -1, fact_id: id, faktatype: 'død', conclusion_status: 'afklaret', assertion_id: id, chosen: true,
    vaerdi_tekst: null, date_raw: '1741', date_min: null, date_max: null, date_qualifier: null, date_certainty: null,
    source_id: 1, source_label: 'DAA 2018-20', side: null, record_ref: null, record_label: null, citation_label: null,
    ...o,
  };
};
const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
const D39: Udgave = { sourceId: '3', label: 'DAA 1939', aar: 1939 };
const KIRKEBOG = { source_id: 99, source_label: 'Kirkebog for Eksempelby', side: '12', udgavens_ord: false };
const VURDERING = { source_id: 3, source_label: 'DAA 1939', side: '55', udgavens_ord: false };
const UDEN = { source_id: null, source_label: null, side: null };
const KB = { tekst: 'Kilde: Kirkebog for Eksempelby, s. 12', vurdering: false };
const JF = { tekst: 'jf. DAA 1939, s. 55', vurdering: true };

type O = Partial<PublicPersonFactRow>;
const r18 = (v = '1741', o: O = {}) => row({ date_raw: v, ...o });
const r39 = (v = '1741', o: O = {}) => row({ person_id: -2, source_id: 3, source_label: 'DAA 1939', date_raw: v, ...o });
const titel = (v: string): O => ({ faktatype: 'titel', date_raw: null, vaerdi_tekst: v });
// redaktørens valgte påstand på bogens faktum; bogens er da ikke valgt
const med = (bog: PublicPersonFactRow, v: string, o: O = {}): PublicPersonFactRow[] => [
  { ...bog, chosen: false },
  { ...bog, assertion_id: redId++, ...(bog.vaerdi_tekst != null ? { vaerdi_tekst: v } : { date_raw: v }), ...KIRKEBOG, ...o },
];
// kun redaktørens påstand, uden noget fra bogen
const kunR = (bog: PublicPersonFactRow, v: string, o: O = {}) => med(bog, v, o).slice(1);
const input = (rows: PublicPersonFactRow[], o: Partial<UdgaveFaktaInput> = {}): UdgaveFaktaInput => ({
  rows, udgaver: [D39, D18], udgaveForPersonRaekke: { '-1': '1', '-2': '3' }, fritekstKilde: {}, ...o,
});
const byg = (rows: PublicPersonFactRow[], valgt: string | null = '1', o: Partial<UdgaveFaktaInput> = {}) => byggUdgaveFakta(input(rows, o), valgt);
const under = (l: Pick<UdgaveFaktaLinje, 'redaktionens'>) => (l.redaktionens ?? []).map((x) => x.vaerdi);
// linjernes værdier, hvad der står under dem, og om linjen selv er redaktionens
const kort = (rows: PublicPersonFactRow[], valgt: string | null = '1', o: Partial<UdgaveFaktaInput> = {}) =>
  byg(rows, valgt, o).linjer.map((l) => [l.vaerdi, under(l), l.erRedaktionens != null]);
const kunI = (rows: PublicPersonFactRow[], valgt = '1') =>
  byg(rows, valgt).kunI.map((k) => [k.udgave.sourceId, k.vaerdier, under(k)]);
const harMaerke = (x: unknown) => /"(redaktionens|erRedaktionens)":/.test(JSON.stringify(x));
const id = (r: PublicPersonFactRow) => String(r.fact_id);

describe('tabellen', () => {
  it('en_udgave', () => {
    const l = byg(med(r18(), '1747')).linjer;
    expect(l).toHaveLength(1);
    expect(l[0]).toMatchObject({ vaerdi: '1741', noter: [], redaktionens: [{ vaerdi: '1747', kilder: [KB] }] });
    expect(l[0]).not.toHaveProperty('erRedaktionens');
    expect(l[0].redaktionens![0]).not.toHaveProperty('ved');
  });

  it('begge_enige', () => {
    const rows = [...med(r18(), '1747'), r39()];
    for (const [valgt, anden] of [['1', D39], ['3', D18]] as const) {
      expect(kort(rows, valgt)).toEqual([['1741', ['1747'], false]]);
      expect(byg(rows, valgt).linjer[0].noter).toEqual([{ art: 'enig', udgave: anden }]);
    }
  });

  it('rettet_paa_aeldre_raekke', () => {
    const rows = [r18(), ...med(r39(), '1747')];
    for (const valgt of ['1', '3']) expect(kort(rows, valgt)).toEqual([['1741', ['1747'], false]]);
  });

  it('foelger_den_ene_bog', () => {
    const rows = [...med(r18(), '1747'), r39('1747')];
    expect(kort(rows, '1')).toEqual([['1741', ['1747'], false]]);
    expect(byg(rows, '1').linjer[0].noter).toEqual([{ art: 'skriver', udgave: D39, vaerdier: ['1747'] }]);
    expect(kort(rows, '3')).toEqual([['1747', [], false]]);
  });

  it('kun_i_aeldre', () => {
    const rows = med(r39('1741', { faktatype: 'begravelse' }), '1747');
    expect(kort(rows, '1')).toEqual([]);
    expect(kunI(rows, '1')).toEqual([['3', ['1741'], ['1747']]]);
    expect(byg(rows, '1').kunI[0].redaktionens).toEqual([{ vaerdi: '1747', kilder: [KB], factIds: expect.any(Array) }]); // én værdi: intet `ved`
    expect(kort(rows, '3')).toEqual([['1741', ['1747'], false]]);
  });

  it('ingen_bog', () => {
    const rows = kunR(r18(), '1747');
    const v = byg(rows, '1');
    expect(v).toMatchObject({ linjer: [{ noegle: `død:${id(rows[0])}`, vaerdi: '1747', noter: [], erRedaktionens: [KB] }], kunI: [] });
    expect(v.linjer[0]).not.toHaveProperty('redaktionens');
    expect(byg(rows, '3')).toEqual(v);
    expect(byg(rows, null)).toEqual(v);
  });

  it('kun_paa_aeldre_uden_bog: på typens plads og ens i begge udgaver', () => {
    const rows = kunR(r39(), '1747');
    const v = byg(rows, '1');
    expect(v).toMatchObject({ linjer: [{ noegle: `død:${id(rows[0])}`, vaerdi: '1747', noter: [], erRedaktionens: [KB] }], kunI: [] });
    expect(byg(rows, '3')).toEqual(v);
    const flere = [r18('1700', { faktatype: 'fødsel' }), r18('1742', { faktatype: 'begravelse' }), ...rows];
    expect(byg(flere, '1').linjer.map((l) => l.faktatype)).toEqual(['fødsel', 'død', 'begravelse']);
  });

  it('to_forskellige: efter påstandens id', () => {
    const a = med(r18(), '1747'), b = med(r39(), '1748');
    for (const valgt of ['1', '3']) expect(kort([...b, ...a], valgt)).toEqual([['1741', ['1747', '1748'], false]]);
  });

  it('to_ens', () => {
    const rows = [...med(r18(), '1747'), ...med(r39(), '1747')];
    for (const valgt of ['1', '3']) {
      expect(byg(rows, valgt).linjer.map((l) => l.redaktionens)).toEqual([[{ vaerdi: '1747', kilder: [KB], factIds: expect.any(Array) }]]);
    }
  });

  it('titler_foelger_faktum', () => {
    const rows = [...med(r18('', titel('greve')), 'lensgreve'), r18('', titel('kammerherre')), r39('', titel('greve'))];
    expect(kort(rows, '1')).toEqual(expect.arrayContaining([['greve', ['lensgreve'], false], ['kammerherre', [], false]]));
    expect(kort(rows, '1')).toHaveLength(2);
    expect(kort(rows, '3')).toEqual([['greve', ['lensgreve'], false]]);
    expect(kunI(rows, '3')).toEqual([['1', ['kammerherre'], []]]);
  });

  it('titel_kun_i_aeldre', () => {
    const rows = [...med(r39('', titel('greve')), 'lensgreve'), r18('', titel('kammerherre'))];
    expect(kort(rows, '1')).toEqual([['kammerherre', [], false]]);
    expect(kunI(rows, '1')).toEqual([['3', ['greve'], ['lensgreve']]]);
    expect(kort(rows, '3')).toEqual([['greve', ['lensgreve'], false]]);
  });
});

describe('værten', () => {
  it('fødsel, dåb, død, begravelse og bisættelse uden fælles faktum: den første linje af typen', () => {
    for (const faktatype of ['fødsel', 'dåb', 'død', 'begravelse', 'bisættelse']) {
      const rows = [r18('1741', { faktatype, date_min: '1741-01-01' }), r18('1743', { faktatype, date_min: '1743-01-01' }),
        ...kunR(r39('', { faktatype }), '1747')];
      expect(kort(rows, '1'), faktatype).toEqual([['1741', ['1747'], false], ['1743', [], false]]);
    }
  });

  it('en titel uden fælles faktum er sin egen linje, men gentager ikke en linje med samme værdi', () => {
    expect(kort([r18('', titel('kammerherre')), ...kunR(r39('', titel('')), 'greve')]))
      .toEqual([['kammerherre', [], false], ['greve', [], true]]);
    expect(kort([r18('', titel('greve')), ...kunR(r39('', titel('')), 'Greve')])).toEqual([['greve', [], false]]);
  });

  it('er den anden udgave både enig og uenig, står oplysningen på den linje, den er enig med', () => {
    const rows = [r18('1742', { date_min: '1741-01-01' }), r18('1743', { date_min: '1742-01-01' }), ...med(r39('1743'), '1747')];
    expect(kort(rows, '1')).toEqual([['1742', [], false], ['1743', ['1747'], false]]);
  });

  const kd = (sourceId: string, nr: string): Koordinat => ({ sourceId, nr, side: null, provenance: 'placement' });
  const POSTER: Partial<UdgaveFaktaInput> = {
    udgaveForPersonRaekke: { '-1': '1', '-2': '3', '-3': '1' },
    koordinatForPersonRaekke: { '-1': kd('1', 'II-13'), '-3': kd('1', 'II-14') },
    postMarkeringer: [{ fra: '-3', til: '-1', rolle: 'henviser_til' }],
  };

  // -5 er en omtale uden egen post i 2018-20; dens faktum foldes ind under egen posts
  it('foldet_omtale_dato', () => {
    const dag = '3. juni 1741', dato = { date_min: '1741-06-03', date_max: '1741-06-03' };
    const rows = [r18(dag, dato), ...med(r18(dag, { person_id: -5, ...dato }), '1747'), r39(dag, dato)];
    for (const valgt of ['1', '3']) expect(kort(rows, valgt)).toEqual([[dag, ['1747'], false]]);
  });

  it('foldet_omtale_titel: også når den dækkende post kun står i en anden udgave', () => {
    const rows = [r18('', titel('greve')), r18('', titel('kammerherre')), ...med(r18('', { person_id: -5, ...titel('greve') }), 'lensgreve')];
    expect(kort(rows, '1')).toEqual(expect.arrayContaining([['greve', ['lensgreve'], false], ['kammerherre', [], false]]));
    expect(kort(rows, '1')).toHaveLength(2);
    expect(kort([...rows, r39('', titel('greve'))], '3')).toEqual([['greve', ['lensgreve'], false]]);
    expect(byg(rows, '3')).toMatchObject({ linjer: [], kunI: [{ redaktionens: [{ vaerdi: 'lensgreve', ved: 'greve' }] }] });
  });

  it('daempet_note: på linjen, noten står på', () => {
    const rows = [r18(), ...med(r18('1742', { person_id: -3 }), '1747')];
    const v = byg(rows, '1', POSTER);
    expect(v.linjer).toHaveLength(1);
    expect(v.linjer[0]).toMatchObject({ vaerdi: '1741', ogsaaSom: [{ vaerdi: '1742' }], redaktionens: [{ vaerdi: '1747' }] });
  });

  it('daempet_note: en titel følger notens linje, ikke den første med samme type i en anden udgave', () => {
    const rows = [r18('', titel('greve')), ...med(r18('', { person_id: -3, ...titel('baron') }), 'lensbaron')];
    expect(kort(rows, '1', POSTER)).toEqual([['greve', ['lensbaron'], false]]);
    // uden for udgaven vises noten slet ikke; oplysningen går ikke tabt
    expect(kort(rows, '3', POSTER)).toEqual([['lensbaron', [], true]]);
  });

  it('daempet_note: er noten hele linjen, står oplysningen under den', () => {
    // hovedopslaget har personrækken, men intet dødsfald
    const rows = [r18('', titel('greve')), ...med(r18('1742', { person_id: -3 }), '1747')];
    expect(byg(rows, '1', POSTER).linjer[1]).toMatchObject({ vaerdi: '1742', daempet: { vaerdi: '1742' }, redaktionens: [{ vaerdi: '1747' }] });
  });

  it('en markeret post med linjens egen værdi er bogens ord: linjen er ikke redaktionens', () => {
    const rows = [...kunR(r18(), '1747'), r18('1747', { person_id: -3 })];
    const v = byg(rows, '1', POSTER);
    expect(v.linjer).toHaveLength(1);
    expect(v.linjer[0].kilder).toHaveLength(2);
    expect(harMaerke(v)).toBe(false);
  });

  it('kun_i_to_vaerdier', () => {
    const rows = [r39('', titel('kammerherre')), ...med(r39('', titel('greve')), 'lensgreve'), r18()];
    const [k] = byg(rows, '1').kunI;
    expect([...k.vaerdier].sort()).toEqual(['greve', 'kammerherre']);
    expect(k.redaktionens).toEqual([{ vaerdi: 'lensgreve', kilder: [KB], ved: 'greve', factIds: expect.any(Array) }]);
  });

  it('»Kun i«: samme oplysning til to forskellige værdier står ved dem begge', () => {
    const rows = [...med(r39('', titel('greve')), 'lensgreve'), ...med(r39('', titel('baron')), 'lensgreve')];
    expect(byg(rows, '1').kunI[0].redaktionens!.map((x) => [x.vaerdi, x.ved])).toEqual([['lensgreve', 'greve'], ['lensgreve', 'baron']]);
  });

  it('»Kun i«: samme værdi som bogens egen giver intet', () => {
    expect(harMaerke(byg(med(r39('', titel('greve')), 'Greve'), '1'))).toBe(false);
  });
});

describe('værdien og kilden', () => {
  it('relativ_uoploest', () => {
    const foedt = r18('1. juni 1741', { faktatype: 'fødsel' });
    const under18 = [foedt, ...med(r18('2. juni 1741', { faktatype: 'dåb' }), '3. juni s.å.')];
    expect(kort(under18)[1]).toEqual(['2. juni 1741', ['3. juni s.å.'], false]);
    // også når oplysningen er selve linjen, og ens i begge udgavers visning
    const alene = [foedt, ...kunR(r18('', { faktatype: 'dåb' }), '3. juni s.å.')];
    expect(kort(alene)[1]).toEqual(['3. juni s.å.', [], true]);
    expect(byg(alene, '3').linjer).toEqual(byg(alene, '1').linjer.slice(1));
  });

  it('samme_vaerdi_samme_faktum', () => {
    for (const valgt of ['1', '3']) expect(harMaerke(byg(med(r18(), '1741'), valgt))).toBe(false);
    // bogens relative dato vises opløst; den samme tekst med en bedre kilde er stadig samme værdi
    const rows = [r18('1. juni 1741', { faktatype: 'fødsel' }), ...med(r18('3. s.m.', { faktatype: 'dåb' }), '3. s.m.')];
    expect(kort(rows)[1]).toEqual(['3. juni 1741', [], false]);
  });

  it('to_ens_to_kilder', () => {
    const rows = [...med(r18(), '1747'), ...med(r39(), '1747', VURDERING)];
    for (const valgt of ['1', '3']) expect(byg(rows, valgt).linjer[0].redaktionens).toEqual([{ vaerdi: '1747', kilder: [KB, JF], factIds: expect.any(Array) }]);
  });

  it('én påstand med to citationer: udgaven først, hver kilde én gang', () => {
    const [bog, r] = med(r18(), '1747');
    const rows = [bog, r, { ...r, ...VURDERING }, { ...r, record_label: 'dublet' }];
    expect(byg(rows).linjer[0].redaktionens).toEqual([{ vaerdi: '1747', kilder: [JF, KB], factIds: expect.any(Array) }]);
  });

  it('registreret_kilde_vises, og note_vises_aldrig: også når påstanden har begge dele', () => {
    const [bog, r] = med(r18(), '1747');
    const rows = [bog, r, { ...r, ...UDEN, udgavens_ord: true }];
    const kilder = (o: Partial<UdgaveFaktaInput>) => byg(rows, '1', o).linjer[0].redaktionens![0].kilder;
    expect(kilder({})).toEqual([KB]);
    expect(kilder({ kildeopslagFejlet: true })).toEqual([KB]);
    expect(kilder({ fritekstKilde: { [String(r.assertion_id)]: ['(kilde mangler)', 'brev, 1747'] } }))
      .toEqual([KB]);
  });

  it('blandet påstand: en kildetekst, der nævner udgaven, gør den ikke til bogens ord', () => {
    const [bog, r] = med(r18(), '1747');
    const rows = [bog, r, { ...r, ...UDEN, udgavens_ord: true }];
    const [l] = byg(rows, '1', { fritekstKilde: { [String(r.assertion_id)]: ['DAA 2018-20 har trykfejl'] } }).linjer;
    expect(l.vaerdi).toBe('1741');
    expect(l.redaktionens).toEqual([{ vaerdi: '1747', kilder: [KB], factIds: expect.any(Array) }]);
  });

  // redaktørens påstande uden registreret kilde, hver med sin note
  const medNoter = (rows: PublicPersonFactRow[]): Partial<UdgaveFaktaInput> => {
    const egne = rows.filter((r) => r.chosen && r.source_id == null).map((r) => String(r.assertion_id));
    return { egneUdenKilde: new Set(egne), fritekstKilde: Object.fromEntries(egne.map((x, i) => [x, [`HEMMELIG note ${i}`]])) };
  };

  it('kun_note_giver_mærke_uden_kilde: under bogens ord, som egen linje og under »Kun i …«', () => {
    const under18 = med(r18(), '1747', UDEN), alene = kunR(r18(), '1747', UDEN), kunI39 = med(r39(), '1747', UDEN);
    expect(byg(under18, '1', medNoter(under18)).linjer[0].redaktionens).toEqual([{ vaerdi: '1747', kilder: [], factIds: expect.any(Array) }]);
    for (const valgt of ['1', '3', null]) expect(byg(alene, valgt, medNoter(alene)).linjer[0].erRedaktionens).toEqual([]);
    expect(byg(kunI39, '1', medNoter(kunI39)).kunI[0].redaktionens).toEqual([{ vaerdi: '1747', kilder: [], factIds: expect.any(Array) }]);
  });

  it('note_vises_aldrig, heller ikke ved et andet udsagn', () => {
    const bog = r18();
    const andet = { ...med(bog, '1747', UDEN)[1], chosen: false };
    for (const rows of [med(r18(), '1747', UDEN), kunR(r39(), '1747', UDEN), med(r39(), '1747', UDEN), [bog, andet]]) {
      const id = String(rows[rows.length - 1].assertion_id);
      for (const valgt of ['1', '3', null]) {
        if (valgt === '3' && rows[0] === bog) continue; // et ikke-valgt udsagn står kun i sin egen udgave
        const v = JSON.stringify(byg(rows, valgt, { egneUdenKilde: new Set([id]), fritekstKilde: { [id]: ['HEMMELIG note'] } }));
        expect(v).toContain('1747');
        expect(v).not.toContain('HEMMELIG');
      }
    }
  });

  it('note_vises_aldrig ved navne, heller ikke når noten nævner en udgave', () => {
    for (const faktatype of ['navn', 'fødenavn', 'tilnavn', 'titel']) for (const note of ['HEMMELIG note', 'DAA 2018-20 s. 4 HEMMELIG', 'DAA 1939 HEMMELIG']) {
      const bog = { ...r18('Eksempel'), faktatype };
      const egen = med(bog, 'Eksempelsen', UDEN)[1];
      for (const rows of [[{ ...bog, chosen: false }, egen], [bog, { ...egen, chosen: false }]]) for (const valgt of ['1', '3', null]) {
        const id = String(egen.assertion_id);
        expect(JSON.stringify(byg(rows, valgt, { egneUdenKilde: new Set([id]), fritekstKilde: { [id]: [note] } }))).not.toContain('HEMMELIG');
      }
    }
  });

  it('ens_værdi_samles_trods_note', () => {
    const rows = [...med(r18(), '1747', UDEN), ...med(r39(), '1747', UDEN)];
    for (const valgt of ['1', '3']) expect(byg(rows, valgt, medNoter(rows)).linjer.map((l) => l.redaktionens)).toEqual([[{ vaerdi: '1747', kilder: [], factIds: expect.any(Array) }]]);
    const alene = [...kunR(r18(), '1747', UDEN), ...kunR(r39(), '1747', UDEN), ...kunR(r18(), '1747')];
    for (const valgt of ['1', '3']) expect(byg(alene, valgt, medNoter(alene)).linjer.map((l) => l.erRedaktionens)).toEqual([[KB]]);
  });

  it('en ny linje uden kilde er vært som en med kilde: en anden oplysning står under den', () => {
    const rows = [...kunR(r18(), '1747', UDEN), ...kunR(r39(), '1748', UDEN)];
    expect(kort(rows, '1', medNoter(rows))).toEqual([['1747', ['1748'], true]]);
  });

  it('sted_er_bogens', () => {
    const KIRKE = { stedId: 1, navn: 'Testrup Kirke', detalje: null };
    const bog = r18(), rows = med(bog, '1747');
    const sted: StedForFakta = { [id(bog)]: KIRKE };
    const [l] = byg(rows, '1', { stedForFakta: sted }).linjer;
    expect(l.sted).toBe('Testrup Kirke');
    expect(l.redaktionens).toEqual([{ vaerdi: '1747', kilder: [KB], factIds: expect.any(Array) }]);
    // linjen er kun bogens sted: det bliver stående
    const kunSted = r18('', { date_raw: null });
    expect(kort([kunSted, ...kunR(r39(), '1747')], '1', { stedForFakta: { [id(kunSted)]: KIRKE } })).toEqual([['Testrup Kirke', ['1747'], false]]);
    // en ny linje viser faktummets sted som andre linjer
    const ny = kunR(r39(), '1747');
    expect(byg(ny, '1', { stedForFakta: { [id(ny[0])]: KIRKE } }).linjer).toMatchObject([{ vaerdi: '1747', sted: 'Testrup Kirke', erRedaktionens: [KB] }]);
  });

  it('omstridt_med_valg', () => {
    const rows = med(r18('1741', { conclusion_status: 'omstridt' }), '1747');
    expect(byg(rows).linjer).toMatchObject([{ vaerdi: '1741', omstridt: true, redaktionens: [{ vaerdi: '1747' }] }]);
  });

  it('blandet_linje', () => {
    const rows = [r18('1747'), ...kunR(r18(), '1747')];
    for (const valgt of ['1', null]) {
      expect(byg(rows, valgt).linjer).toHaveLength(1);
      expect(harMaerke(byg(rows, valgt))).toBe(false);
    }
    // to af redaktionens med samme værdi er stadig redaktionens
    expect(kort([...kunR(r18(), '1747'), ...kunR(r18(), '1747')])).toEqual([['1747', [], true]]);
  });

  it('uden valgt udgave er redaktionens valg selve linjen', () => {
    const rows = [...med(r18(), '1747'), r39()];
    expect(kort(rows, null).sort()).toEqual([['1741', [], false], ['1747', [], true]]);
  });
});

describe('intet mærke', () => {
  it('anden_bogs_ord_intet', () => {
    const rows = med(r18(), '1747', { source_id: 3, source_label: 'DAA 1939', side: null, udgavens_ord: true });
    for (const valgt of ['1', '3', null]) expect(harMaerke(byg(rows, valgt))).toBe(false);
  });

  it('opslag_fejlet_intet_maerke', () => {
    const rows = med(r18(), '1747', UDEN);
    for (const valgt of ['1', '3', null]) expect(harMaerke(byg(rows, valgt, { kildeopslagFejlet: true }))).toBe(false);
  });

  it('en oplysning, der ikke er valgt, og et tomt valg', () => {
    const [bog, r] = med(r18(), '1747');
    expect(harMaerke(byg([{ ...bog, chosen: true }, { ...r, chosen: false }]))).toBe(false);
    expect(harMaerke(byg([bog, { ...r, date_raw: null }]))).toBe(false);
  });

  it('navn_uaendret', () => {
    for (const faktatype of ['navn', 'fødenavn', 'tilnavn']) {
      const bog = { faktatype, date_raw: null, vaerdi_tekst: 'Anna Eksempell' };
      for (const o of [KIRKEBOG, UDEN]) {
        const rows = [...med(r18('', bog), 'Anna Eksempel', o), ...med(r39('', bog), 'Anne Eksempel', o)];
        const egne = new Set(rows.filter((r) => r.chosen).map((r) => String(r.assertion_id)));
        for (const valgt of ['1', '3', null]) {
          const v = byg(rows, valgt, { egneUdenKilde: egne });
          expect(harMaerke(v)).toBe(false);
          expect(v).toEqual(byg(rows, valgt));
        }
      }
    }
  });
});

// de rækker, samme rækker i omvendt orden af redaktørens påstande
const byt = (rows: PublicPersonFactRow[]) => {
  const ider = rows.filter((r) => r.chosen && Number(r.assertion_id) >= 900001).map((r) => r.assertion_id).reverse();
  return rows.map((r) => (r.chosen && Number(r.assertion_id) >= 900001 ? { ...r, assertion_id: ider.shift()! } : r));
};

describe('den rigtige linje, og alle kilder', () => {
  it('en ny linje er aldrig vært: ens uanset påstandenes orden', () => {
    const rows = [...med(r39(), '1750'), ...kunR(r39(), '1747')];
    for (const r of [rows, byt(rows)]) {
      expect(kort(r, '1')).toEqual([['1747', [], true]]);
      expect(kunI(r, '1')).toEqual([['3', ['1741'], ['1750']]]);
    }
  });

  it('»Kun i …« med bogens ord går forud for en linje, der selv er redaktionens', () => {
    const rows = [...kunR(r18(), '1747'), ...med(r39(), '1750')];
    for (const r of [rows, byt(rows)]) {
      expect(kort(r, '1')).toEqual([['1747', [], true]]);
      expect(kunI(r, '1')).toEqual([['3', ['1741'], ['1750']]]);
    }
  });

  it('bogens linje går forud for redaktionens, også når den står sidst', () => {
    const rows = [...kunR(r18('', { date_min: '1735-01-01' }), '1735'), r18('1741', { date_min: '1741-01-01' }), ...kunR(r39(), '1748')];
    expect(kort(rows, '1')).toEqual([['1735', [], true], ['1741', ['1748'], false]]);
  });

  it('er der kun redaktionens linje, står en anden oplysning under den', () => {
    expect(kort([...kunR(r18(), '1747'), ...kunR(r39(), '1748')], '1')).toEqual([['1747', ['1748'], true]]);
  });

  it('bogens relative tekst med en bedre kilde er samme værdi, også set fra den anden udgave', () => {
    const f = { faktatype: 'fødsel' }, b = { faktatype: 'dåb' };
    const gammel = [r39('1. juni 1741', f), ...med(r39('3. s.m.', b), '3. s.m.')];
    const enig = byg([r18('1. juni 1741', f), r18('3. s.m.', b), ...gammel], '1');
    expect(enig.linjer[1]).toMatchObject({ vaerdi: '3. juni 1741', noter: [{ art: 'enig' }] });
    expect(harMaerke(enig)).toBe(false);
    const alene = byg(gammel, '1');
    expect(alene.kunI.map((k) => k.vaerdier)).toEqual([['1. juni 1741'], ['3. juni 1741']]);
    expect(harMaerke(alene)).toBe(false);
  });

  it('»skriver«: bogens egen værdi med en bedre kilde står stadig under den anden bogs', () => {
    const rows = [r18(), ...med(r39('1747'), '1747')];
    expect(byg(rows, '1').linjer).toMatchObject([{ vaerdi: '1741', noter: [{ art: 'skriver' }], redaktionens: [{ vaerdi: '1747', kilder: [KB] }] }]);
  });

  it('linjen selv: alle kilder, fra samme og fra en anden udgaves række', () => {
    const samme = [...kunR(r18(), '1747'), ...kunR(r18(), '1747', VURDERING)];
    expect(byg(samme, '1').linjer.map((l) => l.erRedaktionens)).toEqual([[KB, JF]]);
    const anden = [...kunR(r18(), '1747'), ...kunR(r39(), '1747', VURDERING), ...kunR(r39(), '1747')];
    for (const valgt of ['1', '3']) {
      const l = byg(anden, valgt).linjer;
      expect(l.map((x) => x.vaerdi)).toEqual(['1747']);
      expect(l[0].erRedaktionens).toHaveLength(2);
      expect(l[0].erRedaktionens).toEqual(expect.arrayContaining([KB, JF]));
      expect(l[0]).not.toHaveProperty('redaktionens');
    }
    const enPaastand = kunR(r18(), '1747');
    expect(byg([...enPaastand, { ...enPaastand[0], ...VURDERING }]).linjer[0].erRedaktionens).toEqual([JF, KB]);
  });

  it('en ny linje samler kilderne til samme værdi', () => {
    const rows = [r18('', titel('kammerherre')), ...kunR(r39('', titel('')), 'greve'), ...kunR(r39('', titel('')), 'Greve', VURDERING)];
    expect(kort(rows, '1')).toEqual([['kammerherre', [], false], ['greve', [], true]]);
    expect(byg(rows, '1').linjer[1].erRedaktionens).toEqual([KB, JF]);
  });

  it('står værdien allerede under en anden linje af typen, kommer der ingen ny linje', () => {
    const rows = [...med(r18('', titel('greve')), 'lensgreve'), ...kunR(r39('', titel('')), 'lensgreve', VURDERING)];
    for (const r of [rows, byt(rows)]) {
      const v = byg(r, '1');
      expect(v.linjer).toHaveLength(1);
      expect(v.linjer[0]).toMatchObject({ vaerdi: 'greve', redaktionens: [{ vaerdi: 'lensgreve', kilder: [KB, JF] }] });
    }
    // det samme under »Kun i …«
    const alene = [...med(r39('', titel('greve')), 'lensgreve'), ...kunR(r39('', titel('')), 'lensgreve', VURDERING)];
    expect(byg(alene, '1')).toMatchObject({ linjer: [], kunI: [{ vaerdier: ['greve'], redaktionens: [{ vaerdi: 'lensgreve', kilder: [KB, JF] }] }] });
  });

  it('samlede fakta: den hele dato vises frem for den relative', () => {
    for (const [a, b] of [['3. juni 1741', '3. s.m.'], ['3. s.m.', '3. juni 1741']]) {
      const rows = [r18('1. juni 1741', { faktatype: 'fødsel' }), ...kunR(r18('', { faktatype: 'dåb' }), a), ...kunR(r18('', { faktatype: 'dåb' }), b)];
      expect(kort(rows)[1]).toEqual(['3. juni 1741', [], true]);
    }
  });

  it('en registreret kilde uden navn nævnes ikke', () => {
    const [bog, r] = med(r18(), '1747');
    const ukendt = { ...r, source_id: 98, source_label: null, side: null };
    expect(byg([bog, r, ukendt]).linjer[0].redaktionens).toEqual([{ vaerdi: '1747', kilder: [KB], factIds: expect.any(Array) }]);
    expect(byg([bog, ukendt]).linjer[0].redaktionens![0].kilder).toEqual([]);
  });

  it('bogens linjer, noter og rækkefølge er uændrede, når en oplysning hægtes på', () => {
    const rows = [r18('1700', { faktatype: 'fødsel' }), ...med(r18(), '1747'), ...med(r39('1742'), '1748'), r18('', titel('greve')),
      ...med(r39('', titel('baron')), 'lensbaron'), r39('1743', { faktatype: 'begravelse' })];
    for (const valgt of ['1', '3']) {
      const op = byggOp(input(rows), valgt), v = byg(rows, valgt);
      expect(harMaerke(v)).toBe(true);
      expect(v.linjer.map(({ redaktionens: _r, ...l }) => l))
        .toEqual(op.linjer.map((l) => expect.objectContaining({ noegle: l.noegle, vaerdi: l.vaerdi, noter: l.noter, andre: l.andre, kilder: l.kilder, omstridt: l.omstridt })));
      expect(v.kunI.map(({ redaktionens: _r, factIds: _f, ...k }) => k))
        .toEqual(op.kunI.map((k) => ({ udgave: k.udgave, faktatype: k.faktatype, vaerdier: k.poster.map((x) => x.vaerdi) })));
    }
  });

  it('uden noget, der kan være redaktionens, springes påhægtningen over med samme resultat', () => {
    const rows = [r18('1700', { faktatype: 'fødsel' }), r18(), r39('1742'), r39('', titel('baron')), r18('', { ...titel('greve'), ...UDEN })];
    const maal = (alle: PublicPersonFactRow[], egneUdenKilde?: ReadonlySet<string>) => {
      let laest = 0;
      const i = { ...input(alle, egneUdenKilde ? { egneUdenKilde } : {}) };
      Object.defineProperty(i, 'rows', { get() { laest++; return alle; } });
      return ['1', '3', null].map((valgt) => { laest = 0; const v = byggUdgaveFakta(i, valgt); return { v, laest }; });
    };
    // en påstand, personen ikke har: samme svar, men påhægtningen regnes ud
    const fuld = maal(rows, new Set(['fremmed'])), mangler = maal(rows), tom = maal(rows, new Set());
    fuld.forEach((f, n) => {
      for (const kort of [mangler[n], tom[n]]) {
        expect(kort.v).toEqual(f.v);
        expect(kort.laest).toBeLessThan(f.laest);
      }
    });
    // hver af de to slags oplysninger er nok til, at den ikke springes over
    expect(harMaerke(maal(med(r18(), '1747'))[0].v)).toBe(true);
    const egen = kunR(r18(), '1747', { ...UDEN, udgavens_ord: true });
    expect(harMaerke(maal(egen, new Set([String(egen[0].assertion_id)]))[0].v)).toBe(true);
  });
});
