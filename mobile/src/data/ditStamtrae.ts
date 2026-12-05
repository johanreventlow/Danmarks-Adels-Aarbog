import { computeRelationship, slaegtskabsKontekst, vejTrin } from '@daa/core';
import { useMemo } from 'react';
import { selectMeId, useStore, type State } from '@/store/useStore';
import { linjeTekst, slaegtskabsLinje } from './slaegtskabsLinje';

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
    if (!model || !fraId || !model.byId[fraId] || !til) return null;
    const rel = computeRelationship(model, fraId, til.id);
    if (rel.found) return { til, svar: rel.label, trin: rel.lines[0] ? vejTrin(rel.lines[0]) : [] };

    const kontekst = slaegtskabsKontekst(model, fraId, til.id);
    const aegteskab = kontekst.art === 'min-aegtefaelle' || kontekst.art === 'gift'
      ? slaegtskabsLinje(kontekst, fraId, til.id, false)
      : null;
    return { til, svar: aegteskab ? linjeTekst(aegteskab) : 'Ingen blodsforbindelse i Aarbogen', trin: [] };
  }, [model, fraId, tilId]);
}
