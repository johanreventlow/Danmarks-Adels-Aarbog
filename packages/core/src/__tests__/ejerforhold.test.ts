import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, it, expect } from 'vitest';
import { EJERFORHOLD_ROLLER, ejerforholdKanGemmes, godsFejlTekst } from '../ejerforhold';

describe('EJERFORHOLD_ROLLER', () => {
  it('har de fem roller i rækkefølge med etiketter', () => {
    expect(EJERFORHOLD_ROLLER.map((r) => r.kode)).toEqual(['ejer', 'medejer', 'panthaver', 'forpagter', 'lejer']);
    expect(EJERFORHOLD_ROLLER.map((r) => r.label)).toEqual(['Ejer', 'Medejer', 'Panthaver', 'Forpagter', 'Lejer']);
  });
});

describe('ejerforholdKanGemmes', () => {
  const ok = { personId: '1', rolle: 'ejer', sourceId: 7, citat: 'ejet af N.N.' };
  it('sand ved komplet', () => {
    expect(ejerforholdKanGemmes(ok)).toBe(true);
    expect(ejerforholdKanGemmes({ ...ok, sourceId: '7' })).toBe(true);
  });
  it('falsk ved manglende felter', () => {
    expect(ejerforholdKanGemmes({ ...ok, citat: '' })).toBe(false);
    expect(ejerforholdKanGemmes({ ...ok, citat: '   ' })).toBe(false);
    expect(ejerforholdKanGemmes({ ...ok, personId: null })).toBe(false);
    expect(ejerforholdKanGemmes({ ...ok, sourceId: null })).toBe(false);
    expect(ejerforholdKanGemmes({ ...ok, sourceId: '' })).toBe(false);
    expect(ejerforholdKanGemmes({ ...ok, rolle: '' })).toBe(false);
  });
});

describe('godsFejlTekst', () => {
  it('fjerner koden og formaterer', () => {
    expect(godsFejlTekst('EJERFORHOLD_CITAT_TOMT: bogens ordlyd mangler')).toBe('Bogens ordlyd mangler.');
    expect(godsFejlTekst('KILDE_FINDES_IKKE: kilden findes ikke (x)')).toBe('Kilden findes ikke (x)');
  });
  it('bogens udsagn og ændret-imens (etape 1, #552)', () => {
    expect(godsFejlTekst('RELATION_BOGENS_UDSAGN: Bogens udsagn slettes ikke. Er det læst forkert, rettes det.'))
      .toBe('Bogens udsagn slettes ikke. Er det læst forkert, rettes det.');
    expect(godsFejlTekst('STED_AENDRET_IMENS: stedet er ændret af en anden, siden du åbnede det'))
      .toBe('Stedet er ændret af en anden, siden du åbnede det.');
    expect(godsFejlTekst('GODS_AENDRET_IMENS: godset er ændret af en anden, siden du åbnede det'))
      .toBe('Godset er ændret af en anden, siden du åbnede det.');
  });
  it('et gods fra en import, der stadig kan fortrydes (#883)', () => {
    expect(godsFejlTekst('ESTATE_IMPORT_AABEN: godset er oprettet af en import, der stadig kan fortrydes. Vent, til fristen er udløbet'))
      .toBe('Godset er oprettet af en import, der stadig kan fortrydes. Vent, til fristen er udløbet.');
  });
  it('programmeringsfejl i klienten oversættes ikke', () => {
    expect(godsFejlTekst('STED_FORVENTNING_MODSTRIDENDE: x')).toBeNull();
    expect(godsFejlTekst('GODS_FORVENTNING_MODSTRIDENDE: x')).toBeNull();
  });
  it('null ved intet match', () => {
    expect(godsFejlTekst('noget andet')).toBeNull();
  });
});

describe('godsFejlTekst: embeder (#552)', () => {
  // Databasens egne beskeder; redaktøren må ikke se koder eller id'er.
  const FEJL: Array<[string, string]> = [
    ['EMBEDE_ROLLE: et embede skal have en rolle', 'Skriv en rolle. Ord, som systemet selv bruger, fx »afbildet«, kan ikke bruges.'],
    ['EMBEDE_PERIODE: perioden »s.å.« indeholder intet årstal', 'Perioden mangler et årstal. Skriv et årstal, eller lad feltet stå tomt.'],
    ['EMBEDE_PERIODE: perioden »1760-1750« slutter før den starter', 'Perioden slutter, før den starter. Ret årstallene, og gem igen.'],
    ['EMBEDE_CITAT_TOMT: et embede skal have bogens formulering som citat', 'Skriv bogens ordlyd, før du gemmer.'],
    ['KILDE_UKENDT: kilden 900001 findes ikke (side »12«)', 'Der mangler en gyldig kilde. Vælg en kilde, og gem igen.'],
    ['ORGANISATION_FINDES_IKKE: organisation 900001 findes ikke', 'Organisationen findes ikke længere. Hent siden igen, og vælg en anden.'],
    ['PERSON_FINDES_IKKE: person 900001 findes ikke', 'Person 900001 findes ikke.'],
    ['RELATION_FINDES_IKKE: relation 900001 findes ikke', 'Forbindelsen findes ikke længere. Hent siden igen.'],
    ['EMBEDE_FORKERT_SLAGS: relation 900001 er person → estate og ikke et embede (person → organisation)', 'Det er ikke et embede og kan ikke rettes her.'],
    ['EMBEDE_KILDE_UKLAR: den valgte påstand for embede 900001 har 2 citationer; præcis én kræves',
      'Det er ikke afklaret, hvilken kilde embedet bygger på, så det kan ikke rettes her. Er det dit eget, så fjern det, og tilføj det igen med kilde.'],
    ['EMBEDE_KILDE_UKLAR: embede 900001 har ingen afklaret konklusion, der vælger en af dets egne påstande',
      'Det er ikke afklaret, hvilken kilde embedet bygger på, så det kan ikke rettes her. Er det dit eget, så fjern det, og tilføj det igen med kilde.'],
    ['EMBEDE_AENDRET_IMENS: embedet er ændret af en anden, siden du åbnede det', 'Embedet er ændret, siden du åbnede det, så intet er gemt. Hent siden igen, og prøv på ny.'],
    ['EMBEDE_FORVENTNING_MANGLER: rolle, periode_raw, period_type og valgt_assertion_id skal alle være med', 'Intet er gemt. Hent siden igen, og prøv på ny.'],
    ['EMBEDE_UAENDRET: embede 900001 har allerede denne rolle, periode og »nævnt som«', 'Der er ikke ændret noget, så intet er gemt. Ret rollen, perioden eller »nævnt som«.'],
  ];
  for (const [besked, tekst] of FEJL) {
    it(besked.split(':')[0], () => expect(godsFejlTekst(besked)).toBe(tekst));
  }
  it('hver embede- og organisationskode i databasen har sin egen sætning', () => {
    const schema = readFileSync(fileURLToPath(new URL('../../../../schema.sql', import.meta.url)), 'utf-8');
    const koder = new Set([...schema.matchAll(/RAISE EXCEPTION '((?:EMBEDE|ORGANISATION)_[A-Z_]+):/g)].map((m) => m[1]));
    expect(koder.size).toBeGreaterThan(8);
    for (const k of koder) expect(godsFejlTekst(`${k}: intern tekst 900001`), k).not.toContain('intern tekst');
  });
});

describe('godsFejlTekst: ret et ejerforhold (#552)', () => {
  it.each([
    ['EJERFORHOLD_UAENDRET: relation 900001 har allerede rollen ejer og perioden »1730«', 'Der er ikke ændret noget, så intet er gemt. Ret rollen eller perioden.'],
    ['EJERFORHOLD_KILDE_UKLAR: den valgte påstand for ejerforhold 900001 har 2 citationer; præcis én kræves',
      'Det er ikke afklaret, hvilken kilde ejerforholdet bygger på, så intet er gemt.'],
    ['ESTATE_FLYT_SAMTIDIG: relation 900001 blev ændret undervejs; prøv igen', 'Et ejerforhold blev ændret, mens du gemte, så intet er gemt. Hent siden igen, og prøv på ny.'],
  ])('%s', (besked, tekst) => expect(godsFejlTekst(besked)).toBe(tekst));
});

describe('godsFejlTekst: ejerforholdets koder uden id', () => {
  it.each([
    ['EJERFORHOLD_PERIODE: perioden »x« indeholder intet årstal', 'Perioden mangler et årstal. Skriv et årstal, eller lad feltet stå tomt.'],
    ['EJERFORHOLD_PERIODE: perioden »1800-1700« slutter før den starter', 'Perioden slutter, før den starter. Ret årstallene, og gem igen.'],
    ['EJERFORHOLD_ROLLE: kun et forhold person → gods kan rettes (relation 12 er person → estate, rolle x; ny rolle y)',
      'Kun forholdene ejer, medejer, panthaver, forpagter og lejer kan rettes her. Intet er gemt.'],
    ['ESTATE_IKKE_GODS: gods 12 er markeret »ikke et gods« og kan ikke få ejerforhold',
      'Posten er markeret »ikke et gods«, så det kan ikke lade sig gøre. Intet er gemt.'],
    ['ESTATE_IKKE_GODS: gods 12 indgår i en sammenlægning og kan ikke markeres »ikke et gods«',
      'Godset indgår i en sammenlægning og kan ikke markeres »ikke et gods«. Intet er gemt.'],
  ])('%s', (raa, tekst) => expect(godsFejlTekst(raa)).toBe(tekst));
});
