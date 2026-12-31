// LivsrejseKort (spec 2026-12-20) — personsidens minikort som én trykflade, der åbner kortet i fuld skærm.
// Minikortet forbliver låst (siden skal kunne rulle) og får ingen punkt-tryk: en gennemsigtig Pressable ligger OVEN PÅ
// WebView'et, som web's ExpandableMiniMap — pointerEvents på selve WebView'et respekteres ikke på Android.
// Laget er en Modal som billedernes Lightbox, men uden luk-ved-tryk omkring kortet: på iOS bobler WebView-tryk op til
// en omsluttende Pressable, så et punkt-tryk ville lukke laget. Det lukkes kun med ✕ og Androids tilbage.
import { MINI_MAX_ZOOM } from '@daa/map-style';
import { useEffect, useState } from 'react';
import { Modal, Pressable, StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import type { GeoPoint } from '../data/types';
import { Colors } from '../theme/tokens';
import { GeoMap } from './GeoMap';
import { Kicker, Mono } from './Typography';

export function LivsrejseKort({ points, personId, onVisSted, onAabnPerson }: {
  points: GeoPoint[];
  /** Sidens person: et punkt med et andet person-id er et hop til den person. */
  personId: string;
  /** Tryk på et af personens egne steder (eller en vielse): laget forbliver åbent. */
  onVisSted: (punkt: GeoPoint) => void;
  /** Hop til en anden person; kaldes først, når laget er lukket. */
  onAabnPerson: (personId: string) => void;
}) {
  const [aaben, setAaben] = useState(false);
  const [miniFejl, setMiniFejl] = useState(false);
  const [ventendePerson, setVentendePerson] = useState<string | null>(null);
  const insets = useSafeAreaInsets();
  const luk = () => setAaben(false);

  // Navigationen venter, til laget er lukket, så det aldrig ligger usynligt åbent over den næste side.
  useEffect(() => {
    if (aaben || ventendePerson == null) return;
    setVentendePerson(null);
    onAabnPerson(ventendePerson);
  }, [aaben, ventendePerson, onAabnPerson]);

  const onPointPress = (p: GeoPoint) => {
    if (p.personId && p.personId !== personId) {
      setVentendePerson(p.personId);
      luk();
      return;
    }
    onVisSted(p);
  };

  return (
    <View>
      <GeoMap points={points} mode="mini" onFejl={setMiniFejl} />
      {/* Trykfladen ligger over kortet og ville dække »Prøv igen«. */}
      {miniFejl ? null : <Pressable
        accessibilityRole="button"
        accessibilityLabel="Forstør kortet"
        onPress={() => setAaben(true)}
        style={styles.trykflade}
      >
        <View style={styles.maerke}>
          <Mono size={10.5} color={Colors.ink}>⤢ Forstør</Mono>
        </View>
      </Pressable>}
      <Modal visible={aaben} animationType="fade" onRequestClose={luk}>
        <View style={styles.lag}>
          <View testID="livsrejse-bjaelke" style={[styles.bjaelke, { paddingTop: insets.top }]}>
            <Kicker size={11} color={Colors.ink} style={styles.titel}>Livsrejse</Kicker>
            <Pressable accessibilityRole="button" accessibilityLabel="Luk kortet" onPress={luk} hitSlop={12} style={styles.luk}>
              <Mono size={22} color={Colors.ink}>✕</Mono>
            </Pressable>
          </View>
          <View testID="livsrejse-kortflade" style={[styles.kortflade, { paddingBottom: insets.bottom }]}>
            <GeoMap
              points={points}
              mode="explorer"
              tilpasMaxZoom={MINI_MAX_ZOOM}
              visTal={false}
              onPointPress={onPointPress}
            />
          </View>
        </View>
      </Modal>
    </View>
  );
}

const styles = StyleSheet.create({
  trykflade: { position: 'absolute', top: 0, right: 0, bottom: 0, left: 0, alignItems: 'flex-end', justifyContent: 'flex-start', padding: 8 },
  maerke: {
    backgroundColor: 'rgba(247,244,239,.92)',
    borderColor: 'rgba(34,31,26,.12)',
    borderWidth: StyleSheet.hairlineWidth,
    borderRadius: 7,
    paddingHorizontal: 8,
    paddingVertical: 4,
  },
  lag: { flex: 1, backgroundColor: Colors.surfaceGround },
  bjaelke: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingHorizontal: 16,
    backgroundColor: Colors.surfaceRaised,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: Colors.line,
  },
  titel: { paddingVertical: 14, letterSpacing: 11 * 0.14 },
  luk: { paddingVertical: 8, paddingLeft: 16 },
  kortflade: { flex: 1 },
});
