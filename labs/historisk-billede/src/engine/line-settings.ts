import type { EngravingSettings, HatchSettings } from './types';

export type NumericField<T> = [key: keyof T, title: string, min: number, max: number, step?: number];

// Tonefaldstærsklen er i skærmens fysiske pixels (det er dem, moiré opstår i); linjeafstand og
// bølgelængde er i CSS-px og ganges med devicePixelRatio ved rendering.
const minPeriod = ['minPeriodPx', 'Minimum linjeafstand før tonefald (fysiske px)', 1, 16, 0.1] as const;

export const hatchFields: NumericField<Omit<HatchSettings, 'thresholds'>>[] = [
  ['spacing', 'Linjeafstand (CSS-px)', 1.5, 12, 0.1],
  ['lineWidth', 'Maksimal stregtykkelse', 0.1, 0.9],
  ['angle', 'Vinkel (°)', -180, 180, 1],
  ['layers', 'Antal lag', 1, 4, 1],
  ['layerAngleStep', 'Vinkel mellem lag (°)', 0, 180, 1],
  ['jitter', 'Uregelmæssighed', 0, 1],
  ['edgeStrength', 'Konturforstærkning', 0, 1],
  [...minPeriod],
];

export const engravingFields: NumericField<Omit<EngravingSettings, 'rippleCenter'>>[] = [
  ['spacing', 'Linjeafstand (CSS-px)', 1.5, 10, 0.1],
  ['lineWidth', 'Maksimal stregtykkelse', 0.2, 1],
  ['angle', 'Vinkel (°)', -180, 180, 1],
  ['curvature', 'Linjernes krumning', 0, 1],
  ['waveLength', 'Bølgelængde (CSS-px)', 8, 240, 1],
  ['followForm', 'Følg motivets form', 0, 1],
  ['crossHatchThreshold', 'Lysstyrketærskel for krydslaget', 0, 1],
  ['crossAngle', 'Krydslagets vinkel (°)', 0, 180, 1],
  ['edgeStrength', 'Konturforstærkning', 0, 1],
  ['localContrast', 'Lokal kontrast', 0, 1],
  ['stipple', 'Prikgravering', 0, 1],
  ['printTexture', 'Trykstruktur', 0, 1],
  ['ripple', 'Radial bølgning', 0, 1],
  [...minPeriod],
];

export const defaultHatch: HatchSettings = {
  spacing: 3, lineWidth: 0.55, angle: 45, layers: 3, layerAngleStep: 90,
  thresholds: [0.75, 0.5, 0.28], jitter: 0.15, edgeStrength: 0.5, minPeriodPx: 2,
};

export const defaultEngraving: EngravingSettings = {
  spacing: 2.5, lineWidth: 0.85, angle: 30, curvature: 0.35, waveLength: 60, followForm: 0.6,
  crossHatchThreshold: 0.3, crossAngle: 60, edgeStrength: 0.45, localContrast: 0.35,
  stipple: 0.15, printTexture: 0.2, rippleCenter: [0.5, 0.5], ripple: 0, minPeriodPx: 2,
};
