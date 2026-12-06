import { GRAIN_PERIOD, hash2, uniformize } from './grain';
import { patternWeight, smoothstep, valueNoise } from './line-math';
import { lineParamsKey, renderLines } from './line-renderer';
import type { LinePattern } from './line-renderer';
import type { LithographSettings, MethodDescriptor } from '../types';

// Litografi (stentryk): fedtkridt på kornet kalksten. Kridten sætter sig på kornets toppe.
//   grain  = stenkorn: 0.58·valueNoise(g) + 0.12·valueNoise(3g) + 0.3·hash2-støj, gjort ensfordelt 0–1 (grain.ts)
//   streak = langstrakt, lavfrekvent støj langs strokeAngle (kridtstrøget)
//   d      = clamp(mørke + 1.2 · strokeAmount · (2·streak − 1) · mørke · (1 − mørke))   (mørke = 1 − tonet lys)
//   ink    = smoothstep(grain − s, grain + s, d) · smoothstep(0, 0.03, mørke), s = 0.06 + 0.3 · (1 − grainContrast)
//   Højlys over highlightCut skrabes væk: ink · (1 − smoothstep(highlightCut, highlightCut + 0.1, light)).
// Tonpladen (tintPlate, tintColor) er et farvet underlag via lavering-modellen (line-renderer.ts: TINT_RAMP) og
// udelader højlysene (tone > highlightCut), som står papirhvide.
function lithographPattern(settings: LithographSettings): LinePattern {
  const {
    grainSize: size, grainContrast, strokeAngle, strokeAmount, tintPlate, tintColor, highlightCut, edgeStrength,
    minPeriodPx,
  } = settings;
  const radians = strokeAngle * Math.PI / 180;
  const cos = Math.cos(radians);
  const sin = Math.sin(radians);
  // Bred overgang: på skærmstørrelse skal kridtkornet ligne tegning, ikke støj.
  const soft = 0.06 + 0.3 * (1 - grainContrast);
  const chalkMix = 0.15 + 0.6 * grainContrast;
  const weight = patternWeight(minPeriodPx, 1 / (GRAIN_PERIOD * size), 0);

  const rawGrain = (x: number, y: number) =>
    0.58 * valueNoise(x / size, y / size)
    + 0.12 * valueNoise(x / (3 * size) + 53.1, y / (3 * size) + 19.7)
    + 0.3 * hash2(Math.floor(x / (0.7 * size)), Math.floor(y / (0.7 * size)));
  // Kridtstrøg: smalle (≈ 2,5 korn) og aflange (≈ 18 korn) — en let retning i kornet, ikke bånd hen over motivet.
  const streak = (x: number, y: number) =>
    valueNoise((-x * sin + y * cos) / (size * 2.5) + 7.7, (x * cos + y * sin) / (size * 18) + 3.3);

  return {
    id: 'lithograph', edgeStrength, formRadiusPx: 0, wash: settings.wash, washColor: settings.washColor,
    washGrain: settings.washGrain,
    tint: { amount: tintPlate, color: tintColor, cut: highlightCut },
    // Ingen GLSL; u_spacing bruges kun til størrelsesvægten (antal korn på tværs af billedet).
    uniforms: { u_spacing: size },
    createSampler: (_, { toned }) => {
      const uniform = uniformize(rawGrain);
      return (x, y, index) => {
        const light = toned[index];
        const dark = 1 - light;
        // Additiv, svag modulation (højst ±0,3 ved strokeAmount 1), så tonen bevares.
        const pressed = Math.min(1, Math.max(0, dark + 0.3 * strokeAmount * (2 * streak(x, y) - 1) * dark * (1 - dark) * 4));
        const grain = uniform(rawGrain(x, y));
        // Kornet blandes med den jævne tone: chalkMix = 0,15 + 0,6·grainContrast (standard 0,45).
        const chalk = (1 - chalkMix) * pressed + chalkMix * smoothstep(grain - soft, grain + soft, pressed);
        const ink = chalk * smoothstep(0, 0.03, dark) * (1 - smoothstep(highlightCut, highlightCut + 0.1, light));
        return { ink, weight };
      };
    },
  };
}

export const lithograph: MethodDescriptor = {
  id: 'lithograph', letter: 'I', title: 'Litografi', kind: 'canvas', available: true,
  description: 'Stentryk: fedtkridt på kornet kalksten med bløde, kridtagtige streger, tonet papir og hvide højlys skrabet frem.',
  paramsKey: settings => lineParamsKey(settings, 'lithograph'),
  // Kornstørrelsen angives i CSS-px og skaleres med DPR.
  renderToCanvas: (source, settings, width, dpr, mode) => {
    const s = settings.methods.lithograph;
    return renderLines(source, settings, width, dpr, lithographPattern({ ...s, grainSize: s.grainSize * dpr }), mode);
  },
};
