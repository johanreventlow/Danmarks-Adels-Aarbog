// Redaktionens linjer med rettemål (#552). Alle navne, steder og datoer er opdigtede.
import { describe, expect, it } from 'vitest';
import type { PublicPersonFactRow } from '../personFacts';
import { byggUdgaveFakta, redaktionensPaaSiden, udgaveForRaekker, type StedForFakta, type Udgave, type UdgaveFaktaInput } from '../editionFacts';
import { byggRedaktionsLinjer, type RedaktionsLinje } from '../redaktionsLinjer';
import sager from './fixtures/laeservirkning.json';

let next = 1;
const row = (o: Partial<PublicPersonFactRow> = {}): PublicPersonFactRow => {
  const id = next++;
  return {
    person_id: 1, fact_id: id, faktatype: 'død', conclusion_status: 'afklaret', assertion_id: id, chosen: true,
    vaerdi_tekst: null, date_raw: '1741', date_min: null, date_max: null, date_qualifier: null, date_certainty: null,
    source_id: 1, source_label: 'DAA 2018-20', side: null, record_ref: null, record_label: null, citation_label: null,
    ...o,
  };
};
const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
const D39: Udgave = { sourceId: '3', label: 'DAA 1939', aar: 1939 };
const r18 = (o: Partial<PublicPersonFactRow> = {}) => row({ person_id: 10, source_id: 1, source_label: 'DAA 2018-20', ...o });
const r39 = (o: Partial<PublicPersonFactRow> = {}) => row({ person_id: 20, source_id: 3, source_label: 'DAA 1939', ...o });
const tekst = (vaerdi_tekst: string, o: Partial<PublicPersonFactRow> = {}) => ({ vaerdi_tekst, date_raw: null, ...o });
// redaktørens valgte påstand på samme faktum som bogens (som da ikke er valgt)
const redaktoer = (bog: PublicPersonFactRow, o: Partial<PublicPersonFactRow>) =>
  row({ ...bog, assertion_id: next++, chosen: true, source_id: 9, source_label: 'Eksempel Kirkebog', udgavens_ord: false, ...o });
const input = (rows: PublicPersonFactRow[], o: Partial<UdgaveFaktaInput> = {}): UdgaveFaktaInput => ({
  rows, udgaver: [D39, D18], udgaveForPersonRaekke: { '10': '1', '11': '1', '20': '3', '21': '3' }, fritekstKilde: {}, ...o,
});
const byg = (inp: UdgaveFaktaInput, egne: PublicPersonFactRow[] = [], valgt: string | null = '1') =>
  byggRedaktionsLinjer(inp, valgt, new Set(egne.map((r) => String(r.assertion_id))));
const rolleOgFakta = (l: RedaktionsLinje) => l.maal.map((m) => [m.rolle, m.udgave?.sourceId ?? null, m.factId]);
const id = (r: PublicPersonFactRow) => String(r.fact_id);
const paastand = (r: PublicPersonFactRow) => String(r.assertion_id);

describe('byggRedaktionsLinjer', () => {
  it('en_udgave', () => {
    const a = r18();
    expect(byg(input([a]))).toEqual([{
      noegle: `død:${id(a)}`, faktatype: 'død', vaerdi: '1741', redaktionens: null, bogensOrd: [], enige: [], kunI: null,
      spaerret: null, visesForLaesere: true, daempet: false, stedMaal: [],
      maal: [{ rolle: 'linje', udgave: D18, personId: '10', factId: id(a), vistAssertionId: paastand(a), valgtAssertionId: paastand(a), egen: false, valgtVaerdi: '1741', spaerret: null }],
    }]);
  });

  it('enige_udgaver', () => {
    const a = r18(), b = r39();
    const [l, ...resten] = byg(input([a, b]));
    expect(resten).toEqual([]);
    expect(l.enige).toEqual([D39]);
    expect(l.bogensOrd).toEqual([]);
    expect(l.maal.map((m) => [m.rolle, m.udgave, m.personId, m.factId, m.vistAssertionId])).toEqual([
      ['linje', D18, '10', id(a), paastand(a)], ['enig', D39, '20', id(b), paastand(b)],
    ]);
  });

  it('uenige_udgaver', () => {
    const a = r18({ date_raw: '1747' }), b = r39();
    const [l, ...resten] = byg(input([a, b]));
    expect(resten).toEqual([]);
    expect(l).toMatchObject({ vaerdi: '1747', enige: [], bogensOrd: [{ udgave: D39, vaerdi: '1741' }] });
    expect(rolleOgFakta(l)).toEqual([['linje', '1', id(a)], ['skriver', '3', id(b)]]);
  });

  it('kun_i_aeldre', () => {
    const b = r39();
    const [l] = byg(input([r18(tekst('Eksempel', { faktatype: 'navn' })), b])).filter((x) => x.faktatype === 'død');
    expect(l).toMatchObject({ vaerdi: '1741', kunI: D39, enige: [], bogensOrd: [], spaerret: null });
    expect(l.maal).toEqual([{ rolle: 'kun-i', udgave: D39, personId: '20', factId: id(b), vistAssertionId: paastand(b), valgtAssertionId: paastand(b), egen: false, valgtVaerdi: '1741', spaerret: null }]);
  });

  it('kun_i_aeldre: to rækker med samme værdi er to mål, to værdier er to linjer med hver sin nøgle', () => {
    const t = { faktatype: 'titel' };
    const a = r39(tekst('greve', t)), b = r39(tekst('Greve', { ...t, person_id: 21 })), c = r39(tekst('kammerherre', t));
    const ls = byg(input([r18(), a, b, c])).filter((l) => l.kunI);
    expect(ls.map((l) => [l.vaerdi, l.maal.map((m) => m.factId)])).toEqual([['greve', [id(a), id(b)]], ['kammerherre', [id(c)]]]);
    expect(new Set(ls.map((l) => l.noegle)).size).toBe(2);
  });

  it('redaktionens_valgt', () => {
    const bog = r18({ chosen: false }), red = redaktoer(bog, { date_raw: '1747' });
    const inp = input([bog, red]);
    const [l] = byg(inp, [red]);
    expect(l).toMatchObject({
      vaerdi: '1747', bogensOrd: [{ udgave: D18, vaerdi: '1741' }], enige: [],
      redaktionens: { vaerdi: '1747', assertionId: paastand(red), factId: id(bog), personId: '10' },
    });
    expect(l.maal).toEqual([{ rolle: 'linje', udgave: D18, personId: '10', factId: id(bog), vistAssertionId: paastand(bog), valgtAssertionId: paastand(red), egen: true, valgtVaerdi: '1747', spaerret: null }]);
    expect(byggUdgaveFakta(inp, '1').linjer[0].vaerdi).toBe('1741');
  });

  it('redaktionens_valgt: de andre bøger holdes op mod redaktionens værdi, ikke mod bogens', () => {
    const bog = r18({ chosen: false }), red = redaktoer(bog, { date_raw: '1747' });
    const [enigMedBogen] = byg(input([bog, red, r39()]), [red]);
    expect(enigMedBogen.enige).toEqual([]);
    expect(enigMedBogen.bogensOrd).toEqual([{ udgave: D18, vaerdi: '1741' }, { udgave: D39, vaerdi: '1741' }]);
    expect(enigMedBogen.maal.map((m) => m.rolle)).toEqual(['linje', 'skriver']);
    const [enigMedRedaktionen] = byg(input([bog, red, r39({ date_raw: '1747' })]), [red]);
    expect(enigMedRedaktionen.enige).toEqual([D39]);
    expect(enigMedRedaktionen.bogensOrd).toEqual([{ udgave: D18, vaerdi: '1741' }]);
    expect(enigMedRedaktionen.maal.map((m) => m.rolle)).toEqual(['linje', 'enig']);
  });

  it('redaktionens_valgt på en oplysning, der kun står i den ældre bog', () => {
    const bog = r39({ chosen: false }), red = redaktoer(bog, { date_raw: '1747' });
    const [l] = byg(input([bog, red]), [red]);
    expect(l).toMatchObject({ vaerdi: '1747', kunI: D39, bogensOrd: [{ udgave: D39, vaerdi: '1741' }], redaktionens: { vaerdi: '1747' } });
  });

  it('redaktionens_valgt uden valgt udgave: bogens ord og rækkens udgave er stadig med', () => {
    const bog = r18({ chosen: false }), red = redaktoer(bog, { date_raw: '1747' });
    const [l] = byg(input([bog, red]), [red], null);
    expect(l).toMatchObject({ vaerdi: '1747', bogensOrd: [{ udgave: D18, vaerdi: '1741' }] });
    expect(l.maal).toMatchObject([{ rolle: 'linje', udgave: D18, vistAssertionId: paastand(red), valgtAssertionId: paastand(red) }]);
  });

  it('redaktionens tidligere, fravalgte påstand er aldrig bogens ord', () => {
    const bog = r18({ chosen: false });
    const gammel = redaktoer(bog, { date_raw: '1746', chosen: false, source_id: 1, udgavens_ord: true });
    const red = redaktoer(bog, { date_raw: '1747' });
    expect(byg(input([bog, gammel, red]), [gammel, red])[0].bogensOrd).toEqual([{ udgave: D18, vaerdi: '1741' }]);
  });

  it('en anden bogs ord på linjens eget faktum gentages ikke, når bogen selv »skriver« det', () => {
    const a = r18({ date_raw: '1747' }), citat = row({ ...a, assertion_id: next++, chosen: false, date_raw: '1741', source_id: 3, source_label: 'DAA 1939' });
    expect(byg(input([a, citat]))[0].bogensOrd).toEqual([{ udgave: D39, vaerdi: '1741' }]);
    expect(byg(input([a, citat, r39()]))[0].bogensOrd).toEqual([{ udgave: D39, vaerdi: '1741' }]);
  });

  it('rettet_laesefejl_er_ikke_egen', () => {
    // den rettede påstand citerer udgaven selv med bogens ord
    const bog = r18({ chosen: false }), rettet = row({ ...bog, assertion_id: next++, chosen: true, date_raw: '1747', udgavens_ord: true });
    const [l] = byg(input([bog, rettet]));
    expect(l).toMatchObject({ vaerdi: '1747', redaktionens: null });
    expect(l.maal).toMatchObject([{ egen: false, vistAssertionId: paastand(rettet), valgtAssertionId: paastand(rettet) }]);
  });

  describe('målets egen spærring', () => {
    const omstridt = (o: Partial<PublicPersonFactRow>) => {
      const a = r39({ conclusion_status: 'omstridt', ...o });
      return [a, row({ ...a, assertion_id: next++, chosen: false, date_raw: '1748' })];
    };
    const maal = (rows: PublicPersonFactRow[]) => {
      const [l, ...resten] = byg(input([r18(), ...rows]));
      expect(resten).toEqual([]);
      expect(l.spaerret).toBeNull(); // linjens egen bog er afklaret
      return l.maal.map((m) => [m.rolle, m.spaerret, m.valgtVaerdi]);
    };
    it('omstridt skriver', () =>
      expect(maal(omstridt({ date_raw: '1747' }))).toEqual([['linje', null, '1741'], ['skriver', 'omstridt', '1747']]));
    it('omstridt enig', () =>
      expect(maal(omstridt({ date_raw: '1741' }))).toEqual([['linje', null, '1741'], ['enig', 'omstridt', '1741']]));
    it('uden valgt påstand', () =>
      expect(maal([r39({ chosen: false })])).toEqual([['linje', null, '1741'], ['skriver', 'uden-valg', null]]));
    it('tomt valg med andre udsagn', () => {
      const a = r39({ chosen: false });
      expect(maal([a, row({ ...a, assertion_id: next++, chosen: true, date_raw: null })])).toEqual([['linje', null, '1741'], ['skriver', 'uden-valg', null]]);
    });
  });

  it('redaktørens valg på en anden udgaves faktum ses på målet, også spejlvendt', () => {
    const ny = r18(), gl = r39({ chosen: false }), red = redaktoer(gl, { date_raw: '1747' });
    const [l] = byg(input([ny, gl, red]), [red]);
    expect(l).toMatchObject({ vaerdi: '1741', redaktionens: null, enige: [D39] });
    expect(l.maal.map((m) => [m.rolle, m.egen, m.valgtVaerdi])).toEqual([['linje', false, '1741'], ['enig', true, '1747']]);

    const ny2 = r18({ chosen: false }), gl2 = r39(), red2 = redaktoer(ny2, { date_raw: '1747' });
    const [s] = byg(input([ny2, gl2, red2]), [red2], '3');
    expect(s).toMatchObject({ vaerdi: '1741', redaktionens: null, enige: [D18] });
    expect(s.maal.map((m) => [m.rolle, m.udgave, m.egen, m.valgtVaerdi])).toEqual([['linje', D39, false, '1741'], ['enig', D18, true, '1747']]);
  });

  it('to fakta på linjen med hver sit redaktørvalg: begge værdier ses på målene', () => {
    const a = r18({ chosen: false }), ra = redaktoer(a, { date_raw: '1747' });
    const b = r18({ chosen: false }), rb = redaktoer(b, { date_raw: '1748' });
    const [l, ...resten] = byg(input([a, ra, b, rb]), [ra, rb]);
    expect(resten).toEqual([]);
    expect(l.redaktionens?.vaerdi).toBe('1747');
    expect(l.maal.map((m) => [m.factId, m.egen, m.valgtVaerdi])).toEqual([[id(a), true, '1747'], [id(b), true, '1748']]);
  });

  it('redaktørens oplysning på den ældre række uden bogværdi er sin egen linje, hos læserne med redaktionens mærke', () => {
    const navn = r18(tekst('Eksempel', { faktatype: 'navn' })), grav = r18({ faktatype: 'begravelse' });
    const red = r39({ date_raw: '1747', source_id: 9, source_label: 'Eksempel Kirkebog', udgavens_ord: false });
    const inp = input([navn, grav, red]);
    const ny = byg(inp, [red]);
    expect(ny.map((l) => [l.faktatype, l.vaerdi, l.visesForLaesere, l.kunI])).toEqual([
      ['navn', 'Eksempel', true, null], ['død', '1747', true, null], ['begravelse', '1741', true, null],
    ]);
    expect(ny[1]).toMatchObject({ redaktionens: { vaerdi: '1747', assertionId: paastand(red) }, bogensOrd: [], maal: [{ rolle: 'linje', udgave: D39, personId: '20', egen: true }] });
    const laeser = byggUdgaveFakta(inp, '1');
    expect(laeser.linjer.map((l) => [l.faktatype, l.vaerdi, l.erRedaktionens != null]))
      .toEqual([['navn', 'Eksempel', false], ['død', '1747', true], ['begravelse', '1741', false]]);
    expect(laeser.kunI).toEqual([]);
    // i den ældre udgaves egen visning er det den samme linje
    expect(byg(inp, [red], '3').filter((l) => l.faktatype === 'død')).toMatchObject([{ vaerdi: '1747', visesForLaesere: true }]);
    expect(byggUdgaveFakta(inp, '3').linjer.map((l) => l.vaerdi)).toEqual(['1747']);
    // uden for `egne` er den ikke redaktørens og får ingen linje
    expect(byg(inp).some((l) => l.faktatype === 'død')).toBe(false);
  });

  describe('visesForLaesere: det samme, som siden viser', () => {
    const navn = r18(tekst('Eksempel', { faktatype: 'navn' }));
    const udenKilde = { source_id: null, source_label: null };
    // redaktionens egne på 1939-rækken, set i 2018-20
    const linjen = (red: PublicPersonFactRow, o: Partial<UdgaveFaktaInput>) => {
      const inp = input([navn, red], o);
      const l = byg(inp, [red]).find((x) => x.faktatype === red.faktatype && x.redaktionens)!;
      const v = byggUdgaveFakta(inp, '1');
      const paaSiden = JSON.stringify(v).includes(red.vaerdi_tekst ?? red.date_raw!);
      expect(l.visesForLaesere).toBe(paaSiden);
      expect(redaktionensPaaSiden(inp, '1').get(id(red)) ?? null).toBe(paaSiden ? red.vaerdi_tekst ?? red.date_raw : null);
      return l.visesForLaesere;
    };
    it('uden registreret kilde: ses, når det vides, at redaktionen har skrevet den', () => {
      const red = r39({ date_raw: '1747', ...udenKilde });
      expect(linjen(red, { egneUdenKilde: new Set([paastand(red)]) })).toBe(true);
      expect(linjen(red, {})).toBe(false);
      expect(linjen(red, { egneUdenKilde: new Set(), kildeopslagFejlet: true })).toBe(false);
    });
    it('en vurdering ses, også når opslaget fejlede', () =>
      expect(linjen(r39({ date_raw: '1747', udgavens_ord: false }), { kildeopslagFejlet: true })).toBe(true));
    it('et navn følger navnereglerne og ses ikke i den anden udgave', () => {
      const red = r39(tekst('Eksempeline', { faktatype: 'tilnavn', ...udenKilde }));
      expect(linjen(red, { egneUdenKilde: new Set([paastand(red)]) })).toBe(false);
    });
    it('redaktionensPaaSiden giver værdien, hvor den end står: under bogens ord, under »Kun i« og som bogens egen værdi', () => {
      const bog = r18({ chosen: false }), under = redaktoer(bog, { date_raw: '1747' });
      const kun = r39({ faktatype: 'begravelse', chosen: false }), underKunI = redaktoer(kun, { date_raw: '1748' });
      const daab = r18({ faktatype: 'dåb', chosen: false }), somBogen = redaktoer(daab, {});
      const inp = input([bog, under, kun, underKunI, daab, somBogen]);
      expect([...redaktionensPaaSiden(inp, '1')].sort()).toEqual([[id(bog), '1747'], [id(kun), '1748'], [id(daab), '1741']].sort());
      const v = byggUdgaveFakta(inp, '1');
      expect(v.linjer.map((l) => [l.faktatype, l.vaerdi, l.redaktionens?.[0].vaerdi])).toEqual([['dåb', '1741', undefined], ['død', '1741', '1747']]);
      expect(v.kunI[0].redaktionens?.[0].vaerdi).toBe('1748');
    });
  });

  it('egen_pr_faktum', () => {
    const a = r18(), b = r18({ chosen: false }), red = redaktoer(b, { date_raw: '1747' });
    const [l, ...resten] = byg(input([a, b, red]), [red]);
    expect(resten).toEqual([]);
    expect(l.maal.map((m) => [m.factId, m.egen])).toEqual([[id(a), false], [id(b), true]]);
    expect(l.redaktionens?.factId).toBe(id(b));
  });

  it('samme_vaerdi_to_fakta', () => {
    const a = r18(), b = r18();
    const ls = byg(input([a, b]));
    expect(ls).toHaveLength(1);
    expect(rolleOgFakta(ls[0])).toEqual([['linje', '1', id(a)], ['linje', '1', id(b)]]);
  });

  it('markeret_post', () => {
    const a = r18({ date_raw: '1741' }), m = r18({ person_id: 11, date_raw: '1742' });
    const inp = input([a, m], { postMarkeringer: [{ fra: '11', til: '10', rolle: 'henviser_til' }] });
    expect(byggUdgaveFakta(inp, '1').linjer[0].ogsaaSom).toHaveLength(1); // læseren ser den som dæmpet note
    const ls = byg(inp);
    expect(ls.map((l) => l.vaerdi)).toEqual(['1741']);
    expect(rolleOgFakta(ls[0])).toEqual([['linje', '1', id(a)]]);
  });

  it('markeret post uden vært er sin egen linje, som hos læseren', () => {
    const a = r18(tekst('Eksempel', { faktatype: 'navn' })), m = r18({ person_id: 11 });
    const ls = byg(input([a, m], { postMarkeringer: [{ fra: '11', til: '10', rolle: 'henviser_til' }] }));
    expect(ls.map((l) => rolleOgFakta(l))).toEqual([[['linje', '1', id(a)]], [['linje', '1', id(m)]]]);
    expect(ls.map((l) => l.daempet)).toEqual([false, true]);
  });

  it('markeret post med samme værdi som hovedlinjen: kilden er lagt til linjen, men posten er intet mål', () => {
    const a = r18(), andet = row({ ...a, assertion_id: next++, chosen: false, date_raw: '1748' }); // andet udsagn → foldes ikke væk
    const m = r18({ person_id: 11, side: '12' });
    const inp = input([a, andet, m], { postMarkeringer: [{ fra: '11', til: '10', rolle: 'henviser_til' }] });
    const [laeser, ...flere] = byggUdgaveFakta(inp, '1').linjer;
    expect(flere).toEqual([]);
    expect(laeser.kilder).toHaveLength(2);
    const [l] = byg(inp);
    expect(l.daempet).toBe(false);
    expect(rolleOgFakta(l)).toEqual([['linje', '1', id(a)]]);
  });

  it('omstridt', () => {
    const a = r18({ conclusion_status: 'omstridt', chosen: false }), b = row({ ...a, assertion_id: next++, date_raw: '1747' });
    const [l] = byg(input([a, b]));
    expect(l).toMatchObject({ spaerret: 'omstridt', vaerdi: '', bogensOrd: [{ udgave: D18, vaerdi: '1741' }, { udgave: D18, vaerdi: '1747' }] });
    expect(l.maal).toMatchObject([{ factId: id(a), vistAssertionId: null, valgtAssertionId: null }]);
    expect(byg(input([r18({ conclusion_status: 'omstridt' })]))[0]).toMatchObject({ spaerret: 'omstridt', vaerdi: '1741' });
  });

  it('omstridt i den ældre bog alene: hver værdi er sin egen spærrede linje', () => {
    const a = r39({ conclusion_status: 'omstridt', chosen: false }), b = row({ ...a, assertion_id: next++, date_raw: '1747' });
    const ls = byg(input([a, b]));
    expect(ls.map((l) => [l.vaerdi, l.spaerret, l.maal[0].vistAssertionId])).toEqual([['1741', 'omstridt', paastand(a)], ['1747', 'omstridt', paastand(b)]]);
    expect(new Set(ls.map((l) => l.noegle)).size).toBe(2);
  });

  it('uden_valg', () => {
    expect(byg(input([r18({ chosen: false })]))[0]).toMatchObject({ spaerret: 'uden-valg', vaerdi: '' });
  });

  const KIRKE = { stedId: 1, navn: 'Testrup Kirke', detalje: null };
  const SLOT = { stedId: 2, navn: 'Prøveholm Slot', detalje: 'salen' };
  const steder = (...s: [PublicPersonFactRow, StedForFakta[string]][]) =>
    ({ stedForFakta: Object.fromEntries(s.map(([r, x]) => [id(r), x])) });

  it('sted_fra_andet_faktum', () => {
    const a = r18(), b = r39();
    const inp = input([a, b], steder([b, KIRKE]));
    expect(byggUdgaveFakta(inp, '1').linjer[0].sted).toBe('Testrup Kirke');
    const [l] = byg(inp);
    expect(l.stedMaal).toEqual([{ udgave: D39, personId: '20', factId: id(b), stedId: 1, stedNavn: 'Testrup Kirke', harDetalje: false }]);
    expect(l.stedMaal[0].factId).not.toBe(l.maal[0].factId);
  });

  it('stedet fra et faktum uden værdi er et stedmål, men ikke et mål', () => {
    const a = r18(), k = r18({ date_raw: null });
    const inp = input([a, k], steder([k, KIRKE]));
    expect(byggUdgaveFakta(inp, '1').linjer.map((l) => l.sted)).toEqual(['Testrup Kirke']);
    const [l] = byg(inp);
    expect(l.maal.map((m) => m.factId)).toEqual([id(a)]);
    expect(l.stedMaal.map((s) => s.factId)).toEqual([id(k)]);
  });

  it('samme dato, modsigende sted: ikke enig, og begge steder er stedmål med linjens først', () => {
    const a = r18(), b = r39();
    const inp = input([a, b], steder([a, SLOT], [b, KIRKE]));
    expect(byggUdgaveFakta(inp, '1').linjer[0].noter.map((n) => n.art)).toEqual(['sted']);
    const [l] = byg(inp);
    expect(l.enige).toEqual([]);
    expect(l.stedMaal.map((s) => [s.stedNavn, s.harDetalje])).toEqual([['Prøveholm Slot', true], ['Testrup Kirke', false]]);
  });

  it('fem_raekker', () => {
    const rs = [r18(), r18({ person_id: 11 }), r18({ person_id: 12 }), r39(), r39({ person_id: 21 })];
    const [l, ...resten] = byg(input([...rs, ...rs])); // samme rækker fra flere medlems-id'er
    expect(resten).toEqual([]);
    expect(l.maal.map((m) => m.factId)).toEqual(rs.map(id));
    expect(l.enige).toEqual([D39]);
  });

  it('delt navn: værdien er den, læseren ser, og bogens afvigende tekst står i bogensOrd', () => {
    const bog = r18(tekst('Anna komtesse Eksempel', { faktatype: 'navn', chosen: false }));
    const rettet = redaktoer(bog, { vaerdi_tekst: 'Anna Eksempel', source_id: null, source_label: null });
    const foedt = r18(tekst('Eksempel', { faktatype: 'fødenavn' }));
    const [l] = byg(input([bog, rettet, foedt]));
    expect(l).toMatchObject({ faktatype: 'navn', vaerdi: 'Anna', bogensOrd: [{ udgave: D18, vaerdi: 'Anna komtesse Eksempel' }] });
  });

  it('laeserens_output_kun_factIds', () => {
    const bog = r18({ chosen: false }), red = redaktoer(bog, { date_raw: '1747' });
    const a = r39(), t = r39(tekst('greve', { faktatype: 'titel' })), o = r39({ faktatype: 'fødsel', chosen: false });
    const inp = input([bog, red, a, t, o], steder([a, KIRKE], [bog, SLOT]));
    for (const valgt of ['1', '3', null]) {
      const v = byggUdgaveFakta(inp, valgt);
      // linjens id'er er de samme, som redaktionen retter på linjen (`rolle: 'linje'`)
      const redaktionens = new Map(byg(inp, [red], valgt).map((l) => [l.noegle, l.maal.filter((m) => m.rolle === 'linje').map((m) => m.factId)]));
      expect(v.linjer.length).toBeGreaterThan(0);
      for (const l of v.linjer) expect(l.factIds).toEqual(redaktionens.get(l.noegle));
      for (const k of v.kunI) expect(k.factIds?.every((x) => typeof x === 'string')).toBe(true);
      // `andre` (»andre udsagn«) har altid båret påstandens id hos læseren; intet andet objekt må få et
      expect(v.linjer.flatMap((l) => l.andre.flatMap(Object.keys)).every((k) => ['assertionId', 'value', 'source'].includes(k))).toBe(true);
      const noegler = new Set<string>();
      JSON.stringify({ ...v, linjer: v.linjer.map(({ andre: _a, ...l }) => l) }, (k, x) => { noegler.add(k); return x; });
      expect(noegler).toContain('factIds');
      for (const k of ['maal', 'stedMaal', 'assertionId', 'factId', 'vistAssertionId', 'valgtAssertionId', 'fakta', 'medlemmer', 'poster', 'bogensUdsagn']) {
        expect(noegler, k).not.toContain(k);
      }
    }
  });
});

describe('facit_fra_databasen', () => {
  const sag = (navn: string) => sager.find((s) => s.sag === navn)!;
  const tilInput = (rows: PublicPersonFactRow[]) => input(rows, {
    udgaver: [{ sourceId: '-56101', label: 'DAA 2018-20', aar: 2018 }], udgaveForPersonRaekke: {},
  });
  const egne = new Set(['900001']);
  const valgt = (inp: UdgaveFaktaInput) => Object.values(udgaveForRaekker(inp))[0];

  it('bedre_begravelse: læseren ser bogens ord med den nye oplysning under, redaktionen ser den nye værdi', () => {
    const s = sag('bedre_begravelse');
    const foer = tilInput(s.foer.facts), efter = tilInput(s.efter.facts);
    const laeser = (i: UdgaveFaktaInput) => byggUdgaveFakta(i, valgt(i)).linjer.filter((l) => l.faktatype === 'begravelse');
    expect(laeser(efter)).toHaveLength(1);
    const [{ redaktionens, ...bogens }] = laeser(efter);
    expect([bogens]).toEqual(laeser(foer));
    expect(redaktionens?.map((x) => x.vaerdi)).toEqual(['9. maj 1870']);
    const l = byggRedaktionsLinjer(efter, valgt(efter), egne).find((x) => x.faktatype === 'begravelse')!;
    expect(l.vaerdi).toBe('9. maj 1870');
    expect(l.bogensOrd.map((b) => b.vaerdi)).toEqual(['7. maj 1870']);
    expect(l.maal[0]).toMatchObject({ vistAssertionId: '-56405', valgtAssertionId: '900001', egen: true });
  });

  it('tilfoej_efter_tilbagetrukket: kun den nye død står der', () => {
    const efter = tilInput(sag('tilfoej_efter_tilbagetrukket').efter.facts);
    const ls = byggRedaktionsLinjer(efter, valgt(efter), egne).filter((l) => l.faktatype === 'død');
    expect(ls.map((l) => l.vaerdi)).toEqual(['6. maj 1870']);
    expect(ls[0].redaktionens?.assertionId).toBe('900001');
  });
});
