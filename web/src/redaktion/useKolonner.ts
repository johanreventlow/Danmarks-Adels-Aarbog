import { useEffect, useState } from 'react';
import { HAR_KOLONNER, hentKolonner } from '../data/redaktionLister';

const INGEN: ReadonlyMap<string, string> = new Map();

/** Det, en liste i fuld bredde henter ud over posterne selv, fx antal ejere (#552). Fejler det, vises listen uden. */
export function useKolonner(slags: string, vises: boolean, revision: number) {
  const [svar, setSvar] = useState<{ slags: string; kolonner: ReadonlyMap<string, string> | 'fejl' } | null>(null);
  const hent = vises && HAR_KOLONNER.includes(slags);
  useEffect(() => {
    if (!hent) return;
    let alive = true;
    hentKolonner(slags).then((kolonner) => { if (alive) setSvar({ slags, kolonner }); }, () => { if (alive) setSvar({ slags, kolonner: 'fejl' }); });
    return () => { alive = false; };
  }, [slags, hent, revision]);
  const mit = hent && svar?.slags === slags ? svar.kolonner : INGEN;
  return mit === 'fejl' ? { kolonner: INGEN, fejl: true } : { kolonner: mit, fejl: false };
}
