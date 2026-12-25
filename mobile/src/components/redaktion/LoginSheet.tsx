import { useState } from 'react';
import { KeyboardAvoidingView, Modal, Platform, Pressable, StyleSheet, TextInput, View } from 'react-native';
import { oversaetLaeseFejl } from '../../data/redaktionWrite';
import { useStore } from '../../store/useStore';
import { Border, Colors, Fonts, Radius } from '../../theme/tokens';
import { BtnLabel, Mono, Serif } from '../Typography';

export function LoginSheet({ visible, onClose }: { visible: boolean; onClose: () => void }) {
  const doSignIn = useStore((s) => s.doSignIn);
  const [email, setEmail] = useState('');
  const [pw, setPw] = useState('');
  const [fejl, setFejl] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  // Felterne må ikke blive stående til den næste, der åbner arket (#552). E-mailen består, til login er lykkedes.
  function luk() { setPw(''); onClose(); }

  async function submit() {
    setBusy(true); setFejl(null);
    try { await doSignIn(email.trim(), pw); setEmail(''); luk(); }
    catch (e) { setFejl(oversaetLaeseFejl(e instanceof Error ? e.message : String(e))); }
    finally { setBusy(false); }
  }

  return (
    <Modal visible={visible} transparent animationType="slide" onRequestClose={luk}>
      <KeyboardAvoidingView
        style={{ flex: 1 }}
        behavior={Platform.OS === 'ios' ? 'padding' : undefined}>
        <Pressable style={styles.backdrop} onPress={luk} />
        <View style={styles.sheet}>
          <View style={styles.handle} />
          <Serif size={22} style={{ marginBottom: 14 }}>Log ind</Serif>
          <TextInput style={styles.input} placeholder="E-mail" placeholderTextColor={Colors.inkMuted} autoCapitalize="none"
            keyboardType="email-address" value={email} onChangeText={setEmail} />
          <TextInput style={styles.input} placeholder="Adgangskode" placeholderTextColor={Colors.inkMuted} secureTextEntry
            value={pw} onChangeText={setPw} />
          {fejl ? <Mono size={11} color={Colors.bordeaux} style={{ marginBottom: 8 }}>{fejl}</Mono> : null}
          <Pressable style={[styles.btn, busy && { opacity: 0.6 }]} disabled={busy} onPress={submit}>
            <BtnLabel color="#fff">{busy ? 'Logger ind…' : 'Log ind'}</BtnLabel>
          </Pressable>
        </View>
      </KeyboardAvoidingView>
    </Modal>
  );
}

const styles = StyleSheet.create({
  backdrop: { flex: 1, backgroundColor: 'rgba(34,31,26,0.4)' },
  sheet: { backgroundColor: Colors.surfaceGround, borderTopLeftRadius: Radius.sheet,
    borderTopRightRadius: Radius.sheet, padding: 20, paddingBottom: 36 },
  handle: { alignSelf: 'center', width: 38, height: 4, borderRadius: 2,
    backgroundColor: Border.medium, marginBottom: 14 },
  input: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light,
    borderRadius: Radius.field, padding: 12, marginBottom: 10, fontFamily: Fonts.sans, fontSize: 15, color: Colors.ink },
  btn: { backgroundColor: Colors.bordeaux, borderRadius: Radius.field, padding: 14, alignItems: 'center' },
});
