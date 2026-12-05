import { StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { SlaegtListe } from '@/components/SlaegtArk';
import { Serif } from '@/components/Typography';
import { Colors, Space, Type } from '@/theme/tokens';

export default function Slaegter() {
  const { top } = useSafeAreaInsets();

  return (
    <View style={[styles.screen, { paddingTop: top + Space[4] }]}>
      <Serif size={Type.displayLg.fontSize} accessibilityRole="header">Slægterne</Serif>
      <SlaegtListe />
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, gap: Space[3], paddingHorizontal: Space[4], backgroundColor: Colors.surfaceGround },
});
