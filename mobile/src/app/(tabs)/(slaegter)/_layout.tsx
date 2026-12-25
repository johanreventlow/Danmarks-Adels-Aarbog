import { Stack } from 'expo-router';
import { skaermLayout } from '@/components/Fejlgraense';
import { Colors } from '@/theme/tokens';

export const unstable_settings = { initialRouteName: 'slaegter' };

export default function SlaegterLayout() {
  return <Stack screenLayout={skaermLayout} screenOptions={{ headerShown: false, contentStyle: { backgroundColor: Colors.surfaceGround } }} />;
}
