// Kortredaktøren (#602): læse-adapter over red_kortredaktoer_liste + små afledninger.
// Én jsonb-værdi (ikke underlagt max_rows). Id'er er strenge, som resten af webbens datalag.
import { dbIder, effektivKoordinat, getAll, type RawPlace } from '@daa/core';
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

// Navnet på det overordnede sted, stedet vises ved på kortet, hvis dets eget punkt fjernes; null: så vises stedet ikke.
export function vistVedUdenPunkt(stedId: string, liste: KortListe): string | null {
  const steder = new Map<string, RawPlace>(liste.steder.map((s) => [s.id, s.id === stedId ? { ...s, lat: null, lon: null } : s]));
  return kortStatus(stedId, steder).laantFra;
}

// Hvor mange poster der låner stedets punkt: steder uden eget punkt under det + godser på stedet.
// Vises før et punkt flyttes eller fjernes.
export function laanendeBoern(stedId: string, liste: KortListe): number {
  const boern = liste.steder.filter((s) => s.parent_id === stedId && (s.lat == null || s.lon == null)).length;
  const godser = liste.godser.filter((g) => g.sted_id === stedId).length;
  return boern + godser;
}

// ---------- Hvad bruger stedet? (red_sted_brug, kun læsning) ----------
export type StedBrugKilde = { assertion_id: string; citation_id: string; valgt: boolean; kilde: string | null; side: string | null; citat: string | null };
export type StedBrugNarrativ = { kilde: string | null; side: string | null; uddrag: string };
export type StedBrugFaktum = {
  fact_id: string;
  faktatype: string;
  subjekt_type: string;
  subjekt_id: string;
  navn: string | null; // kun for personer
  levende: boolean | null; // for en familie: om en af partnerne er levende
  partnere: StedBrugPartner[] | null; // kun for familier (vielser m.m.)
  konklusion_status: string | null; // fx 'tilbagetrukket'
  dato_raw: string | null;
  date_min: string | null;
  date_max: string | null;
  kilder: StedBrugKilde[];
  narrativ: StedBrugNarrativ | null; // kun når ingen kilde har citattekst
};
export type StedBrugPartner = { person_id: string; navn: string | null; levende: boolean | null };
export type StedBrugEjer = { person_id: string; navn: string | null; periode_raw: string | null };
export type StedBrugGods = { id: string; navn: string | null; som: 'sted' | 'godssted'; ejere: StedBrugEjer[] };
export type StedBrugBarn = { id: string; navn: string | null; type: string | null };
export type StedBrug = {
  sted: { id: string; navn: string | null; type: string | null; parent_id: string | null; parent_navn: string | null };
  fakta: StedBrugFaktum[];
  godser: StedBrugGods[];
  boern: StedBrugBarn[];
  antal: { fakta: number; godser: number; boern: number };
  afkortet: boolean;
};

type Raa = Record<string, any>;
const raaListe = (v: unknown): Raa[] => (Array.isArray(v) ? (v as Raa[]) : []);

export async function hentStedBrug(placeId: string): Promise<StedBrug> {
  const { data, error } = await supabase.rpc('red_sted_brug', { p_place_id: Number(placeId) });
  if (error) throw new Error(`Kunne ikke hente stedets brug: ${error.message}`);
  const d = (data ?? {}) as Raa;
  const s = (d.sted ?? {}) as Raa;
  return {
    sted: { id: String(s.id ?? placeId), navn: strengEllerNull(s.navn), type: strengEllerNull(s.type), parent_id: strengEllerNull(s.parent_id), parent_navn: strengEllerNull(s.parent_navn) },
    fakta: raaListe(d.fakta).map((f): StedBrugFaktum => ({
      fact_id: String(f.fact_id),
      faktatype: String(f.faktatype ?? ''),
      subjekt_type: String(f.subjekt_type ?? ''),
      subjekt_id: String(f.subjekt_id),
      navn: strengEllerNull(f.navn),
      levende: typeof f.levende === 'boolean' ? f.levende : null,
      partnere: Array.isArray(f.partnere)
        ? raaListe(f.partnere).map((p): StedBrugPartner => ({ person_id: String(p.person_id), navn: strengEllerNull(p.navn), levende: typeof p.levende === 'boolean' ? p.levende : null }))
        : null,
      konklusion_status: strengEllerNull(f.konklusion_status),
      dato_raw: strengEllerNull(f.dato_raw),
      date_min: strengEllerNull(f.date_min),
      date_max: strengEllerNull(f.date_max),
      kilder: raaListe(f.kilder).map((k): StedBrugKilde => ({
        assertion_id: String(k.assertion_id), citation_id: String(k.citation_id ?? k.assertion_id), valgt: k.valgt === true,
        kilde: strengEllerNull(k.kilde), side: strengEllerNull(k.side), citat: strengEllerNull(k.citat),
      })),
      narrativ: f.narrativ && typeof f.narrativ === 'object'
        ? { kilde: strengEllerNull(f.narrativ.kilde), side: strengEllerNull(f.narrativ.side), uddrag: String(f.narrativ.uddrag ?? '') }
        : null,
    })),
    godser: raaListe(d.godser).map((g): StedBrugGods => ({
      id: String(g.id), navn: strengEllerNull(g.navn), som: g.som === 'godssted' ? 'godssted' : 'sted',
      ejere: raaListe(g.ejere).map((e): StedBrugEjer => ({ person_id: String(e.person_id), navn: strengEllerNull(e.navn), periode_raw: strengEllerNull(e.periode_raw) })),
    })),
    boern: raaListe(d.boern).map((b): StedBrugBarn => ({ id: String(b.id), navn: strengEllerNull(b.navn), type: strengEllerNull(b.type) })),
    antal: { fakta: Number(d.antal?.fakta ?? 0), godser: Number(d.antal?.godser ?? 0), boern: Number(d.antal?.boern ?? 0) },
    afkortet: d.afkortet === true,
  };
}

export type RegisterSted = {
  id: string;
  navn: string | null;
  type: string | null;
  parent_id: string | null;
  lat: number | null;
  lon: number | null;
  wikidata_qid: string | null;
};

export async function hentStedRegister(): Promise<RegisterSted[]> {
  const steder = await getAll(() =>
    supabase.from('place').select('id,navn,type,parent_id,lat,lon,wikidata_qid').order('id'),
  );
  return steder.map((sted) => ({ ...sted, id: String(sted.id), parent_id: strengEllerNull(sted.parent_id) }));
}

export type Navneform = {
  id: string;
  navneform: string;
  detalje: string | null;
  oprindelse: string;
  opslag: boolean;
  antal_fakta: number;
  detalje_redaktion: boolean;
};

export async function hentNavneformer(placeId: string): Promise<Navneform[]> {
  const { data, error } = await supabase.rpc('red_sted_navneformer', { p_place_id: Number(placeId) });
  if (error) throw new Error(`Kunne ikke hente stedets navneformer: ${error.message}`);
  return (data ?? []).map((form: Omit<Navneform, 'id'> & { id: number | string }) => ({
    ...form, id: String(form.id),
  }));
}

/** Alle steders navneformer til søgning: sted-id → navneformer. */
export async function hentAlleNavneformer(): Promise<Map<string, string[]>> {
  const { data, error } = await supabase.rpc('red_sted_navneformer_alle');
  if (error) throw new Error(`Kunne ikke hente stedernes navneformer: ${error.message}`);
  return new Map(Object.entries((data ?? {}) as Record<string, string[]>));
}

export async function hentStedTyper(): Promise<{ code: string; label: string }[]> {
  const { data, error } = await supabase.from('vocab').select('code,label').eq('scheme', 'place_type').order('label');
  if (error) throw new Error(`Kunne ikke hente stedtyper: ${error.message}`);
  return data ?? [];
}

export async function hentFaktaDetaljer(factIds: string[]): Promise<Map<string, string>> {
  if (factIds.length === 0) return new Map();
  const { data, error } = await supabase.from('fact_steddetalje').select('fact_id,detalje').in('fact_id', dbIder(factIds));
  if (error) throw new Error(`Kunne ikke hente begivenhedernes steddetaljer: ${error.message}`);
  return new Map((data ?? []).map((faktum) => [String(faktum.fact_id), faktum.detalje as string])); // viewet har kun rækker med en detalje
}
