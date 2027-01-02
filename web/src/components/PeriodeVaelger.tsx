import type { AarSpaend, Periode } from '@daa/core';
import type { CSSProperties } from 'react';
import { T } from '../theme';
import { Tidslinje } from './Tidslinje';

const kontrol = (aktiv = false): CSSProperties => ({
  minHeight: 44, padding: '0 10px', font: 'inherit', borderRadius: 8,
  border: `1px solid ${aktiv ? T.bordeaux : T.lineStrong}`,
  color: aktiv ? T.bordeaux : T.ink, background: aktiv ? T.bordeauxTint : T.surfaceRaised,
});

function aartrin(fra: number, til: number, trin: number): number[] {
  const aar: number[] = [];
  for (let n = Math.floor(fra / trin) * trin; n <= til; n += trin) aar.push(n);
  return aar;
}

function valgmuligheder(aar: number[], valgt: number): number[] {
  // En århundredegenvej kan vælge en grænse uden for årtierne i data.
  return aar.includes(valgt) ? aar : [...aar, valgt].sort((a, b) => a - b);
}

// Mindst én fra/til er sat — ellers er der intet at vælge periode ud fra.
export function harAarstal(spaend: AarSpaend[]): boolean {
  return spaend.some(({ fra, til }) => fra != null || til != null);
}

export function PeriodeVaelger({ spaend, periode, onPeriode, udenAar, visUdenAar, onVisUdenAar }: {
  spaend: AarSpaend[];
  periode: Periode | null;
  onPeriode: (periode: Periode | null) => void;
  udenAar: number;
  visUdenAar: boolean;
  onVisUdenAar: (vis: boolean) => void;
}) {
  if (!harAarstal(spaend)) return null;
  const graenser = spaend.flatMap(({ fra, til }) => [fra, til].filter((aar): aar is number => aar != null));
  // Sidste »Til« er dataenes seneste år, så et punkt fra fx 2011-2019 ikke falder ud, når kun »Fra« ændres.
  const senest = Math.max(...graenser);
  const aartier = [...new Set([...aartrin(Math.min(...graenser), senest, 10), senest])];
  const aarhundreder = [...new Set(spaend.flatMap(({ fra, til }) => {
    const start = fra ?? til;
    const slut = til ?? fra;
    return start == null || slut == null ? [] : aartrin(start, slut, 100);
  }))].sort((a, b) => a - b);
  const fra = periode?.fra ?? aartier[0];
  const til = periode?.til ?? aartier[aartier.length - 1];

  return (
    <fieldset style={{
      minWidth: 0, border: 0, margin: 0, padding: 0, color: T.inkMuted,
      fontFamily: T.sans, fontSize: 13,
    }}>
      <legend style={{ padding: 0, fontWeight: 600 }}>Periode</legend>
      <Tidslinje spaend={spaend} fra={fra} til={til} onPeriode={onPeriode} />
      <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 6 }}>
        <label>
          Fra{' '}
          <select value={fra} style={kontrol()} onChange={(e) => {
            const start = Number(e.target.value);
            onPeriode({ fra: start, til: Math.max(start, til) });
          }}>
            {valgmuligheder(aartier, fra).map((aar) => <option key={aar}>{aar}</option>)}
          </select>
        </label>
        <label>
          Til{' '}
          <select value={til} style={kontrol()} onChange={(e) => onPeriode({ fra, til: Number(e.target.value) })}>
            {valgmuligheder(aartier, til).filter((aar) => aar >= fra).map((aar) => <option key={aar}>{aar}</option>)}
          </select>
        </label>
        {aarhundreder.map((start) => (
          <button key={start} type="button" aria-pressed={periode?.fra === start && periode.til === start + 99}
            style={kontrol(periode?.fra === start && periode.til === start + 99)}
            onClick={() => onPeriode({ fra: start, til: start + 99 })}>
            {start}-tallet
          </button>
        ))}
        <button type="button" aria-pressed={periode === null} style={kontrol(periode === null)} onClick={() => onPeriode(null)}>
          Hele perioden
        </button>
        <label style={{ minHeight: 44, display: 'inline-flex', alignItems: 'center', gap: 6, cursor: 'pointer' }}>
          <input type="checkbox" checked={visUdenAar} onChange={(e) => onVisUdenAar(e.target.checked)}
            style={{ accentColor: T.bordeaux }} />
          Vis også dem uden årstal ({udenAar})
        </label>
      </div>
    </fieldset>
  );
}
