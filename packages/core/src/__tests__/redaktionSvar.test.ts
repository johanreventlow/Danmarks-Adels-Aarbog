import { describe, expect, it } from 'vitest';
import { byggUdgaveFakta } from '../editionFacts';
import { byggRedaktionsLinjer } from '../redaktionsLinjer';
import type { RedaktionsLinje, Rettemaal } from '../redaktionsLinjer';
import type { Udgave, UdgaveFaktaInput, UdgaveFaktaVisning } from '../editionFacts';
import { leveaarForGruppe } from '../leveaarGruppe';
import type { LivsRaekke, Mistet } from '../leveaarGruppe';
import type { PublicPersonFactRow } from '../personFacts';
import { erLaesefejl, LAESER_TEKST, laeserVirkning, maalForBedreOplysning, medNyPaastand, sesPaaSiden } from '../redaktionSvar';
import type { LaeserVirkning, NyPaastand } from '../redaktionSvar';
import { egneKilderFraSvar, kildeopslagIder } from '../redaktionensOplysning';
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
  const INTET = { linjer: [], rows: [] };
  const maalet = (l: RedaktionsLinje, nyesteId: string, valgtFactId?: string) =>
    maalForBedreOplysning(l, nyesteId, INTET, valgtFactId);
  it.each(['omstridt', 'uden-valg'] as const)('spærret linje (%s) er lukket, også med et valgt faktum', (grund) => {
    const l = linje('død', [maal('1', 'a')], { spaerret: grund });
    expect(maalet(l, '1')).toEqual({ slags: 'lukket', grund });
    expect(maalet(l, '1', 'a')).toEqual({ slags: 'lukket', grund });
  });
  it('den nyestes faktum er målet, og svaret bærer den VALGTE påstand', () =>
    expect(maalet(linje('død', [maal('1', 'a'), maal('2', 'b', { udgave: GL })]), '1'))
      .toEqual(ret('1', 'a')));
  it('et valgt faktum er målet, også på en ældre række', () =>
    expect(maalet(linje('død', [maal('1', 'a'), maal('2', 'b', { udgave: GL })]), '1', 'b'))
      .toEqual(ret('2', 'b', GL)));
  it.each(['fødsel', 'død'])('%s uden mål på den nyeste oprettes dér', (faktatype) =>
    expect(maalet(linje(faktatype, [maal('2', 'b'), maal('3', 'c')]), '1'))
      .toEqual({ slags: 'opret', personId: '1', faktatype }));
  it('andre typer uden mål på den nyeste rammer den ældre række', () =>
    expect(maalet(linje('begravelse', [maal('2', 'b', { udgave: GL })]), '1')).toEqual(ret('2', 'b', GL)));
  it('to fakta på samme række: redaktøren vælger', () => {
    const m = [maal('1', 'a'), maal('1', 'b')];
    const l = linje('hverv', m);
    expect(maalet(l, '1')).toEqual({ slags: 'vaelg', maal: m });
    expect(maalet(l, '1', 'b')).toEqual(ret('1', 'b'));
  });
  it('en linje, der kun står i to ældre rækker: redaktøren vælger', () => {
    const m = [maal('2', 'b', { udgave: GL }), maal('3', 'c', { udgave: null })];
    expect(maalet(linje('begravelse', m), '1')).toEqual({ slags: 'vaelg', maal: m });
  });
  it('redaktørens oplysning på det ene af to: først vælges, derefter afgøres det', () => {
    const m = [maal('1', 'a', { egen: true }), maal('1', 'b')];
    const l = linje('hverv', m);
    expect(maalet(l, '1')).toEqual({ slags: 'vaelg', maal: m });
    expect(maalet(l, '1', 'a')).toEqual({ ...ret('1', 'a'), erstatEgen: true });
    expect(maalet(l, '1', 'b')).toEqual(ret('1', 'b'));
  });
  it('et omstridt faktum i en anden udgave lukker, selv om linjen er åben', () => {
    const l = linje('død', [maal('2', 'b', { udgave: GL, spaerret: 'omstridt', egen: true })]);
    expect(maalet(linje('begravelse', l.maal), '1')).toEqual({ slags: 'lukket', grund: 'omstridt' });
    expect(maalet(l, '1', 'b')).toEqual({ slags: 'lukket', grund: 'omstridt' });
  });
  it('et mål uden valg giver aldrig ret', () => {
    const tom = maal('1', 'a', { valgtAssertionId: null, valgtVaerdi: null });
    expect(maalet(linje('død', [tom]), '1')).toEqual({ slags: 'lukket', grund: 'uden-valg' });
    expect(maalet(linje('død', [{ ...tom, spaerret: 'uden-valg' }]), '1'))
      .toEqual({ slags: 'lukket', grund: 'uden-valg' });
  });
  it('et valgt faktum, der ikke står på linjen, er en programmeringsfejl', () =>
    expect(() => maalet(linje('død', [maal('1', 'a')]), '1', 'x')).toThrow(/x.*står ikke på linjen/));
  it('virker på en linje fra byggRedaktionsLinjer', () => {
    const [sag] = sager;
    const linjer = byggRedaktionsLinjer(input(sag.foer), NY.sourceId, new Set());
    const l = linjer.find((x) => x.faktatype === 'død')!;
    expect(maalForBedreOplysning(l, sag.nyesteId, { linjer, rows: sag.foer.facts }))
      .toEqual({ slags: 'ret', personId: '-56001', factId: '-56303', assertionId: '-56403', udgave: NY });
  });

  it('et faktum fra en anden linje af samme type kan ikke vælges', () => {
    const titel = (f: number, a: number, v: string) => raekke('1', f, a, 'titel', { vaerdi_tekst: v });
    const rows = [titel(1, 11, 'greve'), titel(2, 12, 'kammerherre')];
    const linjer = byggRedaktionsLinjer(inputAf(rows), NY.sourceId, new Set());
    expect(linjer.map((l) => l.maal.map((m) => m.factId))).toEqual([['1'], ['2']]);
    expect(() => maalForBedreOplysning(linjer[0], '1', { linjer, rows }, '2')).toThrow(/2 står ikke på linjen/);
  });

  // Bogens død står på 1939; den nyeste række har et dødsfaktum, som linjen ikke rummer. Aldrig »opret« (to dødsdatoer).
  describe('den nyeste har allerede et faktum af typen', () => {
    const bog1939 = raekke('2', 20, 200, 'død', { date_raw: '1741', source_id: -56102, source_label: 'DAA 1939' });
    const opbyg = (rows: PublicPersonFactRow[], egne: string[], sted = false) => {
      const i: UdgaveFaktaInput = { ...inputAf(rows),
        stedForFakta: sted ? { 10: { stedId: 1, navn: 'Eksempelby', detalje: null } } : {} };
      const linjer = byggRedaktionsLinjer(i, NY.sourceId, new Set(egne));
      return { linjer, rows, gammel: linjer.find((l) => l.kunI?.sourceId === GL.sourceId && l.faktatype === 'død')! };
    };
    it('redaktørens død på den nyeste: den er målet, og den er redaktørens egen', () => {
      const { linjer, rows, gammel } = opbyg([redaktoer('1', 10, 100, 'død', { date_raw: '1747' }), bog1939], ['100']);
      expect(maalForBedreOplysning(gammel, '1', { linjer, rows }))
        .toEqual({ slags: 'ret', personId: '1', factId: '10', assertionId: '100', udgave: NY, erstatEgen: true });
    });
    it('en anden påstand på den nyeste: den rettes, også når den vælges ved id', () => {
      const { linjer, rows, gammel } = opbyg([redaktoer('1', 10, 100, 'død', { date_raw: '1747' }), bog1939], []);
      const svaret = { slags: 'ret', personId: '1', factId: '10', assertionId: '100', udgave: NY };
      expect(maalForBedreOplysning(gammel, '1', { linjer, rows })).toEqual(svaret);
      expect(maalForBedreOplysning(gammel, '1', { linjer, rows }, '10')).toEqual(svaret);
    });
    it('faktummet har kun et sted og står på linjen: det er målet', () => {
      const { linjer, rows, gammel } = opbyg([raekke('1', 10, 100, 'død'), bog1939], [], true);
      expect(maalForBedreOplysning(gammel, '1', { linjer, rows })).toMatchObject({ slags: 'ret', factId: '10' });
    });
    it('faktummet står i ingen linje: lukket', () => {
      const { linjer, rows, gammel } = opbyg([raekke('1', 10, 100, 'død'), bog1939], []);
      expect(maalForBedreOplysning(gammel, '1', { linjer, rows }))
        .toEqual({ slags: 'lukket', grund: 'findes-paa-nyeste' });
    });
    it('intet faktum på den nyeste: opret', () => {
      const { linjer, rows, gammel } = opbyg([bog1939], []);
      expect(maalForBedreOplysning(gammel, '1', { linjer, rows })).toEqual({ slags: 'opret', personId: '1', faktatype: 'død' });
    });
  });
});

const R = (id: string, o: Partial<LivsRaekke> = {}): LivsRaekke => ({ id, foedt: null, doed: null, floruit: null, ...o });
function raekke(person: string, fact: number, assertion: number | string, faktatype: string,
  o: Partial<PublicPersonFactRow> = {}): PublicPersonFactRow {
  return {
    person_id: person, fact_id: fact, assertion_id: assertion, faktatype, conclusion_status: 'afklaret', chosen: true,
    vaerdi_tekst: null, date_raw: null, date_min: null, date_max: null, date_qualifier: null, date_certainty: null,
    source_id: -56101, source_label: 'DAA 2018-20', side: null, record_ref: null, record_label: null,
    citation_label: null, udgavens_ord: true, ...o,
  };
}
const KIRKEBOG = { source_id: -56103, source_label: 'Eksempel Kirkebog', udgavens_ord: false };
function redaktoer(person: string, fact: number, assertion: number | string, faktatype: string,
  o: Partial<PublicPersonFactRow> = {}): PublicPersonFactRow {
  return raekke(person, fact, assertion, faktatype, { ...KIRKEBOG, ...o });
}
const inputAf = (rows: PublicPersonFactRow[]): UdgaveFaktaInput => ({
  rows, udgaver: [NY, GL], udgaveForPersonRaekke: { 1: NY.sourceId, 2: GL.sourceId }, fritekstKilde: {},
});
const dag = (a: string) => ({ date_raw: a, date_min: `${a}-01-01`, date_max: `${a}-12-31` });
const dato = (a: string) => ({ raw: a, min: `${a}-01-01`, max: `${a}-12-31` });
const nyPaastand = (o: Partial<NyPaastand>): NyPaastand => ({
  slags: 'opret', personId: '1', factId: null, faktatype: 'død', vaerdiTekst: null, dato: null,
  kilde: { sourceId: -56103, sideTrykt: '', bogensOrd: null, note: '' }, erstatEgen: false, ...o,
});
// databasens »efter« ved en rettelse: den nye er valgt, den gamle står tilbage
const rettet = (foer: PublicPersonFactRow[], gammel: number, ny: PublicPersonFactRow) =>
  [...foer.map((r) => (r.assertion_id === gammel ? { ...r, chosen: false } : r)), ny];
const uden = (v: UdgaveFaktaVisning) =>
  JSON.stringify(v, (k: string, x: unknown) => (k === 'noegle' || k === 'assertionId' ? undefined : x));

describe('LAESER_TEKST', () => {
  it('teksterne står ordret', () => expect(LAESER_TEKST).toEqual({
    navn: 'Læserne ser den i navnet øverst',
    titel: 'Læserne ser den ved navnet øverst, hvis det er personens vigtigste titel',
    leveaar: 'Læserne ser den i leveårene',
    'leveaar-maaske': 'Læserne ser den måske i leveårene',
    side: 'Læserne ser den på siden',
    'side-og-leveaar': 'Læserne ser den på siden og i leveårene',
    'side-leveaar-maaske': 'Læserne ser den på siden og måske i årene ved navnet',
    'side-og-titel': 'Læserne ser den på siden og ved navnet øverst, hvis det er personens vigtigste titel',
    ikke: 'Læserne ser ingen forskel',
  }));
});

const PAA_SIDEN: ReadonlySet<LaeserVirkning> = new Set(['side', 'side-og-leveaar', 'side-leveaar-maaske', 'side-og-titel']);
// Hvert tilfælde er et konstrueret før/efter-par; sandheden regnes med byggUdgaveFakta og leveaarForGruppe.
type Par = {
  foer: PublicPersonFactRow[]; efter: PublicPersonFactRow[]; ny: NyPaastand; raekker: LivsRaekke[];
  efterRaekker?: LivsRaekke[]; valgt?: string | null; nyesteHarTitel?: boolean; sted?: UdgaveFaktaInput['stedForFakta'];
};
function proev(p: Par, virkning: LaeserVirkning, mistet: Mistet[] = []) {
  const valgt = p.valgt === undefined ? NY.sourceId : p.valgt;
  const af = (rows: PublicPersonFactRow[]): UdgaveFaktaInput => ({ ...inputAf(rows), stedForFakta: p.sted });
  const svar = laeserVirkning({ ny: p.ny, input: af(p.foer), valgt, nyesteId: '1',
    nyesteHarTitel: p.nyesteHarTitel ?? false, raekker: p.raekker });
  expect(svar).toEqual({ virkning, mistet });

  const sideSandt = uden(byggUdgaveFakta(af(p.foer), valgt)) !== uden(byggUdgaveFakta(af(p.efter), valgt));
  expect(sesPaaSiden(af(p.foer), p.ny, valgt)).toBe(sideSandt);
  const aarSandt = leveaarForGruppe(p.raekker).aar !== leveaarForGruppe(p.efterRaekker ?? p.raekker).aar;
  if (virkning !== 'navn') expect(sideSandt).toBe(PAA_SIDEN.has(virkning));
  if (virkning === 'side' || virkning === 'ikke') expect(aarSandt).toBe(false);
  if (virkning === 'side-og-leveaar' || virkning === 'leveaar') expect(aarSandt).toBe(true);
}

describe('A: om den ses på siden, regnes ud', () => {
  const ret1747 = (o: Partial<NyPaastand> = {}) =>
    nyPaastand({ slags: 'ret', factId: '10', dato: dato('1747'), ...o });
  const foedtOgDoed = [R('1', { foedt: '1702', doed: '1741' })];
  const efterDoed = [R('1', { foedt: '1702', doed: '1747' })];
  const nyDoed = redaktoer('1', 10, 900001, 'død', dag('1747'));

  it('udgavens egne ord står: rettelsen ses under dem og i leveårene', () => {
    const foer = [raekke('1', 10, 100, 'død', dag('1741'))];
    proev({ foer, efter: rettet(foer, 100, nyDoed), ny: ret1747(), raekker: foedtOgDoed, efterRaekker: efterDoed }, 'side-og-leveaar');
  });
  it('den valgte påstand havde en kilde uden for DAA: den nye kommer på siden', () => {
    const foer = [redaktoer('1', 10, 100, 'død', dag('1741'))];
    proev({ foer, efter: rettet(foer, 100, nyDoed), ny: ret1747(), raekker: foedtOgDoed, efterRaekker: efterDoed },
      'side-og-leveaar');
  });
  it('ingen kendt udgave (valgt null): siden viser det valgte', () => {
    const foer = [raekke('1', 10, 100, 'død', dag('1741'))];
    proev({ foer, efter: rettet(foer, 100, nyDoed), ny: ret1747(), valgt: null, raekker: foedtOgDoed,
      efterRaekker: efterDoed }, 'side-og-leveaar');
  });
  it('udgavens egen påstand har kun et sted: den nye værdi kommer på siden', () => {
    const foer = [raekke('1', 10, 100, 'død')];
    const sted = { 10: { stedId: 1, navn: 'Eksempelby', detalje: null } };
    expect(byggUdgaveFakta({ ...inputAf(foer), stedForFakta: sted }, NY.sourceId).linjer.map((l) => l.vaerdi)).toEqual(['Eksempelby']);
    proev({ foer, sted, efter: rettet(foer, 100, nyDoed), ny: ret1747(), raekker: [R('1')],
      efterRaekker: [R('1', { doed: '1747' })] }, 'side-og-leveaar');
  });
  it('siden åbner på en ældre udgave: et opret på den nyeste ses også dér', () => {
    const foer = [raekke('2', 20, 200, 'navn', { vaerdi_tekst: 'Eksempel', source_id: -56102, source_label: 'DAA 1939' })];
    proev({ foer, efter: [...foer, redaktoer('1', 30, 900001, 'død', dag('1747'))], ny: nyPaastand({ dato: dato('1747') }),
      valgt: GL.sourceId, raekker: [R('1'), R('2')], efterRaekker: [R('1', { doed: '1747' }), R('2')] }, 'side-og-leveaar');
  });
  it('udgaven som kilde med bogens ord: den nye træder i stedet på siden', () => {
    const foer = [raekke('1', 10, 100, 'død', dag('1741'))];
    const ny = ret1747({ kilde: { sourceId: -56101, sideTrykt: '12', bogensOrd: true, note: '' } });
    const efter = rettet(foer, 100, raekke('1', 10, 900001, 'død', { ...dag('1747'), side: '12' }));
    proev({ foer, efter, ny, raekker: foedtOgDoed, efterRaekker: efterDoed }, 'side-og-leveaar');
  });
  it('medNyPaastand giver rækken, som databasen gør', () => {
    const foer = [raekke('1', 10, 100, 'død', dag('1741'))];
    const uden1 = medNyPaastand(inputAf(foer), nyPaastand({ slags: 'ret', factId: '10',
      kilde: { sourceId: null, sideTrykt: '', bogensOrd: null, note: 'jf. DAA 2018-20' } }));
    // uden ny datotekst arver den rettede påstand datoen
    expect(uden1.rows).toEqual([{ ...foer[0], chosen: false }, raekke('1', 10, 'ny', 'død',
      { ...dag('1741'), source_id: null, source_label: null })]);
    expect(uden1.fritekstKilde).toEqual({ ny: ['jf. DAA 2018-20'] });
    // redaktørens egen, også uden en note; dem, der stod der, er stadig med
    expect([...uden1.egneUdenKilde!]).toEqual(['ny']);
    const flere = medNyPaastand({ ...inputAf(foer), egneUdenKilde: new Set(['100']) }, nyPaastand({ slags: 'ret', factId: '10',
      kilde: { sourceId: null, sideTrykt: '', bogensOrd: null, note: '' } }));
    expect([...flere.egneUdenKilde!]).toEqual(['100', 'ny']);
    const bundet = medNyPaastand(inputAf(foer), nyPaastand({ slags: 'ret', factId: '10', dato: dato('1747'), erstatEgen: true,
      kilde: { sourceId: -56102, sideTrykt: ' 007–7 ', bogensOrd: false, note: 'x' } }));
    expect(bundet.rows).toEqual([raekke('1', 10, 'ny', 'død',
      { ...dag('1747'), source_id: -56102, source_label: 'DAA 1939', side: '7', udgavens_ord: false })]);
    expect(bundet.fritekstKilde).toEqual({});
    expect(bundet.egneUdenKilde).toBeUndefined(); // en registreret kilde afgør det selv
    expect(() => medNyPaastand(inputAf(foer), nyPaastand({ slags: 'ret', factId: '99' }))).toThrow(/99/);
  });
  // #883: grænser uden datotekst er læst ud af ordene og følger kun med, når ordene er uændrede (red_edit_oplysning).
  it.each([
    ['nye ord uden dato', 'begravelse', 'begr. i Pilelund', null, { min: null, max: null, q: null, sikker: null }],
    ['nye ord på et erhverv, hvis periode er sin egen', 'erhverv', 'begr. i Pilelund', null, { min: '1601-05-03', max: '1601-05-09', q: 'between', sikker: 'uncertain' }],
    ['uændrede ord', 'begravelse', 'begr. i Prøvelund', null, { min: '1601-05-03', max: '1601-05-09', q: 'between', sikker: 'uncertain' }],
  ])('en ret af ord med læste grænser, %s', (_navn, type, ord, nyDato, venter) => {
    const foer = [raekke('1', 10, 100, type, { vaerdi_tekst: 'begr. i Prøvelund', date_raw: null, date_min: '1601-05-03', date_max: '1601-05-09', date_qualifier: 'between', date_certainty: 'uncertain' })];
    const efter = medNyPaastand(inputAf(foer), nyPaastand({ slags: 'ret', factId: '10', faktatype: type, vaerdiTekst: ord, dato: nyDato })).rows;
    const ny = efter.find((r) => r.assertion_id === 'ny')!;
    expect([ny.date_min, ny.date_max, ny.date_qualifier, ny.date_certainty]).toEqual([venter.min, venter.max, venter.q, venter.sikker]);
  });
});

describe('sesPaaSiden spørger, om det er den NYE oplysning, læserne ser', () => {
  const bogOgKirkebog = [
    raekke('1', 10, 100, 'død', { ...dag('1741'), chosen: false }),
    redaktoer('1', 10, 101, 'død', dag('1743')),
  ];
  const ret = (a: string, o: Partial<NyPaastand> = {}) => nyPaastand({ slags: 'ret', factId: '10', dato: dato(a), ...o });
  const vis = (rows: PublicPersonFactRow[]) => byggUdgaveFakta(inputAf(rows), NY.sourceId);

  it('den gamle værdi dukker op som andet udsagn, og den nye står under bogens ord: sand', () => {
    const efter = vis(medNyPaastand(inputAf(bogOgKirkebog), ret('1747')).rows);
    expect(vis(bogOgKirkebog).linjer[0].andre).toEqual([]);
    expect(efter.linjer[0].andre.map((x) => x.value)).toEqual(['1743']);
    expect(efter.linjer[0].redaktionens?.map((x) => x.vaerdi)).toEqual(['1747']);
    expect(sesPaaSiden(inputAf(bogOgKirkebog), ret('1747'), NY.sourceId)).toBe(true);
    expect(laeserVirkning({ ny: ret('1747'), input: inputAf(bogOgKirkebog), valgt: NY.sourceId, nyesteId: '1',
      nyesteHarTitel: false, raekker: [R('1', { doed: '1743' })] }).virkning).toBe('side-og-leveaar');
  });
  it('samme værdi som bogen, bedre kilde: falsk; samme værdi som redaktionens egen: den står på siden med sin kilde', () => {
    const bog = [raekke('1', 10, 100, 'død', dag('1741'))];
    expect(sesPaaSiden(inputAf(bog), ret('1741'), NY.sourceId)).toBe(false);
    expect(sesPaaSiden(inputAf(bogOgKirkebog), ret('1743'), NY.sourceId)).toBe(true);
  });
  const paa1939 = { sourceId: -56102, sideTrykt: '', bogensOrd: true, note: '' };
  it('den nye ses kun under »Kun i«: sand', () => {
    const rows = [raekke('2', 20, 200, 'navn', { vaerdi_tekst: 'Eksempel', source_id: -56102, source_label: 'DAA 1939' })];
    const ny = nyPaastand({ personId: '2', dato: dato('1747'), kilde: paa1939 });
    const efter = vis(medNyPaastand(inputAf(rows), ny).rows);
    expect([efter.linjer.filter((l) => l.faktatype === 'død'), efter.kunI.map((k) => k.vaerdier)]).toEqual([[], [['Eksempel'], ['1747']]]);
    expect(sesPaaSiden(inputAf(rows), ny, NY.sourceId)).toBe(true);
  });
  it('den nye ses kun i »skriver«: sand', () => {
    const rows = [raekke('1', 10, 100, 'død', dag('1741'))];
    const ny = nyPaastand({ personId: '2', dato: dato('1747'), kilde: paa1939 });
    const efter = vis(medNyPaastand(inputAf(rows), ny).rows);
    expect(efter.linjer.map((l) => l.vaerdi)).toEqual(['1741']);
    expect(efter.linjer[0].noter).toMatchObject([{ art: 'skriver', vaerdier: ['1747'] }]);
    expect(sesPaaSiden(inputAf(rows), ny, NY.sourceId)).toBe(true);
  });
});

// #552 etape 2c: teksten før »Gem« følger samme regel som siden.
describe('hvad læserne ser af redaktionens nye oplysning', () => {
  const bog = (type = 'begravelse', a = '1741') => raekke('1', 10, 100, type, dag(a));
  const bog1939 = (type = 'begravelse', a = '1741') => raekke('2', 20, 200, type, { ...dag(a), source_id: -56102, source_label: 'DAA 1939' });
  const ret = (o: Partial<NyPaastand> = {}) =>
    nyPaastand({ slags: 'ret', factId: '10', faktatype: 'begravelse', vaerdiTekst: '1747', dato: dato('1747'), ...o });
  const uregistreret = (note: string) => ({ sourceId: null, sideTrykt: '', bogensOrd: null, note });
  const virkning = (foer: PublicPersonFactRow[], ny: NyPaastand, valgt = NY.sourceId, over: Partial<UdgaveFaktaInput> = {}, livet = [R('1', { doed: '1741' }), R('2')]) =>
    laeserVirkning({ ny, input: { ...inputAf(foer), ...over }, valgt, nyesteId: '1', nyesteHarTitel: false, raekker: livet }).virkning;
  const linjer = (foer: PublicPersonFactRow[], ny: NyPaastand, valgt = NY.sourceId, over: Partial<UdgaveFaktaInput> = {}) =>
    byggUdgaveFakta(medNyPaastand({ ...inputAf(foer), ...over }, ny), valgt).linjer.filter((l) => l.faktatype === ny.faktatype)
      .map((l) => [l.vaerdi, l.redaktionens?.map((x) => x.vaerdi) ?? null, l.erRedaktionens != null]);

  it('begravelse_ses', () => {
    expect(linjer([bog()], ret())).toEqual([['1741', ['1747'], false]]);
    expect(virkning([bog()], ret())).toBe('side');
  });
  it('doed_ses_begge_steder', () => expect(virkning([bog('død')], ret({ faktatype: 'død' }))).toBe('side-og-leveaar'));
  it('samme_vaerdi_bedre_kilde', () => expect(virkning([bog()], ret({ vaerdiTekst: '1741', dato: dato('1741') }))).toBe('ikke'));
  it('anden_bogs_ord', () => {
    const ny = ret({ kilde: { sourceId: -56102, sideTrykt: '4', bogensOrd: true, note: '' } });
    expect(linjer([bog()], ny)).toEqual([['1741', null, false]]);
    expect(virkning([bog()], ny)).toBe('ikke');
  });
  it('paa_aeldre_raekke: rettelsen på 1939-rækken ses under den nyeste bogs ord', () => {
    const foer = [bog(), bog1939()];
    const ny = ret({ personId: '2', factId: '20' });
    expect(linjer(foer, ny)).toEqual([['1741', ['1747'], false]]);
    expect(virkning(foer, ny)).toBe('side');
  });
  it('siden åbner på den ældre udgave: rettelsen på den nyeste ses også dér', () => {
    const foer = [bog(), bog1939()];
    expect(linjer(foer, ret(), GL.sourceId)).toEqual([['1741', ['1747'], false]]);
    expect(virkning(foer, ret(), GL.sourceId)).toBe('side');
  });
  it('erstat_egen: den gamle er væk efter', () => {
    const foer = [{ ...bog(), chosen: false }, raekke('1', 10, 101, 'begravelse', { ...dag('1743'), source_id: null, source_label: null })];
    const over = { egneUdenKilde: new Set(['101']) };
    expect(JSON.stringify(byggUdgaveFakta({ ...inputAf(foer), ...over }, NY.sourceId))).toContain('1743');
    const efter = medNyPaastand({ ...inputAf(foer), ...over }, ret({ erstatEgen: true }));
    expect(JSON.stringify(byggUdgaveFakta(efter, NY.sourceId))).not.toContain('1743');
    expect(virkning(foer, ret({ erstatEgen: true }), NY.sourceId, over)).toBe('side');
  });
  it.each(['DAA 2018-20 s. 4', 'DAA 1939', 'Eksempelbrev', ''])('en kildenote »%s« gør aldrig oplysningen til bogens ord', (note) => {
    expect(linjer([bog()], ret({ kilde: uregistreret(note) }))).toEqual([['1741', ['1747'], false]]);
    expect(virkning([bog()], ret({ kilde: uregistreret(note) }))).toBe('side');
  });
  // Den fortrængte påstand: hvad opslaget ville give efter »Gem«, når den ikke længere er valgt.
  const NOTE = 'DAA 2018-20 s. 4';
  it.each([
    ['et navn', 'navn', false], ['et tilnavn', 'tilnavn', false], ['en egen titel', 'titel', false],
    ['en importeret titel med note om udgaven', 'titel', true], ['et importeret navn', 'navn', true],
  ])('kildenoterne er dem, opslaget giver bagefter: %s', (_n, type, uforanderlig) => {
    const foer = [raekke('1', 10, 100, type, { vaerdi_tekst: 'Eksempel', chosen: false }),
      raekke('1', 10, 101, type, { vaerdi_tekst: 'Prøve', source_id: null, source_label: null })];
    const slaaOp = (rows: PublicPersonFactRow[]) => egneKilderFraSvar(rows, [
      { id: 101, uforanderlig, citation: [{ citat_tekst: NOTE, source_id: null }] },
      { id: 'ny', uforanderlig: false, citation: [{ citat_tekst: 'Eksempelbrev', source_id: null }] }]
      .filter((a) => kildeopslagIder(rows).includes(String(a.id))));
    const input = { ...inputAf(foer), ...slaaOp(foer) };
    expect(input.fritekstKilde).toEqual({ 101: [NOTE] });
    for (const erstatEgen of uforanderlig ? [false] : [false, true]) {
      for (const kilde of [uregistreret('Eksempelbrev'), { sourceId: -56102, sideTrykt: '4', bogensOrd: true, note: 'intern' }]) {
        const efter = medNyPaastand(input, ret({ faktatype: type, vaerdiTekst: 'Ny', dato: null, kilde, erstatEgen }));
        const rigtigt = { ...efter, ...slaaOp(efter.rows) };
        expect(efter.fritekstKilde).toEqual(rigtigt.fritekstKilde);
        for (const u of [NY.sourceId, GL.sourceId, null]) expect(byggUdgaveFakta(efter, u)).toEqual(byggUdgaveFakta(rigtigt, u));
      }
    }
  });
  it('fejlede opslaget af de andres kilder, kendes den nye alligevel', () => {
    expect(virkning([bog()], ret({ kilde: uregistreret('Eksempelbrev') }), NY.sourceId, { kildeopslagFejlet: true })).toBe('side');
  });
  // én pr. række i tabellen: siden sand og falsk
  const titel = (o: Partial<NyPaastand>) => nyPaastand({ faktatype: 'titel', vaerdiTekst: 'greve', ...o });
  const BOG1939 = { sourceId: -56102, sideTrykt: '', bogensOrd: true, note: '' };
  it.each([
    ['side', [bog()], ret(), [R('1', { doed: '1741' })]],
    ['ikke', [bog()], ret({ kilde: BOG1939, dato: null }), [R('1')]],
    ['side-og-leveaar', [bog('død')], ret({ faktatype: 'død' }), [R('1', { doed: '1741' })]],
    ['leveaar', [bog('død')], ret({ faktatype: 'død', kilde: BOG1939 }), [R('1', { doed: '1741' })]],
    ['side-leveaar-maaske', [bog()], ret(), [R('1', { floruit: '1741' })]],
    ['leveaar-maaske', [bog()], ret({ kilde: BOG1939 }), [R('1', { floruit: '1741' })]],
    ['side-og-titel', [], titel({}), [R('1')]],
    ['titel', [raekke('1', 10, 100, 'titel', { vaerdi_tekst: 'baron' })], titel({ slags: 'ret', factId: '10', kilde: BOG1939 }), [R('1')]],
    ['navn', [raekke('1', 10, 100, 'navn', { vaerdi_tekst: 'Eksempel' })], titel({ slags: 'ret', factId: '10', faktatype: 'navn', vaerdiTekst: 'Eksempeline' }), [R('1')]],
    ['navn', [], titel({ faktatype: 'navn', vaerdiTekst: 'Eksempeline' }), [R('1')]],
  ] as [LaeserVirkning, PublicPersonFactRow[], NyPaastand, LivsRaekke[]][])('tabellen: %s', (forventet, foer, ny, livet) => {
    expect(virkning(foer, ny, NY.sourceId, {}, livet)).toBe(forventet);
    if (forventet !== 'navn') expect(sesPaaSiden(inputAf(foer), ny, NY.sourceId)).toBe(PAA_SIDEN.has(forventet));
  });
});

describe('B: det viste faktum, navn, titel og udaterede værdier', () => {
  const bogDoed = raekke('1', 10, 100, 'død', dag('1741'));
  const toDoede = [bogDoed, redaktoer('1', 11, 110, 'død', dag('1743'))];
  it('rettelse af det dødsfaktum, rækken ikke viser øverst: hverken år eller tab', () => {
    const raekker = [R('1', { doed: '1741' })];
    proev({ foer: toDoede, efter: rettet(toDoede, 110, redaktoer('1', 11, 900001, 'død', dag('1747'))),
      ny: nyPaastand({ slags: 'ret', factId: '11', dato: dato('1747') }), raekker }, 'side');
  });
  it('et opret af en død mere ændrer heller ikke årene', () =>
    proev({ foer: [bogDoed], efter: [bogDoed, redaktoer('1', 30, 900001, 'død', dag('1747'))],
      ny: nyPaastand({ dato: dato('1747') }), raekker: [R('1', { doed: '1741' })] }, 'side'));
  it('rettelse af et navn, der ikke er det viste', () => {
    const navn = (f: number, a: number, v: string) => raekke('1', f, a, 'navn', { vaerdi_tekst: v });
    const foer = [navn(1, 11, 'Eksempel'), navn(2, 12, 'Eksempline')];
    proev({ foer, efter: rettet(foer, 12, redaktoer('1', 2, 900001, 'navn', { vaerdi_tekst: 'Eksempeline' })),
      ny: nyPaastand({ slags: 'ret', factId: '2', faktatype: 'navn', vaerdiTekst: 'Eksempeline' }), raekker: [R('1')] },
    'ikke');
  });
  it('en adelstitel går forud for en titel, der står først', () => {
    const foer = [raekke('1', 1, 11, 'titel', { vaerdi_tekst: 'kammerherre' })];
    proev({ foer, efter: [...foer, redaktoer('1', 2, 900001, 'titel', { vaerdi_tekst: 'greve' })],
      ny: nyPaastand({ faktatype: 'titel', vaerdiTekst: 'greve' }), raekker: [R('1')] }, 'side-og-titel');
  });
  it('en titel, der ikke vises øverst, falder igennem til siden og årene', () => {
    const foer = [raekke('1', 1, 11, 'titel', { vaerdi_tekst: 'greve' })];
    proev({ foer, efter: [...foer, redaktoer('1', 2, 900001, 'titel', { vaerdi_tekst: 'kammerherre', ...dag('1747') })],
      ny: nyPaastand({ faktatype: 'titel', vaerdiTekst: 'kammerherre', dato: dato('1747') }), raekker: [R('1')],
      efterRaekker: [R('1', { floruit: '1747' })] }, 'side-og-leveaar');
  });
  const nyesteHarTitel = [raekke('1', 1, 11, 'titel', { vaerdi_tekst: 'greve' })];
  const gammelTitel = { vaerdi_tekst: 'baron', source_id: -56102, source_label: 'DAA 1939' };
  it('dateret titel på den ældre række, årene ændres: siden og leveårene', () =>
    proev({ foer: nyesteHarTitel, nyesteHarTitel: true,
      efter: [...nyesteHarTitel, redaktoer('2', 30, 900001, 'titel', { vaerdi_tekst: 'baron', ...dag('1747') })],
      ny: nyPaastand({ personId: '2', faktatype: 'titel', vaerdiTekst: 'baron', dato: dato('1747') }),
      raekker: [R('1'), R('2')], efterRaekker: [R('1'), R('2', { floruit: '1747' })] }, 'side-og-leveaar'));
  it('dateret titel på den ældre række bag et floruit: måske', () => {
    const foer = [...nyesteHarTitel, raekke('2', 20, 200, 'titel', { ...gammelTitel, ...dag('1741') })];
    proev({ foer, nyesteHarTitel: true,
      efter: rettet(foer, 200, redaktoer('2', 20, 900001, 'titel', { vaerdi_tekst: 'baron', ...dag('1747') })),
      ny: nyPaastand({ slags: 'ret', personId: '2', factId: '20', faktatype: 'titel', vaerdiTekst: 'baron', dato: dato('1747') }),
      raekker: [R('1'), R('2', { floruit: '1741' })], efterRaekker: [R('1'), R('2', { floruit: '1747' })] }, 'side-leveaar-maaske');
  });
  it('ret med uændrede grænser bag et floruit: aldrig årene', () => {
    const foer = [redaktoer('1', 10, 100, 'begravelse', { vaerdi_tekst: 'Eksempelby', ...dag('1741') })];
    proev({ foer, efter: rettet(foer, 100, redaktoer('1', 10, 900001, 'begravelse', { vaerdi_tekst: 'Eksempelkøbing', ...dag('1741') })),
      ny: nyPaastand({ slags: 'ret', factId: '10', faktatype: 'begravelse', vaerdiTekst: 'Eksempelkøbing', dato: dato('1741') }),
      raekker: [R('1', { floruit: '1741' })] }, 'side');
  });
  it('udateret ret bag et floruit: aldrig årene', () => {
    const foer = [redaktoer('1', 10, 100, 'begravelse', { vaerdi_tekst: 'Eksempelby', ...dag('1741') })];
    proev({ foer, efter: rettet(foer, 100, redaktoer('1', 10, 900001, 'begravelse', { vaerdi_tekst: 'Eksempelkøbing', ...dag('1741') })),
      ny: nyPaastand({ slags: 'ret', factId: '10', faktatype: 'begravelse', vaerdiTekst: 'Eksempelkøbing' }),
      raekker: [R('1', { floruit: '1741' })] }, 'side');
  });

  const svar = (ny: Partial<NyPaastand>, raekker: LivsRaekke[], foer: PublicPersonFactRow[] = [], nyesteId = '1') =>
    laeserVirkning({ ny: nyPaastand(ny), input: inputAf(foer), valgt: NY.sourceId, nyesteId, nyesteHarTitel: false, raekker });
  const kunAeldreDoed = [R('1'), R('2', { doed: '1741' })];
  it('rækkernes orden er ligegyldig: den nyeste findes på nyesteId', () =>
    expect(svar({ faktatype: 'fødsel', dato: dato('1702') }, [...kunAeldreDoed].reverse()))
      .toEqual({ virkning: 'side-og-leveaar', mistet: ['doed'] }));
  it.each([
    ['dateret begravelse', 'begravelse'], ['dateret titel', 'titel'],
  ])('%s på den nyeste fjerner den ældres dødsår', (_navn, faktatype) =>
    expect(svar({ faktatype, vaerdiTekst: 'greve', dato: dato('1747') }, kunAeldreDoed).mistet).toEqual(['doed']));
  it('navn og titel på den nyeste og en ældre række', () => {
    const rk = [R('1'), R('2')];
    expect(svar({ faktatype: 'navn', vaerdiTekst: 'Eksempel' }, rk).virkning).toBe('navn');
    expect(svar({ faktatype: 'navn', vaerdiTekst: 'Eksempel', personId: '2' }, rk).virkning).toBe('ikke');
    expect(svar({ faktatype: 'titel', vaerdiTekst: 'greve', personId: '2' }, rk).virkning).toBe('side-og-titel');
  });
  it.each([
    ['personId', { personId: '9' }, '1'], ['nyesteId', {}, '9'],
  ])('ukendt %s er en programmeringsfejl', (_navn, ny, nyesteId) =>
    expect(() => svar(ny, [R('1')], [], nyesteId)).toThrow(/9 er ikke blandt personens rækker/));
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
// hvad årene viser, læst af teksten: fødsel, død eller floruit
const viste = (aar: string): Mistet[] =>
  [['*', 'foedsel'], ['†', 'doed'], ['Nævnes', 'floruit']].filter(([t]) => aar.includes(t)).map(([, m]) => m as Mistet);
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
const nyAf = (s: Sag): NyPaastand => {
  const { f, slags } = svaret(s);
  return {
    slags, personId: String(f.person_id), factId: slags === 'ret' ? String(f.fact_id) : null, faktatype: f.faktatype,
    vaerdiTekst: f.vaerdi_tekst, dato: f.date_raw ? { raw: f.date_raw, min: f.date_min, max: f.date_max } : null,
    kilde: { sourceId: Number(f.source_id), sideTrykt: f.side ?? '', bogensOrd: null, note: '' }, erstatEgen: false,
  };
};
const virkningAf = (s: Sag) => laeserVirkning({
  ny: nyAf(s), input: input(s.foer), valgt: NY.sourceId, nyesteId: s.nyesteId,
  nyesteHarTitel: Boolean(nyeste(s, s.foer).visning_titel), raekker: raekker(s, s.foer),
});
// kildeetiketten for en ny kilde kendes ikke af input, så den holdes uden for sammenligningen
const udenKilder = (v: UdgaveFaktaVisning) => JSON.parse(JSON.stringify(v, (k: string, x: unknown) =>
  (k === 'erRedaktionens' ? true : k === 'noegle' || k === 'assertionId' || k === 'factIds' || k === 'kilder' || k === 'source' ? undefined : x))) as unknown;

// Rettelse af læsefejl og stedflytning er andre svar, som laeserVirkning ikke handler om.
const UDEN_FOR = ['laest_forkert_doed', 'laest_forkert_begge', 'flyt_sted_begge'];
const FORVENTET: Record<string, LaeserVirkning> = {
  bedre_doed_begge: 'side',
  bedre_doed: 'side-og-leveaar',
  bedre_begravelse: 'side',
  bedre_titel: 'side-og-titel',
  bedre_to_gange: 'side-og-leveaar',
  bedre_to_gange_erstat: 'side-og-leveaar',
  bedre_begravelse_floruit: 'side-leveaar-maaske',
  tilfoej_foedsel_fjerner_floruit: 'side-og-leveaar',
  tilfoej_doed_kun_i_aeldre: 'side',
  tilfoej_foedsel_aeldre_har_doed: 'side-og-leveaar',
  tilfoej_begravelse_aeldre_har_doed: 'side-og-leveaar',
  tilfoej_efter_tilbagetrukket: 'side-og-leveaar',
};

// bedre_to_gange (uden p_erstat_egen): efter andet kald står redaktørens FØRSTE svar som »andet udsagn«. Med p_erstat_egen
// (bedre_to_gange_erstat) er det væk.
const udenTidligereSvar = (v: UdgaveFaktaVisning): UdgaveFaktaVisning =>
  ({ ...v, linjer: v.linjer.map((l) => ({ ...l, andre: l.andre.filter((a) => a.assertionId !== '900001') })) });

describe('laeserVirkning mod de målte sager', () => {
  it('hver sag er enten afprøvet eller udtrykkeligt uden for', () =>
    expect(sager.map((s) => s.sag).sort()).toEqual([...Object.keys(FORVENTET), ...UDEN_FOR].sort()));

  it.each(sager.filter((s) => s.sag in FORVENTET).map((s) => [s.sag, s] as const))('%s', (navn, s) => {
    const { virkning, mistet } = virkningAf(s);
    expect(virkning).toBe(FORVENTET[navn]);
    const foerAar = viste(leveaarForGruppe(raekker(s, s.foer)).aar);
    const efterAar = viste(leveaarForGruppe(raekker(s, s.efter)).aar);
    expect(mistet).toEqual(foerAar.filter((m) => !efterAar.includes(m)));

    const sideFoer = side(s.foer);
    let sideEfter = side(s.efter);
    if (navn === 'bedre_to_gange') {
      expect(sideEfter).not.toEqual(sideFoer);
      sideEfter = udenTidligereSvar(sideEfter);
    }
    const aarAendret = leveaarForGruppe(raekker(s, s.foer)).aar !== leveaarForGruppe(raekker(s, s.efter)).aar;
    const paaSiden = JSON.stringify(sideFoer) !== JSON.stringify(sideEfter);

    expect(paaSiden).toBe(PAA_SIDEN.has(virkning));
    expect(sesPaaSiden(input(s.foer), nyAf(s), NY.sourceId)).toBe(paaSiden);
    expect(udenKilder(byggUdgaveFakta(medNyPaastand(input(s.foer), nyAf(s)), NY.sourceId))).toEqual(udenKilder(sideEfter));
    expect(aarAendret).toBe(/leveaar/.test(virkning));
    expect(nyeste(s, s.efter).visning_titel !== nyeste(s, s.foer).visning_titel).toBe(virkning === 'side-og-titel');
    expect(nyeste(s, s.efter).visning_navn).toBe(nyeste(s, s.foer).visning_navn);
  });
});

// Facit: første svar 4. maj, andet svar 5. maj med p_erstat_egen.
describe('redaktøren retter sit eget svar', () => {
  const s = sager.find((x) => x.sag === 'bedre_to_gange_erstat')!;
  const foerste: NyPaastand = { ...nyAf(s), dato: { raw: '4. maj 1870', min: '1870-05-04', max: '1870-05-04' }, vaerdiTekst: '4. maj 1870' };
  const efterFoerste = medNyPaastand(input(s.foer), foerste);
  const mellem = { ...efterFoerste, rows: efterFoerste.rows.map((r) => (r.assertion_id === 'ny' ? { ...r, assertion_id: 900001 } : r)) };
  it('bedre_to_gange_erstat: den første værdi står ingen steder hos læseren, og resten er databasens svar', () => {
    const efter = byggUdgaveFakta(medNyPaastand(mellem, { ...nyAf(s), erstatEgen: true }), NY.sourceId);
    expect(JSON.stringify(efter)).not.toContain('4. maj 1870');
    expect(udenKilder(efter)).toEqual(udenKilder(side(s.efter)));
  });
  it('uden erstatning står den stadig som et andet udsagn', () =>
    expect(JSON.stringify(byggUdgaveFakta(medNyPaastand(mellem, nyAf(s)), NY.sourceId))).toContain('4. maj 1870'));
  it('to udgaver og to egne påstande: kun den valgte forsvinder', () => {
    const rows = [
      raekke('1', 10, 100, 'begravelse', { ...dag('1741'), chosen: false }),
      raekke('1', 10, 101, 'begravelse', { ...dag('1742'), chosen: false, source_id: null, source_label: null }),
      raekke('1', 10, 102, 'begravelse', { ...dag('1743'), source_id: null, source_label: null }),
      raekke('2', 20, 200, 'begravelse', { ...dag('1744'), source_id: -56102, source_label: 'DAA 1939' }),
    ];
    const ny = nyPaastand({ slags: 'ret', factId: '10', faktatype: 'begravelse', vaerdiTekst: '1747', dato: dato('1747'), erstatEgen: true });
    const efter = medNyPaastand(inputAf(rows), ny);
    expect(efter.rows.map((r) => [r.assertion_id, r.chosen])).toEqual([[100, false], [101, false], [200, true], ['ny', true]]);
    expect(efter.rows.find((r) => r.assertion_id === 200)).toEqual(rows[3]);
    for (const u of [NY, GL]) {
      const udenErstat = JSON.stringify(byggUdgaveFakta(medNyPaastand(inputAf(rows), { ...ny, erstatEgen: false }), u.sourceId));
      const nu = JSON.stringify(byggUdgaveFakta(efter, u.sourceId));
      expect(nu).not.toContain('1743');
      for (const v of ['1741', '1744']) expect(nu).toContain(v);
      if (u === NY) {
        expect(udenErstat).toContain('1743');
        expect(nu).toContain('1742');
      }
    }
  });
});
