import { renderGl } from '../gl/render';
import type { Uniforms } from '../gl/render';
import { hasGlShader } from '../gl/line-shader';
import type { LineMethodId } from '../gl/line-shader';
import { clamp, hexToRgb } from '../color';
import type { Rgb } from '../color';
import { buildLut, compensateForMultiply, gradientLut, sampleLut } from '../palette';
import { prefilter } from '../prefilter';
import type { LineChannels } from '../prefilter';
import { readPixels, resizeSource } from '../source';
import { effectiveBlend, inkHex, paperHex, themeHex } from '../theme';
import type { WashToken } from '../theme';
import { applyInkIntensity } from '../tone';
import type { ExportMode, LabSettings, SourceImage } from '../types';
import { fract, hashCell, smoothstep } from './line-math';
import { gradient } from './svg-gradient-map';

export interface LinePattern {
  id: LineMethodId;
  edgeStrength: number;
  formRadiusPx: number;
  // Lavering: styrke (0 = fra) og farve (#rrggbb) på tonen under stregerne.
  wash: number;
  washColor: WashToken;
  // Akvatinte-korn: 0 = jævn lavering, 1 = laveringen brydes helt op i harpikskorn (se washGrainMask).
  washGrain: number;
  // Tonplade (litografi): lys farvet tone under alt undtagen de lyseste partier (tone > cut), se TINT_RAMP.
  tint?: { amount: number; color: WashToken; cut: number };
  uniforms: Uniforms;
  createSampler(pixels: ImageData, channels: LineChannels):
    (x: number, y: number, index: number) => { ink: number; weight: number };
}

export function lineParamsKey(settings: LabSettings, id: LineMethodId) {
  return { tone: gradient.paramsKey(settings), pattern: settings.methods[id], forceCpu: settings.forceCpu };
}

export function palettes(settings: LabSettings, mode: ExportMode) {
  const { global } = settings;
  const multiply = mode === 'shown' && effectiveBlend(global) === 'multiply';
  const paper = paperHex(global);
  const pattern = buildLut([{ pos: 0, color: inkHex(global) }, { pos: 1, color: paper }]);
  return {
    pattern: multiply ? compensateForMultiply(pattern, paper) : pattern,
    tone: gradientLut(settings, mode, false),
  };
}

// Lavering (sepia-tone under stregerne).
//   shadow = 1 - luma (den tonede luminans), k = wash * shadow^0.8 (let kurve: løfter mellemtonerne,
//   så laveringen også kan ses i halvskygge og ikke kun i de mørkeste partier).
//   base   = mix(papir, laveringsfarve, k)  — underlaget pr. pixel.
// Streger blandes mod underlaget i stedet for mod papiret: mix(blæk, base, light). Fordi LUT'en allerede
// giver mix(blæk, papir, light), lægges forskellen blot til: lut(light) + light * k * (laveringsfarve - papir).
// Tonefaldet (svage/små mønstre) følger samme model med luma som »light«: lut_tone(luma) + luma * k * (…),
// så et billede ikke skifter farve, når mønstret går over i tone. Med wash = 0 er tillægget 0, og
// outputtet er bit-identisk med før. CPU og GLSL bruger samme formel.
// Multiply: papiret og laveringsfarven kompenseres med papirfarven, ligesom mønster-LUT'en (så luma = 1,
// hvor k = 0, stadig giver 255 i multiply på ikke-hvid baggrund).
export const WASH_CURVE = 0.8;

// Akvatinte-korn i laveringen: harpiksstøv, der skærmer pladen i prikker, så laveringen bliver kornet.
//   k' = k · mix(1, grainMask, washGrain)      (kun hvis washGrain > 0; ellers er output uændret)
//   grainMask = smoothstep(h − 0.12, h + 0.12, shadow),  shadow = (1 − luma)^0.8 = k / wash
//   h = fract(hashCell(cx, cy) + 0.61803 · hashCell(cy + 101, cx + 53)),  (cx, cy) = floor(pixel / kornstørrelse)
// Kornet er 1.2 CSS-px (· DPR) og forankret i globale pixelkoordinater. Tærsklen h er jævnt fordelt, så en
// dybere skygge (større shadow) dækker flere korn: tættere korn i de mørke partier. Samme formel i GLSL.
export const WASH_GRAIN_CSS_PX = 1.2;

export function washGrainMask(x: number, y: number, sizePx: number, shadow: number): number {
  const h = fract(hashCell(Math.floor(x / sizePx), Math.floor(y / sizePx))
    + 0.61803 * hashCell(Math.floor(y / sizePx) + 101, Math.floor(x / sizePx) + 53));
  return smoothstep(h - 0.12, h + 0.12, shadow);
}

// Tonplade (litografi): en lys farvet tone under alt undtagen højlysene. Samme farvemodel som laveringen, blot med
// en vægt fra tonen i stedet for skyggen:
//   kt    = tintPlate · (1 − smoothstep(cut − 0.1, cut, toned))   (0 i højlysene, fuld i halvtoner og skygger)
//   shift = k · (laveringsfarve − papir) + kt · (tonpladefarve − papir)
// Tonen lægges til både mønster og tonefald (samme tillæg), så billedet ikke skifter farve ved tonefald.
export const TINT_RAMP = 0.1;

export interface WashColors {
  // 0–255, kompenseret for multiply som mønster-LUT'en.
  paper: Rgb;
  color: Rgb;
  tint?: Rgb;
}

export type LineColors = ReturnType<typeof palettes> & { wash: WashColors };

export function lineColors(
  settings: LabSettings, mode: ExportMode, washColor: WashToken, tintColor?: WashToken,
): LineColors {
  const colors = palettes(settings, mode);
  const compensate = mode === 'shown' && effectiveBlend(settings.global) === 'multiply';
  const divisor = hexToRgb(paperHex(settings.global));
  const compensated = (hex: string) => hexToRgb(hex).map((value, i) => compensate && divisor[i] !== 0
    ? clamp(value * 255 / divisor[i], 0, 255) : value) as unknown as Rgb;
  // Papirenden af mønster-LUT'en (light = 1) er netop det kompenserede papir.
  const base: Rgb = [0, 1, 2].map(channel => sampleLut(colors.pattern, 1, channel)) as unknown as Rgb;
  return {
    ...colors,
    wash: {
      paper: base, color: compensated(themeHex(washColor)),
      ...(tintColor ? { tint: compensated(themeHex(tintColor)) } : {}),
    },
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
  pixels: ImageData, channels: LineChannels, pattern: LinePattern, colors: LineColors,
  { opacity, inkIntensity }: LabSettings['global'], washGrainPx = WASH_GRAIN_CSS_PX,
) {
  const { data, width, height } = pixels;
  const sample = pattern.createSampler(pixels, channels);
  const scale = sizeWeight(width, Number(pattern.uniforms.u_spacing));
  const { paper, color: washColor, tint } = colors.wash;
  const plate = pattern.tint;
  for (let row = 0, index = 0; row < height; row++) {
    for (let col = 0; col < width; col++, index++) {
      const offset = index * 4;
      if (data[offset + 3] === 0) continue;
      const sampled = sample(col + 0.5, row + 0.5, index);
      const ink = sampled.ink;
      const weight = sampled.weight * scale;
      const light = applyInkIntensity(1 - Math.max(ink, channels.edges[index] * pattern.edgeStrength), inkIntensity);
      const luma = channels.luma[index];
      const shadow = Math.max(1 - luma, 0) ** WASH_CURVE;
      let k = pattern.wash > 0 ? pattern.wash * shadow : 0;
      if (k > 0 && pattern.washGrain > 0) {
        k *= 1 + (washGrainMask(col + 0.5, row + 0.5, washGrainPx, shadow) - 1) * pattern.washGrain;
      }
      const kt = plate && tint ? plate.amount * (1 - smoothstep(plate.cut - TINT_RAMP, plate.cut, channels.toned[index])) : 0;
      for (let channel = 0; channel < 3; channel++) {
        let shift = k * (washColor[channel] - paper[channel]);
        if (kt > 0 && tint) shift += kt * (tint[channel] - paper[channel]);
        const color = sampleLut(colors.pattern, light, channel) + light * shift;
        const tone = weight === 1 ? color : sampleLut(colors.tone, luma, channel) + luma * shift;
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
  const colors = lineColors(settings, mode, pattern.washColor, pattern.tint?.color);
  if (!settings.forceCpu && hasGlShader(pattern.id)) {
    const packed = new Uint8Array(colors.pattern.length + colors.tone.length);
    packed.set(colors.pattern);
    packed.set(colors.tone, colors.pattern.length);
    const result = renderGl(pattern.id, pixels, channels, packed, {
      ...pattern.uniforms, u_edgeStrength: pattern.edgeStrength,
      u_sizeWeight: sizeWeight(pixels.width, Number(pattern.uniforms.u_spacing)),
      u_opacity: settings.global.opacity, u_inkIntensity: settings.global.inkIntensity,
      u_wash: pattern.wash, u_washGrain: pattern.washGrain, u_washGrainPx: WASH_GRAIN_CSS_PX * dpr,
      u_washPaper: colors.wash.paper.map(value => value / 255) as unknown as readonly [number, number, number],
      u_washColor: colors.wash.color.map(value => value / 255) as unknown as readonly [number, number, number],
    });
    if (result) return result;
  }

  renderLinePixels(pixels, channels, pattern, colors, settings.global, WASH_GRAIN_CSS_PX * dpr);
  resized.ctx.putImageData(pixels, 0, 0);
  return Object.assign(resized.canvas, { renderBackend: 'CPU' as const });
}
