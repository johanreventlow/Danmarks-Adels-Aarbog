import { gradientLut, sampleLut } from '../palette';
import { getPixels, makeCanvas, pixelLuminance } from '../source';
import type { MethodDescriptor } from '../types';

export const LUMA_MATRIX = [
  '0.2126 0.7152 0.0722 0 0',
  '0.2126 0.7152 0.0722 0 0',
  '0.2126 0.7152 0.0722 0 0',
  '0 0 0 1 0',
].join(' ');

export const gradient: MethodDescriptor = {
  id: 'gradient', letter: 'C', title: 'Gradientkort', kind: 'dom', available: true,
  description: 'Fra blæk i skyggerne til papir i højlysene, med en redigerbar palette.',
  paramsKey: ({ global, methods }) => ({
    ...methods.gradient,
    ink: global.ink, paper: global.paper, brightness: global.brightness, contrast: global.contrast,
    gamma: global.gamma, inkIntensity: global.inkIntensity, opacity: global.opacity, blend: global.blend,
    white: global.background === 'white',
  }),
  async renderToCanvas(source, settings, width, dpr, mode) {
    const pixels = await getPixels(source, width, dpr);
    const lut = gradientLut(settings, mode);
    const { data } = pixels;
    for (let i = 0; i < data.length; i += 4) {
      const l = pixelLuminance(data, i);
      for (let c = 0; c < 3; c++) data[i + c] = sampleLut(lut, l, c);
      data[i + 3] *= settings.global.opacity;
    }
    const { canvas, ctx } = makeCanvas(pixels.width, pixels.height);
    ctx.putImageData(pixels, 0, 0);
    return canvas;
  },
};
