// De små tabeller, som er ens, uanset hvor mange personer der hentes: linjer, skemaer og kilder. Fælles for hele registret (model.ts) og for én
// slægts udsnit (udsnit.ts). Tolerant: fejler en af dem, bliver den tom, og modellen er ufuldstændig (genforsoeg.ts).
import { hentNavneformer, type Navneform } from '@daa/core';
import { supabase } from '../supabase';
import { getAllMedGenforsoeg, kanGaaOver, medGenforsoeg, type tolerant } from './genforsoeg';
import type { RawEstate, RawLineageContext, RawLineageScheme, RawLineageSchemeEntry, RawLineageSchemeEntryLineage, RawSource } from './types';

type TomtVedFejl = ReturnType<typeof tolerant>['tomtVedFejl'];

export const hentFaellesTabeller = async (tomtVedFejl: TomtVedFejl) => {
  const [lineageRows, schemes, schemeEntries, schemeMappings, sources] = await Promise.all([
    // Linje-navne — lineage-tabellen findes måske ikke endnu (fallback til 'Linje {kode}').
    getAllMedGenforsoeg<RawLineageContext>('lineage', () => supabase.from('lineage').select('id,source_id,kode,navn,canonical_label,slaegt_id,slaegtsnavn,parent_lineage_id').order('id')).catch(tomtVedFejl<RawLineageContext>('[loadModel] lineage utilgængelig — bruger linje-koder som navne:')),
    getAllMedGenforsoeg<RawLineageScheme>('lineage_scheme', () => supabase.from('lineage_scheme').select('id,slaegt_id,source_id,kind').order('id')).catch(tomtVedFejl<RawLineageScheme>('[loadModel] lineage schemes utilgængelige ikke — bruger kanonisk lineage-kontekst:')),
    getAllMedGenforsoeg<RawLineageSchemeEntry>('lineage_scheme_entry', () => supabase.from('lineage_scheme_entry').select('id,scheme_id,code,label').order('id')).catch(tomtVedFejl<RawLineageSchemeEntry>('[loadModel] lineage scheme entries utilgængelige ikke — bruger kanonisk lineage-kontekst:')),
    getAllMedGenforsoeg<RawLineageSchemeEntryLineage>('lineage_scheme_entry_lineage', () => supabase.from('lineage_scheme_entry_lineage').select('entry_id,lineage_id,relation_kind').order('entry_id').order('lineage_id').order('relation_kind')).catch(tomtVedFejl<RawLineageSchemeEntryLineage>('[loadModel] lineage scheme mapping utilgængelig ikke — bruger kanonisk lineage-kontekst:')),
    // Kilder (trykt værk) — til "Kilde i Aarbogen" pr. person.
    getAllMedGenforsoeg<RawSource>('source', () => supabase.from('source').select('id,slags,titel,udgave,aar,ekstern').order('id')).catch(tomtVedFejl<RawSource>('[loadModel] source utilgængelig — Kilde-i-Aarbogen degraderet:')),
  ]);
  return { lineageRows, schemes, schemeEntries, schemeMappings, sources };
};

// godssted_id (kort spor 2): stedet, hvis koordinat godsets nål står på; ellers sognet (sted_id), mærket omtrentlig.
export const hentGodserTilKort = (): Promise<RawEstate[]> =>
  getAllMedGenforsoeg<RawEstate>('estate', () => supabase.from('estate').select('id,navn,slags,sted_id,godssted_id').order('id'));

export const hentSkrivemaader = (tomtVedFejl: TomtVedFejl): Promise<Navneform[]> =>
  medGenforsoeg('navneformer', 500, () => hentNavneformer(supabase), kanGaaOver).catch(tomtVedFejl<Navneform>('[loadModel] navneformer utilgængelige — søger kun på navnet, som det står:'));
