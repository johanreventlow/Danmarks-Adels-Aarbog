export const MURVAERK_GAP = 18;

const MIN_SPALTEBREDDE = 260;
const MAKS_SPALTER = 3;

export function spalteAntal(bredde: number): number {
  return Math.max(1, Math.min(MAKS_SPALTER, Math.floor((bredde + MURVAERK_GAP) / (MIN_SPALTEBREDDE + MURVAERK_GAP))));
}

export function placer(
  kort: { id: string; hoejde: number }[],
  tildelt: Map<string, number>,
  spalter: number,
  gap: number,
): { placering: { id: string; spalte: number; top: number }[]; hoejde: number } {
  const naesteTop = Array<number>(spalter).fill(0);
  const placering = kort.map(({ id, hoejde }) => {
    let spalte = tildelt.get(id);
    if (spalte === undefined) {
      spalte = 0;
      for (let i = 1; i < spalter; i++) {
        if (naesteTop[i] < naesteTop[spalte]) spalte = i;
      }
      tildelt.set(id, spalte);
    }

    const top = naesteTop[spalte];
    naesteTop[spalte] = top + hoejde + gap;
    return { id, spalte, top };
  });

  return { placering, hoejde: Math.max(0, Math.max(...naesteTop) - gap) };
}
