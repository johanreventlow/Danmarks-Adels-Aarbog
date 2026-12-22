// En ukendt adresse i appen, fx et gammelt link (#820, lav 7). Uden den viser expo-router sin engelske »Unmatched Route«.
import { useRouter } from 'expo-router';
import { Pressable, View } from 'react-native';
import { TopBar } from '../components/TopBar';
import { Body, BtnLabel } from '../components/Typography';
import { Colors } from '../theme/tokens';

export default function IkkeFundet() {
  const router = useRouter();
  return (
    <View style={{ flex: 1 }}>
      <TopBar title="Siden findes ikke" />
      <View style={{ padding: 24, gap: 8, alignItems: 'flex-start' }}>
        <Body>Linket fører ikke til en side i appen.</Body>
        <Pressable accessibilityRole="button" onPress={() => router.dismissTo('/')} style={{ minHeight: 44, justifyContent: 'center' }}>
          <BtnLabel color={Colors.bordeaux}>Gå til forsiden</BtnLabel>
        </Pressable>
      </View>
    </View>
  );
}
