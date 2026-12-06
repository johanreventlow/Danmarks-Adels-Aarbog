import { clamp, oklabToOklch } from '../../color';
import type { Oklab } from '../../color';
import type { HeraldicSettings, TinctureChoice } from '../../types';
import type { Analysis } from './analyze';

export interface Candidate {
  category: TinctureChoice;
  confidence: number;
}

export interface Classification {
  best: Candidate;
  second: Candidate;
}

export const ACHROMATIC_CHROMA = 0.045;

// Hue-intervaller i OKLCh (grader): centrum og halv bredde. Rød løber om 0°: 345–45.
const HUES = {
  rød: { center: 15, half: 30, lightness: [0.3, 0.9] },
  guld: { center: 90, half: 20, lightness: [0.6, 1.2] },
  grøn: { center: 150, half: 25, lightness: [0.25, 0.9] },
  blå: { center: 245, half: 30, lightness: [0.25, 0.85] },
  purpur: { center: 317.5, half: 27.5, lightness: [0.2, 0.85] },
} as const;

const hueDistance = (a: number, b: number): number => {
  const d = Math.abs(a - b) % 360;
  return d > 180 ? 360 - d : d;
};

// Tillid vokser fra 0,5 ved grænsen til 1 en smule inde i intervallet (og falder uden for).
const ramp = (margin: number, scale: number): number => clamp(0.5 + margin / scale);

/** Klassificerer en klyngecentroid til en heraldisk tinktur (eller »natur«) med tillid 0..1. */
export function classify(lab: Oklab): Classification {
  const [lightness, chroma, hue] = oklabToOklch(lab);
  const candidates: Candidate[] = [];

  const achromatic = ramp(ACHROMATIC_CHROMA - chroma, 0.03);
  candidates.push({ category: 'sølv', confidence: Math.min(achromatic, ramp(lightness - 0.72, 0.12)) });
  // Sort (sabel) tegnes i digitale våbner ofte som mørkegrå (#333–#4a4a4a, OKLab L ≈ 0,32–0,42), så de sorte
  // konturer og indre detaljer kan ses. Al mørk, farveløs grå er derfor sort; tilliden er 0,5 ved L = 0,46.
  // Mellemgrå (L ≈ 0,5–0,7) forbliver usikker: den kan lige så vel være skygget sølv.
  candidates.push({ category: 'sort', confidence: Math.min(achromatic, ramp(0.46 - lightness, 0.1)) });

  const chromatic = ramp(chroma - ACHROMATIC_CHROMA, 0.06);
  for (const [category, { center, half, lightness: [low, high] }] of Object.entries(HUES)) {
    const hueConfidence = ramp(half - hueDistance(hue, center), 16);
    const lightnessConfidence = ramp(Math.min(lightness - low, high - lightness), 0.08);
    candidates.push({
      category: category as TinctureChoice,
      confidence: Math.min(hueConfidence, lightnessConfidence, chromatic),
    });
  }

  // Natur/ukendt: hudfarver og beige (lys, svag mætning) samt brune og mørkegule toner.
  const warm = ramp(Math.min(hue - 20, 100 - hue), 15);
  const skin = Math.min(
    warm, ramp(Math.min(chroma - ACHROMATIC_CHROMA, 0.13 - chroma), 0.02), ramp(Math.min(lightness - 0.55, 0.93 - lightness), 0.06),
  );
  const brown = Math.min(warm, ramp(Math.min(chroma - 0.03, 0.14 - chroma), 0.02), ramp(0.55 - lightness, 0.08));
  candidates.push({ category: 'natur', confidence: Math.max(skin, brown) });

  candidates.sort((a, b) => b.confidence - a.confidence);
  return { best: candidates[0], second: candidates[1] };
}

/** Usikker: lav tillid, eller to næsten lige gode kandidater. */
export function isUncertain({ best, second }: Classification, threshold: number): boolean {
  return best.confidence < threshold || (second.confidence >= 0.3 && best.confidence - second.confidence < 0.12);
}

export interface ResolvedCluster {
  hex: string;
  share: number;
  lab: Oklab;
  auto: Classification;
  uncertain: boolean;
  overridden: boolean;
  /** Den kategori, der faktisk gengives: overstyring > sikker automatik > natur (tone). */
  category: TinctureChoice;
}

export function resolveClusters(
  analysis: Analysis, { overrides, uncertaintyThreshold }: Pick<HeraldicSettings, 'overrides' | 'uncertaintyThreshold'>,
): ResolvedCluster[] {
  return analysis.clusters.map(cluster => {
    const auto = classify(cluster.lab);
    const override = overrides[cluster.hex];
    const uncertain = override === undefined && isUncertain(auto, uncertaintyThreshold);
    return {
      hex: cluster.hex, share: cluster.share, lab: cluster.lab, auto, uncertain, overridden: override !== undefined,
      // Usikre områder vises som tone (ikke et gætte-mønster), til de overstyres.
      category: override ?? (uncertain ? 'natur' : auto.best.category),
    };
  });
}
