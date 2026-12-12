export function fokusRulY({ foraeldreY, generationY, fokusBund, viewportH, bundlinjeH }: {
  foraeldreY: number | null;
  generationY: number;
  fokusBund: number;
  viewportH: number;
  bundlinjeH: number;
}): number {
  const top = (foraeldreY ?? generationY) - 8;
  const synlig = viewportH - bundlinjeH;
  return Math.max(0, fokusBund - top <= synlig ? top : fokusBund - synlig + 8);
}

export function naboSoeskende(ids: readonly string[], fokusId: string): {
  forrige: string | null;
  naeste: string | null;
} {
  const indeks = ids.indexOf(fokusId);
  if (indeks === -1) return { forrige: null, naeste: null };
  return { forrige: ids[indeks - 1] ?? null, naeste: ids[indeks + 1] ?? null };
}
