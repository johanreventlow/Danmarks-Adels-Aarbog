// Skygge under usikre kortpunkter (#627): en blød cirkel, hvis radius er målt i meter, så den viser
// hvor upræcis placeringen er. Fælles for web og mobil.

const RADIUS_M: Record<string, number> = {
  bydel: 1000,
  by: 2000,
  kirke: 2000,
  sogn: 3000,
  gods: 3000,
  herred: 8000,
  amt: 8000,
};
const STANDARD_RADIUS_M = 2000;
/** Et omtrentligt punkt, redaktøren selv har sat: stedet er kendt (fx gaden), kun ikke den præcise placering. */
export const REDAKTOER_RADIUS_M = 300;

// Områder: en begivenhed »i København« eller »i X Sogn« kan være sket hvor som helst i området, så de får altid en
// skygge efter typen, også med sikkert punkt (PE 16/12). Godser, kirker og bygninger er punkter og får ingen.
const OMRAADER = new Set(['bydel', 'by', 'sogn', 'herred', 'amt']);
export function erOmraade(type: string | null | undefined): boolean {
  return type != null && OMRAADER.has(type);
}

/** Skyggens radius i meter efter stedets type; ukendt og null giver 2000. */
export function skyggeRadiusM(type: string | null | undefined): number {
  return (type != null && Object.prototype.hasOwnProperty.call(RADIUS_M, type) ? RADIUS_M[type] : undefined) ?? STANDARD_RADIUS_M;
}

// Meter pr. pixel ved zoom 22 på ækvator (Web Mercator), ganget med cos(bredde) for den aktuelle bredde.
const M_PR_PX_Z22 = 0.018661;
const MAKS_BREDDE = 89.9;

/** Kortets skygge-radius ved zoom 22 i pixel (maplibre skalerer den med zoom). Elementer uden skyggeM og ved polerne udelades. */
export function kortSkygger(
  steder: readonly { lat: number; lon: number; skyggeM?: number | null }[],
): { lat: number; lon: number; r22: number }[] {
  const ud: { lat: number; lon: number; r22: number }[] = [];
  for (const s of steder) {
    if (s.skyggeM == null || Math.abs(s.lat) >= MAKS_BREDDE) continue;
    ud.push({ lat: s.lat, lon: s.lon, r22: s.skyggeM / (M_PR_PX_Z22 * Math.cos((s.lat * Math.PI) / 180)) });
  }
  return ud;
}
