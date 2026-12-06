import { clamp } from './color';
import type { GlobalSettings } from './types';

export type ToneSettings = Pick<GlobalSettings, 'brightness' | 'contrast' | 'gamma'>;

export function applyTone(l: number, { brightness, contrast, gamma }: ToneSettings): number {
  const corrected = clamp(l) ** (1 / gamma);
  return clamp((corrected - 0.5) * (1 + contrast) + 0.5 + brightness);
}

export function applyInkIntensity(l: number, intensity: number): number {
  return clamp(1 - (1 - l) * intensity);
}

export function buildToneLut(settings: ToneSettings, intensity = 1): Float64Array {
  return Float64Array.from({ length: 256 }, (_, i) =>
    applyInkIntensity(applyTone(i / 255, settings), intensity));
}
