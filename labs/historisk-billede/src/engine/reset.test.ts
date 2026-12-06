import { describe, expect, it } from 'vitest';
import {
  canonical, clearHeraldicOverrides, hasHeraldicOverrides, isGlobalDefault, isHeraldicDefaultExceptOverrides,
  isMethodDefault, resetGlobal, resetHeraldicKeepingOverrides, resetMethod,
} from './reset';
import { DEFAULT_SETTINGS, mergeSettings } from './settings-io';

const edited = mergeSettings({
  forceCpu: true,
  global: { ink: 'bordeaux', brightness: 0.3, blend: 'normal' },
  methods: {
    css: { sepia: 0.1 }, hatch: { layers: 2, wash: 0.5 }, engraving: { ripple: 0.7 },
    gradient: { toneBias: 0.4 },
    heraldic: { spacing: 9, overrides: { '#aa0000': 'rød' }, patternOverrides: { rød: 'diamantgitter' } },
  },
});

describe('nulstil', () => {
  it('nulstiller kun den valgte metode til en dyb kopi af standarden', () => {
    const result = resetMethod(edited, 'hatch');
    expect(result.methods.hatch).toEqual(DEFAULT_SETTINGS.methods.hatch);
    expect(result.methods.hatch).not.toBe(DEFAULT_SETTINGS.methods.hatch);
    expect(result.methods.hatch.thresholds).not.toBe(DEFAULT_SETTINGS.methods.hatch.thresholds);
    expect(result.methods.engraving).toBe(edited.methods.engraving);
    expect(result.methods.css).toBe(edited.methods.css);
    expect(result.global).toBe(edited.global);
    expect(result.forceCpu).toBe(true);
    const engraving = resetMethod(edited, 'engraving');
    expect(engraving.methods.engraving.rippleCenter).not.toBe(DEFAULT_SETTINGS.methods.engraving.rippleCenter);
    const gradient = resetMethod(edited, 'gradient');
    expect(gradient.methods.gradient.stops).not.toBe(DEFAULT_SETTINGS.methods.gradient.stops);
    expect(gradient.methods.gradient.goldAccent).not.toBe(DEFAULT_SETTINGS.methods.gradient.goldAccent);
  });

  it('muterer aldrig standarden, når den nulstillede værdi redigeres bagefter', () => {
    const result = resetMethod(edited, 'hatch');
    (result.methods.hatch.thresholds as unknown as number[])[0] = 0.1;
    expect(DEFAULT_SETTINGS.methods.hatch.thresholds[0]).toBe(0.75);
  });

  it('nulstiller fælles indstillinger uden at røre metoder eller CPU-kontakt', () => {
    const result = resetGlobal(edited);
    expect(result.global).toEqual(DEFAULT_SETTINGS.global);
    expect(result.global).not.toBe(DEFAULT_SETTINGS.global);
    expect(result.methods).toBe(edited.methods);
    expect(result.forceCpu).toBe(true);
  });

  it('F bevarer overstyringer ved nulstil, og »fjern overstyringer« tømmer dem', () => {
    const kept = resetHeraldicKeepingOverrides(edited).methods.heraldic;
    expect(kept.spacing).toBe(DEFAULT_SETTINGS.methods.heraldic.spacing);
    expect(kept.overrides).toEqual({ '#aa0000': 'rød' });
    expect(kept.patternOverrides).toEqual({ rød: 'diamantgitter' });
    expect(kept.overrides).not.toBe(edited.methods.heraldic.overrides);
    expect(kept.latticeApplyTo).not.toBe(DEFAULT_SETTINGS.methods.heraldic.latticeApplyTo);

    const cleared = clearHeraldicOverrides(edited).methods.heraldic;
    expect(cleared.overrides).toEqual({});
    expect(cleared.patternOverrides).toEqual({});
    expect(cleared.spacing).toBe(9);
    expect(hasHeraldicOverrides(edited)).toBe(true);
    expect(hasHeraldicOverrides(clearHeraldicOverrides(edited))).toBe(false);
  });

  it('afgør struktureret, om en del allerede er standard (uafhængigt af nøglerækkefølge)', () => {
    expect(isMethodDefault(DEFAULT_SETTINGS, 'hatch')).toBe(true);
    expect(isMethodDefault(edited, 'hatch')).toBe(false);
    expect(isMethodDefault(resetMethod(edited, 'hatch'), 'hatch')).toBe(true);
    expect(isGlobalDefault(DEFAULT_SETTINGS)).toBe(true);
    expect(isGlobalDefault(edited)).toBe(false);
    expect(isGlobalDefault(resetGlobal(edited))).toBe(true);
    expect(isHeraldicDefaultExceptOverrides(edited)).toBe(false);
    expect(isHeraldicDefaultExceptOverrides(resetHeraldicKeepingOverrides(edited))).toBe(true);
    expect(canonical({ a: 1, b: [2, { d: 1, c: 2 }] })).toBe(canonical({ b: [2, { c: 2, d: 1 }], a: 1 }));
  });
});
