// Stederne i kortets udsnit, de største først. Delt af mobilens ark og web's liste under slægtens kort (#820, R38-28).
export function stederIUdsnit<T extends { lat: number; lon: number; antal: number }>(
  steder: readonly T[], bbox: [number, number, number, number], max = 20,
): { steder: T[]; flere: boolean } {
  const [vest, syd, oest, nord] = bbox;
  // Sammenlign østpå fra vestkanten, også over datolinjen og i en forskudt verdenskopi.
  const rundt = (grader: number) => ((grader % 360) + 360) % 360;
  const bredde = oest >= vest ? oest - vest : rundt(oest - vest);
  const iUdsnit = steder.filter(({ lat, lon }) => lat >= syd && lat <= nord && rundt(lon - vest) <= bredde);
  iUdsnit.sort((a, b) => b.antal - a.antal);
  return { steder: iUdsnit.slice(0, max), flere: iUdsnit.length > max };
}
