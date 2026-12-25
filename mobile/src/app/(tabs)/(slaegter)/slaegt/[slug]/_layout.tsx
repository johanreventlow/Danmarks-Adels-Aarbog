import { Stack, useLocalSearchParams } from 'expo-router';
import { Pressable, StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { skaermLayout } from '@/components/Fejlgraense';
import { useAabnSlaegtArk } from '@/components/SlaegtArk';
import { BtnLabel, Serif } from '@/components/Typography';
import { findSlaegt } from '@/data/slaegter';
import { PraesensProvider } from '@/navigation/PraesensGrundlag';
import { Colors, NavigationSize, Radius, Space, Type } from '@/theme/tokens';

export const unstable_settings = { initialRouteName: 'index' };

export default function SlaegtLayout() {
  const { slug } = useLocalSearchParams<{ slug: string }>();
  if (!findSlaegt(slug)) return <UkendtSlaegt />;

  return (
    <PraesensProvider>
      <Stack screenLayout={skaermLayout} screenOptions={{ headerShown: false, contentStyle: { backgroundColor: Colors.surfaceGround } }} />
    </PraesensProvider>
  );
}

function UkendtSlaegt() {
  const aabnArk = useAabnSlaegtArk();
  const { top } = useSafeAreaInsets();
  return (
    <View style={[styles.tomt, { paddingTop: top + Space[5] }]}>
      <Serif accessibilityRole="header" size={Type.displayLg.fontSize} style={styles.besked}>
        Slægten findes ikke i appen endnu
      </Serif>
      <Pressable accessibilityRole="button" onPress={aabnArk} style={styles.vaelg}>
        <BtnLabel color={Colors.inkOnInverse}>Vælg en slægt</BtnLabel>
      </Pressable>
    </View>
  );
}

const styles = StyleSheet.create({
  tomt: { flex: 1, justifyContent: 'center', alignItems: 'center', gap: Space[4], paddingHorizontal: Space[5], backgroundColor: Colors.surfaceGround },
  besked: { textAlign: 'center' },
  vaelg: { minHeight: NavigationSize.pressTarget, justifyContent: 'center', paddingHorizontal: Space[4], borderRadius: Radius.field, backgroundColor: Colors.bordeaux },
});
