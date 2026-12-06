import { hexToRgb } from '../../color';
import type { Rgb } from '../../color';
import { sampleLut } from '../../palette';
import { effectiveBlend, paperHex } from '../../theme';
import { readPixels, resizeSource } from '../../source';
import type { ExportMode, LabSettings, MethodDescriptor, SourceImage, Tincture } from '../../types';
import { palettes } from '../line-renderer';
import { gradient } from '../svg-gradient-map';
import { clearAnalysisCache, getAnalysis } from './analyze';
import type { Analysis } from './analyze';
import { labelPixels } from './labels';
import type { LabelMap } from './labels';
import { renderHeraldicPixels } from './render';
import type { HeraldicColors } from './render';
import type { PixelData } from './blend';

// Tinkturernes egne farver (til gitterfyld »tinktur«), som de typisk ses i moderne våbentegninger.
export const TINCTURE_COLORS: Record<Tincture, string> = {
  sølv: '#f2f2ee', guld: '#e2b812', rød: '#c8202a', blå: '#2b5fa8', sort: '#1a1a1a', grøn: '#1f8a3a', purpur: '#7b2a7f',
};

export function heraldicColors(settings: LabSettings, mode: ExportMode): HeraldicColors {
  const lut = palettes(settings, mode);
  const ink: Rgb = [0, 1, 2].map(c => sampleLut(lut.pattern, 0, c)) as unknown as Rgb;
  const paperRgb: Rgb = [0, 1, 2].map(c => sampleLut(lut.pattern, 1, c)) as unknown as Rgb;
  // Samme multiply-kompensation som papiret: en farve ganget med papiret skal give sig selv.
  const compensate = mode === 'shown' && effectiveBlend(settings.global) === 'multiply';
  const paperTone = hexToRgb(paperHex(settings.global));
  const fills = Object.fromEntries((Object.keys(TINCTURE_COLORS) as Tincture[]).map(tincture => {
    const rgb = hexToRgb(TINCTURE_COLORS[tincture]);
    return [tincture, rgb.map((value, c) => compensate ? Math.min(255, paperTone[c] ? value * 255 / paperTone[c] : 255) : value)];
  })) as unknown as Record<Tincture, Rgb>;
  return { ink, paper: paperRgb, tone: lut.tone, fills };
}

const labelCache = new Map<string, LabelMap>();
const LABEL_CACHE_LIMIT = 4;

function getLabels(source: SourceImage, pixels: PixelData, analysis: Analysis): LabelMap {
  const key = `${source.key}|${pixels.width}x${pixels.height}|${analysis.clusters.map(entry => entry.hex).join(',')}`;
  let labels = labelCache.get(key);
  if (!labels) {
    labels = labelPixels(pixels, analysis);
    labelCache.set(key, labels);
    while (labelCache.size > LABEL_CACHE_LIMIT) {
      const oldest = labelCache.keys().next();
      if (oldest.done) break;
      labelCache.delete(oldest.value);
    }
  }
  return labels;
}

export function clearHeraldicCaches(): void {
  clearAnalysisCache();
  labelCache.clear();
}

export const heraldic: MethodDescriptor = {
  id: 'heraldic', letter: 'F', title: 'Heraldisk skravering', kind: 'canvas', available: true,
  description: 'Genkender våbenets farver og gengiver dem som Petra Sancta-skravering eller diamantgitter. Eksperimentel.',
  paramsKey: settings => ({
    tone: gradient.paramsKey(settings), heraldic: settings.methods.heraldic,
  }),
  async renderToCanvas(source, settings, width, dpr, mode: ExportMode = 'shown') {
    const resized = await resizeSource(source, width, dpr);
    const pixels = readPixels(resized.ctx);
    const analysis = await getAnalysis(source);
    const s = settings.methods.heraldic;
    const labels = getLabels(source, pixels, analysis);
    renderHeraldicPixels(
      pixels, analysis, labels, s, dpr, heraldicColors(settings, mode), settings.global, s.showUncertain && mode === 'shown',
    );
    resized.ctx.putImageData(pixels, 0, 0);
    return Object.assign(resized.canvas, { renderBackend: 'CPU' as const });
  },
};
