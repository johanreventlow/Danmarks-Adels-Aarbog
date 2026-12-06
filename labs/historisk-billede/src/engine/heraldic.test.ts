import { afterEach, describe, expect, it, vi } from 'vitest';
import { renderKey } from './cache';
import { hexToRgb, linearRgbToOklab, srgbToLinear } from './color';
import type { Oklab } from './color';
import { defaultHeraldic } from './line-settings';
import { analyzePixels, clearAnalysisCache } from './methods/heraldic/analyze';
import type { PixelData } from './methods/heraldic/blend';
import { classify, isUncertain, resolveClusters } from './methods/heraldic/classify';
import { clearHeraldicCaches } from './methods/heraldic';
import { labelPixels } from './methods/heraldic/labels';
import { buildSpec, coverage, patternKind } from './methods/heraldic/patterns';
import { planLayers, renderHeraldicPixels } from './methods/heraldic/render';
import type { HeraldicColors } from './methods/heraldic/render';
import { presets } from './presets';
import { profiles } from './profiles';
import { getMethod } from './registry';
import { mergeSettings, parseSettings, serializeSettings } from './settings-io';
import type { HeraldicSettings, SourceImage, Tincture } from './types';

const lab = (hex: string): Oklab => {
  const [r, g, b] = hexToRgb(hex);
  return linearRgbToOklab([srgbToLinear(r / 255), srgbToLinear(g / 255), srgbToLinear(b / 255)]);
};

function image(width: number, height: number, paint: (x: number, y: number) => string | undefined): PixelData {
  const data = new Uint8ClampedArray(width * height * 4);
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const color = paint(x, y);
      if (!color) continue;
      data.set([...hexToRgb(color), 255], (y * width + x) * 4);
    }
  }
  return { data, width, height };
}

const lut = (): Uint8ClampedArray => Uint8ClampedArray.from({ length: 768 }, (_, i) => Math.floor(i / 3));
const colors: HeraldicColors = {
  ink: [0, 0, 0], paper: [255, 255, 255], tone: lut(),
  fills: { sølv: [240, 240, 240], guld: [226, 184, 18], rød: [200, 32, 42], blå: [43, 95, 168], sort: [26, 26, 26], grøn: [31, 138, 58], purpur: [123, 42, 127] },
};
const global = { opacity: 1, inkIntensity: 1 };
const settings = (change: Partial<HeraldicSettings> = {}): HeraldicSettings => ({
  ...defaultHeraldic, spacing: 3, minPeriodPx: 1, latticeApplyTo: [...defaultHeraldic.latticeApplyTo], patternOverrides: {}, overrides: {}, ...change,
});

function render(pixels: PixelData, s: HeraldicSettings, dpr = 1) {
  const analysis = analyzePixels(pixels);
  const labels = labelPixels(pixels, analysis);
  const copy: PixelData = { ...pixels, data: pixels.data.slice() };
  renderHeraldicPixels(copy, analysis, labels, s, dpr, colors, global);
  return { analysis, labels, out: copy };
}

describe('Klassifikation af klyngecentroider', () => {
  it.each([
    ['#ffffff', 'sølv'], ['#f2c200', 'guld'], ['#d0161e', 'rød'], ['#1f5fb4', 'blå'],
    ['#111111', 'sort'], ['#138a36', 'grøn'], ['#7b2a7f', 'purpur'],
  ])('%s er %s med tillid over 0,6', (hex, tincture) => {
    const result = classify(lab(hex));
    expect(result.best.category).toBe(tincture);
    expect(result.best.confidence).toBeGreaterThan(0.6);
    expect(isUncertain(result, defaultHeraldic.uncertaintyThreshold)).toBe(false);
  });

  // Digitale våbentegninger bruger ofte mørkegrå for sort, så konturer og detaljer kan ses.
  it.each(['#333333', '#3c3c3c', '#444444', '#3a3c3e'])('mørkegrå %s er sikker sort', hex => {
    const result = classify(lab(hex));
    expect(result.best.category).toBe('sort');
    expect(isUncertain(result, defaultHeraldic.uncertaintyThreshold)).toBe(false);
  });

  it('mellemgrå er ikke sort', () => {
    expect(classify(lab('#777777')).best.category === 'sort'
      && !isUncertain(classify(lab('#777777')), defaultHeraldic.uncertaintyThreshold)).toBe(false);
  });

  it.each(['#9a9a9a', '#e8892a'])('%s er usikker og har to kandidater', hex => {
    const result = classify(lab(hex));
    expect(isUncertain(result, defaultHeraldic.uncertaintyThreshold)).toBe(true);
    expect(result.second).toBeDefined();
  });

  it('brun hører til natur/ukendt', () => {
    const result = classify(lab('#7a4b2a'));
    expect(result.best.category).toBe('natur');
    expect(result.best.confidence).toBeGreaterThan(0.6);
  });

  it('manuel overstyring via centroid-hex vinder over automatikken', () => {
    const pixels = image(40, 40, () => '#d0161e');
    const analysis = analyzePixels(pixels);
    const [cluster] = analysis.clusters;
    expect(cluster.hex).toMatch(/^#[0-9a-f]{6}$/);
    expect(resolveClusters(analysis, { overrides: {}, uncertaintyThreshold: 0.45 })[0].category).toBe('rød');
    const forced = resolveClusters(analysis, { overrides: { [cluster.hex]: 'blå' }, uncertaintyThreshold: 0.45 })[0];
    expect(forced).toMatchObject({ category: 'blå', overridden: true, uncertain: false });
    expect(resolveClusters(analysis, { overrides: { [cluster.hex]: 'natur' }, uncertaintyThreshold: 0.45 })[0].category).toBe('natur');
  });
});

describe('Klyngeanalyse', () => {
  it('finder de rene flader og er deterministisk', () => {
    const pixels = image(60, 40, x => x < 20 ? '#d0161e' : x < 40 ? '#1f5fb4' : '#ffffff');
    const first = analyzePixels(pixels);
    expect(first.clusters.map(c => c.hex).sort()).toEqual(['#1f5fb4', '#d0161e', '#ffffff']);
    expect(analyzePixels(pixels)).toEqual(first);
    expect(first.clusters.reduce((sum, c) => sum + c.share, 0)).toBeCloseTo(1, 5);
  });

  it('danner ikke falske klynger af antialiaserede overgange', () => {
    const pixels = image(60, 30, x => x < 30 ? '#d0161e' : '#1f5fb4');
    for (let y = 0; y < 30; y++) pixels.data.set([115, 60, 112, 255], (y * 60 + 29) * 4);
    expect(analyzePixels(pixels).clusters).toHaveLength(2);
  });

  it('klarer helt gennemsigtige billeder og ensfarvede billeder', () => {
    expect(analyzePixels({ data: new Uint8ClampedArray(16 * 4), width: 4, height: 4 }).clusters).toEqual([]);
    expect(analyzePixels(image(8, 8, () => '#138a36')).clusters).toHaveLength(1);
  });
});

describe('Mønstre og retninger', () => {
  const s = settings();
  const spec = (tincture: Tincture) => buildSpec(patternKind(tincture, s), s, 1);
  const along = (tincture: Tincture, step: (i: number) => [number, number]) =>
    Array.from({ length: 24 }, (_, i) => { const [x, y] = step(i); return coverage(spec(tincture), 40.5 + x, 40.5 + y); });
  const constant = (values: number[]) => Math.max(...values) - Math.min(...values) < 1e-9;

  it('grøn er konstant langs (i, i) og varierer langs (i, −i); purpur omvendt', () => {
    expect(constant(along('grøn', i => [i, i]))).toBe(true);
    expect(constant(along('grøn', i => [i, -i]))).toBe(false);
    expect(constant(along('purpur', i => [i, -i]))).toBe(true);
    expect(constant(along('purpur', i => [i, i]))).toBe(false);
  });

  it('rød er lodret og blå vandret', () => {
    expect(constant(along('rød', i => [0, i]))).toBe(true);
    expect(constant(along('rød', i => [i, 0]))).toBe(false);
    expect(constant(along('blå', i => [i, 0]))).toBe(true);
    expect(constant(along('blå', i => [0, i]))).toBe(false);
  });

  it('sølv er uskraveret, guld er prikker, sort er krydsskravering eller dækkende', () => {
    expect(patternKind('sølv', s)).toBe('none');
    expect(patternKind('guld', s)).toBe('dots');
    expect(patternKind('sort', s)).toBe('cross');
    expect(patternKind('sort', { ...s, blackMode: 'dækkende' })).toBe('solid');
  });

  it('diamantgitter: rhomber ca. 2,5 gange så høje som brede, forankret globalt', () => {
    const lattice = buildSpec('lattice', s, 1);
    const height = s.latticeCell / Math.tan(s.latticeAngle * Math.PI / 180);
    expect(height / s.latticeCell).toBeCloseTo(2.47, 1);
    for (const [x, y] of [[3.5, 7.5], [20.5, 11.5], [9.5, 40.5]]) {
      expect(coverage(lattice, x + s.latticeCell, y)).toBeCloseTo(coverage(lattice, x, y), 6);
      expect(coverage(lattice, x, y + height)).toBeCloseTo(coverage(lattice, x, y), 6);
    }
  });

  it('pr.-tinktur-overstyring og gittersæt vælger mønster', () => {
    expect(patternKind('rød', { ...s, patternOverrides: { rød: 'diamantgitter' } })).toBe('lattice');
    expect(patternKind('blå', { ...s, patternOverrides: { rød: 'diamantgitter' } })).toBe('horizontal');
    expect(patternKind('rød', { ...s, patternOverrides: { rød: 'ingen' } })).toBe('none');
    expect(patternKind('rød', { ...s, patternSet: 'diamantgitter' })).toBe('lattice');
    expect(patternKind('sølv', { ...s, patternSet: 'diamantgitter' })).toBe('none');
    expect(patternKind('blå', { ...s, patternSet: 'diamantgitter', latticeApplyTo: ['rød'] })).toBe('horizontal');
  });
});

describe('Streger, flader og rendering', () => {
  // Rødt skjold med en 2 px bred sort streg og en stor sort flade.
  const scene = image(120, 120, (x, y) => {
    if (y >= 20 && y <= 21) return '#111111';
    if (x >= 60 && x < 110 && y >= 60 && y < 110) return '#111111';
    return '#d0161e';
  });

  it('en tynd sort streg forbliver dækkende blæk, en stor sort flade får sort-mønstret', () => {
    const analysis = analyzePixels(scene);
    const plan = planLayers(labelPixels(scene, analysis), analysis, settings(), 1);
    expect(plan.lineInk[20 * 120 + 30]).toBeGreaterThan(0.7);
    expect(plan.lineInk[85 * 120 + 85]).toBe(0);
    expect(plan.category[85 * 120 + 85]).toBe(4);

    const { out } = render(scene, settings());
    const stroke = out.data[(20 * 120 + 30) * 4];
    expect(stroke).toBeLessThan(40);
    let ink = 0;
    let paper = 0;
    for (let y = 70; y < 100; y++) {
      for (let x = 70; x < 100; x++) {
        const value = out.data[(y * 120 + x) * 4];
        if (value < 40) ink++;
        if (value > 215) paper++;
      }
    }
    expect(ink).toBeGreaterThan(100);
    expect(paper).toBeGreaterThan(100);
  });

  it('dækkende sort gør den store flade massiv', () => {
    const { out } = render(scene, settings({ blackMode: 'dækkende' }));
    for (const [x, y] of [[70, 70], [85, 85], [99, 99]]) expect(out.data[(y * 120 + x) * 4]).toBeLessThan(40);
  });

  it('sølv er papir og rød skraveres lodret', () => {
    const silver = render(image(80, 80, () => '#ffffff'), settings(), 1).out;
    expect(silver.data.every((v, i) => i % 4 === 3 || v === 255)).toBe(true);
    const red = render(image(120, 120, () => '#d0161e'), settings({ outlineWidth: 0 }), 1).out;
    const row = (y: number) => Array.from({ length: 120 }, (_, x) => red.data[(y * 120 + x) * 4]).join();
    expect(row(10)).toBe(row(33));
    expect(new Set(row(10).split(',')).size).toBeGreaterThanOrEqual(2);
  });

  it('fader til en flad tone ved miniaturer, så der ikke opstår moiré', () => {
    const { out } = render(image(64, 64, () => '#d0161e'), settings({ spacing: 5, minPeriodPx: 2.5, outlineWidth: 0 }));
    const values = new Set(Array.from({ length: 64 * 64 }, (_, i) => out.data[i * 4]));
    expect(values.size).toBe(1);
    expect([...values][0]).toBeLessThan(255);
  });

  it('gitter med tinkturfyld lader rødt stå under sorte linjer', () => {
    const s = settings({ patternOverrides: { rød: 'diamantgitter' }, latticeFill: 'tincture', outlineWidth: 0 });
    const { out } = render(image(100, 100, () => '#d0161e'), s);
    const pixels = Array.from({ length: 100 * 100 }, (_, i) => [out.data[i * 4], out.data[i * 4 + 1], out.data[i * 4 + 2]]);
    expect(pixels.some(([r, g, b]) => r === 200 && g === 32 && b === 42)).toBe(true);
    expect(pixels.some(([r]) => r < 40)).toBe(true);
  });

  it('markerer usikre områder med overlay, men ikke sikre', () => {
    const grey = image(60, 60, () => '#9a9a9a');
    const analysis = analyzePixels(grey);
    const labels = labelPixels(grey, analysis);
    const plain = { ...grey, data: grey.data.slice() };
    const marked = { ...grey, data: grey.data.slice() };
    renderHeraldicPixels(plain, analysis, labels, settings(), 1, colors, global, false);
    renderHeraldicPixels(marked, analysis, labels, settings(), 1, colors, global, true);
    expect(marked.data).not.toEqual(plain.data);
    const red = image(60, 60, () => '#d0161e');
    const redAnalysis = analyzePixels(red);
    const redLabels = labelPixels(red, redAnalysis);
    const a = { ...red, data: red.data.slice() };
    const b = { ...red, data: red.data.slice() };
    renderHeraldicPixels(a, redAnalysis, redLabels, settings(), 1, colors, global, false);
    renderHeraldicPixels(b, redAnalysis, redLabels, settings(), 1, colors, global, true);
    expect(a.data).toEqual(b.data);
  });

  it('enkeltpixel-støj fjernes af tinkturetiketterne', () => {
    const noisy = image(60, 60, (x, y) => (x === 30 && y === 30 ? '#1f5fb4' : x < 5 ? '#1f5fb4' : '#d0161e'));
    const labels = labelPixels(noisy, analyzePixels(noisy));
    expect(labels.cluster[30 * 60 + 30]).toBe(labels.cluster[31 * 60 + 31]);
  });
});

describe('Metode F som canvasmetode', () => {
  const source: SourceImage = {
    key: 'heraldisk-kontrol', url: '/k.png', image: document.createElement('img'), width: 256, height: 128, dispose() {},
  };
  const base = mergeSettings({ forceCpu: true, global: { ink: '#000000', paper: '#ffffff', blend: 'normal' } });

  function flatSource(tone: number, alpha = 255) {
    let result: ImageData | undefined;
    vi.stubGlobal('createImageBitmap', undefined);
    vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockImplementation(function (this: HTMLCanvasElement) {
      return {
        canvas: this,
        drawImage() {},
        getImageData(_x: number, _y: number, width: number, height: number) {
          const data = new Uint8ClampedArray(width * height * 4).fill(tone);
          for (let i = 3; i < data.length; i += 4) data[i] = alpha;
          return { data, width, height };
        },
        putImageData(pixels: ImageData) { result = pixels; },
      } as unknown as CanvasRenderingContext2D;
    });
    return () => result!;
  }

  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    clearHeraldicCaches();
    clearAnalysisCache();
  });

  it('er registreret og tilgængelig som profil og metode', () => {
    expect(getMethod('heraldic')).toMatchObject({ kind: 'canvas', available: true, letter: 'F' });
    expect(profiles.heraldic.method).toBe('heraldic');
  });

  it('bevarer alpha, også 0', async () => {
    for (const alpha of [0, 96]) {
      const pixels = flatSource(50, alpha);
      await getMethod('heraldic').renderToCanvas(source, base, 80, 1);
      expect(pixels().data.every((value, i) => i % 4 !== 3 || value === alpha)).toBe(true);
    }
  });

  it('rasteriserer i afrundet målbredde gange DPR og bevarer aspektforholdet', async () => {
    const pixels = flatSource(100);
    const canvas = await getMethod('heraldic').renderToCanvas(source, base, 81, 1.5);
    expect([canvas.width, canvas.height]).toEqual([122, 61]);
    expect([pixels().width, pixels().height]).toEqual([122, 61]);
    expect(canvas.renderBackend).toBe('CPU');
  });

  it('lader hvidt være papir', async () => {
    const pixels = flatSource(255);
    await getMethod('heraldic').renderToCanvas(source, mergeSettings({ forceCpu: true }), 80, 1);
    expect(pixels().data.every(value => value === 255)).toBe(true);
  });

  it('lægger alle heraldiske indstillinger i cache-nøglen', () => {
    const method = getMethod('heraldic');
    const key = renderKey(source, method, base, 80, 1);
    const changed = (change: Partial<HeraldicSettings>) =>
      renderKey(source, method, mergeSettings({ methods: { heraldic: change } }, base), 80, 1);
    expect(changed({ spacing: 9 })).not.toBe(key);
    expect(changed({ overrides: { '#d0161e': 'blå' } })).not.toBe(key);
    expect(changed({ showUncertain: true })).not.toBe(key);
    expect(changed({ patternOverrides: { rød: 'diamantgitter' } })).not.toBe(key);
  });
});

describe('Heraldiske indstillinger i JSON og forvalg', () => {
  it('bevarer overstyringer, mønsteroverstyringer og gitterindstillinger gennem JSON', () => {
    const settings = mergeSettings({
      methods: {
        heraldic: {
          patternSet: 'diamantgitter', latticeFill: 'tincture', latticeAngle: 30, latticeApplyTo: ['rød', 'blå'],
          patternOverrides: { rød: 'diamantgitter', grøn: 'ingen' }, overrides: { '#d0161e': 'blå', '#7a4b2a': 'natur' },
          showUncertain: true, blackMode: 'dækkende',
        },
      },
    });
    expect(parseSettings(serializeSettings(settings))).toEqual(settings);
  });

  it('afviser ugyldige heraldiske værdier', () => {
    expect(() => parseSettings('{"version":1,"methods":{"heraldic":{"overrides":{"rød":"blå"}}}}')).toThrow(/#rrggbb/);
    expect(() => parseSettings('{"version":1,"methods":{"heraldic":{"overrides":{"#d0161e":"gul"}}}}')).toThrow(/Tinktur/);
    expect(() => parseSettings('{"version":1,"methods":{"heraldic":{"spacing":100}}}')).toThrow(/Skraveringsafstand/);
    expect(() => parseSettings('{"version":1,"methods":{"heraldic":{"patternSet":"x"}}}')).toThrow(/Mønstersæt/);
  });

  it('har de fire heraldiske forvalg, og de kan indlæses', () => {
    const titles = presets.filter(preset => preset.method === 'heraldic').map(preset => preset.title);
    expect(titles).toEqual([
      'Heraldisk — Petra Sancta', 'Heraldisk — dækkende sort', 'Heraldisk — diamantgitter (rød)',
      'Heraldisk — diamantgitter på papir',
    ]);
    for (const preset of presets) {
      const merged = mergeSettings(preset.settings);
      expect(parseSettings(serializeSettings(merged))).toEqual(merged);
    }
    expect(mergeSettings(presets.find(p => p.title.endsWith('(rød)'))!.settings).methods.heraldic)
      .toMatchObject({ patternOverrides: { rød: 'diamantgitter' }, latticeFill: 'tincture' });
  });
});
