import { computeRelationship, vejTrin } from '@daa/core';
import { useMemo } from 'react';
import { selectMeId, useStore, type State } from '@/store/useStore';

export function selectMeBeskrivelse(s: State): string | null {
  const id = selectMeId(s);
  const navn = id ? s.model?.byId[id]?.name : null;
  if (!navn) return null;
  return s.meRolle === 'forfar' ? `Din forfar i Aarbogen: ${navn}` : `Det er dig: ${navn}`;
}

// Dit stamtræs læsegrundlag for sammenligningen. I dag leveres det fra helmodellen.
export function useDitSlaegtsvej(fraId: string | null, tilId: string | null) {
  const model = useStore((s) => s.model);
  return useMemo(() => {
    const til = model && tilId ? model.byId[model.canonicalIdById?.[tilId] ?? tilId] : undefined;
    if (!model || !fraId || !til) return null;
    const rel = computeRelationship(model, fraId, til.id);
    const trin = rel.lines[0] ? vejTrin(rel.lines[0]) : [];
    return { til, rel, trin };
  }, [model, fraId, tilId]);
}
