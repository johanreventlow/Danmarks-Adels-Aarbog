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

/**
 * Én skygge pr. sted med skyggeM. Sløret har fast størrelse på skærmen (projektejeren 17/12), så kun positionen
 * sendes; skyggeM afgør her kun, *om* stedet får slør.
 */
export function kortSkygger(
  steder: readonly { lat: number; lon: number; skyggeM?: number | null }[],
): { lat: number; lon: number }[] {
  return steder.filter((s) => s.skyggeM != null).map(({ lat, lon }) => ({ lat, lon }));
}
