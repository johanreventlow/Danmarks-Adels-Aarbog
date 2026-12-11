import { slaegtensStamfader } from '@daa/core';
import type { MeRolle, State, TraeNoegle, TraeTilstand } from '@/store/useStore';

export function hjemEtiket(trae: TraeNoegle, meRolle: MeRolle): '★ Til dig' | '★ Til din forfar' | 'Til stamfaderen' {
  if (trae === 'slaegt') return 'Til stamfaderen';
  return meRolle === 'forfar' ? '★ Til din forfar' : '★ Til dig';
}

export function traeSlot(s: State, trae: TraeNoegle): TraeTilstand {
  return s.aktivtTrae === trae ? s : s.traeer[trae];
}

export function hjemMaal(s: State, trae: TraeNoegle): string | null {
  if (trae === 'dit') return s.meId ? (s.canonicalIdById[s.meId] ?? s.meId) : null;
  return (s.model && slaegtensStamfader(s.model)) ?? s.rootId;
}
