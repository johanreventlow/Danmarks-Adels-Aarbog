import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { navigate, useLocation } from '../router';
import { laesAdresse, skrivAdresse, type RedAdresse } from './adresse';

const SKRIV_EFTER_MS = 250; // en browser kan afvise mange udskiftninger af adressen i træk

/**
 * Den åbne listes søgning, filter og sortering, som de står i adressen (#552). Ændringer udskifter adressen uden et nyt trin i
 * tilbageknappen og uden om advarslen om ugemt tekst: en post ved siden af listen bliver stående. Søgeteksten gælder straks,
 * men skrives først, når der har været en pause.
 */
export function useListeAdresse() {
  const { path, search } = useLocation();
  const iAdressen = useMemo(() => laesAdresse(path, search), [path, search]);
  const [q, setQ] = useState(iAdressen.q);
  const qNu = useRef(q);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const saetQ = (ny: string) => { clearTimeout(timer.current); qNu.current = ny; setQ(ny); };
  // Før siden vises: en senere nulstilling kunne slette det, der allerede var skrevet i feltet.
  useLayoutEffect(() => { saetQ(iAdressen.q); }, [path, iAdressen.q]);
  useEffect(() => () => clearTimeout(timer.current), []);

  const skift = useCallback((ret: Partial<RedAdresse> = {}) => {
    clearTimeout(timer.current);
    const nu = window.location.pathname + window.location.search;
    const ny = skrivAdresse({ ...laesAdresse(window.location.pathname, window.location.search), q: qNu.current, ...ret });
    if (ny !== nu) navigate(ny, { replace: true, forbiVagt: true });
  }, []);
  const saetSoeg = useCallback((ny: string) => {
    saetQ(ny);
    timer.current = setTimeout(() => skift(), SKRIV_EFTER_MS);
  }, [skift]);
  /** Søgeteksten lige nu, også fra et sent svar. */
  const soegNu = useCallback(() => qNu.current, []);
  const adresse = useMemo(() => ({ ...iAdressen, q }), [iAdressen, q]);
  return { adresse, skift, saetSoeg, soegNu };
}
