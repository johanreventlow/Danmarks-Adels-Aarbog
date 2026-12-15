// Forældresider over et barn (#715): hver side er én mulig forælder, i fast orden uanset indsættelsesorden i
// parentsByChild (den følger parentChild-rækkefølgen, ikke familien).
import { parentsOf } from './selectors';
import type { Model } from './types';

export type ForaelderRolle = 'far' | 'mor' | 'forælder';
export type ForaelderSide = { id: string; rolle: ForaelderRolle; gyldig: boolean; uenig: boolean; udgave: string | null };

const ROLLE_ORDEN: Record<ForaelderRolle, number> = { far: 0, mor: 1, forælder: 2 };

export function foraeldreSider(model: Model, barn: string, vistForaelder: string | null): ForaelderSide[] {
  const gyldige = parentsOf(model, barn).map((p) => p.id);
  const ids = [...gyldige];
  // En visningskant (vist, men ikke en gyldig forælder) får sin egen side.
  if (vistForaelder && !ids.includes(vistForaelder) && model.byId[vistForaelder]) ids.push(vistForaelder);

  const udgaver = model.udgaver ?? [];
  const foersteFamilie = model.indexes.foersteFamilieByChild?.[barn];
  const iFoersteFamilie = (f: string): boolean =>
    foersteFamilie !== undefined && Boolean(model.indexes.childrenByUnion[f]?.[foersteFamilie]?.includes(barn));
  const udgaveIdx = new Map<string, number>();

  const sider = ids.map((id): ForaelderSide => {
    const koen = model.byId[id]?.koen;
    const kant = model.indexes.udgaveUenigByEdge?.[`${barn}|${id}`];
    const kilde = kant ? udgaver.find((u) => kant.sourceIds.includes(u.sourceId)) : undefined;
    udgaveIdx.set(id, kilde ? udgaver.indexOf(kilde) : Number.MAX_SAFE_INTEGER);
    return {
      id,
      rolle: koen === 'mand' ? 'far' : koen === 'kvinde' ? 'mor' : 'forælder',
      gyldig: gyldige.includes(id),
      uenig: Boolean(kant),
      udgave: kilde?.label ?? null,
    };
  });

  return sider.sort((a, b) =>
    ROLLE_ORDEN[a.rolle] - ROLLE_ORDEN[b.rolle]
    || Number(b.gyldig) - Number(a.gyldig)
    || Number(iFoersteFamilie(b.id)) - Number(iFoersteFamilie(a.id))
    || udgaveIdx.get(a.id)! - udgaveIdx.get(b.id)!
    || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
}

export function sideIndeks(sider: ForaelderSide[], foraelder: string): number {
  return sider.findIndex((s) => s.id === foraelder);
}
