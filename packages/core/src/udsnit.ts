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

// Slægtens hjemområde: Danmark, Holsten og Skåne. Få, fjerne steder (Portugal, Rusland) skal ikke strække kortet, så
// resten bliver til en klump (#820, R38-19).
const HJEM = { vest: 7.8, syd: 53.3, oest: 15.3, nord: 57.9 };
export function stederIHjemomraadet<T extends { lat: number; lon: number }>(steder: readonly T[]): T[] {
  return steder.filter((s) => s.lon >= HJEM.vest && s.lon <= HJEM.oest && s.lat >= HJEM.syd && s.lat <= HJEM.nord);
}
