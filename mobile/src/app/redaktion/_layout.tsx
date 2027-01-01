// Redaktions-segment: egen Stack, skjult header (skærme har egen hero/TopBar). Adskilt fra
// publikums-(tabs). person/[id] pushes uden for tabbaren (spec §2).
import { useEffect } from 'react';
import { Alert } from 'react-native';
import { Stack } from 'expo-router';
import { skaermLayout } from '../../components/Fejlgraense';
import { genindlaesRedaktion } from '../../store/genindlaesRedaktion';
import { useStore } from '../../store/useStore';

export default function RedaktionLayout() {
  const rolle = useStore((s) => s.rolle);
  const redaktionStatus = useStore((s) => s.redaktionStatus);
  const loadRedaktionModel = useStore((s) => s.loadRedaktionModel);
  useEffect(() => {
    if (rolle === 'redaktion' && redaktionStatus === 'idle') loadRedaktionModel();
  }, [rolle, redaktionStatus, loadRedaktionModel]);
  // Lister, der ikke kunne hentes, er tomme og må ikke ligne »ingen« (#860, rest fra R39-10). Siges ved hver ny model.
  const model = useStore((s) => s.redaktionModel);
  const ufuldstaendig = useStore((s) => s.redaktionUfuldstaendig);
  useEffect(() => {
    if (!model || !ufuldstaendig) return;
    Alert.alert('Nogle oplysninger mangler', 'De kunne ikke hentes, så lister og felter kan se tomme ud.', [
      { text: 'Luk', style: 'cancel' },
      { text: 'Prøv igen', onPress: () => { void genindlaesRedaktion(); } },
    ]);
  }, [model, ufuldstaendig]);

  return (
    <Stack screenLayout={skaermLayout} screenOptions={{ headerShown: false }}>
      <Stack.Screen name="(red-tabs)" />
      <Stack.Screen name="person/[id]" />
      <Stack.Screen name="entitet/person" />
      <Stack.Screen name="entitet/[type]" />
      <Stack.Screen name="entitet/medie/[id]" />
      <Stack.Screen name="sammenlign" />
      <Stack.Screen name="foraeldre-konflikter" />
    </Stack>
  );
}
