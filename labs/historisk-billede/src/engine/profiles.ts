import type { MethodId, ProfileId, SettingsOverride } from './types';

interface Profile {
  method: MethodId;
  settings: SettingsOverride;
}

export const profiles: Record<ProfileId, Profile> = {
  monochrome: { method: 'gradient', settings: { global: { blend: 'multiply' } } },
  'original-print': { method: 'original', settings: {} },
  heraldic: { method: 'gradient', settings: {} }, // TODO(skive 3): metode F.
  'portrait-engraving': {
    method: 'engraving', settings: { methods: { engraving: { spacing: 2.2, followForm: 0.7, crossHatchThreshold: 0.3 } } },
  },
  architectural: {
    method: 'engraving', settings: { methods: { engraving: { curvature: 0.05, followForm: 0.2, angle: 0, edgeStrength: 0.6 } } },
  },
};
