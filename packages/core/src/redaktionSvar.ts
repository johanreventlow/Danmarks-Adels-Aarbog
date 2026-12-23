// Redaktionens svar »jeg har en bedre oplysning« og »tilføj« (#552): hvilken række rammes, og hvad ser læserne bagefter?
// Faktatyper er databasens stavemåde (»død«, »fødsel«, »navn«, »titel«); siden omsætter selv til feltnøgler.
import type { RedaktionsLinje, Rettemaal, Udgave } from './editionFacts';
import { leveaarVirkning } from './leveaar';
import type { LivsRaekke, Mistet } from './leveaar';

export type BedreMaal =
  | { slags: 'ret'; personId: string; factId: string; assertionId: string; udgave: Udgave | null }
  | { slags: 'opret'; personId: string; faktatype: string }
  | { slags: 'vaelg'; maal: Rettemaal[] } // flere mulige mål: redaktøren vælger og kalder igen med valgtFactId
  | { slags: 'lukket'; grund: 'egen' | 'omstridt' | 'uden-valg' };

export function maalForBedreOplysning(l: RedaktionsLinje, nyesteId: string, valgtFactId?: string): BedreMaal {
  if (l.spaerret) return { slags: 'lukket', grund: l.spaerret };
  let kandidater: Rettemaal[];
  if (valgtFactId !== undefined) {
    const valgt = l.maal.find((m) => m.factId === valgtFactId);
    if (!valgt) throw new Error(`Faktum ${valgtFactId} står ikke på linjen ${l.noegle}`);
    kandidater = [valgt];
  } else {
    kandidater = l.maal.filter((m) => m.personId === nyesteId);
    if (!kandidater.length) {
      if (l.faktatype === 'fødsel' || l.faktatype === 'død') return { slags: 'opret', personId: nyesteId, faktatype: l.faktatype };
      kandidater = l.maal;
    }
  }
  if (kandidater.length !== 1) return { slags: 'vaelg', maal: kandidater };
  const [m] = kandidater;
  if (m.spaerret) return { slags: 'lukket', grund: m.spaerret };
  if (m.egen) return { slags: 'lukket', grund: 'egen' };
  if (m.valgtAssertionId == null) return { slags: 'lukket', grund: 'uden-valg' };
  return { slags: 'ret', personId: m.personId, factId: m.factId, assertionId: m.valgtAssertionId, udgave: m.udgave };
}

export type LaeserVirkning = 'navn' | 'titel' | 'leveaar' | 'leveaar-maaske' | 'side' | 'side-og-leveaar' | 'ikke-endnu';

export const LAESER_TEKST: Record<LaeserVirkning, string> = {
  navn: 'Læserne ser den i navnet øverst',
  titel: 'Læserne ser den ved navnet øverst, hvis det er personens vigtigste titel',
  leveaar: 'Læserne ser den i leveårene',
  'leveaar-maaske': 'Læserne kan se den i årene ved navnet',
  side: 'Læserne ser den på siden',
  'side-og-leveaar': 'Læserne ser den på siden og i leveårene',
  'ikke-endnu': 'Læserne ser den ikke endnu',
};

// Hvor læserne ser det NYE svar, og hvilke slags oplysninger årene ved navnet holder op med at vise. `raekker` er
// personens rækker før svaret, i vilkårlig orden. En rettet oplysning kommer ikke på siden, hvor linjen viser bogens
// egne ord; en ny gør, men kun på den nyeste række (en ældres vises først under den udgave).
// Kendt grænse: bygger den hidtidige oplysning ikke på en udgave (fx kun en kirkebog), ser læserne også den rettede på
// siden. Det kan inputtet ikke afgøre, så svaret nævner kun årene.
export function laeserVirkning(a: {
  slags: 'ret' | 'opret'; faktatype: string; personId: string; nyesteId: string; nyesteHarTitel: boolean;
  vaerdi: string; dato: { min: string | null; max: string | null } | null; raekker: LivsRaekke[];
}): { virkning: LaeserVirkning; mistet: Mistet[] } {
  for (const id of [a.personId, a.nyesteId]) {
    if (!a.raekker.some((r) => r.id === id)) throw new Error(`Række ${id} er ikke blandt personens rækker`);
  }
  // leveårene regnes med den kanoniske (nyeste) række først
  const raekker = [...a.raekker].sort((x, y) => Number(y.id === a.nyesteId) - Number(x.id === a.nyesteId));
  const felt = a.faktatype === 'fødsel' ? 'foedsel' : a.faktatype === 'død' ? 'doed' : null;
  // alle andre daterede oplysninger kan flytte floruit (regen_person_floruit), også en navne- eller titeldato
  const { aendret, mistet } = leveaarVirkning(raekker, felt
    ? { id: a.personId, felt, vaerdi: a.vaerdi }
    : { id: a.personId, felt: 'anden-dato', slags: a.slags, min: a.dato?.min ?? null, max: a.dato?.max ?? null });
  const paaNyeste = a.personId === a.nyesteId;

  let virkning: LaeserVirkning;
  if (a.faktatype === 'navn') virkning = paaNyeste ? 'navn' : 'ikke-endnu';
  else if (a.faktatype === 'titel') virkning = paaNyeste || !a.nyesteHarTitel ? 'titel' : 'ikke-endnu';
  else if (aendret === 'maaske') virkning = 'leveaar-maaske';
  else if (a.slags === 'opret' && paaNyeste) virkning = aendret ? 'side-og-leveaar' : 'side';
  else virkning = aendret ? 'leveaar' : 'ikke-endnu';
  return { virkning, mistet };
}

// Kan svaret være »bogen er læst forkert«? Kun når kilden er udgaven selv, og påstanden står med bogens egne ord.
export function erLaesefejl(kilde: { sourceId: number | null; bogensOrd: boolean | null }, udgave: Udgave | null): boolean {
  return udgave != null && kilde.bogensOrd === true && kilde.sourceId != null && String(kilde.sourceId) === udgave.sourceId;
}
