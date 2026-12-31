// En læsefejl i en sektion: siges som fejl med »Prøv igen« — aldrig som tom sektion (review 37 W2).
import { Pressable, StyleSheet, View } from 'react-native';
import { Body, BtnLabel } from '../Typography';
import { Colors, Radius } from '../../theme/tokens';

export function HenteFejl({ hvad, onProevIgen, hidtidige = false }: { hvad: string; onProevIgen: () => void; hidtidige?: boolean }) {
  return (
    <View style={s.boks}>
      <Body size={12.5} color={Colors.danger} style={{ flex: 1 }}>Kunne ikke hente {hvad}.{hidtidige ? ' Du ser det, der blev hentet før.' : ''}</Body>
      <Pressable onPress={onProevIgen} accessibilityRole="button" hitSlop={8}>
        <BtnLabel size={12} color={Colors.bordeaux}>Prøv igen</BtnLabel>
      </Pressable>
    </View>
  );
}

const s = StyleSheet.create({
  boks: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 10,
    borderWidth: 1,
    borderColor: Colors.danger,
    borderRadius: Radius.field,
    backgroundColor: Colors.dangerTint,
    paddingHorizontal: 12,
    paddingVertical: 9,
    marginVertical: 8,
  },
});
