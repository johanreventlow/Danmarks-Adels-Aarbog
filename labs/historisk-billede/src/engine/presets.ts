import { profiles } from './profiles';
import type { MethodId, SettingsOverride } from './types';

export interface Preset {
  title: string;
  method: MethodId;
  settings: SettingsOverride;
}

export const presets: Preset[] = [
  { title: 'Bogtryk — AI-referencen', method: 'gradient', settings: {} },
  {
    title: 'Bogtryk — med guld', method: 'gradient',
    settings: { methods: { gradient: { goldAccent: { enabled: true } } } },
  },
  {
    // Slægtens farve: bordeaux i skyggerne, derefter mod fladens farve i højlysene.
    title: 'Slægtens farve', method: 'gradient',
    settings: {
      global: { ink: 'bordeaux' },
      methods: { gradient: { stops: [{ pos: 0, color: 'bordeaux' }, { pos: 1, color: 'paper' }] } },
    },
  },
  {
    // Efter et trykt årbogsfoto (autotypi, ca. 1910): neutral grå fra blæk til papir (brun tone 0 — standardpalettens
    // brune og beige mellemstop blandes ud), mørke mellemtoner uden at skyggerne flyder sammen, og et let trykkorn.
    // Skyderen »Brun tone« fører gradvist tilbage mod standardpalettens sepia.
    title: 'Årbogsfoto', method: 'gradient',
    settings: {
      methods: { gradient: { warmth: 0, contrast: 0.1, gamma: 0.9, grain: 0.35, grainSize: 1.2 } },
    },
  },
  {
    title: 'Lys sepia (CSS)', method: 'css',
    settings: { methods: { css: { sepia: 0.55, brightness: 1.15, contrast: 0.82 } } },
  },
  { title: 'Kraftig blæk', method: 'gradient', settings: { global: { contrast: 0.3, inkIntensity: 1.2 } } },
  {
    // Temaet har ingen neutral grå; blækket og dets dæmpede tone er den nærmeste gråtone.
    title: 'Gråtone — normal blanding', method: 'gradient',
    settings: {
      global: { blend: 'normal' },
      methods: {
        gradient: {
          stops: [{ pos: 0, color: 'ink' }, { pos: 0.5, color: 'inkMuted' }, { pos: 1, color: 'surfaceRaised' }],
        },
      },
    },
  },
  { title: 'Pen og blæk — let', method: 'hatch', settings: { methods: { hatch: { layers: 2 } } } },
  { title: 'Pen og blæk — tæt', method: 'hatch', settings: { methods: { hatch: { layers: 4 } } } },
  {
    // Sepia = blæk goldInk (temaets brune mørke guld) + lavering gold. goldInk er den mest sepia-agtige af de
    // mørke temafarver (varm brun, mens inkSecondary er næsten neutral mørkebrun/grå); gold giver den lyse, varme tone.
    title: 'Pen og blæk — sepia', method: 'hatch',
    settings: {
      global: { ink: 'goldInk' },
      methods: { hatch: { layers: 2, wash: 0.4, washColor: 'gold' } },
    },
  },
  {
    title: 'Kobberstik — sepia', method: 'engraving',
    settings: {
      global: { ink: 'goldInk' },
      methods: { engraving: { wash: 0.45, washColor: 'gold' } },
    },
  },
  { title: 'Kobberstik — portræt', ...profiles['portrait-engraving'] },
  {
    title: 'Stålstik', method: 'engraving',
    settings: {
      global: { ink: 'ink' },
      methods: { engraving: { spacing: 1.8, curvature: 0.15, followForm: 0.5, stipple: 0.3, printTexture: 0.05 } },
    },
  },
  {
    title: 'Radering', method: 'hatch',
    settings: {
      methods: { hatch: { jitter: 0.6, layers: 3, lineWidth: 0.4, edgeStrength: 0.7, angle: 35, layerAngleStep: 70 } },
    },
  },
  {
    title: 'Akvatinte', method: 'hatch',
    settings: {
      global: { ink: 'inkSecondary' },
      methods: { hatch: { layers: 1, wash: 0.6, washColor: 'gold', washGrain: 0.8 } },
    },
  },
  { title: 'Pengeseddel', method: 'engraving', settings: { methods: { engraving: { ripple: 0.65, curvature: 0.65 } } } },
  { title: 'Arkitekturstik', ...profiles.architectural },
  { title: 'Træstik — bogillustration', method: 'woodEngraving', settings: {} },
  { title: 'Mezzotinte — portræt', method: 'mezzotint', settings: {} },
  { title: 'Litografi — tonet', method: 'lithograph', settings: { methods: { lithograph: { tintPlate: 0.6 } } } },
  { title: 'Rastertryk — årbog', method: 'halftone', settings: {} },
  {
    title: 'Rastertryk — sepia', method: 'halftone',
    settings: { global: { ink: 'goldInk' }, methods: { halftone: { wash: 0.3, washColor: 'gold' } } },
  },
  { title: 'Heraldisk — Petra Sancta', ...profiles.heraldic },
  {
    title: 'Heraldisk — dækkende sort', method: 'heraldic',
    settings: { methods: { heraldic: { blackMode: 'dækkende' } } },
  },
  {
    title: 'Heraldisk — diamantgitter (rød)', method: 'heraldic',
    settings: { methods: { heraldic: { patternOverrides: { rød: 'diamantgitter' }, latticeFill: 'tincture' } } },
  },
  {
    title: 'Heraldisk — diamantgitter på papir', method: 'heraldic',
    settings: { methods: { heraldic: { patternSet: 'diamantgitter', latticeFill: 'paper' } } },
  },
];
