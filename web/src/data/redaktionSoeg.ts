// Søgningen på tværs af redaktionens slags (#552, etape 3): samme rækker og regler som listerne, så »Vis alle« viser samme antal.
import { compareDanish } from '@daa/core';
import type { ListeRaekke } from '../redaktion/slags';
import { kunAarstal, soegRaekker } from './redaktionLister';

export const SOEGE_SLAGS = ['person', 'family', 'estate', 'steder', 'org', 'source'] as const;
export type SoegeKilde = ListeRaekke[] | 'henter' | 'fejl';
/** ikkeMed: der er kun søgt på et årstal, og slagsen har ingen. traef er de første fem af iAlt. */
export type SoegeGruppe = { slags: string; tilstand: 'henter' | 'fejl' | 'klar' | 'ikkeMed'; traef: ListeRaekke[]; iAlt: number };

export function byggGrupper(kilder: Partial<Record<string, SoegeKilde>>, q: string): SoegeGruppe[] {
  return SOEGE_SLAGS.flatMap((slags): SoegeGruppe[] => {
    const kilde = kilder[slags];
    if (!kilde) return [];
    if (kunAarstal(q, slags)) return [{ slags, tilstand: 'ikkeMed', traef: [], iAlt: 0 }];
    if (!Array.isArray(kilde)) return [{ slags, tilstand: kilde, traef: [], iAlt: 0 }];
    const fundne = q.trim() ? soegRaekker(kilde, q, slags).sort((a, b) => compareDanish(a.navn, b.navn)) : [];
    return [{ slags, tilstand: 'klar', traef: fundne.slice(0, 5), iAlt: fundne.length }];
  });
}
