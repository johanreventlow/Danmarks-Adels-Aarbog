import { clamp } from '../color';

export const TAU = 2 * Math.PI;
export const fract = (value: number): number => value - Math.floor(value);

export function smoothstep(low: number, high: number, value: number): number {
  const t = clamp((value - low) / (high - low));
  return t * t * (3 - 2 * t);
}

export function direction(degrees: number): readonly [number, number] {
  const radians = (degrees % 360) * Math.PI / 180;
  return [Math.sin(radians), -Math.cos(radians)];
}

// Analytisk dækning omkring begge stregkanter. De to bidrag udligner
// hinanden ved bredde nul. En nabostreg kan lande i samme pixelfodaftryk.
export function lineCoverage(phase: number, width: number, dx: number, dy: number): number {
  const distance = Math.abs(fract(phase) - 0.5);
  const halfWidth = 0.5 * width;
  const aa = clamp(0.5 * (Math.abs(dx) + Math.abs(dy)), 0.00001, 0.5);
  const at = (d: number) => smoothstep(-halfWidth - aa, -halfWidth + aa, d)
    - smoothstep(halfWidth - aa, halfWidth + aa, d);
  return clamp(at(distance) + at(1 - distance));
}

export function patternWeight(minPeriod: number, dx: number, dy: number): number {
  return smoothstep(minPeriod, minPeriod + 1, 1 / Math.max(0.00001, Math.sqrt(dx * dx + dy * dy)));
}

export const over = (a: number, b: number): number => a + b - a * b;

// Små heltalsberegninger giver samme hash i JS og highp GLSL.
export function hashCell(x: number, y: number): number {
  const a = x - 251 * Math.floor(x / 251);
  const b = y - 251 * Math.floor(y / 251);
  return ((a * a + b * b + 37 * a * b + 17 * a + 71 * b) % 251) / 250;
}

export function valueNoise(x: number, y: number): number {
  const ix = Math.floor(x);
  const iy = Math.floor(y);
  const fx = smoothstep(0, 1, x - ix);
  const fy = smoothstep(0, 1, y - iy);
  const a = hashCell(ix, iy);
  const b = hashCell(ix, iy + 1);
  const top = a + fx * (hashCell(ix + 1, iy) - a);
  const bottom = b + fx * (hashCell(ix + 1, iy + 1) - b);
  return top + fy * (bottom - top);
}
