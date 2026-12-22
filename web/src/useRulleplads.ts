// Siden ruller i en indre beholder, så browseren husker ikke selv, hvor læseren var (#820, R38-16). Her gemmes placeringen
// pr. historikindgang: tilbage og frem lander samme sted, og en ny side begynder øverst med fokus i
// indholdet, så skærmlæser og tastatur følger med.
import { useEffect, useLayoutEffect, useRef, type RefObject } from 'react';

const GENSKAB_HOEJST_MS = 3000; // indholdet kan lande efter skiftet; så længe prøves der
const STILLE_MS = 500; // placeringen har holdt så længe: færdig
const RULLETASTER = new Set(['PageDown', 'PageUp', 'Home', 'End', 'ArrowDown', 'ArrowUp', ' ']);

// Hver historikindgang får et mærke i history.state. Findes mærket allerede, er læseren kommet tilbage (eller frem) til den.
type Tilstand = { navIndeks?: number; rulleId?: string } | null;
const tilstand = () => window.history.state as Tilstand;
let naeste = 0;

export function useRulleplads(ref: RefObject<HTMLElement | null>, sti: string, soegning: string) {
  const pladser = useRef(new Map<string, number>());
  const vist = useRef<{ id: string; indeks: number | undefined } | null>(null); // indgangen, der vises
  const forrigeSti = useRef(sti);
  const genskaber = useRef<(() => void) | null>(null); // stopper en genskabelse i gang

  useEffect(() => {
    // Tastaturet ruller kun en beholder, der har fokus; uden fokus nogen steder får indholdet det.
    const vedTast = (e: KeyboardEvent) => {
      if (RULLETASTER.has(e.key) && !e.defaultPrevented && !dialogAaben() && (!document.activeElement || document.activeElement === document.body)) {
        ref.current?.focus({ preventScroll: true });
      }
    };
    const vedRul = (e: Event) => {
      if (e.target === ref.current && !genskaber.current && vist.current) pladser.current.set(vist.current.id, ref.current!.scrollTop);
    };
    window.addEventListener('keydown', vedTast);
    document.addEventListener('scroll', vedRul, true); // beholderen monteres først efter en evt. fejlskærm
    return () => {
      window.removeEventListener('keydown', vedTast);
      document.removeEventListener('scroll', vedRul, true);
      genskaber.current?.();
    };
  }, [ref]);

  useLayoutEffect(() => {
    const { rulleId, navIndeks: indeks } = tilstand() ?? {};
    // Samme løbenummer = indgangen er erstattet (replace: filter, sammenlagt id). Den beholder sit mærke, og siden bliver,
    // hvor den er: skiftet kan komme, mens læseren skriver et andet sted.
    const erstattet = !!vist.current && indeks !== undefined && vist.current.indeks === indeks;
    const erHop = !erstattet && rulleId !== undefined && rulleId !== vist.current?.id;
    const id = rulleId ?? (erstattet ? vist.current!.id : `${Date.now()}-${naeste++}`);
    if (rulleId === undefined) window.history.replaceState({ ...tilstand(), rulleId: id }, '');
    vist.current = { id, indeks };
    const nySti = forrigeSti.current !== sti;
    forrigeSti.current = sti;
    if (erstattet) return;
    if (erHop) {
      genskaber.current?.();
      const el = ref.current;
      if (el) genskaber.current = genskab(el, pladser.current.get(id) ?? 0, () => { genskaber.current = null; });
      if (nySti) fokuserIndhold(ref);
      return;
    }
    genskaber.current?.();
    if (!nySti) { // samme side, fx en ny fokusperson: siden bliver, hvor den er, og pladsen gælder også den nye indgang
      if (ref.current) pladser.current.set(id, ref.current.scrollTop);
      return;
    }
    if (ref.current) ref.current.scrollTop = 0;
    fokuserIndhold(ref);
  }, [ref, sti, soegning]);
}

const dialogAaben = () => document.querySelector('[aria-modal="true"]') !== null;

// Flytter fokus til indholdet, når den nye side er tegnet, medmindre siden selv har sat fokus i et felt, eller en dialog er åben.
function fokuserIndhold(ref: RefObject<HTMLElement | null>): void {
  const foer = document.activeElement;
  setTimeout(() => {
    const el = ref.current, nu = document.activeElement;
    if (!el || dialogAaben() || (nu && nu !== foer && nu !== document.body)) return;
    el.focus({ preventScroll: true });
  }, 0);
}

function genskab(el: HTMLElement, maal: number, faerdig: () => void): () => void {
  const start = performance.now();
  let holdt: number | null = null, ramme = 0, slut = false;
  const stop = () => {
    if (slut) return;
    slut = true;
    cancelAnimationFrame(ramme);
    for (const t of ['wheel', 'touchstart', 'pointerdown', 'keydown']) window.removeEventListener(t, stop, true);
    faerdig();
  };
  const trin = () => {
    if (slut) return;
    const nu = performance.now();
    if (Math.abs(el.scrollTop - maal) > 1) { el.scrollTop = maal; holdt = null; }
    if (Math.abs(el.scrollTop - maal) <= 1) holdt ??= nu;
    if (nu - start > GENSKAB_HOEJST_MS || (holdt !== null && nu - holdt > STILLE_MS)) stop();
    else ramme = requestAnimationFrame(trin);
  };
  // Tager læseren selv over, slippes siden straks.
  for (const t of ['wheel', 'touchstart', 'pointerdown', 'keydown']) window.addEventListener(t, stop, true);
  trin();
  return stop;
}
