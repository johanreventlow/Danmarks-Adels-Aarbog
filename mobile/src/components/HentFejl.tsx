// Vises, når Aarbogen hverken kunne hentes eller findes som lokal kopi på telefonen (#820, R38-15).
import { AccessibilityInfo, Platform, Pressable, ScrollView, StyleSheet } from 'react-native';
import { supabaseEnabled } from '../lib/supabase';
import { SKAL_OPDATERES, useStore } from '../store/useStore';
import { Colors, Space } from '../theme/tokens';
import { Body, BtnLabel, Mono, Serif } from './Typography';

// Titlen skal passe både uden net og ved et langsomt svar fra databasen.
export const HENTFEJL_TITEL = 'Aarbogen kunne ikke hentes';
const HENTFEJL_TEKST = 'Tjek, at telefonen har forbindelse til internettet, og prøv igen. Virker det ikke, så vent lidt.';
// Et byg uden mobile/.env: »Prøv igen« kan aldrig lykkes, så knappen udelades.
export const UDEN_OPSAETNING = 'Appen er bygget uden adresse på databasen (mobile/.env mangler).';

// iOS har ingen »live region«. Ét abonnement for hele appen: flere skærme kan vise beskeden, men den siges én gang.
useStore.subscribe((ny, foer) => {
  if (Platform.OS === 'ios' && ny.status === 'error' && foer.status !== 'error') {
    AccessibilityInfo.announceForAccessibilityWithOptions(HENTFEJL_TITEL, { queue: true });
  }
});

export function ProevIgen() {
  const load = useStore((s) => s.load);
  if (!supabaseEnabled) return null;
  return (
    <Pressable accessibilityRole="button" onPress={() => { void load(); }} style={styles.knap}>
      <BtnLabel color={Colors.bordeaux}>Prøv igen</BtnLabel>
    </Pressable>
  );
}

export function HentFejl() {
  const error = useStore((s) => s.error);
  const forGammel = error === SKAL_OPDATERES;
  return (
    <ScrollView style={styles.flade} contentContainerStyle={styles.indhold}>
      <Serif accessibilityRole="header" accessibilityLiveRegion="polite" size={22} style={styles.midt}>{HENTFEJL_TITEL}</Serif>
      <Body style={styles.midt}>{!supabaseEnabled ? UDEN_OPSAETNING : forGammel ? SKAL_OPDATERES : HENTFEJL_TEKST}</Body>
      <ProevIgen />
      {/* Et Release-build har ingen konsol: uden fejlteksten kan årsagen ikke ses. */}
      {error && !forGammel ? <Mono size={11} color={Colors.inkMuted} style={styles.midt}>{error}</Mono> : null}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  flade: { flex: 1, backgroundColor: Colors.surfaceGround },
  indhold: { flexGrow: 1, alignItems: 'center', justifyContent: 'center', padding: Space[5], gap: Space[3] },
  midt: { textAlign: 'center' },
  knap: { minHeight: 44, minWidth: 44, justifyContent: 'center', alignItems: 'center', paddingHorizontal: 16 },
});
