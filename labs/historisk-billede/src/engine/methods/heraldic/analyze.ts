import { clamp, linearToSrgb, oklabToLinearRgb, rgbToHex } from '../../color';
import type { Oklab } from '../../color';
import { getPixels } from '../../source';
import type { SourceImage } from '../../types';
import { findBlend, labInto } from './blend';
import type { Blend, PixelData } from './blend';

export interface Cluster {
  lab: Oklab;
  /** Centroid som #rrggbb — stabil nøgle til manuelle overstyringer. */
  hex: string;
  /** Andel af de dækkende pixels (0..1). */
  share: number;
}

export interface Analysis {
  clusters: Cluster[];
  width: number;
  height: number;
}

export const ANALYSIS_LONG_SIDE = 512;
export const MAX_CLUSTERS = 12;
export const MERGE_DISTANCE = 0.04;
export const MIN_SHARE = 0.003;
const SAMPLE_LIMIT = 30000;

export function labToHex([l, a, b]: Oklab): string {
  const [r, g, bl] = oklabToLinearRgb([l, a, b]);
  return rgbToHex([linearToSrgb(clamp(r)) * 255, linearToSrgb(clamp(g)) * 255, linearToSrgb(clamp(bl)) * 255]);
}

function mulberry32(seed: number) {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = state;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const distance2 = (points: Float32Array, i: number, centers: Float64Array, c: number): number => {
  const dl = points[i * 3] - centers[c * 3];
  const da = points[i * 3 + 1] - centers[c * 3 + 1];
  const db = points[i * 3 + 2] - centers[c * 3 + 2];
  return dl * dl + da * da + db * db;
};

/** Deterministisk k-means (k-means++ med fast frø) i OKLab. Returnerer centre og tildeling. */
function kmeans(points: Float32Array, count: number, k: number) {
  const random = mulberry32(0x5eed1234);
  const centers = new Float64Array(k * 3);
  const nearest = new Float64Array(count).fill(Infinity);
  let used = 0;
  let first = Math.floor(random() * count);
  for (; used < k; used++) {
    for (let j = 0; j < 3; j++) centers[used * 3 + j] = points[first * 3 + j];
    let total = 0;
    for (let i = 0; i < count; i++) {
      nearest[i] = Math.min(nearest[i], distance2(points, i, centers, used));
      total += nearest[i];
    }
    // Færre forskellige farver end k: stop, i stedet for at vælge dubletter.
    if (total < 1e-9) {
      used++;
      break;
    }
    let target = random() * total;
    first = count - 1;
    for (let i = 0; i < count; i++) {
      target -= nearest[i];
      if (target <= 0) {
        first = i;
        break;
      }
    }
  }
  const assign = new Int32Array(count);
  for (let iteration = 0; iteration < 16; iteration++) {
    let changed = 0;
    const sums = new Float64Array(used * 3);
    const sizes = new Float64Array(used);
    for (let i = 0; i < count; i++) {
      let best = 0;
      let bestDistance = Infinity;
      for (let c = 0; c < used; c++) {
        const d = distance2(points, i, centers, c);
        if (d < bestDistance) {
          bestDistance = d;
          best = c;
        }
      }
      if (assign[i] !== best || iteration === 0) changed++;
      assign[i] = best;
      sizes[best]++;
      for (let j = 0; j < 3; j++) sums[best * 3 + j] += points[i * 3 + j];
    }
    for (let c = 0; c < used; c++) {
      if (!sizes[c]) continue;
      for (let j = 0; j < 3; j++) centers[c * 3 + j] = sums[c * 3 + j] / sizes[c];
    }
    if (!changed) break;
  }
  return { centers, assign, used };
}

interface Group {
  lab: [number, number, number];
  size: number;
}

function mergeClose(groups: Group[]): Group[] {
  const list = groups.slice();
  for (;;) {
    let best = Infinity;
    let pair: [number, number] | undefined;
    for (let i = 0; i < list.length; i++) {
      for (let j = i + 1; j < list.length; j++) {
        const d = Math.hypot(list[i].lab[0] - list[j].lab[0], list[i].lab[1] - list[j].lab[1], list[i].lab[2] - list[j].lab[2]);
        if (d < best) {
          best = d;
          pair = [i, j];
        }
      }
    }
    if (!pair || best >= MERGE_DISTANCE) return list;
    const [i, j] = pair;
    const total = list[i].size + list[j].size;
    for (let c = 0; c < 3; c++) {
      list[i].lab[c] = (list[i].lab[c] * list[i].size + list[j].lab[c] * list[j].size) / total;
    }
    list[i].size = total;
    list.splice(j, 1);
  }
}

/**
 * Klyngedannelse i OKLab for ét (nedskaleret) billede. Kun pixels med alpha > 0,5 deltager, og
 * antialiaserede overgangspixels (blandinger af to naboer) holdes ude, så de ikke danner falske
 * klynger. Resultatet afhænger kun af kildens pixels — ikke af mønsterindstillinger.
 */
export function analyzePixels({ data, width, height }: PixelData, maxClusters = MAX_CLUSTERS): Analysis {
  const total = width * height;
  const lab = new Float64Array(total * 3);
  const opaque = new Uint8Array(total);
  let opaqueCount = 0;
  const one = new Float64Array(3);
  for (let i = 0; i < total; i++) {
    if (data[i * 4 + 3] <= 127) continue;
    opaque[i] = 1;
    opaqueCount++;
    labInto(data, i, one, 0);
    lab.set(one, i * 3);
  }
  if (!opaqueCount) return { clusters: [], width, height };

  const read = (pixel: number, buf: Float64Array, off: number) => {
    if (!opaque[pixel]) return false;
    buf[off] = lab[pixel * 3];
    buf[off + 1] = lab[pixel * 3 + 1];
    buf[off + 2] = lab[pixel * 3 + 2];
    return true;
  };
  const flat: number[] = [];
  const blend: Blend = { a: 0, b: 0, t: 0, d: 0 };
  const scratch = new Float64Array(9);
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const i = y * width + x;
      if (opaque[i] && !findBlend(read, width, height, x, y, blend, scratch)) flat.push(i);
    }
  }
  // Næsten alt er overgange (fx meget blødt billede): brug så alle dækkende pixels.
  if (flat.length < opaqueCount * 0.05) {
    flat.length = 0;
    for (let i = 0; i < total; i++) if (opaque[i]) flat.push(i);
  }
  const stride = Math.max(1, Math.ceil(flat.length / SAMPLE_LIMIT));
  const count = Math.ceil(flat.length / stride);
  const points = new Float32Array(count * 3);
  for (let s = 0; s < count; s++) {
    const i = flat[s * stride];
    points.set([lab[i * 3], lab[i * 3 + 1], lab[i * 3 + 2]], s * 3);
  }

  const { centers, assign, used } = kmeans(points, count, Math.min(maxClusters, count));
  const sizes = new Float64Array(used);
  for (let s = 0; s < count; s++) sizes[assign[s]]++;
  let groups: Group[] = [];
  for (let c = 0; c < used; c++) {
    if (sizes[c]) groups.push({ lab: [centers[c * 3], centers[c * 3 + 1], centers[c * 3 + 2]], size: sizes[c] });
  }
  groups = mergeClose(groups);
  const kept = groups.filter(group => group.size >= count * MIN_SHARE);
  if (kept.length) groups = kept;
  else groups = [groups.reduce((a, b) => (b.size > a.size ? b : a))];

  // Alle dækkende pixels (også overgange) tildeles nærmeste klynge for andelene.
  const flatCenters = new Float64Array(groups.length * 3);
  groups.forEach((group, c) => flatCenters.set(group.lab, c * 3));
  const shares = new Float64Array(groups.length);
  for (let i = 0; i < total; i++) {
    if (!opaque[i]) continue;
    let best = 0;
    let bestDistance = Infinity;
    for (let c = 0; c < groups.length; c++) {
      const dl = lab[i * 3] - flatCenters[c * 3];
      const da = lab[i * 3 + 1] - flatCenters[c * 3 + 1];
      const db = lab[i * 3 + 2] - flatCenters[c * 3 + 2];
      const d = dl * dl + da * da + db * db;
      if (d < bestDistance) {
        bestDistance = d;
        best = c;
      }
    }
    shares[best]++;
  }
  const seen = new Set<string>();
  const clusters: Cluster[] = [];
  groups.forEach((group, c) => {
    const centroid: Oklab = [group.lab[0], group.lab[1], group.lab[2]];
    const hex = labToHex(centroid);
    if (seen.has(hex)) return;
    seen.add(hex);
    clusters.push({ lab: centroid, hex, share: shares[c] / opaqueCount });
  });
  clusters.sort((a, b) => b.share - a.share);
  return { clusters, width, height };
}

// --- Cache pr. kildebillede (uafhængig af mønsterparametre) ---

const cache = new Map<string, Promise<Analysis>>();
const CACHE_LIMIT = 8;

export function clearAnalysisCache(): void {
  cache.clear();
}

export function getAnalysis(source: SourceImage): Promise<Analysis> {
  let entry = cache.get(source.key);
  if (!entry) {
    // Nedskalér til ca. 512 px på den lange side, men opskalér aldrig.
    const long = Math.max(source.width, source.height);
    const scale = Math.min(1, ANALYSIS_LONG_SIDE / long);
    const width = Math.max(1, Math.round(source.width * scale));
    entry = getPixels(source, width, 1).then(pixels => analyzePixels(pixels));
    cache.set(source.key, entry);
    entry.catch(() => cache.delete(source.key));
    while (cache.size > CACHE_LIMIT) {
      const oldest = cache.keys().next();
      if (oldest.done) break;
      cache.delete(oldest.value);
    }
  }
  return entry;
}
