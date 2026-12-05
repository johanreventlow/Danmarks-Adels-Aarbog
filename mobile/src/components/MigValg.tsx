import { Ionicons } from '@expo/vector-icons';
import { useState } from 'react';
import { Pressable, StyleSheet, View } from 'react-native';
import { usePersonValgNavn } from '@/data/personValg';
import { useStore, type MeRolle } from '@/store/useStore';
import { Colors, DitTraeSize, Radius, Space, Type } from '@/theme/tokens';
import { PersonPicker } from './PersonPicker';
import { Body, BtnLabel } from './Typography';

const tekster = {
  mig: 'Det er mig',
  forfar: 'Det er min forfar',
} as const;
const soeg = 'Søg efter dig selv eller en forfar';

export function MigValg({ medSoegefelt = false }: { medSoegefelt?: boolean }) {
  const [picker, setPicker] = useState<MeRolle | 'soeg' | null>(null);
  const [valgtId, setValgtId] = useState<string | null>(null);
  const valgtNavn = usePersonValgNavn(valgtId);
  const setMe = useStore((s) => s.setMe);

  function vaelgRolle(rolle: MeRolle) {
    if (valgtId && valgtNavn) {
      void setMe(valgtId, rolle);
      setValgtId(null);
    } else {
      setPicker(rolle);
    }
  }

  return (
    <View style={styles.valg}>
      {medSoegefelt && (
        <Pressable accessibilityRole="button" onPress={() => setPicker('soeg')} style={styles.soeg}>
          <Ionicons name="search-outline" size={Type.name.fontSize} color={Colors.inkMuted} />
          <Body style={styles.soegTekst} color={valgtNavn ? Colors.ink : Colors.inkMuted}>
            {valgtNavn ?? soeg}
          </Body>
        </Pressable>
      )}
      <View style={styles.knapper}>
        <Pressable accessibilityRole="button" onPress={() => vaelgRolle('mig')} style={[styles.knap, styles.primær]}>
          <BtnLabel color={Colors.onBordeaux} style={styles.knaptekst}>{tekster.mig}</BtnLabel>
        </Pressable>
        <Pressable accessibilityRole="button" onPress={() => vaelgRolle('forfar')} style={styles.knap}>
          <BtnLabel style={styles.knaptekst}>{tekster.forfar}</BtnLabel>
        </Pressable>
      </View>
      <PersonPicker
        visible={picker !== null}
        title={picker && picker !== 'soeg' ? tekster[picker] : soeg}
        onClose={() => setPicker(null)}
        onPick={(id) => {
          if (picker === 'soeg') setValgtId(id);
          else if (picker) void setMe(id, picker);
          setPicker(null);
        }}
      />
    </View>
  );
}

const felt = {
  minHeight: DitTraeSize.felt,
  backgroundColor: Colors.surfaceRaised,
  borderColor: Colors.lineStrong,
  borderWidth: DitTraeSize.kant,
  borderRadius: Radius.field,
};

const styles = StyleSheet.create({
  valg: { gap: Space[2] },
  soeg: {
    ...felt, flexDirection: 'row', alignItems: 'center', gap: Space[2],
    paddingHorizontal: DitTraeSize.feltInset, paddingVertical: Space[1],
  },
  soegTekst: { flex: 1 },
  knapper: { flexDirection: 'row', gap: Space[2] },
  knap: { ...felt, flex: 1, alignItems: 'center', justifyContent: 'center', padding: Space[2] },
  primær: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  knaptekst: { textAlign: 'center' },
});
