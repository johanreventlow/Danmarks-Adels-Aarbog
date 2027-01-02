// Kortets valg som piller, der svæver over det: hvem eller hvilken linje, hvilke slags steder og (på telefon) perioden.
// Én åben ad gangen. Fuldt kontrolleret: hvad der er åbent og valgt ejes af forælderen.
import { useEffect, useId, useRef, type KeyboardEvent, type ReactNode } from 'react';
import { KORT_LAG, type KortLag, type Periode } from '@daa/core';
import { LAGNAVN, LagVaelger } from './LagVaelger';

export type FilterNavn = 'viser' | 'linje' | 'periode' | 'lag';

const NAVN: Record<FilterNavn, string> = { viser: 'Viser', linje: 'Linje', periode: 'Periode', lag: 'Lag' };

export function KortFiltre({
  aaben, onAaben, linjer, linje, onLinje, periodepille, periode, udenAar, visUdenAar, onVisUdenAar, lag, lagtal, onLag, kunGodser, viser, onTilbage, onNulstil, besked,
}: {
  /** Det fælles kort: hvem kortet viser. Linjen kan da først vælges, når der er linjer at vælge imellem. */
  viser?: { tekst: string; aktiv: boolean; panel: ReactNode };
  aaben: FilterNavn | null; onAaben: (navn: FilterNavn | null) => void;
  linjer: { linje: string; navn: string | null }[]; linje: string | null; onLinje: (linje: string | null) => void;
  /** Telefon: tidslinjen ligger bag en pille; ellers står den fast nederst på kortet. */
  periodepille: boolean; periode: Periode | null;
  udenAar: number; visUdenAar: boolean; onVisUdenAar: (vis: boolean) => void;
  lag: readonly KortLag[]; lagtal: Record<KortLag, number>; onLag: (lag: KortLag[]) => void;
  kunGodser?: boolean; // alle lag er valgt, men kortet viser kun godserne på afstand
  onTilbage?: () => void; onNulstil?: () => void; // udeladt = intet at gå tilbage til eller nulstille
  besked?: ReactNode;
}) {
  const id = useId();
  const rod = useRef<HTMLDivElement>(null);
  const knapper = useRef<Partial<Record<FilterNavn, HTMLButtonElement | null>>>({});
  const fokusTilbage = useRef<FilterNavn | null>(null);

  // Tryk uden for valgene lukker det åbne (kortklik håndteres af GeoMap). Tidslinjen ligger et andet sted på kortet.
  useEffect(() => {
    if (!aaben) return;
    const udenfor = (e: PointerEvent) => {
      if (!rod.current?.contains(e.target as Node) && !(e.target as Element).closest?.('.ks-tid')) onAaben(null);
    };
    document.addEventListener('pointerdown', udenfor);
    return () => document.removeEventListener('pointerdown', udenfor);
  }, [aaben, onAaben]);

  // Efter Escape lukker forælderen vælgeren; så får knappen fokus igen.
  useEffect(() => {
    if (aaben === null && fokusTilbage.current) {
      knapper.current[fokusTilbage.current]?.focus();
      fokusTilbage.current = null;
    }
  }, [aaben]);

  // Periodepillen forsvinder uden årstal; så må tidslinjen ikke blive stående åben uden knap.
  useEffect(() => {
    if (aaben === 'periode' && !periodepille) onAaben(null);
  }, [aaben, periodepille, onAaben]);

  const pille = (navn: FilterNavn, foran: string, tekst: string, sat: boolean, klasse = '') => (
    <button type="button" ref={(el) => { knapper.current[navn] = el; }} aria-expanded={aaben === navn} aria-controls={aaben === navn && navn !== 'periode' ? `${id}-${navn}` : undefined}
      className={`ks-pille vaelger ${klasse}${sat ? ' sat' : ''}`} onClick={() => onAaben(aaben === navn ? null : navn)}>
      {foran && <><small>{foran}</small>{' '}</>}{tekst}
    </button>
  );
  const taster = (e: KeyboardEvent) => {
    if (e.key !== 'Escape' || !aaben) return;
    e.stopPropagation();
    fokusTilbage.current = aaben;
    onAaben(null);
  };
  const vaelgLinje = (l: string | null) => { onLinje(l); fokusTilbage.current = 'linje'; onAaben(null); };
  const lagtekst = kunGodser ? LAGNAVN.gods : lag.length === KORT_LAG.length ? 'Alt' : lag.length === 1 ? LAGNAVN[lag[0]] : `${lag.length} af ${KORT_LAG.length} slags`;

  return (
    <div ref={rod} className="ks-valg" onKeyDown={taster} data-testid="kort-filtre-rod">
      <div className="ks-piller">
        {onTilbage && <button type="button" className="ks-pille tilbage" onClick={onTilbage}>‹ Tilbage</button>}
        {viser && pille('viser', 'Viser', viser.tekst, viser.aktiv, 'hvem')}
        {(!viser || linjer.length > 0) && pille('linje', viser ? 'Linje' : 'Viser', linje === null ? 'Hele slægten' : linjer.find((l) => l.linje === linje)?.navn ?? `Linje ${linje}`, linje !== null, viser ? '' : 'hvem')}
        {pille('lag', 'Med', lagtekst, lag.length !== KORT_LAG.length)}
        {periodepille && pille('periode', '', periode ? `${periode.fra}–${periode.til}` : 'Alle år', periode !== null)}
        {onNulstil && <button type="button" className="ks-pille nulstil" onClick={onNulstil}>Nulstil</button>}
      </div>
      {aaben && aaben !== 'periode' ? (
        <div id={`${id}-${aaben}`} className="ks-boks" role="dialog" aria-label={NAVN[aaben]}>
          {aaben === 'viser' ? viser?.panel : aaben === 'linje' ? [{ linje: null, navn: 'Hele slægten' }, ...linjer].map((l) => (
            <button key={l.linje ?? ''} type="button" className={l.linje === linje ? 'ks-raekke er' : 'ks-raekke'} aria-pressed={l.linje === linje} onClick={() => vaelgLinje(l.linje)}>
              {l.navn ?? `Linje ${l.linje}`}
            </button>
          )) : <LagVaelger valgte={lag} lagtal={lagtal} onValgte={onLag} udenAar={udenAar} visUdenAar={visUdenAar} onVisUdenAar={onVisUdenAar} />}
        </div>
      ) : besked ? <div className="ks-besked">{besked}</div> : null}
    </div>
  );
}
