import { Ionicons } from '@expo/vector-icons';
import { useRouter } from 'expo-router';
import { createContext, useContext } from 'react';
import { Pressable, StyleSheet, View } from 'react-native';
import { useFaellesBogmaerker } from '../navigation/BogmaerkerProvider';
import { Colors, NavigationSize, Radius, Space, Type } from '../theme/tokens';
import { BookmarkIcon } from './BookmarkIcon';
import { TopBar, type TopBarIndhold } from './TopBar';
import { Mono } from './Typography';

export const AabnMenu = createContext<() => void>(() => {});

export function TabTopBar(props: TopBarIndhold) {
  const router = useRouter();
  const aabnMenu = useContext(AabnMenu);
  const { count } = useFaellesBogmaerker();

  return (
    <TopBar
      {...props}
      left={
        <Pressable accessibilityRole="button" accessibilityLabel="Åbn menu" onPress={aabnMenu} style={styles.button}>
          <Ionicons name="menu-outline" size={NavigationSize.smallCrest} color={Colors.ink} />
        </Pressable>
      }
      right={
        <Pressable
          accessibilityRole="link"
          accessibilityLabel="Bogmærker"
          accessibilityHint={`${count} gemt`}
          onPress={() => router.push('/min-side/bogmaerker')}
          style={styles.button}>
          <BookmarkIcon />
          {count > 0 && (
            <View style={styles.badge}>
              <Mono color={Colors.onBordeaux} style={styles.badgeText}>{count}</Mono>
            </View>
          )}
        </Pressable>
      }
    />
  );
}

const styles = StyleSheet.create({
  button: { minWidth: NavigationSize.pressTarget, minHeight: NavigationSize.pressTarget, alignItems: 'center', justifyContent: 'center' },
  badge: {
    position: 'absolute', top: 0, right: 0, minWidth: Space[4], minHeight: Space[4],
    paddingHorizontal: Space[1], borderRadius: Radius.round, backgroundColor: Colors.bordeaux,
    alignItems: 'center', justifyContent: 'center',
  },
  badgeText: { fontSize: Type.label.fontSize, letterSpacing: 0 },
});
