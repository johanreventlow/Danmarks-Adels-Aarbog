import { describe, expect, it } from 'vitest';
import { collapseSameAs } from '../collapseSameAs';
import { fmtVisningsAar } from '../fields';
import { leveaarForGruppe, leveaarVirkning } from '../leveaarGruppe';
import { datoRaekke } from '../redaktionSvar';
import type { LivsRaekke, NyDato } from '../leveaarGruppe';
import { livsdatoFelter } from '../livsdatoFelter';
import type { AppPerson } from '../types';
import maalt from './fixtures/laeservirkning.json';

const R = (id: string, o: Partial<LivsRaekke> = {}): LivsRaekke => ({ id, foedt: null, doed: null, floruit: null, ...o });
const aeldreKunDoed = [R('1'), R('2', { doed: '1741' })];

describe('leveaarForGruppe', () => {
  it('nyeste uden datoer: hele udsagnet tages fra den ældre', () =>
    expect(leveaarForGruppe(aeldreKunDoed)).toEqual({ aar: '† 1741', kildeId: '2' }));
  it('rækkerne sorteres på id som tekst', () =>
    expect(leveaarForGruppe([R('1'), R('9', { foedt: '1700' }), R('10', { foedt: '1701' })]).kildeId).toBe('10'));
  it('uden en eneste dato er den kanoniske kilden, og årene er tomme', () =>
    expect(leveaarForGruppe([R('2'), R('1')])).toEqual({ aar: '', kildeId: '2' }));
});

describe('årene fra den nyeste bog, der har dem (R39-20)', () => {
  const egen = R('1', { foedt: '1901', udgaveAar: 1948 });
  const nyere = (o: Partial<LivsRaekke>) => [egen, R('2', { udgaveAar: 2018, ...o })];
  it('en nyere bogs fødsel eller død går forud for den forreste posts', () => {
    expect(leveaarForGruppe(nyere({ foedt: '1901', doed: '1999' }))).toEqual({ aar: '* 1901 † 1999', kildeId: '2' });
    expect(datoRaekke(nyere({ doed: '1999' }))).toBe('2');
  });
  it('et floruit eller ingen datoer i den nyere bog ændrer intet', () => {
    for (const o of [{}, { floruit: '1930' }]) {
      expect(leveaarForGruppe(nyere(o)).kildeId).toBe('1');
      expect(datoRaekke(nyere(o))).toBe('1');
    }
  });
  it('en ældre eller ukendt bog overhaler ikke den forreste', () => {
    expect(leveaarForGruppe([R('1', { foedt: '1901', udgaveAar: 2018 }), R('2', { doed: '1999', udgaveAar: 1948 })]).kildeId).toBe('1');
    expect(leveaarForGruppe(nyere({ doed: '1999', udgaveAar: null })).kildeId).toBe('1');
  });
  it('mangler den nyeste forreste selv datoer, lægges en ny dato stadig på den', () =>
    expect(datoRaekke([R('1', { udgaveAar: 2018 }), R('2', { doed: '1741', udgaveAar: 1939 })])).toBe('1'));
  it('læsersiden vælger den samme post', () => {
    const P = (id: string, foedt: string | null, doed: string | null): AppPerson =>
      ({ id, name: 'Anna Opdigtet', ...livsdatoFelter(foedt, doed), years: '', title: '', bio: '', privat: false }) as AppPerson;
    const fold = (aar?: Record<string, number>) => collapseSameAs({ persons: [P('1', '1901', null), P('2', null, '1999')], unions: [], parentChild: [] },
      [{ alias: '2', canonical: '1' }], new Map(), undefined, aar).db.persons[0].years;
    expect(fold({ 1: 1948, 2: 2018 })).toBe('† 1999');
    expect(fold()).toBe('* 1901');
  });
});

describe('et årti i en sammenfoldet persons leveår', () => {
  it('forbliver et årti', () => {
    const raekker = [R('1', { doed: "† formentlig i 1550'erne" }), R('2', {})];
    expect(leveaarForGruppe(raekker).aar).toBe("† formentlig 1550'erne");
  });
});

describe('leveaarVirkning', () => {
  it('fødsel på den nyeste fjerner den ældres dødsår', () =>
    expect(leveaarVirkning(aeldreKunDoed, { id: '1', felt: 'foedsel', vaerdi: '1702' }))
      .toEqual({ foer: '† 1741', efter: '* 1702', aendret: true, mistet: ['doed'] }));
  it('en dateret begravelse på den nyeste fjerner også den ældres dødsår', () =>
    expect(leveaarVirkning(aeldreKunDoed, { id: '1', felt: 'anden-dato', slags: 'opret', min: '1747-01-01', max: '1747-12-31' }))
      .toEqual({ foer: '† 1741', efter: 'Nævnes 1747', aendret: true, mistet: ['doed'] }));
  it('fødsel fjerner floruit', () =>
    expect(leveaarVirkning([R('1', { floruit: '1730–1747' })], { id: '1', felt: 'foedsel', vaerdi: '1702' }).mistet)
      .toEqual(['floruit']));
  it('en ny dato udvider det gamle floruit', () =>
    expect(leveaarVirkning([R('1', { floruit: '1730–1747' })],
      { id: '1', felt: 'anden-dato', slags: 'opret', min: '1750-01-01', max: null }))
      .toMatchObject({ efter: 'Nævnes 1730–1750', aendret: true, mistet: [] }));
  it('en ny dato uden grænser ændrer intet', () =>
    expect(leveaarVirkning(aeldreKunDoed, { id: '1', felt: 'anden-dato', slags: 'opret', min: null, max: null }))
      .toMatchObject({ efter: '† 1741', aendret: false, mistet: [] }));
  it.each([
    ['uden min, oven på et floruit', '1730–1747', null, '1750-12-31', 'Nævnes 1730–1750'],
    ['uden min, på en tom række', null, null, '1750-12-31', 'Nævnes 1750'],
    ['ombyttede grænser', null, '1750-01-01', '1720-12-31', 'Nævnes 1720–1750'],
    ['ombyttede grænser, oven på et floruit', '1730', '1750-01-01', '1720-12-31', 'Nævnes 1720–1750'],
  ])('ny dato %s', (_navn, floruit, min, max, efter) =>
    expect(leveaarVirkning([R('1', { floruit })], { id: '1', felt: 'anden-dato', slags: 'opret', min, max }).efter).toBe(efter));
  it('en rettet begravelse på en række med floruit kan ikke forudsiges', () =>
    expect(leveaarVirkning([R('1', { floruit: '1747' })],
      { id: '1', felt: 'anden-dato', slags: 'ret', min: '1748-01-01', max: '1748-12-31' }))
      .toEqual({ foer: 'Nævnes 1747', efter: null, aendret: 'maaske', mistet: [] }));
  it('en rettet begravelse på en ældre række, der ikke bruges, ændrer intet', () =>
    expect(leveaarVirkning([R('1', { foedt: '1702' }), R('2', { floruit: '1747' })],
      { id: '2', felt: 'anden-dato', slags: 'ret', min: '1748-01-01', max: '1748-12-31' }).aendret).toBe(false));
  it('død på den nyeste erstatter den ældres uden tab', () =>
    expect(leveaarVirkning(aeldreKunDoed, { id: '1', felt: 'doed', vaerdi: '1747' })).toMatchObject({ aendret: true, mistet: [] }));
  it('to rækker, kun dagen ændres: leveårene er de samme', () =>
    expect(leveaarVirkning([R('1', { foedt: '1702', doed: '1747' }), R('2')], { id: '1', felt: 'doed', vaerdi: '3. maj 1747' }))
      .toEqual({ foer: '* 1702 † 1747', efter: '* 1702 † 1747', aendret: false, mistet: [] }));
  it('én række, kun dagen ændres: læserne ser hele datoen', () =>
    expect(leveaarVirkning([R('1', { foedt: '2. marts 1702', doed: '1. maj 1747' })], { id: '1', felt: 'doed', vaerdi: '3. maj 1747' }))
      .toEqual({
        foer: '* 2. marts 1702 † 1. maj 1747', efter: '* 2. marts 1702 † 3. maj 1747', aendret: true, mistet: [],
      }));
  it('to rækker: fødsel fjerner floruit', () =>
    expect(leveaarVirkning([R('1', { floruit: '1747' }), R('2')], { id: '1', felt: 'foedsel', vaerdi: '2. marts 1702' }))
      .toEqual({ foer: 'Nævnes 1747', efter: '* 1702', aendret: true, mistet: ['floruit'] }));
});

describe('samme år som collapseSameAs', () => {
  // Rækkerne gives i tallenes orden; som tekst kommer »10« før »9«, så det er 10's år, læserne ser.
  it('gruppe med id 1, 9 og 10', () => {
    const raekker = [R('1'), R('9', { foedt: '2. marts 1709' }), R('10', { doed: '3. maj 1770' })];
    const persons: AppPerson[] = raekker.map((r) => ({
      id: r.id, name: 'Eksempel ' + r.id, ...livsdatoFelter(r.foedt, r.doed), floruit: r.floruit,
      years: fmtVisningsAar(r.foedt, r.doed, r.floruit), title: '', bio: '', privat: false,
    }));
    const kanter = [{ alias: '9', canonical: '1' }, { alias: '10', canonical: '1' }];
    const { db } = collapseSameAs({ persons, unions: [], parentChild: [] }, kanter, new Map());
    expect(db.persons.map((p) => [p.id, p.years])).toEqual([['1', '† 1770']]);
    expect(leveaarForGruppe(raekker)).toEqual({ aar: '† 1770', kildeId: '10' });
  });
});

describe('én række vises som i loaderen', () => {
  it.each([
    ['fødsel', { foedt: '2 Marts 1702' }, '* 2. marts 1702'],
    ['død', { doed: '† efter 3. maj 1747' }, '† efter 3. maj 1747'],
    ['begge', { foedt: '2. marts 1702', doed: '3. maj 1747' }, '* 2. marts 1702 † 3. maj 1747'],
    ['floruit', { floruit: '1730–1747' }, 'Nævnes 1730–1747'],
  ])('%s', (_navn, felter, aar) => {
    const r = R('1', felter);
    expect(leveaarForGruppe([r])).toEqual({ aar, kildeId: '1' });
    expect(aar).toBe(fmtVisningsAar(r.foedt, r.doed, r.floruit));
  });
});

// De målte sager fra databasen: forudsigelsen før skrivningen skal ramme det, læserne faktisk ser bagefter.
type Tilstand = {
  personer: { id: number; visning_foedt: string | null; visning_doed: string | null; visning_floruit: string | null }[];
  facts: {
    person_id: number; fact_id: number; assertion_id: number; faktatype: string; date_min: string | null; date_max: string | null;
  }[];
};
type Sag = { sag: string; foer: Tilstand; efter: Tilstand };
const sager: Sag[] = maalt;

describe('leveaarVirkning mod de målte sager', () => {
  const raekker = (personer: Tilstand['personer']): LivsRaekke[] =>
    personer.map((p) => ({ id: String(p.id), foedt: p.visning_foedt, doed: p.visning_doed, floruit: p.visning_floruit }));
  const sag = (navn: string): Sag => {
    const s = sager.find((x) => x.sag === navn);
    if (!s) throw new Error('ukendt sag ' + navn);
    return s;
  };

  // Ændringen udledes af efter-tilstanden: det viste fødsels- eller dødsfelt, der er skiftet (også rettet på stedet).
  const nyLivsdato = (s: Sag): NyDato => {
    const fundne: NyDato[] = [];
    const foer = raekker(s.foer.personer);
    for (const efter of raekker(s.efter.personer)) {
      const gammel = foer.find((r) => r.id === efter.id)!;
      if (efter.foedt !== gammel.foedt) fundne.push({ id: efter.id, felt: 'foedsel', vaerdi: efter.foedt! });
      if (efter.doed !== gammel.doed) fundne.push({ id: efter.id, felt: 'doed', vaerdi: efter.doed! });
    }
    // »Tilføj fødsel« og de øvrige sager ændrer præcis ét felt.
    expect(fundne).toHaveLength(1);
    return fundne[0];
  };

  const nyAndenDato = (s: Sag): NyDato => {
    const kendte = new Set(s.foer.facts.map((f) => f.assertion_id));
    const nye = s.efter.facts.filter((f) => !kendte.has(f.assertion_id) && f.faktatype === 'begravelse');
    expect(nye).toHaveLength(1);
    const [f] = nye;
    const slags = s.foer.facts.some((g) => g.fact_id === f.fact_id) ? 'ret' : 'opret';
    return { id: String(f.person_id), felt: 'anden-dato', slags, min: f.date_min, max: f.date_max };
  };

  // Leveårene står ordret, så en fejl i formateringen ikke kan ramme både forudsigelsen og facit.
  const tjek = (navn: string, ny: NyDato, foer: string, efter: string) => {
    expect(leveaarVirkning(raekker(sag(navn).foer.personer), ny)).toMatchObject({ foer, efter });
    expect(leveaarForGruppe(raekker(sag(navn).efter.personer)).aar).toBe(efter);
  };

  const fuld = '* 2. marts 1801 † 3. maj 1870';
  it.each([
    ['laest_forkert_doed', fuld, '* 2. marts 1801 † 8. maj 1870'],
    ['laest_forkert_begge', '† 1860', '† 1860'],
    ['bedre_doed_begge', '† 1860', '† 1860'],
    ['bedre_doed', fuld, '* 2. marts 1801 † 4. maj 1870'],
    ['bedre_to_gange', fuld, '* 2. marts 1801 † 5. maj 1870'],
    ['bedre_to_gange_erstat', fuld, '* 2. marts 1801 † 5. maj 1870'],
    ['tilfoej_foedsel_fjerner_floruit', 'Nævnes 1701', '* 1. jan. 1650'],
    ['tilfoej_doed_kun_i_aeldre', '† 1755', '† 1755'],
    ['tilfoej_foedsel_aeldre_har_doed', '† 1755', '* 1690'],
    ['tilfoej_efter_tilbagetrukket', '* 2. marts 1801', '* 2. marts 1801 † 6. maj 1870'],
  ])('%s', (navn, foer, efter) => tjek(navn, nyLivsdato(sag(navn)), foer, efter));

  it.each([
    ['tilfoej_begravelse_aeldre_har_doed', '† 1755', 'Nævnes 1755'],
    ['bedre_begravelse', fuld, fuld],
  ])('%s', (navn, foer, efter) => tjek(navn, nyAndenDato(sag(navn)), foer, efter));

  it('bedre_begravelse_floruit kan ikke forudsiges', () => {
    const s = sag('bedre_begravelse_floruit');
    expect(leveaarVirkning(raekker(s.foer.personer), nyAndenDato(s)))
      .toEqual({ foer: 'Nævnes 1701', efter: null, aendret: 'maaske', mistet: [] });
    expect(leveaarForGruppe(raekker(s.efter.personer)).aar).toBe('Nævnes 1703');
  });
});
