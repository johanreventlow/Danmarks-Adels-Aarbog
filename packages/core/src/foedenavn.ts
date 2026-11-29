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

const stigende = (a: string, b: string): number => {
  const na = Number(a), nb = Number(b);
  return Number.isFinite(na) && Number.isFinite(nb) && na !== nb ? na - nb : a < b ? -1 : a > b ? 1 : 0;
};

/**
 * Fødenavne på kanoniske (samme_som-)id'er, som resten af læsermodellen: den kanoniskes eget fødenavn vinder; ellers
 * første alias-værdi i stigende id-orden. Ualiasede id'er er uændrede.
 */
export function kanoniskeFoedenavne(
  foedenavne: Record<string, string>,
  canonicalIdById: Record<string, string> = {},
): Record<string, string> {
  const ud: Record<string, string> = {};
  Object.keys(foedenavne).sort(stigende).forEach((id) => {
    const kanonisk = canonicalIdById[id] ?? id;
    if (kanonisk === id) ud[id] = foedenavne[id]; // egen værdi vinder (overskriver evt. tidligere alias-værdi)
    else if (!(kanonisk in ud) && !(kanonisk in foedenavne)) ud[kanonisk] = foedenavne[id];
  });
  return ud;
}
