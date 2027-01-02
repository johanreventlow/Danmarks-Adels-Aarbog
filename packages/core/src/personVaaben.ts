// Egen fil, så den ikke ligger i hjemmesidens startpakke (web/scripts/byg.test.mjs).
import type { PersonVaabenKobling, VaabenBaerer } from './vaabenOversigt';

/** Svaret fra public_personvaaben som koblinger. En anden form er en fejl, ikke »ingen våben«. */
export function laesPersonvaaben(svar: unknown): PersonVaabenKobling[] {
  const { baerere, arvinger } = (svar ?? {}) as {
    baerere?: { relation_id: number; person_id: number; vaaben_id: number; nedarves: boolean; navn: string | null; slaegter: number[] }[];
    arvinger?: [number, number][];
  };
  if (!Array.isArray(baerere) || !Array.isArray(arvinger)) throw new Error('PERSONVAABEN_SVAR_UGYLDIGT');
  return [
    ...baerere.map((b): PersonVaabenKobling => ({ ejerType: 'person', ejerId: String(b.person_id), vaabenId: String(b.vaaben_id),
      baerer: { relationId: String(b.relation_id), navn: b.navn ?? 'Person uden navn', nedarves: b.nedarves, slaegtIder: b.slaegter.map(String) } })),
    ...arvinger.map(([person, vaaben]): PersonVaabenKobling => ({ ejerType: 'person', ejerId: String(person), vaabenId: String(vaaben) })),
  ];
}

export const baererTekst = (b: VaabenBaerer): string => b.nedarves ? `${b.navn} og efterkommerne i mandslinjen` : b.navn;
