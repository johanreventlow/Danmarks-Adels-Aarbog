import { GODS_ROLLER } from './estates';

// Delte regler for »Tilføj ejer« (red_tilfoej_ejerforhold), fælles for web og mobil (#749).

const ROLLE_LABEL: Record<(typeof GODS_ROLLER)[number], string> = {
  ejer: 'Ejer', medejer: 'Medejer', panthaver: 'Panthaver', forpagter: 'Forpagter', lejer: 'Lejer',
};

// Rollerne bygges af GODS_ROLLER — ingen anden rolleliste.
export const EJERFORHOLD_ROLLER: readonly { kode: string; label: string }[] =
  GODS_ROLLER.map((kode) => ({ kode, label: ROLLE_LABEL[kode] }));

// Et ejerforhold kræver person, rolle, kilde og bogens ordlyd (kilde og citat er påkrævet, så koblingen kan efterprøves).
export function ejerforholdKanGemmes(f: {
  personId: string | null; rolle: string; sourceId: string | number | null; citat: string;
}): boolean {
  return !!f.personId && f.rolle !== '' && f.sourceId !== null && f.sourceId !== '' && f.citat.trim() !== '';
}

// Egne sætninger, hvor databasens forklaring nævner id'er og feltnavne (#552).
const EGNE_FEJL: Readonly<Record<string, string>> = {
  EMBEDE_ROLLE: 'Skriv en rolle. Ord, som systemet selv bruger, fx »afbildet«, kan ikke bruges.',
  EMBEDE_PERIODE: 'Perioden mangler et årstal. Skriv et årstal, eller lad feltet stå tomt.',
  EMBEDE_CITAT_TOMT: 'Skriv bogens ordlyd, før du gemmer.',
  EMBEDE_FORKERT_SLAGS: 'Det er ikke et embede og kan ikke rettes her.',
  EMBEDE_KILDE_UKLAR: 'Det er ikke afklaret, hvilken kilde embedet bygger på, så det kan ikke rettes her. Er det dit eget, så fjern det, og tilføj det igen med kilde.',
  EMBEDE_AENDRET_IMENS: 'Embedet er ændret, siden du åbnede det, så intet er gemt. Hent siden igen, og prøv på ny.',
  EMBEDE_FORVENTNING_MANGLER: 'Intet er gemt. Hent siden igen, og prøv på ny.',
  EMBEDE_UAENDRET: 'Der er ikke ændret noget, så intet er gemt. Ret rollen, perioden eller »nævnt som«.',
  EJERFORHOLD_PERIODE: 'Perioden mangler et årstal. Skriv et årstal, eller lad feltet stå tomt.',
  EJERFORHOLD_ROLLE: 'Kun forholdene ejer, medejer, panthaver, forpagter og lejer kan rettes her. Intet er gemt.',
  ESTATE_IKKE_GODS: 'Posten er markeret »ikke et gods«, så det kan ikke lade sig gøre. Intet er gemt.',
  EJERFORHOLD_UAENDRET: 'Der er ikke ændret noget, så intet er gemt. Ret rollen eller perioden.',
  EJERFORHOLD_KILDE_UKLAR: 'Det er ikke afklaret, hvilken kilde ejerforholdet bygger på, så intet er gemt.',
  ESTATE_FLYT_SAMTIDIG: 'Et ejerforhold blev ændret, mens du gemte, så intet er gemt. Hent siden igen, og prøv på ny.',
  ORGANISATION_FINDES_IKKE: 'Organisationen findes ikke længere. Hent siden igen, og vælg en anden.',
  RELATION_FINDES_IKKE: 'Forbindelsen findes ikke længere. Hent siden igen.',
  KILDE_UKENDT: 'Der mangler en gyldig kilde. Vælg en kilde, og gem igen.',
};

// Godsfunktionerne (#471) kaster »KODE: forklaring på dansk« — returnér forklaringen uden koden, ellers null.
export function godsFejlTekst(message: string): string | null {
  const egen = /\b(EMBEDE_[A-Z_]+|ORGANISATION_[A-Z_]+|EJERFORHOLD_[A-Z_]+|ESTATE_FLYT_SAMTIDIG|ESTATE_IKKE_GODS|RELATION_FINDES_IKKE|KILDE_UKENDT): ([^\n]+)/.exec(message);
  if (egen && EGNE_FEJL[egen[1]]) {
    // Perioderne har to årsager, og »ikke et gods« har en særlig ved sammenlægning.
    if (egen[1] === 'ESTATE_IKKE_GODS' && egen[2].includes('kan ikke markeres')) return 'Godset indgår i en sammenlægning og kan ikke markeres »ikke et gods«. Intet er gemt.';
    if (egen[1].endsWith('_PERIODE') && egen[2].includes('slutter før')) return 'Perioden slutter, før den starter. Ret årstallene, og gem igen.';
    return EGNE_FEJL[egen[1]];
  }
  const m = /\b(?:EMBEDE_[A-Z_]+|ORGANISATION_[A-Z_]+|ESTATE_[A-Z_]+|EJERFORHOLD_[A-Z_]+|KILDE_[A-Z_]+|PERSON_FINDES_IKKE|RELATION_BOGENS_UDSAGN|STED_AENDRET_IMENS|GODS_AENDRET_IMENS): ([^\n]+)/.exec(message);
  if (!m) return null;
  return m[1].charAt(0).toUpperCase() + m[1].slice(1) + (/[.)]$/.test(m[1]) ? '' : '.');
}
