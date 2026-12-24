// Dansk tekst for alle redaktionens ændringer (#552, etape 1, opgave 2). Eksempeldata er opdigtede.
import { describe, expect, test } from 'vitest';
import { ALLE_ARTER, aendringTekst } from '../aendringTekst';
import type { Change } from '../redaktionWrite';

const base = { subjektType: 'person', subjektId: '-1' } as const;
const aendring = (art: Change['art'], ekstra: Record<string, unknown> = {}) => ({ ...base, art, ...ekstra }) as unknown as Change;

describe('aendringTekst', () => {
  test('ret en oplysning: feltets etiket og værdien', () => {
    expect(aendringTekst(aendring('redigerOplysning', { felt: 'doed', vaerdi: '1761' })))
      .toEqual({ udfoert: 'Død rettet', villeGoere: 'rette død til »1761«' });
  });

  test('slet en oplysning', () => {
    expect(aendringTekst(aendring('sletOplysning', { assertionId: '-5' })).udfoert).toBe('Oplysning slettet');
  });

  test('fjern en relation: et embede og et ejerforhold nævnes ved navn, andre er en forbindelse', () => {
    const t = (ekstra = {}) => aendringTekst(aendring('sletRelation', { relationId: '-5', ...ekstra }));
    expect(t({ relationsart: 'embede' })).toEqual({ udfoert: 'Embede fjernet', villeGoere: 'fjerne et embede' });
    expect(t({ relationsart: 'ejerforhold' })).toEqual({ udfoert: 'Ejerforhold fjernet', villeGoere: 'fjerne et ejerforhold' });
    expect(t()).toEqual({ udfoert: 'Forbindelse slettet', villeGoere: 'slette en forbindelse' });
  });

  test('etiketten kommer fra redaktionens egne feltdefinitioner, også de ekstra', () => {
    expect(aendringTekst(aendring('fakta', { felt: 'foedenavn', vaerdi: 'Opdigtet' })).udfoert).toBe('Fødenavn registreret');
    expect(aendringTekst(aendring('opretFakta', { felt: 'dekoration', vaerdi: 'Opdigtet orden' })).villeGoere)
      .toBe('registrere orden/dekoration »Opdigtet orden«');
  });

  test('lange værdier tages ikke med, og kun 80 tegn eller færre', () => {
    const otteti = 'x'.repeat(80);
    expect(aendringTekst(aendring('redigerOplysning', { felt: 'doed', vaerdi: otteti })).villeGoere).toContain(otteti);
    const lang = 'y'.repeat(81);
    const t = aendringTekst(aendring('redigerOplysning', { felt: 'doed', vaerdi: lang }));
    expect(t.villeGoere).toBe('rette død');
    expect(t.udfoert + t.villeGoere).not.toContain('yyy');
  });

  test('biografi og historie gengives aldrig, heller ikke når de er korte', () => {
    for (const art of ['narrativ', 'opretStory', 'redigerStory', 'narrativRecord'] as const) {
      const t = aendringTekst(aendring(art, { vaerdi: 'Opdigtet kort tekst', payload: { tekst: 'Opdigtet kort tekst', titel: 'Opdigtet titel' } }));
      expect(t.udfoert + t.villeGoere, art).not.toContain('Opdigtet');
    }
  });

  test('privat og levende følger payload', () => {
    expect(aendringTekst(aendring('setPrivat', { payload: { privat: true } })).udfoert).toBe('Personen er gjort privat');
    expect(aendringTekst(aendring('setPrivat', { payload: { privat: false } })).udfoert).toBe('Privatmarkeringen er fjernet');
    expect(aendringTekst(aendring('setPrivat', { payload: { privat: false } })).villeGoere).toBe('fjerne privatmarkeringen');
    expect(aendringTekst(aendring('setLevende', { payload: { levende: true } })).villeGoere).toBe('markere personen som levende');
    expect(aendringTekst(aendring('setLevende', { payload: { levende: false } })).villeGoere).toBe('markere personen som afdød');
  });

  // #552 I5: kladde, kassering, publicering og tilbagetrækning er forskellige ting.
  test.each([
    ['create_draft', 'Kladden til biografien er oprettet', 'oprette en kladde til biografien'],
    ['save_draft', 'Kladden til biografien er gemt', 'gemme kladden til biografien'],
    ['discard_draft', 'Kladden til biografien er kasseret', 'kassere kladden til biografien'],
    ['publish', 'Biografien er publiceret', 'publicere biografien'],
    ['publish_revision', 'Den rettede biografi er publiceret', 'publicere den rettede biografi'],
    ['withdraw', 'Biografien er trukket tilbage', 'trække biografien tilbage'],
    ['withdraw_legacy', 'Den ældre biografi er taget ned', 'tage den ældre biografi ned'],
    ['revalidate', 'Biografien er kontrolleret igen', 'kontrollere biografien igen'],
  ])('narrativRecord følger handlingen %s', (action, udfoert, villeGoere) => {
    expect(aendringTekst(aendring('narrativRecord', { payload: { action } }))).toEqual({ udfoert, villeGoere });
  });

  test('narrativRecord uden kendt handling falder tilbage til en neutral tekst', () => {
    expect(aendringTekst(aendring('narrativRecord', { payload: { action: 'noget_nyt' } })).udfoert).toBe('Biografien er opdateret');
  });

  test('tilbagetraekFakta skelner billedoplysning fra »forældre ukendt«', () => {
    expect(aendringTekst({ ...aendring('tilbagetraekFakta'), subjektType: 'media' } as Change))
      .toEqual({ udfoert: 'Billedoplysningen er fjernet', villeGoere: 'fjerne en billedoplysning' });
    // Billedvinduet åbnet fra en persons materiale har subjektType 'person', men et mediaId (#552 N2).
    expect(aendringTekst(aendring('tilbagetraekFakta', { mediaId: '42' })))
      .toEqual({ udfoert: 'Billedoplysningen er fjernet', villeGoere: 'fjerne en billedoplysning' });
    expect(aendringTekst(aendring('tilbagetraekFakta')))
      .toEqual({ udfoert: 'Markeringen »forældre ukendt« er fjernet', villeGoere: 'fjerne markeringen »forældre ukendt«' });
  });

  // #552 M2: handlingen (fastgør/skjul) afgør teksten.
  test('setFeedPin følger handlingen', () => {
    expect(aendringTekst(aendring('setFeedPin', { handling: 'pin' })))
      .toEqual({ udfoert: 'Kortet er fastgjort i feedet', villeGoere: 'fastgøre kortet i feedet' });
    expect(aendringTekst(aendring('setFeedPin', { handling: 'skjul' })))
      .toEqual({ udfoert: 'Kortet er skjult i feedet', villeGoere: 'skjule kortet i feedet' });
  });

  test.each([...ALLE_ARTER])('%s: tekst uden RPC-navn, JSON eller id', (art) => {
    const t = aendringTekst(aendring(art, { felt: 'doed', vaerdi: '1761', assertionId: '-5', factId: '-6', personId: '-7' }));
    for (const tekst of [t.udfoert, t.villeGoere]) {
      expect(tekst.length).toBeGreaterThan(3);
      expect(tekst).not.toMatch(/red_|\{|\}|-\d/);
    }
    expect(t.udfoert).not.toBe(t.villeGoere);
  });

  test('en ændringstekst er aldrig selv en øvetilstandstekst', () => {
    for (const art of ALLE_ARTER) {
      const t = aendringTekst(aendring(art));
      expect(t.udfoert.toLowerCase(), art).not.toMatch(/dry-run|øvetilstand/);
    }
  });
});

// Opgave 5 (#552): kvitteringen for en publicering bruger RPC'ens personer_afstaget, aldrig antallet af valgte.
describe('aendringTekst — publicering bruger RPC-svarets antal', () => {
  const personer: Change = { art: 'publicerPersoner', subjektType: 'person', subjektId: '-1', payload: { personIds: ['-1', '-2'] } };
  const udgave: Change = { art: 'publicerUdgave', subjektType: 'source', subjektId: '-7' };

  test.each([
    [personer, { personer_afstaget: 5 }, '5 personer publiceret'],
    [personer, { personer_afstaget: 1 }, '1 person publiceret'],
    [personer, { personer_afstaget: 0 }, '0 personer publiceret'],
    [udgave, { publiceret_source: -7, personer_afstaget: 12 }, '12 personer publiceret'],
  ])('%#: viser antallet fra svaret', (change, result, forventet) => {
    expect(aendringTekst(change, result).udfoert).toBe(forventet);
  });

  test.each([[undefined], [null], [{}], [{ personer_afstaget: 'mange' }], [{ personer_afstaget: -1 }], [{ personer_afstaget: 1.5 }]])(
    'mangler eller ugyldigt tal (%j): neutral tekst uden tal', (result) => {
      expect(aendringTekst(personer, result).udfoert).toBe('Personer publiceret');
      expect(aendringTekst(udgave, result).udfoert).toBe('Udgaven publiceret');
    });

  test('det, der ville ske, nævner aldrig et tal', () => {
    expect(aendringTekst(personer, { personer_afstaget: 5 }).villeGoere).toBe('publicere de valgte personer');
  });
});
