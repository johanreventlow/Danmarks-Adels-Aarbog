// Fokusstyring for modale overlays (review 37 W8): Lightbox, MapLightbox og login-dialogen.
// - Ved åbning flyttes fokus ind i dialogen (første fokuserbare element, ellers containeren selv).
// - Tab og Shift+Tab bliver i dialogen (en skærmlæser- eller tastaturbruger kan ikke »falde ud« bag overlayet).
// - Esc kalder onEscape, hvis kalderen ønsker det (Lightbox/MapLightbox har deres egen Esc-håndtering).
// - Ligger flere lag oven på hinanden, reagerer kun det senest åbnede på Esc og Tab (stak på modulniveau).
// - Ved lukning får det element, der havde fokus før åbning, fokus igen — hvis det stadig findes.
import { useEffect, useRef, type RefObject } from 'react';

const FOKUSERBAR = 'a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), summary, [tabindex]:not([tabindex="-1"])';

// Åbne lag, ældste først. Kun det sidste reagerer på tastaturet.
const lagStak: symbol[] = [];

function fokuserbare(container: HTMLElement): HTMLElement[] {
  return [...container.querySelectorAll<HTMLElement>(FOKUSERBAR)].filter((el) => !el.hasAttribute('inert'));
}

// `ikkeModal`: et panel ved siden af indholdet. Fokus flyttes ind, Esc og tilbagegivelsen virker, men Tab holdes ikke inde.
export function useModalFokus(ref: RefObject<HTMLElement | null>, opts?: { onEscape?: () => void; startFokus?: RefObject<HTMLElement | null>; ikkeModal?: boolean }) {
  const onEscapeRef = useRef(opts?.onEscape);
  const ikkeModalRef = useRef(opts?.ikkeModal);
  useEffect(() => { onEscapeRef.current = opts?.onEscape; ikkeModalRef.current = opts?.ikkeModal; });
  const startFokus = opts?.startFokus;

  useEffect(() => {
    const container = ref.current;
    if (!container) return;
    const lag = Symbol('modalt-lag');
    lagStak.push(lag);
    const foer = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    const start = startFokus?.current ?? fokuserbare(container)[0] ?? container;
    if (start === container && !container.hasAttribute('tabindex')) container.setAttribute('tabindex', '-1');
    start.focus();

    const onKey = (e: KeyboardEvent) => {
      if (lagStak[lagStak.length - 1] !== lag) return;
      if (e.key === 'Escape' && onEscapeRef.current) { e.preventDefault(); onEscapeRef.current(); return; }
      if (e.key !== 'Tab' || ikkeModalRef.current) return;
      const liste = fokuserbare(container);
      if (!liste.length) { e.preventDefault(); container.focus(); return; }
      const foerste = liste[0];
      const sidste = liste[liste.length - 1];
      const aktiv = document.activeElement;
      if (e.shiftKey && (aktiv === foerste || aktiv === container || !container.contains(aktiv))) { e.preventDefault(); sidste.focus(); }
      else if (!e.shiftKey && (aktiv === sidste || !container.contains(aktiv))) { e.preventDefault(); foerste.focus(); }
    };
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('keydown', onKey);
      const plads = lagStak.indexOf(lag);
      if (plads >= 0) lagStak.splice(plads, 1);
      if (foer?.isConnected) foer.focus();
    };
    // Kun ved åbning/lukning — ikke ved hvert render.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
}
