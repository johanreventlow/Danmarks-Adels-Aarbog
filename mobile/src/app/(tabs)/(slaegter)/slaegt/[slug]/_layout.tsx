import { Stack, useLocalSearchParams } from 'expo-router';
import { useEffect } from 'react';
import { Pressable, StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { skaermLayout } from '@/components/Fejlgraense';
import { useAabnSlaegtArk } from '@/components/SlaegtArk';
import { Body, BtnLabel, Serif } from '@/components/Typography';
import { LoadGate } from '@/components/LoadGate';
import { TopBar } from '@/components/TopBar';
import { findSlaegt } from '@/data/slaegter';
import { noterBesoegtSlaegt } from '@/store/egneSlaegter';
import { useStore } from '@/store/useStore';
import { PraesensProvider } from '@/navigation/PraesensGrundlag';
import { Colors, NavigationSize, Radius, Space, Type } from '@/theme/tokens';

export const unstable_settings = { initialRouteName: 'index' };

export default function SlaegtLayout() {
  const { slug } = useLocalSearchParams<{ slug: string }>();
  const slaegter = useStore((s) => s.slaegter);
  // En gemt kopi kan være ældre end udgivelsen: vent på de friske data, før slægten kaldes ukendt.
  const hentet = useStore((s) => s.status === 'ready' && (s.source !== 'cache' || s.friskFejl));
  const kendt = !!findSlaegt(slug, slaegter);
  useEffect(() => { if (kendt) void noterBesoegtSlaegt(slug); }, [kendt, slug]);
  // En anden slægt end standardslægten kendes først, når data er hentet; indtil da er den hverken fundet eller ukendt.
  if (!kendt) return hentet ? <UkendtSlaegt /> : (
    <LoadGate header={<TopBar title="Slægt" />}>
      <View style={styles.tomt}><Body color={Colors.inkMuted}>Henter…</Body></View>
    </LoadGate>
  );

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
        Slægten findes ikke her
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
