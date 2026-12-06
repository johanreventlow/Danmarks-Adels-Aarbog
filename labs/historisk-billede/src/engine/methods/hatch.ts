import { clamp } from '../color';
import { direction, lineCoverage, over, patternWeight, smoothstep, valueNoise } from './line-math';
import { lineParamsKey, renderLines } from './line-renderer';
import type { LinePattern } from './line-renderer';
import type { HatchSettings, MethodDescriptor } from '../types';

function hatchPattern(settings: HatchSettings): LinePattern {
  const { angle, layerAngleStep, layers, spacing, thresholds, jitter, lineWidth, edgeStrength, minPeriodPx } = settings;
  const layerDirections = Array.from({ length: layers }, (_, i) => direction(angle + i * layerAngleStep));
  const activation = [1, ...thresholds];
  const jitterScale = 1 / (spacing * 5);
  const halfPeriod = patternWeight(minPeriodPx, 2 / spacing, 0);
  const repeating = Math.abs(Math.sin(layerAngleStep * 2 * Math.PI / 180)) < 0.00001;

  return {
    id: 'hatch', edgeStrength, formRadiusPx: 0, wash: settings.wash, washColor: settings.washColor,
    washGrain: settings.washGrain,
    uniforms: {
      u_spacing: spacing, u_lineWidth: lineWidth, u_angle: angle, u_layerAngleStep: layerAngleStep,
      u_layers: layers, u_thresholds: thresholds, u_jitter: jitter, u_minPeriod: minPeriodPx,
    },
    createSampler: (_, { toned }) => (x, y, index) => {
      let ink = 0;
      let weight = 1;
      const light = toned[index];
      const noise = jitter ? (valueNoise(x * jitterScale, y * jitterScale) - 0.5) * 0.8 * jitter : 0;
      const noiseX = jitter ? (valueNoise((x + 1) * jitterScale, y * jitterScale) - 0.5) * 0.8 * jitter - noise : 0;
      const noiseY = jitter ? (valueNoise(x * jitterScale, (y + 1) * jitterScale) - 0.5) * 0.8 * jitter - noise : 0;

      for (let k = 0; k < layers; k++) {
        const threshold = activation[k];
        const darkness = clamp((threshold - light) / Math.max(threshold, 0.00001));
        if (darkness === 0) continue;
        const [nx, ny] = layerDirections[k];
        const phase = (x * nx + y * ny) / spacing + noise + (k >= 2 ? 0.5 : 0);
        const dx = nx / spacing + noiseX;
        const dy = ny / spacing + noiseY;
        const gate = smoothstep(0, 0.12, darkness);
        ink = over(ink, lineCoverage(phase, lineWidth * darkness, dx, dy) * gate);
        const period = patternWeight(minPeriodPx, dx, dy);
        const effective = repeating && k >= 2 ? Math.min(period, halfPeriod) : period;
        // Sjældne lyse streger og lag, der netop er aktiveret, fader også blødt.
        weight = Math.min(weight, 1 - gate * (1 - effective));
      }
      // Ved hvidt kan tonefaldet stadig have en anden farve i en redigeret palette.
      const base = patternWeight(minPeriodPx, 1 / spacing, 0);
      return { ink, weight: Math.min(weight, base) };
    },
  };
}

export const hatch: MethodDescriptor = {
  id: 'hatch', letter: 'D', title: 'Krydsskravering', kind: 'canvas', available: true,
  description: 'Skraverer med flere lag og tykkere streger i skyggerne.',
  paramsKey: settings => lineParamsKey(settings, 'hatch'),
  // Linjeafstand angives i CSS-px og skaleres med DPR, så et preset ser ens ud på alle skærme.
  renderToCanvas: (source, settings, width, dpr, mode) => {
    const s = settings.methods.hatch;
    return renderLines(source, settings, width, dpr, hatchPattern({ ...s, spacing: s.spacing * dpr }), mode);
  },
};
