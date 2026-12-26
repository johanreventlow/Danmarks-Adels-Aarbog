import { linjernesStamfaedre, linjernesYngste, medSlaegt, slaegtIdAfNoegle, synligeSenestSet } from '@daa/core';
import type { Slaegt } from './slaegter';
import type { Model } from './types';

export type GaaTilForslag = { etiket: string; undertekst?: string; gruppe?: string } & (
  | { id: string; deaktiveret?: false }
  | { id?: string; deaktiveret: true }
);

export function gaaTilForslag(model: Model, { hjem, rootId, senestSet, slaegter = [] }: {
  hjem: GaaTilForslag | null;
  rootId: string | null;
  senestSet: readonly string[];
  slaegter?: readonly Slaegt[]; // er der flere, samles linjerne pr. slægt og siger, hvilken de hører til
}): GaaTilForslag[] {
  const ud: GaaTilForslag[] = hjem ? [hjem] : [];
  const navn = (id: string) => model.byId[id]?.name ?? '';
  // Linjernes stamfædre: slægten har ingen fælles stamfar i data (projektejeren 29/11). Uden linjer: slægtens rod.
  // … og under hver: linjens yngste (senest fødte, man må se) — start i toppen eller bunden af linjen.
  const plads = (noegle: string) => slaegter.findIndex((s) => s.id != null && s.id === slaegtIdAfNoegle(noegle));
  const faedre = linjernesStamfaedre(model).map((f) => {
    const slaegt = slaegter.length > 1 ? slaegter[plads(f.noegle)]?.navn : null;
    return { ...f, linje: (slaegt && medSlaegt([slaegt], f.linje)) || f.linje };
  });
  if (slaegter.length > 1) faedre.sort((a, b) => plads(a.noegle) - plads(b.noegle));
  const yngste = linjernesYngste(model);
  faedre.forEach((f) => {
    ud.push({ gruppe: f.linje, id: f.id, etiket: '▲ Stamfader', undertekst: navn(f.id) });
    const y = yngste[f.noegle];
    if (y && y !== f.id) ud.push({ gruppe: f.linje, id: y, etiket: '▼ Yngste', undertekst: `${navn(y)}${model.byId[y]?.years ? ` · ${model.byId[y].years}` : ''}` });
  });
  if (!faedre.length && rootId && rootId !== hjem?.id && model.byId[rootId]) {
    ud.push({ id: rootId, etiket: '▲ Slægtens stamfader', undertekst: navn(rootId) });
  }
  synligeSenestSet(senestSet, model).forEach((id) => ud.push({ gruppe: 'Senest set', id, etiket: navn(id), undertekst: model.byId[id]?.years || undefined }));
  return ud;
}
