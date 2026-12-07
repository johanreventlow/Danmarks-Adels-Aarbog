// Kortredaktøren (#602): læse-adapter over red_kortredaktoer_liste + små afledninger.
// Én jsonb-værdi (ikke underlagt max_rows). Id'er er strenge, som resten af webbens datalag.
import { effektivKoordinat, type RawPlace } from '@daa/core';
import { supabase } from '../supabase';

export type KortSted = {
  id: string;
  navn: string | null;
  type: string | null;
  parent_id: string | null;
  lat: number | null;
  lon: number | null;
  koord_kilde: string | null;
  koord_sikkerhed: string | null;
  wikidata_qid: string | null;
  fakta: number;
  godser: number;
  godssted_for: string[]; // id'er på de godser, der har stedet som godssted
  laast_7b: boolean;
};

export type KortGods = {
  id: string;
  navn: string | null;
  slags: string | null;
  sted_id: string | null;
  ejerforhold: number;
  laast_7b: boolean;
};

export type KortListe = { steder: KortSted[]; godser: KortGods[] };

export type KortStatus = 'eget' | 'laant' | 'mangler';

const strengEllerNull = (v: unknown): string | null => (v == null ? null : String(v));

export async function hentKortredaktoerListe(): Promise<KortListe> {
  const { data, error } = await supabase.rpc('red_kortredaktoer_liste');
  if (error) throw new Error(`Kunne ikke hente kortlisten: ${error.message}`);
  const d = (data ?? {}) as { steder?: Record<string, unknown>[]; godser?: Record<string, unknown>[] };
  const steder = (d.steder ?? []).map((s): KortSted => ({
    id: String(s.id),
    navn: (s.navn as string | null) ?? null,
    type: (s.type as string | null) ?? null,
    parent_id: strengEllerNull(s.parent_id),
    lat: (s.lat as number | null) ?? null,
    lon: (s.lon as number | null) ?? null,
    koord_kilde: (s.koord_kilde as string | null) ?? null,
    koord_sikkerhed: (s.koord_sikkerhed as string | null) ?? null,
    wikidata_qid: (s.wikidata_qid as string | null) ?? null,
    fakta: Number(s.fakta ?? 0),
    godser: Number(s.godser ?? 0),
    godssted_for: Array.isArray(s.godssted_for) ? s.godssted_for.map((v) => String(v)) : [],
    laast_7b: s.laast_7b === true,
  }));
  const godser = (d.godser ?? []).map((g): KortGods => ({
    id: String(g.id),
    navn: (g.navn as string | null) ?? null,
    slags: (g.slags as string | null) ?? null,
    sted_id: strengEllerNull(g.sted_id),
    ejerforhold: Number(g.ejerforhold ?? 0),
    laast_7b: g.laast_7b === true,
  }));
  return { steder, godser };
}

// Eget punkt, lånt fra forælderen (ét led) eller mangler. Land/region mangler altid (låner aldrig).
export function kortStatus(stedId: string, steder: Map<string, RawPlace>): { status: KortStatus; laantFra: string | null } {
  const e = effektivKoordinat(stedId, steder);
  if (!e) return { status: 'mangler', laantFra: null };
  if (e.laantFra != null) return { status: 'laant', laantFra: e.laantFra };
  return { status: 'eget', laantFra: null };
}

// Hvor mange poster der låner stedets punkt: steder uden eget punkt under det + godser på stedet.
// Vises før et punkt flyttes eller fjernes.
export function laanendeBoern(stedId: string, liste: KortListe): number {
  const boern = liste.steder.filter((s) => s.parent_id === stedId && (s.lat == null || s.lon == null)).length;
  const godser = liste.godser.filter((g) => g.sted_id === stedId).length;
  return boern + godser;
}
