import { grainAmount, grainAt } from '../gradient-grain';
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
    ink: global.ink, background: global.background, brightness: global.brightness, contrast: global.contrast,
    gamma: global.gamma, inkIntensity: global.inkIntensity, opacity: global.opacity, blend: global.blend,
  }),
  async renderToCanvas(source, settings, width, dpr, mode) {
    const pixels = await getPixels(source, width, dpr);
    const lut = gradientLut(settings, mode);
    const { data } = pixels;
    const { grainSize } = settings.methods.gradient;
    const amount = grainAmount(settings.methods.gradient);
    // Kornet måles i CSS-px, så det har samme størrelse som i visningen uanset skærmens pixeltæthed.
    const perCss = pixels.width / width;
    for (let i = 0; i < data.length; i += 4) {
      let l = pixelLuminance(data, i);
      if (amount > 0) {
        const p = i / 4;
        const x = (p % pixels.width + 0.5) / perCss;
        const y = (Math.floor(p / pixels.width) + 0.5) / perCss;
        l = Math.min(1, Math.max(0, l + amount * (2 * grainAt(x, y, grainSize) - 1)));
      }
      for (let c = 0; c < 3; c++) data[i + c] = sampleLut(lut, l, c);
      data[i + 3] *= settings.global.opacity;
    }
    const { canvas, ctx } = makeCanvas(pixels.width, pixels.height);
    ctx.putImageData(pixels, 0, 0);
    return canvas;
  },
};
