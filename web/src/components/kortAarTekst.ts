export function aarTekst(fra: number | null, til: number | null): string {
  if (fra == null) return '';
  return til == null || til === fra ? String(fra) : `${fra}–${til}`;
}
