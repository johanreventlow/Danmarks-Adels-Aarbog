// #552 (spec 2026-12-23-redaktion-samlet-interface-design.md, afsnit 6.1): hvornår er en påstand redaktionens oplysning,
// og hvilke kilder ser læserne? Reglen står kun her; web og mobil viser blot resultatet.
import type { UdgaveFaktaInput } from './editionFacts';
import { FAKTA_UDELADT, factSource, sideForm, type PublicPersonFactRow } from './personFacts';

// Navnene styres af navnereglerne og viser det samme som før.
export const REDAKTION_UNDTAGET: ReadonlySet<string> = new Set(['navn', 'fødenavn', 'tilnavn']);

export type RedaktionensKilde = { tekst: string; vurdering: boolean }; // vurdering = vis ⓘ

export const REDAKTIONENS = 'Redaktionens oplysning';

const udenKildeOgBogpost = (rows: PublicPersonFactRow[]): boolean => rows.every((r) => r.source_id == null && !r.record_ref);

// Web og mobil henter, hvem der har skrevet de påstande, der hverken har kilde eller bogpost, og deres kildetekst
// (assertion med indlejret citation). Teksten vises aldrig for læserne; den bruges til at afgøre, hvilken udgave en påstand
// hører til. Hvilke der slås op, og hvad svaret betyder, afgøres her.
export type PaastandMedCitationer = {
  id: number | string; uforanderlig: boolean | null; citation: { citat_tekst: string | null; source_id: number | null }[] | null;
};

const slaasOp = (r: PublicPersonFactRow): boolean => r.source_id == null && !r.record_ref && !FAKTA_UDELADT.includes(r.faktatype);

// Alle sådanne påstande, også de ikke-valgte; typer, fakta-visningen udelader, tæller ikke med.
export function kildeopslagIder(rows: readonly PublicPersonFactRow[]): string[] {
  return [...new Set(rows.filter(slaasOp).map((r) => String(r.assertion_id)))];
}

// Kildeteksten til en påstand, der ikke (længere) er valgt, gives kun for redaktørens egne, og aldrig for navnene.
export const kildetekstUdenValg = (faktatype: string, egen: boolean): boolean => egen && !REDAKTION_UNDTAGET.has(faktatype);

// Egen = redaktørens (uforanderlig = false). Kildetekst gives kun for valgte eller egne påstande, og for navnene kun for
// valgte (navnelinjerne må ikke skifte). En note på en registreret kilde er ikke med.
export function egneKilderFraSvar(rows: readonly PublicPersonFactRow[], raekker: readonly PaastandMedCitationer[])
  : { fritekstKilde: Record<string, string[]>; egneUdenKilde: ReadonlySet<string> } {
  const spurgt = rows.filter(slaasOp);
  const valgte = new Set(spurgt.filter((r) => r.chosen === true).map((r) => String(r.assertion_id)));
  const typer = new Map(spurgt.map((r) => [String(r.assertion_id), r.faktatype]));
  const fritekstKilde: Record<string, string[]> = {};
  const egneUdenKilde = new Set<string>();
  for (const a of raekker) {
    const id = String(a.id);
    const egen = a.uforanderlig === false;
    if (egen) egneUdenKilde.add(id);
    if (!valgte.has(id) && !kildetekstUdenValg(typer.get(id) ?? '', egen)) continue;
    for (const k of a.citation ?? []) {
      if (k.source_id == null && k.citat_tekst?.trim()) (fritekstKilde[id] ??= []).push(k.citat_tekst);
    }
  }
  return { fritekstKilde, egneUdenKilde };
}

// `rows` er én påstands rækker (én pr. citation). Er kilden ukendt, er svaret nej: så får linjen intet mærke.
export function erRedaktionens(rows: PublicPersonFactRow[], input: UdgaveFaktaInput): boolean {
  if (!rows.length || REDAKTION_UNDTAGET.has(rows[0].faktatype)) return false;
  if (udenKildeOgBogpost(rows)) return input.egneUdenKilde?.has(String(rows[0].assertion_id)) ?? false;
  const medKilde = rows.filter((r) => r.source_id != null);
  return medKilde.length > 0 && medKilde.every((r) => r.udgavens_ord === false);
}

export function unikkeKilder(kilder: RedaktionensKilde[]): RedaktionensKilde[] {
  return kilder.filter((k, i) => kilder.findIndex((x) => x.tekst === k.tekst && x.vurdering === k.vurdering) === i);
}

// Påstandens registrerede kilder, som læserne ser dem, udgaven først. Tom liste = ingen kilde på kildelisten; redaktørens
// noter er arbejdsnoter og er aldrig med (projektejeren 2026-12-25).
export function redaktionensKilder(rows: PublicPersonFactRow[], input: UdgaveFaktaInput): RedaktionensKilde[] {
  const kilder = rows.flatMap((r): RedaktionensKilde[] => {
    if (r.source_id == null) return [];
    if (input.udgaver.some((u) => u.sourceId === String(r.source_id))) return [{ tekst: factSource(r).label, vurdering: true }];
    return r.source_label ? [{ tekst: `Kilde: ${sideForm(r.side ? `${r.source_label}, s. ${r.side}` : r.source_label)}`, vurdering: false }] : [];
  });
  return unikkeKilder([...kilder.filter((k) => k.vurdering).slice(0, 1), ...kilder]);
}
