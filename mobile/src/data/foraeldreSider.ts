// Forældresider over et barn (#715): hver side er én mulig forælder, i fast orden uanset indsættelsesorden i
// parentsByChild (den følger parentChild-rækkefølgen, ikke familien).
import { debiter, type Tael } from './budget';
import { parentsOf } from './foraeldre';
import type { SporLinje } from './sporLinje';
import type { Model } from './types';

export type ForaelderRolle = 'far' | 'mor' | 'forælder';
export type ForaelderSide = { id: string; rolle: ForaelderRolle; gyldig: boolean; uenig: boolean; udgave: string | null };

const ROLLE_ORDEN: Record<SporLinje, Record<ForaelderRolle, number>> = {
  mand: { far: 0, mor: 1, forælder: 2 },
  kvinde: { mor: 0, far: 1, forælder: 2 },
};

// Med tæller (vejviseren) koster hver side 1.
export function foraeldreSider(
  model: Model, barn: string, vistForaelder: string | null, sporLinje: SporLinje, tael?: Tael,
): ForaelderSide[] {
  const gyldige = parentsOf(model, barn).map((p) => p.id);
  const ids = [...gyldige];
  // En visningskant (vist, men ikke en gyldig forælder) får sin egen side.
  if (vistForaelder && !ids.includes(vistForaelder) && model.byId[vistForaelder]) ids.push(vistForaelder);
  debiter(tael, ids.length);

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

  const orden = ROLLE_ORDEN[sporLinje];
  return sider.sort((a, b) =>
    orden[a.rolle] - orden[b.rolle]
    || Number(b.gyldig) - Number(a.gyldig)
    || Number(iFoersteFamilie(b.id)) - Number(iFoersteFamilie(a.id))
    || udgaveIdx.get(a.id)! - udgaveIdx.get(b.id)!
    || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
}

// Den forælder, sporet går op ad uden et swipe: mandslinjen parentId; kvindelinjen første gyldige mor i sideordenen,
// ellers parentId. Uden tæller: forberedelse, ikke søgning.
export function standardForaelder(model: Model, barn: string, sporLinje: SporLinje): string | null {
  const mor = sporLinje === 'kvinde'
    ? foraeldreSider(model, barn, null, sporLinje).find((s) => s.rolle === 'mor' && s.gyldig)
    : undefined;
  return mor?.id ?? model.byId[barn]?.parentId ?? null;
}

export function sideIndeks(sider: ForaelderSide[], foraelder: string): number {
  return sider.findIndex((s) => s.id === foraelder);
}

// Antal børn med mindst én visningskant: barnet står under en forælder (childrenByUnion) uden at være en gyldig
// forælder i parentsOf. Bruges til en __DEV__-diagnose ved indlæsning.
export function taelVisningskanter(model: Model): number {
  const boern = new Set<string>();
  for (const [forælder, unioner] of Object.entries(model.indexes.childrenByUnion)) {
    for (const liste of Object.values(unioner ?? {})) {
      for (const b of liste) {
        if (!boern.has(b) && !parentsOf(model, b).some((p) => p.id === forælder)) boern.add(b);
      }
    }
  }
  return boern.size;
}
