// #552 (spec 2026-12-23-redaktion-samlet-interface-design.md, afsnit 6.1): hvornår er en påstand redaktionens oplysning,
// og hvordan skrives dens kilde for læserne? Reglen står kun her; web og mobil viser blot resultatet.
import type { UdgaveFaktaInput } from './editionFacts';
import { factSource, sideForm, type PublicPersonFactRow } from './personFacts';

// Navnene styres af navnereglerne og viser det samme som før.
export const REDAKTION_UNDTAGET: ReadonlySet<string> = new Set(['navn', 'fødenavn', 'tilnavn']);

export type RedaktionensKilde = { tekst: string; vurdering: boolean }; // vurdering = vis ⓘ

const IKKE_REGISTRERET = 'Kilde ikke registreret';
const STANDARDTEKST = '(kilde mangler)'; // skrivelaget gemmer den, når redaktøren ingen kilde angav

export const udenKildeOgBogpost = (rows: PublicPersonFactRow[]): boolean => rows.every((r) => r.source_id == null && !r.record_ref);

// `rows` er én påstands rækker (én pr. citation). Er kilden ukendt, er svaret nej: så får linjen intet mærke.
export function erRedaktionens(rows: PublicPersonFactRow[], input: UdgaveFaktaInput): boolean {
  if (!rows.length || REDAKTION_UNDTAGET.has(rows[0].faktatype)) return false;
  if (udenKildeOgBogpost(rows)) return input.egneUdenKilde?.has(String(rows[0].assertion_id)) ?? false;
  const medKilde = rows.filter((r) => r.source_id != null);
  return medKilde.length > 0 && medKilde.every((r) => r.udgavens_ord === false);
}

// Redaktørens egen kildetekst til påstanden, uden tomme og standardteksten; null = ingen.
function kildetekst(rows: PublicPersonFactRow[], input: UdgaveFaktaInput): string | null {
  const tekster = (input.fritekstKilde[String(rows[0]?.assertion_id)] ?? [])
    .map((t) => t.trim()).filter((t) => t !== '' && t !== STANDARDTEKST);
  return tekster.length ? `Kilde: ${tekster.join('; ')}` : null;
}

export function redaktionensKilde(rows: PublicPersonFactRow[], input: UdgaveFaktaInput): RedaktionensKilde {
  const udgave = rows.find((r) => input.udgaver.some((u) => u.sourceId === String(r.source_id)));
  if (udgave) return { tekst: factSource(udgave).label, vurdering: true };
  const anden = rows.find((r) => r.source_id != null && r.source_label);
  if (anden) return { tekst: `Kilde: ${sideForm(anden.side ? `${anden.source_label}, s. ${anden.side}` : anden.source_label!)}`, vurdering: false };
  if (input.kildeopslagFejlet && udenKildeOgBogpost(rows)) return { tekst: 'Kilden kunne ikke hentes', vurdering: false };
  return { tekst: kildetekst(rows, input) ?? IKKE_REGISTRERET, vurdering: false };
}

export function unikkeKilder(kilder: RedaktionensKilde[]): RedaktionensKilde[] {
  return kilder.filter((k, i) => kilder.findIndex((x) => x.tekst === k.tekst && x.vurdering === k.vurdering) === i);
}

// Alle kilder til én påstand: `redaktionensKilde`s valg først, så de øvrige registrerede og til sidst kildeteksten på en
// kildeløs citation. En citation uden kendt kilde siger intet ved siden af en, der har, og er ikke med.
export function redaktionensKilder(rows: PublicPersonFactRow[], input: UdgaveFaktaInput): RedaktionensKilde[] {
  const medKilde = rows.filter((r) => r.source_id != null);
  const tekst = medKilde.length && medKilde.length < rows.length ? kildetekst(rows, input) : null;
  const alle = unikkeKilder([redaktionensKilde(rows, input), ...medKilde.map((r) => redaktionensKilde([r], input)),
    ...(tekst ? [{ tekst, vurdering: false }] : [])]);
  return alle.length > 1 ? alle.filter((k) => k.tekst !== IKKE_REGISTRERET) : alle;
}
