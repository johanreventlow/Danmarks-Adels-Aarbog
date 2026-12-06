import { resizeSource } from '../source';
import type { MethodDescriptor } from '../types';

export const original: MethodDescriptor = {
  id: 'original', letter: 'A', title: 'Original', description: 'Billedet, som det er indlæst.',
  kind: 'dom', available: true,
  async renderToCanvas(source, _settings, width, dpr) {
    return (await resizeSource(source, width, dpr)).canvas;
  },
  paramsKey: () => ({}),
};
