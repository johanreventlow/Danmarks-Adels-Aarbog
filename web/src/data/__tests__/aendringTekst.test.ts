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
    expect(aendringTekst(aendring('setPrivat', { payload: { privat: false } })).udfoert).toBe('Personen er gjort offentlig');
    expect(aendringTekst(aendring('setLevende', { payload: { levende: true } })).villeGoere).toBe('markere personen som levende');
    expect(aendringTekst(aendring('setLevende', { payload: { levende: false } })).villeGoere).toBe('markere personen som afdød');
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
