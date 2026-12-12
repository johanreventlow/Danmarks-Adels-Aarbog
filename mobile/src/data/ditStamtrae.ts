import { computeRelationship, slaegtskabsKontekst, vejTrin, type Model, type ModelPerson, type VejTrin } from '@daa/core';
import { useMemo } from 'react';
import { selectMeId, useStore, type State } from '@/store/useStore';
import { linjeTekst, slaegtskabsLinje } from './slaegtskabsLinje';

export function selectMeBeskrivelse(s: State): string | null {
  const id = selectMeId(s);
  const navn = id ? s.model?.byId[id]?.name : null;
  if (!navn) return null;
  return s.meRolle === 'forfar' ? `Din forfar i Aarbogen: ${navn}` : `Det er dig: ${navn}`;
}

export type StartEtiket = 'Dig' | 'Din forfar' | 'Startperson';

export type SammenlignSvar =
  | { art: 'foer-valg' }
  | { art: 'samme'; til: ModelPerson; svar: string }
  | { art: 'blod'; til: ModelPerson; svar: string; trin: VejTrin[] }
  | { art: 'aegteskab'; til: ModelPerson; svar: string }
  | { art: 'ingen'; til: ModelPerson; svar: 'Ingen blodsforbindelse i Aarbogen' };

export function selvSvar(startEtiket: StartEtiket): string {
  switch (startEtiket) {
    case 'Dig': return 'Det er dig selv';
    case 'Din forfar': return 'Det er din forfar';
    case 'Startperson': return 'Det er startpersonen';
  }
}

export function sammenlignSvar(
  model: Model | null,
  fraId: string | null,
  tilId: string | null,
  startEtiket: StartEtiket,
): SammenlignSvar {
  const til = model && tilId ? model.byId[model.canonicalIdById?.[tilId] ?? tilId] : undefined;
  if (!model || !fraId || !model.byId[fraId] || !til) return { art: 'foer-valg' };
  if (fraId === til.id) return { art: 'samme', til, svar: selvSvar(startEtiket) };

  const rel = computeRelationship(model, fraId, til.id);
  if (rel.found) {
    return { art: 'blod', til, svar: rel.label, trin: rel.lines[0] ? vejTrin(rel.lines[0]) : [] };
  }

  const kontekst = slaegtskabsKontekst(model, fraId, til.id);
  if (kontekst.art === 'min-aegtefaelle' || kontekst.art === 'gift') {
    const linje = slaegtskabsLinje(kontekst, fraId, til.id, false);
    if (linje) return { art: 'aegteskab', til, svar: linjeTekst(linje) };
  }
  return { art: 'ingen', til, svar: 'Ingen blodsforbindelse i Aarbogen' };
}

// Træskærmen vælger stadig selvteksten ud fra Fra-etiketten.
export function useDitSlaegtsvej(fraId: string | null, tilId: string | null) {
  const model = useStore((s) => s.model);
  return useMemo(() => {
    const resultat = sammenlignSvar(model, fraId, tilId, 'Startperson');
    if (resultat.art === 'foer-valg') return null;
    const { til, svar } = resultat;
    if (resultat.art === 'samme') return { til, svar: 'Samme person', trin: [] };
    return { til, svar, trin: resultat.art === 'blod' ? resultat.trin : [] };
  }, [model, fraId, tilId]);
}
