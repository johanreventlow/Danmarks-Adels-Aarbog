import { describe, expect, it } from 'vitest';
import { color } from '../theme';
import { DEFAULT_SETTINGS, mergeSettings, parseSettings, parseSettingsWithWarnings, serializeSettings } from './settings-io';

describe('Indstillingsfiler', () => {
  it('kan eksportere og genindlæse ændringer', () => {
    const settings = mergeSettings({
      global: { ink: 'goldInk', brightness: 0.4, background: 'inverse', paperTexture: 0.5 },
      methods: { css: { sepia: 0.18 }, gradient: { goldAccent: { enabled: true, pos: 0.7 } } },
    });
    expect(parseSettings(serializeSettings(settings))).toEqual(settings);
    expect(settings.version).toBe(2);
  });

  it('gemmer farver som tokennavne, ikke hex', () => {
    const saved = JSON.parse(serializeSettings(mergeSettings({ global: { ink: 'bordeaux' } }))) as {
      version: number; global: { ink: string; background: string };
      methods: { gradient: { stops: { color: string }[]; goldAccent: object }; hatch: { washColor: string } };
    };
    expect(saved.version).toBe(2);
    expect(saved.global).toMatchObject({ ink: 'bordeaux', background: 'raised' });
    expect(saved.methods.gradient.stops.map(stop => stop.color)).toEqual(['ink', 'inkMuted', 'inkMutedOnInverse', 'paper']);
    expect(saved.methods.gradient.goldAccent).not.toHaveProperty('color');
    expect(saved.methods.hatch.washColor).toBe('gold');
    expect(serializeSettings(DEFAULT_SETTINGS)).not.toMatch(/#[0-9a-f]{6}/i);
  });

  it('udfylder manglende indstillinger og ser bort fra ukendte nøgler', () => {
    expect(parseSettings('{"version":2,"methods":{"hatch":{"density":4},"heraldic":{"ink":"#000000"},"newMethod":{}},"unknown":true}'))
      .toEqual(DEFAULT_SETTINGS);
    expect(parseSettings('{"version":2}')).toEqual(DEFAULT_SETTINGS);
  });

  it.each([
    ['{', /ugyldig JSON/],
    ['null', /JSON-objekt/],
    ['{"version":3}', /versionsnummer 1 eller 2/],
    ['{"version":2,"global":{"ink":"#123456"}}', /Blækfarve skal være en af temaets farver: ink, inkSecondary, goldInk, bordeaux\./],
    ['{"version":2,"global":{"ink":"gul"}}', /Blækfarve/],
    ['{"version":2,"global":{"background":"white"}}', /Baggrund/],
    ['{"version":2,"global":{"gamma":0}}', /Gamma/],
    ['{"version":2,"global":{"blend":"ukendt"}}', /Blanding/],
    ['{"version":2,"methods":{"gradient":{"stops":[]}}}', /mindst ét stop/],
    ['{"version":2,"methods":{"gradient":{"stops":[{"pos":0.5}]}}}', /position og farve/],
    ['{"version":2,"methods":{"gradient":{"stops":[{"pos":0.5,"color":"#112233"}]}}}', /Gradientstop 1 skal være en af temaets farver/],
    ['{"version":2,"methods":{"lithograph":{"tintColor":"ink"}}}', /Tonpladens farve skal være en af temaets farver: gold/],
    ['{"version":2,"methods":{"gradient":{"goldAccent":{"enabled":"ja"}}}}', /Guldstoppets kontakt/],
    ['{"version":1,"global":{"paper":"gul"}}', /Papirfarve/],
  ])('afviser ugyldigt input %s', (json, error) => {
    expect(() => parseSettings(json)).toThrow(error);
  });
});

describe('Migrering fra version 1', () => {
  const v1 = (global: object, methods: object = {}) => JSON.stringify({ version: 1, global, methods });

  it('mapper kendte hex-farver til deres temanavn uden advarsel', () => {
    const { settings, warnings } = parseSettingsWithWarnings(v1(
      { ink: '#776338', paper: '#fbf8f1' },
      { hatch: { washColor: '#B9A06A' }, lithograph: { tintColor: '#ece4d6' }, gradient: { stops: [
        { pos: 0, color: '#881a33' }, { pos: 0.5, color: '#655d4f' }, { pos: 1, color: '#fbf8f1' },
      ], goldAccent: { color: '#b9a06a' } } },
    ));
    expect(warnings).toEqual([]);
    expect(settings.version).toBe(2);
    expect(settings.global.ink).toBe('goldInk');
    expect(settings.methods.hatch.washColor).toBe('gold');
    expect(settings.methods.lithograph.tintColor).toBe('surfaceSunken');
    expect(settings.methods.gradient.stops).toEqual([
      { pos: 0, color: 'bordeaux' }, { pos: 0.5, color: 'inkMuted' }, { pos: 1, color: 'paper' },
    ]);
  });

  it('mapper ukendte hex-farver til nærmeste temafarve og siger det i en advarsel', () => {
    const { settings, warnings } = parseSettingsWithWarnings(v1(
      { ink: '#4a3420' }, { engraving: { washColor: '#a8835a' } },
    ));
    expect(settings.global.ink).toBe('inkSecondary');
    expect(settings.methods.engraving.washColor).toBe('gold');
    expect(warnings).toHaveLength(2);
    expect(warnings[0]).toBe('Blækfarve: #4a3420 er ikke en farve i temaet og er erstattet af inkSecondary.');
    expect(warnings[1]).toMatch(/^Laveringsfarve: #a8835a .* gold\.$/);
  });

  it('kender den gamle standardlavering og tonplade uden advarsel', () => {
    const { settings, warnings } = parseSettingsWithWarnings(v1({}, {
      hatch: { washColor: '#a07c4f' }, lithograph: { tintColor: '#e8dcc0' },
    }));
    expect(warnings).toEqual([]);
    expect(settings.methods.hatch.washColor).toBe('gold');
    expect(settings.methods.lithograph.tintColor).toBe('surfaceSunken');
  });

  it.each(['white', 'paper'])('mapper baggrunden %s til raised uden papirtekstur', background => {
    const { settings } = parseSettingsWithWarnings(v1({ background, paperTexture: 0.8 }));
    expect(settings.global.background).toBe('raised');
    expect(settings.global.paperTexture).toBe(0);
  });

  it('mapper textured til raised med papirtekstur på mindst 0,35', () => {
    expect(parseSettings(v1({ background: 'textured' })).global).toMatchObject({ background: 'raised', paperTexture: 0.35 });
    expect(parseSettings(v1({ background: 'textured', paperTexture: 0.1 })).global.paperTexture).toBe(0.35);
    expect(parseSettings(v1({ background: 'textured', paperTexture: 0.7 })).global.paperTexture).toBe(0.7);
  });

  it('advarer om en gammel papirfarve og guldfarve, der ikke bruges mere', () => {
    const { warnings } = parseSettingsWithWarnings(v1({ paper: '#f3e9d6' }, { gradient: { goldAccent: { color: '#ffd700' } } }));
    expect(warnings).toHaveLength(2);
    expect(warnings[0]).toMatch(/^Papirfarve: #f3e9d6/);
    expect(warnings[1]).toMatch(/^Guldfarve: #ffd700/);
  });

  it('en tom version 1-fil giver standardindstillingerne', () => {
    expect(parseSettings('{"version":1}')).toEqual(DEFAULT_SETTINGS);
  });

  it('afviser en ukendt baggrund og ugyldig hex også i version 1', () => {
    expect(() => parseSettings(v1({ background: 'sort' }))).toThrow(/Baggrund/);
    expect(() => parseSettings(v1({ ink: 'rød' }))).toThrow(/Blækfarve skal være en af temaets farver/);
  });

  it('en migreret fil kan gemmes og læses igen uden tab', () => {
    const migrated = parseSettings(v1({ ink: '#881a33', background: 'textured' }));
    expect(parseSettings(serializeSettings(migrated))).toEqual(migrated);
    expect(color[migrated.global.ink]).toBe(color.bordeaux);
  });
});
