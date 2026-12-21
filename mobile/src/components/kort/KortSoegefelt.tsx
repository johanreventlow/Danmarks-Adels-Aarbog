import { Ionicons } from '@expo/vector-icons';
import { Pressable, StyleSheet, TextInput, View } from 'react-native';
import { Border, Colors, Fonts, NavigationSize, Radius, Space, Type } from '../../theme/tokens';
import { BtnLabel } from '../Typography';

const ETIKET = 'Søg person, sted, gods';
const RYD = '× Ryd søgning';

export function KortSoegefelt({ vaerdi, kanRydde, onFokus, onTekst, onRyd }: {
  vaerdi: string;
  kanRydde: boolean;
  onFokus(): void;
  onTekst(q: string): void;
  onRyd(): void;
}) {
  return (
    <View style={styles.felt}>
      <Ionicons name="search" size={NavigationSize.smallCrest} color={Colors.inkMuted} accessible={false} />
      <TextInput
        accessibilityLabel={ETIKET}
        placeholder={ETIKET}
        placeholderTextColor={Colors.inkMuted}
        autoCorrect={false}
        returnKeyType="search"
        value={vaerdi}
        onFocus={onFokus}
        onChangeText={onTekst}
        style={styles.input}
      />
      {kanRydde && (
        <Pressable accessibilityRole="button" accessibilityLabel={RYD} onPress={onRyd} style={styles.ryd}>
          <BtnLabel color={Colors.bordeaux}>{RYD}</BtnLabel>
        </Pressable>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  felt: {
    flexDirection: 'row', alignItems: 'center', gap: Space[2], paddingHorizontal: Space[2],
    backgroundColor: Colors.surfaceGround, borderColor: Border.medium,
    borderWidth: StyleSheet.hairlineWidth, borderRadius: Radius.field,
  },
  input: {
    flex: 1, minHeight: NavigationSize.pressTarget, color: Colors.ink,
    fontFamily: Fonts.sans, fontSize: Type.body.fontSize,
  },
  ryd: {
    justifyContent: 'center', minHeight: NavigationSize.pressTarget,
    minWidth: NavigationSize.pressTarget, paddingHorizontal: Space[2],
  },
});
