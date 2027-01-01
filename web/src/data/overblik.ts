// Tallene på Overblik, »Kræver din stilling« (#552, etape 3). Hvert tal regnes med samme regel som den liste, linket åbner.
import { skrivAdresse } from '../redaktion/adresse';
import { fetchPurgeUdbakke } from './personPurge';
import { filtrer, hentRaekker } from './redaktionLister';
import { fetchForaeldreKonfliktAntal, fetchRettighedskoeAntal } from './redaktionRead';
import { fetchSourcePersonaQueue } from './sourcePersona';

export type Tal = { slags: 'tal'; antal: number; mindst?: boolean } | { slags: 'fejl' }; // mindst: »100 eller flere«
export type Linje = { key: string; label: string; til: string; hent: () => Promise<Tal>; kunNaarNogen?: true };

const PERSONA_SIDE = 100; // databasens loft pr. kald
const tal = (hent: () => Promise<number>) => async (): Promise<Tal> => {
  try { return { slags: 'tal', antal: await hent() }; } catch (e) { console.warn('[overblik] et tal kunne ikke hentes:', e); return { slags: 'fejl' }; }
};
const personaer = (status: string, label: string): Linje => ({
  key: `kildepersonaer:${status}`, label, til: skrivAdresse({ entity: 'kildepersonaer', filter: status }),
  hent: async () => {
    const t = await tal(async () => (await fetchSourcePersonaQueue(status, null, null, null, PERSONA_SIDE)).length)();
    return t.slags === 'tal' && t.antal >= PERSONA_SIDE ? { ...t, mindst: true } : t;
  },
});

export const LINJER: readonly Linje[] = [
  { key: 'foraeldre', label: 'Forældre, der ikke er afgjort', til: skrivAdresse({ entity: 'foraeldre-konflikter', filter: 'mangler' }), hent: tal(fetchForaeldreKonfliktAntal) },
  personaer('proposed', 'Kildepersonaer med et forslag'),
  personaer('unresolved', 'Uafklarede kildepersonaer'),
  personaer('duplicate_unresolved', 'Kildepersonaer med en uafklaret dublet'),
  { key: 'rettigheder', label: 'Billeder uden rettigheder eller ikke offentliggjort', til: skrivAdresse({ entity: 'media', filter: 'rettigheder' }), hent: tal(fetchRettighedskoeAntal) },
  { key: 'uden-sted', label: 'Godser uden sted', til: skrivAdresse({ entity: 'estate', filter: 'uden-sted' }),
    hent: tal(async () => filtrer((await hentRaekker('estate')).raekker, 'estate', { q: '', filter: 'uden-sted', sortering: null }).length) },
  { key: 'filer', label: 'Filer, der venter på sletning', til: skrivAdresse({ entity: 'slettede-personer' }), hent: tal(async () => (await fetchPurgeUdbakke()).length), kunNaarNogen: true },
];
