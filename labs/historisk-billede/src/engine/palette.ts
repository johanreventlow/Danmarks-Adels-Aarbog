import { clamp, hexToRgb } from './color';
import type { Rgb } from './color';
import { color } from '../theme';
import { effectiveBlend, paperHex, stopHex } from './theme';
import { applyTone, buildToneLut } from './tone';
import type { ExportMode, GoldAccent, LabSettings, Stop } from './types';

interface LutOptions {
  // Guldaccent med færdig farve (#rrggbb); indstillingerne selv bærer kun placering og bredde.
  goldAccent?: GoldAccent & { color: string };
  toneBias?: number;
  toneLut?: ArrayLike<number>;
}

const mix = (a: Rgb, b: Rgb, t: number): Rgb =>
  [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];

export function buildLut(stops: Stop[], opts: LutOptions = {}): Uint8ClampedArray {
  if (!stops.length) throw new Error('Paletten skal have mindst ét stop.');
  // Sidste stop på en identisk position gælder.
  const sorted = [...new Map(stops.map(stop => [clamp(stop.pos), hexToRgb(stop.color)])).entries()]
    .sort(([a], [b]) => a - b);
  const anchor = opts.goldAccent;
  const gold = anchor?.enabled && anchor.width > 0 ? hexToRgb(anchor.color) : undefined;
  const exponent = 2 ** (opts.toneBias ?? 0);
  const lut = new Uint8ClampedArray(256 * 3);
  let right = 0;
  for (let i = 0; i < 256; i++) {
    const t = (opts.toneLut?.[i] ?? i / 255) ** exponent;
    while (right < sorted.length - 1 && t > sorted[right][0]) right++;
    while (right > 0 && t < sorted[right - 1][0]) right--;
    const [hi, end] = sorted[right];
    const [lo, start] = sorted[Math.max(0, right - 1)];
    let rgb = mix(start, end, hi === lo ? 0 : clamp((t - lo) / (hi - lo)));
    if (gold && anchor) {
      const weight = clamp(1 - Math.abs(t - anchor.pos) / (anchor.width / 2));
      rgb = mix(rgb, gold, weight ** 2 * (3 - 2 * weight));
    }
    for (let c = 0; c < 3; c++) lut[i * 3 + c] = rgb[c];
  }
  return lut;
}

export function compensateForMultiply(lut: Uint8ClampedArray, paper: string): Uint8ClampedArray {
  const rgb = hexToRgb(paper);
  return lut.map((value, i) => rgb[i % 3] === 0 ? 255 : value * 255 / rgb[i % 3]);
}

export function sampleLut(lut: Uint8ClampedArray, t: number, channel: number): number {
  const index = clamp(t) * 255;
  const left = Math.floor(index);
  const a = lut[left * 3 + channel];
  const b = lut[Math.min(255, left + 1) * 3 + channel];
  return a + (b - a) * (index - left);
}

export function toTableValues(lut: Uint8ClampedArray, channel: number, n = 256): string {
  return Array.from({ length: n }, (_, i) =>
    (sampleLut(lut, i / Math.max(1, n - 1), channel) / 255).toFixed(6)).join(' ');
}

// Standardblæk og standardpapir er temaets egne farver (ink og surfaceRaised).
export const DEFAULT_INK = color.ink;
export const DEFAULT_PAPER = color.surfaceRaised;

// Paletten fra indstillingernes temanavne. Stoppenes »paper« er fladens farve; guldaccenten er altid temaets gold.
// Ved multiply kompenseres for papiret, så højlyset giver papirets egen farve når det ganges med papiret.
// ownTone = false: linjemetodernes tonefald (små størrelser) bruger paletten uden gradientkortets egen kontrast og
// gamma, så det matcher stregerne, der kun følger de fælles toneindstillinger (intet spring i mørkhed).
export function gradientLut(settings: LabSettings, mode: ExportMode = 'shown', ownTone = true): Uint8ClampedArray {
  const { global, methods } = settings;
  const { stops, goldAccent, toneBias, contrast, gamma, warmth } = methods.gradient;
  // Først de fælles toneindstillinger, så gradientkortets egne (kontrast om midten og gamma).
  const shared = buildToneLut(global, global.inkIntensity);
  const toneLut = ownTone ? shared.map(l => applyTone(l, { brightness: 0, contrast, gamma })) : shared;
  const options = { goldAccent: { ...goldAccent, color: color.gold }, toneBias, toneLut };
  const resolved = stops.map(stop => ({ pos: stop.pos, color: stopHex(stop.color, global) }));
  let lut = buildLut(resolved, options);
  // Brun tone: blander den fulde palet med en neutral palet fra det mørkeste til det lyseste stop (mellemstoppene
  // udeladt). 1 = paletten som den er, 0 = neutral grå fra blæk til papir. Kun temaets farver indgår.
  if (warmth < 1 && resolved.length > 2) {
    const byPos = [...resolved].sort((a, b) => a.pos - b.pos);
    const neutral = buildLut([{ pos: 0, color: byPos[0].color }, { pos: 1, color: byPos[byPos.length - 1].color }], options);
    lut = lut.map((value, i) => Math.round(neutral[i] + (value - neutral[i]) * warmth));
  }
  return mode === 'shown' && effectiveBlend(global) === 'multiply'
    ? compensateForMultiply(lut, paperHex(global))
    : lut;
}
