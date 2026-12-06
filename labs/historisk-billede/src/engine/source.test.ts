import { afterEach, describe, expect, it, vi } from 'vitest';
import { CORS_ERROR, getPixels, loadSource, pixelWidth } from './source';

function mockImages(shouldFail: (cors: string | null) => boolean) {
  const requests: { url: string; cors: string | null }[] = [];
  class MockImage {
    crossOrigin: string | null = null;
    naturalWidth = 640;
    naturalHeight = 320;
    onload?: () => void;
    onerror?: () => void;
    set src(url: string) {
      requests.push({ url, cors: this.crossOrigin });
      queueMicrotask(() => {
        if (shouldFail(this.crossOrigin)) this.onerror?.();
        else this.onload?.();
      });
    }
  }
  vi.stubGlobal('Image', MockImage);
  return requests;
}

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe('Billedkilder', () => {
  it('forsøger anonyme pixels, men bevarer DOM-billedet ved CORS-afvisning', async () => {
    const requests = mockImages(cors => cors === 'anonymous');
    const url = 'https://eksempel.invalid/vaben.png';
    const source = await loadSource(url);
    expect(requests).toEqual([{ url, cors: 'anonymous' }, { url, cors: null }]);
    expect(source).toMatchObject({ url, pixelError: CORS_ERROR, width: 640, height: 320 });
    await expect(getPixels(source, 128, 2)).rejects.toThrow(CORS_ERROR);
  });

  it('frigiver objekt-URL både efter brug og ved fejlet indlæsning', async () => {
    const create = vi.fn(() => 'blob:kontrol');
    const revoke = vi.fn();
    class MockURL extends URL {
      static createObjectURL = create;
      static revokeObjectURL = revoke;
    }
    vi.stubGlobal('URL', MockURL);
    mockImages(() => false);
    const file = new File(['kontrol'], 'kontrol.png', { type: 'image/png' });
    const source = await loadSource(file);
    source.dispose();
    expect(create).toHaveBeenCalledWith(file);
    expect(revoke).toHaveBeenCalledOnce();
    mockImages(() => true);
    await expect(loadSource(file)).rejects.toThrow('Billedfilen mangler');
    expect(revoke).toHaveBeenCalledTimes(2);
  });

  it('bevarer aspektforhold og præcis pixelbredde ved canvas-reserven', async () => {
    mockImages(() => false);
    vi.stubGlobal('createImageBitmap', vi.fn().mockRejectedValue(new Error('Resize understøttes ikke')));
    const draws: [number, number][] = [];
    vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockImplementation(function (this: HTMLCanvasElement) {
      return {
        canvas: this,
        drawImage: (_image: CanvasImageSource, _x: number, _y: number, width: number, height: number) => {
          draws.push([width, height]);
        },
        getImageData: (_x: number, _y: number, width: number, height: number) => ({ width, height }),
      } as CanvasRenderingContext2D;
    });
    const source = await loadSource('/kontrol.png');
    const pixels = await getPixels(source, 80, 1.25);
    expect([pixels.width, pixels.height]).toEqual([100, 50]);
    expect(draws).toEqual([[320, 160], [160, 80], [100, 50]]);
  });

  it('afrunder målbredden efter DPR', () => {
    expect(pixelWidth(128, 1.25)).toBe(160);
    expect(pixelWidth(81, 1.5)).toBe(122);
    expect(() => pixelWidth(0, 2)).toThrow('mindst én pixel');
  });
});
