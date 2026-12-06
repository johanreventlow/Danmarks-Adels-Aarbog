import { clamp } from '../color';
import { localContrast } from '../prefilter';
import { direction, hashCell, lineCoverage, over, patternWeight, smoothstep, TAU, valueNoise } from './line-math';
import { lineParamsKey, renderLines } from './line-renderer';
import type { LinePattern } from './line-renderer';
import type { EngravingSettings, MethodDescriptor } from '../types';

function engravingPattern(settings: EngravingSettings): LinePattern {
  const {
    spacing, lineWidth, angle, curvature, waveLength, followForm, crossHatchThreshold, crossAngle,
    edgeStrength, localContrast: contrast, stipple, printTexture, ripple, rippleCenter, minPeriodPx,
  } = settings;
  const normal = direction(angle);
  const crossNormal = direction(angle + crossAngle);
  const wave = TAU / waveLength;
  const form = 2.5 * followForm;
  const dotSpacing = Math.max(3.5, spacing);

  // Luminans og kanter læses ved den oprindelige pixel. Kun linjefeltet roteres.
  function rotate(x: number, y: number, centerX: number, centerY: number): readonly [number, number] {
    const dx = x - centerX;
    const dy = y - centerY;
    const radius = Math.sqrt(dx * dx + dy * dy);
    const twist = ripple * (0.25 * Math.sin(radius * wave * 0.5) - 0.18 * radius / (waveLength + radius));
    const sin = Math.sin(twist);
    const cos = Math.cos(twist);
    return [centerX + dx * cos - dy * sin, centerY + dx * sin + dy * cos];
  }

  function phaseAt(x: number, y: number, [nx, ny]: readonly [number, number]) {
    const along = -x * ny + y * nx;
    return (x * nx + y * ny) / spacing + curvature * Math.sin(along * wave);
  }

  return {
    id: 'engraving', edgeStrength, formRadiusPx: 3 * spacing, wash: settings.wash, washColor: settings.washColor,
    washGrain: settings.washGrain,
    uniforms: {
      u_spacing: spacing, u_lineWidth: lineWidth, u_angle: angle, u_curvature: curvature, u_waveLength: waveLength,
      u_followForm: followForm, u_crossThreshold: crossHatchThreshold, u_crossAngle: crossAngle,
      u_localContrast: contrast, u_stipple: stipple, u_printTexture: printTexture,
      u_ripple: ripple, u_rippleCenter: rippleCenter, u_minPeriod: minPeriodPx,
    },
    createSampler: ({ width, height }, { toned, soft }) => {
      const centerX = rippleCenter[0] * width;
      const centerY = rippleCenter[1] * height;

      return (x, y, index) => {
        const blurred = soft[index];
        const light = localContrast(toned[index], blurred, contrast);
        const formPhase = blurred * form;
        const formX = (soft[x + 0.5 < width ? index + 1 : index] - blurred) * form;
        const formY = (soft[y + 0.5 < height ? index + width : index] - blurred) * form;

        const [rx, ry] = ripple ? rotate(x, y, centerX, centerY) : [x, y];
        const [nextX, nextXY] = ripple ? rotate(x + 1, y, centerX, centerY) : [x + 1, y];
        const [nextYX, nextY] = ripple ? rotate(x, y + 1, centerX, centerY) : [x, y + 1];

        const phase = phaseAt(rx, ry, normal);
        const dx = phaseAt(nextX, nextXY, normal) - phase + formX;
        const dy = phaseAt(nextYX, nextY, normal) - phase + formY;
        let ink = lineCoverage(phase + formPhase, lineWidth * (1 - light) ** 1.25, dx, dy);
        let weight = patternWeight(minPeriodPx, dx, dy);

        if (light < crossHatchThreshold) {
          const shadow = clamp((crossHatchThreshold - light) / crossHatchThreshold);
          const gate = smoothstep(0, 0.15, shadow);
          const cross = phaseAt(rx, ry, crossNormal);
          const crossDx = phaseAt(nextX, nextXY, crossNormal) - cross + formX;
          const crossDy = phaseAt(nextYX, nextY, crossNormal) - cross + formY;
          const crossInk = lineCoverage(cross + formPhase + 0.25, 0.75 * lineWidth * shadow * gate, crossDx, crossDy);
          ink = over(ink, crossInk);
          weight = Math.min(weight, 1 - gate * (1 - patternWeight(minPeriodPx, crossDx, crossDy)));
        }

        if (stipple && light > 0.55 && light < 0.95) {
          const amount = smoothstep(0.55, 0.72, light) * (1 - smoothstep(0.78, 0.95, light));
          const cellX = Math.floor(x / dotSpacing);
          const cellY = Math.floor(y / dotSpacing);
          const dotX = (cellX + 0.5 + 0.24 * (hashCell(cellX, cellY) - 0.5)) * dotSpacing;
          const dotY = (cellY + 0.5 + 0.24 * (hashCell(cellX + 31, cellY + 17) - 0.5)) * dotSpacing;
          const distance = Math.sqrt((x - dotX) ** 2 + (y - dotY) ** 2);
          const radius = 0.95 * Math.sqrt(amount * stipple);
          const aa = 0.5 * clamp((Math.abs(x - dotX) + Math.abs(y - dotY)) / Math.max(distance, 0.00001), 1, Math.SQRT2);
          const dot = smoothstep(-radius - aa, -radius + aa, distance) - smoothstep(radius - aa, radius + aa, distance);
          ink = over(ink, dot);
        }

        if (printTexture) {
          const unevenInk = valueNoise(x / 37, y / 37) - 0.5;
          const grain = hashCell(Math.floor(x), Math.floor(y)) - 0.5;
          ink = clamp(ink * (1 + printTexture * (0.25 * unevenInk + 0.2 * grain)));
        }
        return { ink, weight };
      };
    },
  };
}

export const engraving: MethodDescriptor = {
  id: 'engraving', letter: 'E', title: 'Kobberstik', kind: 'canvas', available: true,
  description: 'Graverer med bølgede linjer, der følger motivets lys og form.',
  paramsKey: settings => lineParamsKey(settings, 'engraving'),
  // Linjeafstand og bølgelængde angives i CSS-px og skaleres med DPR (ens udtryk på alle skærme).
  renderToCanvas: (source, settings, width, dpr, mode) => {
    const s = settings.methods.engraving;
    const scaled = { ...s, spacing: s.spacing * dpr, waveLength: s.waveLength * dpr };
    return renderLines(source, settings, width, dpr, engravingPattern(scaled), mode);
  },
};
