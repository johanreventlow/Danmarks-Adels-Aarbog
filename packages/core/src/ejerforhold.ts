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

// Godsfunktionerne (#471) kaster »KODE: forklaring på dansk« — returnér forklaringen uden koden, ellers null.
export function godsFejlTekst(message: string): string | null {
  const m = /\b(?:ESTATE_[A-Z_]+|EJERFORHOLD_[A-Z_]+|KILDE_[A-Z_]+|PERSON_FINDES_IKKE|RELATION_BOGENS_UDSAGN|STED_AENDRET_IMENS|GODS_AENDRET_IMENS): ([^\n]+)/.exec(message);
  if (!m) return null;
  return m[1].charAt(0).toUpperCase() + m[1].slice(1) + (/[.)]$/.test(m[1]) ? '' : '.');
}
