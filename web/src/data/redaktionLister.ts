// Rækkerne til redaktionens lister (#552, etape 3). Alt undtagen hentRaekker er rene funktioner, så listen, Overblik og
// søgningen bygger på de samme rækker og regler.
import { compareDanish, delAarstal, getAll, GODS_ROLLER, matchNavn, matchPersonnavn, type BogNr } from '@daa/core';
import { aarAf, familieTitel, vielsesDato, type FamilieArk } from './familieArk';
import { supabase } from '../supabase';
import { fetchEntityRecords, fetchVaabenEjere, type EntityRecord, type RedPerson, type SourceRow } from './redaktionRead';
import type { RedAdresse } from '../redaktion/adresse';
import { FORAELDRE_MAERKE, type ListeRaekke } from '../redaktion/slags';

/** Slags, hvis liste hentes med hentRaekker. Personer og familier bygges af det, redaktionen allerede har hentet. */
export const HENTES_SOM_LISTE: readonly string[] = ['estate', 'majorat', 'org', 'arms', 'source', 'narrative'];
const kildeNavn = (kilder: SourceRow[], id: number) => { const s = kilder.find((x) => x.id === id); return s?.udgave || s?.titel || `kilde ${id}`; };

/** Hvor personen står i bøgerne, fx »1939 · V · nr. 12«. Uden nummer: personens linjer. */
export const bogPladser = (kilder: SourceRow[], numre: Record<string, BogNr[]> = {}, linjer: Record<string, string[]> = {}) => (id: string): string =>
  numre[id]?.map((n) => `${kildeNavn(kilder, Number(n.sourceId))} · ${n.linje} · nr. ${n.nrLabel ?? n.nr}`).join('; ') || (linjer[id] ?? []).join(', ');

/** navn har slægtsnavnet med. Et fødenavn, der ikke allerede står i navnet, kommer før leveårene: »f. Prøve · 1710–1780«. */
export const personRaekker = (personer: readonly RedPerson[], bogPlads: (id: string) => string = () => '', foraeldreMangler?: ReadonlySet<string>,
  foedenavnAf: (id: string) => string | undefined = () => undefined): ListeRaekke[] => personer.map((p) => {
  const navn = p.fuldtNavn ?? p.navn;
  const foedenavn = foedenavnAf(p.id)?.trim() ?? '';
  const nyt = foedenavn && !navn.toLowerCase().includes(foedenavn.toLowerCase());
  return {
    id: p.id, navn, noegle: [nyt && `f. ${foedenavn}`, p.aar].filter(Boolean).join(' · ') || '—', sted: bogPlads(p.id),
    maerker: [...(foraeldreMangler?.has(p.id) ? [FORAELDRE_MAERKE] : []), ...(p.staged ? ['ikke-publiceret'] : []), ...(p.levende ? ['levende'] : []), ...(p.privat ? ['privat'] : [])],
    soegetekst: [nyt ? `${navn} ${foedenavn}` : navn], aar: (p.aar.match(/\d{3,4}/g) ?? []).map(Number),
  };
});

export const familieRaekker = (ark: readonly FamilieArk[], navnAf: (id: string) => string, kilder: SourceRow[]): ListeRaekke[] => ark.map((a) => {
  const aar = aarAf(vielsesDato(a));
  const navn = familieTitel(a, navnAf);
  return { id: a.familyId, navn, noegle: aar ? `⚭ ${aar}` : '',
    sted: [a.sourceIds.map((id) => kildeNavn(kilder, id)).join(', '), a.boern.length === 1 ? '1 barn' : `${a.boern.length} børn`].filter(Boolean).join(' · '),
    maerker: [], soegetekst: [navn], aar: aar ? [aar] : [] };
});

/** Øvrige slags: rækken bygges af posten selv. */
export const postRaekker = (slags: string, poster: readonly EntityRecord[]): ListeRaekke[] => poster.map((r) => ({
  id: r.id, navn: r.label, maerker: r.udenSted ? ['uden-sted'] : [], aar: r.aar == null ? [] : [r.aar],
  ...(slags === 'source'
    ? { noegle: [...new Set([r.udgave, r.aar && String(r.aar)])].filter(Boolean).join(' · ') || r.sub, sted: r.sub, soegetekst: [r.label, r.sub, r.udgave ?? ''] }
    : { noegle: slags === 'arms' ? '' : r.sub, sted: r.sted ?? '', soegetekst: [r.label, r.sub] }),
}));

/** Den eneste hentning af godser, majorater, organisationer, kilder og våben. */
export async function hentRaekker(slags: string): Promise<{ records: EntityRecord[]; raekker: ListeRaekke[] }> {
  const records = await fetchEntityRecords(slags);
  return { records, raekker: postRaekker(slags, records) };
}

/** Slags med en kolonne, der kræver sin egen hentning. */
export const HAR_KOLONNER: readonly string[] = ['estate', 'majorat', 'org', 'arms'];
const antalTekst = (n: number, en: string, flere: string) => `${n} ${n === 1 ? en : flere}`;
type Rel = { subjekt_id: number; objekt_id: number };
/** Forskellige personer pr. post. */
async function antalPersoner(objektType: string, roller?: readonly string[]): Promise<Map<string, number>> {
  const rel = await getAll<Rel>(() => {
    const q = supabase.from('relation').select('subjekt_id,objekt_id').eq('subjekt_type', 'person').eq('objekt_type', objektType);
    return (roller ? q.in('rolle', [...roller]) : q).order('id');
  });
  const pr = new Map<string, Set<number>>();
  for (const r of rel) pr.set(String(r.objekt_id), (pr.get(String(r.objekt_id)) ?? new Set()).add(r.subjekt_id));
  return new Map([...pr].map(([id, personer]) => [id, personer.size]));
}

export async function hentKolonner(slags: string): Promise<Map<string, string>> {
  if (slags === 'org') return new Map([...await antalPersoner('organisation')].map(([id, n]) => [id, antalTekst(n, 'person', 'personer')]));
  if (slags === 'arms') {
    const { slaegter, linjer, koblinger } = await fetchVaabenEjere();
    const ud = new Map<string, string>();
    for (const k of koblinger) {
      const navn = k.ejerType === 'person' ? k.baerer?.navn : (k.ejerType === 'slaegt' ? slaegter : linjer).find((e) => e.id === k.ejerId)?.navn;
      if (navn) ud.set(k.vaabenId, [ud.get(k.vaabenId), navn].filter(Boolean).join(', '));
    }
    return ud;
  }
  const [ejere, under] = await Promise.all([
    antalPersoner('estate', GODS_ROLLER),
    getAll<Rel>(() => supabase.from('relation').select('subjekt_id,objekt_id').eq('rolle', 'hører_under').eq('subjekt_type', 'estate').eq('objekt_type', 'estate').order('id')),
  ]);
  const majorater = [...new Set(under.map((r) => r.objekt_id))];
  const navne = new Map(!majorater.length ? [] : (await getAll<{ id: number; navn: string | null }>(() =>
    supabase.from('estate').select('id,navn').in('id', majorater).order('id'))).map((e) => [e.id, e.navn]));
  const dele = new Map<string, Set<string>>();
  const laegTil = (id: string, tekst: string) => dele.set(id, (dele.get(id) ?? new Set()).add(tekst));
  for (const r of under) laegTil(String(r.subjekt_id), `under ${navne.get(r.objekt_id) ?? `#${r.objekt_id}`}`);
  for (const [id, n] of ejere) laegTil(id, antalTekst(n, 'ejer', 'ejere'));
  return new Map([...dele].map(([id, d]) => [id, [...d].join(' · ')]));
}

// Kun disse slags har årstal. For de andre er et tal en del af navnet.
const MED_AAR = new Set(['person', 'family', 'source']);
/** Er q kun et årstal, og har slagsen ingen årstal, er den ikke med i søgningen. */
export const kunAarstal = (q: string, slags: string): boolean => { const d = delAarstal(q); return d.aar.length > 0 && !d.navn && !MED_AAR.has(slags); };
export function soegRaekker<R extends Pick<ListeRaekke, 'soegetekst' | 'aar'>>(raekker: readonly R[], q: string, slags: string): R[] {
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
