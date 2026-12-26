// Læserens foldede model til den samlede side (#552). Den er stor, så den hentes først, når siden åbnes, og beholdes, til
// noget har ændret, hvem der er samme person.
import { useCallback, useEffect, useRef, useState } from 'react';
import { loadModel } from '../data/model';
import type { AppModel, Model } from '../data/types';
import { oversaetFejl, type Change } from '../data/redaktionWrite';

// Skrivninger, der ændrer personer, grupper eller familier. Personens egne oplysninger henter siden selv igen.
const AENDRER_MODELLEN = new Set<Change['art']>(['sammeSom', 'fjernSammeSom', 'opretPerson', 'sletPerson', 'sletPersonHelt',
  'opretUnion', 'tilfoejBarn', 'tilfoejPartner', 'sletFamilieLink', 'flytBarn', 'setFamilieKonfidens', 'setFamilieOrdinal', 'setFamilieType', 'foraeldrePaastand', 'vaelgForaeldre']);
// Kønnet står på personen i modellen (pronomenet i de dæmpede noter).
export const aendrerSamletModel = (c: Change): boolean => AENDRER_MODELLEN.has(c.art) || (c.art === 'fakta' && c.felt === 'koen');
// En fortrydelse kendes kun på den fortrudte handlings navn: er den ukendt, hentes modellen igen.
export const fortrydelseAendrerSamletModel = (handling: string | null | undefined): boolean =>
  !/oplysning|fakta|ocr|konklusion|relation|ejerforhold/.test(handling ?? '');

/** `hovedmodel`: arbejdsbordets egen, ufoldede model; henter det den igen, er den foldede også forældet. `revision` gør det samme. */
export function useSamletModel(aktiv: boolean, hovedmodel: Model | null, revision: number): { model: AppModel | null; fejl: string | null; proevIgen: () => void } {
  const [forsoeg, setForsoeg] = useState(0);
  const proevIgen = useCallback(() => setForsoeg((n) => n + 1), []);
  // Skiftet opdages under render, så den gamle model aldrig når at blive vist sammen med den nye.
  const hoved = useRef({ model: hovedmodel, nr: 0 });
  if (hoved.current.model !== hovedmodel) {
    hoved.current = { model: hovedmodel, nr: hoved.current.nr + (hoved.current.model ? 1 : 0) }; // den første hentning forælder intet
  }
  const noegle = `${revision}:${hoved.current.nr}:${forsoeg}`;
  const [svar, setSvar] = useState<{ noegle: string; model: AppModel | null; fejl: string | null } | null>(null);
  const gaeldende = svar?.noegle === noegle ? svar : null;
  const hentet = gaeldende !== null;
  useEffect(() => {
    if (!aktiv || hentet) return;
    let alive = true;
    loadModel().then(
      (model) => { if (alive) setSvar({ noegle, model, fejl: null }); },
      (e) => { if (alive) setSvar({ noegle, model: null, fejl: oversaetFejl(String((e as Error)?.message ?? e)) }); },
    );
    return () => { alive = false; };
  }, [aktiv, hentet, noegle]);
  return { model: gaeldende?.model ?? null, fejl: gaeldende?.fejl ?? null, proevIgen };
}
