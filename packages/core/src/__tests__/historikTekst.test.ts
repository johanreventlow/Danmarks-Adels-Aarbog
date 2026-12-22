import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { HISTORIK_FELTNAVN, HISTORIK_TEKSTHAENDELSER, historikLinje, historikTekst } from '../historikTekst';
import { fortrydValg, type HistorikLinje, type HistorikSaet } from '../fortrydelse';

const ROD = fileURLToPath(new URL('../../../../', import.meta.url));

const l = (
  slags: string, op: HistorikLinje['op'], om: string | null, modpart: string | null, felt: string, foer: string | null, efter: string | null,
): HistorikLinje => ({ slags, op: op, om, modpart, felt, foer, efter });

const TABEL: Array<[HistorikLinje, string]> = [
  [l('oplysning', 'UPDATE', 'død', null, 'død', '1760', '1761'), 'Rettede død: 1760 → 1761'],
  [l('oplysning', 'INSERT', 'titel', null, 'titel', null, 'kammerherre (1760)'), 'Tilføjede titel: kammerherre (1760)'],
  [l('oplysning', 'DELETE', 'død', null, 'død', '1760', null), 'Slettede død: 1760'],
  [l('oplysning', 'UPDATE', 'død', null, 'død', '1760', '1760'), 'Rettede kilden til død'],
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
  [l('relation', 'UPDATE', 'ejer', 'Eksempelgård', 'ejer', '1700', '1700'), 'Rettede kilden til forbindelse (Eksempelgård, ejer)'],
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
  // Kun kilden rettet: ingen værdi vises, så modparten bliver i parentesen.
  [l('relation', 'UPDATE', 'ejer', 'Eva Eksempel', 'ejer', 'Eva Eksempel', 'Eva Eksempel'), 'Rettede kilden til forbindelse (Eva Eksempel, ejer)'],
];

describe('historikLinje', () => {
  for (const [linje, tekst] of [...TABEL, ...RETTELSER, ...DB_FORMER]) {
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
  it('andre handlinger uden linjer hedder fortsat »Ændring«', () => {
    expect(historikTekst(saet({ handling: 'red_set_koen', linjer: [], antal_linjer: 0, poster: [post(-1)] })).overskrift).toBe('Ændring');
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
  it('hvert felt har et dansk navn', () => {
    for (const f of [...felter, 'dato', 'periode', 'tekst']) expect(HISTORIK_FELTNAVN[f], f).toBeTruthy();
  });
});
