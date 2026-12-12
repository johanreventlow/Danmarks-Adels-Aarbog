// Fælles stil til kortets chips (lagvælgeren og linjechipsene på Slægtens kort): ét sted, så de ser ens ud.
import type { CSSProperties } from 'react';
import { T } from '../theme';

export const kortChipStil = (active: boolean): CSSProperties => ({
  fontSize: 12.5, fontWeight: 600, minHeight: 44, padding: '6px 12px', borderRadius: 999, cursor: 'pointer',
  border: '1px solid ' + (active ? T.bordeaux : T.line),
  background: active ? T.bordeauxTint : T.surfaceSunken, color: active ? T.bordeaux : T.inkMuted,
});
