import { useEffect, useMemo, useRef, useState } from 'react';
import { Modal, Platform, Pressable, ScrollView, TextInput, View } from 'react-native';
import { useStore } from '../../store/useStore';
import { Colors } from '../../theme/tokens';
import { Body, Mono, Serif } from '../Typography';
import { TastaturRamme } from '../TastaturRamme';
import { pickerSheetStyles } from './pickerSheetStyles';

// Efter et valg skjules Modal'en (komponenten forbliver monteret), og `onLukket` meldes, når den faktisk er væk:
// iOS: Modal's onDismiss; Android: en frame efter lukningen (som SammenlignArk). Uden `onLukket` kaldes `onClose`.
// Luk uden valg (baggrund/tilbage) kalder `onClose` straks.
export function EntitetPicker({ type, onValg, onClose, onLukket }: {
  type: 'organisation' | 'estate';
  onValg: (v: { objektType: string; objektId: string; navn: string }) => void;
  onClose: () => void;
  onLukket?: () => void;
}) {
  const aux = useStore((s) => s.redaktionAux);
  const [query, setQuery] = useState('');
  const [aaben, setAaben] = useState(true);
  const harValgt = useRef(false);
  const meldt = useRef(false);
  const meldLukket = () => {
    if (!harValgt.current || meldt.current) return;
    meldt.current = true;
    (onLukket ?? onClose)();
  };
  useEffect(() => {
    if (aaben) return;
    if (Platform.OS === 'android') {
      const frame = requestAnimationFrame(meldLukket);
      return () => cancelAnimationFrame(frame);
    }
    // iOS: onDismiss kan udeblive (Modal under skærmskift); faldbak så vælgerens kalder aldrig hænger. `meldt` gør det idempotent.
    const timer = setTimeout(meldLukket, 600);
    return () => clearTimeout(timer);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [aaben]);
  const liste = useMemo(() => {
    const base = type === 'organisation'
      ? (aux?.orgListe ?? []).map((o) => ({ id: o.id, navn: o.navn }))
      : (aux?.godsListe ?? []).filter((g) => g.slags !== 'ikke_gods').map((g) => ({ id: g.id, navn: g.navn }));
    const q = query.trim().toLowerCase();
    return q ? base.filter((x) => x.navn.toLowerCase().includes(q)) : base;
  }, [aux, type, query]);

  return (
    <Modal visible={aaben} transparent animationType="slide" onRequestClose={onClose}
      onDismiss={Platform.OS === 'ios' ? meldLukket : undefined}>
      <TastaturRamme>
      <Pressable style={pickerSheetStyles.backdrop} onPress={onClose} />
      <View style={pickerSheetStyles.sheet}>
        <Serif size={20} style={{ marginBottom: 10 }}>{type === 'organisation' ? 'Vælg organisation' : 'Vælg gods'}</Serif>
        <TextInput style={pickerSheetStyles.input} placeholder="Søg…" placeholderTextColor={Colors.inkMuted}
          value={query} onChangeText={setQuery} autoFocus />
        <ScrollView style={{ maxHeight: 320 }} keyboardShouldPersistTaps="handled">
          {liste.length === 0 ? <Body color={Colors.inkMuted} style={{ padding: 12 }}>Ingen.</Body> : null}
          {liste.map((x) => (
            <Pressable key={x.id} style={pickerSheetStyles.row}
              onPress={() => {
                harValgt.current = true;
                onValg({ objektType: type, objektId: x.id, navn: x.navn });
                setAaben(false);
              }}>
              <Body size={14}>{x.navn}</Body>
              <Mono size={8} color={Colors.inkMuted}>#{x.id}</Mono>
            </Pressable>
          ))}
        </ScrollView>
      </View>
      </TastaturRamme>
    </Modal>
  );
}
