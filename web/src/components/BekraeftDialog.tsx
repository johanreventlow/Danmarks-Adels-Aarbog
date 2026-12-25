// Fælles bekræftelsesdialog til redaktionen (#552, opgave 1).
// - Fokus starter på »Annullér«; Escape og klik udenfor annullerer.
// - Mens `udfoer` kører, kan dialogen ikke lukkes, og handlingen kan ikke sendes igen.
// - Lukker, når `udfoer` resolver (også med undefined – kalderens egen `run` viser selv sin fejl).
//   Kaster `udfoer`, bliver dialogen åben med en fejl og kan prøves igen.
// - Skifter `noegle` (fx et andet emne), lukkes dialogen, og et sent svar rører ikke en ny dialog.
import { useEffect, useId, useRef, useState, type ReactNode } from 'react';
import { T } from '../theme';
import { skriveFejlTitel } from '../data/handling';
import { oversaetFejl } from '../data/redaktionWrite';
import { Dialog } from './kortredaktoer/Dialog';
import { PanelGraense } from './PanelGraense';

export type BekraeftValg = {
  titel: string;
  tekst: ReactNode;
  knap: string;
  fortrydelse: string;
  farlig?: boolean;
  udfoer: () => Promise<unknown>;
  /** Kaldes præcis én gang, hvis dialogen forsvinder uden bekræftelse: »Annullér«, Escape, nøgleskift, et nyt spørgsmål eller afmontering. */
  annuller?: () => void;
};

// En linje i en bekræftelse: »Etiket: værdi«. Værdien er den, der blev vist, da der blev spurgt.
export const bekraeftLinje = (etiket: string, vaerdi: ReactNode) => <div style={{ marginTop: 3 }}>{etiket}: <b>{vaerdi}</b></div>;

// Ugemt tekst, som handlingen også sletter (linjer fra ugemteLinjer). Den nævnes i bekræftelsen, så der kun spørges én gang.
export const bekraeftUgemt = (linjer: string[]) => (linjer.length ? <div style={{ marginTop: 8 }}>
  Dette er ikke gemt og går også tabt:
  <ul style={{ margin: '4px 0 0', paddingLeft: 20 }}>{linjer.map((linje, i) => <li key={i}>{linje}</li>)}</ul>
</div> : null);

// Kun redaktionen skriver direkte, så kun dens handlinger lover noget om sletning og historik. Et medlem sender forslag:
// hos dem udføres handlingen straks, uden dialog. Kaster handlingen alligevel (kalderens egen `run` melder normalt selv),
// vises fejlen i stedet for at ende som en uhåndteret rejection. Deles af Arbejdsbord og Sammenlign udgaver.
export function spoergKunForRedaktionen(
  role: string | undefined,
  spoergRedaktion: (valg: BekraeftValg) => void,
  visFejl: (titel: string, tekst: string) => void,
): (valg: BekraeftValg) => void {
  return (valg) => {
    if (role !== 'redaktion') {
      valg.udfoer().catch((e: unknown) => visFejl(skriveFejlTitel(e, `${valg.knap} fejlede`), oversaetFejl(String((e as Error)?.message ?? e))));
      return;
    }
    spoergRedaktion(valg);
  };
}

// Fejl fra Supabase er ofte almindelige objekter ({ message, code }), ikke Error-instanser.
function fejltekst(e: unknown): string {
  let raa = '';
  if (typeof e === 'string') raa = e;
  else if (e && typeof e === 'object' && typeof (e as { message?: unknown }).message === 'string') raa = (e as { message: string }).message;
  return raa ? oversaetFejl(raa) : 'Det lykkedes ikke. Prøv igen.';
}

export function useBekraeft(noegle: string): { spoerg: (valg: BekraeftValg) => void; dialog: ReactNode } {
  const [aaben, setAaben] = useState<{ valg: BekraeftValg; noegle: string } | null>(null);
  const [korer, setKorer] = useState(false);
  const [fejl, setFejl] = useState<string | null>(null);
  // Ref spærrer to klik i samme tick; generationen gør et sent svar harmløst for en nyere dialog.
  const korerRef = useRef(false);
  const generation = useRef(0);
  const annullerRef = useRef<HTMLButtonElement>(null);
  const indholdRef = useRef<HTMLDivElement>(null);
  const tekstId = useId();
  const fortrydId = useId();
  // Spørgsmålet, der endnu ikke er svaret på.
  const ventende = useRef<BekraeftValg | null>(null);
  function opgiv() {
    const valg = ventende.current;
    ventende.current = null;
    valg?.annuller?.();
  }

  function nulstil() {
    opgiv();
    generation.current += 1;
    korerRef.current = false;
    setKorer(false);
    setFejl(null);
    setAaben(null);
  }

  useEffect(() => {
    nulstil();
    // Kun ved skift af nøgle (og ved afmontering, hvor et sent svar skal ignoreres).
    return () => { generation.current += 1; opgiv(); };
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [noegle]);

  // Efter en fejl er »Annullér« igen aktiv; fokus går dertil, så tastaturbrugeren ikke står tabt.
  useEffect(() => {
    if (fejl) annullerRef.current?.focus();
  }, [fejl]);

  function spoerg(valg: BekraeftValg) {
    if (korerRef.current) return;
    generation.current += 1;
    korerRef.current = false;
    setKorer(false);
    setFejl(null);
    opgiv();
    ventende.current = valg;
    setAaben({ valg, noegle });
  }

  function luk() {
    if (korerRef.current) return;
    nulstil();
  }

  async function bekraeft() {
    if (korerRef.current || !aaben) return;
    korerRef.current = true;
    ventende.current = null;
    // Begge knapper bliver spærret; fokus flyttes til beholderen, så browseren ikke mister det.
    indholdRef.current?.focus();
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
    <PanelGraense navn={synlig.titel} noegle={synlig} skriver={korer} onLuk={nulstil}>
      <Dialog titel={synlig.titel} onLuk={luk} startFokus={annullerRef} oeverst
        beskrevetAf={`${tekstId} ${fortrydId}`}>
        <div ref={indholdRef} tabIndex={-1} style={{ outline: 'none' }}>
        <div id={tekstId} style={{ fontSize: 14, marginTop: 10 }}>{synlig.tekst}</div>
        <p id={fortrydId} style={{ fontSize: 13, margin: '10px 0 0', color: T.inkMuted }}>{synlig.fortrydelse}</p>
        {fejl ? <p role="alert" style={{ fontSize: 13, margin: '10px 0 0', color: T.danger }}>{fejl}</p> : null}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
          <button ref={annullerRef} type="button" disabled={korer} onClick={luk}
            style={{ opacity: korer ? 0.5 : 1, cursor: korer ? 'default' : 'pointer' }}>Annullér</button>
          <button type="button" disabled={korer} onClick={() => void bekraeft()}
            style={{
              ...(synlig.farlig ? { background: T.danger, color: '#fff', border: `1px solid ${T.danger}`, borderRadius: 6 } : {}),
              opacity: korer ? 0.5 : 1, cursor: korer ? 'default' : 'pointer',
            }}>
            {synlig.knap}
          </button>
        </div>
        </div>
      </Dialog>
    </PanelGraense>
  ) : null;

  return { spoerg, dialog };
}
