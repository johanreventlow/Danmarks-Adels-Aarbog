import { describe, expect, it } from 'vitest';
import { byggRedaktionsLinjer, byggUdgaveFakta } from '../editionFacts';
import type { RedaktionsLinje, Rettemaal, Udgave, UdgaveFaktaInput, UdgaveFaktaVisning } from '../editionFacts';
import { leveaarForGruppe, leveaarVirkning } from '../leveaar';
import type { LivsRaekke } from '../leveaar';
import type { PublicPersonFactRow } from '../personFacts';
import { erLaesefejl, LAESER_TEKST, laeserVirkning, maalForBedreOplysning } from '../redaktionSvar';
import type { LaeserVirkning } from '../redaktionSvar';
import maalt from './fixtures/laeservirkning.json';

const NY: Udgave = { sourceId: '-56101', label: 'DAA 2018-20', aar: 2018 };
const GL: Udgave = { sourceId: '-56102', label: 'DAA 1939', aar: 1939 };

const maal = (personId: string, factId: string, o: Partial<Rettemaal> = {}): Rettemaal => ({
  rolle: 'linje', udgave: NY, personId, factId, vistAssertionId: `vist-${factId}`, valgtAssertionId: `valgt-${factId}`,
  egen: false, valgtVaerdi: '1747', spaerret: null, ...o,
});
const linje = (faktatype: string, m: Rettemaal[], o: Partial<RedaktionsLinje> = {}): RedaktionsLinje => ({
  noegle: faktatype, faktatype, vaerdi: '1747', redaktionens: null, bogensOrd: [], enige: [], kunI: null,
  spaerret: null, visesForLaesere: true, daempet: false, maal: m, stedMaal: [], ...o,
});
const ret = (personId: string, factId: string, udgave: Udgave | null = NY) =>
  ({ slags: 'ret', personId, factId, assertionId: `valgt-${factId}`, udgave });

describe('maalForBedreOplysning', () => {
  it.each(['omstridt', 'uden-valg'] as const)('spærret linje (%s) er lukket, også med et valgt faktum', (grund) => {
    const l = linje('død', [maal('1', 'a')], { spaerret: grund });
    expect(maalForBedreOplysning(l, '1')).toEqual({ slags: 'lukket', grund });
    expect(maalForBedreOplysning(l, '1', 'a')).toEqual({ slags: 'lukket', grund });
  });
  it('den nyestes faktum er målet, og svaret bærer den VALGTE påstand', () =>
    expect(maalForBedreOplysning(linje('død', [maal('1', 'a'), maal('2', 'b', { udgave: GL })]), '1'))
      .toEqual(ret('1', 'a')));
  it('et valgt faktum er målet, også på en ældre række', () =>
    expect(maalForBedreOplysning(linje('død', [maal('1', 'a'), maal('2', 'b', { udgave: GL })]), '1', 'b'))
      .toEqual(ret('2', 'b', GL)));
  it.each(['fødsel', 'død'])('%s uden mål på den nyeste oprettes dér', (faktatype) =>
    expect(maalForBedreOplysning(linje(faktatype, [maal('2', 'b'), maal('3', 'c')]), '1'))
      .toEqual({ slags: 'opret', personId: '1', faktatype }));
  it('andre typer uden mål på den nyeste rammer den ældre række', () =>
    expect(maalForBedreOplysning(linje('begravelse', [maal('2', 'b', { udgave: GL })]), '1')).toEqual(ret('2', 'b', GL)));
  it('to fakta på samme række: redaktøren vælger', () => {
    const m = [maal('1', 'a'), maal('1', 'b')];
    const l = linje('hverv', m);
    expect(maalForBedreOplysning(l, '1')).toEqual({ slags: 'vaelg', maal: m });
    expect(maalForBedreOplysning(l, '1', 'b')).toEqual(ret('1', 'b'));
  });
  it('en linje, der kun står i to ældre rækker: redaktøren vælger', () => {
    const m = [maal('2', 'b', { udgave: GL }), maal('3', 'c', { udgave: null })];
    expect(maalForBedreOplysning(linje('begravelse', m), '1')).toEqual({ slags: 'vaelg', maal: m });
  });
  it('redaktørens oplysning på det ene af to: først vælges, derefter afgøres det', () => {
    const m = [maal('1', 'a', { egen: true }), maal('1', 'b')];
    const l = linje('hverv', m);
    expect(maalForBedreOplysning(l, '1')).toEqual({ slags: 'vaelg', maal: m });
    expect(maalForBedreOplysning(l, '1', 'a')).toEqual({ slags: 'lukket', grund: 'egen' });
    expect(maalForBedreOplysning(l, '1', 'b')).toEqual(ret('1', 'b'));
  });
  it('et omstridt faktum i en anden udgave lukker, selv om linjen er åben', () => {
    const l = linje('død', [maal('2', 'b', { udgave: GL, spaerret: 'omstridt', egen: true })]);
    expect(maalForBedreOplysning(linje('begravelse', l.maal), '1')).toEqual({ slags: 'lukket', grund: 'omstridt' });
    expect(maalForBedreOplysning(l, '1', 'b')).toEqual({ slags: 'lukket', grund: 'omstridt' });
  });
  it('et mål uden valg giver aldrig ret', () => {
    const tom = maal('1', 'a', { valgtAssertionId: null, valgtVaerdi: null });
    expect(maalForBedreOplysning(linje('død', [tom]), '1')).toEqual({ slags: 'lukket', grund: 'uden-valg' });
    expect(maalForBedreOplysning(linje('død', [{ ...tom, spaerret: 'uden-valg' }]), '1'))
      .toEqual({ slags: 'lukket', grund: 'uden-valg' });
  });
  it('et valgt faktum, der ikke står på linjen, er en programmeringsfejl', () =>
    expect(() => maalForBedreOplysning(linje('død', [maal('1', 'a')]), '1', 'x')).toThrow(/x.*står ikke på linjen/));
  it('virker på en linje fra byggRedaktionsLinjer', () => {
    const [sag] = sager;
    const l = byggRedaktionsLinjer(input(sag.foer), NY.sourceId, new Set()).find((x) => x.faktatype === 'død')!;
    expect(maalForBedreOplysning(l, sag.nyesteId))
      .toEqual({ slags: 'ret', personId: '-56001', factId: '-56303', assertionId: '-56403', udgave: NY });
  });
});

const R = (id: string, o: Partial<LivsRaekke> = {}): LivsRaekke => ({ id, foedt: null, doed: null, floruit: null, ...o });
const kunAeldreDoed = [R('1'), R('2', { doed: '1741' })];
type Svar = Parameters<typeof laeserVirkning>[0];
const aar = (a: string) => ({ min: `${a}-01-01`, max: `${a}-12-31` });
const svar = (o: Partial<Svar>): Svar => ({
  slags: 'ret', faktatype: 'død', personId: '1', nyesteId: '1', nyesteHarTitel: false, vaerdi: '', dato: null,
  raekker: kunAeldreDoed, ...o,
});
const virk = (o: Partial<Svar>) => laeserVirkning(svar(o)).virkning;

describe('laeserVirkning', () => {
  it('teksterne står ordret', () => expect(LAESER_TEKST).toEqual({
    navn: 'Læserne ser den i navnet øverst',
    titel: 'Læserne ser den ved navnet øverst, hvis det er personens vigtigste titel',
    leveaar: 'Læserne ser den i leveårene',
    'leveaar-maaske': 'Læserne kan se den i årene ved navnet',
    side: 'Læserne ser den på siden',
    'side-og-leveaar': 'Læserne ser den på siden og i leveårene',
    'ikke-endnu': 'Læserne ser den ikke endnu',
  }));
  const fuld = [R('1', { foedt: '2. marts 1702', doed: '1. maj 1747' })];
  it('ret på død, én række, kun dagen: læserne ser hele datoen', () =>
    expect(virk({ vaerdi: '3. maj 1747', raekker: fuld })).toBe('leveaar'));
  it('ret på død, to rækker, kun dagen: ikke endnu', () =>
    expect(virk({ vaerdi: '3. maj 1747', raekker: [...fuld, R('2')] })).toBe('ikke-endnu'));
  it('opret af død, der ændrer årene: på siden og i leveårene', () =>
    expect(virk({ slags: 'opret', vaerdi: '1747', raekker: [R('1')] })).toBe('side-og-leveaar'));
  it('opret af død, hvor den ældre allerede giver samme år: kun på siden', () =>
    expect(virk({ slags: 'opret', vaerdi: '3. maj 1741' })).toBe('side'));

  describe('andre datoer', () => {
    const floruit = [R('1', { floruit: '1747' })];
    const beg = (o: Partial<Svar>) => virk({ faktatype: 'begravelse', dato: aar('1748'), ...o });
    it('ret bag et floruit: måske', () => expect(beg({ raekker: floruit })).toBe('leveaar-maaske'));
    it('ret på en række med fødsel: ikke endnu', () => expect(beg({ raekker: fuld })).toBe('ikke-endnu'));
    it('ret på en ældre række, årene ikke tages fra: ikke endnu', () =>
      expect(beg({ personId: '2', raekker: [R('1', { foedt: '1702' }), R('2', { floruit: '1747' })] })).toBe('ikke-endnu'));
    it('ret, der giver en udateret række dens første år: leveårene', () =>
      expect(beg({ raekker: [R('1')] })).toBe('leveaar'));
    it('dateret opret: på siden og i leveårene', () =>
      expect(beg({ slags: 'opret', raekker: [R('1')] })).toBe('side-og-leveaar'));
    it('dateret opret, der ikke ændrer årene: på siden', () => expect(beg({ slags: 'opret', raekker: fuld })).toBe('side'));
    it('udateret opret: på siden', () => expect(beg({ slags: 'opret', dato: null, raekker: [R('1')] })).toBe('side'));
    it('opret på en ældre række vises ikke på siden', () => {
      expect(beg({ slags: 'opret', personId: '2', raekker: [R('1'), R('2')] })).toBe('leveaar');
      expect(beg({ slags: 'opret', personId: '2', raekker: [...fuld, R('2')] })).toBe('ikke-endnu');
    });
  });

  it('navn på den nyeste står øverst, på den ældre ikke endnu', () => {
    expect(virk({ faktatype: 'navn', vaerdi: 'Eksempel' })).toBe('navn');
    expect(virk({ faktatype: 'navn', vaerdi: 'Eksempel', personId: '2' })).toBe('ikke-endnu');
  });
  it('titel: den ældre rækkes kommer kun øverst, når den nyeste ingen har', () => {
    expect(virk({ faktatype: 'titel', nyesteHarTitel: true })).toBe('titel');
    expect(virk({ faktatype: 'titel', personId: '2', nyesteHarTitel: true })).toBe('ikke-endnu');
    expect(virk({ faktatype: 'titel', personId: '2', nyesteHarTitel: false })).toBe('titel');
  });
  it.each([
    ['fødsel', { faktatype: 'fødsel', vaerdi: '1702' }],
    ['dateret begravelse', { faktatype: 'begravelse', dato: aar('1747') }],
    ['dateret titel', { faktatype: 'titel', dato: aar('1747') }],
  ])('%s på den nyeste fjerner den ældres dødsår', (_navn, o) =>
    expect(laeserVirkning(svar({ slags: 'opret', ...o })).mistet).toEqual(['doed']));
  it('rækkernes orden er ligegyldig: den nyeste findes på nyesteId', () =>
    expect(laeserVirkning(svar({ slags: 'opret', faktatype: 'fødsel', vaerdi: '1702', raekker: [...kunAeldreDoed].reverse() })))
      .toEqual({ virkning: 'side-og-leveaar', mistet: ['doed'] }));
  it.each([{ personId: '9' }, { nyesteId: '9' }])('en ukendt række er en programmeringsfejl (%o)', (o) =>
    expect(() => laeserVirkning(svar(o))).toThrow(/9 er ikke blandt personens rækker/));
});

describe('erLaesefejl', () => {
  it('kun samme kilde og bogens egne ord', () => {
    expect(erLaesefejl({ sourceId: -56101, bogensOrd: true }, NY)).toBe(true);
    expect(erLaesefejl({ sourceId: -56101, bogensOrd: false }, NY)).toBe(false);
    expect(erLaesefejl({ sourceId: -56101, bogensOrd: null }, NY)).toBe(false);
    expect(erLaesefejl({ sourceId: -56102, bogensOrd: true }, NY)).toBe(false);
    expect(erLaesefejl({ sourceId: null, bogensOrd: true }, NY)).toBe(false);
    expect(erLaesefejl({ sourceId: -56101, bogensOrd: true }, null)).toBe(false);
  });
});

// Drift: svaret, givet ud fra tilstanden FØR, skal passe med det, læserne faktisk ser i de målte sager.
type Tilstand = {
  personer: { id: number; visning_navn: string | null; visning_titel: string | null; visning_foedt: string | null;
    visning_doed: string | null; visning_floruit: string | null }[];
  facts: PublicPersonFactRow[];
  steder: { fact_id: number; sted_id: number }[];
};
type Sag = { sag: string; nyesteId: string; foer: Tilstand; efter: Tilstand };
const sager: Sag[] = maalt;

// person → udgaven fra den eksterne nøgle, som i tests/sql/test-redaktion-laeservirkning.sql
const UDGAVE_FOR: Record<string, string> = {
  '-56001': '-56101', '-56011': '-56101', '-56012': '-56102', '-56021': '-56101', '-56031': '-56101', '-56032': '-56102',
};
const input = (t: Tilstand): UdgaveFaktaInput => ({
  rows: t.facts, udgaver: [NY, GL], fritekstKilde: {},
  udgaveForPersonRaekke: Object.fromEntries(t.personer.map((p) => [String(p.id), UDGAVE_FOR[String(p.id)]])),
  stedForFakta: Object.fromEntries(t.steder.map((s) =>
    [String(s.fact_id), { stedId: s.sted_id, navn: `Eksempelsted ${s.sted_id}`, detalje: null }])),
});
const side = (t: Tilstand) => byggUdgaveFakta(input(t), NY.sourceId);
const raekker = (s: Sag, t: Tilstand): LivsRaekke[] => [...t.personer]
  .sort((a, b) => Number(String(b.id) === s.nyesteId) - Number(String(a.id) === s.nyesteId))
  .map((p) => ({ id: String(p.id), foedt: p.visning_foedt, doed: p.visning_doed, floruit: p.visning_floruit }));
const nyeste = (s: Sag, t: Tilstand) => t.personer.find((p) => String(p.id) === s.nyesteId)!;

// Svarets påstand: den valgte af dem, redaktøren har skrevet (id'er fra 900001).
const svaret = (s: Sag) => {
  const nye = s.efter.facts.filter((f) => Number(f.assertion_id) >= 900001 && f.chosen);
  expect(nye).toHaveLength(1);
  const [f] = nye;
  const slags = s.foer.facts.some((g) => g.fact_id === f.fact_id) ? 'ret' as const : 'opret' as const;
  return { f, slags };
};
const virkningAf = (s: Sag) => {
  const { f, slags } = svaret(s);
  return laeserVirkning({
    slags, faktatype: f.faktatype, personId: String(f.person_id), nyesteId: s.nyesteId,
    nyesteHarTitel: Boolean(nyeste(s, s.foer).visning_titel), vaerdi: f.date_raw ?? f.vaerdi_tekst ?? '',
    dato: { min: f.date_min ?? null, max: f.date_max ?? null }, raekker: raekker(s, s.foer),
  });
};

// Rettelse af læsefejl og stedflytning er andre svar, som laeserVirkning ikke handler om.
const UDEN_FOR = ['laest_forkert_doed', 'laest_forkert_begge', 'flyt_sted_begge'];
const FORVENTET: Record<string, LaeserVirkning> = {
  bedre_doed_begge: 'ikke-endnu',
  bedre_doed: 'leveaar',
  bedre_begravelse: 'ikke-endnu',
  bedre_titel: 'titel',
  bedre_to_gange: 'leveaar',
  bedre_begravelse_floruit: 'leveaar-maaske',
  tilfoej_foedsel_fjerner_floruit: 'side-og-leveaar',
  tilfoej_doed_kun_i_aeldre: 'side',
  tilfoej_foedsel_aeldre_har_doed: 'side-og-leveaar',
  tilfoej_begravelse_aeldre_har_doed: 'side-og-leveaar',
  tilfoej_efter_tilbagetrukket: 'side-og-leveaar',
};

// bedre_to_gange (dagens adfærd, som PR 2 ændrer): efter andet kald står redaktørens FØRSTE svar som »andet udsagn«.
// Det nye svar står der ikke. maalForBedreOplysning lukker den vej (»egen«).
const udenTidligereSvar = (v: UdgaveFaktaVisning): UdgaveFaktaVisning =>
  ({ ...v, linjer: v.linjer.map((l) => ({ ...l, andre: l.andre.filter((a) => a.assertionId !== '900001') })) });

describe('laeserVirkning mod de målte sager', () => {
  it('hver sag er enten afprøvet eller udtrykkeligt uden for', () =>
    expect(sager.map((s) => s.sag).sort()).toEqual([...Object.keys(FORVENTET), ...UDEN_FOR].sort()));

  it.each(sager.filter((s) => s.sag in FORVENTET).map((s) => [s.sag, s] as const))('%s', (navn, s) => {
    const { virkning } = virkningAf(s);
    expect(virkning).toBe(FORVENTET[navn]);

    const sideFoer = side(s.foer);
    let sideEfter = side(s.efter);
    if (navn === 'bedre_to_gange') {
      expect(sideEfter).not.toEqual(sideFoer);
      sideEfter = udenTidligereSvar(sideEfter);
    }
    const aarAendret = leveaarForGruppe(raekker(s, s.foer)).aar !== leveaarForGruppe(raekker(s, s.efter)).aar;
    const paaSiden = JSON.stringify(sideFoer) !== JSON.stringify(sideEfter);

    expect(paaSiden).toBe(virkning === 'side' || virkning === 'side-og-leveaar');
    expect(aarAendret).toBe(virkning === 'leveaar' || virkning === 'side-og-leveaar' || virkning === 'leveaar-maaske');
    expect(nyeste(s, s.efter).visning_titel !== nyeste(s, s.foer).visning_titel).toBe(virkning === 'titel');
    expect(nyeste(s, s.efter).visning_navn).toBe(nyeste(s, s.foer).visning_navn);
  });

  it('mistet svarer til det, årene holder op med at vise', () => {
    const s = sager.find((x) => x.sag === 'tilfoej_foedsel_aeldre_har_doed')!;
    expect(virkningAf(s).mistet).toEqual(['doed']);
    expect(leveaarForGruppe(raekker(s, s.efter)).aar).not.toContain('†');
    expect(leveaarVirkning(raekker(s, s.foer), { id: s.nyesteId, felt: 'foedsel', vaerdi: '1. maj 1690' }).efter)
      .toBe(leveaarForGruppe(raekker(s, s.efter)).aar);
  });
});
