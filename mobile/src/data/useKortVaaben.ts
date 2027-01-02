import { useMemo } from 'react';
import type { KortVaaben } from '../components/kort/daaKortProtokol';
import type { Slaegt } from './slaegter';
import type { Aux } from './types';
import { useSlaegtsVaaben } from './vaaben';

/** Navn og signeret billede til kortets våben, i slægternes orden. Kortet har fire pladser, så der er fire faste opslag. */
export function useKortVaaben(aux: Aux | null, slugs: readonly string[], slaegter: readonly Slaegt[]): (KortVaaben & { slug: string })[] {
  const u0 = useSlaegtsVaaben(aux, slugs[0] ?? '')?.maerke?.thumbUri || null;
  const u1 = useSlaegtsVaaben(aux, slugs[1] ?? '')?.maerke?.thumbUri || null;
  const u2 = useSlaegtsVaaben(aux, slugs[2] ?? '')?.maerke?.thumbUri || null;
  const u3 = useSlaegtsVaaben(aux, slugs[3] ?? '')?.maerke?.thumbUri || null;
  return useMemo(() => slugs.slice(0, 4).map((slug, i) => ({
    slug, navn: slaegter.find((s) => s.slug === slug)?.navn ?? '', uri: [u0, u1, u2, u3][i],
  })), [slugs, slaegter, u0, u1, u2, u3]);
}
