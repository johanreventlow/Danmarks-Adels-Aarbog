import { useId, useState } from 'react';
import type { ReactNode } from 'react';
import { isHex, rgbToHex } from '../engine/color';
import {
  DOT_SHAPE_NAMES, DOT_SHAPES, engravingFields, halftoneFields, hatchFields, lithographFields, mezzotintFields,
  woodEngravingFields,
} from '../engine/line-settings';
import type { NumericField } from '../engine/line-settings';
import { buildLut, gradientLut, sampleLut } from '../engine/palette';
import { availableMethods } from '../engine/registry';
import type {
  CssSettings, GlobalSettings, GradientPath, GradientSettings, LabSettings, MethodId, SourceImage, Stop,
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

export function ColorControl({ label, value, onChange }: { label: string; value: string; onChange: (color: string) => void }) {
  const id = useId();
  const [draft, setDraft] = useState<{ value: string; text: string }>();
  const text = draft?.value === value ? draft.text : value;
  return (
    <div className="color-control">
      <label htmlFor={id}>{label}</label>
      <input type="color" aria-label={`Vælg ${label.toLowerCase()}`} value={value}
        onChange={event => { setDraft(undefined); onChange(event.currentTarget.value); }} />
      <input id={id} type="text" spellCheck={false} value={text} maxLength={7}
        onBlur={() => setDraft(undefined)}
        onChange={event => {
          const input = event.currentTarget.value;
          if (isHex(input)) {
            const hex = input.toLowerCase();
            setDraft({ value: hex, text: input });
            onChange(hex);
          } else setDraft({ value, text: input });
        }} />
    </div>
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

type SectionMethod = 'woodEngraving' | 'halftone' | 'mezzotint' | 'lithograph';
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
      <ColorControl label="Laveringsfarve" value={values.washColor as string}
        onChange={washColor => update({ washColor })} />
      {extra?.(values, update)}
    </fieldset>
  );
}

function newStop(stops: Stop[]): Stop {
  const positions = [0, ...stops.map(stop => stop.pos).sort((a, b) => a - b), 1];
  let gap = 0;
  let pos = 0.5;
  for (let i = 1; i < positions.length; i++) {
    const width = positions[i] - positions[i - 1];
    if (width <= gap) continue;
    gap = width;
    pos = (positions[i] + positions[i - 1]) / 2;
  }
  const lut = buildLut(stops);
  const color = rgbToHex([sampleLut(lut, pos, 0), sampleLut(lut, pos, 1), sampleLut(lut, pos, 2)]);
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
  const lut = gradientLut(settings, 'transparent');
  const swatches = Array.from({ length: 256 }, (_, i) => rgbToHex([lut[i * 3], lut[i * 3 + 1], lut[i * 3 + 2]]));

  return (
    <>
      <details className="panel-section" open>
        <summary>Fælles billedindstillinger</summary>
        <div className="section-fields">
          <StandardReset name="fælles billedindstillinger" disabled={isGlobalDefault(settings)}
            onClick={() => onChange(resetGlobal(settings))} />
          <ColorControl label="Blækfarve" value={global.ink} onChange={ink => updateGlobal({ ink })} />
          <ColorControl label="Papirfarve" value={global.paper} onChange={paper => updateGlobal({ paper })} />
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
              <ColorControl label="Laveringsfarve" value={methods.hatch.washColor}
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
              <ColorControl label="Laveringsfarve" value={methods.engraving.washColor}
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
                <ColorControl label="Tonpladens farve" value={values.tintColor as string}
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
              <div className="gradient-strip" role="img" aria-label="Gradientpaletten fra skygge til højlys"
                style={{ backgroundImage: `linear-gradient(90deg, ${swatches.join(',')})` }} />
              <div className="gradient-stops">
                {stops.map((stop, index) => (
                  <fieldset key={index} className="gradient-stop">
                    <legend>Stop {index + 1}</legend>
                    <Slider label="Position" min={0} max={1} step={0.001} value={stop.pos} onChange={pos => updateGradient({
                      stops: stops.map((item, i) => i === index ? { ...item, pos } : item),
                    })} />
                    <ColorControl label="Farve" value={stop.color} onChange={color => updateGradient({
                      stops: stops.map((item, i) => i === index ? { ...item, color } : item),
                    })} />
                    <button type="button" disabled={stops.length === 1} aria-label={`Fjern stop ${index + 1}`}
                      onClick={() => updateGradient({ stops: stops.filter((_, i) => i !== index) })}>Fjern</button>
                  </fieldset>
                ))}
              </div>
              <button type="button" onClick={() => updateGradient({ stops: [...stops, newStop(stops)] })}>
                Tilføj stop
              </button>
              <label className="check"><input type="checkbox" checked={goldAccent.enabled}
                onChange={event => updateGradient({ goldAccent: { ...goldAccent, enabled: event.currentTarget.checked } })} /> Guldstop</label>
              {goldAccent.enabled && (
                <>
                  <ColorControl label="Guldfarve" value={goldAccent.color}
                    onChange={color => updateGradient({ goldAccent: { ...goldAccent, color } })} />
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
