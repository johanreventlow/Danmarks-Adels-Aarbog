// Formatet på forsidens færdigpakkede fil (spec 2026-11-24-forside-data-cache-design.md). Versionen hæves, når formen
// ændres, så en gammel fil i CDN'et afvises efter en deploy.
import type { BioRaekker } from '../feedAux';
import type { HaendelseRowsResult } from '../haendelser';
import type { LivsdatoRows, StoryRowsResult, SubjektRow } from './kilder';

export const FORSIDE_DATA_VERSION = 3; // 2: billed-delen (spor 2). 3: kun det, bladene kan vise (slank.ts)

// En del af filen: `data: null` = delen kunne slet ikke hentes; `komplet: false` med data = noget mangler (fx en bid
// biografier). Et ufuldstændigt resultat er aldrig bevis for fravær.
export type Del<T> = { komplet: boolean; data: T | null };

export type ForsideData = {
  version: typeof FORSIDE_DATA_VERSION;
  genereret: string; // ISO-tidspunkt
  personIder: string[]; // de person-rækker, gæsten kunne se, da filen blev bygget
  // Biografier og livsdatoer kun for forside-kandidaterne (kandidater.ts, #607 pkt 1c); `komplet` gælder dem. Feedet
  // bygger kun kort om forsideværdige personer, som altid er kandidater.
  bios: Del<BioRaekker>;
  haendelser: Del<HaendelseRowsResult>;
  livsdato: Del<LivsdatoRows>;
  historier: Del<StoryRowsResult>;
  naevnt: Del<SubjektRow[][]>;
  billeder: Del<string[]>; // rå person-id'er med mindst ét gæste-synligt billede
};
