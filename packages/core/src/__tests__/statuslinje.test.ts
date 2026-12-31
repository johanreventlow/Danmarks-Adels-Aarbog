import { describe, expect, it } from 'vitest';
import { buildModel } from '../buildModel';
import { lineageContextKey } from '../lineage';
import { byggStatuslinje, egenAdelstitel, traeTitel } from '../statuslinje';
import { foedtISlaegten } from '../slaegtsregister';
import type { AppPerson, Koen, Lineage, Model } from '../types';

const k = (lineageId: string) => lineageContextKey({ slaegtId: '1', lineageId });
const k4 = k('4');
const k5 = k('5');
const k7 = k('7');

const p = (id: string, koen: Koen, title = ''): AppPerson => ({
  id, name: id, born: null, died: null, years: '', title, bio: '', privat: false, koen,
});

const persons: AppPerson[] = [
  p('v44', 'mand', 'Greve'), p('iv1', 'mand', 'Greve'), p('datter', 'kvinde', 'Komtesse'),
  p('friherre', 'mand', 'Friherre'), p('utitlet', 'mand'), p('stifter', 'mand', 'Greve'),
  p('ingen', 'mand'),
  // Beke: født komtesse, ingift, gift med lensgreve i V
  p('beke', 'kvinde', 'Komtesse'), p('lensgreveV', 'mand', 'Lensgreve'),
  p('ingiftUdenTitel', 'kvinde'), p('greveIV', 'mand', 'Greve'),
  p('komtesseGiftBorgerlig', 'kvinde', 'Komtesse'), p('borgerlig', 'mand'),
  p('k', 'kvinde'), p('greveV', 'mand', 'Greve'), p('lensgreveV2', 'mand', 'Lensgreve'),
  p('fodtGift', 'kvinde', 'Komtesse'), p('greveAnden', 'mand', 'Greve'),
  p('mandUdenLinje', 'mand', 'Greve'), p('gift2', 'kvinde'),
  p('egen', 'kvinde', 'Grevinde'), p('greveE', 'mand', 'Greve'),
  // Conrads datter: grevinde i egen ret (født i V), gift med en greve af V og med en friherre
  p('egenRet', 'kvinde', 'Grevinde'), p('greveV3', 'mand', 'Greve'),
  p('egenRet2', 'kvinde', 'Grevinde'), p('friherreF', 'mand', 'Friherre'),
  // Fødenavn: ingifte med titel
  p('rigsE', 'kvinde', 'Rigsgrevinde'), p('greveR', 'mand', 'Greve'),
  p('grevindeT', 'kvinde', 'Grevinde'), p('greveT', 'mand', 'Greve'),
  p('komtesseP', 'kvinde', 'Komtesse'), p('rigsgreveP', 'mand', 'Rigsgreve'),
  p('komtesseQ', 'kvinde', 'Komtesse'), p('rigsgreveQ', 'mand', 'Rigsgreve'),
  p('fodtFriherreinde', 'kvinde', 'Friherreinde'),
  // Person 526-mønstret: født friherreinde, gift tre gange; første mand uden titel
  p('tre', 'kvinde', 'Friherreinde'), p('treU', 'mand'),
  // Person 409-mønstret: samme greve fra to udgaver uden samme_som (to rækker, samme leveår)
  { ...p('dobbelt', 'kvinde', 'Komtesse') }, { ...p('greveA', 'mand', 'Greve'), born: 1864, died: 1906 }, { ...p('greveB', 'mand', 'Greve'), born: 1864, died: 1906 },
];

const unions = [
  { id: 'f1', p1: 'lensgreveV', p2: 'beke', p2_name: null, year: null },
  { id: 'f2', p1: 'greveIV', p2: 'ingiftUdenTitel', p2_name: null, year: null },
  { id: 'f3', p1: 'borgerlig', p2: 'komtesseGiftBorgerlig', p2_name: null, year: null },
  { id: 'f4', p1: 'greveV', p2: 'k', p2_name: null, year: null },
  { id: 'f5', p1: 'lensgreveV2', p2: 'k', p2_name: null, year: null },
  { id: 'f6', p1: 'greveAnden', p2: 'fodtGift', p2_name: null, year: null },
  { id: 'f7', p1: 'mandUdenLinje', p2: 'gift2', p2_name: null, year: null },
  { id: 'f8', p1: 'greveE', p2: 'egen', p2_name: null, year: null },
  { id: 'f9', p1: 'greveV3', p2: 'egenRet', p2_name: null, year: null },
  { id: 'f10', p1: 'friherreF', p2: 'egenRet2', p2_name: null, year: null },
  { id: 'f11', p1: 'greveR', p2: 'rigsE', p2_name: null, year: null },
  { id: 'f12', p1: 'greveT', p2: 'grevindeT', p2_name: null, year: null },
  { id: 'f13', p1: 'rigsgreveP', p2: 'komtesseP', p2_name: null, year: null },
  { id: 'f14', p1: 'rigsgreveQ', p2: 'komtesseQ', p2_name: null, year: null },
  { id: 'f15', p1: 'treU', p2: 'tre', p2_name: null, year: null },
  { id: 'f16', p1: 'greveAnden', p2: 'tre', p2_name: null, year: null },
  { id: 'f17', p1: 'greveV', p2: 'tre', p2_name: null, year: null },
  { id: 'f18', p1: 'greveA', p2: 'dobbelt', p2_name: null, year: null },
  { id: 'f19', p1: 'greveB', p2: 'dobbelt', p2_name: null, year: null },
];

const lineage: Lineage = {
  byPerson: {
    v44: [k5], iv1: [k4], datter: [k5], friherre: [k7], utitlet: [k5], stifter: [k5],
    lensgreveV: [k5], greveIV: [k4], greveV: [k5], lensgreveV2: [k5], greveAnden: [k7],
    greveE: [k5], greveR: [k5], greveT: [k5], komtesseP: [k5], komtesseQ: [k5], fodtGift: [k5], egenRet: [k5], greveV3: [k5], egenRet2: [k5], friherreF: [k7], fodtFriherreinde: [k7], tre: [k5], dobbelt: [k5], greveA: [k5], greveB: [k5], mandUdenLinje: ['legacy-source:1:V'],
  },
  list: [
    { linje: k4, count: 1, headId: '298', navn: 'IV' },
    { linje: k5, count: 3, headId: 'stifter', navn: 'V' },
    { linje: k7, count: 1, headId: '999', navn: 'VII' },
  ],
  navn: {},
};

const m: Model = {
  ...buildModel({ persons, unions, parentChild: [] }),
  lineage,
  adelsnavne: { '4': 'de Reventlou', '5': 'af Reventlow' },
  slaegtsnavn: 'Reventlow',
  foedenavne: { rigsE: 'von Probstein', grevindeT: 'Testrup', rigsgreveP: 'von Probstein', fodtFriherreinde: 'Prøvehus' },
  skilsmisser: {},
};

describe('foedtISlaegten', () => {
  it('sand for personer i en slægtslinje, falsk for ingifte og tekniske linjer', () => {
    expect(foedtISlaegten(m, 'datter')).toBe(true);
    expect(foedtISlaegten(m, 'grevindeT')).toBe(false);
    expect(foedtISlaegten(m, 'mandUdenLinje')).toBe(false);
    expect(foedtISlaegten(m, 'findesIkke')).toBe(false);
  });
});

describe('byggStatuslinje', () => {
  it('hof-del + egen titel + linjens adelsnavn', () => {
    expect(byggStatuslinje(m, 'v44', ['Kammerherre'])).toBe('Kammerherre, greve af Reventlow');
    expect(byggStatuslinje(m, 'iv1', [])).toBe('Greve de Reventlou');
    expect(byggStatuslinje(m, 'datter', null)).toBe('Komtesse af Reventlow');
  });
  it('linje uden regel: titlen alene; uden titel: hoftitlen alene; intet: null', () => {
    expect(byggStatuslinje(m, 'friherre', null)).toBe('Friherre');
    expect(byggStatuslinje(m, 'utitlet', ['Kammerherre'])).toBe('Kammerherre');
    expect(byggStatuslinje(m, 'ingen', [])).toBeNull();
  });
  it('linjens stifter: ingen partikel', () => {
    expect(byggStatuslinje(m, 'stifter', null)).toBe('Greve');
  });
  it('gift-del: komtesse gift lensgreve; ingift uden titel; ingen hof for kvinder', () => {
    expect(byggStatuslinje(m, 'beke', ['dekanesse'])).toBe('Komtesse, gift lensgrevinde af Reventlow');
    expect(byggStatuslinje(m, 'datter', ['Kammerherre'])).toBe('Komtesse af Reventlow');
    expect(byggStatuslinje(m, 'ingiftUdenTitel', null)).toBe('Gift grevinde de Reventlou');
    expect(byggStatuslinje(m, 'komtesseGiftBorgerlig', null)).toBe('Komtesse');
  });
  it('mand uden regel men med linje: slægtsnavnet uden partikel; fødselsadelsnavn bevares', () => {
    expect(byggStatuslinje(m, 'fodtGift', null)).toBe('Komtesse af Reventlow, gift grevinde Reventlow');
  });
  it('født i en linje uden regel: aldrig fødenavn, selv om hun har et', () => {
    expect(byggStatuslinje(m, 'fodtFriherreinde', null)).toBe('Friherreinde');
  });
  it('mand uden ikke-teknisk linje og uden regel: ingen gift-del', () => {
    expect(byggStatuslinje(m, 'gift2', null)).toBeNull();
  });
  it('skilt og ukendt skilsmisse giver ingen gift-del (fail-closed)', () => {
    const mSkilt: Model = { ...m, skilsmisser: { '1': { dateMin: null, dateMax: null } } };
    expect(byggStatuslinje(mSkilt, 'beke', null)).toBe('Komtesse');
    expect(byggStatuslinje({ ...m, skilsmisser: null }, 'beke', null)).toBe('Komtesse');
    expect(byggStatuslinje({ ...m, skilsmisser: undefined }, 'beke', null)).toBe('Komtesse');
  });
  it('flere ægteskaber: alle med bogens ordenstal (projektejeren 29/11)', () => {
    expect(byggStatuslinje(m, 'k', null)).toBe('Gift 1° grevinde af Reventlow, 2° lensgrevinde af Reventlow');
  });
  it('samme mand fra to udgaver (samme leveår) er ét ægteskab uden ordenstal', () => {
    expect(byggStatuslinje(m, 'dobbelt', null)).toBe('Komtesse af Reventlow, gift grevinde af Reventlow');
  });
  it('et ægteskab uden titel beholder sit nummer, men vises ikke', () => {
    expect(byggStatuslinje(m, 'tre', null)).toBe('Friherreinde af Reventlow, gift 2° grevinde Reventlow, 3° grevinde af Reventlow');
  });
  it('en skilt lensgreve tæller ikke; den gældende greve gør', () => {
    const mSkilt: Model = { ...m, skilsmisser: { '5': { dateMin: null, dateMax: null } } };
    expect(byggStatuslinje(mSkilt, 'k', null)).toBe('Gift grevinde af Reventlow');
  });
  it('en mand får ingen gift-del, og hof-delen kræver mand og hentede detaljer', () => {
    expect(byggStatuslinje(m, 'lensgreveV', ['Kammerherre'])).toBe('Kammerherre, lensgreve af Reventlow');
    expect(byggStatuslinje(m, 'v44', null)).toBe('Greve af Reventlow');
  });
});

describe('egenAdelstitel og traeTitel', () => {
  it('titlen følger navnet: fødselstitlen, ikke ægteskabstitlen', () => {
    expect(egenAdelstitel(m, 'beke')).toBe('Komtesse');
    expect(traeTitel(m, 'beke')).toBe('Komtesse');
    expect(traeTitel(m, 'v44')).toBe('Greve');
  });
  it('ingen adelstitel (hof- eller tom titel) → null', () => {
    const m2 = { ...m, byId: { ...m.byId, utitlet: { ...m.byId.utitlet, title: 'Kammerherre' } } };
    expect(egenAdelstitel(m2, 'utitlet')).toBeNull();
    expect(traeTitel(m, 'ingen')).toBeNull();
  });
  it('en kvindes titel er altid hendes egen, også lig mandens feminiserede titel', () => {
    expect(egenAdelstitel(m, 'egen')).toBe('Grevinde');
    expect(byggStatuslinje(m, 'egen', null)).toBe('Grevinde, gift grevinde af Reventlow');
  });
  it('ingift med fødenavn: titel + fødenavn, gift-del beholdes', () => {
    expect(byggStatuslinje(m, 'rigsE', null)).toBe('Rigsgrevinde von Probstein, gift grevinde af Reventlow');
    expect(traeTitel(m, 'rigsE')).toBe('Rigsgrevinde');
    expect(byggStatuslinje(m, 'grevindeT', null)).toBe('Grevinde Testrup, gift grevinde af Reventlow');
    expect(traeTitel(m, 'grevindeT')).toBe('Grevinde');
  });
  it('mandens fødenavn bruges i gift-delen; uden fødenavn ingen gift-del', () => {
    expect(byggStatuslinje(m, 'komtesseP', null)).toBe('Komtesse af Reventlow, gift rigsgrevinde von Probstein');
    expect(byggStatuslinje(m, 'komtesseQ', null)).toBe('Komtesse af Reventlow');
  });
  it('ingift mand: titel + fødenavn; uden fødenavn kun titlen', () => {
    expect(byggStatuslinje(m, 'rigsgreveP', null)).toBe('Rigsgreve von Probstein');
    expect(byggStatuslinje(m, 'rigsgreveQ', null)).toBe('Rigsgreve');
  });
  it('født i slægten: grevinde i egen ret beholder titlen, også gift med en greve', () => {
    expect(egenAdelstitel(m, 'egenRet')).toBe('Grevinde');
    expect(traeTitel(m, 'egenRet')).toBe('Grevinde');
    // gift-delen gentager egen del → udelades
    expect(byggStatuslinje(m, 'egenRet', null)).toBe('Grevinde af Reventlow');
    // gift med en friherre: egen titel + gift-del
    expect(byggStatuslinje(m, 'egenRet2', null)).toBe('Grevinde af Reventlow, gift friherreinde Reventlow');
  });
  it('mand af en anden slægt uden regel: hans slægts navn, aldrig konens (R39-18)', () => {
    const toSlaegter = { ...m, slaegtsnavne: { '1': 'Reventlow', '2': 'Ask' },
      lineage: { ...lineage, byPerson: { ...lineage.byPerson, greveAnden: [lineageContextKey({ slaegtId: '2', lineageId: '20' })] } } };
    expect(byggStatuslinje(toSlaegter, 'fodtGift', null)).toBe('Komtesse af Reventlow, gift grevinde Ask');
  });
  it('bogens stavning bevares', () => {
    const m2 = { ...m, byId: { ...m.byId, datter: { ...m.byId.datter, title: 'Comtesse' } } };
    expect(traeTitel(m2, 'datter')).toBe('Comtesse');
    expect(byggStatuslinje(m2, 'datter', null)).toBe('Comtesse af Reventlow');
  });
});
