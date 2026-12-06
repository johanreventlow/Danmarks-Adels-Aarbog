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
    title: 'Lys sepia (CSS)', method: 'css',
    settings: { methods: { css: { sepia: 0.55, brightness: 1.15, contrast: 0.82 } } },
  },
  { title: 'Kraftig blæk', method: 'gradient', settings: { global: { contrast: 0.3, inkIntensity: 1.2 } } },
  {
    title: 'Neutral gråtone', method: 'gradient',
    settings: {
      global: { blend: 'normal' },
      methods: {
        gradient: {
          stops: [
            { pos: 0, color: '#222222' }, { pos: 0.25, color: '#666666' },
            { pos: 0.5, color: '#909090' }, { pos: 0.75, color: '#bfbfbf' },
            { pos: 1, color: '#f8f8f8' },
          ],
        },
      },
    },
  },
  { title: 'Pen og blæk — let', method: 'hatch', settings: { methods: { hatch: { layers: 2 } } } },
  { title: 'Pen og blæk — tæt', method: 'hatch', settings: { methods: { hatch: { layers: 4 } } } },
  {
    title: 'Pen og blæk — sepia', method: 'hatch',
    settings: {
      global: { ink: '#4a3420', paper: '#f3e9d6' },
      methods: { hatch: { layers: 2, wash: 0.4, washColor: '#a8835a' } },
    },
  },
  {
    title: 'Kobberstik — sepia', method: 'engraving',
    settings: {
      global: { ink: '#4a3420', paper: '#f3e9d6' },
      methods: { engraving: { wash: 0.45, washColor: '#a07c4f' } },
    },
  },
  { title: 'Kobberstik — portræt', ...profiles['portrait-engraving'] },
  {
    title: 'Stålstik', method: 'engraving',
    settings: {
      global: { ink: '#1d1d22' },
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
      global: { ink: '#3a2a1c', paper: '#f3e9d6' },
      methods: { hatch: { layers: 1, wash: 0.6, washGrain: 0.8 } },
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
    settings: { global: { ink: '#3b2a1a', paper: '#f1e6d0' }, methods: { halftone: { wash: 0.3 } } },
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
