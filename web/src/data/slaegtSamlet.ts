// Hele slægtens rækker i to kald (#622 trin 4, del C): hentSlaegtSamlet i @daa/core, fælles med mobilen. Her er kun webbens tilbagefald.
import { hentSlaegtSamlet as hentFraKernen, SlaegtKanIkkeBruges, type SlaegtRaekker } from '@daa/core';
import type { Sb } from './forside/kilder';
import { kanGaaOver, medGenforsoeg } from './genforsoeg';

export type { FamilierSvar, PersonerSvar, SlaegtRaekker } from '@daa/core';

/** null: databasen kan ikke svare samlet, og rækkerne skal hentes fra tabellerne. Enhver anden fejl afviser efter ét genforsøg: en presset database
 * må ikke få tabelvejens mange kald oveni. */
export async function hentSlaegtSamlet(sb: Sb): Promise<SlaegtRaekker | null> {
  try {
    return await hentFraKernen(sb, { medGenforsoeg, kanGaaOver });
  } catch (e) {
    if (!(e instanceof SlaegtKanIkkeBruges)) throw e;
    console.warn('[loadModel] henter slægten fra tabellerne:', e.message);
    return null;
  }
}
