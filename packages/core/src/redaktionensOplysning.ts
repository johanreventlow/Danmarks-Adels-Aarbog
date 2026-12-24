// #552 (spec 2026-12-23-redaktion-samlet-interface-design.md, afsnit 6.1): hvornår er en påstand redaktionens oplysning,
// og hvordan skrives dens kilde for læserne? Reglen står kun her; web og mobil viser blot resultatet.
import type { UdgaveFaktaInput } from './editionFacts';
import { factSource, type PublicPersonFactRow } from './personFacts';

// Navnene styres af navnereglerne og viser det samme som før.
export const REDAKTION_UNDTAGET: ReadonlySet<string> = new Set(['navn', 'fødenavn', 'tilnavn']);

export type RedaktionensKilde = { tekst: string; vurdering: boolean }; // vurdering = vis ⓘ

const STANDARDTEKST = '(kilde mangler)'; // skrivelaget gemmer den, når redaktøren ingen kilde angav

export const udenKildeOgBogpost = (rows: PublicPersonFactRow[]): boolean => rows.every((r) => r.source_id == null && !r.record_ref);

// `rows` er én påstands rækker (én pr. citation). Er kilden ukendt, er svaret nej: så får linjen intet mærke.
export function erRedaktionens(rows: PublicPersonFactRow[], input: UdgaveFaktaInput): boolean {
  if (!rows.length || REDAKTION_UNDTAGET.has(rows[0].faktatype)) return false;
  if (udenKildeOgBogpost(rows)) return input.egneUdenKilde?.has(String(rows[0].assertion_id)) ?? false;
  const medKilde = rows.filter((r) => r.source_id != null);
  return medKilde.length > 0 && medKilde.every((r) => r.udgavens_ord === false);
}

export function redaktionensKilde(rows: PublicPersonFactRow[], input: UdgaveFaktaInput): RedaktionensKilde {
  const udgave = rows.find((r) => input.udgaver.some((u) => u.sourceId === String(r.source_id)));
  if (udgave) return { tekst: factSource(udgave).label, vurdering: true };
  const anden = rows.find((r) => r.source_id != null && r.source_label);
  if (anden) return { tekst: `Kilde: ${anden.source_label}${anden.side ? `, s. ${anden.side}` : ''}`, vurdering: false };
  if (input.kildeopslagFejlet && udenKildeOgBogpost(rows)) return { tekst: 'Kilden kunne ikke hentes', vurdering: false };
  const tekster = (input.fritekstKilde[String(rows[0]?.assertion_id)] ?? [])
    .map((t) => t.trim()).filter((t) => t !== '' && t !== STANDARDTEKST);
  return { tekst: tekster.length ? `Kilde: ${tekster.join('; ')}` : 'Kilde ikke registreret', vurdering: false };
}
