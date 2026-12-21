import { slaegtensStamfader } from '@daa/core';
import { harRigtigeData, type MeRolle, type State, type TraeNoegle, type TraeTilstand } from '@/store/useStore';
import type { GaaTilForslag } from './gaaTilForslag';

type HjemMaalGrundlag = Pick<State, 'meId' | 'canonicalIdById' | 'model' | 'rootId'>;
type HjemForslagsgrundlag = HjemMaalGrundlag & Pick<State, 'meRolle' | 'source' | 'harGemtMe'>;

export function hjemEtiket(trae: TraeNoegle, meRolle: MeRolle): '★ Til dig' | '★ Til din forfar' | 'Til stamfaderen' {
  if (trae === 'slaegt') return 'Til stamfaderen';
  return meRolle === 'forfar' ? '★ Til din forfar' : '★ Til dig';
}

export function traeSlot(s: State, trae: TraeNoegle): TraeTilstand {
  return s.aktivtTrae === trae ? s : s.traeer[trae];
}

export function hjemMaal(s: HjemMaalGrundlag, trae: TraeNoegle): string | null {
  if (trae === 'dit') return s.meId ? (s.canonicalIdById[s.meId] ?? s.meId) : null;
  return (s.model && slaegtensStamfader(s.model)) ?? s.rootId;
}

export function hjemForslag(s: HjemForslagsgrundlag, trae: TraeNoegle, fokus: string | null): GaaTilForslag | null {
  const id = hjemMaal(s, trae);
  const person = id ? s.model?.byId[id] : undefined;
  if (!person) {
    return trae === 'dit' && !harRigtigeData(s) && s.harGemtMe
      ? { etiket: '★ Til dig – du findes ikke i eksemplet', deaktiveret: true }
      : null;
  }

  const etiket = hjemEtiket(trae, s.meRolle);
  return fokus === person.id
    ? { id: person.id, etiket, undertekst: 'Du står allerede her', deaktiveret: true }
    : { id: person.id, etiket, undertekst: person.name, deaktiveret: false };
}
