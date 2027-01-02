import { MAKS_KORTSLAEGTER, MAKS_SLAEGTSVALG, slaegtsvalg } from '@daa/core';
import { useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, TextInput, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import type { Slaegt } from '../../data/slaegter';
import { Colors, Fonts, NavigationSize, Space } from '../../theme/tokens';
import { Body, BtnLabel, Serif } from '../Typography';
import { arkStyles as styles, ValgRaekke } from './LinjeArk';

/** Kortets valg af slægter: ingen valgte er alle slægter. Et tryk slår slægten til eller fra, og arket bliver stående. */
export function KortSlaegtArk({ slaegter, valgte, aner, onValgte, onLuk }: {
  slaegter: readonly Slaegt[];
  valgte: readonly string[];
  aner?: { navn: string; valgt: boolean; onVaelg(): void }; // genvej til læserens aner; udeladt uden et udgangspunkt
  onValgte(slugs: string[]): void;
  onLuk(): void;
}) {
  const { bottom } = useSafeAreaInsets();
  const [tekst, saetTekst] = useState('');
  const { vist, flere } = slaegtsvalg(slaegter, valgte, tekst);
  const fuldt = valgte.length >= MAKS_KORTSLAEGTER;
  return (
    <Modal visible transparent animationType="slide" onRequestClose={onLuk}>
      <View accessibilityViewIsModal style={styles.baggrund}>
        <Pressable accessibilityRole="button" accessibilityLabel="Luk slægtsvælger" style={styles.skrim} onPress={onLuk} />
        <View style={[styles.ark, { paddingBottom: Math.max(bottom, Space[4]) }]}>
          <View style={styles.haandtag} />
          <View style={styles.hoved}>
            <Serif accessibilityRole="header">Vælg slægter</Serif>
            <Pressable accessibilityRole="button" accessibilityLabel="Luk" onPress={onLuk} style={styles.luk}>
              <BtnLabel color={Colors.bordeaux}>Luk</BtnLabel>
            </Pressable>
          </View>
          {slaegter.length > MAKS_SLAEGTSVALG && (
            <TextInput accessibilityLabel="Find slægt" placeholder="Find slægt" placeholderTextColor={Colors.inkMuted}
              value={tekst} onChangeText={saetTekst} autoCorrect={false} style={[styles.raekke, egne.felt]} />
          )}
          <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={styles.liste}>
            <ValgRaekke navn="Alle slægter" valgt={valgte.length === 0 && !aner?.valgt} onTryk={() => onValgte([])} />
            {aner && <ValgRaekke navn={aner.navn} valgt={aner.valgt} onTryk={() => { aner.onVaelg(); onLuk(); }} />}
            {vist.map(({ slug, navn, ikkeUdgivet }) => {
              const valgt = valgte.includes(slug);
              return (
                <ValgRaekke key={slug} navn={ikkeUdgivet ? `${navn} (ikke udgivet)` : navn} valgt={valgt} deaktiveret={fuldt && !valgt}
                  onTryk={() => onValgte(valgt ? valgte.filter((s) => s !== slug) : [...valgte, slug])} />
              );
            })}
            {flere > 0 && <Body color={Colors.inkMuted}>{flere} flere. Skriv for at finde dem.</Body>}
            {fuldt && <Body color={Colors.inkMuted}>Højst fire slægter ad gangen.</Body>}
          </ScrollView>
        </View>
      </View>
    </Modal>
  );
}

const egne = StyleSheet.create({
  felt: { marginTop: Space[3], fontFamily: Fonts.serif, fontSize: NavigationSize.cardTitle, color: Colors.ink },
});
