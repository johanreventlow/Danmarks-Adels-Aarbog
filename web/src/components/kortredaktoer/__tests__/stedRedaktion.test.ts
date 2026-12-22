import { describe, expect, it, vi } from 'vitest';
import type { Navneform, RegisterSted } from '../../../data/kortredaktoer';
import { mapHistRow } from '../../../data/historik';
import { strukturFejl } from '../../../data/redaktionWrite';
import {
  afstandKm, faellesDetalje, forventetDetaljeVedFlyt, forventetDetaljeVedSammenlaeg,
  foreslaaDetalje, foreslaaRetning, laastFaktumId, sammenlaegSpaerring, sletHenvisningerTekst, stedEtiket, stedErUbrugt,
  vaelgFortrydPost,
} from '../stedRedaktion';
import type { KortListe, KortSted } from '../../../data/kortredaktoer';

vi.mock('../../../supabase', () => ({ supabase: { auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../../../data/mediaUpload', () => ({ performUpload: vi.fn() }));

const form = (navneform: string, detalje: string | null): Navneform => ({
  id: '1', navneform, detalje, oprindelse: 'import', opslag: true, antal_fakta: 0, detalje_redaktion: false,
});

const fra: RegisterSted = { id: '1', navn: 'Testby', type: 'by', parent_id: null, lat: null, lon: null, wikidata_qid: null };
const til: RegisterSted = { ...fra, id: '2', navn: 'Testrup Kirke', type: 'kirke', parent_id: '1' };

describe('foreslaaRetning', () => {
  const sted = (id: string, over: Partial<RegisterSted> = {}): RegisterSted => ({
    id, navn: `Sted ${id}`, type: 'kirke', parent_id: null, lat: null, lon: null, wikidata_qid: null, ...over,
  });

  it('vender, så stedet med punkt eller Wikidata-ID bliver mål, og nævner grunden', () => {
    expect(foreslaaRetning(sted('1', { lat: 55, lon: 10 }), sted('2'))).toEqual({
      vend: true, uafgjort: false, linje: '#1 er valgt som mål: har punkt',
    });
    expect(foreslaaRetning(sted('1', { wikidata_qid: 'Q1' }), sted('2')).linje).toBe('#1 er valgt som mål: har Wikidata-ID');
    expect(foreslaaRetning(sted('1'), sted('2', { lat: 55, lon: 10 }))).toEqual({ vend: false, uafgjort: false, linje: null });
  });

  it('nævner alle de grunde, hvor vinderen er foran, i rækkefølgen punkt, forælder, henvisninger', () => {
    const vinder = sted('1', { lat: 55, lon: 10, parent_id: '9' });
    expect(foreslaaRetning(vinder, sted('2')).linje).toBe('#1 er valgt som mål: har punkt og forælder');
    expect(foreslaaRetning(vinder, sted('2'), { fra: 5, til: 1 }).linje)
      .toBe('#1 er valgt som mål: har punkt, forælder og flest henvisninger i ›Brugt af‹');
  });

  it('lader den første forskel afgøre og nævner ikke en grund, hvor vinderen er bagud', () => {
    const forelaeder = sted('1', { parent_id: '9' });
    const punkt = sted('2', { lat: 55, lon: 10 });
    expect(foreslaaRetning(forelaeder, punkt)).toEqual({ vend: false, uafgjort: false, linje: null });
    expect(foreslaaRetning(punkt, forelaeder).linje).toBe('#2 er valgt som mål: har punkt');
  });

  it('bruger forælder, når spærringen ikke afgør retningen', () => {
    // Ingen af stederne har punkt/ID: begge retninger passerer.
    expect(foreslaaRetning(sted('1', { parent_id: '9' }), sted('2')).linje).toBe('#1 er valgt som mål: har forælder');
    // Punkt mod Wikidata-ID: begge retninger spærres, så forælderen afgør.
    expect(foreslaaRetning(sted('1', { lat: 1, lon: 1, parent_id: '9' }), sted('2', { wikidata_qid: 'Q2' })).linje)
      .toBe('#1 er valgt som mål: har forælder');
  });

  it('lader spærringen afgøre mellem punkt+ID og kun punkt, i begge retninger', () => {
    const begge = sted('1', { lat: 1, lon: 1, wikidata_qid: 'Q1' });
    const kunPunkt = sted('2', { lat: 2, lon: 2 });
    expect(foreslaaRetning(begge, kunPunkt)).toEqual({
      vend: true, uafgjort: false, linje: '#1 er valgt som mål: har Wikidata-ID',
    });
    expect(foreslaaRetning(kunPunkt, begge)).toEqual({ vend: false, uafgjort: false, linje: null });
  });

  it('vender ikke ind i en spærret retning, selv om forælderen peger dén vej', () => {
    // fra har forælder, men et vendt par (til → fra) ville miste til's Wikidata-ID.
    const fraSted = sted('1', { lat: 1, lon: 1, parent_id: '9' });
    const tilSted = sted('2', { lat: 2, lon: 2, wikidata_qid: 'Q2' });
    expect(foreslaaRetning(fraSted, tilSted)).toEqual({ vend: false, uafgjort: false, linje: null });
  });

  it('bruger flest henvisninger til sidst, og et uafgjort tal beholder redaktørens valg', () => {
    expect(foreslaaRetning(sted('1'), sted('2'))).toEqual({ vend: false, uafgjort: true, linje: null });
    expect(foreslaaRetning(sted('1'), sted('2'), { fra: 4, til: 4 })).toEqual({ vend: false, uafgjort: false, linje: null });
    expect(foreslaaRetning(sted('1'), sted('2'), { fra: 7, til: 4 })).toEqual({
      vend: true, uafgjort: false, linje: '#1 er valgt som mål: har flest henvisninger i ›Brugt af‹',
    });
    expect(foreslaaRetning(sted('1'), sted('2'), { fra: 3, til: 4 }).vend).toBe(false);
  });

  it('lader aldrig navnet afgøre retningen', () => {
    expect(foreslaaRetning(sted('1', { navn: 'Testrup Kirke' }), sted('2', { navn: null })).vend).toBe(false);
    expect(foreslaaRetning(sted('1', { navn: null }), sted('2', { navn: 'Testrup Kirke' })).vend).toBe(false);
  });
});

describe('foreslaaDetalje', () => {
  it.each([
    ['koret i Testby Domkirke', 'Testby Domkirke', 'koret'],
    ['Testslægtens gravsted på Testrup Kirkegård', 'Testrup Kirkegård', 'Testslægtens gravsted'],
    ['Testrup Kirke', 'Testby Domkirke', ''],
    [null, 'X', ''],
    ['Kapellet ved Testrup Kirke, Testby', 'Testrup Kirke, Testby', 'Kapellet'],
    ['Krypten i Testrup Kirke under koret', 'Testrup Kirke', ''],
    ['Testrup Kirke, Koret', 'Testrup Kirke', 'Koret'],
    ['Testbygård', 'Testby', ''],
  ])('giver udsnittet »%s« med mål »%s« detaljen »%s«', (kilde, maal, detalje) => {
    expect(foreslaaDetalje(kilde, maal)).toBe(detalje);
  });
});

describe('forventetDetaljeVedFlyt', () => {
  it.each([
    ['Testrup Kirkes kor', null, [form('testrup kirkes kor', 'kor')], 'kor'],
    ['Testrup Kirkes kor', 'koret', [form('testrup kirkes kor', null)], 'koret'],
    ['Testrup Kirkes kor', 'koret', [form('Testrup Kirkes krypt', 'krypt')], 'koret'],
    [null, 'koret', [], null],
  ] as const)('finder detaljen for navneformen %s og feltet %s', (navneform, felt, former, detalje) => {
    expect(forventetDetaljeVedFlyt(navneform, felt, [...former])).toBe(detalje);
  });
});

describe('forventetDetaljeVedSammenlaeg', () => {
  const navn = 'Testrup Kirkes kor';
  it('bruger først målets match med detalje og derefter kildens', () => {
    const kilde = [form(navn, 'kor')];
    expect(forventetDetaljeVedSammenlaeg(navn, null, kilde, [])).toBe('kor');
    expect(forventetDetaljeVedSammenlaeg(navn, 'koret', kilde, [form(navn, null)])).toBe('kor');
    expect(forventetDetaljeVedSammenlaeg(navn, 'koret', kilde, [form(navn.toLowerCase(), 'Koret')])).toBe('Koret');
  });

  it('bruger feltet uden et match og giver null for en navnløs kilde', () => {
    expect(forventetDetaljeVedSammenlaeg(navn, 'koret', [], [])).toBe('koret');
    expect(forventetDetaljeVedSammenlaeg(null, 'koret', [form(navn, 'kor')], [])).toBeNull();
  });
});

describe('laastFaktumId', () => {
  it.each([
    ['PLACE_7B_LAAST: fact {"id": 11} er …', '11'],
    ['PLACE_7B_LAAST: fact_stedform {"fact_id": 11} er …', '11'],
    ['PLACE_7B_LAAST: fact_stedform 11 er …', '11'],
    ['PLACE_7B_LAAST: place {"id": 11} er …', null],
    ['PLACE_7B_LAAST: place_navneform {"id": 11} er …', null],
    ['PLACE_7B_LAAST: fact 11 er …', null],
    ['PLACE_7B_LAAST: fact_stedform {"id": 11} er …', null],
    ['PLACE_DUBLET: fact {"id": 11} er …', null],
  ])('udleder faktum-id fra %s', (message, id) => {
    expect(laastFaktumId(strukturFejl({ message, code: 'P0001' }))).toBe(id);
  });
});

describe('faellesDetalje', () => {
  it('skelner mellem blandede detaljer, ens detaljer og manglende detaljer', () => {
    expect(faellesDetalje(['1', '2'], new Map([['1', 'kor']]))).toEqual({ ens: false, detalje: null });
    expect(faellesDetalje(['1', '2'], new Map())).toEqual({ ens: true, detalje: null });
    expect(faellesDetalje(['1', '2'], new Map([['1', 'kor'], ['2', 'kor']]))).toEqual({ ens: true, detalje: 'kor' });
  });

  it('giver en tom fælles detalje for et tomt udvalg', () => {
    expect(faellesDetalje([], new Map())).toEqual({ ens: true, detalje: null });
  });
});

describe('sammenlaegSpaerring', () => {
  it('spærrer hvis punktet går tabt, også når koordinaterne er nul', () => {
    expect(sammenlaegSpaerring({ ...fra, lat: 0, lon: 0 }, til))
      .toBe('Placér ›Testrup Kirke‹ først; ellers går punktet tabt.');
  });

  it('spærrer hvis målet mangler Wikidata-ID', () => {
    expect(sammenlaegSpaerring({ ...fra, wikidata_qid: 'Q1' }, til))
      .toBe('›Testby‹ har Wikidata-ID Q1, som ›Testrup Kirke‹ mangler. Byt om, hvis ›Testby‹ er det rigtige sted, eller fjern dets ID, hvis det er forkert.');
  });

  it('spærrer ved forskellige Wikidata-ID’er', () => {
    expect(sammenlaegSpaerring({ ...fra, wikidata_qid: 'Q1' }, { ...til, wikidata_qid: 'Q2' }))
      .toBe("De to steder har forskellige Wikidata-ID'er. Afklar, hvilket der er rigtigt.");
  });

  it('giver null uden tab eller konflikt', () => {
    expect(sammenlaegSpaerring(fra, til)).toBeNull();
    expect(sammenlaegSpaerring({ ...fra, wikidata_qid: 'Q1' }, { ...til, wikidata_qid: 'Q1' })).toBeNull();
  });
});

describe('afstandKm', () => {
  it('beregner afstanden mellem to punkter', () => {
    const a = { ...fra, lat: 0, lon: 0 };
    expect(afstandKm(a, { ...til, lat: 0, lon: 1 })).toBeCloseTo(111.195, 3);
    expect(afstandKm(a, a)).toBe(0);
  });

  it('giver null når et punkt mangler', () => {
    expect(afstandKm({ ...fra, lat: 0 }, { ...til, lat: 0, lon: 1 })).toBeNull();
  });
});

describe('stedEtiket', () => {
  it('viser navn, type, forælder og id', () => {
    expect(stedEtiket(til, new Map([[fra.id, fra]]))).toBe('Testrup Kirke · kirke · Testby · #2');
  });

  it('viser kun Uden navn og id for et navnløst sted', () => {
    expect(stedEtiket({ ...til, navn: null }, new Map([[fra.id, fra]]))).toBe('Uden navn · #2');
  });
});

describe('vaelgFortrydPost', () => {
  const post = (id: number, operation: string, created_at: string, reverteret = false) => mapHistRow({
    id, operation, created_at, actor_navn: 'Testredaktør', summary: null, reverterer_id: null,
  }, new Set(reverteret ? [id] : []));
  const gammel = post(7, 'kortredaktoer', '2026-01-01T10:00:00Z');
  const ny = post(9, 'steder', '2026-01-01T10:05:00Z');
  const anden = post(10, 'kortredaktoer', '2026-01-01T10:06:00Z');
  const samtidig = post(11, 'steder', '2026-01-01T10:06:00Z');
  const tidlig = post(12, 'steder', '2026-01-01T10:00:00.001+01:00');
  const fortrudt = post(13, 'steder', '2026-01-01T10:06:00Z', true);
  const ligetid = post(14, 'steder', '2026-01-01T11:00:00+01:00');
  const sletning = post(18, 'red_slet_sted', '2026-01-01T10:05:00Z');

  it.each([
    ['én ny stedpost', [ny, gammel], ny],
    ['en sletning af stedet (#746)', [sletning, gammel], sletning],
    ['en anden operation samtidig', [anden, ny, gammel], ny],
    ['to nye stedposter', [samtidig, ny, gammel], null],
    ['en post fra før udgangspunktet', [tidlig, gammel], null],
    ['samme tidspunkt som udgangspunktet', [ligetid, gammel], null],
    ['en post der er fortrudt', [fortrudt, gammel], null],
    ['en fortrudt og en senere aktiv stedpost', [fortrudt, post(17, 'steder', '2026-01-01T10:07:00Z'), gammel], null],
  ] as const)('bruger den krævede binding ved %s', (_navn, efter, forventet) => {
    expect(vaelgFortrydPost([gammel], [...efter])).toBe(forventet);
  });

  it('sammenligner alle poster i før-opslaget med Postgres-tidsstemplets præcision', () => {
    const nyesteFoer = post(15, 'kortredaktoer', '2026-01-01T10:05:00.000001Z');
    const nyere = post(16, 'steder', '2026-01-01T10:05:00.000002Z');
    expect(vaelgFortrydPost([gammel, nyesteFoer], [ny, nyere, nyesteFoer, gammel])).toBe(nyere);
  });
});

describe('stedErUbrugt', () => {
  const kortSted = (id: string, over: Partial<KortSted> = {}): KortSted => ({
    id, navn: `Sted ${id}`, type: 'by', parent_id: null, lat: null, lon: null, koord_kilde: null, koord_sikkerhed: null,
    wikidata_qid: null, fakta: 0, godser: 0, godssted_for: [], laast_7b: false, ...over,
  });
  const liste = (...steder: KortSted[]): KortListe => ({ steder, godser: [] });

  it('er sand kun uden fakta, godser, godssted-brug og understeder', () => {
    expect(stedErUbrugt('1', liste(kortSted('1')))).toBe(true);
    expect(stedErUbrugt('1', liste(kortSted('1', { fakta: 1 })))).toBe(false);
    expect(stedErUbrugt('1', liste(kortSted('1', { godser: 1 })))).toBe(false);
    expect(stedErUbrugt('1', liste(kortSted('1', { godssted_for: ['7'] })))).toBe(false);
    expect(stedErUbrugt('1', liste(kortSted('1'), kortSted('2', { parent_id: '1' })))).toBe(false);
    expect(stedErUbrugt('1', liste(kortSted('2')))).toBe(false);
  });
});

describe('sletHenvisningerTekst', () => {
  it('oversætter serverens liste og bevarer ukendte kilder', () => {
    expect(sletHenvisningerTekst(strukturFejl({
      message: 'PLACE_HAR_HENVISNINGER: sted 3 bruges stadig (note.target=2, story.tekst-maerke=1)',
      details: 'note.target=2, story.tekst-maerke=1',
    }))).toBe('Stedet bruges stadig og kan ikke slettes: 2 noter, 1 mærke i en fortælling. '
      + 'Flyt eller fjern det, der bruger stedet, først.');
    expect(sletHenvisningerTekst(strukturFejl({ message: 'PLACE_HAR_HENVISNINGER: x', details: 'ny.kilde=1' })))
      .toBe('Stedet bruges stadig og kan ikke slettes: ny.kilde=1. Flyt eller fjern det, der bruger stedet, først.');
    // Kun henvisninger, som en sammenlægning flytter med, giver råd om at lægge sammen.
    expect(sletHenvisningerTekst(strukturFejl({ message: 'PLACE_HAR_HENVISNINGER: x', details: 'fact.sted_id=1, place.parent_id=2' })))
      .toBe('Stedet bruges stadig og kan ikke slettes: 1 begivenhed, 2 understeder. '
        + 'Flyt det, der bruger stedet, eller læg stedet sammen med et andet.');
  });

  it('har en læsbar tekst for hver kilde, private.place_henvisninger kan melde', () => {
    // Kilderne fra schema.sql (place_henvisninger og place_henvisning_par) undtagen stedets egne navneformer.
    const kilder = ['fact.sted_id', 'fact_stedform.navneform_id', 'estate.sted_id', 'estate.godssted_id', 'place.parent_id',
      'fact.subjekt', 'relation.subjekt', 'relation.objekt', 'assertion.objekt', 'assertion.target', 'conclusion.target',
      'note.target', 'narrative.subjekt', 'story.subjekt', 'haendelse.subjekt', 'suggestion.subjekt', 'text_mention.maal',
      'story.tekst-maerke', 'story.titel-maerke', 'entity_description.tekst-maerke'];
    for (const kilde of kilder) {
      const tekst = sletHenvisningerTekst(strukturFejl({ message: 'PLACE_HAR_HENVISNINGER: x', details: `${kilde}=2` }));
      expect(tekst, kilde).not.toContain(`${kilde}=`);
    }
  });

  it('giver null for andre fejl', () => {
    expect(sletHenvisningerTekst(strukturFejl({ message: 'PLACE_7B_LAAST: place {"id": 3}' }))).toBeNull();
  });
});
