// Kør fra repo-roden: npx vitest run --root tools/maal-redaktionens-oplysninger. Alle personer, kilder og værdier er opdigtede.
import { describe, expect, it } from 'vitest';
import { byggUdgaveFakta, type PublicPersonFactRow, type UdgaveFaktaInput, type UdgaveFaktaVisning } from '../../packages/core/src/index';
import type { Hoved, Post } from '../maal-ensartede-datoer/maal';
import { antalTekst, fejl, html, maalPerson, sammenlign, somFoer, type Raekke, type Resultat, type Slags } from './maal';

type Linje = UdgaveFaktaVisning['linjer'][number];
const U20 = { sourceId: '2', label: 'DAA Eksempel 1920', aar: 1920 };
const U50 = { sourceId: '5', label: 'DAA Eksempel 1950', aar: 1950 };
const KB = { tekst: 'Kilde: kirkebogen for Eksempelby', vurdering: false };
const linje = (id: string, vaerdi: string, mere: Partial<Linje> = {}): Linje =>
  ({ noegle: `død:${id}`, faktatype: 'død', vaerdi, kilder: [], omstridt: false, andre: [], noter: [], ...mere });
const v = (linjer: Linje[], kunI: UdgaveFaktaVisning['kunI'] = []): UdgaveFaktaVisning => ({ linjer, kunI });
const slags = (a: UdgaveFaktaVisning, b: UdgaveFaktaVisning) => sammenlign(a, b).map((f) => f.slags);

describe('sammenlign', () => {
  it.each<[Slags, UdgaveFaktaVisning, UdgaveFaktaVisning]>([
    ['nyt_maerke', v([linje('1', '1741')]), v([linje('1', '1741', { erRedaktionens: [KB] })])],
    ['ny_linje', v([]), v([linje('1', '1741', { erRedaktionens: [KB] })])],
    ['under_linje', v([linje('1', '1741')]), v([linje('1', '1741', { redaktionens: [{ vaerdi: '1747', kilder: [KB] }] })])],
    ['under_linje', v([], [{ udgave: U20, faktatype: 'død', vaerdier: ['1741'] }]),
      v([], [{ udgave: U20, faktatype: 'død', vaerdier: ['1741'], redaktionens: [{ vaerdi: '1747', kilder: [KB] }] }])],
    ['byttet', v([linje('1', '1747')]), v([linje('1', '1741')])],
    ['byttet', v([linje('1', '1747')]), v([linje('1', '1747 i Eksempelby', { erRedaktionens: [KB] })])],
    ['byttet', v([linje('1', '1747')]), v([linje('1', '1741', { redaktionens: [{ vaerdi: '1747', kilder: [KB] }] })])],
    ['forsvundet', v([linje('1', '1741')]), v([])],
    ['forsvundet', v([linje('1', '1741'), linje('2', '1742')]), v([linje('1+2', '1741')])],
    ['forsvundet', v([], [{ udgave: U20, faktatype: 'død', vaerdier: ['1741', '1742'] }]), v([], [{ udgave: U20, faktatype: 'død', vaerdier: ['1741'] }])],
    ['navn_aendret', v([linje('1', 'Eksempel Holger', { faktatype: 'navn' })]), v([linje('1', 'Eksempel H.', { faktatype: 'navn' })])],
    ['navn_aendret', v([linje('1', 'Eksempelsen', { faktatype: 'fødenavn' })]), v([])],
    ['navn_aendret', v([linje('1', 'den Lange', { faktatype: 'tilnavn' })]), v([linje('1', 'den Lange', { faktatype: 'tilnavn', erRedaktionens: [KB] })])],
    ['navn_aendret', v([], [{ udgave: U20, faktatype: 'navn', vaerdier: ['Eksempel'] }]), v([])],
    ['andet', v([linje('1', '1741', { noter: [{ art: 'skriver', udgave: U20, vaerdier: ['1742'] }] })]), v([linje('1', '1741')])],
    ['andet', v([linje('1', '1741', { sted: 'Eksempelby' })]), v([linje('1', '1741')])],
  ])('%s', (art, a, b) => expect(slags(a, b)).toEqual([art]));

  // står værdien stadig et sted på siden for samme type, skal den ses igennem, men intet er forsvundet
  it.each<[Slags, UdgaveFaktaVisning, UdgaveFaktaVisning]>([
    ['byttet', v([], [{ udgave: U20, faktatype: 'død', vaerdier: ['1747'] }]),
      v([], [{ udgave: U20, faktatype: 'død', vaerdier: ['1741'], redaktionens: [{ vaerdi: '1747', kilder: [KB] }] }])],
    ['byttet', v([], [{ udgave: U20, faktatype: 'død', vaerdier: ['1747'] }]), v([linje('1', '1741', { andre: [{ assertionId: '-1', value: '1747', source: { kind: 'ingen', label: 'x', recordRef: null } }] })])],
    ['byttet', v([linje('1', '1747'), linje('2', '1741')]), v([linje('2', '1741', { redaktionens: [{ vaerdi: '1747', kilder: [KB] }] })])],
    ['byttet', v([linje('1', '1747')]), v([], [{ udgave: U20, faktatype: 'død', vaerdier: ['1741'], redaktionens: [{ vaerdi: '1747', kilder: [KB] }] }])],
    ['forsvundet', v([], [{ udgave: U20, faktatype: 'død', vaerdier: ['1747'] }]),
      v([], [{ udgave: U20, faktatype: 'død', vaerdier: ['1741'], redaktionens: [{ vaerdi: '1748', kilder: [KB] }] }])],
    ['forsvundet', v([linje('1', '1747')]), v([linje('2', '1747', { faktatype: 'dåb' })])],
  ])('flyttet eller væk: %s', (art, a, b) =>
    expect(slags(a, b).filter((s) => s === 'byttet' || s === 'forsvundet')).toEqual([art]));

  it('ens sider giver ingenting, og en delt linje er ikke forsvundet', () => {
    const a = v([linje('1+2', '1741')], [{ udgave: U20, faktatype: 'dåb', vaerdier: ['1700'] }]);
    expect(sammenlign(a, a)).toEqual([]);
    expect(slags(a, v([linje('1', '1741'), linje('2', '1742')], a.kunI))).toEqual(['ny_linje']);
  });

  it('kildeteksten nævner udgaven: oplysningen flytter fra »Kun i …« til under bogens ord og er ikke forsvundet', () => {
    const rows = [raekke({ faktatype: 'titel', date_raw: null, vaerdi_tekst: 'eksempelgreve', chosen: false }),
      raekke({ ...EGEN, assertion_id: 900001, faktatype: 'titel', date_raw: null, vaerdi_tekst: 'eksempellensgreve' }),
      raekke({ person_id: -2, fact_id: -20, assertion_id: -20, faktatype: 'titel', date_raw: null, vaerdi_tekst: 'eksempelkammerherre', source_id: 2, source_label: U20.label })];
    // siden før grenen: oplysningen talte som udgavens egne ord
    const foer = v([], [{ udgave: U50, faktatype: 'titel', vaerdier: ['eksempellensgreve'] }]);
    const ny = byggUdgaveFakta({ rows, udgaver: [U20, U50], udgaveForPersonRaekke: hoved.udgaveForPersonRaekke, fritekstKilde: { 900001: [`${U50.label} s. 5`] }, egneUdenKilde: new Set(['900001']) }, '2');
    const f = sammenlign(foer, { linjer: [], kunI: ny.kunI });
    expect(f.map((x) => x.slags)).toEqual(['byttet']);
    expect(f[0].kilde).toBe(''); // noten vises ikke for læserne og står derfor ikke i listen
  });

  it('nye kilder ved andre udsagn står i kilden', () => {
    const med = (label: string) => v([linje('1', '1741', { andre: [{ assertionId: '-1', value: '1747', source: { kind: 'ingen', label, recordRef: null } }] })]);
    expect(sammenlign(med('Kilde ikke registreret'), med(KB.tekst))).toMatchObject([{ slags: 'andet', kilde: KB.tekst }]);
  });

  it('viser linjen før og efter med kilden', () => {
    expect(sammenlign(v([linje('1', '1741')]), v([linje('1', '1741', { redaktionens: [{ vaerdi: '1747', kilder: [KB] }] })]))).toEqual([{
      slags: 'under_linje', faktatype: 'død', foer: ['Død: 1741'],
      efter: ['Død: 1741', 'Redaktionens oplysning: 1747. Kilde: kirkebogen for Eksempelby'], kilde: 'Kilde: kirkebogen for Eksempelby',
    }]);
  });

  it('uden registreret kilde: mærket og oplysningen står alene, uden kilde', () => {
    expect(sammenlign(v([linje('1', '1741')]), v([linje('1', '1741', { erRedaktionens: [], redaktionens: [{ vaerdi: '1747', kilder: [] }] })])))
      .toEqual(['nyt_maerke', 'under_linje'].map((slags) => ({ slags, faktatype: 'død', foer: ['Død: 1741'],
        efter: ['Død: 1741', 'Redaktionens oplysning', 'Redaktionens oplysning: 1747'], kilde: '' })));
  });
});

const raekke = (o: Partial<PublicPersonFactRow>): PublicPersonFactRow => ({
  person_id: -1, fact_id: -10, faktatype: 'død', conclusion_status: 'afklaret', assertion_id: -10, chosen: true, vaerdi_tekst: null, date_raw: '1741',
  date_min: null, date_max: null, date_qualifier: null, date_certainty: null, source_id: 5, source_label: U50.label, side: null, record_ref: null,
  record_label: null, citation_label: null, ...o });
const EGEN = { source_id: null, source_label: null };
const hoved: Hoved = { slags: 'hoved', antalPersoner: 1, udgaver: [U20, U50], udgaveForPersonRaekke: { '-1': '5', '-2': '2' }, slaegtsnavn: null,
  postMarkeringer: [], koordinatForPersonRaekke: {} };
const post = (rows: PublicPersonFactRow[], egne: number[], fritekstKilde: Record<string, string[]>): Post => ({
  id: '-1', navn: 'Eksempel Holger', members: ['-1', '-2'], sammenlagt: true, koen: 'mand', foedtISlaegten: false, born: null, died: null, years: '',
  foedtTekst: null, doedTekst: null, floruit: null, input: { rows, fritekstKilde, stedForFakta: {}, egneUdenKilde: new Set(egne.map(String)) } });
const uden = (i: UdgaveFaktaInput, valgt: string | null) => byggUdgaveFakta(i, valgt); // uden egneUdenKilde sætter kernen intet mærke

describe('maalPerson', () => {
  it('samme oplysning tælles én gang, også når begge udgaver viser den', () => {
    const p = post([
      raekke({ chosen: false }), raekke({ ...EGEN, assertion_id: 900001, date_raw: '1747' }),
      raekke({ person_id: -2, fact_id: -20, assertion_id: -20, date_raw: '1741', source_id: 2, source_label: U20.label }),
    ], [900001], { 900001: ['kirkebogen for Eksempelby'] });
    const r = maalPerson(p, hoved, uden);
    expect([...r.maerkede]).toEqual([['-10', 'død']]);
    expect(r.raekker.map((x) => [x.slags, x.udgaver])).toEqual([['under_linje', [U20.label, U50.label]]]);
  });

  it('før-siden får kun kildetekst til valgte påstande', () => {
    const rows = [raekke({ ...EGEN }), raekke({ ...EGEN, assertion_id: 900002, chosen: false })];
    const f = somFoer({ rows, udgaver: [], udgaveForPersonRaekke: {}, fritekstKilde: { '-10': ['a'], 900002: ['b'] }, egneUdenKilde: new Set(['900002']), kildeopslagFejlet: true });
    expect(f.fritekstKilde).toEqual({ '-10': ['a'] });
    expect(f).not.toHaveProperty('egneUdenKilde');
    expect(f).not.toHaveProperty('kildeopslagFejlet');
  });
});

describe('skærm, exit og liste', () => {
  const rk = (o: Partial<Raekke> = {}): Raekke => ({ slags: 'nyt_maerke', faktatype: 'titel', foer: ['Titel: eksempelråd'], efter: ['Titel: eksempelråd', 'mærke'],
    kilde: 'Kilde: <b>brev</b> & "note"', person: '-77', navn: 'Eksempel <i>Holger</i>', udgaver: [U50.label], ...o });
  const res = (raekker: Raekke[], o: Partial<Resultat> = {}): Resultat => ({ personer: 3, raekker, maerkede: raekker.map((r) => r.faktatype), ufuldstaendige: 0, ...o });

  it('skærmen viser kun antal, og en ukendt type nævnes ikke', () => {
    const t = antalTekst(res([rk(), rk(), rk({ slags: 'byttet', faktatype: 'Holger Hemmelig' })]));
    expect(t).toContain('Samme linje, nu med mærket: 2\n  titel: 2');
    expect(t).toContain('Linjen viser noget andet end før: 1\n  anden type: 1');
    expect(t).not.toMatch(/Hemmelig|Holger|-77|brev|eksempelråd|1950/);
    for (const l of t.trimEnd().split('\n')) expect(l).toMatch(/: \d+$|:$/);
  });

  it('fejl: ændret navn, forsvundet linje, ufuldstændigt opslag og intet målt', () => {
    expect(fejl(res([rk()]))).toEqual([]);
    expect(fejl(res([rk({ slags: 'navn_aendret' })]))).toHaveLength(1);
    expect(fejl(res([rk({ slags: 'forsvundet' })]))).toHaveLength(1);
    expect(fejl(res([rk()], { ufuldstaendige: 1 }))).toHaveLength(1);
    expect(fejl(res([]))).toHaveLength(1);
  });

  it('listen siger, når der ingen registreret kilde er', () => {
    expect(html(res([rk({ kilde: '' })]))).toContain('<td><i>ingen registreret</i></td>');
    expect(html(res(Array.from({ length: 6 }, () => rk({ kilde: '' }))))).toContain('Titel, 6 rækker uden registreret kilde</b></summary>');
  });

  it('listen: byttet før mærkerne, ens kilder samlet, al tekst escapet, link til personen', () => {
    const h = html(res([...Array.from({ length: 6 }, () => rk()), rk({ kilde: 'Kilde: andet' }), rk({ slags: 'byttet' })]));
    expect(h.indexOf('Linjen viser noget andet')).toBeLessThan(h.indexOf('Samme linje, nu med mærket'));
    expect(h.match(/<details>/g)).toHaveLength(1);
    expect(h).toContain('Titel, 6 rækker med samme kilde:');
    expect(h).toContain('Kilde: &lt;b&gt;brev&lt;/b&gt; &amp; &quot;note&quot;');
    expect(h).toContain('Eksempel &lt;i&gt;Holger&lt;/i&gt;');
    expect(h).not.toMatch(/<b>brev|<i>Holger/);
    expect(h).toContain('href="https://danmarks-adels-aarbog.vercel.app/person/-77"');
  });
});
