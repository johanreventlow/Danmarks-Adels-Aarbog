import { direction, lineCoverage, patternWeight, smoothstep, TAU } from './line-math';
import { lineParamsKey, renderLines } from './line-renderer';
import type { LinePattern } from './line-renderer';
import type { MethodDescriptor, WoodEngravingSettings } from '../types';

// Hvid-linje-teknik: grunden er blæk, og tonen bygges af hvide snit, der bliver bredere, jo lysere partiet er.
//   cutWidth = maxCut · light^1.2 · (1 − edgeHold · min(1, 2.5 · kant))   (andel af perioden)
//   cut      = max(lineCoverage(fase, cutWidth), smoothstep(whiteThreshold, whiteThreshold + 0.06, light))
//   ink      = 1 − cut
// Over whiteThreshold går snittene sammen til rent papir. Faseformlen er engraving's (følger formen).
// GLSL-versionen i gl/wood-engraving-shader.ts bruger samme formler.
function woodEngravingPattern(settings: WoodEngravingSettings): LinePattern {
  const {
    spacing, maxCut, angle, followForm, curvature, waveLength, edgeHold, whiteThreshold, edgeStrength, minPeriodPx,
  } = settings;
  const normal = direction(angle);
  const [nx, ny] = normal;
  const wave = TAU / waveLength;
  const form = 2.5 * followForm;

  const phaseAt = (x: number, y: number) =>
    (x * nx + y * ny) / spacing + curvature * Math.sin((-x * ny + y * nx) * wave);

  return {
    id: 'woodEngraving', edgeStrength, formRadiusPx: 3 * spacing, wash: settings.wash, washColor: settings.washColor,
    washGrain: settings.washGrain,
    uniforms: {
      u_spacing: spacing, u_lineWidth: maxCut, u_angle: angle, u_curvature: curvature, u_waveLength: waveLength,
      u_followForm: followForm, u_maxCut: maxCut, u_edgeHold: edgeHold, u_whiteThreshold: whiteThreshold,
      u_minPeriod: minPeriodPx,
    },
    createSampler: ({ width, height }, { toned, soft, edges }) => (x, y, index) => {
      const light = toned[index];
      const blurred = soft[index];
      const formX = (soft[x + 0.5 < width ? index + 1 : index] - blurred) * form;
      const formY = (soft[y + 0.5 < height ? index + width : index] - blurred) * form;
      const phase = phaseAt(x, y);
      const dx = phaseAt(x + 1, y) - phase + formX;
      const dy = phaseAt(x, y + 1) - phase + formY;
      const cutWidth = maxCut * light ** 1.2 * (1 - edgeHold * Math.min(1, edges[index] * 2.5));
      const cut = Math.max(
        lineCoverage(phase + blurred * form, cutWidth, dx, dy),
        smoothstep(whiteThreshold, whiteThreshold + 0.06, light),
      );
      return { ink: 1 - cut, weight: patternWeight(minPeriodPx, dx, dy) };
    },
  };
}

export const woodEngraving: MethodDescriptor = {
  id: 'woodEngraving', letter: 'G', title: 'Træstik', kind: 'canvas', available: true,
  description: 'Xylografi i endetræ: hvide snit i en sort flade, der bliver bredere i lyset, som i 1800-tallets bogillustrationer.',
  paramsKey: settings => lineParamsKey(settings, 'woodEngraving'),
  // Linjeafstand og bølgelængde angives i CSS-px og skaleres med DPR.
  renderToCanvas: (source, settings, width, dpr, mode) => {
    const s = settings.methods.woodEngraving;
    const scaled = { ...s, spacing: s.spacing * dpr, waveLength: s.waveLength * dpr };
    return renderLines(source, settings, width, dpr, woodEngravingPattern(scaled), mode);
  },
};
