import { linjernesStamfaedre, linjernesYngste, synligeSenestSet } from '@daa/core';
import type { MeRolle, TraeNoegle } from '@/store/useStore';
import type { Model } from './types';

export type GaaTilForslag = { id: string; etiket: string; undertekst?: string; gruppe?: string };

export function gaaTilForslag(model: Model, { meId, meRolle, trae, rootId, senestSet }: {
  meId: string | null;
  meRolle: MeRolle;
  trae: TraeNoegle;
  rootId: string | null;
  senestSet: readonly string[];
}): GaaTilForslag[] {
  const ud: GaaTilForslag[] = [];
  const mitForslag = trae === 'dit' && meRolle === 'forfar' ? '★ Min forfar' : '★ Mig';
  const navn = (id: string) => model.byId[id]?.name ?? '';
  if (meId && model.byId[meId]) ud.push({ id: meId, etiket: mitForslag, undertekst: navn(meId) }); // øverst (projektejeren 29/11)
  // Linjernes stamfædre: slægten har ingen fælles stamfar i data (projektejeren 29/11). Uden linjer: slægtens rod.
  // … og under hver: linjens yngste (senest fødte, man må se) — start i toppen eller bunden af linjen.
  const faedre = linjernesStamfaedre(model);
  const yngste = linjernesYngste(model);
  faedre.forEach((f) => {
    ud.push({ gruppe: f.linje, id: f.id, etiket: '▲ Stamfader', undertekst: navn(f.id) });
    const y = yngste[f.noegle];
    if (y && y !== f.id) ud.push({ gruppe: f.linje, id: y, etiket: '▼ Yngste', undertekst: `${navn(y)}${model.byId[y]?.years ? ` · ${model.byId[y].years}` : ''}` });
  });
  if (!faedre.length && rootId && model.byId[rootId]) ud.push({ id: rootId, etiket: '▲ Slægtens stamfader', undertekst: navn(rootId) });
  synligeSenestSet(senestSet, model).forEach((id) => ud.push({ gruppe: 'Senest set', id, etiket: navn(id), undertekst: model.byId[id]?.years || undefined }));
  return ud;
}
