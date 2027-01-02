// Henter hele slægtens rækker til publikums-web og bygger visningsmodellen af dem (bygModel.ts). Lean udgave af
// mobile/src/data/load.ts (kun det stamtræ + slægtskabsfinder behøver — ikke Aux/godser/våben).
import { supabase } from '../supabase';
import { coordinateRowToExtId, COORDINATES_RPC_RAEKKER, COORDINATES_RPC_SAMLET, fetchPublicCoordinates, navneformerPrSlaegt } from '@daa/core';
import { bygModel } from './bygModel';
import { hentFaellesTabeller, hentGodserTilKort, hentSkrivemaader } from './faellesTabeller';
import { tolerant } from './genforsoeg';
import { hentSlaegtSamlet, type SlaegtRaekker } from './slaegtSamlet';
import type { AppModel, RawEstate, RawExtId } from './types';

// childrenOf/parentsOf er flyttet til @daa/core (mobil-paritet, batch 6); re-eksport så web-imports er uændrede.
export { childrenOf, parentsOf } from '@daa/core';
// Forældreordenen bor sammen med familiebyggeren i @daa/core (#622); re-eksport af samme grund.
export { compareParentOrder } from '@daa/core';

// Mangler databasen de to samlede kald, hentes rækkerne fra tabellerne som før. Kun da hentes filen med tabelvejen. MIDLERTIDIGT (#622):
// tabelvejen fjernes 30 dage efter, at de samlede kald er taget i brug.
async function hentSlaegt(collapse: boolean): Promise<{ raekker: SlaegtRaekker; ufuldstaendig: boolean }> {
  const samlet = await hentSlaegtSamlet(supabase);
  if (samlet) return { raekker: samlet, ufuldstaendig: false };
  return (await import('./slaegtTabeller')).hentSlaegtFraTabeller({ collapse });
}

// Returnerer Model med samme_som-alias-map (canonicalIdById) + proveniens (mergedFrom på
// model.byId) stampet på. collapse: default true; redaktion slår FRA (collapse:false) for at slå
// navne op på de rå DB-poster (et foldet alias ville ellers mangle i model.byId) — spec §8.
export async function loadModel(opts?: { collapse?: boolean }): Promise<AppModel> {
  // Personer, familier og det, der hører til dem: to samlede kald. Startes først; de små tabeller hentes samtidig.
  const slaegtP = hentSlaegt(opts?.collapse !== false);
  const { tomtVedFejl, erUfuldstaendig } = tolerant();
  const [slaegt, extIds, faelles, estates, navneformer] = await Promise.all([
    slaegtP,
    // Linje/nr pr. person (grene) — tolerant: tabellen/kolonnerne kan mangle i ældre baser.
    // Review 15: log ved fejl, så en RLS/drifts-fejl ikke stiltiende ligner "ingen linjer"
    // (graceful degradation bevares, men degraderingen bliver synlig i konsol/telemetri).
    // 5c-2: koordinater fra public_person_source_coordinates (placement ved gældende membership, ellers legacy).
    // Bevidst intet fald tilbage til legacy-viewet: en fejlslagen deploy skal ses som manglende linjer, ikke skjules.
    // Kodereview 36 P2: ét kald (samlet jsonb); fald tilbage til rækkefunktionen via getAll, hvis DDL'en mangler.
    fetchPublicCoordinates(() => supabase.rpc(COORDINATES_RPC_SAMLET, {}, { get: true }), () => supabase.rpc(COORDINATES_RPC_RAEKKER))
      .then((rows) => rows.map(coordinateRowToExtId))
      .catch(tomtVedFejl<RawExtId>('[loadModel] public_person_source_coordinates utilgængelig — linjer/kilder degraderet:')),
    hentFaellesTabeller(tomtVedFejl),
    // estate (godser m. sted) er lille og bruges også af den ikke-geo gods-liste/tæller —
    // hentes eager. place+fact (den tunge geo-kæde, ca. 1.300 place-rækker efter kort spor 2) er UDSKUDT (review 27
    // P3): de hentes først af loadGeo() nedenfor, ved første kort-brug, ikke ved cold-start.
    hentGodserTilKort().catch(tomtVedFejl<RawEstate>('[loadModel] estate utilgængelig — ingen godskort:')),
    hentSkrivemaader(tomtVedFejl),
  ]);

  const { model, collapsed, karantaene } = bygModel({
    ...slaegt.raekker, ...faelles, extIds,
  }, { collapse: opts?.collapse !== false });
  if (karantaene.length) console.warn('[samme_som] karantæne (foldes ikke):', karantaene);

  return {
    ...model,
    ...(navneformer.length ? { navneformer: navneformerPrSlaegt(faelles.lineageRows, navneformer) } : {}),
    ...(slaegt.ufuldstaendig || erUfuldstaendig() ? { ufuldstaendig: true } : {}),
    // Kun her: kun hele slægten kan sige, hvilke grupper der ikke kunne foldes (kredsen kender kun poster omkring én person).
    sammeSomKarantaene: karantaene.flatMap((q) => q.members),
    // Geo-laget er tomt (bygModel) — place+fact hentes ikke ved cold-start. loadGeo() henter dem + bygger den rigtige Geo, kaldt af
    // web-laget ved første kort-brug (Godser-kort, Slægtens kort, livsrejse-minikort). Også koden hentes først da (startpakkens loft).
    loadGeo: async () => (await import('./slaegtGeo')).hentSlaegtGeo(supabase, estates, collapsed),
  };
}
