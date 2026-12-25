// Kontakten »Ret denne side« (#552, etape 2d). Læsersiden henter filen, så den holdes lille; knapperne bor i RetLag, som
// først hentes, når en redaktør slår kontakten til.
import { useCallback, useEffect, useRef, useState, type ComponentType } from 'react';

const NOEGLE = 'daa.ret-til';
// Fanens lager kan være slået fra; så huskes valget kun, til siden forlades.
const lager = <T,>(f: (s: Storage) => T): T | null => { try { return f(window.sessionStorage); } catch { return null; } };

export const glemRet = (): void => { lager((s) => { s.removeItem(NOEGLE); s.removeItem(OEVE); }); };
// Arbejdsbordets øvetilstand huskes i fanen (værdien er brugerens id), så en tur til læsersiden ikke slår den fra.
const OEVE = 'daa.oeve';
export const erOevende = (userId: string): boolean => lager((s) => s.getItem(OEVE)) === userId;
export const huskOeve = (userId: string | null): void => { lager((s) => (userId ? s.setItem(OEVE, userId) : s.removeItem(OEVE))); };

/** Et logout i fanen slår kontakten fra, også når personsiden ikke vises. */
export function useGlemRetVedLogud(erRedaktoer: boolean, efter?: () => void): void {
  const foer = useRef(erRedaktoer);
  useEffect(() => {
    if (foer.current && !erRedaktoer) { glemRet(); efter?.(); }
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
export function useRetLag(til: boolean): { RetKnap: Lag['default'] | null; fejl: boolean; proevIgen: (udgave: string | null) => void } {
  const [knap, setKnap] = useState<{ Knap: ComponentType<Parameters<Lag['default']>[0]> } | null>(null);
  const [fejl, setFejl] = useState(false);
  useEffect(() => {
    if (til && !knap) import('./RetLag').then((m) => setKnap({ Knap: m.default }), () => setFejl(true));
  }, [til, knap]);
  return { RetKnap: til && knap ? (knap.Knap as Lag['default']) : null, fejl: til && fejl && !knap, proevIgen: (udgave) => {
    // Genindlæsningen må ikke skifte udgave under redaktøren.
    if (udgave) window.history.replaceState(window.history.state, '', `${window.location.pathname}?udgave=${encodeURIComponent(udgave)}`);
    sideHandling.genindlaes();
  } };
}
