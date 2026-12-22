import { personTraef } from '@daa/core';
import { useMemo } from 'react';
import { useStore } from '@/store/useStore';

// Personvælgernes søgning på tværs af slægter går gennem læsermodellen og kernens søgning, så vælgeren finder det
// samme som Søg-fanen og webben (#820, R38-04): mellemnavn udeladt, stavemåder, titel og årstal.
export function usePersonValg(query: string, synlig: boolean) {
  const model = useStore((s) => synlig ? s.model : undefined);
  const q = query.trim();
  return useMemo(() => (model ? personTraef(model, q) : []), [model, q]);
}

export function usePersonValgNavn(id: string | null) {
  return useStore((s) => id ? s.model?.byId[id]?.name : undefined);
}
