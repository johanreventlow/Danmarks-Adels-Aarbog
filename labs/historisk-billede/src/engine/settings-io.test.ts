import { describe, expect, it } from 'vitest';
import { DEFAULT_SETTINGS, mergeSettings, parseSettings, serializeSettings } from './settings-io';

describe('Indstillingsfiler', () => {
  it('kan eksportere og genindlæse ændringer', () => {
    const settings = mergeSettings({
      global: { ink: '#123456', brightness: 0.4, background: 'textured' },
      methods: { css: { sepia: 0.18 }, gradient: { goldAccent: { enabled: true, pos: 0.7 } } },
    });
    expect(parseSettings(serializeSettings(settings))).toEqual(settings);
    expect(settings.methods.gradient.goldAccent.color).toBe('#b9a06a');
  });

  it('udfylder manglende indstillinger og ser bort fra ukendte nøgler', () => {
    expect(parseSettings('{"version":1,"methods":{"hatch":{"density":4},"heraldic":{"ink":"#000000"},"newMethod":{}},"unknown":true}'))
      .toEqual(DEFAULT_SETTINGS);
    expect(parseSettings('{"version":1}')).toEqual(DEFAULT_SETTINGS);
  });

  it.each([
    ['{', /ugyldig JSON/],
    ['null', /JSON-objekt/],
    ['{"version":2}', /versionsnummer 1/],
    ['{"version":1,"global":{"paper":"gul"}}', /Papirfarve/],
    ['{"version":1,"global":{"gamma":0}}', /Gamma/],
    ['{"version":1,"global":{"blend":"ukendt"}}', /Blanding/],
    ['{"version":1,"methods":{"gradient":{"stops":[]}}}', /mindst ét stop/],
    ['{"version":1,"methods":{"gradient":{"stops":[{"pos":0.5}]}}}', /position og farve/],
    ['{"version":1,"methods":{"gradient":{"goldAccent":{"enabled":"ja"}}}}', /Guldstoppets kontakt/],
  ])('afviser ugyldigt input %s', (json, error) => {
    expect(() => parseSettings(json)).toThrow(error);
  });
});
