import { StyleSheet, View } from 'react-native';
import { SlaegtListe } from '@/components/SlaegtArk';
import { TabTopBar } from '@/components/TabTopBar';
import { Colors, Space } from '@/theme/tokens';

export default function Slaegter() {
  return (
    <View style={styles.screen}>
      <TabTopBar title="Slægterne" />
      <View style={styles.list}><SlaegtListe /></View>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: Colors.surfaceGround },
  list: { flex: 1, gap: Space[3], paddingHorizontal: Space[4], paddingTop: Space[4] },
});
