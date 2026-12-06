import { luminance } from './color';
import type { SourceImage } from './types';

export const CORS_ERROR = 'Billedet kunne ikke læses som pixels pga. CORS — hent det lokalt eller upload det';
const fileKeys = new WeakMap<File, string>();
let nextFileKey = 0;

export function sourceKey(input: string | File): string {
  if (typeof input === 'string') return new URL(input, document.baseURI).href;
  let key = fileKeys.get(input);
  if (!key) {
    key = `upload:${++nextFileKey}`;
    fileKeys.set(input, key);
  }
  return key;
}

function readImage(url: string, cors: boolean): Promise<HTMLImageElement> {
  const image = new Image();
  if (cors) image.crossOrigin = 'anonymous';
  return new Promise((resolve, reject) => {
    image.onload = () => resolve(image);
    image.onerror = () => reject(new Error('Billedfilen mangler eller kan ikke åbnes.'));
    image.src = url;
  });
}

export async function loadSource(input: string | File): Promise<SourceImage> {
  const key = sourceKey(input);
  const localFile = typeof input !== 'string';
  const url = localFile ? URL.createObjectURL(input) : key;
  const external = /^https?:/.test(url) && new URL(url).origin !== window.location.origin;
  const dispose = () => { if (localFile) URL.revokeObjectURL(url); };
  try {
    let pixelError: string | undefined;
    const image = await readImage(url, external).catch(error => {
      if (!external) throw error;
      pixelError = CORS_ERROR;
      return readImage(url, false);
    });
    return { key, url, image, width: image.naturalWidth, height: image.naturalHeight, pixelError, dispose };
  } catch (error) {
    dispose();
    throw error;
  }
}

export function pixelWidth(targetW: number, dpr: number): number {
  const width = Math.round(targetW * dpr);
  if (!Number.isSafeInteger(width) || width < 1) throw new Error('Billedbredden skal være mindst én pixel.');
  return width;
}

export function makeCanvas(width: number, height: number, readOften = false) {
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext('2d', { willReadFrequently: readOften });
  if (!ctx) throw new Error('Browseren kunne ikke oprette et lærred i denne størrelse.');
  ctx.imageSmoothingQuality = 'high';
  return { canvas, ctx };
}

export async function resizeSource(source: SourceImage, targetW: number, dpr: number) {
  if (source.pixelError) throw new Error(source.pixelError);
  const width = pixelWidth(targetW, dpr);
  const height = Math.max(1, Math.round(width * source.height / source.width));
  const result = makeCanvas(width, height, true);

  if (typeof createImageBitmap === 'function' && width < source.width && height <= source.height) {
    let bitmap: ImageBitmap | undefined;
    try {
      bitmap = await createImageBitmap(source.image, { resizeWidth: width, resizeHeight: height, resizeQuality: 'high' });
      result.ctx.drawImage(bitmap, 0, 0, width, height);
      return result;
    } catch {
      // Nogle browsere understøtter ikke resize af alle billedformater.
    } finally {
      bitmap?.close();
    }
  }

  let image: CanvasImageSource = source.image;
  let w = source.width;
  let h = source.height;
  while (w > width * 2 || h > height * 2) {
    w = Math.max(width, Math.ceil(w / 2));
    h = Math.max(height, Math.ceil(h / 2));
    const step = makeCanvas(w, h);
    step.ctx.drawImage(image, 0, 0, w, h);
    image = step.canvas;
  }
  result.ctx.drawImage(image, 0, 0, width, height);
  return result;
}

export function readPixels(ctx: CanvasRenderingContext2D): ImageData {
  try {
    return ctx.getImageData(0, 0, ctx.canvas.width, ctx.canvas.height);
  } catch (error) {
    if (error instanceof DOMException && error.name === 'SecurityError') throw new Error(CORS_ERROR);
    throw error;
  }
}

export async function getPixels(source: SourceImage, targetW: number, dpr: number): Promise<ImageData> {
  return readPixels((await resizeSource(source, targetW, dpr)).ctx);
}

export function pixelLuminance(data: Uint8ClampedArray, index: number): number {
  return luminance(data[index], data[index + 1], data[index + 2]) / 255;
}
