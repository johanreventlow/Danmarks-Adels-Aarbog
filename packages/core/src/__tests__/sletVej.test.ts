import { describe, expect, it } from 'vitest';
import { sletAarsagTekst, sletKraeverSletHelt, sletKraeverSletHeltTekst, sletSpaerringFejlTekst, sletSpaerringFraFejl, sletSpaerringFraPreview, sletSpaerringTekst, sletVejFraPreview, type SletAarsag } from '../sletVej';

describe('sletVejFraPreview (review 37 P11)', () => {
  it('kun kan_fortrydes === true giver den fortrydelige vej', () => {
    expect(sletVejFraPreview({ kan_fortrydes: true, aarsag: null })).toEqual({ kanFortrydes: true, aarsag: null });
    expect(sletVejFraPreview({ kan_fortrydes: false, aarsag: 'levende' })).toEqual({ kanFortrydes: false, aarsag: 'levende' });
    expect(sletVejFraPreview({ kan_fortrydes: false, aarsag: 'samme_som_skjult' }))
      .toEqual({ kanFortrydes: false, aarsag: 'samme_som_skjult' });
  });
  it.each([
    ['database fra før P11 (intet felt)', { antal_facts: 3 }],
    ['tomt svar', null],
    ['kan_fortrydes som tekst', { kan_fortrydes: 'true' }],
    ['ukendt årsag', { kan_fortrydes: false, aarsag: 'noget_nyt' }],
  ])('fail-closed ved %s', (_navn, raw) => {
    expect(sletVejFraPreview(raw)).toEqual({ kanFortrydes: false, aarsag: 'ukendt' });
  });
});

describe('sletKraeverSletHelt', () => {
  it('læser årsagen fra databasens fejl', () => {
    expect(sletKraeverSletHelt('SLET_KRAEVER_SLET_HELT: privat — personen er ikke offentlig, så den skal slettes helt')).toBe('privat');
    expect(sletKraeverSletHelt('P0001: SLET_KRAEVER_SLET_HELT: staged — …')).toBe('staged');
    expect(sletKraeverSletHelt('SLET_KRAEVER_SLET_HELT')).toBe('ukendt');
    expect(sletKraeverSletHelt('Kun redaktion')).toBeNull();
  });
  it('teksten siger, at intet er slettet, og peger på »Slet helt«', () => {
    const t = sletKraeverSletHeltTekst('levende');
    expect(t).toMatch(/Intet er slettet/);
    expect(t).toMatch(/»Slet helt«/);
    expect(t).toMatch(/nulevende/);
  });
});

it('hver årsag har en forklaring og en vej videre', () => {
  for (const a of ['levende', 'privat', 'staged', 'samme_som_skjult', 'nyligt_doed', 'findes_ikke', 'ukendt'] as SletAarsag[]) {
    const t = sletAarsagTekst(a);
    expect(t.hvorfor.length).toBeGreaterThan(10);
    expect(t.hvordan.length).toBeGreaterThan(5);
  }
});

describe('spærring for den fortrydelige sletning (#860 R39-56)', () => {
  it.each([
    [{ sletning_blokeret: false, spaerring: null }, null],
    [{ sletning_blokeret: true, spaerring: 'kandidat' }, 'kandidat'],
    [{ sletning_blokeret: true, spaerring: 'noget_nyt' }, 'ukendt'],
    [{ sletning_blokeret: true, spaerring: null }, 'ukendt'],
    [{ sletning_blokeret: true }, 'publicering'], // database fra før R39-56
    [{ sletning_blokeret: false }, null],
    [null, null],
  ])('forhåndsvisningen %j giver %s', (raw, ventet) => { expect(sletSpaerringFraPreview(raw)).toBe(ventet); });
  it('læser databasens tre fejl og ikke andre', () => {
    expect(sletSpaerringFraFejl('P0001: PERSON_SLET_SPAERRET: import — …')).toBe('import');
    expect(sletSpaerringFraFejl('PERSON_SLET_SPAERRET')).toBe('ukendt');
    expect(sletSpaerringFraFejl('PERSON_HAR_NARRATIVE_PUBLICATION_HISTORY')).toBe('publicering');
    expect(sletSpaerringFraFejl('PERSON_HAR_KILDEIDENTITET: personen er mål for …')).toBe('kildeidentitet');
    expect(sletSpaerringFraFejl('Kun redaktion')).toBeNull();
  });
  it('fejlteksten siger, at intet er slettet, og hvad man kan gøre', () => {
    expect(sletSpaerringFejlTekst('kandidat')).toBe(`${sletSpaerringTekst('kandidat')} Intet er slettet. Kun den fulde sletning (»Slet helt«) er mulig, og den kan ikke fortrydes.`);
  });
});
