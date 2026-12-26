// Person-vælger (M1) — bottom-sheet modal (README §5 modaler). Søgefelt + scroll-liste;
// vælg en person til slægtskabs-felt A eller B. Port af v2-markup (linje 618-639).
import { ingenTitel, LEVENDE_SKJULT_TEKST, STANDARD_FILTRE } from '@daa/core';
import { useEffect, useState } from 'react';
import { FlatList, Modal, Pressable, StyleSheet, TextInput, View } from 'react-native';
import type { GaaTilForslag } from '../data/gaaTilForslag';
import { usePersonValg } from '../data/personValg';
import { aarOgSlaegt } from '../data/slaegter';
import { useStore } from '../store/useStore';
import { Border, Colors, Fonts, NavigationSize, Radius, Space, Type } from '../theme/tokens';
import { TastaturRamme } from './TastaturRamme';
import { Body, BtnLabel, Mono, Serif } from './Typography';

export function PersonPicker({
  visible,
  title,
  onClose,
  onPick,
  forslag,
  raadVedIngen,
  inline = false,
}: {
  visible: boolean;
  title: string;
  onClose: () => void;
  onPick: (id: string) => void;
  inline?: boolean;
  raadVedIngen?: string; // lægges til teksten, når ingen passer (kun »Er vi i familie?«)
  // Genveje over søgningen, mens feltet er tomt (stamtræets »Start fra«). Med forslag åbner tastaturet ikke af sig selv,
  // ellers dækker det genvejene.
  // `gruppe`: forslag i træk med samme gruppe står som én blok med gruppens navn én gang og valgene side om side
  // (fx en linje: ▲ Stamfader · ▼ Yngste).
  forslag?: readonly GaaTilForslag[];
}) {
  const [query, setQuery] = useState('');
  const results = usePersonValg(query, visible);
  const model = useStore((s) => s.model);
  const slaegter = useStore((s) => s.slaegter);

  // Nulstil søgetekst når sheet lukkes (også ved backdrop/Luk), så et stale filter ikke
  // overlever til næste åbning.
  useEffect(() => {
    if (!visible) setQuery('');
  }, [visible]);

  const indhold = (
    <View style={inline ? styles.inline : styles.sheet}>
      <View style={styles.header}>
        <Serif size={21} style={styles.title}>{title}</Serif>
        <Pressable onPress={onClose} accessibilityRole="button" style={styles.close}>
          <BtnLabel size={13} color={Colors.bordeaux}>{inline ? 'Annullér' : 'Luk'}</BtnLabel>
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
        style={styles.resultater}
        data={results}
        keyExtractor={(p) => p.id}
        keyboardShouldPersistTaps="handled"
        ListHeaderComponent={forslag?.length && !query.trim() ? (
          <View style={styles.forslag}>
            {grupperForslag(forslag).map((g, gi) => (
              <View key={`${g.gruppe ?? ''}:${gi}`} style={g.gruppe ? styles.forslagGruppe : undefined}>
                {g.gruppe ? <Mono size={Type.label.fontSize} color={Colors.goldInk} style={styles.forslagGruppeNavn}>{g.gruppe}</Mono> : null}
                <View style={g.gruppe ? styles.forslagValg : undefined}>
                  {g.valg.map((f) => (
                    <Pressable
                      key={`${f.etiket}:${f.id}`}
                      style={[g.gruppe ? styles.forslagKort : styles.forslagRaekke, f.deaktiveret && styles.forslagDeaktiveret]}
                      disabled={f.deaktiveret}
                      onPress={f.deaktiveret ? undefined : () => onPick(f.id)}
                      accessibilityRole="button"
                      accessibilityState={{ disabled: f.deaktiveret === true }}
                      accessibilityLabel={[g.gruppe, f.etiket, f.undertekst].filter(Boolean).join(', ')}>
                      <BtnLabel size={13} color={f.deaktiveret ? Colors.inkMuted : Colors.bordeaux}>{f.etiket}</BtnLabel>
                      {f.undertekst ? <Mono size={Type.label.fontSize} color={Colors.inkMuted} style={{ marginTop: 2 }} numberOfLines={2}>{f.undertekst}</Mono> : null}
                    </Pressable>
                  ))}
                </View>
              </View>
            ))}
          </View>
        ) : undefined}
        ListEmptyComponent={query.trim() ? (
          <View style={styles.tom} accessibilityLiveRegion="polite">
            <Serif size={18}>{ingenTitel({ ...STANDARD_FILTRE, q: query })}</Serif>
            <Body size={13.5} color={Colors.inkSecondary} style={{ marginTop: 6 }}>Prøv en anden stavemåde, eller skriv kun fornavnet.</Body>
            <Body size={13.5} color={Colors.inkSecondary} style={{ marginTop: 6 }}>{[LEVENDE_SKJULT_TEKST, raadVedIngen].filter(Boolean).join(' ')}</Body>
          </View>
        ) : undefined}
        renderItem={({ item }) => { const under = aarOgSlaegt(item, model, slaegter); return (
          <Pressable
            style={styles.row}
            accessibilityRole="button"
            accessibilityLabel={under ? `${item.name}, ${under}` : item.name}
            onPress={() => {
              onPick(item.id);
              setQuery('');
            }}>
            <View style={styles.avatar}>
              <Serif size={15} color={Colors.bordeaux}>{item.name[0]?.toUpperCase() ?? '?'}</Serif>
            </View>
            <View style={{ flex: 1, minWidth: 0 }}>
              <Serif size={17} style={{ lineHeight: 18 }}>{item.name}</Serif>
              {under ? <Mono size={Type.label.fontSize} color={Colors.inkMuted} style={{ marginTop: 1 }}>{under}</Mono> : null}
            </View>
          </Pressable>
        ); }}
      />
    </View>
  );
  if (inline) return visible ? indhold : null;
  return (
    <Modal visible={visible} transparent animationType="slide" onRequestClose={onClose}>
      <TastaturRamme>
        <View style={styles.backdrop}>
          <Pressable accessibilityRole="button" accessibilityLabel="Luk personvælgeren" style={{ flex: 1 }} onPress={onClose} />
          {indhold}
        </View>
      </TastaturRamme>
    </Modal>
  );
}

// Forslag i træk med samme gruppe samles; uden gruppe står hvert forslag for sig.
function grupperForslag(liste: readonly GaaTilForslag[]): { gruppe?: string; valg: GaaTilForslag[] }[] {
  const ud: { gruppe?: string; valg: GaaTilForslag[] }[] = [];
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
  inline: { flex: 1, paddingHorizontal: Space[4], paddingTop: Space[4] },
  resultater: { marginTop: 12 },
  tom: { paddingVertical: 14, paddingHorizontal: 4 },
  forslag: { marginBottom: 10, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.faint, paddingBottom: 6 },
  forslagDeaktiveret: { opacity: 0.8 },
  forslagRaekke: { minHeight: NavigationSize.pressTarget, paddingVertical: 10 },
  forslagGruppe: { marginBottom: 10 },
  forslagGruppeNavn: { letterSpacing: 9 * 0.12, textTransform: 'uppercase', marginBottom: 5 },
  forslagValg: { flexDirection: 'row', flexWrap: 'wrap', gap: 8 },
  forslagKort: { minHeight: NavigationSize.pressTarget, flexGrow: 1, flexBasis: '45%', backgroundColor: Colors.surfaceRaised, borderWidth: StyleSheet.hairlineWidth, borderColor: Border.medium, borderRadius: 10, paddingHorizontal: 11, paddingVertical: 9 },
  header: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', marginBottom: 12 },
  title: { flexShrink: 1 },
  close: { minWidth: NavigationSize.pressTarget, minHeight: NavigationSize.pressTarget, alignItems: 'center', justifyContent: 'center' },
  input: {
    minHeight: NavigationSize.pressTarget,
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
    minHeight: NavigationSize.pressTarget,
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
