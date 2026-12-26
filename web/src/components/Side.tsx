// En side i sin egen fil (#622 trin 4). Ikke React.lazy: den viser ventetilstanden et øjeblik, også når filen er hentet.
import { createElement, useEffect, useState, useSyncExternalStore, type ComponentType } from 'react';
import { T } from '../theme';
import { useLocation } from '../router';
import { PanelGraense } from './PanelGraense';
import { Tilstand, tilstandPrimaer } from './Tilstand';

type Hent = () => Promise<unknown>;
const hentet = new Map<Hent, unknown>();
const iGang = new Map<Hent, Promise<void>>();
const lyttere = new Set<() => void>();
const abonner = (l: () => void) => { lyttere.add(l); return () => { lyttere.delete(l); }; };

export function hentSide(hent: Hent): Promise<void> {
  if (hentet.has(hent)) return Promise.resolve();
  let p = iGang.get(hent);
  if (!p) {
    p = hent().then((m) => { hentet.set(hent, m); lyttere.forEach((l) => l()); }).finally(() => { iGang.delete(hent); });
    iGang.set(hent, p);
  }
  return p;
}

const sideFejl = (proevIgen: () => void) => (
  <div style={plads}>
    <Tilstand fejl helSide etiket="Noget gik galt" titel="Siden kunne ikke vises"
      handlinger={<button type="button" onClick={proevIgen} style={tilstandPrimaer}>Prøv igen</button>}>
      Resten af Aarbogen virker stadig. Prøv igen, eller vælg en anden side i menuen.
    </Tilstand>
  </div>
);
const plads = { padding: '40px clamp(16px, 4vw, 40px)' } as const;

// `del`: ikke en hel side, men en del af en; står i beskeden, hvis den fejler.
// `stille`: hverken ventetilstand eller fejl (panelet ved siden af træet, der selv siger begge dele).
export function lavSide<M, P extends object>(hent: () => Promise<M>, vaelg: (m: M) => ComponentType<P>, { stille = false, del }: { stille?: boolean; del?: string } = {}) {
  return function Side(props: P) {
    // Lander filen mellem gengivelsen og abonnementet, gengiver useSyncExternalStore selv siden igen.
    const modul = useSyncExternalStore(abonner, () => hentet.get(hent)) as M | undefined;
    const { path, search } = useLocation();
    const [fejl, setFejl] = useState(false);
    useEffect(() => {
      let aktiv = true;
      hentSide(hent).catch((e) => { console.error('[side]', e); if (aktiv) setFejl(true); });
      return () => { aktiv = false; };
    }, []);
    // En fejl på siden må ikke fjerne sidehovedet og menuen; næste side eller søgning begynder forfra (#860, R39-11).
    if (modul) return <PanelGraense navn={del ?? `Siden ${path}`} noegle={path + search} visning={del ? undefined : sideFejl}>{createElement(vaelg(modul), props)}</PanelGraense>;
    if (stille) return null;
    if (!fejl) return <div style={{ ...plads, color: T.inkMuted }}>Henter …</div>;
    // Chrome henter ikke samme fil igen, før siden genindlæses (målt i #820), så der tilbydes ikke »Prøv igen«.
    return (
      <div style={plads}>
        <Tilstand fejl helSide etiket="Kunne ikke hente" titel="Siden kunne ikke hentes"
          handlinger={<button type="button" onClick={() => window.location.reload()} style={tilstandPrimaer}>Genindlæs siden</button>}>
          Forbindelsen svigtede, eller Aarbogen er blevet fornyet, mens siden var åben.
        </Tilstand>
      </div>
    );
  };
}

// Kører f, når browseren er ledig (Safari: efter 2 sekunder), men ikke når læseren har slået »spar data« til.
export function naarLedig(f: () => void): () => void {
  if ((navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData) return () => {};
  if (typeof window.requestIdleCallback === 'function') {
    const id = window.requestIdleCallback(f);
    return () => window.cancelIdleCallback(id);
  }
  const t = setTimeout(f, 2000);
  return () => clearTimeout(t);
}
