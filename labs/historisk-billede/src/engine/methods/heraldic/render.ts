import { clamp } from '../../color';
import type { Rgb } from '../../color';
import { TINCTURES } from '../../line-settings';
import { sampleLut } from '../../palette';
import type { GlobalSettings, HeraldicSettings, Tincture } from '../../types';
import type { Analysis } from './analyze';
import type { PixelData } from './blend';
import { DARK_CHROMA, DARK_LIGHTNESS, NO_CLUSTER } from './labels';
import type { LabelMap } from './labels';
import { distanceSquared, open } from './morphology';
import { buildSpec, coverage, patternKind, patternWeight, stripes } from './patterns';
import type { PatternSpec } from './patterns';
import { resolveClusters } from './classify';

export interface HeraldicColors {
  ink: Rgb;
  paper: Rgb;
  /** Tone-LUT (metode C) til »natur« og tonefald. */
  tone: Uint8ClampedArray;
  /** Tinkturernes egne flade farver (til gitterfyld), allerede multiply-kompenseret. */
  fills: Record<Tincture, Rgb>;
}

const NATUR = TINCTURES.length;
const SORT = TINCTURES.indexOf('sort');
const MAGENTA: Rgb = [214, 0, 120];
// Tinkturens gråtone som fyld i et gitter (andel blæk).
const TONE_FILL: Record<Tincture, number> = { sølv: 0, guld: 0.2, rød: 0.4, blå: 0.4, sort: 0.75, grøn: 0.4, purpur: 0.4 };

const mix = (a: number, b: number, t: number): number => a + (b - a) * t;
const over = (a: number, b: number): number => a + b - a * b;

function blur3(source: Float32Array, width: number, height: number): Float32Array {
  const horizontal = new Float32Array(source.length);
  const result = new Float32Array(source.length);
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const i = y * width + x;
      horizontal[i] = (source[i - (x > 0 ? 1 : 0)] + 2 * source[i] + source[i + (x < width - 1 ? 1 : 0)]) / 4;
    }
  }
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const i = y * width + x;
      result[i] = (horizontal[i - (y > 0 ? width : 0)] + 2 * horizontal[i] + horizontal[i + (y < height - 1 ? width : 0)]) / 4;
    }
  }
  return result;
}

export interface HeraldicPlan {
  /** Kategori pr. pixel: 0..6 tinktur, 7 natur, 255 gennemsigtig. */
  category: Uint8Array;
  /** Soft blækdækning for linjeværk (tynde sorte streger). */
  lineInk: Float32Array;
  /** Konturdækning ved tinkturgrænser. */
  outline: Float32Array;
}

/** Sort-maske, morfologisk åbning (flader vs. linjeværk) og konturer — alt i output-pixels. */
export function planLayers(
  labels: LabelMap, analysis: Analysis, s: HeraldicSettings, dpr: number,
): HeraldicPlan {
  const { width, height, cluster, dark } = labels;
  const total = width * height;
  const resolved = resolveClusters(analysis, s);
  const clusterCategory = resolved.map(entry => entry.category === 'natur' ? NATUR : TINCTURES.indexOf(entry.category));
  const clusterDark = analysis.clusters.map(entry => entry.lab[0] < DARK_LIGHTNESS && Math.hypot(entry.lab[1], entry.lab[2]) < DARK_CHROMA);

  const category = new Uint8Array(total).fill(NO_CLUSTER);
  const black = new Uint8Array(total);
  for (let i = 0; i < total; i++) {
    const c = cluster[i];
    if (c === NO_CLUSTER) continue;
    const own = clusterCategory[c] ?? NATUR;
    category[i] = own;
    // Mørke neutrale pixels er sort — også når ingen sort klynge fandt plads (tynde streger).
    if (own === SORT || (dark[i] && !clusterDark[c])) black[i] = 1;
  }

  const solid = s.blackMode === 'dækkende' ? black : open(black, width, height, s.strokeRadius * dpr);
  const lineBinary = new Float32Array(total);
  const regions = category.slice();
  for (let i = 0; i < total; i++) {
    if (!black[i]) continue;
    if (solid[i]) {
      category[i] = SORT;
      regions[i] = SORT;
    } else {
      lineBinary[i] = 1;
      // Linjeværk er allerede blæk: ingen kontur langs det.
      regions[i] = NO_CLUSTER;
    }
  }
  const soft = blur3(lineBinary, width, height);
  const lineInk = new Float32Array(total);
  for (let i = 0; i < total; i++) lineInk[i] = Math.max(soft[i], lineBinary[i]);

  const outline = new Float32Array(total);
  const widthPx = s.outlineWidth * dpr;
  if (widthPx > 0) {
    const boundary = new Uint8Array(total);
    let any = false;
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const i = y * width + x;
        const own = regions[i];
        if (own === NO_CLUSTER) continue;
        const right = x + 1 < width ? regions[i + 1] : NO_CLUSTER;
        const below = y + 1 < height ? regions[i + width] : NO_CLUSTER;
        if (right !== NO_CLUSTER && right !== own) { boundary[i] = 1; boundary[i + 1] = 1; any = true; }
        if (below !== NO_CLUSTER && below !== own) { boundary[i] = 1; boundary[i + width] = 1; any = true; }
      }
    }
    if (any) {
      const distance = distanceSquared(boundary, width, height);
      for (let i = 0; i < total; i++) outline[i] = clamp(widthPx / 2 - Math.sqrt(distance[i]));
    }
  }
  return { category, lineInk, outline };
}

/** Farvelægger pixels på stedet (RGB erstattes; alpha ganges med opaciteten). */
export function renderHeraldicPixels(
  pixels: PixelData, analysis: Analysis, labels: LabelMap, s: HeraldicSettings, dpr: number,
  colors: HeraldicColors, { opacity, inkIntensity }: Pick<GlobalSettings, 'opacity' | 'inkIntensity'>,
  overlay = false, plan: HeraldicPlan = planLayers(labels, analysis, s, dpr),
): void {
  const { data, width, height } = pixels;
  const { category, lineInk, outline } = plan;
  const resolved = resolveClusters(analysis, s);
  const specs: PatternSpec[] = TINCTURES.map(tincture => buildSpec(patternKind(tincture, s), s, dpr));
  const weights = specs.map(spec => patternWeight(spec, width, s.minPeriodPx));
  const { ink, paper } = colors;
  const inkAt = (t: number, base: Rgb, channel: number) => mix(base[channel], ink[channel], clamp(t * inkIntensity));
  const stripePeriod = 6 * dpr;
  const out: [number, number, number] = [0, 0, 0];

  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const i = y * width + x;
      const o = i * 4;
      const cat = category[i];
      if (cat === NO_CLUSTER || !data[o + 3]) continue;
      const px = x + 0.5;
      const py = y + 0.5;
      let solidInk = over(lineInk[i], outline[i]);

      if (cat === NATUR) {
        const luma = (0.2126 * data[o] + 0.7152 * data[o + 1] + 0.0722 * data[o + 2]) / 255;
        for (let c = 0; c < 3; c++) out[c] = mix(sampleLut(colors.tone, luma, c), ink[c], clamp(solidInk * inkIntensity));
      } else {
        const tincture = TINCTURES[cat];
        const spec = specs[cat];
        const weight = weights[cat];
        let pattern = spec.kind === 'none' ? 0 : coverage(spec, px, py);
        const info = resolved[labels.cluster[i]];
        if (info && !labels.blend[i] && s.preserveShading > 0 && spec.kind !== 'solid') {
          const centroid = info.lab[0];
          const delta = centroid - labels.lightness[i] / 255;
          if (delta > 0.04) {
            solidInk = over(solidInk, clamp(s.preserveShading * 3.33 * (delta - 0.04) / Math.max(centroid, 0.25)));
          } else if (delta < -0.04) {
            pattern *= 1 - clamp(s.preserveShading * 2 * (-delta - 0.04) / (1 - centroid + 0.15));
          }
        }
        const lattice = spec.kind === 'lattice' && spec.fill !== 'paper';
        const base: Rgb = !lattice ? paper
          : spec.fill === 'tincture'
            ? colors.fills[tincture]
            : [mix(paper[0], ink[0], TONE_FILL[tincture]), mix(paper[1], ink[1], TONE_FILL[tincture]), mix(paper[2], ink[2], TONE_FILL[tincture])];
        const flatInk = lattice ? 0.2 : spec.tone;
        for (let c = 0; c < 3; c++) {
          const pattern_c = inkAt(pattern, base, c);
          const flat = inkAt(flatInk, lattice ? base : paper, c);
          const value = weight >= 1 ? pattern_c : flat + weight * (pattern_c - flat);
          out[c] = mix(value, ink[c], clamp(solidInk * inkIntensity));
        }
      }

      if (overlay && resolved[labels.cluster[i]]?.uncertain) {
        const stripe = stripes(px, py, stripePeriod);
        const strength = 0.12 + 0.6 * stripe;
        for (let c = 0; c < 3; c++) out[c] = mix(out[c], MAGENTA[c], strength);
      }
      data[o] = out[0];
      data[o + 1] = out[1];
      data[o + 2] = out[2];
      data[o + 3] *= opacity;
    }
  }
}
