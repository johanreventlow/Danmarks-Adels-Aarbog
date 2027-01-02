import { Ionicons } from '@expo/vector-icons';
import { useRouter } from 'expo-router';
import { useContext } from 'react';
import { Pressable, StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { useFaellesBogmaerker } from '../../navigation/BogmaerkerProvider';
import { Colors, NavigationSize, Radius, Shadow, Space, Type } from '../../theme/tokens';
import { BookmarkIcon } from '../BookmarkIcon';
import { AabnMenu } from '../TabTopBar';
import { Mono } from '../Typography';

export function KortKnapper({ fane, onTilbage, onForrige, onFind, finder, bundPadding }: {
  fane: boolean;
  onTilbage(): void;
  onForrige?: () => void; // udeladt, når der ikke er et tidligere udsnit at vende tilbage til
  onFind(): void;
  finder: boolean;
  bundPadding: number;
}) {
  const router = useRouter();
  const aabnMenu = useContext(AabnMenu);
  const { count } = useFaellesBogmaerker();
  const { top, left, right } = useSafeAreaInsets();
  const visTilbage = !fane && router.canGoBack();

  return (
    <>
      <View pointerEvents="box-none" style={[styles.raekke, {
        top: top + Space[2], left: left + Space[3], right: right + Space[3],
      }]}>
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={visTilbage ? 'Tilbage' : 'Åbn menu'}
          onPress={visTilbage ? onTilbage : aabnMenu}
          style={styles.knap}
        >
          <Ionicons name={visTilbage ? 'chevron-back' : 'menu-outline'} size={NavigationSize.smallCrest} color={Colors.ink} />
        </Pressable>
        <Pressable
          accessibilityRole="link"
          accessibilityLabel="Bogmærker"
          accessibilityHint={`${count} gemt`}
          onPress={() => router.push('/min-side/bogmaerker')}
          style={styles.knap}
        >
          <BookmarkIcon />
          {count > 0 && (
            <View style={styles.taeller}>
              <Mono size={Type.label.fontSize} color={Colors.onBordeaux} style={styles.taellerTekst}>{count}</Mono>
            </View>
          )}
        </Pressable>
      </View>
      {onForrige && (
        <Pressable accessibilityRole="button" accessibilityLabel="Tilbage til det forrige på kortet" onPress={onForrige}
          style={[styles.knap, { position: 'absolute', left: left + Space[3], bottom: bundPadding + Space[3] }]}>
          <Ionicons name="arrow-undo-outline" size={NavigationSize.smallCrest} color={Colors.bordeaux} />
        </Pressable>
      )}
      <Pressable
        accessibilityRole="button"
        accessibilityLabel="Min placering"
        accessibilityState={{ busy: finder, disabled: finder }}
        disabled={finder}
        onPress={onFind}
        style={[styles.knap, { position: 'absolute', right: right + Space[3], bottom: bundPadding + Space[3] }]}
      >
        <Ionicons name="locate-outline" size={NavigationSize.smallCrest} color={Colors.bordeaux} />
      </Pressable>
    </>
  );
}

const styles = StyleSheet.create({
  raekke: { position: 'absolute', flexDirection: 'row', justifyContent: 'space-between' },
  knap: {
    width: NavigationSize.pressTarget,
    height: NavigationSize.pressTarget,
    alignItems: 'center',
    justifyContent: 'center',
    borderRadius: Radius.round,
    backgroundColor: Colors.surfaceRaised,
    ...Shadow.card,
  },
  taeller: {
    position: 'absolute', top: 0, right: 0, minWidth: Space[4], minHeight: Space[4],
    paddingHorizontal: Space[1], borderRadius: Radius.round, backgroundColor: Colors.bordeaux,
    alignItems: 'center', justifyContent: 'center',
  },
  taellerTekst: { letterSpacing: 0 },
});
