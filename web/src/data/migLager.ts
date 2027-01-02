// »Det er mig«-markeringen (PoC: localStorage; flyttes til profiles.reventlow_person_id ved login).
// Review 37 W11: localStorage kan kaste (privat vindue, blokerede site-data, fuld kvote). Markeringen
// er en bekvemmelighed, så en fejl betyder blot, at den ikke huskes — aldrig at siden vælter.
import type { MigRolle } from './migRolle';

export const MIG_KEY = 'daa_me_id';
export const MIG_ROLLE_KEY = 'daa_me_rolle'; // samme nøgle som i appen

export function laesMigId(): string | null {
  try {
    return typeof window !== 'undefined' ? window.localStorage.getItem(MIG_KEY) : null;
  } catch {
    return null;
  }
}

export function laesMigRolle(): MigRolle {
  try {
    return window.localStorage.getItem(MIG_ROLLE_KEY) === 'forfar' ? 'forfar' : 'mig';
  } catch {
    return 'mig';
  }
}

export function gemMig(id: string | null, rolle: MigRolle): void {
  try {
    // Rollen først: stopper browseren midt i det, må en forfar aldrig stå som læseren selv.
    if (id && rolle === 'forfar') window.localStorage.setItem(MIG_ROLLE_KEY, rolle);
    else window.localStorage.removeItem(MIG_ROLLE_KEY);
    if (id) window.localStorage.setItem(MIG_KEY, id);
    else window.localStorage.removeItem(MIG_KEY);
  } catch {
    /* localStorage utilgængelig — markeringen gælder kun dette besøg */
  }
}
