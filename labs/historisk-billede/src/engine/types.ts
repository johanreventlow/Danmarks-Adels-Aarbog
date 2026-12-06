export type MethodId = 'original' | 'css' | 'gradient' | 'hatch' | 'engraving' | 'heraldic';
export type ProfileId = 'monochrome' | 'heraldic' | 'portrait-engraving' | 'architectural' | 'original-print';
export type Background = 'white' | 'paper' | 'textured';
export type ExportMode = 'shown' | 'transparent';
export type GradientPath = 'css' | 'svg';

export interface GlobalSettings {
  ink: string;
  paper: string;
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

export interface Stop {
  pos: number;
  color: string;
}

export interface GoldAccent extends Stop {
  enabled: boolean;
  width: number;
}

export interface GradientSettings {
  stops: Stop[];
  goldAccent: GoldAccent;
  toneBias: number;
}

export interface LabSettings {
  version: 1;
  global: GlobalSettings;
  methods: {
    css: CssSettings;
    gradient: GradientSettings;
    hatch: Record<string, never>;
    engraving: Record<string, never>;
    heraldic: Record<string, never>;
  };
}

export interface SettingsOverride {
  version?: 1;
  global?: Partial<GlobalSettings>;
  methods?: {
    css?: Partial<CssSettings>;
    gradient?: Partial<Omit<GradientSettings, 'goldAccent'>> & { goldAccent?: Partial<GoldAccent> };
    hatch?: Record<string, never>;
    engraving?: Record<string, never>;
    heraldic?: Record<string, never>;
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

export interface RenderResult {
  canvas: HTMLCanvasElement;
  timeMs: number;
}

export interface MethodDescriptor {
  id: MethodId;
  letter: 'A' | 'B' | 'C' | 'D' | 'E' | 'F';
  title: string;
  description: string;
  kind: 'dom' | 'canvas';
  available: boolean;
  renderToCanvas(
    src: SourceImage, s: LabSettings, targetCssPx: number, dpr: number, mode?: ExportMode,
  ): Promise<HTMLCanvasElement>;
  paramsKey(s: LabSettings): unknown;
}
