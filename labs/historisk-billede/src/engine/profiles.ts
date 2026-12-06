import type { MethodId, ProfileId, SettingsOverride } from './types';

interface Profile {
  method: MethodId;
  settings: SettingsOverride;
}

export const profiles: Record<ProfileId, Profile> = {
  monochrome: { method: 'gradient', settings: { global: { blend: 'multiply' } } },
  'original-print': { method: 'original', settings: {} },
  heraldic: { method: 'gradient', settings: {} }, // TODO(skive 3): metode F.
  'portrait-engraving': { method: 'gradient', settings: {} }, // TODO(skive 2/3): metode E.
  architectural: { method: 'gradient', settings: {} }, // TODO(skive 2/3): metode E med egne parametre.
};
