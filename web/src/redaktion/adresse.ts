// Redaktionens adresser (#552, etape 3; stierne matcher web/vercel.json's SPA-fallback):
//   /redaktion → Overblik (Personer for andre end redaktører) · /redaktion/:slags → listen · /redaktion/:slags/:id → posten · /redaktion/person/:id/samlet
// Listens søgning, filter, sortering, linje og bogstav står efter »?«, så en liste kan genfindes og deles.
import { slagsFor } from './slags';

export type RedAdresse = {
  entity: string; recordId: string | null; visning: 'samlet' | 'kvalitetsark' | null;
  q: string; filter: string | null; sortering: string | null; linje: string | null; bogstav: string | null;
};

// Filtrene på de skærme, der har deres egen liste. Det første er skærmens standard.
export const FORAELDRE_FILTRE = ['mangler', 'alle'] as const;
export const MEDIE_KOEER = ['alle', 'rettigheder', 'loese', 'strandede', 'papirkurv', 'dubletter'] as const;
export const PERSONA_STATUS = ['proposed', 'accepted', 'rejected', 'unresolved', 'new_person_needed', 'duplicate_unresolved'] as const;
const EGNE_FILTRE: Record<string, readonly string[]> = {
  'foraeldre-konflikter': FORAELDRE_FILTRE, media: MEDIE_KOEER, kildepersonaer: PERSONA_STATUS,
};

/** Adressens del uden parametre. */
export function parseRedaktionPath(path: string): { entity: string; recordId: string | null; visning: 'samlet' | null } {
  const seg = path.split('/').filter(Boolean); // ['redaktion', entity?, id?, visning?]
  const entity = seg[1] || 'overblik';
  return { entity, recordId: seg[2] || null, visning: entity === 'person' && seg[2] && seg[3] === 'samlet' ? 'samlet' : null };
}
export function redaktionPath(entity: string, recordId: string | null): string {
  return recordId ? `/redaktion/${entity}/${recordId}` : `/redaktion/${entity}`;
}

// Databasens posttype → redaktionens slags, hvor de ikke hedder det samme.
const POST_SLAGS: Record<string, string> = { place: 'steder', organisation: 'org', coat_of_arms: 'arms', lineage: 'slaegt' };
/** Adressen på en post fra historikken. `samlet`: en person åbnes på den samlede side. */
export const postSti = (type: string, id: number | string, samlet = false): string =>
  skrivAdresse({ entity: POST_SLAGS[type] ?? type, recordId: type === 'slaegt' ? 'generelt' : String(id), visning: samlet && type === 'person' ? 'samlet' : null });

const kendt = (vaerdi: string | null, valg: readonly string[]) => (vaerdi !== null && valg.includes(vaerdi) ? vaerdi : null);

/** Ukendte værdier ignoreres (null). */
export function laesAdresse(path: string, search: string): RedAdresse {
  const { entity, recordId, visning } = parseRedaktionPath(path);
  const p = new URLSearchParams(search);
  const liste = slagsFor(entity)?.liste;
  const erPerson = entity === 'person';
  return {
    entity, recordId,
    visning: visning ?? (erPerson && !recordId && p.get('visning') === 'kvalitetsark' ? 'kvalitetsark' : null),
    q: p.get('q') ?? '',
    filter: kendt(p.get('filter'), EGNE_FILTRE[entity] ?? liste?.maerker.map((m) => m.key) ?? []),
    sortering: kendt(p.get('sortering'), liste?.sorteringer.map((s) => s.key) ?? []),
    linje: (erPerson && p.get('linje')) || null,
    bogstav: (erPerson && p.get('bogstav')) || null,
  };
}

/** Udelader tomme værdier og standardværdier. */
export function skrivAdresse(a: Partial<RedAdresse> & { entity: string }): string {
  const p = new URLSearchParams();
  const saet = (navn: string, vaerdi: string | null | undefined, standard?: string) => { if (vaerdi?.trim() && vaerdi !== standard) p.set(navn, vaerdi); };
  if (a.visning === 'kvalitetsark' && !a.recordId) p.set('visning', 'kvalitetsark');
  saet('q', a.q);
  saet('filter', a.filter, EGNE_FILTRE[a.entity]?.[0]);
  saet('sortering', a.sortering, slagsFor(a.entity)?.liste?.sorteringer[0]?.key);
  saet('linje', a.linje);
  saet('bogstav', a.bogstav);
  const sti = redaktionPath(a.entity, a.recordId ?? null) + (a.visning === 'samlet' && a.recordId ? '/samlet' : '');
  const tekst = p.toString();
  return tekst ? `${sti}?${tekst}` : sti;
}
