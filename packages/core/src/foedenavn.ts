// Fødenavne til statuslinjen (spec 2026-11-28, »Kode«): `fact` (faktatype fødenavn, subjekt = person) → afklaret
// `conclusion` → valgt `assertion.vaerdi_tekst`. Mønster: `byggLinjeAdelsnavne`. Første afklarede værdi pr. person.
type Id = number | string;

export function byggFoedenavne(
  facts: readonly { id: Id; subjekt_id: Id }[],
  conclusions: readonly { target_id: Id; valgt_assertion_id: Id | null }[],
  assertions: readonly { id: Id; vaerdi_tekst: string | null }[],
): Record<string, string> {
  const vaerdi = new Map(assertions.map((a) => [String(a.id), (a.vaerdi_tekst ?? '').trim()]));
  const valgt = new Map(conclusions.map((c) => [String(c.target_id), c.valgt_assertion_id == null ? '' : String(c.valgt_assertion_id)]));
  const ud: Record<string, string> = {};
  facts.forEach((f) => {
    const v = vaerdi.get(valgt.get(String(f.id)) ?? '') ?? '';
    const pid = String(f.subjekt_id);
    if (v && !(pid in ud)) ud[pid] = v;
  });
  return ud;
}
