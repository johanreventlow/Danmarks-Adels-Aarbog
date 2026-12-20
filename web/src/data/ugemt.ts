// Register over redaktionens formularer med ugemte ændringer (#552). Uden UI: dialogen er components/UgemtDialog.tsx, som
// Redaktion monterer én gang. Uden en monteret dialog holdes intet tilbage; der ville ikke være nogen til at svare.
// Importér ikke routeren her: registret bruges af mange formularer, og koblingen til den laves af Redaktion.
import { useCallback, useEffect, useRef } from 'react';

// tekst: det skrevne, til de beskeder, hvor formularen forsvinder, og teksten ellers ville være væk.
type Formular = { noegle: string; navn: string; tekst?: string; nulstil: () => void };
// Posten er formularens ref, så navn og nulstil altid er dem fra seneste render.
type Post = { current: Formular };
const formularer = new Set<Post>();

// Nøgler er led adskilt af kolon. Et præfiks rammer hele led, så »oplysning:-3« ikke også rammer »oplysning:-31«.
const inden = (noegle: string, praefiks?: string) => praefiks === undefined || noegle === praefiks
  || noegle.startsWith(praefiks.endsWith(':') ? praefiks : `${praefiks}:`);
const beroerte = (praefiks?: string) => [...formularer].filter((p) => inden(p.current.noegle, praefiks));

// Ved lukning af fanen spørger browseren selv. Lytteren findes kun, mens noget er ugemt.
const vedLukning = (e: BeforeUnloadEvent) => { e.preventDefault(); e.returnValue = ''; };
function meld(post: Post) {
  if (formularer.size === 0) window.addEventListener('beforeunload', vedLukning);
  formularer.add(post);
}
function afmeld(post: Post) {
  if (formularer.delete(post) && formularer.size === 0) window.removeEventListener('beforeunload', vedLukning);
}

/** Melder en formular som ugemt, mens `aendret` er sand: værdien afviger fra den, formularen åbnede med. */
export function useUgemt({ noegle, navn, tekst, aendret, nulstil }: Formular & { aendret: boolean }): void {
  const ref = useRef<Formular>({ noegle, navn, tekst, nulstil });
  useEffect(() => { ref.current = { noegle, navn, tekst, nulstil }; });
  useEffect(() => {
    if (!aendret) return;
    meld(ref);
    return () => afmeld(ref);
  }, [noegle, aendret]);
}

export function ugemteFormularer(praefiks?: string): { noegle: string; navn: string }[] {
  return beroerte(praefiks).map(({ current: { noegle, navn } }) => ({ noegle, navn }));
}

/** Det ugemte som linjer, »navn: tekst«, til en besked eller bekræftelse, hvor teksten går tabt. */
export const ugemteLinjer = (praefiks?: string): string[] => beroerte(praefiks).map(linje);
const linje = ({ current: { navn, tekst } }: Post) => (tekst?.trim() ? `${navn}: ${tekst.trim()}` : navn);

/** Alt andet ugemt end formularen selv: det, en handling på hele siden tager med sig. */
export function andetUgemt(egen: string): { noegler: string[]; linjer: string[] } {
  const andre = [...formularer].filter((p) => p.current.noegle !== egen);
  return { noegler: andre.map((p) => p.current.noegle), linjer: andre.map(linje) };
}

// --- Spørgsmålet ---
export type UgemtSpoergsmaal = { noegler: string[]; navne: string[]; praefiks?: string; fortsaet: () => void };
let spoergsmaal: UgemtSpoergsmaal | null = null;
const dialoger = new Set<() => void>();
function saetSpoergsmaal(s: UgemtSpoergsmaal | null) {
  if (spoergsmaal === s) return;
  spoergsmaal = s;
  dialoger.forEach((l) => l());
}

// Sand, hvis der nu bliver spurgt. Er et spørgsmål allerede åbent, afløses dets mål: det seneste forsøg vinder.
function spoerg(fortsaet: () => void, praefiks?: string): boolean {
  const ramt = dialoger.size ? ugemteFormularer(praefiks) : [];
  saetSpoergsmaal(ramt.length ? { noegler: ramt.map((f) => f.noegle), navne: ramt.map((f) => f.navn), praefiks, fortsaet } : null);
  return ramt.length > 0;
}

/**
 * Formularen er gemt (bekræftet LIVE; aldrig i øvetilstand eller ved fejl). Spørges der netop nu om den, svarer gemmet:
 * er intet andet ugemt, lukkes dialogen, og navigationen gennemføres; ellers bliver dialogen med de øvrige navne.
 * Et tomt register alene er ikke et svar: det tømmes også af genindlæsning, nøgleskift og log ud.
 * Sand, hvis en ventende navigation blev gennemført: så skal kalderen ikke selv gå et sted hen.
 */
export function meldGemt(noegle: string): boolean {
  for (const post of [...formularer]) if (post.current.noegle === noegle) afmeld(post);
  if (!spoergsmaal?.noegler.includes(noegle)) return false;
  const { fortsaet, praefiks } = spoergsmaal;
  if (spoerg(fortsaet, praefiks)) return false;
  fortsaet(); // spoerg har da allerede lukket spørgsmålet
  return true;
}

/**
 * Kasserer de nævnte formularer uden at spørge: en gennemført handling, hvis bekræftelse nævnte deres tekst, har fjernet det,
 * de hørte til. Kald meldGemt for handlingens egen formular bagefter, så et åbent spørgsmål besvares.
 */
export function kasserUgemt(noegler: string[]): void {
  for (const post of [...formularer]) if (noegler.includes(post.current.noegle)) { post.current.nulstil(); afmeld(post); }
}

/**
 * meldGemt for en formular med egen tilstand, som kan være lukket, når svaret kommer: er den afmonteret, sker der intet. Ellers
 * ville et sent svar melde en nyåbnet formular med samme nøgle gemt, og dens tekst kunne gå tabt uden spørgsmål.
 */
export function useMeldGemt(): (noegle: string) => boolean {
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);
  return useCallback((noegle: string) => monteret.current && meldGemt(noegle), []);
}

/** Kører fortsaet straks, hvis intet (inden for praefiks) er ugemt; ellers spørges der først. Al oprydning hører til i fortsaet. */
export function forladSikkert(fortsaet: () => void, praefiks?: string): void {
  if (!spoerg(fortsaet, praefiks)) fortsaet();
}

/** Til routerens saetNavigationsvagt: holder navigationen, når der bliver spurgt. */
export const ugemtVagt = (fortsaet: () => void): boolean => spoerg(fortsaet);

// --- Kun til UgemtDialog ---
export function abonnerUgemt(lytter: () => void): () => void {
  dialoger.add(lytter);
  return () => {
    dialoger.delete(lytter);
    if (!dialoger.size) spoergsmaal = null; // fx log ud: spørgsmålet må ikke dukke op igen efter næste login
  };
}
export const hentUgemtSpoergsmaal = () => spoergsmaal;
export function svarUgemt(forlad: boolean): void {
  const s = spoergsmaal;
  if (!s) return;
  saetSpoergsmaal(null);
  if (!forlad) return;
  for (const post of beroerte(s.praefiks)) {
    post.current.nulstil();
    afmeld(post); // straks, så navigationen i fortsaet ikke spørger igen
  }
  s.fortsaet();
}
