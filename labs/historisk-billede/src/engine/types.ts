import type { InkToken, StopToken, Surface, WashToken } from './theme';

export type MethodId =
  'original' | 'css' | 'gradient' | 'hatch' | 'engraving' | 'heraldic' | 'woodEngraving' | 'halftone' | 'mezzotint' | 'lithograph';
export type ProfileId = 'monochrome' | 'heraldic' | 'portrait-engraving' | 'architectural' | 'original-print';
export type Background = Surface;
export type ExportMode = 'shown' | 'transparent';
export type GradientPath = 'css' | 'svg';

export interface GlobalSettings {
  ink: InkToken;
  brightness: number;
  contrast: number;
  gamma: number;
  inkIntensity: number;
  paperTexture: number;
  blend: 'normal' | 'multiply';
  opacity: number;
  background: Background;
}

export interface CssSettings {
  grayscale: number;
  sepia: number;
  brightness: number;
  contrast: number;
  saturate: number;
  hueRotate: number;
}

// Stop i en færdig palette (#rrggbb) — det motoren bygger sit opslag af.
export interface Stop {
  pos: number;
  color: string;
}

// Stop i indstillingerne: farven er et temanavn (»paper« = fladens farve).
export interface ThemeStop {
  pos: number;
  color: StopToken;
}

// Guldaccenten har altid temaets guldfarve (gold); kun placering og bredde kan ændres.
export interface GoldAccent {
  enabled: boolean;
  pos: number;
  width: number;
}

export interface GradientSettings {
  stops: ThemeStop[];
  goldAccent: GoldAccent;
  toneBias: number;
  /** Gradientkortets egen kontrast og gamma, oven i de fælles (påvirker også linjemetodernes tonefald). */
  contrast: number;
  gamma: number;
  /** Trykkorn: styrke 0–1 og kornstørrelse i CSS-px. Lægges på lysheden før paletten. */
  grain: number;
  grainSize: number;
  /** Brun tone 0–1: 0 = neutral palet fra blæk til papir, 1 = paletten med alle mellemstop. */
  warmth: number;
}

export interface HatchSettings {
  spacing: number;
  lineWidth: number;
  angle: number;
  layers: number;
  layerAngleStep: number;
  thresholds: readonly [number, number, number];
  jitter: number;
  edgeStrength: number;
  minPeriodPx: number;
  // Lavering: blød farvetone under stregerne (0 = ingen), stærkest i skyggerne.
  wash: number;
  washColor: WashToken;
  // Akvatinte-korn i laveringen (0 = jævn lavering, 1 = fuldt harpikskorn).
  washGrain: number;
}

export interface EngravingSettings {
  spacing: number;
  lineWidth: number;
  angle: number;
  curvature: number;
  waveLength: number;
  followForm: number;
  crossHatchThreshold: number;
  crossAngle: number;
  edgeStrength: number;
  localContrast: number;
  stipple: number;
  printTexture: number;
  rippleCenter: readonly [number, number];
  ripple: number;
  minPeriodPx: number;
  wash: number;
  washColor: WashToken;
  // Akvatinte-korn i laveringen (0 = jævn lavering, 1 = fuldt harpikskorn).
  washGrain: number;
}

// G: træstik (hvid-linje). Længder i CSS-px; de ganges med devicePixelRatio ved rendering.
export interface WoodEngravingSettings {
  spacing: number;
  // Største snitbredde som andel af perioden (hvide streger i en sort flade).
  maxCut: number;
  angle: number;
  followForm: number;
  curvature: number;
  waveLength: number;
  // Hvor meget snitbredden reduceres ved stærke kanter, så konturer holdes sorte.
  edgeHold: number;
  // Over denne tone går snittene sammen til rent papir.
  whiteThreshold: number;
  edgeStrength: number;
  minPeriodPx: number;
  wash: number;
  washColor: WashToken;
  // Akvatinte-korn i laveringen (0 = jævn lavering, 1 = fuldt harpikskorn).
  washGrain: number;
}

export type Tincture = 'sølv' | 'guld' | 'rød' | 'blå' | 'sort' | 'grøn' | 'purpur';
// H: mezzotinte (sortkunst). Længder i CSS-px; de ganges med devicePixelRatio ved rendering.
export interface MezzotintSettings {
  grainSize: number;
  // Antal vuggeretninger (1–4), som kornet er lagt op af.
  rockerAngles: number;
  softness: number;
  shadowDepth: number;
  edgeStrength: number;
  minPeriodPx: number;
  wash: number;
  washColor: WashToken;
  // Akvatinte-korn i laveringen (0 = jævn lavering, 1 = fuldt harpikskorn).
  washGrain: number;
}

// I: litografi (kridt på kornet sten). Længder i CSS-px; de ganges med devicePixelRatio ved rendering.
export interface LithographSettings {
  grainSize: number;
  grainContrast: number;
  strokeAngle: number;
  strokeAmount: number;
  // Tonplade: lys farvet tone over alt undtagen højlysene (0 = ingen).
  tintPlate: number;
  tintColor: WashToken;
  // Over denne tone står papiret hvidt (skrabede højlys), uden tonplade.
  highlightCut: number;
  edgeStrength: number;
  minPeriodPx: number;
  wash: number;
  washColor: WashToken;
  // Akvatinte-korn i laveringen (0 = jævn lavering, 1 = fuldt harpikskorn).
  washGrain: number;
}

export type DotShape = 'rund' | 'kæde' | 'linje';

// J: rastertryk (autotypi). Længder i CSS-px; de ganges med devicePixelRatio ved rendering.
export interface HalftoneSettings {
  screenPeriod: number;
  screenAngle: number;
  dotShape: DotShape;
  // Trykfarve, der flyder ud: gør mellemtoner mørkere (0 = ingen).
  dotGain: number;
  edgeStrength: number;
  minPeriodPx: number;
  wash: number;
  washColor: WashToken;
  // Akvatinte-korn i laveringen (0 = jævn lavering, 1 = fuldt harpikskorn).
  washGrain: number;
}

export type TinctureChoice = Tincture | 'natur';
export type PatternChoice = 'standard' | 'ingen' | 'dækkende' | 'diamantgitter';

export interface HeraldicSettings {
  patternSet: 'petra-sancta' | 'diamantgitter';
  // Længder i CSS-px; de ganges med devicePixelRatio ved rendering.
  spacing: number;
  lineWidth: number;
  dotRadius: number;
  blackMode: 'kryds' | 'dækkende';
  strokeRadius: number;
  outlineWidth: number;
  preserveShading: number;
  uncertaintyThreshold: number;
  // Tonefaldstærsklen er i fysiske px.
  minPeriodPx: number;
  latticeAngle: number;
  latticeCell: number;
  latticeLineWidth: number;
  latticeFill: 'paper' | 'tone' | 'tincture';
  latticeApplyTo: Tincture[];
  patternOverrides: Partial<Record<Tincture, PatternChoice>>;
  // Nøgle: klyngens centroid som #rrggbb.
  overrides: Record<string, TinctureChoice>;
  showUncertain: boolean;
}

export interface LabSettings {
  version: 2;
  forceCpu: boolean;
  global: GlobalSettings;
  methods: {
    css: CssSettings;
    gradient: GradientSettings;
    hatch: HatchSettings;
    engraving: EngravingSettings;
    heraldic: HeraldicSettings;
    woodEngraving: WoodEngravingSettings;
    halftone: HalftoneSettings;
    mezzotint: MezzotintSettings;
    lithograph: LithographSettings;
  };
}

export interface SettingsOverride {
  version?: 2;
  forceCpu?: boolean;
  global?: Partial<GlobalSettings>;
  methods?: {
    css?: Partial<CssSettings>;
    gradient?: Partial<Omit<GradientSettings, 'goldAccent'>> & { goldAccent?: Partial<GoldAccent> };
    hatch?: Partial<HatchSettings>;
    engraving?: Partial<EngravingSettings>;
    heraldic?: Partial<HeraldicSettings>;
    woodEngraving?: Partial<WoodEngravingSettings>;
    halftone?: Partial<HalftoneSettings>;
    mezzotint?: Partial<MezzotintSettings>;
    lithograph?: Partial<LithographSettings>;
  };
}

export interface SourceImage {
  key: string;
  url: string;
  image: HTMLImageElement;
  width: number;
  height: number;
  pixelError?: string;
  dispose(): void;
}

export type RenderBackend = 'WebGL2' | 'WebGL1' | 'CPU';

export interface RenderCanvas extends HTMLCanvasElement {
  renderBackend?: RenderBackend;
}

export interface RenderResult {
  canvas: RenderCanvas;
  timeMs: number;
}

export interface MethodDescriptor {
  id: MethodId;
  letter: 'A' | 'B' | 'C' | 'D' | 'E' | 'F' | 'G' | 'H' | 'I' | 'J';
  title: string;
  description: string;
  kind: 'dom' | 'canvas';
  available: boolean;
  renderToCanvas(
    src: SourceImage, s: LabSettings, targetCssPx: number, dpr: number, mode?: ExportMode,
  ): Promise<RenderCanvas>;
  paramsKey(s: LabSettings): unknown;
}
