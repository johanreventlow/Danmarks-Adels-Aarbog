// Udgaverne er uenige om en forælder (projektejeren 2026-12-02): to udgavers poster for samme barn deler en forælder,
// men nævner hver en anden forælder ved siden af — fx samme far, men 1939 giver hende første hustru som mor og
// 2018-20 anden hustru. collapseSameAs folder dem til én person og mærker de ikke-fælles forælderkanter; buildModel
// samler mærkerne i indexes.udgaveUenigByEdge. Her bliver de til det, læseren ser: hvem hver udgave nævner.
import type { FamilieModel } from './types';

export type UdgaveUenigForaelder = {
  id: string;
  navn: string;
  // Familierne (union-id), kanten står i — fokusrækkerne bruger dem til at sætte barnet under hvert ægteskab.
  unions: string[];
  sourceIds: string[];
  // Udgavernes navne, ældste først (»DAA 1939«); tom, når ingen af udgaverne kendes i modellen.
  udgaver: string;
};

export type UdgaveUenighed = {
  om: 'moderen' | 'faderen' | 'forældrene';
  // Fuldt mærke (barnets egen side) og kort mærke (under forælderens ægteskaber).
  maerke: string;
  kortMaerke: string;
  foraeldre: UdgaveUenigForaelder[];
  // »DAA 1939: med Anna … · DAA 2018-20: med Anna …« — til linjen under barnet på forælderens side.
  linje: string;
};

export const UDGAVERNE_ER_UENIGE = 'Udgaverne er uenige';

export function udgaveUenighed(model: FamilieModel, childId: string): UdgaveUenighed | null {
  const idx = model.indexes.udgaveUenigByEdge;
  if (!idx) return null;
  const aar = new Map((model.udgaver ?? []).map((u) => [u.sourceId, u.aar ?? Number.MAX_SAFE_INTEGER]));
  const label = new Map((model.udgaver ?? []).map((u) => [u.sourceId, u.label]));
  const foerste = (sids: string[]) => Math.min(Number.MAX_SAFE_INTEGER, ...sids.map((s) => aar.get(s) ?? Number.MAX_SAFE_INTEGER));

  const foraeldre: UdgaveUenigForaelder[] = [];
  for (const parent of model.indexes.parentsByChild[childId] ?? []) {
    const e = idx[`${childId}|${parent}`];
    if (!e) continue;
    const kendte = e.sourceIds.filter((s) => label.has(s)).sort((a, b) => aar.get(a)! - aar.get(b)!);
    foraeldre.push({
      id: parent,
      navn: model.byId[parent]?.name ?? '',
      unions: e.unions,
      sourceIds: e.sourceIds,
      udgaver: kendte.map((s) => label.get(s)!).join(' og '),
    });
  }
  if (!foraeldre.length) return null;
  foraeldre.sort((a, b) => foerste(a.sourceIds) - foerste(b.sourceIds));

  const koen = new Set(foraeldre.map((f) => model.byId[f.id]?.koen ?? null));
  const om = koen.size === 1 && koen.has('kvinde') ? 'moderen' : koen.size === 1 && koen.has('mand') ? 'faderen' : 'forældrene';
  const linje = foraeldre.map((f) => `${f.udgaver || 'Én udgave'}: med ${f.navn || 'en anden forælder'}`).join(' · ');
  return { om, maerke: `${UDGAVERNE_ER_UENIGE} om ${om}`, kortMaerke: UDGAVERNE_ER_UENIGE, foraeldre, linje };
}

/** Gælder uenigheden netop denne forælder? Så forklarer mærket »omstridt«, og ordet udelades; ellers bliver konfidensordet stående. */
export function uenigOmForaelder(u: UdgaveUenighed | null | undefined, foraelderId: string): boolean {
  return !!u?.foraeldre.some((f) => f.id === foraelderId);
}
