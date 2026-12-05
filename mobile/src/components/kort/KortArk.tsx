import { useFocusEffect } from 'expo-router';
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import { BackHandler, Pressable, StyleSheet, View, useWindowDimensions } from 'react-native';
import { Gesture, GestureDetector } from 'react-native-gesture-handler';
import Animated, { cancelAnimation, useAnimatedStyle, useSharedValue, withSpring } from 'react-native-reanimated';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { scheduleOnRN } from 'react-native-worklets';
import { Colors, NavigationSize, Radius, Space } from '../../theme/tokens';

const HOEJDER = ['skjult', 'lille', 'halv', 'hel'] as const;
const SKJULT_HOEJDE = NavigationSize.mapSheetGrabHeight;
const LILLE_HOEJDE = NavigationSize.mapSheetSmallHeight;
const FJEDER = { overshootClamping: true };

export type ArkHoejde = (typeof HOEJDER)[number];

// Arkets lister scroller i halv og fuld højde; i lille højde trækker et træk i listen arket op (projektejeren 5/12).
// Grebet og hovedet ændrer altid højden.
const ArkRulning = createContext(true);
export const useArkKanRulle = () => useContext(ArkRulning);
export const arkKanRulle = (hoejde: ArkHoejde) => hoejde === 'halv' || hoejde === 'hel';

type Props = {
  hoejde: ArkHoejde;
  onHoejde(h: ArkHoejde): void;
  onFastHoejdePx(px: number): void;
  onTilbage(): boolean;
  hoved?: ReactNode;
  children: ReactNode;
};

export function KortArk({ hoejde, onHoejde, onFastHoejdePx, onTilbage, hoved, children }: Props) {
  const { top } = useSafeAreaInsets();
  const { height: vinduesHoejde } = useWindowDimensions();
  const [rammeHoejde, setRammeHoejde] = useState<number>();
  const [hovedHoejde, setHovedHoejde] = useState(0);
  // Rammen slutter ved fanebjælken. Arket kan højst nå op til statuslinjen.
  const hel = Math.max(SKJULT_HOEJDE, (rammeHoejde ?? vinduesHoejde) - top);
  // Behold plads til en række under hovedet, også når tekststørrelsen ændres.
  const lille = Math.min(hel, Math.max(LILLE_HOEJDE, hovedHoejde + NavigationSize.pressTarget));
  const halv = Math.min(hel, Math.max(lille, Math.round(vinduesHoejde / 2)));
  const indeks = HOEJDER.indexOf(hoejde);
  const fastHoejde = [SKJULT_HOEJDE, lille, halv, hel][indeks];
  const hoejdePx = useSharedValue(fastHoejde);
  const traekStart = useSharedValue(fastHoejde);
  const meldHoejde = useRef(onFastHoejdePx);
  useEffect(() => { meldHoejde.current = onFastHoejdePx; }, [onFastHoejdePx]);
  const meldFastHoejde = useCallback((px: number) => meldHoejde.current(px), []);

  useEffect(() => {
    hoejdePx.set(withSpring(fastHoejde, FJEDER, (faerdig) => {
      if (faerdig) scheduleOnRN(meldFastHoejde, fastHoejde);
    }));
  }, [fastHoejde, hoejdePx, meldFastHoejde]);

  useFocusEffect(useCallback(() => {
    const tilbage = BackHandler.addEventListener('hardwareBackPress', () => {
      if (onTilbage()) return true;
      if (hoejde === 'skjult' || hoejde === 'lille') return false;
      onHoejde('lille');
      return true;
    });
    return () => tilbage.remove();
  }, [hoejde, onHoejde, onTilbage]));

  const lavPan = useCallback(() => Gesture.Pan()
    .activeOffsetY([-10, 10])
    .failOffsetX([-10, 10])
    .onStart(() => {
      cancelAnimation(hoejdePx);
      traekStart.set(hoejdePx.get());
    })
    .onUpdate(({ translationY }) => {
      hoejdePx.set(Math.max(SKJULT_HOEJDE, Math.min(hel, traekStart.get() - translationY)));
    })
    .onEnd(({ velocityY }, afsluttet) => {
      let naeste = indeks;
      if (afsluttet) {
        const maal = hoejdePx.get() - velocityY * 0.15;
        const snap = [SKJULT_HOEJDE, lille, halv, hel];
        for (let i = 0; i < snap.length; i++) {
          if (Math.abs(snap[i] - maal) < Math.abs(snap[naeste] - maal)) naeste = i;
        }
      }
      if (naeste !== indeks) {
        scheduleOnRN(onHoejde, HOEJDER[naeste]);
      } else {
        hoejdePx.set(withSpring(fastHoejde, FJEDER, (faerdig) => {
          if (faerdig) scheduleOnRN(meldFastHoejde, fastHoejde);
        }));
      }
    }), [fastHoejde, halv, hel, hoejdePx, indeks, lille, meldFastHoejde, onHoejde, traekStart]);
  const kanRulle = arkKanRulle(hoejde);
  const pan = useMemo(() => lavPan(), [lavPan]);
  const indholdsPan = useMemo(() => lavPan().enabled(!kanRulle).withTestId('arkets-indhold'), [kanRulle, lavPan]);
  const animeretHoejde = useAnimatedStyle(() => ({ height: hoejdePx.get() }));
  const skjult = hoejde === 'skjult';
  const indholdsAdgang = {
    accessibilityElementsHidden: skjult,
    importantForAccessibility: skjult ? 'no-hide-descendants' : 'auto',
    pointerEvents: skjult ? 'none' : 'box-none',
  } as const;

  return (
    <View pointerEvents="box-none" style={StyleSheet.absoluteFill} onLayout={(e) => setRammeHoejde(e.nativeEvent.layout.height)}>
      <Animated.View style={[styles.ark, animeretHoejde]}>
        <GestureDetector gesture={pan}>
          <View collapsable={false} onLayout={(e) => setHovedHoejde(e.nativeEvent.layout.height)}>
            <Pressable
              accessibilityRole="adjustable"
              accessibilityLabel="Arkets højde"
              accessibilityValue={{ text: hoejde }}
              accessibilityActions={[{ name: 'increment', label: 'Større' }, { name: 'decrement', label: 'Mindre' }]}
              onAccessibilityAction={({ nativeEvent: { actionName } }) => {
                if (actionName === 'increment' && indeks < HOEJDER.length - 1) onHoejde(HOEJDER[indeks + 1]);
                if (actionName === 'decrement' && indeks > 0) onHoejde(HOEJDER[indeks - 1]);
              }}
              onPress={() => onHoejde(HOEJDER[(indeks + 1) % HOEJDER.length])}
              style={styles.greb}
            >
              <View style={styles.haandtag} />
            </Pressable>
            {hoved && <View {...indholdsAdgang} style={styles.hoved}>{hoved}</View>}
          </View>
        </GestureDetector>
        {/* I halv og fuld højde scroller listen selv; i lille højde flytter et træk i listen arket. */}
        <GestureDetector gesture={indholdsPan}>
          <View collapsable={false} {...indholdsAdgang} style={styles.indhold}>
            <ArkRulning.Provider value={kanRulle}>{children}</ArkRulning.Provider>
          </View>
        </GestureDetector>
      </Animated.View>
    </View>
  );
}

const styles = StyleSheet.create({
  ark: {
    position: 'absolute',
    bottom: 0,
    left: 0,
    right: 0,
    overflow: 'hidden',
    backgroundColor: Colors.surfaceRaised,
    borderTopLeftRadius: Radius.sheet,
    borderTopRightRadius: Radius.sheet,
  },
  hoved: { marginHorizontal: Space[4] },
  indhold: { flex: 1, marginHorizontal: Space[4] },
  greb: { minHeight: NavigationSize.mapSheetGrabHeight, justifyContent: 'center', alignItems: 'center' },
  haandtag: {
    width: NavigationSize.mapSheetHandleWidth,
    height: NavigationSize.mapSheetHandleHeight,
    borderRadius: Radius.round,
    backgroundColor: Colors.lineStrong,
  },
});
