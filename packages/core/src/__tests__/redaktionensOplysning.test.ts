// #552 (spec 2026-12-23-redaktion-samlet-interface-design.md, afsnit 6.1): hvad er redaktionens oplysning, og hvordan
// skrives dens kilde? Alle personer, kilder og værdier er opdigtede.
import { describe, it, expect } from 'vitest';
import type { PublicPersonFactRow } from '../personFacts';
import { byggUdgaveFakta, type Udgave, type UdgaveFaktaInput } from '../editionFacts';
import { REDAKTION_UNDTAGET, egneKilderFraSvar, erRedaktionens, kildeopslagIder, redaktionensKilde } from '../redaktionensOplysning';

let next = -1;
const row = (o: Partial<PublicPersonFactRow> = {}): PublicPersonFactRow => {
  const id = next--;
  return {
    person_id: -1, fact_id: id, faktatype: 'død', conclusion_status: 'afklaret', assertion_id: id, chosen: true,
    vaerdi_tekst: null, date_raw: '1741', date_min: null, date_max: null, date_qualifier: null, date_certainty: null,
    source_id: 1, source_label: 'DAA 2018-20', side: null, record_ref: null, record_label: null, citation_label: null,
    ...o,
  };
};
const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
const D39: Udgave = { sourceId: '3', label: 'DAA 1939', aar: 1939 };
const input = (rows: PublicPersonFactRow[], o: Partial<UdgaveFaktaInput> = {}): UdgaveFaktaInput => ({
  rows, udgaver: [D39, D18], udgaveForPersonRaekke: { '-1': '1' }, fritekstKilde: {}, ...o,
});
const egen = (r: PublicPersonFactRow) => new Set([String(r.assertion_id)]);
const uden = { source_id: null, source_label: null };
const kirkebog = { source_id: 99, source_label: 'Kirkebog for Eksempelby', side: '12', udgavens_ord: false };
const NAVNETYPER = ['navn', 'fødenavn', 'tilnavn'];

describe('erRedaktionens og redaktionensKilde', () => {
  it('vurdering_er_redaktionens', () => {
    const r = row({ source_id: 3, source_label: 'DAA 1939', side: '55', udgavens_ord: false });
    expect(erRedaktionens([r], input([r]))).toBe(true);
    expect(redaktionensKilde([r], input([r]))).toEqual({ tekst: 'jf. DAA 1939, s. 55', vurdering: true });
  });

  it('kirkebog_uden_forklaring', () => {
    const r = row(kirkebog);
    expect(erRedaktionens([r], input([r]))).toBe(true);
    expect(redaktionensKilde([r], input([r]))).toEqual({ tekst: 'Kilde: Kirkebog for Eksempelby, s. 12', vurdering: false });
    const udenSide = row({ ...kirkebog, side: null });
    expect(redaktionensKilde([udenSide], input([udenSide])).tekst).toBe('Kilde: Kirkebog for Eksempelby');
  });

  it('sidetallet skrives som ved bogens kilder', () => {
    const r = row({ ...kirkebog, source_label: 'Eksempelbogen side 14', side: null });
    expect(redaktionensKilde([r], input([r])).tekst).toBe('Kilde: Eksempelbogen, s. 14');
  });

  it('udgaven går forud for en anden kilde på samme påstand', () => {
    const a = row(kirkebog);
    const b = { ...a, source_id: 3, source_label: 'DAA 1939', side: '55' };
    expect(erRedaktionens([a, b], input([a, b]))).toBe(true);
    expect(redaktionensKilde([a, b], input([a, b]))).toEqual({ tekst: 'jf. DAA 1939, s. 55', vurdering: true });
  });

  it('er én af kilderne bogens egne ord, er påstanden ikke redaktionens', () => {
    const a = row(kirkebog);
    const b = { ...a, source_id: 3, source_label: 'DAA 1939', udgavens_ord: true };
    expect(erRedaktionens([a, b], input([a, b]))).toBe(false);
  });

  it('egen_fritekst', () => {
    const r = row(uden);
    const inp = input([r], { egneUdenKilde: egen(r), fritekstKilde: { [String(r.assertion_id)]: ['brev, 1747'] } });
    expect(erRedaktionens([r], inp)).toBe(true);
    expect(redaktionensKilde([r], inp)).toEqual({ tekst: 'Kilde: brev, 1747', vurdering: false });
    const flere = { ...inp, fritekstKilde: { [String(r.assertion_id)]: ['brev, 1747', '(kilde mangler)', 'gravsten'] } };
    expect(redaktionensKilde([r], flere).tekst).toBe('Kilde: brev, 1747; gravsten');
  });

  it('import_uden_kilde', () => {
    const r = row(uden);
    expect(erRedaktionens([r], input([r]))).toBe(false);
    expect(erRedaktionens([r], input([r], { egneUdenKilde: new Set() }))).toBe(false);
  });

  it('en bogpost er aldrig redaktionens, heller ikke hvis id\'et står i egneUdenKilde', () => {
    const r = row({ ...uden, record_ref: 'rec-eksempel' });
    expect(erRedaktionens([r], input([r], { egneUdenKilde: egen(r) }))).toBe(false);
  });

  it('anden_bogs_ord', () => {
    const r = row({ source_id: 3, source_label: 'DAA 1939' });
    for (const udgavens_ord of [true, null, undefined]) {
      expect(erRedaktionens([{ ...r, udgavens_ord }], input([r]))).toBe(false);
    }
  });

  it('standardtekst_er_tom', () => {
    const r = row(uden);
    for (const tekster of [['(kilde mangler)'], [' (kilde mangler) ', '  '], []]) {
      const inp = input([r], { egneUdenKilde: egen(r), fritekstKilde: { [String(r.assertion_id)]: tekster } });
      expect(redaktionensKilde([r], inp)).toEqual({ tekst: 'Kilde ikke registreret', vurdering: false });
    }
  });

  it.each([['Kilde: brev, 1747'], ['kilde:brev, 1747'], ['  KILDE :  brev, 1747 '], ['Kilde: Kilde: brev, 1747']])('et ledende »Kilde:« gentages ikke: %s', (tekst) => {
    const r = row(uden);
    const med = (...t: string[]) => redaktionensKilde([r], input([r], { egneUdenKilde: egen(r), fritekstKilde: { [String(r.assertion_id)]: t } })).tekst;
    expect(med(tekst)).toBe('Kilde: brev, 1747');
    expect(med('gravsten', tekst)).toBe('Kilde: gravsten; brev, 1747');
  });

  it('»Kilde:« uden tekst er tom, og ordet inde i teksten bliver stående', () => {
    const r = row(uden);
    const med = (t: string) => redaktionensKilde([r], input([r], { egneUdenKilde: egen(r), fritekstKilde: { [String(r.assertion_id)]: [t] } })).tekst;
    expect(med('Kilde:')).toBe('Kilde ikke registreret');
    expect(med('Kilde: (kilde mangler)')).toBe('Kilde ikke registreret');
    expect(med('Kildeskrift: side 2')).toBe('Kilde: Kildeskrift: side 2');
  });

  it('opslag_fejlet', () => {
    const r = row(uden);
    const inp = input([r], { kildeopslagFejlet: true });
    expect(erRedaktionens([r], inp)).toBe(false);
    expect(redaktionensKilde([r], inp)).toEqual({ tekst: 'Kilden kunne ikke hentes', vurdering: false });
    // en registreret kilde kommer med selve oplysningen og er kendt, selv om opslaget fejlede
    const k = row(kirkebog);
    expect(redaktionensKilde([k], input([k], { kildeopslagFejlet: true })).tekst).toBe('Kilde: Kirkebog for Eksempelby, s. 12');
  });

  it('navne_undtaget', () => {
    expect([...REDAKTION_UNDTAGET].sort()).toEqual([...NAVNETYPER].sort());
    for (const faktatype of NAVNETYPER) {
      const v = row({ faktatype, ...kirkebog });
      const f = row({ faktatype, ...uden });
      expect(erRedaktionens([v], input([v]))).toBe(false);
      expect(erRedaktionens([f], input([f], { egneUdenKilde: egen(f) }))).toBe(false);
    }
  });
});

describe('en kildetekst, der nævner udgaven', () => {
  const TEKST = 'Kirkebog; DAA 2018-20 har trykfejl';
  // bogens påstand og redaktørens valgte uden kilde på samme faktum
  const par = (faktatype: string, bog: Partial<PublicPersonFactRow>, red: Partial<PublicPersonFactRow>) => {
    const b = row({ faktatype, chosen: false, ...bog });
    const r = row({ faktatype, ...uden, ...red, fact_id: b.fact_id });
    return { b, r };
  };

  it('fritekst_naevner_udgaven', () => {
    const { b, r } = par('død', { date_raw: '1741' }, { date_raw: '1747' });
    const foer = input([b, r], { fritekstKilde: { [String(r.assertion_id)]: [TEKST] } });
    // uden de nye felter er alt som før: teksten gør redaktørens oplysning til udgavens egne ord
    expect(byggUdgaveFakta(foer, '1').linjer.map((l) => l.vaerdi)).toEqual(['1747']);
    const linjer = byggUdgaveFakta({ ...foer, egneUdenKilde: egen(r) }, '1').linjer;
    expect(linjer.map((l) => l.vaerdi)).toEqual(['1741']);
  });

  it('fritekst_navn_uaendret', () => {
    for (const faktatype of NAVNETYPER) {
      const { b, r } = par(faktatype, { date_raw: null, vaerdi_tekst: 'Anna Eksempell' }, { date_raw: null, vaerdi_tekst: 'Anna Eksempel' });
      const foer = input([b, r], { fritekstKilde: { [String(r.assertion_id)]: [TEKST] } });
      for (const valgt of ['1', '3', null]) {
        expect(byggUdgaveFakta({ ...foer, egneUdenKilde: egen(r) }, valgt)).toEqual(byggUdgaveFakta(foer, valgt));
      }
      expect(byggUdgaveFakta(foer, '1').linjer[0].vaerdi).toBe('Anna Eksempel');
    }
  });

  it('ikke_valgt_navn_uaendret', () => {
    for (const faktatype of NAVNETYPER) {
      const valgt = row({ faktatype, date_raw: null, vaerdi_tekst: 'Anna Eksempel', ...kirkebog });
      const gammel = row({ faktatype, date_raw: null, vaerdi_tekst: 'Anne Eksempel', ...uden, chosen: false, fact_id: valgt.fact_id });
      const foer = input([valgt, gammel], { fritekstKilde: { [String(gammel.assertion_id)]: [TEKST] } });
      // kontrol: den gamle påstand tæller som udgavens egen på grund af teksten
      expect(byggUdgaveFakta(foer, '1').linjer[0].vaerdi).toBe('Anne Eksempel');
      for (const v of ['1', '3', null]) {
        expect(byggUdgaveFakta({ ...foer, egneUdenKilde: egen(gammel) }, v)).toEqual(byggUdgaveFakta(foer, v));
      }
    }
  });
});

describe('kilden under »Andre udsagn«', () => {
  const kilder = (inp: UdgaveFaktaInput) => byggUdgaveFakta(inp, '1').linjer[0].andre.map((a) => a.source);
  const med = (andet: Partial<PublicPersonFactRow>) => {
    const b = row();
    const a = row({ date_raw: '1747', ...andet, chosen: false, fact_id: b.fact_id });
    return { a, inp: input([b, a]) };
  };

  it('redaktionens påstande skriver kilden efter reglen', () => {
    expect(kilder(med(kirkebog).inp)).toEqual([{ kind: 'import', label: 'Kilde: Kirkebog for Eksempelby, s. 12', recordRef: null }]);
    expect(kilder(med({ source_id: 3, source_label: 'DAA 1939', side: '55', udgavens_ord: false }).inp))
      .toEqual([{ kind: 'import', label: 'jf. DAA 1939, s. 55', recordRef: null, vurdering: true }]);
    const { a, inp } = med(uden);
    expect(kilder({ ...inp, egneUdenKilde: egen(a), fritekstKilde: { [String(a.assertion_id)]: ['brev, 1747'] } }))
      .toEqual([{ kind: 'ingen', label: 'Kilde: brev, 1747', recordRef: null }]);
  });

  it('en påstand med to kilder viser dem begge', () => {
    const { a, inp } = med(kirkebog);
    const to = { ...inp, rows: [...inp.rows, { ...a, source_id: 3, source_label: 'DAA 1939', side: '55' }] };
    expect(kilder(to).map((k) => k.label)).toEqual(['Kilde: Kirkebog for Eksempelby, s. 12', 'jf. DAA 1939, s. 55']);
  });

  it('importens påstand uden kilde er uændret, også når teksten er kendt', () => {
    const { a, inp } = med(uden);
    expect(kilder({ ...inp, fritekstKilde: { [String(a.assertion_id)]: ['brev, 1747'] } }))
      .toEqual([{ kind: 'ingen', label: 'Kilde ikke registreret', recordRef: null }]);
  });

  it('et fejlet opslag siges ved påstande uden kilde og bogpost, og kun ved dem', () => {
    const fejlet = (o: Partial<PublicPersonFactRow>) => kilder({ ...med(o).inp, kildeopslagFejlet: true }).map((k) => k.label);
    expect(fejlet(uden)).toEqual(['Kilden kunne ikke hentes']);
    expect(fejlet({ source_id: 3, source_label: 'DAA 1939', side: '55' })).toEqual(['DAA 1939, s. 55']);
    expect(fejlet({ ...uden, record_ref: 'rec-eksempel', citation_label: 'DAA 1939, s. 55' })).toEqual(['DAA 1939, s. 55']);
  });

  it('navne er uændrede, også når opslaget fejler', () => {
    for (const faktatype of NAVNETYPER) {
      const b = row({ faktatype, date_raw: null, vaerdi_tekst: 'Anna Eksempel' });
      for (const o of [kirkebog, uden]) {
        const a = row({ faktatype, date_raw: null, vaerdi_tekst: 'Anne Eksempel', ...o, chosen: false, fact_id: b.fact_id });
        const foer = input([b, a]);
        expect(byggUdgaveFakta({ ...foer, egneUdenKilde: egen(a) }, '1')).toEqual(byggUdgaveFakta(foer, '1'));
        expect(byggUdgaveFakta({ ...foer, kildeopslagFejlet: true }, '1')).toEqual(byggUdgaveFakta(foer, '1'));
      }
    }
  });
});

// Kildeopslaget (web og mobil henter; reglen står her).
describe('kildeopslagIder og egneKilderFraSvar', () => {
  const udenKilde = (assertion_id: number, o: Partial<PublicPersonFactRow> = {}) => row({ ...uden, assertion_id, ...o });
  const egenP = (id: number, citation: { citat_tekst: string | null; source_id: number | null }[] = []) => ({ id, uforanderlig: false, citation });
  const importeret = (id: number, citation: { citat_tekst: string | null; source_id: number | null }[] = []) => ({ id, uforanderlig: true, citation });
  const note = (citat_tekst: string | null, source_id: number | null = null) => ({ citat_tekst, source_id });

  it('slaar_kun_paastande_uden_kilde_og_bogpost_op, hver én gang og også de ikke-valgte', () => {
    expect(kildeopslagIder([udenKilde(10), udenKilde(10), udenKilde(11, { chosen: false }), udenKilde(12, { source_id: 1 }),
      udenKilde(13, { record_ref: 'r1' }), udenKilde(14, { faktatype: 'forældrefamilie' }), udenKilde(15, { faktatype: 'forældre_ukendt' })]))
      .toEqual(['10', '11']);
    expect(kildeopslagIder([row()])).toEqual([]);
  });
  it('uforanderlig_false_er_egen; note på en registreret kilde og tom tekst er ikke kildetekst', () => {
    expect(egneKilderFraSvar([udenKilde(10)], [egenP(10, [note('Redaktørens tekst'), note('  '), note(null), note('Note til redaktionen', 5)])]))
      .toEqual({ fritekstKilde: { '10': ['Redaktørens tekst'] }, egneUdenKilde: new Set(['10']) });
  });
  it('import_er_ikke_egen (heller ikke ukendt)', () => {
    const svar = egneKilderFraSvar([udenKilde(10), udenKilde(11)], [importeret(10, [note('Importens tekst')]), { id: 11, uforanderlig: null, citation: null }]);
    expect([...svar.egneUdenKilde]).toEqual([]);
    expect(svar.fritekstKilde).toEqual({ '10': ['Importens tekst'] });
  });
  it('ikke_valgt_med: kildetekst kun til redaktørens egen', () => {
    const svar = egneKilderFraSvar([udenKilde(10, { chosen: false }), udenKilde(11, { chosen: false })],
      [egenP(10, [note('Kirkebogen')]), importeret(11, [note('Importens tekst')])]);
    expect([...svar.egneUdenKilde]).toEqual(['10']);
    expect(svar.fritekstKilde).toEqual({ '10': ['Kirkebogen'] });
  });
  it('ikke_valgt_navn_ikke_med', () => {
    const rows = [...NAVNETYPER.map((faktatype, i) => udenKilde(10 + i, { faktatype, chosen: false })), udenKilde(20, { faktatype: 'navn' })];
    const svar = egneKilderFraSvar(rows, [10, 11, 12, 20].map((id) => egenP(id, [note('Kirkebogen')])));
    expect(svar.fritekstKilde).toEqual({ '20': ['Kirkebogen'] });
    expect([...svar.egneUdenKilde]).toEqual(['10', '11', '12', '20']);
  });
  it('paastand_uden_citation er stadig egen', () => {
    expect(egneKilderFraSvar([udenKilde(10)], [egenP(10)])).toEqual({ fritekstKilde: {}, egneUdenKilde: new Set(['10']) });
  });
});
