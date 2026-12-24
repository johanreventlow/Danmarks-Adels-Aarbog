import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  HANDLINGER_MED_FORTRYD,
  HANDLINGER_UDEN_FORTRYD,
  fortrydValg,
  kanFortrydesTekst,
  skalVisePoster,
  type HistorikSaet,
} from '../fortrydelse';

const ROD = fileURLToPath(new URL('../../../../', import.meta.url));

const saet = (p: Partial<HistorikSaet>): HistorikSaet => ({
  id: -1,
  tidspunkt: '2020-01-01T00:00:00Z',
  aktoer: 'Eksempel',
  operation: 'red_edit_oplysning',
  handling: 'red_edit_oplysning',
  reverteret_af: null,
  reverterer_id: null,
  antal_poster: 1,
  poster: [{ type: 'person', id: -1, navn: 'Anna Eksempel' }],
  linjer: [],
  antal_linjer: 1,
  tekstpublicering: [],
  ...p,
});

const pub = (kan: boolean, blokering: string | null) => ({
  event_id: 'e-1',
  event_type: 'tekst',
  source_record_ref: null,
  legacy_publication_ref: null,
  kan_fortrydes: kan,
  blokering,
});

describe('fortrydValg', () => {
  it('en almindelig rettelse kan fortrydes', () => expect(fortrydValg(saet({}))).toEqual({ slags: 'fortryd' }));
  it('et slettet sted (#746)', () => expect(fortrydValg(saet({ operation: 'red_slet_sted', handling: 'red_slet_sted' }))).toEqual({ slags: 'fortryd' }));
  it('allerede fortrudt', () => expect(fortrydValg(saet({ reverteret_af: -2 }))).toEqual({ slags: 'ingen', tekst: 'Fortrudt' }));
  it('en fortrydelse', () => expect(fortrydValg(saet({ reverterer_id: -3, handling: null }))).toEqual({ slags: 'ingen', tekst: null }));
  it('intet ændret', () => expect(fortrydValg(saet({ antal_linjer: 0 }))).toEqual({ slags: 'ingen', tekst: null }));
  it('en renset tekst (#783) spærrer, også uden linjer og ved en tekstpublicering', () => {
    const ingen = { slags: 'ingen', tekst: 'Kan ikke fortrydes: en tekst er fjernet.' };
    expect(fortrydValg(saet({ renset: true }))).toEqual(ingen);
    expect(fortrydValg(saet({ renset: true, antal_linjer: 0, handling: null }))).toEqual(ingen);
    expect(fortrydValg(saet({ renset: true, handling: null, tekstpublicering: [pub(true, null)] }))).toEqual(ingen);
    expect(fortrydValg(saet({ renset: true, reverteret_af: -2 }))).toEqual({ slags: 'ingen', tekst: 'Fortrudt' });
    expect(fortrydValg(saet({ renset: false }))).toEqual({ slags: 'fortryd' });
  });
  it('samlet ændring', () =>
    expect(fortrydValg(saet({ handling: null, antal_poster: 12 }))).toEqual({
      slags: 'ingen',
      tekst: 'Samlet ændring af 12 poster. Kan ikke fortrydes herfra.',
    }));
  it('én post uden handling', () =>
    expect(fortrydValg(saet({ handling: null, antal_poster: 1 }))).toEqual({ slags: 'ingen', tekst: 'Kan ikke fortrydes herfra.' }));
  it('udskiftet fil', () => expect(fortrydValg(saet({ handling: 'red_erstat_media_fil' }))).toEqual({ slags: 'ingen', tekst: 'Erstat filen igen' }));
  it('andre uden fortryd', () =>
    expect(fortrydValg(saet({ handling: 'red_udrens_media' }))).toEqual({ slags: 'ingen', tekst: 'Kan ikke fortrydes herfra.' }));
  it('ukendt handling giver ingen knap', () => expect(fortrydValg(saet({ handling: 'red_ny_ting' })).slags).toBe('ingen'));
  it('tekstpublicering går sin egen vej', () => {
    const p = pub(true, null);
    expect(fortrydValg(saet({ handling: null, tekstpublicering: [p] }))).toEqual({ slags: 'tekst', publicering: p });
    expect(fortrydValg(saet({ handling: null, tekstpublicering: [pub(false, 'Teksten er rettet siden.')] }))).toEqual({
      slags: 'ingen',
      tekst: 'Teksten er rettet siden.',
    });
  });
  it('antal_linjer 0 på en post uden egne linjer', () => {
    expect(fortrydValg(saet({ handling: 'red_publicer_udgave', antal_linjer: 0, antal_poster: 4 }))).toEqual({ slags: 'fortryd' });
    expect(fortrydValg(saet({ handling: 'red_publicer_udgave', antal_linjer: 0, antal_poster: 1 }))).toEqual({ slags: 'fortryd' });
    expect(fortrydValg(saet({ handling: 'red_publicer_personer', antal_linjer: 0, antal_poster: 1 }))).toEqual({ slags: 'fortryd' });
  });
});

describe('embeder (#552)', () => {
  for (const h of ['red_tilfoej_embede', 'red_ret_embede']) {
    it(`${h} kan fortrydes`, () => {
      expect(fortrydValg(saet({ operation: h, handling: h }))).toEqual({ slags: 'fortryd' });
      expect(kanFortrydesTekst(h)).toBe('Kan fortrydes i kvitteringen og under Historik.');
    });
  }
});

describe('skalVisePoster', () => {
  it('sand ved flere poster', () => expect(skalVisePoster(saet({ antal_poster: 2 }), { type: 'person', id: -1 })).toBe(true));
  it('sand, når den ene post ikke er den valgte', () => expect(skalVisePoster(saet({}), { type: 'person', id: -9 })).toBe(true));
  it('falsk ved præcis den valgte', () => expect(skalVisePoster(saet({}), { type: 'person', id: -1 })).toBe(false));
  it('falsk uden valgt (kvittering) og én post', () => expect(skalVisePoster(saet({}), null)).toBe(false));
  it('sand uden valgt ved flere poster', () => expect(skalVisePoster(saet({ antal_poster: 3 }), null)).toBe(true));
});

describe('kanFortrydesTekst', () => {
  it('sletninger kan fortrydes under Historik', () => {
    for (const h of ['red_slet_relation', 'red_slet_medierelation_uden_evidens', 'red_fjern_samme_som', 'red_fjern_ikke_samme_som', 'red_saet_vaaben', 'red_slet_story']) {
      expect(kanFortrydesTekst(h)).toBe('Kan fortrydes under Historik.');
    }
  });
  it('en slettet fortælling kan fortrydes, også med kilder (#784)', () => expect(kanFortrydesTekst('red_slet_story')).toBe('Kan fortrydes under Historik.'));
  it('uden fortryd vinder', () => expect(kanFortrydesTekst('red_upload_media')).toBe('Kan ikke fortrydes.'));
  it('ukendt handling lover ikke fortrydelse', () => expect(kanFortrydesTekst('red_ny_ting')).toBe('Kan ikke fortrydes herfra.'));
  it('øvrige', () => expect(kanFortrydesTekst('red_edit_oplysning')).toBe('Kan fortrydes i kvitteringen og under Historik.'));
  it('historikSted erstatter »under Historik«', () => {
    expect(kanFortrydesTekst('red_fjern_samme_som', { historikSted: 'i historikken på personens side' }))
      .toBe('Kan fortrydes i historikken på personens side.');
    expect(kanFortrydesTekst('red_publicer_personer', { historikSted: 'i historikken på personernes sider' }))
      .toBe('Kan fortrydes i kvitteringen og i historikken på personernes sider.');
  });
  it('en handling uden fortrydelse får ikke et sted', () => {
    const o = { historikSted: 'i historikken på personens side' };
    expect(kanFortrydesTekst('red_upload_media', o)).toBe('Kan ikke fortrydes.');
    expect(kanFortrydesTekst('red_ny_ting', o)).toBe('Kan ikke fortrydes herfra.');
  });
});

describe('drift mod databasen', () => {
  const schema = readFileSync(path.join(ROD, 'schema.sql'), 'utf-8');
  const start = schema.indexOf('CREATE OR REPLACE FUNCTION private.historik_handling_regel()');
  const krop = schema.slice(start, schema.indexOf('REVOKE ALL ON FUNCTION private.historik_handling_regel()', start));
  const regel = new Set([...krop.matchAll(/\(\d+, '(\w+)', '/g)].map((m) => m[1]).concat([...krop.matchAll(/\('(\w+)', ARRAY\[/g)].map((m) => m[1])));

  it('reglen har 70 handlinger', () => {
    expect(start).toBeGreaterThan(0);
    expect(regel.size).toBe(70);
  });
  it('de to lister er disjunkte, og tilsammen er de reglen', () => {
    for (const h of HANDLINGER_UDEN_FORTRYD) expect(HANDLINGER_MED_FORTRYD.has(h)).toBe(false);
    expect([...HANDLINGER_MED_FORTRYD, ...HANDLINGER_UDEN_FORTRYD].sort()).toEqual([...regel].sort());
  });
  it('HANDLINGER_MED_FORTRYD er lig v_kan i SQL-beviset', () => {
    const sql = readFileSync(path.join(ROD, 'tests/sql/test-tillid-historik.sql'), 'utf-8');
    const m = sql.match(/v_kan text\[\] := ARRAY\[([^\]]*)\];/);
    expect(m).not.toBeNull();
    const vKan = [...m![1].matchAll(/'(\w+)'/g)].map((x) => x[1]);
    expect(vKan.length).toBe(66);
    expect([...HANDLINGER_MED_FORTRYD].sort()).toEqual(vKan.sort());
  });
});
