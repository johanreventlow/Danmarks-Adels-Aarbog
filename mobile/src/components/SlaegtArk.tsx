import { useRouter } from 'expo-router';
import { createContext, useContext, useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, TextInput, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { slaegtsmodel, STANDARD_SLAEGT } from '../data/slaegter';
import { IkkeUdgivet } from './IkkeUdgivet';
import { useStore } from '../store/useStore';
import { Border, Colors, Fonts, NavigationSize, Radius, Space, Type, monoSpacing } from '../theme/tokens';
import { CrestRing } from './CrestRing';
import { slaegtEtiket, SlaegtsNavn } from './SlaegtsNavn';
import { TastaturRamme } from './TastaturRamme';
import { Body, BtnLabel, Mono, Serif } from './Typography';

export const AabnSlaegtArk = createContext<() => void>(() => {});

export function useAabnSlaegtArk() {
  return useContext(AabnSlaegtArk);
}

export function SlaegtArk({ visible, onClose }: { visible: boolean; onClose: () => void }) {
  const { bottom } = useSafeAreaInsets();

  return (
    <Modal visible={visible} transparent animationType="slide" onRequestClose={onClose}>
      <TastaturRamme>
        <View accessibilityViewIsModal style={styles.backdrop}>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Luk slægtsvælger"
            style={styles.skrim}
            onPress={onClose}
          />
          <View style={[styles.sheet, { paddingBottom: Math.max(bottom, Space[4]) }]}>
            <View style={styles.handle} />
            <View style={styles.header}>
              <Serif accessibilityRole="header" size={24}>Vælg slægt</Serif>
              <Pressable accessibilityRole="button" onPress={onClose} style={styles.close}>
                <BtnLabel color={Colors.bordeaux}>Luk</BtnLabel>
              </Pressable>
            </View>
            <SlaegtListe onVaelg={onClose} />
          </View>
        </View>
      </TastaturRamme>
    </Modal>
  );
}

export function SlaegtListe({ onVaelg }: { onVaelg?: () => void }) {
  const router = useRouter();
  const model = useStore((s) => s.model);
  const slaegter = useStore((s) => s.slaegter);
  const slaegterFejl = useStore((s) => s.slaegterFejl);
  const antal = (slug: string) => {
    const n = model ? slaegtsmodel(model, slaegter, slug).persons.length : null;
    return n === null ? null : `${n} ${n === 1 ? 'person' : 'personer'}`;
  };
  const [query, setQuery] = useState('');
  const q = query.trim().toLocaleLowerCase('da-DK');
  const matches = slaegter.filter((slaegt) => slaegt.navn.toLocaleLowerCase('da-DK').includes(q));

  return (
    <>
      <TextInput
        accessibilityLabel="Find en slægt"
        placeholder="Find en slægt"
        placeholderTextColor={Colors.inkMuted}
        value={query}
        onChangeText={setQuery}
        autoCorrect={false}
        style={styles.input}
      />
      <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={styles.list}>
        <Mono accessibilityRole="header" color={Colors.goldInk} style={styles.listLabel}>ALLE SLÆGTER · A–Å</Mono>
        {matches.map(({ slug, navn, ikkeUdgivet }) => (
          <Pressable
            key={slug}
            accessibilityRole="button"
            accessibilityLabel={`${slaegtEtiket({ slug, navn })}${ikkeUdgivet ? ', ikke udgivet' : ''}`}
            onPress={() => {
              onVaelg?.();
              router.navigate({ pathname: '/slaegt/[slug]', params: { slug } });
            }}
            style={styles.row}>
            <CrestRing letter={navn[0]} size={NavigationSize.listCrest} />
            <View style={styles.rowText}>
              <SlaegtsNavn slaegt={{ slug, navn }} size={NavigationSize.cardTitle} />
              <Mono numberOfLines={1}>{[antal(slug), slug === STANDARD_SLAEGT && 'DAA 2018-20'].filter(Boolean).join(' · ')}</Mono>
              {ikkeUdgivet && <IkkeUdgivet />}
            </View>
          </Pressable>
        ))}
        {slaegterFejl && model && <Body color={Colors.inkMuted}>De øvrige slægter kunne ikke hentes.</Body>}
        {matches.length === 0 && <Body color={Colors.inkMuted}>Ingen slægter fundet.</Body>}
      </ScrollView>
    </>
  );
}

const styles = StyleSheet.create({
  backdrop: { flex: 1, backgroundColor: Colors.scrim, justifyContent: 'flex-end' },
  skrim: { flex: 1 },
  sheet: {
    backgroundColor: Colors.surfaceGround,
    borderTopLeftRadius: Radius.sheet,
    borderTopRightRadius: Radius.sheet,
    maxHeight: NavigationSize.sheetMaxHeight,
    paddingHorizontal: Space[4],
    paddingTop: Space[3],
  },
  handle: {
    width: NavigationSize.sheetHandleWidth,
    height: Space[1],
    borderRadius: Radius.round,
    backgroundColor: Colors.lineStrong,
    alignSelf: 'center',
  },
  header: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', marginTop: Space[1] },
  close: { minHeight: NavigationSize.pressTarget, minWidth: NavigationSize.pressTarget, alignItems: 'center', justifyContent: 'center' },
  input: {
    minHeight: NavigationSize.pressTarget,
    borderRadius: Radius.field,
    borderWidth: 1,
    borderColor: Border.light,
    backgroundColor: Colors.surfaceRaised,
    paddingHorizontal: Space[3],
    color: Colors.ink,
    fontFamily: Fonts.sans,
    fontSize: Type.body.fontSize,
  },
  list: { gap: Space[2], paddingTop: Space[3] },
  listLabel: { letterSpacing: monoSpacing(12) },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: Space[3],
    borderWidth: 1,
    borderRadius: Radius.card,
    backgroundColor: Colors.surfaceRaised,
    borderColor: Border.light,
    minHeight: NavigationSize.pressTarget,
    padding: Space[2],
  },
  rowText: { flex: 1, minWidth: 0 },
  coming: { opacity: 0.7 },
});
