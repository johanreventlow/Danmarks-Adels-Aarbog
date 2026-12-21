import { Stack } from 'expo-router';
import { Colors } from '@/theme/tokens';

export const unstable_settings = { initialRouteName: 'slaegter' };

export default function SlaegterLayout() {
  return <Stack screenOptions={{ headerShown: false, contentStyle: { backgroundColor: Colors.surfaceGround } }} />;
}
