// »Med« på kortet: hvilke slags steder der er med (segl, navn og antal), og om dem uden årstal er.
// Importerer kun fra '@daa/map-style/tegn' — rodindgangen trækker grundkort-biblioteket ind i startbundtet.
import { KORT_LAG, type KortLag } from '@daa/core';
import { seglSvg, svgDataUrl } from '@daa/map-style/tegn';

export const LAGNAVN: Record<KortLag, string> = {
  foedsel: 'Fødsel', vielse: 'Vielse', doed: 'Død', begravelse: 'Begravelse', gods: 'Godser',
};

export function LagVaelger({ valgte, lagtal, onValgte, udenAar, visUdenAar, onVisUdenAar }: {
  valgte: readonly KortLag[]; lagtal: Record<KortLag, number>; onValgte: (lag: KortLag[]) => void;
  udenAar: number; visUdenAar: boolean; onVisUdenAar: (vis: boolean) => void;
}) {
  const til = (lag: KortLag) => valgte.includes(lag);
  return (
    <div role="group" aria-label="Lag">
      {KORT_LAG.map((lag) => (
        <label key={lag} className="ks-raekke">
          <input type="checkbox" checked={til(lag)} onChange={() => onValgte(KORT_LAG.filter((l) => (l === lag ? !til(l) : til(l))))} />
          <img alt="" aria-hidden="true" width={20} height={20} src={svgDataUrl(seglSvg(lag, 'fuld'))} />
          <span>{LAGNAVN[lag]}</span>{' '}
          <small>{lagtal[lag]}</small>
        </label>
      ))}
      {udenAar > 0 && (
        <label className="ks-raekke" style={{ borderTop: '1px solid rgba(34,31,26,.1)', borderRadius: 0 }}>
          <input type="checkbox" checked={visUdenAar} onChange={(e) => onVisUdenAar(e.target.checked)} />
          <span>Også dem uden årstal</span>{' '}
          <small>{udenAar}</small>
        </label>
      )}
    </div>
  );
}
