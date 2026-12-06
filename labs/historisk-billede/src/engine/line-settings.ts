import type {
  DotShape, EngravingSettings, HalftoneSettings, HatchSettings, HeraldicSettings, LithographSettings, MezzotintSettings,
  Tincture, WoodEngravingSettings,
} from './types';
import type { WashToken } from './theme';

export const TINCTURES: readonly Tincture[] = ['sølv', 'guld', 'rød', 'blå', 'sort', 'grøn', 'purpur'];

export const TINCTURE_NAMES: Record<Tincture, string> = {
  sølv: 'Sølv', guld: 'Guld', rød: 'Rød', blå: 'Blå', sort: 'Sort', grøn: 'Grøn', purpur: 'Purpur',
};

export type NumericField<T> = [key: keyof T, title: string, min: number, max: number, step?: number];

// Tonefaldstærsklen er i skærmens fysiske pixels (det er dem, moiré opstår i); linjeafstand og
// bølgelængde er i CSS-px og ganges med devicePixelRatio ved rendering.
const minPeriod = ['minPeriodPx', 'Minimum linjeafstand før tonefald (fysiske px)', 1, 16, 0.1] as const;

const wash = ['wash', 'Lavering', 0, 1] as const;
const washGrain = ['washGrain', 'Akvatinte-korn i laveringen', 0, 1] as const;
export const DEFAULT_WASH_COLOR: WashToken = 'gold';

export const hatchFields: NumericField<Omit<HatchSettings, 'thresholds' | 'washColor'>>[] = [
  ['spacing', 'Linjeafstand (CSS-px)', 1.5, 12, 0.1],
  ['lineWidth', 'Maksimal stregtykkelse', 0.1, 0.9],
  ['angle', 'Vinkel (°)', -180, 180, 1],
  ['layers', 'Antal lag', 1, 4, 1],
  ['layerAngleStep', 'Vinkel mellem lag (°)', 0, 180, 1],
  ['jitter', 'Uregelmæssighed', 0, 1],
  ['edgeStrength', 'Konturforstærkning', 0, 1],
  [...minPeriod],
  [...wash],
  [...washGrain],
];

export const engravingFields: NumericField<Omit<EngravingSettings, 'rippleCenter' | 'washColor'>>[] = [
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
  [...wash],
  [...washGrain],
];

export const woodEngravingFields: NumericField<Omit<WoodEngravingSettings, 'washColor'>>[] = [
  ['spacing', 'Linjeafstand (CSS-px)', 1.5, 10, 0.1],
  ['maxCut', 'Største snit (andel af perioden)', 0.2, 1],
  ['angle', 'Vinkel (°)', -180, 180, 1],
  ['followForm', 'Følg motivets form', 0, 1],
  ['curvature', 'Linjernes krumning', 0, 1],
  ['waveLength', 'Bølgelængde (CSS-px)', 8, 240, 1],
  ['edgeHold', 'Hold konturer sorte', 0, 1],
  ['whiteThreshold', 'Tone hvor snittene bliver til papir', 0.5, 1],
  ['edgeStrength', 'Konturforstærkning', 0, 1],
  [...minPeriod],
  [...wash],
  [...washGrain],
];

export const defaultWoodEngraving: WoodEngravingSettings = {
  spacing: 2.4, maxCut: 0.8, angle: 20, followForm: 0.5, curvature: 0.15, waveLength: 60,
  edgeHold: 0.6, whiteThreshold: 0.9, edgeStrength: 0, minPeriodPx: 2,
  wash: 0, washColor: DEFAULT_WASH_COLOR, washGrain: 0,
};

export const mezzotintFields: NumericField<Omit<MezzotintSettings, 'washColor'>>[] = [
  ['grainSize', 'Kornstørrelse (CSS-px)', 0.5, 4, 0.1],
  ['rockerAngles', 'Antal vuggeretninger', 1, 4, 1],
  ['softness', 'Blødhed i kornets kanter', 0, 1],
  ['shadowDepth', 'Dybde i skyggerne', 0, 1],
  ['edgeStrength', 'Konturforstærkning', 0, 1],
  ['minPeriodPx', 'Minimum kornperiode før tonefald (fysiske px)', 1, 16, 0.1],
  [...wash],
  [...washGrain],
];

export const defaultMezzotint: MezzotintSettings = {
  grainSize: 0.9, rockerAngles: 3, softness: 0.55, shadowDepth: 0.5, edgeStrength: 0.15, minPeriodPx: 2,
  wash: 0, washColor: DEFAULT_WASH_COLOR, washGrain: 0,
};

export const lithographFields: NumericField<Omit<LithographSettings, 'tintColor' | 'washColor'>>[] = [
  ['grainSize', 'Stenkorn (CSS-px)', 0.5, 4, 0.1],
  ['grainContrast', 'Kornets kontrast', 0, 1],
  ['strokeAngle', 'Kridtstrøgets vinkel (°)', -180, 180, 1],
  ['strokeAmount', 'Kridtstrøgets styrke', 0, 1],
  ['tintPlate', 'Tonplade', 0, 1],
  ['highlightCut', 'Tone hvor højlys står papirhvide', 0.5, 1],
  ['edgeStrength', 'Konturforstærkning', 0, 1],
  ['minPeriodPx', 'Minimum kornperiode før tonefald (fysiske px)', 1, 16, 0.1],
  [...wash],
  [...washGrain],
];

export const defaultLithograph: LithographSettings = {
  grainSize: 1, grainContrast: 0.5, strokeAngle: 35, strokeAmount: 0.35, tintPlate: 0.5, tintColor: 'surfaceSunken',
  highlightCut: 0.85, edgeStrength: 0.3, minPeriodPx: 2, wash: 0, washColor: DEFAULT_WASH_COLOR, washGrain: 0,
};

export const DOT_SHAPES: readonly DotShape[] = ['rund', 'kæde', 'linje'];
export const DOT_SHAPE_NAMES: Record<DotShape, string> = { rund: 'Rund', kæde: 'Kæde (elliptisk)', linje: 'Linjeraster' };

export const halftoneFields: NumericField<Omit<HalftoneSettings, 'dotShape' | 'washColor'>>[] = [
  ['screenPeriod', 'Rasterperiode (CSS-px)', 1.5, 12, 0.1],
  ['screenAngle', 'Rastervinkel (°)', -180, 180, 1],
  ['dotGain', 'Punktfylde (dot gain)', 0, 0.3],
  ['edgeStrength', 'Konturforstærkning', 0, 1],
  ['minPeriodPx', 'Minimum periode før tonefald (fysiske px)', 1, 16, 0.1],
  [...wash],
  [...washGrain],
];

export const defaultHalftone: HalftoneSettings = {
  screenPeriod: 2.8, screenAngle: 45, dotShape: 'rund', dotGain: 0.08, edgeStrength: 0, minPeriodPx: 2.2,
  wash: 0, washColor: DEFAULT_WASH_COLOR, washGrain: 0,
};

export const defaultHatch: HatchSettings = {
  spacing: 3, lineWidth: 0.55, angle: 45, layers: 3, layerAngleStep: 90,
  thresholds: [0.75, 0.5, 0.28], jitter: 0.15, edgeStrength: 0.5, minPeriodPx: 2,
  wash: 0, washColor: DEFAULT_WASH_COLOR, washGrain: 0,
};

export const defaultEngraving: EngravingSettings = {
  spacing: 2.5, lineWidth: 0.85, angle: 30, curvature: 0.35, waveLength: 60, followForm: 0.6,
  crossHatchThreshold: 0.3, crossAngle: 60, edgeStrength: 0.45, localContrast: 0.35,
  stipple: 0.15, printTexture: 0.2, rippleCenter: [0.5, 0.5], ripple: 0, minPeriodPx: 2,
  wash: 0, washColor: DEFAULT_WASH_COLOR, washGrain: 0,
};

export type HeraldicNumbers = Pick<HeraldicSettings,
  'spacing' | 'lineWidth' | 'dotRadius' | 'strokeRadius' | 'outlineWidth' | 'preserveShading'
  | 'uncertaintyThreshold' | 'minPeriodPx' | 'latticeAngle' | 'latticeCell' | 'latticeLineWidth'>;

// Mønsterfelterne (afstand, linjebredde, prikradius) vises i mønstersektionen; resten under »Streger og flader«.
export const heraldicPatternFields: NumericField<HeraldicNumbers>[] = [
  ['spacing', 'Skraveringsafstand (CSS-px)', 2, 14, 0.1],
  ['lineWidth', 'Linjebredde (andel af perioden)', 0.1, 0.8],
  ['dotRadius', 'Prikradius (andel af perioden)', 0.08, 0.4],
  ['minPeriodPx', 'Minimum periode før tonefald (fysiske px)', 1, 8, 0.1],
];

export const heraldicLatticeFields: NumericField<HeraldicNumbers>[] = [
  ['latticeAngle', 'Gitterets vinkel fra lodret (°)', 5, 60, 1],
  ['latticeCell', 'Rhombens bredde (CSS-px)', 6, 60, 1],
  ['latticeLineWidth', 'Gitterlinjens bredde (CSS-px)', 0.3, 4, 0.1],
];

export const heraldicLineFields: NumericField<HeraldicNumbers>[] = [
  ['strokeRadius', 'Stregradius for sort (CSS-px)', 0.5, 8, 0.1],
  ['outlineWidth', 'Konturbredde ved tinkturgrænser (CSS-px)', 0, 4, 0.1],
  ['preserveShading', 'Bevar indre tegning og skygge', 0, 1],
  ['uncertaintyThreshold', 'Usikkerhedstærskel', 0, 1],
];

export const heraldicFields: NumericField<HeraldicNumbers>[] = [
  ...heraldicPatternFields, ...heraldicLatticeFields, ...heraldicLineFields,
];

export const defaultHeraldic: HeraldicSettings = {
  patternSet: 'petra-sancta', spacing: 5, lineWidth: 0.35, dotRadius: 0.22, blackMode: 'kryds',
  strokeRadius: 2.5, outlineWidth: 1, preserveShading: 0.5, uncertaintyThreshold: 0.45, minPeriodPx: 2.5,
  latticeAngle: 22, latticeCell: 14, latticeLineWidth: 1.2, latticeFill: 'paper',
  latticeApplyTo: ['guld', 'rød', 'blå', 'sort', 'grøn', 'purpur'],
  patternOverrides: {}, overrides: {}, showUncertain: false,
};
