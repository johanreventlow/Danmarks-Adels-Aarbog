// Sandt, når alt er hentet, eller når læseren har ventet længe nok (R38-21). Bruges til at holde indhold tilbage, som ellers
// ville blive skubbet ned af det, der lander over det. Loftet sikrer, at et kald, der hænger, aldrig skjuler det for altid.
// noegle: et nyt emne (fx en ny person) starter forfra.
import { useEffect, useState } from 'react';

export const VENT_HOEJST_MS = 3000;

export function useKlarEllerVent(klar: boolean, noegle: string): boolean {
  const [visFor, setVisFor] = useState<string | null>(null);
  useEffect(() => {
    if (klar) { setVisFor(noegle); return; } // vist én gang: skjules ikke igen, fx ved »Prøv igen«
    const t = setTimeout(() => setVisFor(noegle), VENT_HOEJST_MS);
    return () => clearTimeout(t);
  }, [klar, noegle]);
  return klar || visFor === noegle;
}
