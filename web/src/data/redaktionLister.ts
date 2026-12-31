// Rækkerne til redaktionens lister (#552, etape 3). Alt undtagen hentRaekker er rene funktioner, så listen, Overblik og
// søgningen bygger på de samme rækker og regler.
import { compareDanish, delAarstal, matchNavn, matchPersonnavn } from '@daa/core';
import { aarAf, familieTitel, vielsesDato, type FamilieArk } from './familieArk';
import { fetchEntityRecords, type EntityRecord, type RedPerson, type SourceRow } from './redaktionRead';
import type { RedAdresse } from '../redaktion/adresse';
import type { ListeRaekke } from '../redaktion/slags';

/** Slags, hvis liste hentes med hentRaekker. Personer og familier bygges af det, redaktionen allerede har hentet. */
export const HENTES_SOM_LISTE: readonly string[] = ['estate', 'majorat', 'org', 'arms', 'source', 'narrative'];
const kildeNavn = (kilder: SourceRow[], id: number) => { const s = kilder.find((x) => x.id === id); return s?.udgave || s?.titel || `kilde ${id}`; };

export const personRaekker = (personer: readonly RedPerson[]): ListeRaekke[] => personer.map((p) => ({
  id: p.id, navn: p.navn, noegle: p.aar || '—', sted: '',
  maerker: [...(p.levende ? ['levende'] : []), ...(p.privat ? ['privat'] : [])],
  soegetekst: [p.navn], aar: (p.aar.match(/\d{3,4}/g) ?? []).map(Number),
}));

export const familieRaekker = (ark: readonly FamilieArk[], navnAf: (id: string) => string, kilder: SourceRow[]): ListeRaekke[] => ark.map((a) => {
  const aar = aarAf(vielsesDato(a));
  const navn = familieTitel(a, navnAf);
  return { id: a.familyId, navn, noegle: aar ? `⚭ ${aar}` : '',
    sted: [a.sourceIds.map((id) => kildeNavn(kilder, id)).join(', '), a.boern.length === 1 ? '1 barn' : `${a.boern.length} børn`].filter(Boolean).join(' · '),
    maerker: [], soegetekst: [navn], aar: aar ? [aar] : [] };
});

/** Øvrige slags: rækken bygges af posten selv. */
export const postRaekker = (slags: string, poster: readonly EntityRecord[]): ListeRaekke[] => poster.map((r) => ({
  id: r.id, navn: r.label, noegle: slags === 'arms' ? '' : r.sub, sted: '', maerker: [], soegetekst: [r.label, r.sub], aar: [],
}));

/** Den eneste hentning af godser, majorater, organisationer, kilder og våben. */
export async function hentRaekker(slags: string): Promise<{ records: EntityRecord[]; raekker: ListeRaekke[] }> {
  const records = await fetchEntityRecords(slags);
  return { records, raekker: postRaekker(slags, records) };
}

// Kun disse slags har årstal. For de andre er et tal en del af navnet.
const MED_AAR = new Set(['person', 'family', 'source']);
export function soegRaekker(raekker: readonly ListeRaekke[], q: string, slags: string): ListeRaekke[] {
  if (!q.trim()) return [...raekker];
  const { navn, aar } = MED_AAR.has(slags) ? delAarstal(q) : { navn: q.trim(), aar: [] };
  const match = slags === 'person' || slags === 'family' ? matchPersonnavn : matchNavn;
  return raekker.filter((r) => aar.every((a) => r.aar.includes(a)) && r.soegetekst.some((t) => match(t, navn)));
}

/** Søgning, filter og rækkefølge. Personers rækkefølge laves af buildBrowse. */
export function filtrer(raekker: readonly ListeRaekke[], slags: string, a: Pick<RedAdresse, 'q' | 'filter' | 'sortering'>): ListeRaekke[] {
  const fundne = soegRaekker(raekker, a.q, slags).filter((r) => !a.filter || r.maerker.includes(a.filter));
  if (slags === 'person' || slags === 'slaegt') return fundne;
  const efterNavn = (x: ListeRaekke, y: ListeRaekke) => compareDanish(x.navn, y.navn);
  return fundne.sort(a.sortering === 'aar' ? (x, y) => (x.aar[0] ?? Infinity) - (y.aar[0] ?? Infinity) || efterNavn(x, y) : efterNavn);
}
