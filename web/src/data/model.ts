// Henter hele slægtens rækker til publikums-web og bygger visningsmodellen af dem (bygModel.ts). Lean udgave af
// mobile/src/data/load.ts (kun det stamtræ + slægtskabsfinder behøver — ikke Aux/godser/våben).
import { supabase } from '../supabase';
import { type RawPostMarkering, buildGeo, coordinateRowToExtId, COORDINATES_RPC_RAEKKER, COORDINATES_RPC_SAMLET, fetchPublicCoordinates, getAll, godserPaaKortet, estateKanonisk } from '@daa/core';
import { bygModel, type ForaeldreUkendtRaekker, type ModelMedlemRaekke, type ModelPersonRaekke } from './bygModel';
import { hentSammeSomKanter, type SammeSomKant } from './sammeSomKanter';
import { kanGaaOver, medGenforsoeg } from './genforsoeg';
import type { AppModel, RawEstate, RawExtId, RawFact, RawLineageContext, RawLineageScheme, RawLineageSchemeEntry, RawLineageSchemeEntryLineage, RawPlace, RawSource } from './types';
import { fetchLinjeAdelsnavne } from './adelsnavn';
import { fetchSkilsmisser } from './skilsmisser';
import { fetchFoedenavne } from './foedenavne';
import { hentGeoDatoer, hentGeoDetaljer, hentGeoEjerskaber } from './geoDatoer';

// getAll til opstartens tolerante kald: ét genforsøg efter 500 ms, hvis fejlen kan gå over (#444 §3).
const getAllMedGenforsoeg = <T,>(hvad: string, makeQuery: Parameters<typeof getAll<T>>[0]) =>
  medGenforsoeg(hvad, 500, () => getAll<T>(makeQuery), kanGaaOver);
const DATERBARE_PERSONFAKTA = new Set(['dåb', 'begravelse', 'bisættelse']);

// childrenOf/parentsOf er flyttet til @daa/core (mobil-paritet, batch 6); re-eksport så web-imports er uændrede.
export { childrenOf, parentsOf } from '@daa/core';
// Forældreordenen bor sammen med familiebyggeren i @daa/core (#622); re-eksport af samme grund.
export { compareParentOrder } from '@daa/core';

// Returnerer Model med samme_som-alias-map (canonicalIdById) + proveniens (mergedFrom på
// model.byId) stampet på. collapse: default true; redaktion slår FRA (collapse:false) for at slå
// navne op på de rå DB-poster (et foldet alias ville ellers mangle i model.byId) — spec §8.
export async function loadModel(opts?: { collapse?: boolean }): Promise<AppModel> {
  // Start "forældre ukendt"-markerings-hentningen NU, så den overlapper hoved-batchen (dens
  // facts-probe har ingen data-afhængighed af canonicalIdById — kun buildParentsUnknown i bygModel har).
  const puRowsP = fetchParentsUnknownRows();
  // Linjernes adelsnavn (bogens formelle navneform) overlapper ligeledes hoved-batchen; tolerant (tomt ved fejl).
  const adelsnavneP = fetchLinjeAdelsnavne();
  // Skilsmisser (null ved fejl = ukendt, fail-closed downstream) overlapper ligeledes hoved-batchen.
  const skilsmisserP = fetchSkilsmisser();
  // Fødenavne til statuslinjen (tolerant: tomt ved fejl) overlapper ligeledes hoved-batchen.
  const foedenavneP = fetchFoedenavne();
  // Tilbagefaldet for et tolerant kald i hovedbatchen: advar, giv en tom liste og husk, at modellen er ufuldstændig
  // (#444 §3). Kun fejl, der kan gå over, huskes: mangler tabellen eller rettigheden, ville beskeden stå der altid.
  let ufuldstaendig = false;
  const tomtVedFejl = <T,>(besked: string) => (e: unknown): T[] => {
    console.warn(besked, e);
    if (kanGaaOver(e)) ufuldstaendig = true;
    return [];
  };
  const [persons, members, extIds, lineageRows, schemes, schemeEntries, schemeMappings, sources, sameAsEdges, estates, postRows] = await Promise.all([
    getAll<ModelPersonRaekke>(() => supabase.from('person').select('id,visning_navn,visning_fuldt_navn,visning_foedt,visning_doed,visning_floruit,visning_titel,koen,privat,levende').order('id')),
    getAll<ModelMedlemRaekke>(() => supabase.from('family_member').select('family_id,person_id,rolle,ordinal,konfidens').order('family_id').order('person_id').order('rolle')),
    // Linje/nr pr. person (grene) — tolerant: tabellen/kolonnerne kan mangle i ældre baser.
    // Review 15: log ved fejl, så en RLS/drifts-fejl ikke stiltiende ligner "ingen linjer"
    // (graceful degradation bevares, men degraderingen bliver synlig i konsol/telemetri).
    // 5c-2: koordinater fra public_person_source_coordinates (placement ved gældende membership, ellers legacy).
    // Bevidst intet fald tilbage til legacy-viewet: en fejlslagen deploy skal ses som manglende linjer, ikke skjules.
    // Kodereview 36 P2: ét kald (samlet jsonb); fald tilbage til rækkefunktionen via getAll, hvis DDL'en mangler.
    fetchPublicCoordinates(() => supabase.rpc(COORDINATES_RPC_SAMLET), () => supabase.rpc(COORDINATES_RPC_RAEKKER))
      .then((rows) => rows.map(coordinateRowToExtId))
      .catch(tomtVedFejl<RawExtId>('[loadModel] public_person_source_coordinates utilgængelig — linjer/kilder degraderet:')),
    // Linje-navne — lineage-tabellen findes måske ikke endnu (fallback til 'Linje {kode}').
    getAllMedGenforsoeg<RawLineageContext>('lineage', () => supabase.from('lineage').select('id,source_id,kode,navn,canonical_label,slaegt_id,slaegtsnavn,parent_lineage_id').order('id')).catch(tomtVedFejl<RawLineageContext>('[loadModel] lineage utilgængelig — bruger linje-koder som navne:')),
    getAllMedGenforsoeg<RawLineageScheme>('lineage_scheme', () => supabase.from('lineage_scheme').select('id,slaegt_id,source_id,kind').order('id')).catch(tomtVedFejl<RawLineageScheme>('[loadModel] lineage schemes utilgængelige ikke — bruger kanonisk lineage-kontekst:')),
    getAllMedGenforsoeg<RawLineageSchemeEntry>('lineage_scheme_entry', () => supabase.from('lineage_scheme_entry').select('id,scheme_id,code,label').order('id')).catch(tomtVedFejl<RawLineageSchemeEntry>('[loadModel] lineage scheme entries utilgængelige ikke — bruger kanonisk lineage-kontekst:')),
    getAllMedGenforsoeg<RawLineageSchemeEntryLineage>('lineage_scheme_entry_lineage', () => supabase.from('lineage_scheme_entry_lineage').select('entry_id,lineage_id,relation_kind').order('entry_id').order('lineage_id').order('relation_kind')).catch(tomtVedFejl<RawLineageSchemeEntryLineage>('[loadModel] lineage scheme mapping utilgængelig ikke — bruger kanonisk lineage-kontekst:')),
    // Kilder (trykt værk) — til "Kilde i Aarbogen" pr. person.
    getAllMedGenforsoeg<RawSource>('source', () => supabase.from('source').select('id,slags,titel,udgave,aar,ekstern').order('id')).catch(tomtVedFejl<RawSource>('[loadModel] source utilgængelig — Kilde-i-Aarbogen degraderet:')),
    // samme_som-kanter (alias → kanonisk) til collapse — kun afklarede (review 37 Y2: kun samme_som-konklusionerne
    // hentes, og en fejl afviser loadModel efter ét genforsøg pr. kald i stedet for tavst at vise dubletpersoner).
    // Redaktionen (collapse: false) arbejder i det rå id-rum og henter dem slet ikke.
    opts?.collapse === false ? Promise.resolve([] as SammeSomKant[]) : hentSammeSomKanter(supabase),
    // estate (godser m. sted) er lille og bruges også af den ikke-geo gods-liste/tæller —
    // hentes eager. place+fact (den tunge geo-kæde, ca. 1.300 place-rækker efter kort spor 2) er UDSKUDT (review 27
    // P3): de hentes først af loadGeo() nedenfor, ved første kort-brug, ikke ved cold-start.
    // godssted_id (kort spor 2): stedet, hvis koordinat godsets nål står på; ellers sognet (sted_id), mærket omtrentlig.
    getAllMedGenforsoeg<RawEstate>('estate', () => supabase.from('estate').select('id,navn,slags,sted_id,godssted_id').order('id')).catch(tomtVedFejl<RawEstate>('[loadModel] estate utilgængelig — ingen godskort:')),
    // #541: henvisnings- og fejlpost-markeringer (poster med anden post som mål) til foldning/noter; tolerant — fejler
    // opslaget, vises personerne uden markeringer.
    getAllMedGenforsoeg<RawPostMarkering>('postmarkeringer', () => supabase.from('relation').select('subjekt_id,objekt_id,rolle').eq('subjekt_type', 'person').eq('objekt_type', 'person').in('rolle', ['henviser_til', 'fejlpost_af']).order('id'))
      .catch(tomtVedFejl<RawPostMarkering>('[loadModel] postmarkeringer utilgængelige — ingen foldning:')),
  ]);

  const [foraeldreUkendt, adelsnavne, skilsmisser, foedenavne] = await Promise.all([puRowsP, adelsnavneP, skilsmisserP, foedenavneP]);
  const { model, collapsed, karantaene } = bygModel({
    persons, members, extIds, lineageRows, schemes, schemeEntries, schemeMappings, sources, sammeSom: sameAsEdges, postRows,
    adelsnavne, skilsmisser, foedenavne, foraeldreUkendt,
  }, { collapse: opts?.collapse !== false });
  if (karantaene.length) console.warn('[samme_som] karantæne (foldes ikke):', karantaene);

  return {
    ...model,
    ...(ufuldstaendig ? { ufuldstaendig } : {}),
    // Geo-laget er tomt (bygModel) — place+fact hentes ikke ved cold-start. loadGeo() henter dem + bygger den rigtige Geo, kaldt af
    // web-laget ved første kort-brug (Godser-kort, Slægtens kort, livsrejse-minikort).
    loadGeo: async () => {
      let fejl = false;
      // Geo-lag: godser m. sted (allerede hentet ovenfor), ALLE steder, geo-bærende fakta. Alt tolerant
      // (tomt = ingen kortpunkter). Kort spor 2: også steder uden koordinat hentes (med parent_id, type og
      // koord_sikkerhed), så et sted kan låne sit overordnede steds punkt (effektivKoordinat i @daa/core);
      // .order('id') giver stabil paginering, når place har over 1000 rækker. Samme kald som mobilen.
      const [places, facts, godsRelationer, ejerskaber] = await Promise.all([
        getAll<RawPlace>(() => supabase.from('place').select('id,navn,lat,lon,parent_id,type,koord_sikkerhed,wikidata_qid,koord_kilde').order('id')).catch((e) => { console.warn('[loadModel] place utilgængelig — intet geo:', e); fejl = true; return [] as RawPlace[]; }),
        getAll<RawFact>(() => supabase.from('fact').select('id,subjekt_type,subjekt_id,faktatype,sted_id').not('sted_id', 'is', null).order('id')).catch((e) => { console.warn('[loadModel] fact utilgængelig — intet geo:', e); fejl = true; return [] as RawFact[]; }),
        // Sammenlagte godser (#471) får ingen nål; samme filtrerede opslag som fetchEstates. Fejler det, får ingen godser
        // en nål (personernes steder vises stadig), så kortet aldrig viser dublet-skallerne (afgørelse 29/11).
        getAll<{ subjekt_id: number; objekt_id: number; rolle: string | null }>(() => supabase.from('relation').select('subjekt_id,objekt_id,rolle')
          .eq('subjekt_type', 'estate').eq('objekt_type', 'estate').eq('rolle', 'sammenlagt_i').order('id'))
          .catch((e) => { console.warn('[loadModel] gods→gods-relationer utilgængelige — ingen godsnåle:', e); fejl = true; return null; }),
        hentGeoEjerskaber(supabase),
      ]);
      const { persons, unions } = collapsed.db;
      const synligePersoner = new Set(persons.map((p) => p.id));
      const synligeFamilier = new Set(unions
        .filter((u) => synligePersoner.has(u.p1) || (u.p2 != null && synligePersoner.has(u.p2)))
        .map((u) => u.id.replace(/^f/, '')));
      const datoFactIds: (number | string)[] = [];
      const detaljeFactIds: (number | string)[] = [];
      for (const f of facts) {
        if (f.id == null) continue;
        const type = f.faktatype?.toLowerCase() ?? '';
        const subjekt = String(f.subjekt_id);
        if (f.subjekt_type === 'person' && synligePersoner.has(collapsed.canonicalIdById[subjekt] ?? subjekt)) {
          if (DATERBARE_PERSONFAKTA.has(type)) {
            datoFactIds.push(f.id);
            detaljeFactIds.push(f.id);
          } else if (type === 'fødsel' || type === 'død') {
            detaljeFactIds.push(f.id);
          }
        } else if (f.subjekt_type === 'family' && type === 'vielse' && synligeFamilier.has(subjekt)) {
          datoFactIds.push(f.id);
          detaljeFactIds.push(f.id);
        }
      }
      const [datoer, detaljer] = await Promise.all([
        hentGeoDatoer(supabase, datoFactIds),
        hentGeoDetaljer(supabase, detaljeFactIds),
      ]);
      const sammenlagt = new Map((godsRelationer ?? []).map((r) => [String(r.subjekt_id), String(r.objekt_id)]));
      // Geo-lag bygget på den COLLAPSED + (RLS-)privat-filtrerede db.persons — samme mønster som mobile.
      const geo = buildGeo(
        // Ingen nål for »ikke et gods« eller en sammenlagt række (#471; godserPaaKortet i @daa/core, som mobilen).
        {
          facts, estates: godsRelationer ? godserPaaKortet(estates, godsRelationer) : [], places, persons, unions,
          datoer, detaljer, ejerskaber, estateIdKanonisk: (id) => estateKanonisk(id, sammenlagt),
          aeldreFamilier: collapsed.aeldreFamilier, // kortet viser kun nyeste udgaves vielsessted (#731)
        },
        collapsed.canonicalIdById,
      );
      return { geo, fejl };
    },
  };
}

// Hent de RÅ rækker til "forældre ukendt"-markeringer (faktatype 'forældre_ukendt' + afklaret
// konklusion + valgt assertions grad + citationens proveniens). Bevidst UDEN canonicalIdById, så
// den kan startes FØR collapse og overlappe hoved-batchen (buildParentsUnknown kanoniserer bagefter).
// Kæden er kort-cirkuleret på det (typisk lille/tomme) markerings-sæt. Tolerant — en fejl degraderer
// til tomme rækker (→ ingen kandidat-ringe), aldrig et brud på stamtræet.
async function fetchParentsUnknownRows(): Promise<ForaeldreUkendtRaekker> {
  const empty: ForaeldreUkendtRaekker = { facts: [], conclusions: [], assertions: [], citations: [] };
  try {
    const facts = await getAll<ForaeldreUkendtRaekker['facts'][number]>(() =>
      supabase.from('fact').select('id,subjekt_id').eq('subjekt_type', 'person').eq('faktatype', 'forældre_ukendt').order('id'),
    );
    if (!facts.length) return empty;
    const factIds = facts.map((f) => f.id);
    const conclusions = await getAll<ForaeldreUkendtRaekker['conclusions'][number]>(() =>
      supabase.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact').eq('status', 'afklaret').in('target_id', factIds).order('id'),
    );
    const assertionIds = conclusions.map((c) => c.valgt_assertion_id).filter((v): v is number | string => v != null);
    if (!assertionIds.length) return { facts, conclusions, assertions: [], citations: [] };
    const [assertions, citations] = await Promise.all([
      getAll<ForaeldreUkendtRaekker['assertions'][number]>(() =>
        supabase.from('assertion').select('id,vaerdi_tekst').in('id', assertionIds).order('id')),
      getAll<ForaeldreUkendtRaekker['citations'][number]>(() =>
        supabase.from('citation').select('assertion_id,citat_tekst,source_id,side_trykt,source:source_id(udgave,titel)').in('assertion_id', assertionIds).order('id')),
    ]);
    return { facts, conclusions, assertions, citations };
  } catch (e) {
    console.warn('[loadModel] forældre_ukendt-markeringer utilgængelige — ingen kandidat-ringe:', e);
    return empty;
  }
}
