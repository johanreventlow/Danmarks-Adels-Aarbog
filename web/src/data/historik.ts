// Ændringshistorikken: `hentHistorik` læser `red_historik` (panelet, #552). `fetchHistorik` nedenfor bruges kun af
// kortredaktørens kvittering, indtil den er lagt om.
// Ændringshistorik pr. person (issue #144) — læse-adapter over hist_for_subjekt.
// mapHistRow PORTERET fra mobile/src/data/redaktionRead.ts — hold i sync. Udvidet med
// erFortryd: et fortryd-sæt logger bevidst ingen child-events (red_fortryd_change_set
// nuller app.change_set_id under inverse-DML), så det kan ikke selv spilles baglæns —
// UI'et skjuler fortryd-knappen for dem i stedet for at tilbyde et tavst no-op.
// Redaktøren arbejder i det RÅ id-rum (loadModel({ collapse: false })), så historikken
// slås op på det rå person-id — ingen samme_som-kanonisering her (skrive-id-rummet).
import type { HistorikSaet } from '@daa/core';
import { supabase } from '../supabase';
import { formatTidspunkt } from './format';

export type HistPost = {
  id: string;
  hvem: string;
  hvornaar: string;
  resume: string;
  reverteret: boolean;
  erFortryd: boolean;
  undoKind?: 'change_set' | 'publication_event';
  canReverse?: boolean;
  blockingReason?: string | null;
  changeSetId?: string;
  sourceRecordRef?: string | null;
  legacyPublicationRef?: string | null;
  operation?: string | null;
  createdAt?: string;
};

type RawHist = {
  id: number;
  actor_navn: string | null;
  created_at: string;
  operation: string | null;
  summary: string | null;
  reverterer_id: number | null;
};

// revertedIds: id'er på rækker der ER blevet fortrudt af en ANDEN række i samme liste
// (review10 H2). r.reverterer_id peger omvendt — fra fortrydelsen TIL den fortrudte —
// så status kan ikke afgøres af rækken selv; den kræver hele listens reverterer_id-mængde.
export function mapHistRow(r: RawHist, revertedIds: ReadonlySet<number> = new Set()): HistPost {
  return {
    id: String(r.id),
    hvem: r.actor_navn ?? 'ukendt',
    // formatTidspunkt (delt m. OCR-historikken) frem for mobilens toLocaleString — samme
    // visuelle format i webbens to historik-flader vejer tungere end 1:1-porten her.
    hvornaar: formatTidspunkt(r.created_at),
    resume: r.summary ?? '(uden beskrivelse)',
    reverteret: revertedIds.has(r.id),
    erFortryd: r.operation === 'fortryd',
    undoKind: 'change_set',
    canReverse: !revertedIds.has(r.id) && r.operation !== 'fortryd',
    blockingReason: null,
    operation: r.operation,
    createdAt: r.created_at,
  };
}

export type HistorikType = 'person' | 'estate' | 'family' | 'organisation' | 'place' | 'source' | 'coat_of_arms' | 'media'
  | 'lineage' | 'slaegt';

/** En posts historik (`red_historik`), nyeste først. `foerId` = forrige sides `naeste_foer_id`. */
export async function hentHistorik(type: HistorikType, id: string, foerId?: number | null): Promise<{ saet: HistorikSaet[]; naeste_foer_id: number | null }> {
  const { data, error } = await supabase.rpc('red_historik', {
    p_type: type, p_id: Number(id), p_limit: 50, ...(foerId != null ? { p_foer_id: foerId } : {}),
  });
  if (error) throw new Error(error.message);
  const svar = data as { saet?: HistorikSaet[]; naeste_foer_id?: number | null } | null;
  if (!Array.isArray(svar?.saet)) throw new Error('Ugyldigt svar fra historikken.');
  return { saet: svar.saet, naeste_foer_id: svar.naeste_foer_id ?? null };
}

// godsIds (#602): for et sted (place) flettes også historikken for de godser, der ligger på stedet
// (kortplacering af et gods hører til stedets historik).
export async function fetchHistorik(personId: string, subjektType: 'person' | 'estate' | 'place' = 'person', godsIds: string[] = []): Promise<HistPost[]> {
  const parsedPersonId = Number(personId);
  const medGodser = subjektType === 'place' && godsIds.length > 0;
  const [genericResult, godsResult] = await Promise.all([
    supabase.rpc('hist_for_subjekt', { p_type: subjektType, p_id: parsedPersonId }),
    medGodser
      ? supabase.rpc('hist_for_subjekter', { p_type: 'estate', p_ids: godsIds.map(Number) })
      : Promise.resolve({ data: [], error: null }),
  ]);
  if (genericResult.error) throw new Error(genericResult.error.message);
  if (godsResult.error) throw new Error(godsResult.error.message);
  // Samme change_set kan stå i begge lister; id'et er entydigt, så dubletter fjernes.
  const set = new Map<number, RawHist>();
  for (const r of [...((genericResult.data ?? []) as RawHist[]), ...((godsResult.data ?? []) as RawHist[])]) set.set(r.id, r);
  const rows: RawHist[] = [...set.values()];
  const revertedIds = new Set(rows.map((r) => r.reverterer_id).filter((id): id is number => id != null));
  return rows
    .sort((a, b) => b.created_at.localeCompare(a.created_at))
    .map((r) => mapHistRow(r, revertedIds));
}
