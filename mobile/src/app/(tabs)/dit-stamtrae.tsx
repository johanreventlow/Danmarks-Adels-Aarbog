import { useFocusEffect, useLocalSearchParams, useNavigation, useRoute } from 'expo-router';
import type { NavigationProp } from 'expo-router/react-navigation';
import { useCallback, useEffect } from 'react';
import { TraeSkaerm } from '@/components/TraeSkaerm';
import { MinimumTypeSize } from '@/components/Typography';
import { useStore } from '@/store/useStore';
import { Type } from '@/theme/tokens';

export default function DitStamtrae() {
  const { til } = useLocalSearchParams<{ til?: string }>();
  const { key } = useRoute();
  const navigation = useNavigation<NavigationProp<{ 'dit-stamtrae': Record<string, unknown> }>>();
  const status = useStore((s) => s.status);

  useEffect(() => {
    let pauseVedBlur: ReturnType<typeof useStore.getState>['ditSammenlignPause'] = null;
    const fjernBlur = navigation.addListener('blur', () => {
      const { ditSammenlignPause } = useStore.getState();
      pauseVedBlur = ditSammenlignPause?.fase === 'profil' ? ditSammenlignPause : null;
    });
    const fjernFokus = navigation.addListener('focus', () => {
      const state = useStore.getState();
      const genoptag = pauseVedBlur && pauseVedBlur === state.ditSammenlignPause;
      pauseVedBlur = null;
      if (genoptag) state.genoptagDitSammenlign();
    });
    return () => {
      fjernBlur();
      fjernFokus();
    };
  }, [navigation]);

  useFocusEffect(useCallback(() => {
    if (typeof til !== 'string' || status !== 'ready') return;
    let afbrudt = false;
    // Vent på, at navigatørerne har anvendt den indlejrede rute fra fx profilens dismissTo.
    void Promise.resolve().then(() => {
      const state = useStore.getState();
      if (afbrudt || !navigation.isFocused() || state.status !== 'ready') return;
      const params = navigation.getState()?.routes.find((rute) => rute.key === key)?.params;
      if (!params || !('til' in params)) return;
      const { til: _til, ...resterende } = params;

      state.aabnDitSammenlignFraLink(til);

      // Expo kopierer søgeparametre til den overliggende rute ved navigation gennem rodstakken.
      const tabs = navigation.getParent();
      const rod = tabs?.getState();
      const tabsParams = rod && rod.routes[rod.index]?.params;
      if (tabsParams && 'screen' in tabsParams && tabsParams.screen === 'dit-stamtrae' && 'til' in tabsParams) {
        const resterendeTabs: Record<string, unknown> = { ...tabsParams };
        delete resterendeTabs.til;
        // Den indlejrede navigationskommando er anvendt. Øvrige parametre er allerede på bladets rute.
        delete resterendeTabs.screen;
        delete resterendeTabs.params;
        tabs?.replaceParams(resterendeTabs);
      }
      navigation.replaceParams(resterende);
    });
    return () => { afbrudt = true; };
  }, [til, key, status, navigation]));

  return (
    <MinimumTypeSize.Provider value={Type.label.fontSize}>
      <TraeSkaerm trae="dit" />
    </MinimumTypeSize.Provider>
  );
}
