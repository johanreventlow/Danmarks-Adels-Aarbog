import { isHex } from './color';
import {
  defaultEngraving, defaultHalftone, defaultHatch, defaultHeraldic, defaultLithograph, defaultMezzotint,
  defaultWoodEngraving, DOT_SHAPES, engravingFields, halftoneFields, hatchFields, heraldicFields, lithographFields,
  mezzotintFields, TINCTURES, woodEngravingFields,
} from './line-settings';
import type { HeraldicNumbers, NumericField } from './line-settings';
import { DEFAULT_INK, DEFAULT_PAPER } from './palette';
import type { HeraldicSettings, LabSettings, PatternChoice, SettingsOverride, Tincture, TinctureChoice } from './types';

export const DEFAULT_SETTINGS: LabSettings = {
  version: 1,
  forceCpu: false,
  global: {
    ink: DEFAULT_INK, paper: DEFAULT_PAPER, brightness: 0, contrast: 0, gamma: 1,
    inkIntensity: 1, paperTexture: 0.35, blend: 'multiply', opacity: 1, background: 'paper',
  },
  methods: {
    css: { grayscale: 1, sepia: 0.75, brightness: 1.04, contrast: 0.9, saturate: 0.85, hueRotate: 0 },
    gradient: {
      stops: [
        { pos: 0, color: DEFAULT_INK }, { pos: 0.25, color: '#6f675b' },
        { pos: 0.5, color: '#9a8f78' }, { pos: 0.75, color: '#cabfa9' },
        { pos: 1, color: DEFAULT_PAPER },
      ],
      goldAccent: { enabled: false, color: '#b9a06a', pos: 0.62, width: 0.12 },
      toneBias: 0,
    },
    hatch: defaultHatch, engraving: defaultEngraving, heraldic: defaultHeraldic,
    woodEngraving: defaultWoodEngraving, halftone: defaultHalftone, mezzotint: defaultMezzotint,
    lithograph: defaultLithograph,
  },
};

function mergeHeraldic(base: HeraldicSettings, override: Partial<HeraldicSettings> = {}): HeraldicSettings {
  return {
    ...base, ...override,
    latticeApplyTo: [...(override.latticeApplyTo ?? base.latticeApplyTo)],
    patternOverrides: { ...(override.patternOverrides ?? base.patternOverrides) },
    overrides: { ...(override.overrides ?? base.overrides) },
  };
}

export function mergeSettings(override: SettingsOverride = {}, base = DEFAULT_SETTINGS): LabSettings {
  const gradient = override.methods?.gradient;
  return {
    version: 1,
    forceCpu: override.forceCpu ?? base.forceCpu,
    global: { ...base.global, ...override.global },
    methods: {
      ...base.methods,
      css: { ...base.methods.css, ...override.methods?.css },
      woodEngraving: { ...base.methods.woodEngraving, ...override.methods?.woodEngraving },
      halftone: { ...base.methods.halftone, ...override.methods?.halftone },
      mezzotint: { ...base.methods.mezzotint, ...override.methods?.mezzotint },
      lithograph: { ...base.methods.lithograph, ...override.methods?.lithograph },
      heraldic: mergeHeraldic(base.methods.heraldic, override.methods?.heraldic),
      hatch: {
        ...base.methods.hatch, ...override.methods?.hatch,
        thresholds: [...(override.methods?.hatch?.thresholds ?? base.methods.hatch.thresholds)],
      },
      engraving: {
        ...base.methods.engraving, ...override.methods?.engraving,
        rippleCenter: [...(override.methods?.engraving?.rippleCenter ?? base.methods.engraving.rippleCenter)],
      },
      gradient: {
        ...base.methods.gradient,
        ...gradient,
        stops: (gradient?.stops ?? base.methods.gradient.stops).map(stop => ({ ...stop })),
        goldAccent: { ...base.methods.gradient.goldAccent, ...gradient?.goldAccent },
      },
    },
  };
}

type Fields = Record<string, unknown>;

function object(value: unknown, label: string): Fields {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    throw new Error(`${label} skal være et JSON-objekt.`);
  }
  return value as Fields;
}

const optionalObject = (value: unknown, label: string): Fields =>
  value === undefined ? {} : object(value, label);

function between(value: unknown, fallback: number, min: number, max: number, label: string): number {
  if (value === undefined) return fallback;
  if (typeof value !== 'number' || !Number.isFinite(value) || value < min || value > max) {
    throw new Error(`${label} skal være et tal mellem ${min} og ${max}.`);
  }
  return value;
}

function finite(value: unknown, fallback: number, label: string): number {
  if (value === undefined) return fallback;
  if (typeof value !== 'number' || !Number.isFinite(value)) throw new Error(`${label} skal være et endeligt tal.`);
  return value;
}

function color(value: unknown, fallback: string, label: string): string {
  if (value === undefined) return fallback;
  if (!isHex(value)) throw new Error(`${label} skal være en farve på formen #rrggbb.`);
  return value.toLowerCase();
}

function option<const T extends string>(value: unknown, fallback: T, options: readonly T[], label: string): T {
  if (value === undefined) return fallback;
  const match = options.find(item => item === value);
  if (!match) throw new Error(`${label} skal være en af værdierne ${options.join(', ')}.`);
  return match;
}

function numericFields<K extends string>(
  input: Fields, defaults: Record<K, number>, fields: NumericField<Record<K, number>>[],
): Record<K, number> {
  const values = { ...defaults };
  for (const [key, label, min, max] of fields) values[key] = between(input[key], defaults[key], min, max, label);
  return values;
}

function unitTuple<T extends readonly number[]>(value: unknown, fallback: T, label: string): T {
  if (value === undefined) return fallback;
  if (!Array.isArray(value) || value.length !== fallback.length) {
    throw new Error(`${label} skal have ${fallback.length} værdier.`);
  }
  return value.map(entry => between(entry, 0, 0, 1, label)) as unknown as T;
}

function bool(value: unknown, fallback: boolean, label: string): boolean {
  if (value === undefined) return fallback;
  if (typeof value !== 'boolean') throw new Error(`${label} skal være sand eller falsk.`);
  return value;
}

const patternChoices: readonly PatternChoice[] = ['standard', 'ingen', 'dækkende', 'diamantgitter'];

function tincture(value: unknown, label: string): Tincture {
  return option(value, 'sølv' as Tincture, TINCTURES, label);
}

function parseHeraldic(input: Fields): HeraldicSettings {
  const d = defaultHeraldic;
  const numbers = numericFields(input, d as HeraldicNumbers, heraldicFields);
  const apply = input.latticeApplyTo;
  const patterns = optionalObject(input.patternOverrides, 'Mønsteroverstyringer');
  const overrides = optionalObject(input.overrides, 'Tinkturoverstyringer');
  if (apply !== undefined && !Array.isArray(apply)) throw new Error('Gitterets tinkturer skal være en liste.');
  const parsed: HeraldicSettings = {
    ...d, ...numbers,
    patternSet: option(input.patternSet, d.patternSet, ['petra-sancta', 'diamantgitter'], 'Mønstersæt'),
    blackMode: option(input.blackMode, d.blackMode, ['kryds', 'dækkende'], 'Sort som'),
    latticeFill: option(input.latticeFill, d.latticeFill, ['paper', 'tone', 'tincture'], 'Gitterfyld'),
    latticeApplyTo: apply === undefined ? [...d.latticeApplyTo]
      : [...new Set((apply as unknown[]).map(entry => tincture(entry, 'Gitterets tinktur')))],
    patternOverrides: {},
    overrides: {},
    showUncertain: bool(input.showUncertain, d.showUncertain, 'Markering af usikre områder'),
  };
  for (const [key, value] of Object.entries(patterns)) {
    parsed.patternOverrides[tincture(key, 'Mønsteroverstyringens tinktur')] =
      option(value, 'standard' as PatternChoice, patternChoices, `Mønster for ${key}`);
  }
  for (const [key, value] of Object.entries(overrides)) {
    if (!isHex(key)) throw new Error('Tinkturoverstyringens nøgle skal være en farve på formen #rrggbb.');
    parsed.overrides[key.toLowerCase()] =
      option(value, 'natur' as TinctureChoice, [...TINCTURES, 'natur'], `Tinktur for ${key}`);
  }
  return parsed;
}

export function parseSettings(text: string): LabSettings {
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new Error('Filen indeholder ugyldig JSON.');
  }
  const input = object(parsed, 'Indstillinger');
  if (input.version !== 1) throw new Error('Indstillingsfilen skal have versionsnummer 1.');
  const global = optionalObject(input.global, 'Globale indstillinger');
  const methods = optionalObject(input.methods, 'Metoder');
  const css = optionalObject(methods.css, 'CSS-filtre');
  const gradient = optionalObject(methods.gradient, 'Gradientkort');
  const gold = optionalObject(gradient.goldAccent, 'Guldstop');
  const hatch = optionalObject(methods.hatch, 'Krydsskravering');
  const engraving = optionalObject(methods.engraving, 'Kobberstik');
  const heraldic = parseHeraldic(optionalObject(methods.heraldic, 'Heraldisk skravering'));
  const wood = optionalObject(methods.woodEngraving, 'Træstik');
  const { washColor: woodWash, ...woodDefaults } = defaultWoodEngraving;
  const halftone = optionalObject(methods.halftone, 'Rastertryk');
  const { washColor: halftoneWash, dotShape, ...halftoneDefaults } = defaultHalftone;
  const lithograph = optionalObject(methods.lithograph, 'Litografi');
  const { washColor: lithographWash, tintColor, ...lithographDefaults } = defaultLithograph;
  const mezzotint = optionalObject(methods.mezzotint, 'Mezzotinte');
  const { washColor: mezzotintWash, ...mezzotintDefaults } = defaultMezzotint;
  const mezzotintNumbers = numericFields(mezzotint, mezzotintDefaults, mezzotintFields);
  if (!Number.isInteger(mezzotintNumbers.rockerAngles)) throw new Error('Antal vuggeretninger skal være et helt tal.');
  const { thresholds, washColor: hatchWash, ...hatchDefaults } = defaultHatch;
  const { rippleCenter, washColor: engravingWash, ...engravingDefaults } = defaultEngraving;
  const hatchNumbers = numericFields(hatch, hatchDefaults, hatchFields);
  if (!Number.isInteger(hatchNumbers.layers)) throw new Error('Antal lag skal være et helt tal.');
  const defaults = mergeSettings();
  const g = defaults.global;
  const c = defaults.methods.css;
  const d = defaults.methods.gradient;
  const a = d.goldAccent;

  if (gradient.stops !== undefined) {
    if (!Array.isArray(gradient.stops) || !gradient.stops.length) {
      throw new Error('Gradientpaletten skal have mindst ét stop.');
    }
    d.stops = gradient.stops.map((entry: unknown, i: number) => {
      const label = `Gradientstop ${i + 1}`;
      const stop = object(entry, label);
      if (stop.pos === undefined || stop.color === undefined) {
        throw new Error(`${label} skal have både position og farve.`);
      }
      return { pos: between(stop.pos, 0, 0, 1, label), color: color(stop.color, '', label) };
    });
  }
  return mergeSettings({
    forceCpu: bool(input.forceCpu, false, 'CPU-kontakten'),
    global: {
      ink: color(global.ink, g.ink, 'Blækfarve'),
      paper: color(global.paper, g.paper, 'Papirfarve'),
      brightness: between(global.brightness, g.brightness, -1, 1, 'Lysstyrke'),
      contrast: between(global.contrast, g.contrast, -1, 1, 'Kontrast'),
      gamma: between(global.gamma, g.gamma, 0.2, 3, 'Gamma'),
      inkIntensity: between(global.inkIntensity, g.inkIntensity, 0, 1.5, 'Blækintensitet'),
      paperTexture: between(global.paperTexture, g.paperTexture, 0, 1, 'Papirtekstur'),
      opacity: between(global.opacity, g.opacity, 0, 1, 'Opacitet'),
      blend: option(global.blend, g.blend, ['normal', 'multiply'], 'Blanding'),
      background: option(global.background, g.background, ['white', 'paper', 'textured'], 'Baggrund'),
    },
    methods: {
      heraldic,
      woodEngraving: {
        ...numericFields(wood, woodDefaults, woodEngravingFields),
        washColor: color(wood.washColor, woodWash, 'Laveringsfarve'),
      },
      lithograph: {
        ...numericFields(lithograph, lithographDefaults, lithographFields),
        tintColor: color(lithograph.tintColor, tintColor, 'Tonpladens farve'),
        washColor: color(lithograph.washColor, lithographWash, 'Laveringsfarve'),
      },
      mezzotint: { ...mezzotintNumbers, washColor: color(mezzotint.washColor, mezzotintWash, 'Laveringsfarve') },
      halftone: {
        ...numericFields(halftone, halftoneDefaults, halftoneFields),
        dotShape: option(halftone.dotShape, dotShape, DOT_SHAPES, 'Prikform'),
        washColor: color(halftone.washColor, halftoneWash, 'Laveringsfarve'),
      },
      hatch: {
        ...hatchNumbers,
        washColor: color(hatch.washColor, hatchWash, 'Laveringsfarve'),
        thresholds: unitTuple(hatch.thresholds, thresholds, 'Lysstyrketærskler'),
      },
      engraving: {
        ...numericFields(engraving, engravingDefaults, engravingFields),
        washColor: color(engraving.washColor, engravingWash, 'Laveringsfarve'),
        rippleCenter: unitTuple(engraving.rippleCenter, rippleCenter, 'Bølgecentrum'),
      },
      css: {
        grayscale: between(css.grayscale, c.grayscale, 0, 1, 'CSS-gråtone'),
        sepia: between(css.sepia, c.sepia, 0, 1, 'CSS-sepia'),
        brightness: between(css.brightness, c.brightness, 0, 2, 'CSS-lysstyrke'),
        contrast: between(css.contrast, c.contrast, 0, 2, 'CSS-kontrast'),
        saturate: between(css.saturate, c.saturate, 0, 2, 'CSS-mætning'),
        hueRotate: finite(css.hueRotate, c.hueRotate, 'CSS-farvetonerotation'),
      },
      gradient: {
        stops: d.stops,
        toneBias: between(gradient.toneBias, d.toneBias, -1, 1, 'Toneforskydning'),
        goldAccent: {
          enabled: bool(gold.enabled, a.enabled, 'Guldstoppets kontakt'),
          color: color(gold.color, a.color, 'Guldfarve'),
          pos: between(gold.pos, a.pos, 0, 1, 'Guldstoppets position'),
          width: between(gold.width, a.width, 0, 1, 'Guldstoppets bredde'),
        },
      },
    },
  });
}

export const serializeSettings = (settings: LabSettings): string => JSON.stringify(settings, null, 2);
