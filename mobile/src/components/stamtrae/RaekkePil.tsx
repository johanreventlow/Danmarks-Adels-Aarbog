import { Ionicons } from '@expo/vector-icons';
import { Pressable, StyleSheet } from 'react-native';
import { Colors, NavigationSize } from '@/theme/tokens';

const CIRKEL = 32;
const HIT_SLOP = (NavigationSize.pressTarget - CIRKEL) / 2;

export function RaekkePil({ retning, label, onPress }: {
  retning: 'forrige' | 'naeste';
  label: string;
  onPress: () => void;
}) {
  const forrige = retning === 'forrige';
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={label} hitSlop={HIT_SLOP}
      onPress={onPress} style={[styles.pil, forrige ? styles.venstre : styles.hoejre]}>
      <Ionicons name={forrige ? 'chevron-back' : 'chevron-forward'} size={20} color={Colors.inkOnInverse} />
    </Pressable>
  );
}

const styles = StyleSheet.create({
  pil: {
    position: 'absolute', top: '50%', marginTop: -CIRKEL / 2, zIndex: 1,
    width: CIRKEL, height: CIRKEL, borderRadius: CIRKEL / 2,
    alignItems: 'center', justifyContent: 'center', backgroundColor: 'rgba(34,31,26,0.68)',
  },
  venstre: { left: HIT_SLOP },
  hoejre: { right: HIT_SLOP },
});
