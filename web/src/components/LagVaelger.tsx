// Lagvælger til Slægtens kort: ét chip pr. lag (segl, navn og antal begivenheder).
// Importerer kun fra '@daa/map-style/tegn' — rodindgangen trækker grundkort-biblioteket ind i startbundtet.
import type { CSSProperties } from 'react';
import { KORT_LAG, type KortLag } from '@daa/core';
import { seglSvg, svgDataUrl } from '@daa/map-style/tegn';
import { T } from '../theme';

const NAVN: Record<KortLag, string> = {
  foedsel: 'Fødsel', vielse: 'Vielse', doed: 'Død', begravelse: 'Begravelse', gods: 'Godser',
};

const chip = (active: boolean): CSSProperties => ({
  display: 'inline-flex', alignItems: 'center', gap: 6,
  fontSize: 12.5, fontWeight: 600, minHeight: 44, padding: '6px 12px', borderRadius: 999, cursor: 'pointer',
  border: '1px solid ' + (active ? T.bordeaux : T.line),
  background: active ? T.bordeauxTint : T.surfaceSunken, color: active ? T.bordeaux : T.inkMuted,
});

export function LagVaelger({ valgte, lagtal, onValgte }: {
  valgte: readonly KortLag[]; lagtal: Record<KortLag, number>; onValgte: (lag: KortLag[]) => void;
}) {
  const til = (lag: KortLag) => valgte.includes(lag);
  const skift = (lag: KortLag) => onValgte(KORT_LAG.filter((l) => (l === lag ? !til(l) : til(l))));
  return (
    <div role="group" aria-label="Lag" style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
      {KORT_LAG.map((lag) => (
        <button key={lag} type="button" aria-pressed={til(lag)} onClick={() => skift(lag)} style={chip(til(lag))}>
          <img
            alt="" aria-hidden="true" width={18} height={18}
            src={svgDataUrl(seglSvg(lag, 'fuld'))}
            style={{ opacity: til(lag) ? 1 : 0.45 }}
          />
          <span>{NAVN[lag]}</span>
          <span style={{ fontVariantNumeric: 'tabular-nums', fontWeight: 500 }}>{lagtal[lag]}</span>
        </button>
      ))}
    </div>
  );
}
