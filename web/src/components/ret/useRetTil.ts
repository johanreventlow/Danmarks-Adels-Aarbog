// Kontakten »Ret denne side« (#552, etape 2d). Læsersiden henter filen, så den holdes lille; knapperne bor i RetLag, som
// først hentes, når en redaktør slår kontakten til.
import { useCallback, useEffect, useRef, useState, type ComponentType } from 'react';

const NOEGLE = 'daa.ret-til';
// Fanens lager kan være slået fra; så huskes valget kun, til siden forlades.
const lager = <T,>(f: (s: Storage) => T): T | null => { try { return f(window.sessionStorage); } catch { return null; } };

/** Et logout i fanen slår kontakten fra, også når personsiden ikke vises. */
export function useGlemRetVedLogud(erRedaktoer: boolean, efter?: () => void): void {
  const foer = useRef(erRedaktoer);
  useEffect(() => {
    if (foer.current && !erRedaktoer) { lager((s) => s.removeItem(NOEGLE)); efter?.(); }
    foer.current = erRedaktoer;
  });
}

export function useRetTil(erRedaktoer: boolean): { til: boolean; skift: () => void } {
  const [valgt, setValgt] = useState(() => lager((s) => s.getItem(NOEGLE)) === '1');
  useGlemRetVedLogud(erRedaktoer, () => setValgt(false));
  const skift = useCallback(() => {
    lager((s) => (valgt ? s.removeItem(NOEGLE) : s.setItem(NOEGLE, '1')));
    setValgt(!valgt);
  }, [valgt]);
  return { til: erRedaktoer && valgt, skift };
}

type Lag = typeof import('./RetLag');
/** Browseren henter ikke en fejlet fil igen (som i Side.tsx), så »Prøv igen« genindlæser siden. */
export const sideHandling = { genindlaes: () => window.location.reload() };
/** Knapperne hentes først, når kontakten er slået til. Fejler det (fx efter en ny udgivelse), står siden stadig. */
export function useRetLag(til: boolean): { RetKnap: Lag['default'] | null; fejl: boolean; proevIgen: () => void } {
  const [knap, setKnap] = useState<{ Knap: ComponentType<Parameters<Lag['default']>[0]> } | null>(null);
  const [fejl, setFejl] = useState(false);
  useEffect(() => {
    if (til && !knap) import('./RetLag').then((m) => setKnap({ Knap: m.default }), () => setFejl(true));
  }, [til, knap]);
  return { RetKnap: til && knap ? (knap.Knap as Lag['default']) : null, fejl: til && fejl, proevIgen: () => sideHandling.genindlaes() };
}
