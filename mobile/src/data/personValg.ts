import { compareDanish } from '@daa/core';
import { useMemo } from 'react';
import { useStore } from '@/store/useStore';

// Personvælgernes søgning på tværs af slægter går gennem læsermodellen.
export function usePersonValg(query: string, synlig: boolean) {
  const personer = useStore((s) => synlig ? s.model?.persons : undefined);
  const q = query.trim().toLowerCase();
  return useMemo(() => (personer ?? [])
    .filter((p) => !q || p.name.toLowerCase().includes(q))
    .sort((a, b) => compareDanish(a.name, b.name)), [personer, q]);
}

export function usePersonValgNavn(id: string | null) {
  return useStore((s) => id ? s.model?.byId[id]?.name : undefined);
}
