// Har den bog, redaktøren angiver som »bogens ord«, allerede oplysningen med en anden værdi (#552)? Så er en af de to læst
// forkert, og bogen må ikke stå med begge. Fælles for »Jeg har en bedre oplysning« og »Tilføj«.
import { DATO_TYPER, faktaVaerdierEns, type PublicPersonFactRow } from '@daa/core';
import type { KildeValg } from '../../components/KildeFelt';
import type { Skrevet } from './OplysningForm';

export const tekstAf = (r: PublicPersonFactRow): string => r.vaerdi_tekst ?? r.date_raw ?? '';

/** Bogens egne udsagn blandt rækkerne, når kilden er den bog og »bogens ord«. */
export const kildebogensUdsagn = (k: KildeValg, rows: PublicPersonFactRow[]): PublicPersonFactRow[] =>
  (k.bogensOrd !== true || k.sourceId === null ? [] : rows.filter((r) => String(r.source_id) === String(k.sourceId) && r.udgavens_ord !== false));

/** Er det skrevne det, bogen står med? Kun skrivemåden må være en anden. */
export function sammeSomBogen(r: PublicPersonFactRow, s: Skrevet): boolean {
  const vaerdi = faktaVaerdierEns(r.faktatype, s.vaerdi, tekstAf(r))
    || (DATO_TYPER.has(r.faktatype) && r.date_raw !== null && faktaVaerdierEns(r.faktatype, s.vaerdi, r.date_raw));
  return vaerdi && (s.dato.trim() === '' || (r.date_raw !== null && faktaVaerdierEns('fødsel', s.dato, r.date_raw)));
}

/** Modsiger det skrevne alt, bogen selv står med? Tomt felt og tom bog modsiger intet. */
export const modsigerBogen = (egne: PublicPersonFactRow[], s: Skrevet): boolean =>
  s.vaerdi.trim() !== '' && egne.length > 0 && !egne.some((r) => sammeSomBogen(r, s));
