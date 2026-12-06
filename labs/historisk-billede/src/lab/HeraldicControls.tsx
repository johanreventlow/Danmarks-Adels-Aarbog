import {
  heraldicLatticeFields, heraldicLineFields, heraldicPatternFields, TINCTURES, TINCTURE_NAMES,
} from '../engine/line-settings';
import type { HeraldicSettings, LabSettings, PatternChoice, SourceImage, Tincture } from '../engine/types';
import { isHeraldicDefaultExceptOverrides, resetHeraldicKeepingOverrides } from '../engine/reset';
import { ClusterTable } from './ClusterTable';
import { Slider } from './controls';
import { ResetButton } from './ResetButton';

const patternChoices: [PatternChoice, string][] = [
  ['standard', 'Standard'], ['ingen', 'Ingen (papir)'], ['dækkende', 'Dækkende'], ['diamantgitter', 'Diamantgitter'],
];

export function HeraldicControls({ settings, onChange, source }: {
  settings: LabSettings; onChange: (settings: LabSettings) => void; source?: SourceImage;
}) {
  const s = settings.methods.heraldic;
  const update = (change: Partial<HeraldicSettings>) =>
    onChange({ ...settings, methods: { ...settings.methods, heraldic: { ...s, ...change } } });
  const numeric = (fields: typeof heraldicPatternFields) => fields.map(([key, title, min, max, step]) => (
    <Slider key={key} label={title} min={min} max={max} step={step} value={s[key]}
      onChange={value => update({ [key]: value })} />
  ));
  const setApply = (tincture: Tincture, on: boolean) =>
    update({ latticeApplyTo: TINCTURES.filter(item => item === tincture ? on : s.latticeApplyTo.includes(item)) });
  const setPattern = (tincture: Tincture, choice: PatternChoice) => {
    const patternOverrides = { ...s.patternOverrides };
    if (choice === 'standard') delete patternOverrides[tincture];
    else patternOverrides[tincture] = choice;
    update({ patternOverrides });
  };

  return (
    <fieldset className="pattern-fields">
      <legend>F — Heraldisk skravering</legend>
      <ResetButton label="Nulstil til standard" ariaLabel="Nulstil Heraldisk skravering til standard (beholder tinktur- og mønstervalg)"
        disabled={isHeraldicDefaultExceptOverrides(settings)}
        onClick={() => onChange(resetHeraldicKeepingOverrides(settings))} />
      <label className="field">Mønstersæt
        <select value={s.patternSet} onChange={event => update({ patternSet: event.currentTarget.value as HeraldicSettings['patternSet'] })}>
          <option value="petra-sancta">Petra Sancta</option>
          <option value="diamantgitter">Diamantgitter</option>
        </select>
      </label>
      {numeric(heraldicPatternFields)}
      <label className="field">Sort som
        <select value={s.blackMode} onChange={event => update({ blackMode: event.currentTarget.value as HeraldicSettings['blackMode'] })}>
          <option value="kryds">Krydsskravering</option>
          <option value="dækkende">Dækkende</option>
        </select>
      </label>
      {numeric(heraldicLineFields)}

      <details className="subsection">
        <summary>Diamantgitter</summary>
        <div className="section-fields">
          {numeric(heraldicLatticeFields)}
          <label className="field">Indeni rhomberne
            <select value={s.latticeFill} onChange={event => update({ latticeFill: event.currentTarget.value as HeraldicSettings['latticeFill'] })}>
              <option value="paper">Papir</option>
              <option value="tone">Tinkturens gråtone</option>
              <option value="tincture">Tinkturens egen farve</option>
            </select>
          </label>
          <fieldset className="pattern-fields">
            <legend>Gitter gælder for (når sættet er diamantgitter)</legend>
            {TINCTURES.filter(tincture => tincture !== 'sølv').map(tincture => (
              <label key={tincture} className="check">
                <input type="checkbox" checked={s.latticeApplyTo.includes(tincture)}
                  onChange={event => setApply(tincture, event.currentTarget.checked)} />
                {TINCTURE_NAMES[tincture]}
              </label>
            ))}
          </fieldset>
        </div>
      </details>

      <details className="subsection">
        <summary>Mønster pr. tinktur</summary>
        <div className="section-fields">
          {TINCTURES.map(tincture => (
            <label key={tincture} className="field">{TINCTURE_NAMES[tincture]}
              <select value={s.patternOverrides[tincture] ?? 'standard'}
                onChange={event => setPattern(tincture, event.currentTarget.value as PatternChoice)}>
                {patternChoices.map(([value, title]) => <option key={value} value={value}>{title}</option>)}
              </select>
            </label>
          ))}
        </div>
      </details>

      <ClusterTable source={source} settings={settings} onChange={onChange} />
    </fieldset>
  );
}
