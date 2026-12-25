import { useState } from 'react';
import { Modal, Pressable, ScrollView, TextInput, View } from 'react-native';
import { godsFejlTekst } from '@daa/core';
import { Body, Mono, Serif } from '../Typography';
import { Colors } from '../../theme/tokens';
import { oversaetFejl } from '../../data/redaktionWrite';
import { TastaturRamme } from '../TastaturRamme';
import { SheetButtons } from './SheetButtons';
import { personEditorSheetStyles as editorStyles } from './personEditorSheetStyles';

export type HvervValg = { rolle: string; periode: string; naevntSom: boolean; sourceId: number; sideTrykt: string; citat: string };

// #552: et nyt hverv kræver rolle, kilde og bogens ordlyd. Arket skjuler sin Modal, mens onGem løber (skrivepreview er
// den eneste synlige), men bliver monteret, så felterne består, hvis intet blev gemt.
export function HvervSheet({ organisation, kilder, onGem, onClose }: {
  organisation: { id: string; navn: string };
  kilder: { id: string; titel: string; udgave: string }[];
  onGem: (v: HvervValg) => Promise<boolean>; // falsk eller fejl holder arket åbent
  onClose: () => void;
}) {
  const [rolle, setRolle] = useState('');
  const [periode, setPeriode] = useState('');
  const [naevntSom, setNaevntSom] = useState(false);
  const [kilde, setKilde] = useState<string | null>(null);
  const [side, setSide] = useState('');
  const [citat, setCitat] = useState('');
  const [gemmer, setGemmer] = useState(false);
  const [fejl, setFejl] = useState<string | null>(null);

  const udenAar = periode.trim() !== '' && !/\d{3,4}/.test(periode); // som databasens krav til et nyt embede
  const mangler = [rolle.trim() === '' && 'rolle', !kilde && 'kilde', citat.trim() === '' && 'bogens ordlyd'].filter(Boolean);
  const klar = mangler.length === 0 && !udenAar;

  async function gem() {
    if (!klar || !kilde) return;
    setGemmer(true);
    setFejl(null);
    try {
      await onGem({ rolle: rolle.trim(), periode: periode.trim(), naevntSom, sourceId: Number(kilde), sideTrykt: side.trim(), citat: citat.trim() });
    } catch (e) {
      setFejl(oversaetFejl(e instanceof Error ? e.message : String(e)));
    } finally {
      setGemmer(false);
    }
  }

  const felt = (navn: string, hint: string, vaerdi: string, saet: (t: string) => void, multiline = false) => (
    <TextInput style={[editorStyles.addInput, { marginTop: 8 }]} placeholder={hint} accessibilityLabel={`${navn} for hvervet`}
      placeholderTextColor={Colors.inkMuted} value={vaerdi} onChangeText={saet} multiline={multiline} />
  );

  return (
    <Modal visible={!gemmer} transparent animationType="slide" onRequestClose={onClose}>
      <TastaturRamme>
        <Pressable style={editorStyles.modalBackdrop} onPress={onClose} />
        <View style={[editorStyles.modalSheet, { maxHeight: '85%' }]}>
          <ScrollView testID="hverv-ark" keyboardShouldPersistTaps="handled">
            <Serif size={20} style={{ marginBottom: 10 }}>Tilføj hverv</Serif>
            <Body size={14}>{organisation.navn}</Body>
            {felt('Rolle', 'Rolle, fx amtmand', rolle, setRolle)}
            {felt('Periode', 'Periode, som bogen skriver den (valgfri)', periode, setPeriode)}
            {udenAar ? (
              <Mono size={9} color={Colors.danger} style={{ marginTop: 6 }} accessibilityRole="alert">{godsFejlTekst('EMBEDE_PERIODE: intet årstal')}</Mono>
            ) : null}
            <Pressable style={{ paddingVertical: 8 }} onPress={() => setNaevntSom((v) => !v)}
              accessibilityRole="checkbox" accessibilityState={{ checked: naevntSom }}>
              <Body size={13}>{naevntSom ? '☑' : '☐'} Nævnt som: bogen siger kun, at personen havde hvervet på det tidspunkt</Body>
            </Pressable>
            <Mono size={9} color={Colors.goldInk} style={{ marginTop: 8 }}>KILDE</Mono>
            <ScrollView style={{ maxHeight: 140 }} nestedScrollEnabled keyboardShouldPersistTaps="handled">
              {kilder.map((k) => {
                const valgt = kilde === k.id;
                const label = k.udgave || k.titel;
                return (
                  <Pressable key={k.id} style={{ paddingVertical: 5 }} onPress={() => setKilde(k.id)}
                    accessibilityRole="radio" accessibilityState={{ selected: valgt }}>
                    <Body size={13} color={valgt ? Colors.bordeaux : undefined}>{valgt ? `● ${label}` : label}</Body>
                  </Pressable>
                );
              })}
            </ScrollView>
            {!kilder.length ? <Body size={13} color={Colors.inkMuted}>Kilderne kunne ikke hentes. Prøv igen senere.</Body> : null}
            {felt('Bogens ordlyd', 'Bogens ordlyd', citat, setCitat, true)}
            {felt('Trykt side', 'Trykt side (valgfri)', side, setSide)}
            {mangler.length ? (
              <Mono size={9} color={Colors.inkMuted} style={{ marginTop: 8 }}>Mangler: {mangler.join(', ')}</Mono>
            ) : null}
            {fejl ? <Mono size={11} color={Colors.bordeaux} style={{ marginTop: 8 }} accessibilityRole="alert">{fejl}</Mono> : null}
            <SheetButtons gemDisabled={!klar} onClose={onClose} onGem={() => { void gem(); }} />
          </ScrollView>
        </View>
      </TastaturRamme>
    </Modal>
  );
}
