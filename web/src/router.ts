// Minimal path-baseret router — ingen ekstern dependency. navigate() opdaterer History API'et
// og notificerer synkront (pushState/replaceState fyrer IKKE selv popstate/hashchange); browserens
// egen back/forward udløser 'popstate', som vi lytter på her og videreformidler til usePath().
import { useEffect, useLayoutEffect, useRef, useState } from 'react';

const listeners = new Set<() => void>();
function notify() {
  listeners.forEach((l) => l());
}

// --- Navigationsvagt (#552) ---
// Redaktionen kan sætte en vagt, der holder en navigation, mens der er ugemt tekst. Uden vagt gør koden herunder intet ud
// over at skrive et løbenummer (navIndeks) i history.state. Nummeret fortæller, hvor langt og hvilken vej browseren hoppede:
// et tilbage-tryk kan ikke afvises, kun gøres om, og history.go er relativ og asynkron.
/** Returnér true for at holde navigationen; kald fortsaet() for at gennemføre den (virker én gang). */
export type Navigationsvagt = (fortsaet: () => void) => boolean;
let vagt: Navigationsvagt | null = null;
export function saetNavigationsvagt(v: Navigationsvagt | null): void {
  vagt = v;
}

const stateObjekt = (s: unknown): Record<string, unknown> => (s !== null && typeof s === 'object' ? s as Record<string, unknown> : {});
function laesIndeks(): number | null {
  const n = stateObjekt(window.history.state).navIndeks;
  return typeof n === 'number' ? n : null;
}
const laesSti = () => window.location.pathname + window.location.search;

// Den indgang, appen viser: indeks (null = ukendt, en indgang fra før denne udgave) og adresse.
let aktuelt: number | null = null;
let aktuelSti = '';
let aktueltHash = '';
// Målet for et hop, der allerede er sagt ja til; dets popstate går forbi vagten.
let forbiTil: number | null = null;
// Sat, mens browseren er på vej tilbage til den viste indgang efter et holdt tilbage-tryk.
let gendannelse: ReturnType<typeof setTimeout> | null = null;
let efterGendannelse: (() => void) | null = null;
// Efter et popstate er historikken snart i ro. Er der intet set endnu, er hoppet nok bare langsomt; et ekstra hop oveni
// ville ramme et trin for langt, så dér ventes der længere.
const RO_EFTER_POPSTATE_MS = 250;
const RO_UDEN_POPSTATE_MS = 1000;
const GENDAN_FORSOEG = 3;

function huskSted() {
  aktuelSti = laesSti();
  aktueltHash = window.location.hash;
}
function skrivIndeks(indeks: number) {
  window.history.replaceState({ ...stateObjekt(window.history.state), navIndeks: indeks }, '');
}

// Browseren står på en indgang, som appen skal vise.
function modtag(maal: number | null) {
  if (maal === null && aktuelt !== null && laesSti() === aktuelSti) {
    // Et hash-link laver selv en ny indgang uden indeks lige efter den aktuelle (samme hash igen erstatter den).
    maal = aktuelt + (window.location.hash === aktueltHash ? 0 : 1);
    skrivIndeks(maal);
  }
  aktuelt = maal;
  huskSted();
  notify();
}

// Gå tilbage til den viste indgang. Trykker brugeren igen, før hoppet er landet, passer afstanden ikke; så prøves der på ny,
// når historikken har været i ro. Lykkes det ikke, vises den indgang, browseren står på, så routeren aldrig sidder fast.
function gendan(forsoeg: number) {
  const her = laesIndeks();
  if (her !== aktuelt && her !== null && aktuelt !== null && forsoeg < GENDAN_FORSOEG) {
    ventPaaGendannelse(forsoeg, RO_UDEN_POPSTATE_MS);
    window.history.go(aktuelt - her);
    return;
  }
  if (gendannelse !== null) clearTimeout(gendannelse);
  gendannelse = null;
  if (her !== aktuelt) modtag(her);
  const naeste = efterGendannelse;
  efterGendannelse = null;
  naeste?.();
}
let gendanForsoeg = 0;
function ventPaaGendannelse(forsoeg: number, ms: number) {
  gendanForsoeg = forsoeg;
  if (gendannelse !== null) clearTimeout(gendannelse);
  gendannelse = setTimeout(() => gendan(forsoeg + 1), ms);
}
// En navigation må ikke lægges oven på en indgang, browseren er på vej væk fra.
function naarGendannet(fn: () => void) {
  if (gendannelse !== null) efterGendannelse = fn;
  else fn();
}

function onPopstate() {
  const maal = laesIndeks();
  if (gendannelse !== null) {
    if (maal === aktuelt) gendan(0);
    else ventPaaGendannelse(gendanForsoeg, RO_EFTER_POPSTATE_MS);
    return;
  }
  const godkendt = maal !== null && maal === forbiTil;
  forbiTil = null;
  if (!vagt || godkendt || maal === null || aktuelt === null || maal === aktuelt) {
    modtag(maal);
    return;
  }
  // svar: vagten er ved at svare · holdt: navigationen venter på fortsaet() · slut: gennemført eller opgivet.
  let fase = 'svar' as 'svar' | 'holdt' | 'slut';
  const holdes = vagt(() => {
    const foer = fase;
    fase = 'slut';
    if (foer !== 'holdt') return;
    naarGendannet(() => {
      if (aktuelt === null || maal === aktuelt) return;
      forbiTil = maal;
      window.history.go(maal - aktuelt);
    });
  });
  if (!holdes || fase === 'slut') {
    fase = 'slut';
    modtag(maal);
    return;
  }
  fase = 'holdt';
  gendan(0);
}

if (typeof window !== 'undefined') {
  // En frisk sideindlæsning har intet indeks; en genindlæsning midt i historikken beholder sit.
  aktuelt = laesIndeks();
  if (aktuelt === null) {
    aktuelt = 0;
    skrivIndeks(0);
  }
  huskSted();
  window.addEventListener('popstate', onPopstate);
}

// forbiVagt: kun når intet forlades, fx når adressen skal vise den person, der allerede er åben.
export function navigate(path: string, opts: { replace?: boolean; state?: unknown; forbiVagt?: boolean } = {}) {
  let brugt = false;
  const gennemfoer = () => {
    if (brugt) return;
    brugt = true;
    naarGendannet(() => {
      const indeks = opts.replace ? aktuelt ?? 0 : (aktuelt ?? -1) + 1;
      const state = { ...stateObjekt(opts.state), navIndeks: indeks };
      if (opts.replace) window.history.replaceState(state, '', path);
      else window.history.pushState(state, '', path);
      aktuelt = indeks;
      huskSted();
      notify();
    });
  };
  if (!opts.forbiVagt && vagt?.(gennemfoer)) return;
  gennemfoer();
}

// Sti og query (fx ?fokus=, ?q=). Opdaterer også, når kun query ændres — usePath gør ikke, fordi
// den kun sammenligner pathname. Returnerer et nyt objekt kun ved reel ændring (stabil som dep).
export type Location = { path: string; search: string };
export function useLocation(): Location {
  const read = (): Location => ({ path: window.location.pathname, search: window.location.search });
  const [loc, setLoc] = useState<Location>(read);
  useEffect(() => {
    const onChange = () => setLoc((cur) => {
      const next = read();
      return next.path === cur.path && next.search === cur.search ? cur : next;
    });
    listeners.add(onChange);
    return () => {
      listeners.delete(onChange);
    };
  }, []);
  return loc;
}

/** Kalder fn ved hver navigation, også når kun history.state er en anden. */
export function useVedNavigation(fn: () => void): void {
  const nyeste = useRef(fn);
  useLayoutEffect(() => { nyeste.current = fn; });
  useEffect(() => {
    const kald = () => nyeste.current();
    listeners.add(kald);
    return () => { listeners.delete(kald); };
  }, []);
}

export function usePath(): string {
  const [path, setPath] = useState(() => window.location.pathname);
  useEffect(() => {
    const onChange = () => setPath(window.location.pathname);
    listeners.add(onChange);
    return () => {
      listeners.delete(onChange);
    };
  }, []);
  return path;
}
