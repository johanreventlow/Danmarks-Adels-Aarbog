import { clamp } from './color';
import { pixelLuminance } from './source';
import { applyTone } from './tone';
import type { ToneSettings } from './tone';

export function gaussianBlur(input: Float32Array, width: number, height: number, radiusPx: number): Float32Array {
  if (radiusPx <= 0) return input.slice();
  const radius = Math.ceil(radiusPx);
  const sigma = radiusPx / 3;
  const weights = new Float64Array(radius + 1);
  weights[0] = 1;
  let sum = 1;
  for (let k = 1; k <= radius; k++) {
    weights[k] = Math.exp(-(k * k) / (2 * sigma * sigma));
    sum += 2 * weights[k];
  }
  for (let k = 0; k <= radius; k++) weights[k] /= sum;

  const horizontal = new Float32Array(input.length);
  const result = new Float32Array(input.length);
  for (let y = 0; y < height; y++) {
    const row = y * width;
    for (let x = 0; x < width; x++) {
      let value = input[row + x] * weights[0];
      if (x >= radius && x < width - radius) {
        for (let k = 1; k <= radius; k++) value += (input[row + x - k] + input[row + x + k]) * weights[k];
      } else {
        for (let k = 1; k <= radius; k++) {
          value += (input[row + Math.max(0, x - k)] + input[row + Math.min(width - 1, x + k)]) * weights[k];
        }
      }
      horizontal[row + x] = value;
    }
  }
  // Nabopar ligger sammenhængende i x-retningen, også ved klampede billedkanter.
  const rowOffsets = new Int32Array(radius + 1);
  const nextOffsets = new Int32Array(radius + 1);
  for (let y = 0; y < height; y++) {
    const row = y * width;
    for (let k = 1; k <= radius; k++) {
      rowOffsets[k] = Math.max(0, y - k) * width;
      nextOffsets[k] = Math.min(height - 1, y + k) * width;
    }
    for (let x = 0; x < width; x++) {
      let value = horizontal[row + x] * weights[0];
      for (let k = 1; k <= radius; k++) value += (horizontal[rowOffsets[k] + x] + horizontal[nextOffsets[k] + x]) * weights[k];
      result[row + x] = value;
    }
  }
  return result;
}

export function sobel(input: Float32Array, width: number, height: number): Float32Array {
  const result = new Float32Array(input.length);
  for (let y = 0; y < height; y++) {
    const above = Math.max(0, y - 1) * width;
    const row = y * width;
    const below = Math.min(height - 1, y + 1) * width;
    for (let x = 0; x < width; x++) {
      const left = Math.max(0, x - 1);
      const right = Math.min(width - 1, x + 1);
      const gx = input[above + right] - input[above + left]
        + 2 * (input[row + right] - input[row + left]) + input[below + right] - input[below + left];
      const gy = input[below + left] - input[above + left]
        + 2 * (input[below + x] - input[above + x]) + input[below + right] - input[above + right];
      result[row + x] = clamp(Math.sqrt(gx * gx + gy * gy) / 4);
    }
  }
  return result;
}

export const localContrast = (luma: number, soft: number, strength: number): number =>
  clamp(luma + strength * (luma - soft));

export function prefilter({ data, width, height }: ImageData, tone: ToneSettings, formRadiusPx: number) {
  const luma = new Float32Array(width * height);
  const toned = new Float32Array(luma.length);
  for (let i = 0; i < luma.length; i++) {
    luma[i] = data[i * 4 + 3] ? pixelLuminance(data, i * 4) : 1;
    toned[i] = applyTone(luma[i], tone);
  }
  // En standardafvigelse på én pixel dæmper pixelstøj før Sobel.
  const edges = sobel(gaussianBlur(toned, width, height, 3), width, height);
  const soft = formRadiusPx > 0 ? gaussianBlur(toned, width, height, formRadiusPx) : toned;
  return { luma, toned, soft, edges };
}

export type LineChannels = ReturnType<typeof prefilter>;
