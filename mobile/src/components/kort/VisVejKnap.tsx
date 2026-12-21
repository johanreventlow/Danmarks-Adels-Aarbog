import { ActionSheetIOS, Alert, Linking, Platform, Pressable, StyleSheet } from 'react-native';
import type { KortSted } from '../../data/kort';
import { visVejValg } from '../../data/visVej';
import { Colors, NavigationSize, Radius, Space } from '../../theme/tokens';
import { BtnLabel } from '../Typography';

export function VisVejKnap({ sted }: { sted: KortSted }) {
  function vaelgKortapp() {
    const platform = Platform.OS;
    if (platform !== 'ios' && platform !== 'android') return;

    const valg = visVejValg(sted, platform);
    function aabn(url: string) {
      void Linking.openURL(url).catch(() => Alert.alert('Kunne ikke åbne kortappen'));
    }
    if (platform === 'android') {
      aabn(valg[0].url);
      return;
    }
    ActionSheetIOS.showActionSheetWithOptions({
      options: [...valg.map(({ etiket }) => etiket), 'Annuller'],
      cancelButtonIndex: valg.length,
    }, (indeks) => {
      const valgt = valg[indeks];
      if (valgt) aabn(valgt.url);
    });
  }

  function visVej() {
    if (sted.omtrentlig === 'ingen') {
      vaelgKortapp();
      return;
    }
    Alert.alert('Placeringen er omtrentlig. Vis vej alligevel?', undefined, [
      { text: 'Annuller', style: 'cancel' },
      { text: 'Vis vej', onPress: vaelgKortapp },
    ]);
  }

  return (
    <Pressable accessibilityRole="button" accessibilityLabel="Vis vej" onPress={visVej} style={styles.knap}>
      <BtnLabel color={Colors.onBordeaux}>Vis vej</BtnLabel>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  knap: {
    alignSelf: 'flex-start',
    alignItems: 'center',
    justifyContent: 'center',
    minHeight: NavigationSize.pressTarget,
    minWidth: NavigationSize.pressTarget,
    paddingHorizontal: Space[3],
    borderRadius: Radius.field,
    backgroundColor: Colors.bordeaux,
  },
});
