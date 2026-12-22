// #444 §3: opstartens tolerante kald kan ende i en tom liste. Så mangler der linjer, embeder, våben m.m., og læseren
// skal vide det. Ingen »Prøv igen«: et load() fra live-data viser indlæsningsskærmen og kan i værste fald erstatte de
// rigtige data med en fejlbesked.
import { AccessibilityInfo, Platform, StyleSheet, View } from 'react-native';
import { useStore } from '../store/useStore';
import { Colors, Space } from '../theme/tokens';
import { Kicker } from './Typography';

const TEKST = 'Nogle oplysninger kunne ikke hentes, så der kan mangle noget. Luk appen helt, og åbn den igen for at prøve igen.';

const skalVises = (s: ReturnType<typeof useStore.getState>) => s.status === 'ready' && s.source === 'live' && s.ufuldstaendig;

// iOS har ingen »live region«, så VoiceOver får beskeden sagt. Ét abonnement for hele appen: flere skærme med beskeden
// kan være monteret på samme tid, og den skal kun læses op én gang.
useStore.subscribe((ny, foer) => {
  if (Platform.OS === 'ios' && skalVises(ny) && !skalVises(foer)) {
    AccessibilityInfo.announceForAccessibilityWithOptions(TEKST, { queue: true });
  }
});

export function UfuldstaendigBesked() {
  const vis = useStore(skalVises);
  if (!vis) return null;
  return (
    <View style={styles.banner} accessible accessibilityRole="alert" accessibilityLiveRegion="polite">
      <Kicker color={Colors.bordeaux} size={9} style={styles.tekst}>{TEKST}</Kicker>
    </View>
  );
}

const styles = StyleSheet.create({
  banner: { backgroundColor: Colors.bordeauxTint, paddingVertical: 5, paddingHorizontal: Space[3], alignItems: 'center' },
  tekst: { textTransform: 'none', textAlign: 'center' },
});
