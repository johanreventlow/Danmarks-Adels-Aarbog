import { Ionicons } from '@expo/vector-icons';
import { Pressable, StyleSheet } from 'react-native';
import { Border, Colors, NavigationSize, Radius, Space, Type } from '@/theme/tokens';
import { BtnLabel, Serif } from '../Typography';

export function Soegefelt({ navn, onPress }: { navn: string | null; onPress: () => void }) {
  return (
    <Pressable accessibilityRole="button"
      accessibilityLabel={navn ? `Gå til person. Viser ${navn}` : 'Søg efter en person'}
      onPress={onPress} style={styles.felt}>
      <Ionicons name="search-outline" size={NavigationSize.smallCrest} color={Colors.inkMuted} />
      <Serif size={Type.body.fontSize} color={navn ? Colors.ink : Colors.inkMuted}
        numberOfLines={1} style={styles.navn}>
        {navn ?? 'Søg efter en person'}
      </Serif>
      <BtnLabel color={Colors.bordeaux}>Søg</BtnLabel>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  felt: {
    alignSelf: 'stretch', flexDirection: 'row', alignItems: 'center', gap: Space[2],
    minHeight: NavigationSize.pressTarget, marginHorizontal: Space[4], marginBottom: Space[2],
    paddingHorizontal: Space[3], paddingVertical: Space[1],
    borderWidth: StyleSheet.hairlineWidth, borderColor: Border.medium, borderRadius: Radius.field,
    backgroundColor: Colors.surfaceRaised,
  },
  navn: { flex: 1, minWidth: 0 },
});
