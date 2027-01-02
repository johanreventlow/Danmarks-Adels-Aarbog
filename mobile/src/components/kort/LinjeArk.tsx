import type { LinjeEntry } from '@daa/core';
import { Modal, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { Border, Colors, NavigationSize, Radius, Space } from '../../theme/tokens';
import { BtnLabel, Serif } from '../Typography';

type Props = {
  synlig: boolean;
  linjer: LinjeEntry[];
  valgt: string | null;
  onVaelg(linje: string | null): void;
  onLuk(): void;
};

export function linjeNavn(linje: LinjeEntry) {
  return linje.navn || 'Linje uden navn';
}

export function LinjeArk({ synlig, linjer, valgt, onVaelg, onLuk }: Props) {
  const { bottom } = useSafeAreaInsets();
  return (
    <Modal visible={synlig} transparent animationType="slide" onRequestClose={onLuk}>
      <View accessibilityViewIsModal style={arkStyles.baggrund}>
        <Pressable accessibilityRole="button" accessibilityLabel="Luk linjevælger" style={arkStyles.skrim} onPress={onLuk} />
        <View style={[arkStyles.ark, { paddingBottom: Math.max(bottom, Space[4]) }]}>
          <View style={arkStyles.haandtag} />
          <View style={arkStyles.hoved}>
            <Serif accessibilityRole="header">Vælg linje</Serif>
            <Pressable accessibilityRole="button" accessibilityLabel="Luk" onPress={onLuk} style={arkStyles.luk}>
              <BtnLabel color={Colors.bordeaux}>Luk</BtnLabel>
            </Pressable>
          </View>
          <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={arkStyles.liste}>
            <ValgRaekke navn="Alle linjer" valgt={valgt === null} onTryk={() => onVaelg(null)} />
            {linjer.map((linje) => (
              <ValgRaekke key={linje.linje} navn={linjeNavn(linje)} valgt={valgt === linje.linje}
                onTryk={() => onVaelg(linje.linje)} />
            ))}
          </ScrollView>
        </View>
      </View>
    </Modal>
  );
}

export function ValgRaekke({ navn, valgt, deaktiveret = false, onTryk }: { navn: string; valgt: boolean; deaktiveret?: boolean; onTryk(): void }) {
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={navn} accessibilityState={{ selected: valgt, disabled: deaktiveret }}
      disabled={deaktiveret} style={[arkStyles.raekke, valgt && arkStyles.valgt]} onPress={onTryk}>
      <Serif size={NavigationSize.cardTitle} color={valgt ? Colors.bordeaux : deaktiveret ? Colors.inkMuted : Colors.ink}>{navn}</Serif>
    </Pressable>
  );
}

// Deles med KortSlaegtArk, ligesom ValgRaekke.
export const arkStyles = StyleSheet.create({
  baggrund: { flex: 1, backgroundColor: Colors.scrim, justifyContent: 'flex-end' },
  skrim: { flex: 1 },
  ark: {
    backgroundColor: Colors.surfaceGround,
    borderTopLeftRadius: Radius.sheet,
    borderTopRightRadius: Radius.sheet,
    maxHeight: NavigationSize.sheetMaxHeight,
    paddingHorizontal: Space[4],
    paddingTop: Space[3],
  },
  haandtag: {
    width: NavigationSize.sheetHandleWidth,
    height: Space[1],
    borderRadius: Radius.round,
    backgroundColor: Colors.lineStrong,
    alignSelf: 'center',
  },
  hoved: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', marginTop: Space[1] },
  luk: {
    minHeight: NavigationSize.pressTarget,
    minWidth: NavigationSize.pressTarget,
    alignItems: 'center',
    justifyContent: 'center',
  },
  liste: { gap: Space[2], paddingTop: Space[3] },
  raekke: {
    justifyContent: 'center',
    minHeight: NavigationSize.pressTarget,
    padding: Space[2],
    borderWidth: StyleSheet.hairlineWidth,
    borderRadius: Radius.card,
    backgroundColor: Colors.surfaceRaised,
    borderColor: Border.light,
  },
  valgt: { backgroundColor: Colors.bordeauxTint, borderColor: Colors.bordeaux },
});
