// #556: familiearket i redaktionen — familien som egen indgang (parter, børn, vielse og skilsmisse).
// Læses for alle familier på én gang (676 i prod 1/12), så listen kan vise navne, udgave og vielsesår.
// Redaktionen arbejder på de rå, ufoldede poster: hver udgave har sin egen familie-række, så samme par står ofte
// som flere familier (273 par i prod 1/12). De flettes aldrig her; arket viser i stedet tvillingerne (samme_som).
import { getAll } from '@daa/core';
import { supabase } from '../supabase';

// dateMin/dateMax: de gemte grænser (til »Forstået som …« ved redigering). sideTrykt: den trykte side på den første
// bundne kilde, så »Ret« kan forudfylde bog og side som på personens fakta (#389). uforanderlig: importeret
// kildepåstand; kun redaktørens egne (falsk) kan slettes (red_slet_oplysning afviser de andre).
export type FamiliePaastand = { assertionId: string; dateRaw: string | null; dateMin: string | null; dateMax: string | null;
  valgt: boolean; sourceIds: number[]; sideTrykt: string | null; uforanderlig: boolean };
// tilbagetrukket: konklusionen er trukket tilbage (#587). Læserne ser ikke begivenheden, og ingen påstand er valgt;
// »Vælg« gør den gældende igen (red_set_konklusion sætter status 'afklaret').
// stedId: faktummets sted (fact.sted_id); null når begivenheden intet sted har.
export type FamilieBegivenhed = { factId: string; faktatype: 'vielse' | 'skilsmisse'; stedId: number | null; sted: string | null;
  tilbagetrukket: boolean; paastande: FamiliePaastand[] };
export type FamilieMedlem = { personId: string; rolle: string; ordinal: number | null; konfidens: string | null };
export type FamilieArk = {
  familyId: string;
  type: string | null;
  partnere: FamilieMedlem[];
  boern: FamilieMedlem[];
  begivenheder: FamilieBegivenhed[];
  sourceIds: number[];      // udgaver, parterne og børnene er hentet fra (person_external_id)
};

type RawFamily = { id: number; type: string | null };
type RawMember = { family_id: number; person_id: number; rolle: string; ordinal: number | null; konfidens: string | null };
type RawFact = { id: number; subjekt_id: number; faktatype: string; sted_id?: number | null;
  place: { navn: string | null } | null };
type RawAssert = { id: number; target_id: number; date_raw: string | null; date_min?: string | null; date_max?: string | null;
  uforanderlig?: boolean | null };
type RawConc = { target_id: number; valgt_assertion_id: number | null; status?: string | null };
// Som læsefladerne (vielser.ts, schema.sql cn.status IN ('afklaret','omstridt')) og person-editoren (redaktionRead.ts).
// Uden status (ældre fixtures) regnes konklusionen som gældende.
const GAELDENDE_KONKLUSION = new Set(['afklaret', 'omstridt']);
const erGaeldende = (c: RawConc) => c.status == null || GAELDENDE_KONKLUSION.has(c.status);
type RawCit = { assertion_id: number; source_id: number | null; side_trykt?: string | null };
type RawExt = { person_id: number; source_id: number | null };

const BARN_ROLLER = new Set(['barn', 'adopteret_barn', 'plejebarn', 'stedbarn']);

// Ren samling (testbar uden database).
export function byggFamilieArk(rows: {
  families: RawFamily[]; members: RawMember[]; facts: RawFact[]; assertions: RawAssert[];
  conclusions: RawConc[]; citations: RawCit[]; externalIds: RawExt[];
}): FamilieArk[] {
  const kilderAfPerson = new Map<number, Set<number>>();
  for (const e of rows.externalIds) {
    if (e.source_id == null) continue;
    if (!kilderAfPerson.has(e.person_id)) kilderAfPerson.set(e.person_id, new Set());
    kilderAfPerson.get(e.person_id)!.add(e.source_id);
  }
  const kilderAfAssert = new Map<number, number[]>();
  const sideAfAssert = new Map<number, string | null>();
  for (const c of rows.citations) {
    if (c.source_id == null) continue;
    kilderAfAssert.set(c.assertion_id, [...(kilderAfAssert.get(c.assertion_id) ?? []), c.source_id]);
    if (!sideAfAssert.has(c.assertion_id)) sideAfAssert.set(c.assertion_id, c.side_trykt ?? null);
  }
  const valgtAfFact = new Map(rows.conclusions.filter(erGaeldende).map((c) => [c.target_id, c.valgt_assertion_id]));
  const tilbagetrukne = new Set(rows.conclusions.filter((c) => !erGaeldende(c)).map((c) => c.target_id));
  const paastandeAfFact = new Map<number, RawAssert[]>();
  for (const a of rows.assertions) paastandeAfFact.set(a.target_id, [...(paastandeAfFact.get(a.target_id) ?? []), a]);
  const begivenhederAfFamilie = new Map<number, FamilieBegivenhed[]>();
  for (const f of rows.facts) {
    if (f.faktatype !== 'vielse' && f.faktatype !== 'skilsmisse') continue;
    const valgt = valgtAfFact.get(f.id) ?? null;
    const paastande = (paastandeAfFact.get(f.id) ?? []).sort((a, b) => a.id - b.id).map((a) => ({
      assertionId: String(a.id), dateRaw: a.date_raw, dateMin: a.date_min ?? null, dateMax: a.date_max ?? null,
      valgt: a.id === valgt, sourceIds: kilderAfAssert.get(a.id) ?? [], sideTrykt: sideAfAssert.get(a.id) ?? null,
      // NULL behandles som kolonnens default (sand), som i red_slet_oplysning.
      uforanderlig: a.uforanderlig !== false,
    }));
    const liste = begivenhederAfFamilie.get(f.subjekt_id) ?? [];
    liste.push({ factId: String(f.id), faktatype: f.faktatype, stedId: f.sted_id ?? null, sted: f.place?.navn ?? null, tilbagetrukket: tilbagetrukne.has(f.id), paastande });
    begivenhederAfFamilie.set(f.subjekt_id, liste);
  }
  const medlemmerAfFamilie = new Map<number, RawMember[]>();
  for (const m of rows.members) medlemmerAfFamilie.set(m.family_id, [...(medlemmerAfFamilie.get(m.family_id) ?? []), m]);
  const medlem = (m: RawMember): FamilieMedlem => ({ personId: String(m.person_id), rolle: m.rolle, ordinal: m.ordinal, konfidens: m.konfidens });
  return rows.families.map((fam) => {
    const ms = medlemmerAfFamilie.get(fam.id) ?? [];
    const kilder = new Set<number>();
    ms.forEach((m) => kilderAfPerson.get(m.person_id)?.forEach((s) => kilder.add(s)));
    return {
      familyId: String(fam.id),
      type: fam.type,
      partnere: ms.filter((m) => m.rolle === 'partner').sort((a, b) => a.person_id - b.person_id).map(medlem),
      // Som person-editoren (fetchPersonFamilie): rækkefølgenummer stigende, uden nummer sidst, derefter id.
      boern: ms.filter((m) => BARN_ROLLER.has(m.rolle))
        .sort((a, b) => (a.ordinal ?? Infinity) - (b.ordinal ?? Infinity) || a.person_id - b.person_id).map(medlem),
      // Vielse før skilsmisse.
      begivenheder: (begivenhederAfFamilie.get(fam.id) ?? []).sort((a, b) => (a.faktatype === 'vielse' ? 0 : 1) - (b.faktatype === 'vielse' ? 0 : 1)),
      sourceIds: [...kilder].sort((a, b) => a - b),
    };
  });
}

// Første årstal i en dato-tekst (»3.5.1801« → 1801) — til sortering og visning af vielsesår.
export function aarAf(dateRaw: string | null | undefined): number | null {
  const m = /\b(1[0-9]{3}|20[0-9]{2})\b/.exec(dateRaw ?? '');
  return m ? Number(m[1]) : null;
}

// Den viste vielsesdato: konklusionens påstand, ellers den første. En tilbagetrukket vielse har ingen dato (#587).
export function vielsesDato(ark: FamilieArk): string | null {
  const v = ark.begivenheder.find((b) => b.faktatype === 'vielse' && !b.tilbagetrukket);
  if (!v) return null;
  return (v.paastande.find((p) => p.valgt) ?? v.paastande[0])?.dateRaw ?? null;
}

export function familieTitel(ark: FamilieArk, navn: (id: string) => string): string {
  if (ark.partnere.length === 0) return `Familie #${ark.familyId}`;
  if (ark.partnere.length === 1) return `${navn(ark.partnere[0].personId)} ⚭ (ukendt)`;
  return ark.partnere.map((p) => navn(p.personId)).join(ark.type === 'ugift union' ? ' og ' : ' ⚭ ');
}

// Tvillinger: andre familie-rækker med samme par, når hver part foldes til sin kanoniske person (samme_som:
// alias → kanonisk). Kun familier med præcis to parter kan have en tvilling.
export function tvillinger(ark: FamilieArk[], sammeSom: { aId: string; bId: string }[]): Map<string, string[]> {
  const kanonisk = new Map(sammeSom.map((p) => [p.aId, p.bId]));
  const fold = (id: string) => {
    let cur = id;
    for (let i = 0; i < 10 && kanonisk.has(cur); i++) cur = kanonisk.get(cur)!;
    return cur;
  };
  const noegle = (a: FamilieArk) => (a.partnere.length === 2 ? a.partnere.map((p) => fold(p.personId)).sort().join('+') : null);
  const grupper = new Map<string, string[]>();
  for (const a of ark) {
    const k = noegle(a);
    if (k) grupper.set(k, [...(grupper.get(k) ?? []), a.familyId]);
  }
  const res = new Map<string, string[]>();
  for (const ids of grupper.values()) {
    if (ids.length < 2) continue;
    for (const id of ids) res.set(id, ids.filter((x) => x !== id));
  }
  return res;
}

export async function fetchFamilieArk(): Promise<FamilieArk[]> {
  const [families, members, facts, externalIds] = await Promise.all([
    getAll<RawFamily>(() => supabase.from('family').select('id,type').order('id') as never),
    getAll<RawMember>(() => supabase.from('family_member').select('family_id,person_id,rolle,ordinal,konfidens')
      .order('family_id').order('person_id').order('rolle') as never),
    getAll<RawFact>(() => supabase.from('fact').select('id,subjekt_id,faktatype,sted_id,place(navn)')
      .eq('subjekt_type', 'family').in('faktatype', ['vielse', 'skilsmisse']).order('id') as never),
    getAll<RawExt>(() => supabase.from('person_external_id').select('person_id,source_id').order('person_id').order('source_id') as never),
  ]);
  const factIds = facts.map((f) => f.id);
  const [assertions, conclusions] = factIds.length ? await Promise.all([
    getAll<RawAssert>(() => supabase.from('assertion').select('id,target_id,date_raw,date_min,date_max,uforanderlig')
      .eq('target_type', 'fact').in('target_id', factIds).order('id') as never),
    getAll<RawConc>(() => supabase.from('conclusion').select('target_id,valgt_assertion_id,status')
      .eq('target_type', 'fact').in('target_id', factIds).order('target_id') as never),
  ]) : [[], []];
  const citations = assertions.length
    ? await getAll<RawCit>(() => supabase.from('citation').select('assertion_id,source_id,side_trykt')
      .in('assertion_id', assertions.map((a) => a.id)).order('id') as never)
    : [];
  return byggFamilieArk({ families, members, facts, assertions, conclusions, citations, externalIds });
}
