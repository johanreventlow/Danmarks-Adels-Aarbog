import { Ionicons } from '@expo/vector-icons';
import { useRouter } from 'expo-router';
import { useEffect, type ReactNode, type Ref } from 'react';
import { Pressable, StyleSheet, View, type ViewInstance } from 'react-native';
import Animated, { useAnimatedStyle, useSharedValue, withTiming } from 'react-native-reanimated';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { Border, Colors, Motion, NavigationSize, Space, Type } from '../theme/tokens';
import { Serif } from './Typography';

export type TopBarIndhold = {
  title: string;
  titelRef?: Ref<ViewInstance>;
  brand?: { ikon: ReactNode; synligt: boolean };
  subtitle?: ReactNode;
  action?: ReactNode;
  children?: ReactNode;
};

export function TopBar({ title, titelRef, brand, subtitle, showBack = true, left, right, action, children }: TopBarIndhold & {
  showBack?: boolean;
  left?: ReactNode;
  right?: ReactNode;
}) {
  const router = useRouter();
  const insets = useSafeAreaInsets();
  return (
    <View style={[styles.wrap, { paddingTop: insets.top }]}>
      <View style={styles.bar}>
        <View style={styles.side}>
          {left ?? (showBack && router.canGoBack() ? (
            <Pressable accessibilityRole="button" accessibilityLabel="Tilbage" style={styles.side} onPress={() => router.back()}>
              <Ionicons name="chevron-back" size={NavigationSize.smallCrest} color={Colors.bordeaux} />
            </Pressable>
          ) : null)}
        </View>
        {brand ? <BrandTitle title={title} {...brand} /> : subtitle ? (
          <View style={styles.center}>
            <Serif accessibilityRole="header" size={Type.title.fontSize} style={styles.subtitleTitle} numberOfLines={1}>{title}</Serif>
            {subtitle}
          </View>
        ) : titelRef ? (
          <View ref={titelRef} accessible accessibilityRole="header" accessibilityLabel={title} style={styles.titelmaal}>
            <Serif size={Type.name.fontSize} style={styles.subtitleTitle} numberOfLines={1}>{title}</Serif>
          </View>
        ) : (
          <Serif accessibilityRole="header" size={Type.name.fontSize} style={styles.title} numberOfLines={1}>{title}</Serif>
        )}
        {action}
        <View style={styles.side}>{right}</View>
      </View>
      {children}
    </View>
  );
}

function BrandTitle({ title, ikon, synligt }: { title: string; ikon: ReactNode; synligt: boolean }) {
  const opacity = useSharedValue(0);
  useEffect(() => {
    opacity.value = withTiming(synligt ? 1 : 0, { duration: Motion.brandFadeDuration });
  }, [opacity, synligt]);
  const fade = useAnimatedStyle(() => ({ opacity: opacity.value }));

  return (
    <Animated.View
      style={[styles.brand, fade]}
      accessibilityElementsHidden={!synligt}
      importantForAccessibility={synligt ? 'auto' : 'no-hide-descendants'}>
      {ikon}
      <Serif accessibilityRole="header" size={Type.name.fontSize} style={styles.brandName} numberOfLines={1}>{title}</Serif>
    </Animated.View>
  );
}

const styles = StyleSheet.create({
  wrap: {
    backgroundColor: Colors.surfaceGround,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: Border.light,
  },
  bar: {
    minHeight: NavigationSize.bar,
    flexDirection: 'row',
    alignItems: 'center',
    paddingHorizontal: Space[2],
  },
  side: { width: NavigationSize.pressTarget, height: NavigationSize.pressTarget, alignItems: 'center', justifyContent: 'center' },
  title: { flex: 1, textAlign: 'center' },
  titelmaal: { flex: 1 },
  center: { flex: 1, minWidth: 0, paddingTop: Space[2] },
  subtitleTitle: { textAlign: 'center' },
  brand: { flex: 1, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: Space[1] },
  brandName: { flexShrink: 1 },
});
