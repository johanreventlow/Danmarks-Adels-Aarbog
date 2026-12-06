import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import * as source from '../../../packages/theme/src/index';
import { applyThemeVars, themeVars } from './lab/theme-vars';
import * as lab from './theme';

describe('Temaet', () => {
  it('importeres fra packages/theme som samme objekter (ingen kopi)', () => {
    expect(lab.color).toBe(source.color);
    expect(lab.fontFamily).toBe(source.fontFamily);
    expect(lab.radius).toBe(source.radius);
    expect(lab.shadow).toBe(source.shadow);
  });

  it('bliver til CSS-variabler med temaets værdier', () => {
    const vars = themeVars();
    expect(vars['--c-surface-raised']).toBe(source.color.surfaceRaised);
    expect(vars['--c-bordeaux-strong']).toBe(source.color.bordeauxStrong);
    expect(vars['--c-ink-muted-on-inverse']).toBe(source.color.inkMutedOnInverse);
    expect(vars['--font-serif']).toBe(source.fontFamily.serif);
    expect(vars['--radius-card']).toBe(`${source.radius.card}px`);
    expect(vars['--shadow-popover']).toBe(source.shadow.popover);
    expect(Object.keys(vars).filter(key => key.startsWith('--c-'))).toHaveLength(Object.keys(source.color).length);
  });

  it('stilarkene har ingen egne farvekoder, kun temaets variabler', () => {
    for (const file of ['lab/lab.css', 'components/historical-image.css']) {
      const css = readFileSync(new URL(file, import.meta.url), 'utf8').replace(/\/\*[\s\S]*?\*\//g, '');
      expect(css, file).not.toMatch(/#[0-9a-f]{3,8}\b/i);
      expect(css, file).not.toMatch(/\brgba?\(|\bhsla?\(/i);
    }
  });

  it('skrives på rodelementet', () => {
    const root = document.createElement('div');
    applyThemeVars(root);
    expect(root.style.getPropertyValue('--c-gold-ink')).toBe(source.color.goldInk);
  });
});
