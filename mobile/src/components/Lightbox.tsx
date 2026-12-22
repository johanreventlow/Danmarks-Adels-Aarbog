// Lightbox (mediehåndtering Slice A — planlagt i docs/superpowers/plans/
// 2026-07-05-billedstoerrelser-artikler-lightbox.md). Fuldskærms-modal til at se et billede i
// fuld størrelse. Bevidst KUN statisk visning (bruger-afklaring 2026-07-05: intet pinch-zoom,
// ingen swipe-dismiss-gestus — "bare større" er nok). Selvstændig implementering (ikke delt kode
// med web) — samme princip som buildBidirectionalColumns: ét beskrevet interaktionsmønster, to
// uafhængige implementeringer. Tap hvor som helst (inkl. selve billedet) lukker, matcher hvordan
// fotovisninger normalt opfører sig på mobil (modsat web, hvor klik på selve billedet er inert).
// `uri` er i dag den samme fil som thumbnailen (kun én størrelse findes endnu) — Slice B
// (media_variant, planen §1-2) skifter kaldernes uri til en 'large'-variant; denne komponent
// rører ikke ved dét, den viser bare den uri den får.
import { StatusBar } from 'expo-status-bar';
import { SignedImage } from './SignedImage';
import { Modal, Pressable, StyleSheet, View } from 'react-native';
import { Mono, Body } from './Typography';
import { Colors } from '../theme/tokens';
import { mediaCaption } from '@daa/core';

export type LightboxItem = { id: string; uri: string; titel?: string | null; kunstner?: string | null; datering?: string | null };

export function Lightbox({ items, index, onClose, onNavigate }: {
  items: LightboxItem[];
  index: number;
  onClose: () => void;
  onNavigate: (nextIndex: number) => void;
}) {
  const m = items[index];
  const harForrige = index > 0;
  const harNaeste = index < items.length - 1;
  if (!m) return null;
  const cap = mediaCaption(m);

  return (
    // Ikke `transparent`: over et gennemsigtigt lag bestemmer skærmen nedenunder statuslinjen, og ur og batteri bliver
    // sorte på sort.
    <Modal visible backdropColor={BAGGRUND} animationType="fade" onRequestClose={onClose}>
      <StatusBar style="light" />
      {/* Knapperne er søskende til baggrunden, ikke børn: en trykflade er ét element for VoiceOver, så knapper inde i
          den kan ikke nås (R38-31). Baggrunden er billedet for skærmlæseren; ×-knappen lukker. */}
      <View style={styles.ramme} accessibilityViewIsModal onAccessibilityEscape={onClose}>
        <Pressable style={styles.backdrop} onPress={onClose} accessibilityRole="image" accessibilityLabel={cap || 'Billede'}>
          <SignedImage uri={m.uri} style={styles.image} contentFit="contain" />
        </Pressable>
        {(cap || items.length > 1) && (
          <View style={styles.captionWrap} pointerEvents="none">
            {cap ? <Body size={13} color={Colors.inkOnInverse} style={{ textAlign: 'center' }}>{cap}</Body> : null}
            {items.length > 1 ? (
              <Mono size={10} color={Colors.inkMutedOnInverse} style={{ textAlign: 'center', marginTop: 4 }}>{index + 1} / {items.length}</Mono>
            ) : null}
          </View>
        )}
        {harForrige ? (
          <Pressable accessibilityRole="button" accessibilityLabel="Forrige billede" style={[styles.navBtn, styles.navLeft]} onPress={() => onNavigate(index - 1)} hitSlop={16}>
            <Mono size={30} color={Colors.inkOnInverse}>‹</Mono>
          </Pressable>
        ) : null}
        {harNaeste ? (
          <Pressable accessibilityRole="button" accessibilityLabel="Næste billede" style={[styles.navBtn, styles.navRight]} onPress={() => onNavigate(index + 1)} hitSlop={16}>
            <Mono size={30} color={Colors.inkOnInverse}>›</Mono>
          </Pressable>
        ) : null}
        <Pressable accessibilityRole="button" accessibilityLabel="Luk billedevisning" style={styles.closeBtn} onPress={onClose} hitSlop={16}>
          <Mono size={24} color={Colors.inkOnInverse}>×</Mono>
        </Pressable>
      </View>
    </Modal>
  );
}

const BAGGRUND = '#181614';

const styles = StyleSheet.create({
  ramme: { flex: 1 },
  backdrop: {
    flex: 1,
    backgroundColor: BAGGRUND,
    alignItems: 'center',
    justifyContent: 'center',
  },
  image: { width: '92%', height: '75%' },
  captionWrap: { position: 'absolute', bottom: 40, left: 24, right: 24 },
  closeBtn: { position: 'absolute', top: 52, right: 20, padding: 8 },
  navBtn: { position: 'absolute', top: '50%', marginTop: -22, padding: 10 },
  navLeft: { left: 8 },
  navRight: { right: 8 },
});
