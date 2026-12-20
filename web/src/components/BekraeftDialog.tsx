// Fælles bekræftelsesdialog til redaktionen (#552, opgave 1).
// - Fokus starter på »Annullér«; Escape og klik udenfor annullerer.
// - Mens `udfoer` kører, kan dialogen ikke lukkes, og handlingen kan ikke sendes igen.
// - Lukker, når `udfoer` resolver (også med undefined – kalderens egen `run` viser selv sin fejl).
//   Kaster `udfoer`, bliver dialogen åben med en fejl og kan prøves igen.
// - Skifter `noegle` (fx et andet emne), lukkes dialogen, og et sent svar rører ikke en ny dialog.
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { T } from '../theme';
import { Dialog } from './kortredaktoer/Dialog';

export type BekraeftValg = {
  titel: string;
  tekst: ReactNode;
  knap: string;
  fortrydelse: string;
  farlig?: boolean;
  udfoer: () => Promise<unknown>;
};

function fejltekst(e: unknown): string {
  if (e instanceof Error && e.message) return e.message;
  if (typeof e === 'string' && e) return e;
  return 'Det lykkedes ikke. Prøv igen.';
}

export function useBekraeft(noegle: string): { spoerg: (valg: BekraeftValg) => void; dialog: ReactNode } {
  const [aaben, setAaben] = useState<{ valg: BekraeftValg; noegle: string } | null>(null);
  const [korer, setKorer] = useState(false);
  const [fejl, setFejl] = useState<string | null>(null);
  // Ref spærrer to klik i samme tick; generationen gør et sent svar harmløst for en nyere dialog.
  const korerRef = useRef(false);
  const generation = useRef(0);
  const annullerRef = useRef<HTMLButtonElement>(null);

  function nulstil() {
    generation.current += 1;
    korerRef.current = false;
    setKorer(false);
    setFejl(null);
    setAaben(null);
  }

  useEffect(() => {
    nulstil();
    // Kun ved skift af nøgle (og ved afmontering, hvor et sent svar skal ignoreres).
    return () => { generation.current += 1; };
  }, [noegle]);

  function spoerg(valg: BekraeftValg) {
    generation.current += 1;
    korerRef.current = false;
    setKorer(false);
    setFejl(null);
    setAaben({ valg, noegle });
  }

  function luk() {
    if (korerRef.current) return;
    nulstil();
  }

  async function bekraeft() {
    if (korerRef.current || !aaben) return;
    korerRef.current = true;
    const min = generation.current;
    setKorer(true);
    setFejl(null);
    try {
      await aaben.valg.udfoer();
      if (generation.current !== min) return;
      korerRef.current = false;
      setKorer(false);
      setAaben(null);
    } catch (e) {
      if (generation.current !== min) return;
      korerRef.current = false;
      setKorer(false);
      setFejl(fejltekst(e));
    }
  }

  // En dialog åbnet under en anden nøgle vises aldrig (før effekten har nået at lukke den).
  const synlig = aaben && aaben.noegle === noegle ? aaben.valg : null;
  const dialog = synlig ? (
    <Dialog titel={synlig.titel} onLuk={luk} startFokus={annullerRef} oeverst>
      <div style={{ fontSize: 14, marginTop: 10 }}>{synlig.tekst}</div>
      <p style={{ fontSize: 13, margin: '10px 0 0', color: T.inkMuted }}>{synlig.fortrydelse}</p>
      {fejl ? <p role="alert" style={{ fontSize: 13, margin: '10px 0 0', color: T.danger }}>{fejl}</p> : null}
      <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
        <button ref={annullerRef} type="button" disabled={korer} onClick={luk}>Annullér</button>
        <button type="button" disabled={korer} onClick={() => void bekraeft()}
          style={synlig.farlig ? { background: T.danger, color: '#fff', border: `1px solid ${T.danger}`, borderRadius: 6 } : undefined}>
          {synlig.knap}
        </button>
      </div>
    </Dialog>
  ) : null;

  return { spoerg, dialog };
}
