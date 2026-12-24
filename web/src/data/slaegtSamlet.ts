// Hele slægtens rækker i to kald (#622 trin 4, del C): public_slaegt_personer og public_slaegt_familier (schema.sql) svarer med de rækker, som
// slaegtTabeller.ts henter side for side, i samme orden. Aftalen om felterne: docs/superpowers/plans/2026-12-23-samlet-hentning-622.md.
import { erUkendtFunktion } from '@daa/core';
import type { ForaeldreUkendtRaekker, ModelMedlemRaekke, ModelPersonRaekke, ModelRaekker } from './bygModel';
import type { Sb } from './forside/kilder';
import { kanGaaOver, medGenforsoeg } from './genforsoeg';
import { evidensRaekker, type KredsRaekker } from './kreds';

/** De rækker, der følger slægten; de små tabeller (linjer, kilder, koordinater) hentes for sig. */
export type SlaegtRaekker = Pick<ModelRaekker,
  'persons' | 'members' | 'sammeSom' | 'postRows' | 'adelsnavne' | 'skilsmisser' | 'foedenavne' | 'foraeldreUkendt'>;

const VERSION = 1;
export type PersonerSvar = { version: typeof VERSION; personer: ModelPersonRaekke[] };
export type FamilierSvar = Pick<KredsRaekker, 'samme_som' | 'postmarkeringer' | 'skilsmisser' | 'foedenavne' | 'adelsnavne'> & {
  version: typeof VERSION;
  familiemedlemmer: ModelMedlemRaekke[];
  foraeldre_ukendt: {
    fakta: ForaeldreUkendtRaekker['facts'];
    konklusioner: ForaeldreUkendtRaekker['conclusions'];
    paastande: ForaeldreUkendtRaekker['assertions'];
    henvisninger: ForaeldreUkendtRaekker['citations'];
  };
};

// Databasen har ikke kaldet, eller den svarer i en form, denne udgave ikke kender.
class KanIkkeBruges extends Error {}

const hent = <T extends { version: number }>(navn: string, kald: () => PromiseLike<{ data: unknown; error: unknown }>): Promise<T> =>
  medGenforsoeg(navn, 500, async () => {
    const { data, error } = await kald();
    if (erUkendtFunktion(error)) throw new KanIkkeBruges(`${navn} findes ikke`);
    if (error) throw error;
    if ((data as T | null)?.version !== VERSION) throw new KanIkkeBruges(`${navn} svarede i en ukendt form`);
    return data as T;
  }, (e) => !(e instanceof KanIkkeBruges) && kanGaaOver(e));

/** null: databasen kan ikke svare samlet, og rækkerne skal hentes fra tabellerne. Enhver anden fejl afviser efter ét genforsøg: en presset database
 * må ikke få tabelvejens mange kald oveni. */
export async function hentSlaegtSamlet(sb: Sb): Promise<SlaegtRaekker | null> {
  try {
    // GET: kun da prøver Supabase-klienten selv igen ved netudfald og 503, som ved tabelopslagene.
    const [p, f] = await Promise.all([
      hent<PersonerSvar>('public_slaegt_personer', () => sb.rpc('public_slaegt_personer', {}, { get: true })),
      hent<FamilierSvar>('public_slaegt_familier', () => sb.rpc('public_slaegt_familier', {}, { get: true })),
    ]);
    const u = f.foraeldre_ukendt;
    return {
      persons: p.personer,
      members: f.familiemedlemmer,
      ...evidensRaekker(f),
      foraeldreUkendt: { facts: u.fakta, conclusions: u.konklusioner, assertions: u.paastande, citations: u.henvisninger },
    };
  } catch (e) {
    if (!(e instanceof KanIkkeBruges)) throw e;
    console.warn('[loadModel] henter slægten fra tabellerne:', e.message);
    return null;
  }
}
