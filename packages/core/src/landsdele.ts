// Landsdelene på det samlede kort: på afstand står ét tal pr. landsdel (decisions.md 2027-01-02).
export type Landsdel = { id: string; navn: string; lat: number; lon: number; udland?: boolean };

/** lat/lon er tallets faste plads på kortet. */
export const LANDSDELE: readonly Landsdel[] = [
  { id: 'nordjylland', navn: 'Nordjylland', lat: 57.05, lon: 9.75 },
  { id: 'vestjylland', navn: 'Vestjylland', lat: 56.1, lon: 8.6 },
  { id: 'oestjylland', navn: 'Østjylland', lat: 56.1, lon: 9.85 },
  { id: 'soenderjylland', navn: 'Sønderjylland', lat: 55.12, lon: 9.15 },
  { id: 'fyn', navn: 'Fyn', lat: 55.28, lon: 10.4 },
  { id: 'sjaelland', navn: 'Sjælland', lat: 55.38, lon: 11.6 },
  { id: 'nordsjaelland', navn: 'Nordsjælland og København', lat: 55.88, lon: 12.35 },
  { id: 'lolland-falster', navn: 'Lolland-Falster', lat: 54.75, lon: 11.55 },
  { id: 'bornholm', navn: 'Bornholm', lat: 55.13, lon: 14.92 },
  { id: 'slesvig-holsten', navn: 'Slesvig og Holsten', lat: 54.25, lon: 9.75, udland: true },
  { id: 'skaane', navn: 'Skåne', lat: 55.85, lon: 13.6, udland: true },
];
const efterId = new Map(LANDSDELE.map((l) => [l.id, l]));

// Dagens grænse mod syd, trin for trin østpå (Sylt, Tønder, Kruså, Als, Ærø, Gedser).
const sydgraense = (lon: number) => (lon < 8.5 ? 55.06 : lon < 9 ? 54.895 : lon < 9.5 ? 54.81 : lon < 10.1 ? 54.845 : lon < 10.9 ? 54.7 : 54.55);
const elben = (lon: number) => (lon < 9.2 ? 53.88 : lon < 9.6 ? 53.72 : lon < 10.3 ? 53.5 : 53.37);
// Fyns vestkyst langs Lillebælt; syd for Helnæs begynder øerne øst for Als.
const fynsVestkyst = (lat: number) => (lat < 55.09 ? 10.1 : lat < 55.33 ? 9.8 : lat < 55.515 ? 9.69 : lat < 55.553 ? 9.755 : 9.85);

function idFor(lat: number, lon: number): string | null {
  if (lon >= 14.5 && lon <= 15.3 && lat >= 54.9 && lat <= 55.4) return 'bornholm';
  if (lat >= 55.3 && lat <= 56.5 && lon <= 14.6 && (lon >= 12.68 || (lat >= 56.1 && lon >= 12.4))) return 'skaane';
  if (lat < sydgraense(lon)) return lon >= 8 && lon <= (lat >= 54.2 ? 11.35 : 10.95) && lat >= elben(lon) ? 'slesvig-holsten' : null;
  if (lon < 8 || lon >= 12.68 || lat > 57.8 || (lat > 56.9 && lon > 11.3)) return null;
  if (lat >= 56.3 && lon >= 11.3) return 'oestjylland'; // Anholt
  if (lat < 54.975 && lon >= 10.98 && (lon < 12.12 || lat < 54.87)) return 'lolland-falster';
  if (lat < 56.3 && lon >= (lat > 55.6 ? 10.84 : 10.97)) {
    return (lat >= 55.72 && lon >= 11.82) || (lat >= 55.55 && lon >= 12.25) ? 'nordsjaelland' : 'sjaelland';
  }
  if (lat < 55.63 && lon >= fynsVestkyst(lat)) return 'fyn';
  if (lat < (lon < 8.95 ? 55.28 : 55.42)) return 'soenderjylland';
  if (lat >= (lon < 9.55 ? 56.68 : 56.6)) return 'nordjylland';
  return lon < (lat >= 56.3 ? 9.45 : 9.2) ? 'vestjylland' : 'oestjylland';
}

/**
 * Landsdelen, et punkt ligger i; null = længere væk. Reglen er groft tegnet: den bruges kun til at tælle og zoome, så et sted
 * lige ved en grænse kan stå hos naboen.
 */
export function landsdelAf({ lat, lon }: { lat: number; lon: number }): Landsdel | null {
  return efterId.get(idFor(lat, lon) ?? '') ?? null;
}

/** Stederne fordelt på landsdele i fast orden, kun dem med steder; `oevrige` ligger længere væk. */
export function stederPrLandsdel<T extends { lat: number; lon: number }>(
  steder: readonly T[],
): { landsdele: { landsdel: Landsdel; steder: T[] }[]; oevrige: T[] } {
  const grupper = new Map<string, T[]>();
  const oevrige: T[] = [];
  for (const sted of steder) {
    const id = idFor(sted.lat, sted.lon);
    if (id === null) oevrige.push(sted);
    else if (grupper.has(id)) grupper.get(id)!.push(sted);
    else grupper.set(id, [sted]);
  }
  return { landsdele: LANDSDELE.flatMap((landsdel) => (grupper.has(landsdel.id) ? [{ landsdel, steder: grupper.get(landsdel.id)! }] : [])), oevrige };
}
