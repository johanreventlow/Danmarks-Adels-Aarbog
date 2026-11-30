// Person-vælger (M1) — bottom-sheet modal (README §5 modaler). Søgefelt + scroll-liste;
// vælg en person til slægtskabs-felt A eller B. Port af v2-markup (linje 618-639).
import { useEffect, useMemo, useState } from 'react';
import { FlatList, Modal, Pressable, StyleSheet, TextInput, View } from 'react-native';
import { compareDanish } from '@daa/core';
import { useStore } from '../store/useStore';
import { Border, Colors, Fonts, Radius } from '../theme/tokens';
import { TastaturRamme } from './TastaturRamme';
import { BtnLabel, Mono, Serif } from './Typography';

export function PersonPicker({
  visible,
  title,
  onClose,
  onPick,
  forslag,
}: {
  visible: boolean;
  title: string;
  onClose: () => void;
  onPick: (id: string) => void;
  // Genveje over søgningen, mens feltet er tomt (stamtræets »Start fra«). Med forslag åbner tastaturet ikke af sig selv,
  // ellers dækker det genvejene.
  // `gruppe`: forslag i træk med samme gruppe står som én blok med gruppens navn én gang og valgene side om side
  // (fx en linje: ▲ Stamfader · ▼ Yngste).
  forslag?: { id: string; etiket: string; undertekst?: string; gruppe?: string }[];
}) {
  const model = useStore((s) => s.model);
  const [query, setQuery] = useState('');

  // Nulstil søgetekst når sheet lukkes (også ved backdrop/Luk), så et stale filter ikke
  // overlever til næste åbning.
  useEffect(() => {
    if (!visible) setQuery('');
  }, [visible]);

  const results = useMemo(() => {
    const pool = model?.persons ?? [];
    const q = query.trim().toLowerCase();
    return pool
      .filter((p) => !q || p.name.toLowerCase().includes(q))
      .sort((a, b) => compareDanish(a.name, b.name));
  }, [model, query]);

  return (
    <Modal visible={visible} transparent animationType="slide" onRequestClose={onClose}>
      <TastaturRamme>
      <View style={styles.backdrop}>
        <Pressable style={{ flex: 1 }} onPress={onClose} />
        <View style={styles.sheet}>
          <View style={styles.header}>
            <Serif size={21}>{title}</Serif>
            <Pressable onPress={onClose} hitSlop={10}>
              <BtnLabel size={13} color={Colors.bordeaux}>Luk</BtnLabel>
            </Pressable>
          </View>
          <TextInput
            style={styles.input}
            placeholder="Søg navn…"
            placeholderTextColor={Colors.inkMuted}
            value={query}
            onChangeText={setQuery}
            autoCorrect={false}
            autoFocus={!forslag?.length}
          />
          <FlatList
            style={{ marginTop: 12 }}
            data={results}
            keyExtractor={(p) => p.id}
            keyboardShouldPersistTaps="handled"
            ListHeaderComponent={forslag?.length && !query.trim() ? (
              <View style={styles.forslag}>
                {grupperForslag(forslag).map((g, gi) => (
                  <View key={`${g.gruppe ?? ''}:${gi}`} style={g.gruppe ? styles.forslagGruppe : undefined}>
                    {g.gruppe ? <Mono size={9} color={Colors.goldInk} style={styles.forslagGruppeNavn}>{g.gruppe}</Mono> : null}
                    <View style={g.gruppe ? styles.forslagValg : undefined}>
                      {g.valg.map((f) => (
                        <Pressable key={`${f.etiket}:${f.id}`} style={g.gruppe ? styles.forslagKort : styles.forslagRaekke} onPress={() => onPick(f.id)} accessibilityRole="button">
                          <BtnLabel size={13} color={Colors.bordeaux}>{f.etiket}</BtnLabel>
                          {f.undertekst ? <Mono size={9.5} color={Colors.inkMuted} style={{ marginTop: 2 }} numberOfLines={2}>{f.undertekst}</Mono> : null}
                        </Pressable>
                      ))}
                    </View>
                  </View>
                ))}
              </View>
            ) : null}
            renderItem={({ item }) => (
              <Pressable
                style={styles.row}
                onPress={() => {
                  onPick(item.id);
                  setQuery('');
                }}>
                <View style={styles.avatar}>
                  <Serif size={15} color={Colors.bordeaux}>{item.name[0]?.toUpperCase() ?? '?'}</Serif>
                </View>
                <View style={{ flex: 1, minWidth: 0 }}>
                  <Serif size={17} style={{ lineHeight: 18 }}>{item.name}</Serif>
                  {item.years ? <Mono size={9.5} color={Colors.inkMuted} style={{ marginTop: 1 }}>{item.years}</Mono> : null}
                </View>
              </Pressable>
            )}
          />
        </View>
      </View>
      </TastaturRamme>
    </Modal>
  );
}

type Forslag = { id: string; etiket: string; undertekst?: string; gruppe?: string };
// Forslag i træk med samme gruppe samles; uden gruppe står hvert forslag for sig.
function grupperForslag(liste: Forslag[]): { gruppe?: string; valg: Forslag[] }[] {
  const ud: { gruppe?: string; valg: Forslag[] }[] = [];
  for (const f of liste) {
    const sidste = ud[ud.length - 1];
    if (f.gruppe && sidste?.gruppe === f.gruppe) sidste.valg.push(f);
    else ud.push({ gruppe: f.gruppe, valg: [f] });
  }
  return ud;
}

const styles = StyleSheet.create({
  backdrop: { flex: 1, backgroundColor: 'rgba(20,17,13,0.4)', justifyContent: 'flex-end' },
  sheet: {
    backgroundColor: Colors.surfaceGround,
    borderTopLeftRadius: Radius.sheet,
    borderTopRightRadius: Radius.sheet,
    maxHeight: '74%',
    paddingHorizontal: 18,
    paddingTop: 16,
    paddingBottom: 26,
  },
  forslag: { marginBottom: 10, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.faint, paddingBottom: 6 },
  forslagRaekke: { paddingVertical: 10 },
  forslagGruppe: { marginBottom: 10 },
  forslagGruppeNavn: { letterSpacing: 9 * 0.12, textTransform: 'uppercase', marginBottom: 5 },
  forslagValg: { flexDirection: 'row', flexWrap: 'wrap', gap: 8 },
  forslagKort: { flexGrow: 1, flexBasis: '45%', backgroundColor: Colors.surfaceRaised, borderWidth: StyleSheet.hairlineWidth, borderColor: Border.medium, borderRadius: 10, paddingHorizontal: 11, paddingVertical: 9 },
  header: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', marginBottom: 12 },
  input: {
    backgroundColor: Colors.surfaceRaised,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: Border.medium,
    borderRadius: Radius.field,
    paddingHorizontal: 15,
    paddingVertical: 12,
    fontFamily: Fonts.sans,
    fontSize: 15,
    color: Colors.ink,
  },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 12,
    paddingVertical: 10,
    paddingHorizontal: 4,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: Border.faint,
  },
  avatar: {
    width: 36, height: 36, borderRadius: Radius.round, backgroundColor: Colors.surfaceSunken,
    borderWidth: StyleSheet.hairlineWidth, borderColor: Border.faint, alignItems: 'center', justifyContent: 'center',
  },
});
