import { clamp, hexToRgb } from './color';
import { makeCanvas } from './source';
import type { GlobalSettings } from './types';

const SIZE = 256;
const SEED = 72419;

function noise(x: number, y: number, seed: number): number {
  let n = Math.imul(x + seed, 374761393) + Math.imul(y, 668265263);
  n = Math.imul(n ^ (n >>> 13), 1274126177);
  return ((n ^ (n >>> 16)) >>> 0) / 0xffffffff;
}

const wrap = (n: number, period: number): number => ((n % period) + period) % period;
const smooth = (t: number): number => t * t * (3 - 2 * t);

function valueNoise(x: number, y: number, cellsX: number, cellsY: number, seed: number): number {
  const px = x * cellsX / SIZE;
  const py = y * cellsY / SIZE;
  const ix = Math.floor(px);
  const iy = Math.floor(py);
  const fx = smooth(px - ix);
  const fy = smooth(py - iy);
  const a = noise(wrap(ix, cellsX), wrap(iy, cellsY), seed);
  const b = noise(wrap(ix + 1, cellsX), wrap(iy, cellsY), seed);
  const c = noise(wrap(ix, cellsX), wrap(iy + 1, cellsY), seed);
  const d = noise(wrap(ix + 1, cellsX), wrap(iy + 1, cellsY), seed);
  return a * (1 - fx) * (1 - fy) + b * fx * (1 - fy) + c * (1 - fx) * fy + d * fx * fy;
}

function paperNoise(seed: number): Float32Array {
  return Float32Array.from({ length: SIZE ** 2 }, (_, index) => {
    const x = index % SIZE;
    const y = Math.floor(index / SIZE);
    const coarse = valueNoise(x, y, 4, 4, seed);
    const middle = valueNoise(x, y, 16, 16, seed + 1);
    const fine = valueNoise(x, y, 64, 64, seed + 2);
    const fibre = valueNoise(x + y, y, 96, 20, seed + 3);
    return (coarse - 0.5) * 23 + (middle - 0.5) * 16 + (fine - 0.5) * 12
      - Math.max(0, fibre - 0.62) * 45 + (noise(x, y, seed + 4) - 0.5) * 12;
  });
}

let defaultNoise: Float32Array | undefined;

export function createPaperTexture(paper: string, strength: number, seed = SEED): HTMLCanvasElement {
  const { canvas, ctx } = makeCanvas(SIZE, SIZE);
  const pixels = ctx.createImageData(SIZE, SIZE);
  const base = hexToRgb(paper);
  const texture = seed === SEED ? (defaultNoise ??= paperNoise(SEED)) : paperNoise(seed);
  for (let i = 0; i < texture.length; i++) {
    for (let c = 0; c < 3; c++) pixels.data[i * 4 + c] = base[c] + texture[i] * clamp(strength);
    pixels.data[i * 4 + 3] = 255;
  }
  ctx.putImageData(pixels, 0, 0);
  return canvas;
}

interface PaperTexture {
  canvas: HTMLCanvasElement;
  url?: string;
}

const textures = new Map<string, PaperTexture>();

function getTexture(paper: string, strength: number): PaperTexture {
  const key = `${paper}|${strength}`;
  const existing = textures.get(key);
  const texture = existing ?? { canvas: createPaperTexture(paper, strength) };
  textures.delete(key);
  textures.set(key, texture);
  if (textures.size > 3) {
    const oldest = textures.keys().next();
    if (!oldest.done) textures.delete(oldest.value);
  }
  return texture;
}

export const backgroundColor = (s: GlobalSettings): string =>
  s.background === 'white' ? '#ffffff' : s.paper;

export function backgroundCss(settings: GlobalSettings): { backgroundColor: string; backgroundImage?: string } {
  const color = backgroundColor(settings);
  if (settings.background !== 'textured' || settings.paperTexture === 0) return { backgroundColor: color };
  const texture = getTexture(settings.paper, settings.paperTexture);
  texture.url ??= texture.canvas.toDataURL();
  return { backgroundColor: color, backgroundImage: `url("${texture.url}")` };
}

export function paintBackground(ctx: CanvasRenderingContext2D, settings: GlobalSettings, dpr: number): void {
  ctx.fillStyle = backgroundColor(settings);
  if (settings.background === 'textured' && settings.paperTexture !== 0) {
    const pattern = ctx.createPattern(getTexture(settings.paper, settings.paperTexture).canvas, 'repeat');
    if (pattern) {
      if (dpr !== 1) pattern.setTransform(new DOMMatrix().scale(dpr));
      ctx.fillStyle = pattern;
    }
  }
  ctx.fillRect(0, 0, ctx.canvas.width, ctx.canvas.height);
}
