import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { HISTORIK_FELTNAVN, HISTORIK_HANDLINGER, HISTORIK_TEKSTHAENDELSER, historikLinje, historikTekst } from '../historikTekst';
import { fortrydValg, HANDLINGER_MED_FORTRYD, HANDLINGER_UDEN_FORTRYD, type HistorikLinje, type HistorikSaet } from '../fortrydelse';

const ROD = fileURLToPath(new URL('../../../../', import.meta.url));

const l = (
  slags: string, op: HistorikLinje['op'], om: string | null, modpart: string | null, felt: string, foer: string | null, efter: string | null,
): HistorikLinje => ({ slags, op: op, om, modpart, felt, foer, efter });

const TABEL: Array<[HistorikLinje, string]> = [
  [l('oplysning', 'UPDATE', 'død', null, 'død', '1760', '1761'), 'Rettede død: 1760 → 1761'],
  [l('oplysning', 'INSERT', 'titel', null, 'titel', null, 'kammerherre (1760)'), 'Tilføjede titel: kammerherre (1760)'],
  [l('oplysning', 'DELETE', 'død', null, 'død', '1760', null), 'Slettede død: 1760'],
  [l('oplysning', 'UPDATE', 'død', null, 'død', '1760', '1760'), 'Rettede død: 1760 (vises ens før og efter)'],
  [l('oplysning', 'UPDATE', 'død', null, 'død', '1760', null), 'Rettede død (var 1760)'],
  [l('oplysning', 'UPDATE', 'død', null, 'tekst', null, null), 'Rettede død: tekst ændret'],
  [l('oplysning', 'UPDATE', null, null, 'tekst', null, null), 'Rettede en oplysning: tekst ændret'],
  [l('oplysning', 'UPDATE', 'død', null, 'status', 'åben', 'afklaret'), 'Rettede død, status: åben → afklaret'],
  [l('relation', 'DELETE', 'ejer', 'Eksempelgård', 'ejer', null, null), 'Slettede forbindelse: Eksempelgård, ejer'],
  [l('relation', 'INSERT', 'ejer', 'en slettet post', 'ejer', null, null), 'Tilføjede forbindelse: en slettet post, ejer'],
  [l('relation', 'UPDATE', null, null, 'konfidens', 'sikker', 'formodet'), 'Rettede forbindelse, sikkerhed: sikker → formodet'],
  [
    l('familie', 'INSERT', 'barn', 'Anna Eksempel og Bent Eksempel', 'barn', null, null),
    'Tilføjede familieforbindelse: Anna Eksempel og Bent Eksempel, barn',
  ],
  [l('person', 'UPDATE', null, null, 'privat', 'false', 'true'), 'Rettede privat: nej → ja'],
  [l('person', 'UPDATE', null, null, 'staged', 'true', 'false'), 'Publicerede personen'],
  [l('oplysning', 'UPDATE', 'død', null, 'dato', '1760', '1761'), 'Rettede død, dato: 1760 → 1761'],
  [l('sted', 'UPDATE', null, null, 'lat', '55.1', '55.2'), 'Flyttede punktet på kortet'],
  [l('tekst', 'UPDATE', null, null, 'tekst', null, null), 'Tekst ændret'],
  [l('noget_nyt', 'UPDATE', null, null, 'et_felt', 'a', 'b'), 'Ændring'],
  [l('gods', 'UPDATE', null, null, 'et_felt', 'a', 'b'), 'Ændring af gods'],
];

const EF = 'Anna Eksempel og Bent Eksempel';

const RETTELSER: Array<[HistorikLinje, string]> = [
  // »tekst ændret« er kun rigtigt ved UPDATE.
  [l('oplysning', 'DELETE', 'titel', null, 'tekst', null, null), 'Slettede titel'],
  [l('oplysning', 'INSERT', 'titel', null, 'tekst', null, null), 'Tilføjede titel'],
  [l('vaaben', 'DELETE', null, null, 'tekst', null, null), 'Slettede våben'],
  [l('tekst', 'DELETE', null, null, 'tekst', null, null), 'Tekst slettet'],
  [l('tekst', 'INSERT', null, null, 'tekst', null, null), 'Tekst tilføjet'],
  [l('relation', 'UPDATE', 'ejer', 'Eksempelgård', 'tekst', null, null), 'Rettede forbindelse (Eksempelgård, ejer): tekst ændret'],
  // Selve forbindelsen rettet.
  [l('relation', 'UPDATE', 'ejer', 'Eksempelgård', 'ejer', '1700', '1710'), 'Rettede forbindelse (Eksempelgård, ejer): 1700 → 1710'],
  [l('relation', 'UPDATE', 'ejer', 'Eksempelgård', 'ejer', '1700', '1700'), 'Rettede forbindelse (Eksempelgård, ejer): 1700 (vises ens før og efter)'],
  [
    l('relation', 'UPDATE', 'ejer', 'Eksempelholm', 'ejer', 'Eksempelgård', 'Eksempelholm'),
    'Rettede forbindelse (ejer): Eksempelgård → Eksempelholm',
  ],
  [l('relation', 'UPDATE', 'ejer', 'Eva Eksempel', 'ejer', 'Eva Eksempel', null), 'Rettede forbindelse (ejer): var Eva Eksempel'],
  [l('relation', 'UPDATE', 'ejer', 'Eva Eksempel', 'ejer', null, 'Eva Eksempel'), 'Rettede forbindelse (ejer): nu Eva Eksempel'],
  [l('relation', 'UPDATE', 'ejer', 'Eksempelgård', 'ejer', null, null), 'Rettede forbindelse (Eksempelgård, ejer)'],
  [l('familie', 'UPDATE', 'barn', EF, 'barn', null, null), `Rettede familieforbindelse (${EF}, barn)`],
  // Oprettet/slettet forbindelse: værdien vises, når den ikke er modparten.
  [l('relation', 'INSERT', 'ejer', 'Eksempelgård', 'ejer', null, '1710'), 'Tilføjede forbindelse: Eksempelgård, ejer (1710)'],
  [l('relation', 'DELETE', 'ejer', 'Eksempelgård', 'ejer', '1710', null), 'Slettede forbindelse: Eksempelgård, ejer (1710)'],
  // Kolonnefelt ved oprettelse og sletning: værdien alene.
  [l('gods', 'INSERT', null, null, 'navn', null, 'Eksempelgård'), 'Tilføjede gods: Eksempelgård'],
  [l('kilde', 'INSERT', null, null, 'titel', null, 'Eksempelbog'), 'Tilføjede kilde: Eksempelbog'],
  [l('gods', 'DELETE', null, null, 'navn', 'Eksempelgård', null), 'Slettede gods: Eksempelgård'],
  [l('gods', 'UPDATE', null, null, 'navn', 'Eksempelgård', 'Eksempelholm'), 'Rettede gods, navn: Eksempelgård → Eksempelholm'],
  [l('person', 'INSERT', null, null, 'levende', null, 'true'), 'Tilføjede levende: ja'],
  [l('familie', 'INSERT', null, null, 'type', null, 'vielse'), 'Tilføjede familieforbindelse, type: vielse'],
];

// Former fra tests/sql/test-tillid-historik.sql, som fundenes tabel ikke staver ud.
const DB_FORMER: Array<[HistorikLinje, string]> = [
  [l('relation', 'INSERT', 'ejer', 'en slettet post', 'ejer', null, 'en slettet post'), 'Tilføjede forbindelse: en slettet post, ejer'],
  [l('relation', 'DELETE', 'ejer', 'en slettet post', 'ejer', 'en slettet post', null), 'Slettede forbindelse: en slettet post, ejer'],
  [l('relation', 'INSERT', null, 'Eksempelorden', 'tekst', null, null), 'Tilføjede forbindelse: Eksempelorden'],
  [l('oplysning', 'INSERT', null, null, 'tekst', null, null), 'Tilføjede en oplysning'],
  // Linjen siger ikke, om det var kilden, teksten eller posten, der blev skiftet (#842).
  [l('relation', 'UPDATE', 'ejer', 'Eva Eksempel', 'ejer', 'Eva Eksempel', 'Eva Eksempel'), 'Rettede forbindelse (ejer): Eva Eksempel (vises ens før og efter)'],
];

// #842: koder, første placering og ens værdier.
const ORDLYD: Array<[HistorikLinje, string]> = [
  [l('relation', 'INSERT', 'hører_under', 'Eksempelholm', 'hører_under', null, 'Eksempelholm'), 'Tilføjede forbindelse: Eksempelholm, tilhørsforhold'],
  [l('relation', 'DELETE', 'samme_som', 'Anna Eksempel', 'samme_som', 'Anna Eksempel', null), 'Slettede forbindelse: Anna Eksempel, samme person'],
  [l('relation', 'INSERT', 'ikke_samme_som', 'Anna Eksempel', 'ikke_samme_som', null, null), 'Tilføjede forbindelse: Anna Eksempel, ikke samme person'],
  [l('relation', 'UPDATE', 'sammenlagt_i', 'Eksempelgård', 'tekst', null, null), 'Rettede forbindelse (Eksempelgård, sammenlagt): tekst ændret'],
  [l('relation', 'UPDATE', 'hører_under', 'Eksempelholm', 'hører_under', 'Eksempelgård', 'Eksempelholm'), 'Rettede forbindelse (tilhørsforhold): Eksempelgård → Eksempelholm'],
  [l('relation', 'UPDATE', 'gren_af', null, 'rolle', 'gren_af', 'ejer'), 'Rettede forbindelse (gren), rolle: gren → ejer'],
  [l('relation', 'UPDATE', 'ejer', 'Eksempelgård', 'erhvervelsesmaade', null, 'knyttet_til_ejendom'), 'Rettede forbindelse (Eksempelgård, ejer), erhvervelsesmåde: nu knyttet til ejendom'],
  [l('familie', 'INSERT', 'adopteret_barn', 'Bent Eksempel', 'adopteret_barn', null, null), 'Tilføjede familieforbindelse: Bent Eksempel, adopteret barn'],
  [l('relation', 'INSERT', 'henviser_til', 'Anna Eksempel', 'henviser_til', null, null), 'Tilføjede forbindelse: Anna Eksempel, henvisning'],
  [l('relation', 'INSERT', 'fejlpost_af', 'Anna Eksempel', 'fejlpost_af', null, null), 'Tilføjede forbindelse: Anna Eksempel, fejlpost'],
  [l('relation', 'INSERT', 'emne_for', 'Anna Eksempel', 'emne_for', null, null), 'Tilføjede forbindelse: Anna Eksempel, emne'],
  [l('relation', 'INSERT', 'skabt_af', 'Anna Eksempel', 'skabt_af', null, null), 'Tilføjede forbindelse: Anna Eksempel, ophav'],
  [l('relation', 'INSERT', 'vaaben', 'Eksempellinjen', 'vaaben', null, null), 'Tilføjede forbindelse: Eksempellinjen, våben'],
  // En rolle uden for listen (bogens embeder) vises, som den står; også ord, som ethvert objekt kender.
  [l('relation', 'INSERT', 'constructor', 'Eksempelgård', 'constructor', null, null), 'Tilføjede forbindelse: Eksempelgård, constructor'],
  // Et navn er ikke en kode, heller ikke når det ligner en.
  [l('gods', 'INSERT', null, null, 'navn', null, 'gren_af'), 'Tilføjede gods: gren_af'],
  [l('sted', 'UPDATE', null, null, 'lat', null, '55.1'), 'Satte punktet på kortet'],
  [l('sted', 'UPDATE', null, null, 'lon', null, '10.2'), 'Satte punktet på kortet'],
  [l('sted', 'UPDATE', null, null, 'lat', '55.1', null), 'Fjernede punktet på kortet'],
  [l('gods', 'UPDATE', null, null, 'sted_id', 'Eksempelby', 'Eksempelby'), 'Rettede gods, sted: Eksempelby (vises ens før og efter)'],
  [l('gods', 'UPDATE', null, null, 'navn', 'Eksempelgård', 'Eksempelgård'), 'Rettede gods, navn: Eksempelgård (vises ens før og efter)'],
];

describe('historikLinje', () => {
  for (const [linje, tekst] of [...TABEL, ...RETTELSER, ...DB_FORMER, ...ORDLYD]) {
    it(`${linje.slags} ${linje.op} ${linje.felt}: ${tekst}`, () => expect(historikLinje(linje)).toBe(tekst));
  }

  it('en værdi afkortes aldrig', () => {
    const lang = 'x'.repeat(500);
    expect(historikLinje(l('oplysning', 'INSERT', 'titel', null, 'titel', null, lang))).toBe(`Tilføjede titel: ${lang}`);
  });
  it('ukendt faktatype giver ingen fejl', () => {
    expect(historikLinje(l('oplysning', 'INSERT', 'nyfundet', null, 'nyfundet', null, 'x'))).toBe('Tilføjede nyfundet: x');
  });
});

const saet = (p: Partial<HistorikSaet>): HistorikSaet => ({
  id: -1, tidspunkt: '2020-01-01T00:00:00Z', aktoer: 'Eksempel', operation: 'red_edit_oplysning', handling: 'red_edit_oplysning',
  reverteret_af: null, reverterer_id: null, antal_poster: 1, poster: [], linjer: [], antal_linjer: 0, tekstpublicering: [], ...p,
});
const pub = (event_type: string) => ({
  event_id: 'e', event_type, source_record_ref: null, legacy_publication_ref: null, kan_fortrydes: true, blokering: null,
});

describe('historikTekst', () => {
  it('første linje er overskrift, resten linjer', () => {
    const ls = [l('oplysning', 'UPDATE', 'død', null, 'død', '1760', '1761'), l('oplysning', 'UPDATE', 'død', null, 'status', 'åben', 'afklaret')];
    expect(historikTekst(saet({ linjer: ls, antal_linjer: 2 }))).toEqual({
      overskrift: 'Rettede død: 1760 → 1761', linjer: ['Rettede død, status: åben → afklaret'], flere: 0,
    });
  });
  it('lat og lon i samme sæt giver én linje', () => {
    const ls = [l('sted', 'UPDATE', null, null, 'lat', '1', '2'), l('sted', 'UPDATE', null, null, 'lon', '3', '4')];
    expect(historikTekst(saet({ linjer: ls, antal_linjer: 2 }))).toEqual({ overskrift: 'Flyttede punktet på kortet', linjer: [], flere: 0 });
  });
  it('en første placering giver også kun én linje', () => {
    const ls = [l('sted', 'UPDATE', null, null, 'lat', null, '2'), l('sted', 'UPDATE', null, null, 'lon', null, '4')];
    expect(historikTekst(saet({ linjer: ls, antal_linjer: 2 }))).toEqual({ overskrift: 'Satte punktet på kortet', linjer: [], flere: 0 });
  });
  it('flere = antal_linjer minus de viste', () => {
    const ls = Array.from({ length: 10 }, () => l('tekst', 'UPDATE', null, null, 'tekst', null, null));
    expect(historikTekst(saet({ linjer: ls, antal_linjer: 14 })).flere).toBe(4);
  });
  it('uden linjer: sætningen for sættet', () => {
    expect(historikTekst(saet({ handling: null })).overskrift).toBe('Samlet ændring');
    expect(historikTekst(saet({ handling: null, reverterer_id: -2 })).overskrift).toBe('Fortrydelse af en tidligere ændring');
    expect(historikTekst(saet({})).linjer).toEqual([]);
  });
});

describe('tekstpublicering', () => {
  const FORVENTET: Array<[string, string]> = [
    ['published', 'Tekst publiceret'],
    ['published_revision', 'Tekst publiceret'],
    ['withdrawn', 'Tekst taget ned'],
    ['legacy_withdrawn', 'Tekst taget ned'],
    ['reversal', 'Publicering af tekst fortrudt'],
    ['baseline', 'Ændring af tekst'],
    ['draft_created', 'Ændring af tekst'],
    ['draft_updated', 'Ændring af tekst'],
    ['draft_discarded', 'Ændring af tekst'],
    ['revalidated', 'Ændring af tekst'],
    ['legacy_migrated', 'Ændring af tekst'],
    ['noget_nyt', 'Ændring af tekst'],
  ];
  for (const [type, tekst] of FORVENTET) {
    it(`${type}: ${tekst}`, () => {
      expect(historikTekst(saet({ handling: null, tekstpublicering: [pub(type)] })).overskrift).toBe(tekst);
    });
  }
});

describe('flere teksthændelser i samme sæt (#552)', () => {
  const med = (type: string, kan_fortrydes: boolean, blokering: string | null = null) => ({ ...pub(type), event_id: type, kan_fortrydes, blokering });
  it('overskriften beskriver den hændelse, »Fortryd« gælder', () => {
    const s = saet({ handling: null, tekstpublicering: [med('withdrawn', false, 'Afløst'), med('published', true)] });
    expect(historikTekst(s).overskrift).toBe('Tekst publiceret');
    expect(fortrydValg(s)).toMatchObject({ slags: 'tekst', publicering: { event_id: 'published' } });
  });
  it('kan ingen fortrydes, vises den mest sigende, og forklaringen er dens egen', () => {
    const s = saet({ handling: null, tekstpublicering: [med('draft_updated', false, 'Kladde'), med('withdrawn', false, 'Taget ned')] });
    expect(historikTekst(s).overskrift).toBe('Tekst taget ned');
    expect(fortrydValg(s)).toEqual({ slags: 'ingen', tekst: 'Taget ned' });
  });
});

describe('et slettet sted (#746)', () => {
  const linje = (felt: string, foer: string | null) => l('sted', 'DELETE', null, null, felt, foer, null);
  const slettet = (linjer: HistorikSaet['linjer'], antal = linjer.length) =>
    historikTekst(saet({ operation: 'red_slet_sted', handling: 'red_slet_sted', linjer, antal_linjer: antal, antal_poster: 0, poster: [] }));
  // Navneformerne slettes før stedet, så de står først i sættet.
  it('stedet er overskriften, og dets navneformer kaldes ikke steder', () => {
    expect(slettet([linje('navneform', 'Eksempelmosen'), linje('navneform', 'Eksempelmoserne'), linje('navn', 'Eksempelmose')]))
      .toEqual({ overskrift: 'Slettede sted: Eksempelmose', linjer: ['Slettede navneform: Eksempelmosen', 'Slettede navneform: Eksempelmoserne'], flere: 0 });
  });
  it('er navnene skjult, gættes de ikke, og ét sted ligner ikke flere', () => {
    expect(slettet([linje('tekst', null), linje('tekst', null)])).toEqual({ overskrift: 'Slettede et sted', linjer: [], flere: 1 });
  });
  it('uden linjer og med flere, end der er hentet', () => {
    expect(slettet([])).toEqual({ overskrift: 'Slettede et sted', linjer: [], flere: 0 });
    expect(slettet([linje('navneform', 'Eksempelmosen')], 12)).toEqual({ overskrift: 'Slettede et sted', linjer: ['Slettede navneform: Eksempelmosen'], flere: 10 });
  });
});

// Rækkerne er målt på en lokal base efter red_tilfoej_embede og red_ret_embede.
describe('embeder (#552)', () => {
  const rel = (op: HistorikLinje['op'], om: string | null, modpart: string | null, felt: string, foer: string | null = null, efter: string | null = null) =>
    l('relation', op, om, modpart, felt, foer, efter);
  const vis = (handling: string, linjer: HistorikLinje[], antal = linjer.length) =>
    historikTekst(saet({ operation: handling, handling, linjer, antal_linjer: antal }));
  const O = 'Eksempelorden';

  it('tilføjet, set fra personen og fra organisationen', () => {
    expect(vis('red_tilfoej_embede', [rel('INSERT', 'ridder', O, 'ridder', null, O)]))
      .toEqual({ overskrift: 'Tilføjede embede: Eksempelorden, ridder', linjer: [], flere: 0 });
    expect(vis('red_tilfoej_embede', [rel('INSERT', 'ridder', null, 'ridder')]))
      .toEqual({ overskrift: 'Tilføjede embede: ridder', linjer: [], flere: 0 });
  });
  it('rettet rolle: linjen uden værdier, med den gamle rolle, udelades', () => {
    const linjer = [rel('UPDATE', 'ridder', O, 'ridder'), rel('UPDATE', 'kommandør', O, 'rolle', 'ridder', 'kommandør'), rel('UPDATE', 'kommandør', O, 'tekst')];
    expect(vis('red_ret_embede', linjer)).toEqual({
      overskrift: 'Rettede embede (Eksempelorden, kommandør), rolle: ridder → kommandør',
      linjer: ['Rettede embede (Eksempelorden, kommandør): tekst ændret'],
      flere: 0,
    });
  });
  it('rettet rolle med samme periode: linjen med ens periode før og efter udelades', () => {
    const linjer = [rel('UPDATE', 'Oberts', O, 'Oberts', '1705–1706', '1705–1706'), rel('UPDATE', 'Oberst', O, 'rolle', 'Oberts', 'Oberst')];
    expect(vis('red_ret_embede', linjer)).toEqual({ overskrift: 'Rettede embede (Eksempelorden, Oberst), rolle: Oberts → Oberst', linjer: [], flere: 0 });
  });
  it('kun »nævnt som«: den ene linje står', () => {
    expect(vis('red_ret_embede', [rel('UPDATE', 'kommandør', O, 'kommandør')]))
      .toEqual({ overskrift: 'Rettede embede (Eksempelorden, kommandør)', linjer: [], flere: 0 });
  });
  it('efter at embedet er fjernet, er rollen skjult, og ens linjer vises én gang', () => {
    const t = rel('UPDATE', null, O, 'tekst');
    expect(vis('red_ret_embede', [t, t, t])).toEqual({ overskrift: 'Rettede embede (Eksempelorden): tekst ændret', linjer: [], flere: 0 });
    expect(vis('red_tilfoej_embede', [rel('INSERT', null, O, 'tekst')]).overskrift).toBe('Tilføjede embede: Eksempelorden');
  });
  it('uden linjer: sætningen for sættet', () => {
    expect(vis('red_tilfoej_embede', []).overskrift).toBe('Tilføjede et embede');
    expect(vis('red_ret_embede', []).overskrift).toBe('Rettede et embede');
  });
  it('andre handlingers forbindelser hedder stadig forbindelse', () => {
    expect(vis('red_slet_relation', [rel('DELETE', null, O, 'tekst')]).overskrift).toBe('Slettede forbindelse: Eksempelorden');
  });
});

describe('en erstattet oplysning (#552)', () => {
  const vis = (om: string, felt: string, foer: string | null, efter: string | null) =>
    historikTekst(saet({ linjer: [l('oplysning', 'UPDATE', om, null, felt, foer, efter)], antal_linjer: 1 }));
  it('dato: gammel og ny værdi', () => {
    expect(vis('død', 'død', '1760', '1761')).toEqual({ overskrift: 'Rettede død: 1760 → 1761', linjer: [], flere: 0 });
  });
  it('tekst: uden den gamle, også efter endnu en erstatning', () => {
    expect(vis('titel', 'titel', null, 'anden eksempeltitel').overskrift).toBe('Rettede titel (nu anden eksempeltitel)');
    expect(vis('titel', 'tekst', null, null).overskrift).toBe('Rettede titel: tekst ændret');
  });
});

describe('publicering uden linjer i kildens historik', () => {
  const post = (id: number, type: 'person' | 'estate' = 'person') => ({ type, id, navn: 'Eksempel' });
  for (const handling of ['red_publicer_personer', 'red_publicer_udgave']) {
    it(`${handling}: antallet af person-poster står i overskriften`, () => {
      const s = saet({ handling, linjer: [], antal_linjer: 0, antal_poster: 3, poster: [post(-1), post(-2), post(-3, 'estate')] });
      expect(historikTekst(s).overskrift).toBe('Publicerede 2 personer');
    });
  }
  it('én person', () => {
    expect(historikTekst(saet({ handling: 'red_publicer_udgave', linjer: [], antal_linjer: 0, poster: [post(-1)] })).overskrift)
      .toBe('Publicerede 1 person');
  });
  it('ingen person-poster tilbage: intet tal', () => {
    expect(historikTekst(saet({ handling: 'red_publicer_udgave', linjer: [], antal_linjer: 0, poster: [] })).overskrift)
      .toBe('Publicerede personer');
  });
  it('andre handlinger uden linjer siger, hvad der blev gjort (#842)', () => {
    const uden = (handling: string) => historikTekst(saet({ handling, linjer: [], antal_linjer: 0, poster: [post(-1)] })).overskrift;
    expect(uden('red_set_koen')).toBe('Rettede en persons køn');
    expect(uden('red_set_story_kilder')).toBe('Ændrede kilderne til en historie');
    expect(uden('red_saet_portraet')).toBe('Ændrede valget af portræt');
    expect(uden('red_ny_ting')).toBe('Ændring');
  });
  it('en fortrydelse og en teksthændelse går forud for handlingen', () => {
    expect(historikTekst(saet({ handling: 'red_set_koen', reverterer_id: -2 })).overskrift).toBe('Fortrydelse af en tidligere ændring');
    expect(historikTekst(saet({ handling: 'red_upsert_narrativ', tekstpublicering: [pub('published')] })).overskrift).toBe('Tekst publiceret');
  });
});

describe('drift mod databasen', () => {
  const schema = readFileSync(path.join(ROD, 'schema.sql'), 'utf-8');
  const start = schema.indexOf('CREATE OR REPLACE FUNCTION private.historik_linjer_for(');
  const fra = schema.indexOf('WITH felter(', start);
  const til = schema.indexOf('), tekster(', fra);
  const felter = new Set([...schema.slice(fra, til).matchAll(/^\s*\('\w+',\s+(?:'\w+'|NULL),\s+'\w+',\s+'(\w+)',\s+\d+,/gm)].map((m) => m[1]));
  it('læser feltlisten', () => {
    expect(start).toBeGreaterThan(0);
    expect(felter.size).toBeGreaterThan(20);
  });
  it('hver teksthændelse i CHECK-listen har en sætning', () => {
    const check = schema.match(/CONSTRAINT narrative_publication_event_event_type_check CHECK \(\s*event_type IN \(([^)]*)\)/);
    const typer = [...(check?.[1] ?? '').matchAll(/'(\w+)'/g)].map((m) => m[1]);
    expect(typer).toHaveLength(11);
    expect(Object.keys(HISTORIK_TEKSTHAENDELSER).sort()).toEqual(typer.sort());
  });
  it('hver handling har sin egen sætning uden koder', () => {
    const egne = [...HANDLINGER_MED_FORTRYD, ...HANDLINGER_UDEN_FORTRYD].filter((h) => !h.startsWith('red_publicer_'));
    expect(Object.keys(HISTORIK_HANDLINGER).sort()).toEqual(egne.sort());
    for (const [h, tekst] of Object.entries(HISTORIK_HANDLINGER)) expect(tekst, h).toMatch(/^[A-ZÆØÅ][^_ ]+ [^_]+$/);
  });
  it('hver rolle med understreg, som historikken må vise, er oversat', () => {
    const ord = schema.slice(schema.indexOf('), kendt_ord AS MATERIALIZED (', start), schema.indexOf('), bekraeftet AS MATERIALIZED (', start));
    const koder = [...ord.matchAll(/\('(rolle|erhvervelsesmaade)', '([^']+_[^']+)'\)/g)];
    const vokabular = [...schema.matchAll(/\('(rolle)',\s*'([^' ]+_[^' ]+)',/g)];
    expect(koder.length).toBeGreaterThan(5); // hører_under er med, selv om \w ikke kender ø
    for (const [, felt, kode] of [...koder, ...vokabular]) {
      const tekst = historikLinje(l('relation', 'UPDATE', null, null, felt, kode, null));
      expect(tekst, kode).not.toContain('_');
    }
  });
  it('hvert felt har et dansk navn', () => {
    for (const f of [...felter, 'dato', 'periode', 'tekst']) expect(HISTORIK_FELTNAVN[f], f).toBeTruthy();
  });
});
