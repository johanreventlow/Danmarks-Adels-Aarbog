import { describe, expect, it } from 'vitest';
import { RenderCache, renderKey, stableHash } from './cache';
import { gradient } from './methods/svg-gradient-map';
import { DEFAULT_SETTINGS, mergeSettings } from './settings-io';
import type { SourceImage } from './types';

describe('Render-cache', () => {
  it('smider den mindst nyligt brugte post ud og tæller opslag', () => {
    const cache = new RenderCache<number>(2, 100);
    cache.set('a', 1, 20);
    cache.set('b', 2, 30);
    expect(cache.get('a')).toBe(1);
    cache.set('c', 3, 40);
    expect(cache.get('b')).toBeUndefined();
    expect(cache.get('a')).toBe(1);
    expect(cache.stats()).toEqual({ hits: 2, misses: 1, bytes: 60, entries: 2 });
  });

  it('bruger også bytegrænsen og bogfører erstatning', () => {
    const cache = new RenderCache<number>(10, 100);
    cache.set('a', 1, 20);
    cache.set('a', 2, 35);
    cache.set('b', 3, 65);
    cache.set('c', 4, 36);
    cache.set('d', 5, 101);
    expect(cache.get('a')).toBeUndefined();
    expect(cache.get('b')).toBeUndefined();
    expect(cache.get('c')).toBe(4);
    expect(cache.get('d')).toBeUndefined();
    expect(cache.stats().bytes).toBe(36);
  });

  it('har en stabil nøgle med metodeparametre, pixelbredde og DPR', () => {
    expect(stableHash({ b: 3, a: { x: 1, y: 2 } })).toBe(stableHash({ a: { y: 2, x: 1 }, b: 3 }));
    const source = { key: 'billede' } as SourceImage;
    const key = renderKey(source, gradient, DEFAULT_SETTINGS, 128, 2);
    expect(key).toBe(renderKey(source, gradient, mergeSettings({ methods: { css: { sepia: 0 } } }), 128, 2));
    expect(key).not.toBe(renderKey(source, gradient, mergeSettings({ global: { gamma: 2 } }), 128, 2));
    expect(key).not.toBe(renderKey(source, gradient, DEFAULT_SETTINGS, 256, 1));
  });
});
