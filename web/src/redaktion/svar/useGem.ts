// Det fælles for svarenes »Gem« (#552): ét gem ad gangen, »ændret imens«, fejlen i formularen, og et sent svar må ikke røre en
// formular, der er åbnet siden.
import { useEffect, useRef, useState } from 'react';
import { useMeldGemt } from '../../data/ugemt';

/** `vist`: det, siden viser lige nu. Er det skiftet, siden ændringen blev opdaget, er siden hentet igen. */
export function useGem<V>(vist: V) {
  // `foer` = det viste, da ændringen blev opdaget; null = forskellen er set i det genhentede.
  const [aendret, setAendret] = useState<{ foer: V | null } | null>(null);
  const [fejl, setFejl] = useState<string | null>(null);
  const [gemmer, setGemmer] = useState(false);
  const gemmerRef = useRef(false); // to klik kan nå frem, før knappen er tegnet om
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);
  const meldGemt = useMeldGemt();

  async function koer(arbejde: () => Promise<void>, vedFejl: (e: unknown) => void) {
    if (gemmerRef.current) return;
    gemmerRef.current = true; setGemmer(true); setFejl(null); setAendret(null);
    try {
      await arbejde();
    } catch (e) {
      vedFejl(e);
    } finally {
      gemmerRef.current = false; setGemmer(false);
    }
  }
  const erAendret = () => setAendret({ foer: vist });
  return {
    fejl, setFejl, gemmer, monteret, koer, erAendret,
    aendret: aendret !== null,
    /** Ændret imens, og siden viser stadig det gamle. */
    venter: aendret !== null && aendret.foer === vist,
    nulstil: () => { setFejl(null); setAendret(null); },
    genhentetMedAndet: () => setAendret((a) => a ?? { foer: null }),
    onKonflikt: () => { if (!monteret.current) return false; erAendret(); return true; },
    // Svarede gemmet et ventende spørgsmål, er redaktøren på vej et andet sted hen, og intet skal lukkes.
    luk: async (noegle: string, onGemt: () => Promise<void> | void) => { if (monteret.current && !meldGemt(noegle)) await onGemt(); },
  };
}
