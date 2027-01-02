// Slægterne på forsiden og Hjem: højst seks, de fulgte først, så de senest besøgte og derefter listens egen rækkefølge. Resten står på /slaegter.
// Fulgte og besøgte er slugs gemt på enheden; et slug, læseren ikke kan se, springes over.
import type { LaeserSlaegt } from './slaegtsvisning';

export const MAKS_FORSIDESLAEGTER = 6;

export function forsideSlaegter<S extends Pick<LaeserSlaegt, 'slug'>>(slaegter: readonly S[], fulgte: readonly string[], besoegte: readonly string[], maks = MAKS_FORSIDESLAEGTER): S[] {
  const orden = new Set([...fulgte, ...besoegte, ...slaegter.map((s) => s.slug)]);
  return [...orden].flatMap((slug) => slaegter.find((s) => s.slug === slug) ?? []).slice(0, maks);
}

/** Følg eller følg ikke længere. Den nyeste står sidst, så de andre ikke flytter sig på forsiden. */
export function skiftFulgt(fulgte: readonly string[], slug: string): string[] {
  return fulgte.includes(slug) ? fulgte.filter((s) => s !== slug) : [...fulgte, slug];
}

/** Den gemte liste: slugs med komma imellem. Et enkelt slug (webbens gamle »senest besøgt«) er også en liste. */
export const laesSlugs = (raa: string | null): string[] => [...new Set((raa ?? '').split(',').filter(Boolean))];
