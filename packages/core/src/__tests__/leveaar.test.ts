import { describe, expect, it } from 'vitest';
import { fmtVisningsAar } from '../fields';
import { leveaarForGruppe, leveaarVirkning } from '../leveaar';
import type { LivsRaekke, NyDato } from '../leveaar';
import sager from './fixtures/laeservirkning.json';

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
describe('leveaarVirkning mod de målte sager', () => {
  type Sag = (typeof sager)[number];
  const raekker = (personer: Sag['foer']['personer']): LivsRaekke[] =>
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

  const tjek = (navn: string, ny: NyDato) =>
    expect(leveaarVirkning(raekker(sag(navn).foer.personer), ny).efter)
      .toBe(leveaarForGruppe(raekker(sag(navn).efter.personer)).aar);

  it.each([
    'laest_forkert_doed',
    'laest_forkert_begge',
    'bedre_doed_begge',
    'bedre_doed',
    'bedre_to_gange',
    'tilfoej_foedsel_fjerner_floruit',
    'tilfoej_doed_kun_i_aeldre',
    'tilfoej_foedsel_aeldre_har_doed',
    'tilfoej_efter_tilbagetrukket',
  ])('%s', (navn) => tjek(navn, nyLivsdato(sag(navn))));

  it.each(['tilfoej_begravelse_aeldre_har_doed', 'bedre_begravelse'])('%s', (navn) => tjek(navn, nyAndenDato(sag(navn))));

  it('bedre_begravelse_floruit kan ikke forudsiges', () => {
    const s = sag('bedre_begravelse_floruit');
    expect(leveaarVirkning(raekker(s.foer.personer), nyAndenDato(s)).aendret).toBe('maaske');
  });
});
