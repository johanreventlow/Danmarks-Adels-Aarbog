import { hash2 } from './methods/grain';
import type { GradientSettings } from './types';

// Gradientkortets trykkorn. Kornet lægges på lysheden FØR paletten: l' = l + styrke · (2n − 1), n ≈ 0–1.
// Så følger kornet paletten og kontrasten (i helt sorte/papirhvide partier klippes det væk, som i et tryk).
//
// To veje, samme model:
//   Visning (SVG-filter): feTurbulence (fractalNoise, 2 oktaver) i CSS-px; k-værdierne nedenfor.
//   PNG-eksport (lærred): værdistøj på hash2 i CSS-px (to oktaver). Ikke pixel-identisk med feTurbulence
//   (browserens støjalgoritme kan ikke genskabes nøjagtigt), men samme kornstørrelse og omtrent samme styrke.

/** Største lysheds-udsving ved korn = 1. */
export const GRAIN_MAX = 0.3;

export const grainAmount = ({ grain }: Pick<GradientSettings, 'grain'>): number => GRAIN_MAX * grain;

/** feTurbulence' baseFrequency pr. CSS-px. Perlin-støjens pletter er ca. en halv periode store. */
export const grainFrequency = ({ grainSize }: Pick<GradientSettings, 'grainSize'>): number => 0.5 / grainSize;

function valueNoise(x: number, y: number, seed: number): number {
  const xi = Math.floor(x);
  const yi = Math.floor(y);
  const fx = x - xi;
  const fy = y - yi;
  const sx = fx * fx * (3 - 2 * fx);
  const sy = fy * fy * (3 - 2 * fy);
  const a = hash2(xi + seed, yi);
  const b = hash2(xi + 1 + seed, yi);
  const c = hash2(xi + seed, yi + 1);
  const d = hash2(xi + 1 + seed, yi + 1);
  return a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy;
}

/** Korn 0–1 (middel 0,5) i en position målt i CSS-px. */
export function grainAt(xCss: number, yCss: number, grainSize: number): number {
  const x = xCss / grainSize;
  const y = yCss / grainSize;
  return 0.65 * valueNoise(x, y, 0) + 0.35 * valueNoise(2 * x + 17.3, 2 * y + 31.7, 7919);
}
