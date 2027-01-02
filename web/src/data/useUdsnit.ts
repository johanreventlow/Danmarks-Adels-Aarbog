// Hvornår en side bruger én slægts udsnit, og hvilket (#622 punkt 1b, trin 2). Folgesvend afgør, om siden skal have et; her hentes, gemmes og
// glemmes det. glem() kaldes ved hvert sessionsskift, før noget nyt hentes, så et udsnit aldrig når en anden læser.
import { useCallback, useEffect, useRef, useState } from 'react';
import { LEVETID_MS } from './personDetaljeCache';
import type { UdsnitNoegle } from './udsnit';
import type { UdsnitModel } from './udsnitModel';
import { LANGSOMT_MS } from './useKreds';

const MAKS_UDSNIT = 4;
// Koden hentes samtidig med startfilens svar. Kan den ikke hentes, hjælper kun en genindlæsning: Chrome henter ikke samme fil igen (Side.tsx).
class FilFejl extends Error { constructor(readonly aarsag: unknown) { super('udsnittets kode kunne ikke hentes'); } }
const hentUdsnit = async (n: UdsnitNoegle) =>
  (await import('./udsnit').catch((e) => { throw new FilFejl(e); })).hentUdsnit(n);

// fuld: siden bruger hele registret. venter: det vides ikke endnu, hvad siden skal spørge om. fejl: databasen svarede ikke (»Prøv igen«), eller
// kodefilen kunne ikke hentes (genindlaes). Et vist udsnit står, til læseren går videre: også under et loginforsøg, og når hele registret lander.
export type UdsnitTilstand = 'fuld' | 'venter' | 'henter' | 'udsnit' | 'findesIkke' | 'fejl';
type Svar = { udsnit: UdsnitModel } | { findesIkke: true } | { brugFuld: true } | { fejl: true; genindlaes: boolean };
type LoadGeo = UdsnitModel['loadGeo'];

export function useUdsnit({ slaegtId, venter, harModel, synlige }: {
  slaegtId: string | null; // slægten, siden viser, også mens der ventes, hvis den kendes; null = siden bruger hele registret (eller venter)
  venter: boolean; // rollen eller slægtslisten er ikke kendt, eller et login er i gang: intet nyt hentes, og et svar på vej kasseres
  harModel: boolean; // hele registret er hentet; kun et udsnit, der allerede vises, bruges stadig
  synlige: string; // de slægter, læseren ser; ændres de, gælder de gemte ikke
}) {
  const gemteRef = useRef<{ noegle: string; udsnit: UdsnitModel; tid: number }[]>([]); // ældste først
  const generationRef = useRef(0); // tælles op straks i glem(), så et svar mellem glem() og næste render kasseres
  const [generation, setGeneration] = useState(0);
  const noegle = slaegtId === null ? null : `${synlige}|${slaegtId}`;
  const slaaOp = (n: string) => gemteRef.current.find((g) => g.noegle === n && Date.now() - g.tid <= LEVETID_MS)?.udsnit;
  const [side, setSide] = useState<{ noegle: string | null; svar: Svar | null }>({ noegle: null, svar: null });
  const [langsomt, setLangsomt] = useState(false);
  const [henterIgen, setHenterIgen] = useState(false);

  // Ny slægt: afgøres under render, så et gemt udsnit vises uden ét »Henter …«, og den forrige slægt aldrig står under den nyes navn.
  if (side.noegle !== noegle) {
    const gemt = noegle === null || harModel || venter ? undefined : slaaOp(noegle);
    setSide({ noegle, svar: gemt ? { udsnit: gemt } : null });
  }
  const svar = side.noegle === noegle ? side.svar : null;
  const tilstand: UdsnitTilstand = svar && 'udsnit' in svar ? 'udsnit' : harModel ? 'fuld'
    : noegle === null ? (venter ? 'venter' : 'fuld')
    : !svar ? (venter ? 'venter' : 'henter') : 'findesIkke' in svar ? 'findesIkke' : 'brugFuld' in svar ? 'fuld' : 'fejl';

  const gem = useCallback((n: string, udsnit: UdsnitModel) => {
    if (udsnit.ufuldstaendig) return; // hentes forfra næste gang
    gemteRef.current = [...gemteRef.current.filter((g) => g.noegle !== n), { noegle: n, udsnit, tid: Date.now() }].slice(-MAKS_UDSNIT);
  }, []);

  // Også slægtslisten eller rollen kan trække ud; da er der intet udsnit at spørge om igen, og siden selv ved, hvad der skal prøves.
  const venterPaaNoegle = tilstand === 'venter';
  useEffect(() => {
    if (!venterPaaNoegle) return;
    const ur = setTimeout(() => setLangsomt(true), LANGSOMT_MS);
    return () => { clearTimeout(ur); setLangsomt(false); };
  }, [venterPaaNoegle]);

  const spoergRef = useRef<(() => void) | null>(null);
  const skalHente = tilstand === 'henter';
  useEffect(() => {
    if (!skalHente || slaegtId === null || noegle === null) return;
    const gen = generationRef.current;
    let aaben = true, iGang = 0;
    let ur: ReturnType<typeof setTimeout> | undefined;
    const land = (s: Svar) => {
      aaben = false; // første svar vinder
      clearTimeout(ur);
      setLangsomt(false);
      setSide((nu) => (nu.noegle === noegle ? { noegle, svar: s } : nu));
    };
    const spoerg = () => {
      iGang++;
      setLangsomt(false);
      clearTimeout(ur);
      ur = setTimeout(() => setLangsomt(true), LANGSOMT_MS);
      hentUdsnit({ slaegtId }).then((s) => {
        if (!aaben || gen !== generationRef.current) return;
        if ('udsnit' in s) gem(noegle, s.udsnit);
        land(s);
      }, (e) => {
        iGang--;
        if (!aaben || gen !== generationRef.current) return;
        console.warn('[udsnit] kunne ikke hentes:', e);
        if (iGang > 0) setLangsomt(true); else land({ fejl: true, genindlaes: e instanceof FilFejl });
      });
    };
    spoergRef.current = spoerg;
    spoerg();
    return () => { aaben = false; clearTimeout(ur); spoergRef.current = null; setLangsomt(false); };
  }, [skalHente, slaegtId, noegle, generation, gem]);

  const glem = useCallback(() => {
    generationRef.current += 1;
    gemteRef.current = [];
    setGeneration(generationRef.current);
    setHenterIgen(false);
    setSide((s) => ({ noegle: s.noegle, svar: null }));
  }, []);
  /** Efter en fejl, eller ved siden af et langsomt svar. */
  const proevIgen = useCallback(() => {
    if (spoergRef.current) spoergRef.current();
    else setSide((s) => (s.svar && 'fejl' in s.svar ? { noegle: s.noegle, svar: null } : s));
  }, []);
  /** Manglede en af de små tabeller, hentes udsnittet igen, mens det viste bliver stående. Kun et helt udsnit tages i brug. */
  const hentIgen = useCallback(() => {
    if (slaegtId === null || noegle === null) return;
    const gen = generationRef.current;
    setHenterIgen(true);
    hentUdsnit({ slaegtId }).then((s) => {
      if (gen !== generationRef.current || !('udsnit' in s) || s.udsnit.ufuldstaendig) return;
      gem(noegle, s.udsnit);
      // Stederne følger med, til de nye er hentet, så et åbent kort ikke tømmes.
      // Er siden imens gået over til hele registret, skifter den ikke tilbage.
      setSide((nu) => (nu.noegle === noegle && nu.svar && 'udsnit' in nu.svar ? { noegle, svar: { udsnit: { ...s.udsnit, geo: nu.svar.udsnit.geo } } } : nu));
    }).catch((e) => console.warn('[udsnit] kunne ikke hentes igen:', e))
      .finally(() => { if (gen === generationRef.current) setHenterIgen(false); });
  }, [slaegtId, noegle, gem]);
  // Stederne skrives til netop det udsnit, de blev hentet for, også når læseren er gået videre.
  const saetGeo = useCallback((loadGeo: LoadGeo, geo: UdsnitModel['geo']) => {
    const med = (u: UdsnitModel) => (u.loadGeo === loadGeo ? { ...u, geo } : u);
    gemteRef.current = gemteRef.current.map((g) => ({ ...g, udsnit: med(g.udsnit) }));
    setSide((s) => (s.svar && 'udsnit' in s.svar && s.svar.udsnit.loadGeo === loadGeo ? { ...s, svar: { udsnit: med(s.svar.udsnit) } } : s));
  }, []);

  return { tilstand, udsnit: svar && 'udsnit' in svar ? svar.udsnit : null, genindlaes: !!svar && 'fejl' in svar && svar.genindlaes, langsomt, henterIgen, proevIgen, hentIgen, glem, saetGeo };
}
