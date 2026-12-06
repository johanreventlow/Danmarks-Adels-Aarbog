import { clamp } from '../color';
import { sampleLut } from '../palette';
import { makeCanvas, pixelLuminance, readPixels, resizeSource } from '../source';
import { buildToneLut } from '../tone';
import type { CssSettings, GlobalSettings, MethodDescriptor } from '../types';

export function cssFilterString(css: CssSettings): string {
  return [
    `grayscale(${css.grayscale})`, `sepia(${css.sepia})`, `brightness(${css.brightness})`,
    `contrast(${css.contrast})`, `saturate(${css.saturate})`, `hue-rotate(${css.hueRotate % 360}deg)`,
  ].join(' ');
}

export function cssToneLut(global: GlobalSettings): Uint8ClampedArray | undefined {
  if (global.brightness === 0 && global.contrast === 0 && global.gamma === 1 && global.inkIntensity === 1) {
    return undefined;
  }
  const tone = buildToneLut(global, global.inkIntensity);
  return Uint8ClampedArray.from({ length: 256 * 3 }, (_, i) => tone[Math.floor(i / 3)] * 255);
}

type Matrix = readonly number[];
const GRAY = [0.2126, 0.7152, 0.0722, 0.2126, 0.7152, 0.0722, 0.2126, 0.7152, 0.0722];
const SEPIA = [0.393, 0.769, 0.189, 0.349, 0.686, 0.168, 0.272, 0.534, 0.131];
const SATURATION = [0.213, 0.715, 0.072, 0.213, 0.715, 0.072, 0.213, 0.715, 0.072];
const HUE_SINE = [-0.213, -0.715, 0.928, 0.143, 0.14, -0.283, -0.787, 0.715, 0.072];

function interpolateMatrix(base: Matrix, amount: number): Matrix {
  return base.map((value, i) => value * amount + (i % 4 === 0 ? 1 - amount : 0));
}

function hueMatrix(degrees: number): Matrix {
  const angle = (degrees % 360) * Math.PI / 180;
  const cos = Math.cos(angle);
  const sin = Math.sin(angle);
  return SATURATION.map((base, i) => base + ((i % 4 === 0 ? 1 : 0) - base) * cos + HUE_SINE[i] * sin);
}

function transform(rgb: number[], matrix: Matrix): void {
  const [r, g, b] = rgb;
  for (let c = 0; c < 3; c++) {
    const i = c * 3;
    rgb[c] = clamp(matrix[i] * r + matrix[i + 1] * g + matrix[i + 2] * b);
  }
}

export function applyCssFilters(data: Uint8ClampedArray, settings: CssSettings): void {
  const gray = interpolateMatrix(GRAY, settings.grayscale);
  const sepia = interpolateMatrix(SEPIA, settings.sepia);
  const saturation = interpolateMatrix(SATURATION, 1 - settings.saturate);
  const hue = hueMatrix(settings.hueRotate);
  const rgb = [0, 0, 0];
  for (let i = 0; i < data.length; i += 4) {
    for (let c = 0; c < 3; c++) rgb[c] = data[i + c] / 255;
    transform(rgb, gray);
    transform(rgb, sepia);
    for (let c = 0; c < 3; c++) {
      const light = clamp(rgb[c] * settings.brightness);
      rgb[c] = clamp((light - 0.5) * settings.contrast + 0.5);
    }
    transform(rgb, saturation);
    transform(rgb, hue);
    for (let c = 0; c < 3; c++) data[i + c] = rgb[c] * 255;
  }
}

export const css: MethodDescriptor = {
  id: 'css', letter: 'B', title: 'CSS-filtre', kind: 'dom', available: true,
  description: 'Kombinerer gråtone, sepia og CSS-farvefiltre.',
  paramsKey: ({ global, methods }) => ({
    css: methods.css, brightness: global.brightness, contrast: global.contrast,
    gamma: global.gamma, inkIntensity: global.inkIntensity, opacity: global.opacity,
  }),
  async renderToCanvas(source, settings, width, dpr) {
    const base = await resizeSource(source, width, dpr);
    const tone = cssToneLut(settings.global);
    if (tone) {
      const pixels = readPixels(base.ctx);
      for (let i = 0; i < pixels.data.length; i += 4) {
        const value = sampleLut(tone, pixelLuminance(pixels.data, i), 0);
        pixels.data[i] = pixels.data[i + 1] = pixels.data[i + 2] = value;
      }
      base.ctx.putImageData(pixels, 0, 0);
    }

    const { canvas, ctx } = makeCanvas(base.canvas.width, base.canvas.height);
    if (typeof ctx.filter === 'string') {
      ctx.filter = cssFilterString(settings.methods.css);
      if (ctx.filter !== 'none') {
        ctx.globalAlpha = settings.global.opacity;
        ctx.drawImage(base.canvas, 0, 0);
        return canvas;
      }
    }
    const pixels = readPixels(base.ctx);
    applyCssFilters(pixels.data, settings.methods.css);
    for (let i = 3; i < pixels.data.length; i += 4) pixels.data[i] *= settings.global.opacity;
    ctx.putImageData(pixels, 0, 0);
    return canvas;
  },
};
