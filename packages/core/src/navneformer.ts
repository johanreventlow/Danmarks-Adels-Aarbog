// Andre skrivemåder af et slægtsnavn (»Prøveflet« for »Prøvefleth«): faktummet `navneform` på slægtens rod, skrevet af red_tilfoej_navneform
// (docs/superpowers/specs/2026-12-28-navneformer-design.md, 3A og 3E). Databasen sætter navnene sammen; her bruges formerne kun til at søge og vise.
import { getAll } from './getAll';
import { personensSlaegter, slaegtsroedder } from './slaegtsregister';
import type { FamilieModel, Model } from './types';

type Id = number | string;
export type Navneform = { factId: string; linjeId: string; form: string };

// Supabase-klienten i web og mobil; kun den del, der bruges her.
// eslint-disable-next-line @typescript-eslint/no-explicit-any
type Klient = { from(tabel: string): { select(felter: string): any } };

/** Kun afklarede: en skrivemåde, der er taget ud, har konklusionen »tilbagetrukket«. Ét opslag, når der ingen er. */
export async function hentNavneformer(sb: Klient): Promise<Navneform[]> {
  const facts = await getAll<{ id: Id; subjekt_id: Id }>(() =>
    sb.from('fact').select('id,subjekt_id').eq('subjekt_type', 'lineage').eq('faktatype', 'navneform').order('id'));
  if (!facts.length) return [];
  const konklusioner = await getAll<{ target_id: Id; valgt_assertion_id: Id | null }>(() =>
    sb.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact').eq('status', 'afklaret')
      .in('target_id', facts.map((f) => f.id)).order('id'));
  const ider = konklusioner.flatMap((k) => (k.valgt_assertion_id == null ? [] : [k.valgt_assertion_id]));
  if (!ider.length) return [];
  const paastande = await getAll<{ id: Id; vaerdi_tekst: string | null }>(() =>
    sb.from('assertion').select('id,vaerdi_tekst').in('id', ider).order('id'));
  const tekst = new Map(paastande.map((a) => [String(a.id), a.vaerdi_tekst?.trim() ?? '']));
  const valgt = new Map(konklusioner.map((k) => [String(k.target_id), String(k.valgt_assertion_id)]));
  return facts.flatMap((f) => {
    const form = tekst.get(valgt.get(String(f.id)) ?? '');
    return form ? [{ factId: String(f.id), linjeId: String(f.subjekt_id), form }] : [];
  });
}

/** Skrivemåderne på hver slægts rod. En gren med sit eget slægtsnavn er ikke med. */
export function navneformerPrSlaegt(rows: Parameters<typeof slaegtsroedder>[0], former: readonly Navneform[]): Record<string, string[]> {
  const ud: Record<string, string[]> = {};
  for (const [slaegtId, rod] of Object.entries(slaegtsroedder(rows))) {
    const egne = former.filter((f) => f.linjeId === rod.id).map((f) => f.form);
    if (egne.length) ud[slaegtId] = egne;
  }
  return ud;
}

/** »Skrives også Prøveflet og Prøvevleth«; null uden skrivemåder. */
export function skrivesOgsaa(former: readonly string[] | undefined): string | null {
  if (!former?.length) return null;
  return `Skrives også ${[former.slice(0, -1).join(', '), former[former.length - 1]].filter(Boolean).join(' og ')}`;
}

// Skrivemåden som helt ord, uanset store bogstaver og bindestregs-tegn.
const somOrd = (form: string) =>
  new RegExp(`(^|[\\s([])${form.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/[-‐‑‒–]/g, '[-‐‑‒–]')}(?=$|[\\s)\\],.])`, 'gi');

/**
 * Navnet skrevet med slægtens øvrige skrivemåder, til søgning: »Ole von Prøveflet« findes også på »Prøvefleth«. Kun slægtens egne medlemmer, og
 * kun når skrivemåden står som helt ord; i et dobbeltnavn er den en del af et andet navn.
 */
export function andreNavne(model: Pick<FamilieModel, 'lineage'> & Pick<Model, 'slaegtsnavne' | 'navneformer'>, id: string, navn: string): string[] {
  const { navneformer, slaegtsnavne } = model;
  if (!navneformer) return [];
  return personensSlaegter(model, id).flatMap((s) => {
    if (!navneformer[s]) return [];
    const former = [...(slaegtsnavne?.[s] ? [slaegtsnavne[s]] : []), ...navneformer[s]];
    const staar = former.find((f) => navn.search(somOrd(f)) >= 0);
    return staar === undefined ? [] : former.filter((f) => f !== staar).map((f) => navn.replace(somOrd(staar), (_hele, foran: string) => foran + f));
  });
}
