// Hvad et udsnit er (#622 punkt 1b). For sig, så appens fil ikke har koden, der henter og bygger det (udsnit.ts).
import type { AppModel, FamilieModel, Model } from './types';

/** Ikke `persons`, men `personerIUdsnit`: en funktion, der kræver hele registret, kan så ikke få et udsnit ved en fejl. */
export type UdsnitModel = FamilieModel & {
  personerIUdsnit: Model['persons'];
  slaegtIder: readonly string[]; // databasens svar på, hvor personen hører til; kan rumme en for meget
  ikkeHeltHentet: ReadonlySet<string>; // kanonisk id; alle personens poster står på kanten
} & Pick<AppModel, 'loadGeo' | 'ufuldstaendig'>;

const somModel = new WeakMap<UdsnitModel, Model>();
/** Udsnittet som en Model med udsnittets personer. Kun til sider, der selv ved, at det er et udsnit. Samme objekt hver gang, så modelForSlaegt regner én gang. */
export function udsnittetsModel(m: UdsnitModel): Model {
  const gemt = somModel.get(m);
  if (gemt) return gemt;
  const ny: Model = { ...m, persons: m.personerIUdsnit };
  somModel.set(m, ny);
  return ny;
}
