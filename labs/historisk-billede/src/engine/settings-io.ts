import { isHex } from './color';
import {
  defaultEngraving, defaultHalftone, defaultHatch, defaultHeraldic, defaultLithograph, defaultMezzotint,
  defaultWoodEngraving, DOT_SHAPES, engravingFields, halftoneFields, hatchFields, heraldicFields, lithographFields,
  mezzotintFields, TINCTURES, woodEngravingFields,
} from './line-settings';
import type { HeraldicNumbers, NumericField } from './line-settings';
import { INK_TOKENS, nearestToken, STOP_TOKENS, SURFACES, themeHex, WASH_TOKENS } from './theme';
import type { InkToken, StopToken, Surface, ThemeColor, WashToken } from './theme';
import type { HeraldicSettings, LabSettings, PatternChoice, SettingsOverride, Tincture, TinctureChoice } from './types';

// Version 2: farver gemmes som temanavne (fx "ink": "goldInk") og fladen som raised/ground/sunken/inverse.
// Version 1 (hex-farver, background white/paper/textured) kan stadig indlæses og migreres, se parseSettingsWithWarnings.
export const SETTINGS_VERSION = 2;

export const DEFAULT_SETTINGS: LabSettings = {
  version: SETTINGS_VERSION,
  forceCpu: false,
  global: {
    ink: 'ink', brightness: 0, contrast: 0, gamma: 1,
    inkIntensity: 1, paperTexture: 0, blend: 'multiply', opacity: 1, background: 'raised',
  },
  methods: {
    css: { grayscale: 1, sepia: 0.75, brightness: 1.04, contrast: 0.9, saturate: 0.85, hueRotate: 0 },
    gradient: {
      // Fra blæk i skyggerne til fladens farve i højlysene, kun med temaets farver.
      stops: [
        { pos: 0, color: 'ink' }, { pos: 0.4, color: 'inkMuted' },
        { pos: 0.75, color: 'inkMutedOnInverse' }, { pos: 1, color: 'paper' },
      ],
      goldAccent: { enabled: false, pos: 0.62, width: 0.12 },
      toneBias: 0,
      // Projektejerens valg (december 2026): lidt mere kontrast og mørkere mellemtoner end en ren palet.
      contrast: 0.2, gamma: 0.85, grain: 0, grainSize: 1.2, warmth: 1,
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
    version: SETTINGS_VERSION,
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

// Hex-farver fra version 1 af indstillingsfilerne, som gamle filer stadig kan bære.
const LEGACY_PAPER = '#fbf8f1';
const LEGACY_GOLD = '#b9a06a';
const LEGACY_BACKGROUNDS = ['white', 'paper', 'textured'] as const;

const hexOf = (token: string): string | undefined => token === 'paper' ? undefined : themeHex(token as ThemeColor);

// En farve er et temanavn. I version 1-filer kan den også være hex: en kendt temafarve bliver sit token, en ukendt
// bliver nærmeste temafarve, og det noteres som advarsel (vi afviser ikke gamle filer for en farvenuance).
function tokenPicker(legacy: boolean, warnings: string[]) {
  return function token<T extends string>(
    value: unknown, fallback: T, options: readonly T[], label: string, exact: Record<string, T> = {},
  ): T {
    if (value === undefined) return fallback;
    if (typeof value === 'string' && (options as readonly string[]).includes(value)) return value as T;
    if (legacy && isHex(value)) {
      const hex = value.toLowerCase();
      const known = exact[hex] ?? options.find(option => hexOf(option) === hex);
      if (known) return known;
      const nearest = nearestToken(hex, options, hexOf);
      warnings.push(`${label}: ${hex} er ikke en farve i temaet og er erstattet af ${nearest}.`);
      return nearest;
    }
    throw new Error(`${label} skal være en af temaets farver: ${options.join(', ')}.`);
  };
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

export interface ParsedSettings {
  settings: LabSettings;
  // Meddelelser om farver i en gammel (version 1) fil, der ikke findes i temaet og er erstattet af nærmeste temafarve.
  warnings: string[];
}

export const parseSettings = (text: string): LabSettings => parseSettingsWithWarnings(text).settings;

export function parseSettingsWithWarnings(text: string): ParsedSettings {
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new Error('Filen indeholder ugyldig JSON.');
  }
  const input = object(parsed, 'Indstillinger');
  if (input.version !== 1 && input.version !== SETTINGS_VERSION) {
    throw new Error(`Indstillingsfilen skal have versionsnummer 1 eller ${SETTINGS_VERSION}.`);
  }
  const legacy = input.version === 1;
  const warnings: string[] = [];
  const token = tokenPicker(legacy, warnings);
  // Version 1 kendte kun disse to farver som standard for lavering og tonplade (sepia og cremefarvet).
  const legacyWash: Record<string, WashToken> = legacy ? { '#a07c4f': 'gold' } : {};
  const legacyTint: Record<string, WashToken> = legacy ? { '#e8dcc0': 'surfaceSunken' } : {};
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
      return {
        pos: between(stop.pos, 0, 0, 1, label),
        // Version 1's papirfarve var det sidste stop; i dag er det »paper« (fladens farve).
        color: token<StopToken>(stop.color, 'ink', STOP_TOKENS, label, legacy ? { [LEGACY_PAPER]: 'paper' } : {}),
      };
    });
  }

  // Baggrund og papir. Version 1: white/paper -> raised, textured -> raised + papirtekstur mindst 0,35
  // (i version 1 virkede teksturen kun ved textured, så de øvrige får 0). Papirfarven er nu fladens farve.
  const oldBackground = legacy
    ? option<string>(global.background, 'paper', [...LEGACY_BACKGROUNDS, ...SURFACES], 'Baggrund') : undefined;
  const migrated = oldBackground !== undefined && (LEGACY_BACKGROUNDS as readonly string[]).includes(oldBackground);
  const background: Surface = oldBackground !== undefined
    ? (migrated ? 'raised' : oldBackground as Surface)
    : option(global.background, g.background, SURFACES, 'Baggrund');
  let paperTexture = between(global.paperTexture, migrated ? 0.35 : g.paperTexture, 0, 1, 'Papirtekstur');
  if (migrated) paperTexture = oldBackground === 'textured' ? Math.max(0.35, paperTexture) : 0;
  if (legacy && global.paper !== undefined) {
    if (!isHex(global.paper)) throw new Error('Papirfarve skal være en farve på formen #rrggbb.');
    if (global.paper.toLowerCase() !== LEGACY_PAPER) {
      warnings.push(`Papirfarve: ${global.paper.toLowerCase()} bruges ikke mere; papiret er nu fladens farve (${SURFACES.join(', ')}).`);
    }
  }
  if (legacy && gold.color !== undefined) {
    if (!isHex(gold.color)) throw new Error('Guldfarve skal være en farve på formen #rrggbb.');
    if (gold.color.toLowerCase() !== LEGACY_GOLD) {
      warnings.push(`Guldfarve: ${gold.color.toLowerCase()} bruges ikke mere; guldstoppet har altid temaets guldfarve (gold).`);
    }
  }
  const settings = mergeSettings({
    forceCpu: bool(input.forceCpu, false, 'CPU-kontakten'),
    global: {
      ink: token<InkToken>(global.ink, g.ink, INK_TOKENS, 'Blækfarve'),
      brightness: between(global.brightness, g.brightness, -1, 1, 'Lysstyrke'),
      contrast: between(global.contrast, g.contrast, -1, 1, 'Kontrast'),
      gamma: between(global.gamma, g.gamma, 0.2, 3, 'Gamma'),
      inkIntensity: between(global.inkIntensity, g.inkIntensity, 0, 1.5, 'Blækintensitet'),
      paperTexture,
      opacity: between(global.opacity, g.opacity, 0, 1, 'Opacitet'),
      blend: option(global.blend, g.blend, ['normal', 'multiply'], 'Blanding'),
      background,
    },
    methods: {
      heraldic,
      woodEngraving: {
        ...numericFields(wood, woodDefaults, woodEngravingFields),
        washColor: token<WashToken>(wood.washColor, woodWash, WASH_TOKENS, 'Laveringsfarve', legacyWash),
      },
      lithograph: {
        ...numericFields(lithograph, lithographDefaults, lithographFields),
        tintColor: token<WashToken>(lithograph.tintColor, tintColor, WASH_TOKENS, 'Tonpladens farve', legacyTint),
        washColor: token<WashToken>(lithograph.washColor, lithographWash, WASH_TOKENS, 'Laveringsfarve', legacyWash),
      },
      mezzotint: {
        ...mezzotintNumbers,
        washColor: token<WashToken>(mezzotint.washColor, mezzotintWash, WASH_TOKENS, 'Laveringsfarve', legacyWash),
      },
      halftone: {
        ...numericFields(halftone, halftoneDefaults, halftoneFields),
        dotShape: option(halftone.dotShape, dotShape, DOT_SHAPES, 'Prikform'),
        washColor: token<WashToken>(halftone.washColor, halftoneWash, WASH_TOKENS, 'Laveringsfarve', legacyWash),
      },
      hatch: {
        ...hatchNumbers,
        washColor: token<WashToken>(hatch.washColor, hatchWash, WASH_TOKENS, 'Laveringsfarve', legacyWash),
        thresholds: unitTuple(hatch.thresholds, thresholds, 'Lysstyrketærskler'),
      },
      engraving: {
        ...numericFields(engraving, engravingDefaults, engravingFields),
        washColor: token<WashToken>(engraving.washColor, engravingWash, WASH_TOKENS, 'Laveringsfarve', legacyWash),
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
        contrast: between(gradient.contrast, d.contrast, -1, 1, 'Gradientkortets kontrast'),
        gamma: between(gradient.gamma, d.gamma, 0.2, 3, 'Gradientkortets gamma'),
        grain: between(gradient.grain, d.grain, 0, 1, 'Gradientkortets korn'),
        grainSize: between(gradient.grainSize, d.grainSize, 0.5, 4, 'Gradientkortets kornstørrelse'),
        warmth: between(gradient.warmth, d.warmth, 0, 1, 'Gradientkortets brune tone'),
        goldAccent: {
          enabled: bool(gold.enabled, a.enabled, 'Guldstoppets kontakt'),
          pos: between(gold.pos, a.pos, 0, 1, 'Guldstoppets position'),
          width: between(gold.width, a.width, 0, 1, 'Guldstoppets bredde'),
        },
      },
    },
  });
  return { settings, warnings };
}

export const serializeSettings = (settings: LabSettings): string => JSON.stringify(settings, null, 2);
