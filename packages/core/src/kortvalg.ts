// Kortets valg af slægter og det rolige overblik på afstand, fælles for web og mobil (decisions.md 2027-01-02).
import { besiddelsensSlaegter, slaegtensGeo, type LaeserSlaegt } from './slaegtsvisning';
import { valgtePersoner } from './soeg';
import type { Geo, Model } from './types';

/** Så mange slægter kan kortet vise på én gang og stadig læses. */
export const MAKS_KORTSLAEGTER = 4;

/** De valgte slægters steder og besiddelser. Uden valg er det alle slægter, også besiddelser uden slægt. */
export function valgteSlaegtersGeo(
  geo: Geo, model: Model, besiddelser: readonly { id: string; ejerIds?: readonly string[] | null }[], valgte: readonly string[], slaegter: readonly LaeserSlaegt[],
): Geo {
  const personer = valgtePersoner(model, valgte, slaegter);
  if (!personer) return geo;
  const egne = besiddelser.filter((e) => besiddelsensSlaegter(e, model, slaegter).some((s) => valgte.includes(s.slug)));
  return slaegtensGeo(geo, personer, new Set(egne.map((e) => e.id)));
}

/** Alle slægter, langt ude: tal pr. landsdel; tættere på: godserne i klynger; helt tæt på: alt. */
export type KortAfstand = 'landsdele' | 'godser' | 'alt';
export const LANDSDEL_MAX_ZOOM = 6.5;
export const GODSER_MAX_ZOOM = 9;
export function kortAfstand(zoom: number): KortAfstand {
  return zoom < LANDSDEL_MAX_ZOOM ? 'landsdele' : zoom < GODSER_MAX_ZOOM ? 'godser' : 'alt';
}
