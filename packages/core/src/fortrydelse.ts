// Hvilke gemte ændringssæt (historik) redaktøren kan fortryde — ren logik uden DOM/RN, delt af web og mobil.
// Listen HANDLINGER_MED_FORTRYD er bevist mod databasen: tests/sql/test-tillid-historik.sql (gruppen handling) prøver
// red_fortryd_change_set(cs, false) på hver handling og kræver, at rækkerne bagefter er som før. Drifttesten holder de to
// lister i trit med v_kan dér og med private.historik_handling_regel() i schema.sql.
import { vistTekstpublicering } from './historikTekst';

export type HistorikLinje = {
  slags: string;
  op: 'INSERT' | 'UPDATE' | 'DELETE';
  om: string | null;
  modpart: string | null;
  felt: string;
  foer: string | null;
  efter: string | null;
};
export type HistorikPostRef = { type: 'person' | 'estate' | 'place' | 'organisation' | 'media'; id: number; navn: string | null };
export type Tekstpublicering = {
  event_id: string;
  event_type: string;
  source_record_ref: string | null;
  legacy_publication_ref: string | null;
  kan_fortrydes: boolean;
  blokering: string | null;
};
export type HistorikSaet = {
  id: number;
  tidspunkt: string;
  aktoer: string | null;
  operation: string;
  handling: string | null;
  reverteret_af: number | null;
  reverterer_id: number | null;
  antal_poster: number;
  poster: HistorikPostRef[];
  linjer: HistorikLinje[];
  antal_linjer: number;
  tekstpublicering: Tekstpublicering[];
  /** En tekst i sættet er fjernet fra ændringsloggen (#783). Mangler fra en database uden rensningen. */
  renset?: boolean;
};

/** Handlinger, hvor databasen kan genskabe rækkerne (målt af SQL-beviset). */
export const HANDLINGER_MED_FORTRYD: ReadonlySet<string> = new Set([
  'kort_placer_gods',
  'kort_placer_sted',
  'red_edit_oplysning',
  'red_fjern_feed_pin',
  'red_fjern_ikke_samme_som',
  'red_fjern_media',
  'red_fjern_samme_som',
  'red_flyt_barn',
  'red_genopret_media',
  'red_hoerer_under',
  'red_ikke_samme_som',
  'red_kopier_ejerforhold',
  'red_opdater_media',
  'red_opret_estate',
  'red_opret_fakta',
  'red_opret_kilde',
  'red_opret_person',
  'red_opret_story',
  'red_opret_union',
  'red_opret_vaaben',
  'red_publicer_personer',
  'red_publicer_udgave',
  'red_rediger_story',
  'red_relation',
  'red_ret_ejerforhold',
  'red_ret_embede',
  'red_ret_ocr_felt',
  'red_ret_ocr_paastand',
  'red_saet_estate',
  'red_saet_portraet',
  'red_saet_vaaben',
  'red_saet_vaabenmaerke',
  'red_samme_som',
  'red_sammenlaeg_estate',
  'red_set_familie_konfidens',
  'red_set_familie_ordinal',
  'red_set_familie_type',
  'red_set_feed_pin',
  'red_set_haendelse_status',
  'red_set_koen',
  'red_set_konklusion',
  'red_set_levende',
  'red_set_media_rettigheder',
  'red_set_privat',
  'red_set_story_kilder',
  'red_set_story_status',
  'red_slet_familie',
  'red_slet_familie_link',
  'red_slet_medierelation_uden_evidens',
  'red_slet_oplysning',
  'red_slet_relation',
  'red_slet_sted',
  'red_slet_story',
  'red_tilbagetraek_fakta',
  'red_tilfoej_barn',
  'red_tilfoej_ejerforhold',
  'red_tilfoej_embede',
  'red_tilfoej_foraeldre_paastand',
  'red_tilfoej_navneform',
  'red_tilfoej_oplysning',
  'red_tilfoej_partner',
  'red_tilfoej_relation',
  'red_upsert_fakta',
  'red_upsert_narrativ',
  'red_vaelg_foraeldre',
  'sted_flyt_fakta',
  'sted_navneform_detalje',
  'sted_opret',
  'sted_ret',
  'sted_sammenlaeg',
]);

/** Handlinger uden »Fortryd«: databasen kan genskabe rækken, men ikke filen i Storage (+ dem, der fejler SQL-beviset). */
export const HANDLINGER_UDEN_FORTRYD: ReadonlySet<string> = new Set([
  'red_bekraeft_media_upload',
  'red_erstat_media_fil',
  'red_udrens_media',
  'red_upload_media',
]);

export type FortrydValg =
  | { slags: 'fortryd' }
  | { slags: 'tekst'; publicering: Tekstpublicering }
  | { slags: 'ingen'; tekst: string | null };

const IKKE_HERFRA = 'Kan ikke fortrydes herfra.';
// Kildens egen historik har ingen linjer, når en udgave eller personer publiceres.
const UDEN_EGNE_LINJER: ReadonlySet<string> = new Set(['red_publicer_personer', 'red_publicer_udgave']);

export function fortrydValg(s: HistorikSaet): FortrydValg {
  if (s.reverterer_id !== null) return { slags: 'ingen', tekst: null };
  if (s.reverteret_af !== null) return { slags: 'ingen', tekst: 'Fortrudt' };
  // Før antal_linjer: er begge sider af en ændring renset, har sættet ingen linjer.
  if (s.renset) return { slags: 'ingen', tekst: 'Kan ikke fortrydes: en tekst er fjernet.' };
  const publicering = vistTekstpublicering(s); // samme hændelse som i overskriften
  if (publicering) return publicering.kan_fortrydes ? { slags: 'tekst', publicering } : { slags: 'ingen', tekst: publicering.blokering };
  const h = s.handling;
  if (h === null) {
    if (s.antal_linjer === 0) return { slags: 'ingen', tekst: null };
    return {
      slags: 'ingen',
      tekst: s.antal_poster > 1 ? `Samlet ændring af ${s.antal_poster} poster. ${IKKE_HERFRA}` : IKKE_HERFRA,
    };
  }
  if (s.antal_linjer === 0 && !UDEN_EGNE_LINJER.has(h)) return { slags: 'ingen', tekst: null };
  if (h === 'red_erstat_media_fil') return { slags: 'ingen', tekst: 'Erstat filen igen' };
  if (HANDLINGER_MED_FORTRYD.has(h)) return { slags: 'fortryd' };
  return { slags: 'ingen', tekst: IKKE_HERFRA };
}

/** Postlisten vises, når sættet rører flere poster, eller den ene post ikke er den, man står på. */
export function skalVisePoster(s: HistorikSaet, valgt: { type: string; id: number } | null): boolean {
  if (s.antal_poster > 1) return true;
  if (s.antal_poster === 0 || valgt === null) return false;
  const p = s.poster[0];
  return !p || p.type !== valgt.type || p.id !== valgt.id;
}

// Sletninger, hvor teksten kun henviser til historikken og ikke til kvitteringen.
const SLETNING_MED_HISTORIE: ReadonlySet<string> = new Set([
  'red_slet_relation',
  'red_slet_medierelation_uden_evidens',
  'red_fjern_samme_som',
  'red_fjern_ikke_samme_som',
  'red_saet_vaaben',
  'red_slet_story',
]);

/**
 * Teksten i kvitteringen om, hvorvidt en gemt handling kan fortrydes. historikSted erstatter »under Historik«, når sættet
 * ikke står i den historik, man har foran sig; det ændrer ikke, om der loves noget.
 */
export function kanFortrydesTekst(handling: string, o?: { historikSted?: string }): string {
  if (HANDLINGER_UDEN_FORTRYD.has(handling)) return 'Kan ikke fortrydes.';
  if (!HANDLINGER_MED_FORTRYD.has(handling)) return IKKE_HERFRA;
  const sted = o?.historikSted ?? 'under Historik';
  if (SLETNING_MED_HISTORIE.has(handling)) return `Kan fortrydes ${sted}.`;
  return `Kan fortrydes i kvitteringen og ${sted}.`;
}
