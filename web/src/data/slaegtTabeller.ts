// Hele slægtens rækker hentet fra tabellerne, side for side: vejen før de to samlede kald (slaegtSamlet.ts). Bruges kun, når databasen ikke har dem,
// og hentes derfor som sin egen fil. Slægtens medlemmer uden linje er ikke med: de tabeller kan klienten ikke læse, så de vises som før feltet fandtes. MIDLERTIDIGT (#622): fjernes 30 dage efter, at de samlede kald er taget i brug.
import { dbIder, getAll, type RawPostMarkering } from '@daa/core';
import { supabase } from '../supabase';
import { fetchLinjeAdelsnavne } from './adelsnavn';
import type { ForaeldreUkendtRaekker, ModelMedlemRaekke, ModelPersonRaekke } from './bygModel';
import { fetchFoedenavne } from './foedenavne';
import { getAllMedGenforsoeg, tolerant } from './genforsoeg';
import { hentSammeSomKanter, type SammeSomKant } from './sammeSomKanter';
import { fetchSkilsmisser } from './skilsmisser';
import type { SlaegtRaekker } from './slaegtSamlet';

export async function hentSlaegtFraTabeller({ collapse }: { collapse: boolean }): Promise<{ raekker: SlaegtRaekker; ufuldstaendig: boolean }> {
  const { tomtVedFejl, erUfuldstaendig } = tolerant();
  const [persons, members, ugifte, sammeSom, postRows, foraeldreUkendt, adelsnavne, skilsmisser, foedenavne] = await Promise.all([
    getAll<ModelPersonRaekke>(() => supabase.from('person').select('id,visning_navn,visning_fuldt_navn,visning_foedt,visning_doed,visning_floruit,visning_titel,koen,privat,levende').order('id')),
    getAll<ModelMedlemRaekke>(() => supabase.from('family_member').select('family_id,person_id,rolle,ordinal,konfidens').order('family_id').order('person_id').order('rolle')),
    getAllMedGenforsoeg<{ id: number | string }>('ugifte familier', () => supabase.from('family').select('id').eq('type', 'ugift union').order('id'))
      .catch(tomtVedFejl<{ id: number | string }>('[loadModel] ugifte familier utilgængelige — vises som gift:')),
    // samme_som-kanter (alias → kanonisk) til collapse — kun afklarede (review 37 Y2: kun samme_som-konklusionerne
    // hentes, og en fejl afviser loadModel efter ét genforsøg pr. kald i stedet for tavst at vise dubletpersoner).
    // Redaktionen (collapse: false) arbejder i det rå id-rum og henter dem slet ikke.
    collapse ? hentSammeSomKanter(supabase) : Promise.resolve([] as SammeSomKant[]),
    // #541: henvisnings- og fejlpost-markeringer (poster med anden post som mål) til foldning/noter; tolerant — fejler
    // opslaget, vises personerne uden markeringer.
    getAllMedGenforsoeg<RawPostMarkering>('postmarkeringer', () => supabase.from('relation').select('subjekt_id,objekt_id,rolle').eq('subjekt_type', 'person').eq('objekt_type', 'person').in('rolle', ['henviser_til', 'fejlpost_af']).order('id'))
      .catch(tomtVedFejl<RawPostMarkering>('[loadModel] postmarkeringer utilgængelige — ingen foldning:')),
    fetchParentsUnknownRows(),
    // Linjernes adelsnavn og fødenavnene: tolerante (tomt ved fejl). Skilsmisser: null ved fejl = ukendt.
    fetchLinjeAdelsnavne(),
    fetchSkilsmisser(),
    fetchFoedenavne(),
  ]);
  return { raekker: { persons, members, ugifteFamilier: ugifte.map((f) => f.id), sammeSom, postRows, foraeldreUkendt, adelsnavne, skilsmisser, foedenavne }, ufuldstaendig: erUfuldstaendig() };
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
      supabase.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact').eq('status', 'afklaret').in('target_id', dbIder(factIds)).order('id'),
    );
    const assertionIds = conclusions.map((c) => c.valgt_assertion_id).filter((v): v is number | string => v != null);
    if (!assertionIds.length) return { facts, conclusions, assertions: [], citations: [] };
    const [assertions, citations] = await Promise.all([
      getAll<ForaeldreUkendtRaekker['assertions'][number]>(() =>
        supabase.from('assertion').select('id,vaerdi_tekst').in('id', dbIder(assertionIds)).order('id')),
      getAll<ForaeldreUkendtRaekker['citations'][number]>(() =>
        supabase.from('citation').select('assertion_id,citat_tekst,source_id,side_trykt,source:source_id(udgave,titel)').in('assertion_id', dbIder(assertionIds)).order('id')),
    ]);
    return { facts, conclusions, assertions, citations };
  } catch (e) {
    console.warn('[loadModel] forældre_ukendt-markeringer utilgængelige — ingen kandidat-ringe:', e);
    return empty;
  }
}
