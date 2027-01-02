// Perioden nederst på kortet: et århundrede, to årstal eller et træk i tidslinjen.
import type { AarSpaend, Periode } from '@daa/core';
import { useState } from 'react';
import { Tidslinje } from './Tidslinje';

// Mindst én fra/til er sat — ellers er der intet at vælge periode ud fra.
export function harAarstal(spaend: AarSpaend[]): boolean {
  return spaend.some(({ fra, til }) => fra != null || til != null);
}

export function PeriodeVaelger({ spaend, periode, onPeriode }: {
  spaend: AarSpaend[]; periode: Periode | null; onPeriode: (periode: Periode | null) => void;
}) {
  const graenser = spaend.flatMap(({ fra, til }) => [fra, til].filter((aar): aar is number => aar != null));
  if (!graenser.length) return null;
  const foerst = Math.floor(Math.min(...graenser) / 10) * 10;
  const sidst = Math.max(...graenser);
  const aarhundreder = [...new Set(spaend.flatMap(({ fra, til }) => {
    const a = Math.floor((fra ?? til ?? 0) / 100), b = Math.floor((til ?? fra ?? 0) / 100);
    return fra == null && til == null ? [] : Array.from({ length: b - a + 1 }, (_, i) => (a + i) * 100);
  }))].sort((a, b) => a - b);
  const fra = periode?.fra ?? foerst;
  const til = periode?.til ?? sidst;
  const helt = periode && periode.til === periode.fra + 99 && aarhundreder.includes(periode.fra);
  // Et omvendt valg retter den anden ende med, så perioden aldrig er tom.
  const saetAar = (ende: 'fra' | 'til', aar: number) => onPeriode(ende === 'fra' ? { fra: aar, til: Math.max(aar, til) } : { fra: Math.min(fra, aar), til: aar });
  const akse = [0, 1, 2, 3].map((i) => Math.round((foerst + ((sidst - foerst) * i) / 3) / (i % 3 ? 10 : 1)) * (i % 3 ? 10 : 1));
  return (
    <div className="ks-tid" role="group" aria-label="Periode">
      <div>
        <select aria-label="Århundrede" value={!periode ? '' : helt ? periode.fra : 'egen'}
          onChange={(e) => onPeriode(e.target.value ? { fra: Number(e.target.value), til: Number(e.target.value) + 99 } : null)}>
          <option value="">Alle år</option>
          {aarhundreder.map((a) => <option key={a} value={a}>{a}-tallet</option>)}
          {periode && !helt && <option value="egen">Egen periode</option>}
        </select>
        <div className="aar">
          <Aar etiket="Fra år" aar={fra} onAar={(a) => saetAar('fra', a)} /> – <Aar etiket="Til år" aar={til} onAar={(a) => saetAar('til', a)} />
        </div>
      </div>
      <div style={{ minWidth: 0 }}>
        <Tidslinje spaend={spaend} fra={fra} til={til} onPeriode={onPeriode} />
        {sidst - foerst > 30 && <div className="ks-akse" aria-hidden="true">{akse.map((a) => <span key={a}>{a}</span>)}</div>}
      </div>
    </div>
  );
}

// Årstallet gælder først, når feltet forlades eller Enter trykkes, ellers springer kortet for hvert ciffer.
function Aar({ etiket, aar, onAar }: { etiket: string; aar: number; onAar: (aar: number) => void }) {
  const [tekst, setTekst] = useState<string | null>(null);
  const gem = () => {
    if (tekst !== null && /^\d{3,4}$/.test(tekst.trim()) && Number(tekst) !== aar) onAar(Number(tekst));
    setTekst(null);
  };
  return <input aria-label={etiket} inputMode="numeric" value={tekst ?? aar} onChange={(e) => setTekst(e.target.value)} onBlur={gem} onKeyDown={(e) => { if (e.key === 'Enter') gem(); }} />;
}
