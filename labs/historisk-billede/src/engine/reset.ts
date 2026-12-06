import { DEFAULT_SETTINGS } from './settings-io';
import type { HeraldicSettings, LabSettings } from './types';

export type ResettableMethod = keyof LabSettings['methods'];

// Dyb kopi, så ingen del af standardobjektet deles med de redigerbare indstillinger.
const copy = <T>(value: T): T => JSON.parse(JSON.stringify(value)) as T;

// Stabil tekstform uafhængig af nøglerækkefølge (arrays bevarer rækkefølgen).
export function canonical(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonical).join(',')}]`;
  if (typeof value === 'object' && value !== null) {
    const entries = Object.entries(value).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0);
    return `{${entries.map(([key, entry]) => `${JSON.stringify(key)}:${canonical(entry)}`).join(',')}}`;
  }
  return JSON.stringify(value) ?? 'null';
}

const same = (a: unknown, b: unknown): boolean => canonical(a) === canonical(b);

export function resetMethod(settings: LabSettings, id: ResettableMethod): LabSettings {
  return { ...settings, methods: { ...settings.methods, [id]: copy(DEFAULT_SETTINGS.methods[id]) } };
}

export function resetGlobal(settings: LabSettings): LabSettings {
  return { ...settings, global: copy(DEFAULT_SETTINGS.global) };
}

export function isMethodDefault(settings: LabSettings, id: ResettableMethod): boolean {
  return same(settings.methods[id], DEFAULT_SETTINGS.methods[id]);
}

export function isGlobalDefault(settings: LabSettings): boolean {
  return same(settings.global, DEFAULT_SETTINGS.global);
}

// F: standard for alt undtagen brugerens tinktur- og mønstervalg.
export function resetHeraldicKeepingOverrides(settings: LabSettings): LabSettings {
  const { overrides, patternOverrides } = settings.methods.heraldic;
  const heraldic: HeraldicSettings = {
    ...copy(DEFAULT_SETTINGS.methods.heraldic), overrides: copy(overrides), patternOverrides: copy(patternOverrides),
  };
  return { ...settings, methods: { ...settings.methods, heraldic } };
}

export function isHeraldicDefaultExceptOverrides(settings: LabSettings): boolean {
  return same(settings.methods.heraldic, resetHeraldicKeepingOverrides(settings).methods.heraldic);
}

export function hasHeraldicOverrides(settings: LabSettings): boolean {
  const { overrides, patternOverrides } = settings.methods.heraldic;
  return Object.keys(overrides).length > 0 || Object.keys(patternOverrides).length > 0;
}

export function clearHeraldicOverrides(settings: LabSettings): LabSettings {
  return {
    ...settings,
    methods: { ...settings.methods, heraldic: { ...settings.methods.heraldic, overrides: {}, patternOverrides: {} } },
  };
}
