import { smoothstep } from '../line-math';
import { sizeWeight } from '../line-renderer';
import type { HeraldicSettings, Tincture } from '../../types';

export type PatternKind = 'none' | 'solid' | 'dots' | 'vertical' | 'horizontal' | 'cross' | 'diagDown' | 'diagUp' | 'lattice';
export type FillKind = HeraldicSettings['latticeFill'];

/** Mønster for én tinktur, med alle længder i output-pixels. */
export interface PatternSpec {
  kind: PatternKind;
  /** Periode (vinkelret afstand mellem linjer) i output-px; bruges til tonefald. */
  period: number;
  lineWidth: number;
  dotRadius: number;
  tone: number;
  /** Kun gitter: hvad der står inde i rhomberne. */
  fill: FillKind;
  angle: number;
  cell: number;
  latticeLine: number;
  /** Tonefald efter størrelse (Petra Sancta); gitteret bruger kun minimumsperioden. */
  sized: boolean;
}

// Faste »tryktoner« (andel blæk) pr. mønster, når mønstret fades til flad tone ved små størrelser.
const TONE: Record<PatternKind, number> = {
  none: 0, solid: 1, dots: 0.18, vertical: 0.4, horizontal: 0.4, cross: 0.65, diagDown: 0.4, diagUp: 0.4, lattice: 0.3,
};

const STANDARD: Record<Tincture, PatternKind> = {
  sølv: 'none', guld: 'dots', rød: 'vertical', blå: 'horizontal', sort: 'cross', grøn: 'diagDown', purpur: 'diagUp',
};

/** Hvilket mønster en tinktur får — Petra Sancta, diamantgitter eller en pr.-tinktur-overstyring. */
export function patternKind(tincture: Tincture, s: Pick<HeraldicSettings,
  'patternSet' | 'blackMode' | 'latticeApplyTo' | 'patternOverrides'>): PatternKind {
  const choice = s.patternOverrides[tincture] ?? 'standard';
  if (choice === 'ingen') return 'none';
  if (choice === 'dækkende') return 'solid';
  if (choice === 'diamantgitter') return 'lattice';
  if (tincture === 'sølv') return 'none';
  if (s.patternSet === 'diamantgitter' && s.latticeApplyTo.includes(tincture)) return 'lattice';
  if (tincture === 'sort') return s.blackMode === 'dækkende' ? 'solid' : 'cross';
  return STANDARD[tincture];
}

/** `s` er i CSS-px; `dpr` skalerer til output-pixels. */
export function buildSpec(kind: PatternKind, s: HeraldicSettings, dpr: number): PatternSpec {
  const spacing = Math.max(1, s.spacing * dpr);
  const angle = s.latticeAngle * Math.PI / 180;
  const cell = Math.max(2, s.latticeCell * dpr);
  return {
    kind, tone: TONE[kind], fill: s.latticeFill, angle, cell,
    latticeLine: s.latticeLineWidth * dpr,
    // Perpendikulær afstand mellem gitterlinjerne i én familie.
    period: kind === 'lattice' ? cell * Math.cos(angle) : spacing,
    lineWidth: s.lineWidth, dotRadius: s.dotRadius,
    sized: kind !== 'lattice',
  };
}

/** Vægt 0..1 for mønster (1) mod flad tone (0). */
export function patternWeight(spec: PatternSpec, widthPx: number, minPeriodPx: number): number {
  if (spec.kind === 'none' || spec.kind === 'solid') return 1;
  const minimum = smoothstep(minPeriodPx, minPeriodPx + 1, spec.period);
  return spec.sized ? minimum * sizeWeight(widthPx, spec.period) : minimum;
}

// Kantdækning ud fra signeret afstand (positiv indeni) — ca. 1 px blød overgang.
const edge = (inside: number): number => smoothstep(-0.5, 0.5, inside);
const mod = (value: number, period: number): number => value - period * Math.floor(value / period);
const over = (a: number, b: number): number => a + b - a * b;

function line(position: number, period: number, width: number): number {
  return edge(width / 2 - Math.abs(mod(position, period) - period / 2));
}

function latticeLine(position: number, period: number, width: number): number {
  const m = mod(position, period);
  return edge(width / 2 - Math.min(m, period - m));
}

const SQRT1_2 = Math.SQRT1_2;

/**
 * Blækdækning 0..1 i pixelcentret (x, y) — forankret til globale koordinater, så mønstret flugter
 * på tværs af felter. Retninger er set fra beskueren med y nedad: grøn har x − y konstant
 * (øverst venstre mod nederst højre), purpur x + y konstant.
 */
export function coverage(spec: PatternSpec, x: number, y: number): number {
  const p = spec.period;
  switch (spec.kind) {
    case 'none': return 0;
    case 'solid': return 1;
    case 'dots': {
      const dx = mod(x, p) - p / 2;
      const dy = mod(y, p) - p / 2;
      return edge(spec.dotRadius * p - Math.hypot(dx, dy));
    }
    case 'vertical': return line(x, p, spec.lineWidth * p);
    case 'horizontal': return line(y, p, spec.lineWidth * p);
    case 'cross': return over(line(x, p, spec.lineWidth * p), line(y, p, spec.lineWidth * p));
    case 'diagDown': return line((x - y) * SQRT1_2, p, spec.lineWidth * p);
    case 'diagUp': return line((x + y) * SQRT1_2, p, spec.lineWidth * p);
    case 'lattice': {
      // To linjefamilier med normaler (cos θ, ±sin θ) → aflange lodrette rhomber.
      const c = Math.cos(spec.angle);
      const s = Math.sin(spec.angle);
      return over(latticeLine(x * c + y * s, p, spec.latticeLine), latticeLine(x * c - y * s, p, spec.latticeLine));
    }
  }
}

/** Skrå stribemarkering (til overlayet »Markér usikre områder«): 0..1, perioden er vinkelret afstand. */
export function stripes(x: number, y: number, period: number): number {
  return line((x + y) * SQRT1_2, period, period * 0.4);
}
