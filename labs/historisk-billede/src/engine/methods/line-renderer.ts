import { renderGl } from '../gl/render';
import type { Uniforms } from '../gl/render';
import type { LineMethodId } from '../gl/line-shader';
import { buildLut, compensateForMultiply, gradientLut, sampleLut } from '../palette';
import { prefilter } from '../prefilter';
import type { LineChannels } from '../prefilter';
import { readPixels, resizeSource } from '../source';
import { applyInkIntensity } from '../tone';
import type { ExportMode, LabSettings, SourceImage } from '../types';
import { smoothstep } from './line-math';
import { gradient } from './svg-gradient-map';

export interface LinePattern {
  id: LineMethodId;
  edgeStrength: number;
  formRadiusPx: number;
  uniforms: Uniforms;
  createSampler(pixels: ImageData, channels: LineChannels):
    (x: number, y: number, index: number) => { ink: number; weight: number };
}

export function lineParamsKey(settings: LabSettings, id: LineMethodId) {
  return { tone: gradient.paramsKey(settings), pattern: settings.methods[id], forceCpu: settings.forceCpu };
}

export function palettes(settings: LabSettings, mode: ExportMode) {
  const { paper, ink, blend, background } = settings.global;
  const multiply = mode === 'shown' && blend === 'multiply';
  const paperColor = multiply && background === 'white' ? '#ffffff' : paper;
  const pattern = buildLut([{ pos: 0, color: ink }, { pos: 1, color: paperColor }]);
  return {
    pattern: multiply && background !== 'white' ? compensateForMultiply(pattern, paper) : pattern,
    tone: gradientLut(settings, mode),
  };
}

// Under ca. 18 linjer på tværs er et stregmønster ikke længere læsbart som gravering (det bliver
// uro, ikke tegning); fra ca. 32 linjer vises det fuldt. Imellem blandes med tonen (metode C).
export const LINES_ACROSS_TONE = 18;
export const LINES_ACROSS_FULL = 32;

export function sizeWeight(widthPx: number, spacingPx: number): number {
  return smoothstep(LINES_ACROSS_TONE, LINES_ACROSS_FULL, widthPx / Math.max(0.00001, spacingPx));
}

export function renderLinePixels(
  pixels: ImageData, channels: LineChannels, pattern: LinePattern, colors: ReturnType<typeof palettes>,
  { opacity, inkIntensity }: LabSettings['global'],
) {
  const { data, width, height } = pixels;
  const sample = pattern.createSampler(pixels, channels);
  const scale = sizeWeight(width, Number(pattern.uniforms.u_spacing));
  for (let row = 0, index = 0; row < height; row++) {
    for (let col = 0; col < width; col++, index++) {
      const offset = index * 4;
      if (data[offset + 3] === 0) continue;
      const sampled = sample(col + 0.5, row + 0.5, index);
      const ink = sampled.ink;
      const weight = sampled.weight * scale;
      const light = applyInkIntensity(1 - Math.max(ink, channels.edges[index] * pattern.edgeStrength), inkIntensity);
      for (let channel = 0; channel < 3; channel++) {
        const color = sampleLut(colors.pattern, light, channel);
        const tone = weight === 1 ? color : sampleLut(colors.tone, channels.luma[index], channel);
        data[offset + channel] = tone + weight * (color - tone);
      }
      data[offset + 3] *= opacity;
    }
  }
}

export async function renderLines(
  source: SourceImage, settings: LabSettings, width: number, dpr: number,
  pattern: LinePattern, mode: ExportMode = 'shown',
) {
  const resized = await resizeSource(source, width, dpr);
  const pixels = readPixels(resized.ctx);
  const channels = prefilter(pixels, settings.global, pattern.formRadiusPx);
  const colors = palettes(settings, mode);
  if (!settings.forceCpu) {
    const packed = new Uint8Array(colors.pattern.length + colors.tone.length);
    packed.set(colors.pattern);
    packed.set(colors.tone, colors.pattern.length);
    const result = renderGl(pattern.id, pixels, channels, packed, {
      ...pattern.uniforms, u_edgeStrength: pattern.edgeStrength,
      u_sizeWeight: sizeWeight(pixels.width, Number(pattern.uniforms.u_spacing)),
      u_opacity: settings.global.opacity, u_inkIntensity: settings.global.inkIntensity,
    });
    if (result) return result;
  }

  renderLinePixels(pixels, channels, pattern, colors, settings.global);
  resized.ctx.putImageData(pixels, 0, 0);
  return Object.assign(resized.canvas, { renderBackend: 'CPU' as const });
}
