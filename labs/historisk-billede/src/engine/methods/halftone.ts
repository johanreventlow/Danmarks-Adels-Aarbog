import { clamp } from '../color';
import { patternWeight, smoothstep, TAU } from './line-math';
import { lineParamsKey, renderLines } from './line-renderer';
import type { LinePattern } from './line-renderer';
import type { DotShape, HalftoneSettings, MethodDescriptor } from '../types';

// Spotfunktion (rangering af pixel i cellen): S(fx, fy) = 0.5 − 0.5 · (wu · cos u + wv · cos v), u = 2π·fx, v = 2π·fy,
// hvor (fx, fy) er afstanden til cellens midte (−0.5…0.5). S er 0 i prikkens midte og 1 i cellens hjørne; en pixel
// er blæk, hvis S < t. Cosinus-spotten giver cirkulære prikker, der vokser til et skakternet ved 50 %.
//   rund  : wu = wv = 0.5
//   kæde  : wu = 0.65, wv = 0.35 (aflange prikker, der først hænger sammen i den ene og siden i den anden retning)
//   linje : wu = 0, wv = 1 (rent linjeraster)
// Arealet under t er ikke lineært i t. Tærsklen t(a), der giver præcis dækning a, er tilpasset som et ulige
// polynomium t = 0.5 + Σ c_k · (a − 0.5)^k (k = 1, 3, …, 11); koefficienterne er fundet ved mindste kvadraters metode på den
// numeriske kvantilfunktion (maks. arealfejl < 0.5 %). GLSL (gl/halftone-shader.ts) får de samme tal som uniforms.
export const SPOTS: Record<DotShape, { weights: readonly [number, number]; remap: readonly number[] }> = {
  rund: { weights: [0.5, 0.5], remap: [0.46289, 7.38894, -79.10236, 543.45001, -1851.60033, 2434.6562] },
  kæde: { weights: [0.65, 0.35], remap: [0.98055, -7.6488, 115.51448, -727.76602, 2205.53655, -2593.31549] },
  linje: { weights: [0, 1], remap: [1.57019, -2.55214, 0.64092, 5.4193, -23.23492, 34.76116] },
};

export function spotThreshold(remap: readonly number[], area: number): number {
  const d = area - 0.5;
  const d2 = d * d;
  let sum = 0;
  for (let i = remap.length - 1; i >= 0; i--) sum = remap[i] + d2 * sum;
  return 0.5 + d * sum;
}

// Rastertryk (autotypi), AM-raster: et drejet gitter med periode P og vinkel θ.
//   (gx, gy) = R(−θ)·(x, y) / P;  cellen er (floor gx, floor gy), (fx, fy) = fract − 0.5
//   mørke    = 1 − lys (lyset aflæses i cellens midte, så hver prik har ét ensartet tonetal)
//   a        = clamp(mørke + dotGain · 4 · mørke · (1 − mørke))   (dot gain: mellemtoner mørkere)
//   ink      = smoothstep(−aa, aa, t(a) − S), aa = ½(|∂S/∂x| + |∂S/∂y|) (analytisk, som lineCoverage)
//   Bunden og toppen (a < 0.02, a > 0.98) lukkes eksakt til hhv. papir og fuldt blæk.
// GLSL-versionen i gl/halftone-shader.ts bruger samme formler.
function halftonePattern(settings: HalftoneSettings): LinePattern {
  const { screenPeriod: period, screenAngle, dotShape, dotGain, edgeStrength, minPeriodPx } = settings;
  const radians = screenAngle * Math.PI / 180;
  const cos = Math.cos(radians);
  const sin = Math.sin(radians);
  const { weights: [wu, wv], remap } = SPOTS[dotShape];
  const weight = patternWeight(minPeriodPx, 1 / period, 0);

  return {
    id: 'halftone', edgeStrength, formRadiusPx: period, wash: settings.wash, washColor: settings.washColor,
    washGrain: settings.washGrain,
    uniforms: {
      u_spacing: period, u_angle: screenAngle, u_dotGain: dotGain, u_spot: [wu, wv],
      u_remapA: [remap[0], remap[1], remap[2]], u_remapB: [remap[3], remap[4], remap[5]],
      u_minPeriod: minPeriodPx,
    },
    createSampler: ({ width, height }, { soft }) => (x, y) => {
      const gx = (x * cos + y * sin) / period;
      const gy = (-x * sin + y * cos) / period;
      const cellX = Math.floor(gx);
      const cellY = Math.floor(gy);
      const u = TAU * (gx - cellX - 0.5);
      const v = TAU * (gy - cellY - 0.5);
      const centerX = ((cellX + 0.5) * cos - (cellY + 0.5) * sin) * period;
      const centerY = ((cellX + 0.5) * sin + (cellY + 0.5) * cos) * period;
      const col = clamp(Math.floor(centerX), 0, width - 1);
      const row = clamp(Math.floor(centerY), 0, height - 1);
      const dark = 1 - soft[row * width + col];
      const area = clamp(dark + dotGain * 4 * dark * (1 - dark));
      const spot = 0.5 - 0.5 * (wu * Math.cos(u) + wv * Math.cos(v));
      const dFx = Math.PI * wu * Math.sin(u);
      const dFy = Math.PI * wv * Math.sin(v);
      const spotX = (dFx * cos - dFy * sin) / period;
      const spotY = (dFx * sin + dFy * cos) / period;
      const aa = clamp(0.5 * (Math.abs(spotX) + Math.abs(spotY)), 0.0005, 0.5);
      const dot = smoothstep(-aa, aa, spotThreshold(remap, area) - spot);
      const ink = Math.max(dot * smoothstep(0, 0.02, area), smoothstep(0.98, 1, area));
      return { ink, weight };
    },
  };
}

export const halftone: MethodDescriptor = {
  id: 'halftone', letter: 'J', title: 'Rastertryk', kind: 'canvas', available: true,
  description: 'Autotypi fra ca. 1890: billedet brydes op i et regelmæssigt punktraster, som i fotografier og malerier i årbøger.',
  paramsKey: settings => lineParamsKey(settings, 'halftone'),
  // Rasterperioden angives i CSS-px og skaleres med DPR, så trykket ser ens ud på alle skærme.
  renderToCanvas: (source, settings, width, dpr, mode) => {
    const s = settings.methods.halftone;
    return renderLines(source, settings, width, dpr, halftonePattern({ ...s, screenPeriod: s.screenPeriod * dpr }), mode);
  },
};
