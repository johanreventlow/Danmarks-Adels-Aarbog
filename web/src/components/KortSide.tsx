// Skallen om kortene på web: kortet på hele fladen og et panel, der siger, hvad det viser (ark i bunden på telefon).
import { useEffect, useState, type ReactNode } from 'react';
import './kortSide.css';

export const KORT_SMAL = '(max-width: 820px), (max-height: 500px)'; // samme grænse som i kortSide.css
/** Hvad perioden (eller arket på telefon) dækker af kortets bund, i pixels. */
export const kortBund = (smal: boolean, harPeriode: boolean): number => (smal ? 74 : harPeriode ? 116 : 0);

export function KortSide({ navn, titel, tekst, smal, aabn, kort, children }: {
  navn: string; // sidens navn (h1), til skærmlæsere; menuen viser det i forvejen
  titel: ReactNode; tekst: ReactNode;
  smal: boolean;
  aabn: unknown; // et nyt, sandt objekt eller ord åbner arket på telefon
  kort: ReactNode; children: ReactNode;
}) {
  const [aaben, setAaben] = useState(false);
  useEffect(() => { setAaben(!!aabn); }, [aabn]);
  const hoved = <><h2>{titel}</h2><p>{tekst}</p></>;
  return (
    <div className="ks">
      <h1>{navn}</h1>
      <div className="ks-kort">{kort}</div>
      <section className={aaben ? 'ks-panel aaben' : 'ks-panel'} aria-label="Det, kortet viser" data-scroll>
        {smal ? <div className="ks-hoved" role="button" tabIndex={0} aria-expanded={aaben} onClick={() => setAaben(!aaben)}
          onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); setAaben(!aaben); } }}>{hoved}</div> : hoved}
        {children}
      </section>
    </div>
  );
}
