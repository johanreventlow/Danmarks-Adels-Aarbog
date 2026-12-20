import { Pressable, View } from 'react-native';
import { BtnLabel } from '../Typography';
import { Colors } from '../../theme/tokens';
import { personEditorSheetStyles as editorStyles } from './personEditorSheetStyles';

export function SheetButtons({ marginTop, onGem, onClose, gemLabel, gemDisabled }: { marginTop?: number; onGem: () => void; onClose: () => void; gemLabel?: string; gemDisabled?: boolean }) {
  return (
    <View style={{ flexDirection: 'row', gap: 8, marginTop: marginTop ?? 12 }}>
      <Pressable style={[editorStyles.addOpret, gemDisabled ? { opacity: 0.4 } : null]} disabled={gemDisabled}
        accessibilityState={{ disabled: !!gemDisabled }} onPress={onGem}><BtnLabel color="#fff">{gemLabel ?? 'Gem'}</BtnLabel></Pressable>
      <Pressable style={editorStyles.addAnnuller} onPress={onClose}><BtnLabel color={Colors.inkMuted}>Annullér</BtnLabel></Pressable>
    </View>
  );
}
