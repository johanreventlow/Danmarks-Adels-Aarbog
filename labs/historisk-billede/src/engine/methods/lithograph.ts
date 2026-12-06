import { GRAIN_PERIOD, uniformize } from './grain';
import { hashCell, patternWeight, smoothstep, valueNoise } from './line-math';
import { lineParamsKey, renderLines } from './line-renderer';
import type { LinePattern } from './line-renderer';
import type { LithographSettings, MethodDescriptor } from '../types';

// Litografi (stentryk): fedtkridt på kornet kalksten. Kridten sætter sig på kornets toppe.
//   grain  = stenkorn: 0.5·valueNoise(g) + 0.3·valueNoise(3g) + 0.2·hashCell-støj, gjort ensfordelt 0–1 (grain.ts)
//   streak = langstrakt, lavfrekvent støj langs strokeAngle (kridtstrøget)
//   d      = clamp(mørke · (1 + 1.4 · strokeAmount · (2·streak − 1)))     (mørke = 1 − tonet lys)
//   ink    = smoothstep(grain − s, grain + s, d) · smoothstep(0, 0.03, mørke), s = 0.02 + 0.3 · (1 − grainContrast)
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
  const soft = 0.02 + 0.3 * (1 - grainContrast);
  const weight = patternWeight(minPeriodPx, 1 / (GRAIN_PERIOD * size), 0);

  const rawGrain = (x: number, y: number) =>
    0.5 * valueNoise(x / size, y / size)
    + 0.3 * valueNoise(x / (3 * size) + 53.1, y / (3 * size) + 19.7)
    + 0.2 * hashCell(Math.floor(x / (0.7 * size)), Math.floor(y / (0.7 * size)));
  const streak = (x: number, y: number) =>
    valueNoise((-x * sin + y * cos) / (size * 5) + 7.7, (x * cos + y * sin) / (size * 45) + 3.3);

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
        const pressed = Math.min(1, Math.max(0, dark * (1 + 1.4 * strokeAmount * (2 * streak(x, y) - 1))));
        const grain = uniform(rawGrain(x, y));
        const chalk = smoothstep(grain - soft, grain + soft, pressed);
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
