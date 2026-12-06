import { paintBackground } from './paper';
import { CORS_ERROR, makeCanvas } from './source';
import { effectiveBlend } from './theme';
import type { ExportMode, LabSettings, MethodDescriptor, SourceImage } from './types';

export async function exportPng(
  source: SourceImage, method: MethodDescriptor, settings: LabSettings,
  width: number, mode: ExportMode, dpr = 1,
): Promise<Blob> {
  const image = await method.renderToCanvas(source, settings, width, dpr, mode);
  let output = image;
  if (mode === 'shown') {
    const { canvas, ctx } = makeCanvas(image.width, image.height);
    paintBackground(ctx, settings.global, dpr);
    // Mørk flade: trykket ligger på lyst papir og blandes normalt (effectiveBlend), kanten er kun til visning.
    if (method.id !== 'original') ctx.globalCompositeOperation = effectiveBlend(settings.global) === 'multiply' ? 'multiply' : 'source-over';
    ctx.drawImage(image, 0, 0);
    output = canvas;
  }
  return new Promise((resolve, reject) => {
    try {
      output.toBlob(blob => blob ? resolve(blob) : reject(new Error('PNG-filen kunne ikke dannes.')), 'image/png');
    } catch (error) {
      reject(error instanceof DOMException && error.name === 'SecurityError' ? new Error(CORS_ERROR) : error);
    }
  });
}
