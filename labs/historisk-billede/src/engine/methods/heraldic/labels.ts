import { linearRgbToOklab, srgbToLinear } from '../../color';
import type { Analysis } from './analyze';
import { findBlend, labInto } from './blend';
import type { Blend, PixelData } from './blend';

export const NO_CLUSTER = 255;

export interface LabelMap {
  width: number;
  height: number;
  /** Nærmeste klynge pr. pixel (efter blandingspixel-snapping og støjfilter). 255 = gennemsigtig. */
  cluster: Uint8Array;
  /** 1 = antialiaseret overgangspixel. */
  blend: Uint8Array;
  /** 1 = mørk, neutral pixel (kandidat til sort streg/flade) uanset klyngerne. */
  dark: Uint8Array;
  /** OKLab-lyshed ×255. */
  lightness: Uint8Array;
}

export const DARK_LIGHTNESS = 0.28;
export const DARK_CHROMA = 0.06;
const LINEAR = Float32Array.from({ length: 256 }, (_, i) => srgbToLinear(i / 255));
const UNSET = 254;

/**
 * Etiketkort i output-opløsning. Afhænger kun af kildepixels og klyngecentre — ikke af
 * overstyringer eller mønsterparametre, så det kan caches pr. billede og størrelse.
 */
export function labelPixels({ data, width, height }: PixelData, analysis: Analysis): LabelMap {
  const total = width * height;
  const cluster = new Uint8Array(total).fill(NO_CLUSTER);
  const dark = new Uint8Array(total);
  const lightness = new Uint8Array(total);
  const blend = new Uint8Array(total);
  const { clusters } = analysis;
  const centers = new Float64Array(Math.max(1, clusters.length) * 3);
  clusters.forEach((entry, c) => centers.set(entry.lab, c * 3));

  // 7 bit pr. kanal; opslagsværdien beregnes ved første brug af hver farvespand.
  const memoCluster = new Uint8Array(1 << 21).fill(UNSET);
  const memoLight = new Uint8Array(1 << 21);
  const memoDark = new Uint8Array(1 << 21);
  for (let i = 0; i < total; i++) {
    const o = i * 4;
    if (!data[o + 3]) continue;
    const key = ((data[o] >> 1) << 14) | ((data[o + 1] >> 1) << 7) | (data[o + 2] >> 1);
    if (memoCluster[key] === UNSET) {
      const [l, a, b] = linearRgbToOklab([
        LINEAR[Math.min(255, (data[o] & 254) + 1)], LINEAR[Math.min(255, (data[o + 1] & 254) + 1)],
        LINEAR[Math.min(255, (data[o + 2] & 254) + 1)],
      ]);
      let best = 0;
      let bestDistance = Infinity;
      for (let c = 0; c < clusters.length; c++) {
        const d = (l - centers[c * 3]) ** 2 + (a - centers[c * 3 + 1]) ** 2 + (b - centers[c * 3 + 2]) ** 2;
        if (d < bestDistance) {
          bestDistance = d;
          best = c;
        }
      }
      memoCluster[key] = best;
      memoLight[key] = Math.round(Math.min(1, Math.max(0, l)) * 255);
      memoDark[key] = l < DARK_LIGHTNESS && Math.hypot(a, b) < DARK_CHROMA ? 1 : 0;
    }
    cluster[i] = memoCluster[key];
    lightness[i] = memoLight[key];
    dark[i] = memoDark[key];
  }

  // Blandingspixel: antialiaserede overgange lægges til den nærmeste side i stedet for en tredje klynge.
  const read = (pixel: number, buf: Float64Array, off: number) => {
    if (!data[pixel * 4 + 3]) return false;
    labInto(data, pixel, buf, off);
    return true;
  };
  const snapped = cluster.slice();
  const found: Blend = { a: 0, b: 0, t: 0, d: 0 };
  const scratch = new Float64Array(9);
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const i = y * width + x;
      const own = cluster[i];
      if (own === NO_CLUSTER) continue;
      let near = false;
      for (let r = 1; r <= 2 && !near; r++) {
        near = (x >= r && cluster[i - r] !== own) || (x + r < width && cluster[i + r] !== own)
          || (y >= r && cluster[i - r * width] !== own) || (y + r < height && cluster[i + r * width] !== own);
      }
      if (!near || !findBlend(read, width, height, x, y, found, scratch)) continue;
      blend[i] = 1;
      const side = found.t < 0.5 ? cluster[found.a] : cluster[found.b];
      if (side !== NO_CLUSTER) snapped[i] = side;
    }
  }

  // 3×3-modusfilter mod enkeltpixel-støj. Pixels med mindst tre ens naboer (inkl. sig selv)
  // røres ikke, så 1 px brede streger overlever.
  const result = snapped.slice();
  const counts = new Uint8Array(256);
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const i = y * width + x;
      const own = snapped[i];
      if (own === NO_CLUSTER) continue;
      counts.fill(0);
      let majority = own;
      let top = 0;
      for (let dy = -1; dy <= 1; dy++) {
        const yy = y + dy;
        if (yy < 0 || yy >= height) continue;
        for (let dx = -1; dx <= 1; dx++) {
          const xx = x + dx;
          if (xx < 0 || xx >= width) continue;
          const label = snapped[yy * width + xx];
          if (label === NO_CLUSTER) continue;
          if (++counts[label] > top) {
            top = counts[label];
            majority = label;
          }
        }
      }
      if (counts[own] <= 2 && top >= 5) result[i] = majority;
    }
  }
  return { width, height, cluster: result, blend, dark, lightness };
}
