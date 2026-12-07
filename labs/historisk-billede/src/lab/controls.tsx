import { useId } from 'react';
import type { ReactNode } from 'react';
import { rgbToHex } from '../engine/color';
import {
  DOT_SHAPE_NAMES, DOT_SHAPES, engravingFields, halftoneFields, hatchFields, lithographFields, mezzotintFields,
  woodEngravingFields,
} from '../engine/line-settings';
import type { NumericField } from '../engine/line-settings';
import { buildLut, gradientLut, sampleLut } from '../engine/palette';
import { availableMethods } from '../engine/registry';
import {
  INK_TOKENS, nearestToken, paperHex, STOP_TOKENS, stopHex, themeHex, WASH_TOKENS,
} from '../engine/theme';
import type { InkToken, StopToken, ThemeColor, WashToken } from '../engine/theme';
import type {
  CssSettings, GlobalSettings, GradientPath, GradientSettings, LabSettings, MethodId, SourceImage, ThemeStop,
} from '../engine/types';
import { isGlobalDefault, isMethodDefault, resetGlobal, resetMethod } from '../engine/reset';
import { HeraldicControls } from './HeraldicControls';
import { StandardReset } from './ResetButton';

const globalSliders: NumericField<Pick<GlobalSettings, 'brightness' | 'contrast' | 'gamma' | 'inkIntensity' | 'paperTexture' | 'opacity'>>[] = [
  ['brightness', 'Lysstyrke', -1, 1], ['contrast', 'Kontrast', -1, 1], ['gamma', 'Gamma', 0.2, 3],
  ['inkIntensity', 'Blækintensitet', 0, 1.5], ['paperTexture', 'Papirtekstur', 0, 1], ['opacity', 'Opacitet', 0, 1],
];
const cssSliders: NumericField<CssSettings>[] = [
  ['grayscale', 'Gråtone', 0, 1], ['sepia', 'Sepia', 0, 1], ['brightness', 'CSS-lysstyrke', 0, 2],
  ['contrast', 'CSS-kontrast', 0, 2], ['saturate', 'Mætning', 0, 2], ['hueRotate', 'Farvetonerotation (°)', -360, 360, 1],
];
const format = new Intl.NumberFormat('da-DK', { maximumFractionDigits: 2 });

export function Slider({ label, min, max, step = 0.01, value, onChange }: {
  label: string; min: number; max: number; step?: number; value: number; onChange: (value: number) => void;
}) {
  const id = useId();
  return (
    <div className="slider">
      <label htmlFor={id}>{label}</label><output htmlFor={id}>{format.format(value)}</output>
      <input id={id} type="range" min={min} max={max} step={step} value={value}
        onChange={event => onChange(event.currentTarget.valueAsNumber)} />
    </div>
  );
}

const swatchOf = (token: string, paper: string): string => token === 'paper' ? paper : themeHex(token as ThemeColor);

// Farvevælger med temaets farver: en farveprøve og tokennavnet pr. valg (ingen fri farvevælger).
// compact = rulleliste med farveprøve ved siden af, til lister af mange stop.
export function TokenPicker<T extends string>({ label, value, options, onChange, paper, compact = false }: {
  label: string; value: T; options: readonly T[]; onChange: (token: T) => void; paper: string; compact?: boolean;
}) {
  const name = useId();
  if (compact) {
    return (
      <label className="field">{label}
        <span className="button-row">
          <span className="token-swatch" style={{ backgroundColor: swatchOf(value, paper) }} aria-hidden="true" />
          <select value={value} onChange={event => onChange(event.currentTarget.value as T)}>
            {options.map(option => <option key={option} value={option}>{option}</option>)}
          </select>
        </span>
      </label>
    );
  }
  return (
    <fieldset className="token-picker">
      <legend>{label}</legend>
      <div className="token-options">
        {options.map(option => (
          <label key={option} className="token-option">
            <input type="radio" name={name} checked={value === option} onChange={() => onChange(option)} />
            <span><span className="token-swatch" style={{ backgroundColor: swatchOf(option, paper) }} aria-hidden="true" />{option}</span>
          </label>
        ))}
      </div>
    </fieldset>
  );
}

export function MethodSelect({ method, onChange, label = 'Metode' }: {
  method: MethodId; onChange: (id: MethodId) => void; label?: string;
}) {
  return (
    <label className="field">{label}
      <select value={method} onChange={event => onChange(event.currentTarget.value as MethodId)}>
        {availableMethods.map(item => <option key={item.id} value={item.id}>{item.letter} · {item.title}</option>)}
      </select>
    </label>
  );
}

// Laveringsfarve og tonplade: kun temaets lave-/tonefarver.
function WashPicker({ label, value, settings, onChange }: {
  label: string; value: WashToken; settings: LabSettings; onChange: (token: WashToken) => void;
}) {
  return <TokenPicker label={label} value={value} options={WASH_TOKENS} onChange={onChange} paper={paperHex(settings.global)} />;
}

type SectionMethod ='woodEngraving' | 'halftone' | 'mezzotint' | 'lithograph';
type SectionValues = Record<string, number | string>;

// Fælles sektion for de enkle linjemetoder: nulstil, skydere, laveringsfarve og eventuelle ekstrafelter.
function PatternSection({ id, title, fields, settings, onChange, extra }: {
  id: SectionMethod; title: string; fields: NumericField<Record<string, number>>[];
  settings: LabSettings; onChange: (settings: LabSettings) => void;
  extra?: (values: SectionValues, update: (change: SectionValues) => void) => ReactNode;
}) {
  const values = settings.methods[id] as unknown as SectionValues;
  const update = (change: SectionValues) =>
    onChange({ ...settings, methods: { ...settings.methods, [id]: { ...settings.methods[id], ...change } } });
  return (
    <fieldset className="pattern-fields">
      <legend>{title}</legend>
      <StandardReset name={title} disabled={isMethodDefault(settings, id)}
        onClick={() => onChange(resetMethod(settings, id))} />
      {fields.map(([key, label, min, max, step]) => (
        <Slider key={key} label={label} min={min} max={max} step={step} value={values[key] as number}
          onChange={value => update({ [key]: value })} />
      ))}
      <WashPicker label="Laveringsfarve" value={values.washColor as WashToken} settings={settings}
        onChange={washColor => update({ washColor })} />
      {extra?.(values, update)}
    </fieldset>
  );
}

function newStop(stops: ThemeStop[], global: GlobalSettings): ThemeStop {
  const positions = [0, ...stops.map(stop => stop.pos).sort((a, b) => a - b), 1];
  let gap = 0;
  let pos = 0.5;
  for (let i = 1; i < positions.length; i++) {
    const width = positions[i] - positions[i - 1];
    if (width <= gap) continue;
    gap = width;
    pos = (positions[i] + positions[i - 1]) / 2;
  }
  const lut = buildLut(stops.map(stop => ({ pos: stop.pos, color: stopHex(stop.color, global) })));
  const hex = rgbToHex([sampleLut(lut, pos, 0), sampleLut(lut, pos, 1), sampleLut(lut, pos, 2)]);
  // Det nye stop får den temafarve, der ligger nærmest paletten på stedet.
  const color = nearestToken<StopToken>(hex, STOP_TOKENS, token => token === 'paper' ? undefined : themeHex(token));
  return { pos, color };
}

export function Parameters({ settings, onChange, method, onMethod, gradientPath, onPath, source }: {
  settings: LabSettings; onChange: (settings: LabSettings) => void; method: MethodId; onMethod: (id: MethodId) => void;
  gradientPath: GradientPath; onPath: (path: GradientPath) => void; source?: SourceImage;
}) {
  const { global, methods } = settings;
  const { css, gradient } = methods;
  const { stops, goldAccent } = gradient;
  const updateGlobal = (change: Partial<GlobalSettings>) => onChange({ ...settings, global: { ...global, ...change } });
  const updateGradient = (change: Partial<GradientSettings>) =>
    onChange({ ...settings, methods: { ...methods, gradient: { ...gradient, ...change } } });
  const paper = paperHex(global);
  const lut = gradientLut(settings, 'transparent');
  const swatches = Array.from({ length: 256 }, (_, i) => rgbToHex([lut[i * 3], lut[i * 3 + 1], lut[i * 3 + 2]]));

  return (
    <>
      <details className="panel-section" open>
        <summary>Fælles billedindstillinger</summary>
        <div className="section-fields">
          <StandardReset name="fælles billedindstillinger" disabled={isGlobalDefault(settings)}
            onClick={() => onChange(resetGlobal(settings))} />
          <TokenPicker<InkToken> label="Blækfarve" value={global.ink} options={INK_TOKENS} paper={paper}
            onChange={ink => updateGlobal({ ink })} />
          {globalSliders.map(([key, title, min, max]) => (
            <Slider key={key} label={title} min={min} max={max} value={global[key]}
              onChange={value => updateGlobal({ [key]: value })} />
          ))}
          <label className="field">Blanding
            <select value={global.blend} onChange={event => updateGlobal({ blend: event.currentTarget.value as GlobalSettings['blend'] })}>
              <option value="normal">Normal</option>
              <option value="multiply">Multiplicer</option>
            </select>
          </label>
        </div>
      </details>

      <details className="panel-section" open>
        <summary>Metodeindstillinger</summary>
        <div className="section-fields">
          <MethodSelect method={method} onChange={onMethod} label="Redigér metode" />
          <label className="check">
            <input type="checkbox" role="switch" checked={settings.forceCpu}
              onChange={event => onChange({ ...settings, forceCpu: event.currentTarget.checked })} />
            Tving CPU-sti (fallback)
          </label>
          {method === 'hatch' && (
            <fieldset className="pattern-fields">
              <legend>Krydsskravering</legend>
              <StandardReset name="Krydsskravering" disabled={isMethodDefault(settings, 'hatch')}
                onClick={() => onChange(resetMethod(settings, 'hatch'))} />
              {hatchFields.map(([key, title, min, max, step]) => (
                <Slider key={key} label={title} min={min} max={max} step={step} value={methods.hatch[key]}
                  onChange={value => onChange({ ...settings, methods: { ...methods, hatch: { ...methods.hatch, [key]: value } } })} />
              ))}
              <WashPicker label="Laveringsfarve" value={methods.hatch.washColor} settings={settings}
                onChange={washColor => onChange({ ...settings, methods: { ...methods, hatch: { ...methods.hatch, washColor } } })} />
              {([0, 1, 2] as const).map(index => (
                <Slider key={index} label={`Lysstyrketærskel for lag ${index + 2}`} min={0} max={1}
                  value={methods.hatch.thresholds[index]}
                  onChange={value => {
                    const thresholds = [...methods.hatch.thresholds] as [number, number, number];
                    thresholds[index] = value;
                    onChange({ ...settings, methods: { ...methods, hatch: { ...methods.hatch, thresholds } } });
                  }} />
              ))}
            </fieldset>
          )}
          {method === 'heraldic' && <HeraldicControls settings={settings} onChange={onChange} source={source} />}
          {method === 'engraving' && (
            <fieldset className="pattern-fields">
              <legend>Kobberstik</legend>
              <StandardReset name="Kobberstik" disabled={isMethodDefault(settings, 'engraving')}
                onClick={() => onChange(resetMethod(settings, 'engraving'))} />
              {engravingFields.map(([key, title, min, max, step]) => (
                <Slider key={key} label={title} min={min} max={max} step={step} value={methods.engraving[key]}
                  onChange={value => onChange({
                    ...settings, methods: { ...methods, engraving: { ...methods.engraving, [key]: value } },
                  })} />
              ))}
              <WashPicker label="Laveringsfarve" value={methods.engraving.washColor} settings={settings}
                onChange={washColor => onChange({
                  ...settings, methods: { ...methods, engraving: { ...methods.engraving, washColor } },
                })} />
              {methods.engraving.ripple > 0 && (
                <>
                  <Slider label="Bølgecentrum vandret" min={0} max={1} value={methods.engraving.rippleCenter[0]}
                    onChange={x => onChange({
                      ...settings, methods: {
                        ...methods, engraving: { ...methods.engraving, rippleCenter: [x, methods.engraving.rippleCenter[1]] },
                      },
                    })} />
                  <Slider label="Bølgecentrum lodret" min={0} max={1} value={methods.engraving.rippleCenter[1]}
                    onChange={y => onChange({
                      ...settings, methods: {
                        ...methods, engraving: { ...methods.engraving, rippleCenter: [methods.engraving.rippleCenter[0], y] },
                      },
                    })} />
                </>
              )}
            </fieldset>
          )}
          {method === 'woodEngraving' && (
            <PatternSection id="woodEngraving" title="Træstik" fields={woodEngravingFields}
              settings={settings} onChange={onChange} />
          )}
          {method === 'mezzotint' && (
            <PatternSection id="mezzotint" title="Mezzotinte" fields={mezzotintFields}
              settings={settings} onChange={onChange} />
          )}
          {method === 'lithograph' && (
            <PatternSection id="lithograph" title="Litografi" fields={lithographFields}
              settings={settings} onChange={onChange}
              extra={(values, update) => (
                <WashPicker label="Tonpladens farve" value={values.tintColor as WashToken} settings={settings}
                  onChange={tintColor => update({ tintColor })} />
              )} />
          )}
          {method === 'halftone' && (
            <PatternSection id="halftone" title="Rastertryk" fields={halftoneFields}
              settings={settings} onChange={onChange}
              extra={(values, update) => (
                <label className="field">Prikform
                  <select value={values.dotShape as string}
                    onChange={event => update({ dotShape: event.currentTarget.value })}>
                    {DOT_SHAPES.map(shape => <option key={shape} value={shape}>{DOT_SHAPE_NAMES[shape]}</option>)}
                  </select>
                </label>
              )} />
          )}
          {method === 'css' && (
            <>
              <StandardReset name="CSS-filtre" disabled={isMethodDefault(settings, 'css')}
                onClick={() => onChange(resetMethod(settings, 'css'))} />
              {cssSliders.map(([key, title, min, max, step]) => (
                <Slider key={key} label={title} min={min} max={max} step={step} value={css[key]}
                  onChange={value => onChange({ ...settings, methods: { ...methods, css: { ...css, [key]: value } } })} />
              ))}
            </>
          )}
          {method === 'gradient' && (
            <>
              <StandardReset name="Gradientkort" disabled={isMethodDefault(settings, 'gradient')}
                onClick={() => onChange(resetMethod(settings, 'gradient'))} />
              <label className="field">SVG-visning
                <select value={gradientPath} onChange={event => onPath(event.currentTarget.value as GradientPath)}>
                  <option value="css">CSS filter:url() på img</option>
                  <option value="svg">{'inline SVG <image>'}</option>
                </select>
              </label>
              <Slider label="Toneforskydning" min={-1} max={1} value={gradient.toneBias}
                onChange={toneBias => updateGradient({ toneBias })} />
              <Slider label="Kontrast (gradientkort)" min={-1} max={1} value={gradient.contrast}
                onChange={contrast => updateGradient({ contrast })} />
              <Slider label="Gamma (gradientkort)" min={0.2} max={3} value={gradient.gamma}
                onChange={gamma => updateGradient({ gamma })} />
              <Slider label="Brun tone (0 = neutral grå)" min={0} max={1} value={gradient.warmth}
                onChange={warmth => updateGradient({ warmth })} />
              <Slider label="Korn" min={0} max={1} value={gradient.grain}
                onChange={grain => updateGradient({ grain })} />
              <Slider label="Kornstørrelse (CSS-px)" min={0.5} max={4} step={0.1} value={gradient.grainSize}
                onChange={grainSize => updateGradient({ grainSize })} />
              <div className="gradient-strip" role="img" aria-label="Gradientpaletten fra skygge til højlys"
                style={{ backgroundImage: `linear-gradient(90deg, ${swatches.join(',')})` }} />
              <div className="gradient-stops">
                {stops.map((stop, index) => (
                  <fieldset key={index} className="gradient-stop">
                    <legend>Stop {index + 1}</legend>
                    <Slider label="Position" min={0} max={1} step={0.001} value={stop.pos} onChange={pos => updateGradient({
                      stops: stops.map((item, i) => i === index ? { ...item, pos } : item),
                    })} />
                    <TokenPicker<StopToken> compact label="Farve" value={stop.color} options={STOP_TOKENS} paper={paper}
                      onChange={color => updateGradient({
                        stops: stops.map((item, i) => i === index ? { ...item, color } : item),
                      })} />
                    <button type="button" disabled={stops.length === 1} aria-label={`Fjern stop ${index + 1}`}
                      onClick={() => updateGradient({ stops: stops.filter((_, i) => i !== index) })}>Fjern</button>
                  </fieldset>
                ))}
              </div>
              <button type="button" onClick={() => updateGradient({ stops: [...stops, newStop(stops, global)] })}>
                Tilføj stop
              </button>
              <label className="check"><input type="checkbox" checked={goldAccent.enabled}
                onChange={event => updateGradient({ goldAccent: { ...goldAccent, enabled: event.currentTarget.checked } })} /> Guldstop (temaets gold)</label>
              {goldAccent.enabled && (
                <>
                  <Slider label="Guldstoppets position" min={0} max={1} value={goldAccent.pos}
                    onChange={pos => updateGradient({ goldAccent: { ...goldAccent, pos } })} />
                  <Slider label="Guldstoppets bredde" min={0} max={1} value={goldAccent.width}
                    onChange={width => updateGradient({ goldAccent: { ...goldAccent, width } })} />
                </>
              )}
            </>
          )}
        </div>
      </details>
    </>
  );
}
