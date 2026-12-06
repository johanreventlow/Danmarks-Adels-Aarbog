import type { RendererCache } from './cache';

export const nextFrame = (): Promise<number> => new Promise(resolve => requestAnimationFrame(resolve));

export async function synchronize(container: HTMLElement, include: (node: Element) => boolean): Promise<void> {
  const elements = Array.from(container.querySelectorAll('img, svg image, canvas')).filter(include);
  await Promise.all(elements.map(async element => {
    if (element instanceof HTMLImageElement && element.decode) await element.decode().catch(() => undefined);
    // Dekodning af SVG image håndteres via komponentens load-hændelse.
  }));
  await nextFrame();
  for (const element of elements) {
    element.getBoundingClientRect();
    if (element instanceof HTMLCanvasElement) element.getContext('2d')?.getImageData(0, 0, 1, 1);
  }
  await nextFrame();
}

export function memoryEstimate(cache: RendererCache) {
  const memory = (performance as Performance & { memory?: { usedJSHeapSize: number } }).memory;
  return memory
    ? { bytes: memory.usedJSHeapSize, source: 'JavaScript-heap' }
    : { bytes: cache.stats().bytes, source: 'Bitmap-cache' };
}
