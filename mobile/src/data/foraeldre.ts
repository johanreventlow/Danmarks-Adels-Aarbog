// Eget modul, så foraeldreSider.ts og selectors.ts begge kan bruge parentsOf uden en cirkulær import.
import type { Model, ModelPerson } from './types';

// Forældre for en person (fra primær fødselsfamilie).
export function parentsOf(model: Model, id: string): ModelPerson[] {
  return (model.indexes.parentsByChild[id] || [])
    .map((pid) => model.byId[pid])
    .filter((p): p is ModelPerson => Boolean(p));
}
