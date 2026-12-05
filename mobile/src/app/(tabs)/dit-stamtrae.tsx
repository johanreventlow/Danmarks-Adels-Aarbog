import { useFocusEffect, useLocalSearchParams, useRouter } from 'expo-router';
import { useCallback, useRef } from 'react';
import { TraeSkaerm } from '@/components/TraeSkaerm';
import { MinimumTypeSize } from '@/components/Typography';
import { useStore } from '@/store/useStore';
import { Type } from '@/theme/tokens';

export default function DitStamtrae() {
  const { til } = useLocalSearchParams<{ til?: string }>();
  const router = useRouter();
  const loadEpoch = useStore((s) => s.loadEpoch);
  const anvendt = useRef<{ id: string; loadEpoch: number } | null>(null);

  useFocusEffect(useCallback(() => {
    if (!til || typeof til !== 'string') {
      anvendt.current = null;
      return;
    }
    const state = useStore.getState();
    if (state.status !== 'ready') return;
    const id = state.canonicalId(til);
    if (anvendt.current?.id === id && anvendt.current.loadEpoch === loadEpoch) {
      if (state.ditTilId === id) return;
      // Fjernes identiteten uden et nyt valg, går fanen tilbage til »Hvem er du?«.
      if (!state.meId && !state.ditTilId) {
        router.setParams({ til: undefined });
        return;
      }
    }
    anvendt.current = { id, loadEpoch };
    state.setDitStart(null);
    state.setDitTil(id);
  }, [til, loadEpoch, router]));

  return (
    <MinimumTypeSize.Provider value={Type.label.fontSize}>
      <TraeSkaerm trae="dit" onVaelgTil={(id) => {
        useStore.getState().setDitTil(id);
        // Et nyt valg erstatter linkets mål, så et senere tryk på samme link åbner det igen.
        if (til) router.setParams({ til: undefined });
      }} />
    </MinimumTypeSize.Provider>
  );
}
