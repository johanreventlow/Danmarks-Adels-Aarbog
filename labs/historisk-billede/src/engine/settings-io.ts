import { isHex } from './color';
import { DEFAULT_INK, DEFAULT_PAPER } from './palette';
import type { LabSettings, SettingsOverride } from './types';

export const DEFAULT_SETTINGS: LabSettings = {
  version: 1,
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
    hatch: {}, engraving: {}, heraldic: {},
  },
};

export function mergeSettings(override: SettingsOverride = {}, base = DEFAULT_SETTINGS): LabSettings {
  const gradient = override.methods?.gradient;
  return {
    version: 1,
    global: { ...base.global, ...override.global },
    methods: {
      ...base.methods,
      css: { ...base.methods.css, ...override.methods?.css },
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
  if (gold.enabled !== undefined && typeof gold.enabled !== 'boolean') {
    throw new Error('Guldstoppets kontakt skal være sand eller falsk.');
  }
  return mergeSettings({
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
          enabled: gold.enabled ?? a.enabled,
          color: color(gold.color, a.color, 'Guldfarve'),
          pos: between(gold.pos, a.pos, 0, 1, 'Guldstoppets position'),
          width: between(gold.width, a.width, 0, 1, 'Guldstoppets bredde'),
        },
      },
    },
  });
}

export const serializeSettings = (settings: LabSettings): string => JSON.stringify(settings, null, 2);
