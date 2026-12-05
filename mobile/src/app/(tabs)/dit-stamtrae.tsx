import { useFocusEffect, useLocalSearchParams, useRouter } from 'expo-router';
import { useCallback, useRef } from 'react';
import { TraeSkaerm } from '@/components/TraeSkaerm';
import { useStore } from '@/store/useStore';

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
      // Markeringen kan være blevet fjernet på en personside, mens fanen var skjult.
      if (!state.meId && !state.ditTilId) router.setParams({ til: undefined });
      return;
    }
    anvendt.current = { id, loadEpoch };
    state.setDitTil(id);
  }, [til, loadEpoch, router]));

  return <TraeSkaerm trae="dit" onVaelgTil={(id) => {
    useStore.getState().setDitTil(id);
    // Et nyt valg erstatter linkets mål, så et senere tryk på samme link åbner det igen.
    if (til) router.setParams({ til: undefined });
  }} />;
}
