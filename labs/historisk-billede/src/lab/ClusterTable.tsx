import { useEffect, useMemo, useState } from 'react';
import { TINCTURES, TINCTURE_NAMES } from '../engine/line-settings';
import { getAnalysis } from '../engine/methods/heraldic/analyze';
import type { Analysis } from '../engine/methods/heraldic/analyze';
import { resolveClusters } from '../engine/methods/heraldic/classify';
import { clearHeraldicOverrides, hasHeraldicOverrides } from '../engine/reset';
import type { LabSettings, SourceImage, TinctureChoice } from '../engine/types';
import { ResetButton } from './ResetButton';

const nameOf = (category: TinctureChoice): string => category === 'natur' ? 'Natur/ukendt' : TINCTURE_NAMES[category];
const percent = (value: number, digits = 0): string => `${(value * 100).toLocaleString('da-DK', { maximumFractionDigits: digits })} %`;

export function ClusterTable({ source, settings, onChange }: {
  source?: SourceImage; settings: LabSettings; onChange: (settings: LabSettings) => void;
}) {
  const [state, setState] = useState<{ key: string; analysis?: Analysis; error?: string }>();
  const heraldic = settings.methods.heraldic;
  const key = source && !source.pixelError ? source.key : '';
  useEffect(() => {
    if (!source || !key) return;
    let active = true;
    getAnalysis(source).then(
      analysis => { if (active) setState({ key, analysis }); },
      error => { if (active) setState({ key, error: (error as Error).message }); },
    );
    return () => { active = false; };
  }, [source, key]);
  const current = state?.key === key ? state : undefined;
  const clusters = useMemo(
    () => current?.analysis ? resolveClusters(current.analysis, heraldic) : [],
    [current?.analysis, heraldic],
  );

  function update(change: Partial<typeof heraldic>) {
    onChange({ ...settings, methods: { ...settings.methods, heraldic: { ...heraldic, ...change } } });
  }

  function override(hex: string, value: string) {
    const overrides = { ...heraldic.overrides };
    if (value) overrides[hex] = value as TinctureChoice;
    else delete overrides[hex];
    update({ overrides });
  }

  return (
    <div className="cluster-section">
      <label className="check">
        <input type="checkbox" role="switch" checked={heraldic.showUncertain}
          onChange={event => update({ showUncertain: event.currentTarget.checked })} />
        Markér usikre områder
      </label>
      <ResetButton label="Fjern overstyringer"
        ariaLabel="Fjern alle tinktur- og mønsteroverstyringer for Heraldisk skravering"
        disabled={!hasHeraldicOverrides(settings)} onClick={() => onChange(clearHeraldicOverrides(settings))} />
      {key === '' && <p className="status">Billedets pixels kan ikke læses, så farverne kan ikke analyseres.</p>}
      {key !== '' && !current && <p className="status" role="status">Analyserer farver…</p>}
      {current?.error && <p className="error" role="alert">{current.error}</p>}
      {current?.analysis && !clusters.length && <p className="status">Billedet har ingen dækkende pixels.</p>}
      {clusters.length > 0 && (
        <div className="table-scroll">
          <table className="cluster-table">
            <caption>Farveklynger i billedet ({clusters.length})</caption>
            <thead>
              <tr><th scope="col">Farve</th><th scope="col">Andel</th><th scope="col">Automatisk</th><th scope="col">Tinktur</th></tr>
            </thead>
            <tbody>
              {clusters.map(cluster => {
                const overridden = heraldic.overrides[cluster.hex];
                const confidence = cluster.auto.best.confidence;
                const label = `Automatisk (${nameOf(cluster.auto.best.category)}, ${percent(confidence)})${cluster.uncertain ? " ⚠" : ""}`;
                return (
                  <tr key={cluster.hex} data-uncertain={cluster.uncertain || undefined}>
                    <td>
                      <span className="swatch" style={{ background: cluster.hex }} aria-hidden="true" />
                      <code>{cluster.hex}</code>
                    </td>
                    <td>{percent(cluster.share, 1)}</td>
                    <td>
                      <span className="confidence" role="img" aria-label={`Sikkerhed ${percent(confidence)}`}>
                        <span style={{ width: `${Math.round(confidence * 100)}%` }} />
                      </span>
                      {cluster.uncertain && <span className="warning" title="Usikker klassifikation" role="img" aria-label="Usikker"> ⚠</span>}
                    </td>
                    <td>
                      <select aria-label={`Tinktur for ${cluster.hex}`} value={overridden ?? ''}
                        onChange={event => override(cluster.hex, event.currentTarget.value)}>
                        <option value="">{label}</option>
                        {TINCTURES.map(tincture => <option key={tincture} value={tincture}>{TINCTURE_NAMES[tincture]}</option>)}
                        <option value="natur">Natur/ukendt</option>
                      </select>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}
