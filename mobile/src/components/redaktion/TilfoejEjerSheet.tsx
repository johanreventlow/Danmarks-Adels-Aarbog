import { useState } from 'react';
import { Modal, Pressable, ScrollView, TextInput, View } from 'react-native';
import { EJERFORHOLD_ROLLER, ejerforholdKanGemmes } from '@daa/core';
import { Body, Mono, Serif } from '../Typography';
import { Colors } from '../../theme/tokens';
import { useStore } from '../../store/useStore';
import { PersonPicker } from './PersonPicker';
import { TastaturRamme } from '../TastaturRamme';
import { SheetButtons } from './SheetButtons';
import { personEditorSheetStyles as editorStyles } from './personEditorSheetStyles';

export type EjerPayload = {
  personId: string; rolle: string; periodeRaw: string | null; sourceId: string; sideTrykt: string | null; citat: string;
};

// #749: et ejerforhold kræver person, rolle, kilde og bogens ordlyd. PersonPicker er en Modal og renderes som
// søskende til arket (ikke indlejret). Kun én native Modal må være synlig ad gangen (jf. OpretSheet), så arkets
// Modal skjules, mens vælgeren er åben; komponenten forbliver monteret, så tilstanden består.
export function TilfoejEjerSheet({ forvalgtPerson, skjult, onClose, onGem }: {
  forvalgtPerson?: { personId: string; navn: string } | null;
  skjult?: boolean; // true mens skrivepreview er åben: Modal skjules, men felterne består
  onClose: () => void;
  onGem: (p: EjerPayload) => void;
}) {
  const kilder = useStore((s) => s.redaktionAux?.kildeListe) ?? [];
  const [person, setPerson] = useState<{ personId: string; navn: string } | null>(forvalgtPerson ?? null);
  const [visPicker, setVisPicker] = useState(false);
  const [rolle, setRolle] = useState(EJERFORHOLD_ROLLER[0]?.kode ?? '');
  const [kilde, setKilde] = useState<string | null>(null);
  const [periode, setPeriode] = useState('');
  const [side, setSide] = useState('');
  const [citat, setCitat] = useState('');
  const kanGemme = ejerforholdKanGemmes({ personId: person?.personId ?? null, rolle, sourceId: kilde, citat });

  return (
    <>
      <Modal visible={!visPicker && !skjult}transparent animationType="slide" onRequestClose={onClose}>
        <TastaturRamme>
          <Pressable style={editorStyles.modalBackdrop} onPress={onClose} />
          <View style={[editorStyles.modalSheet, { maxHeight: '85%' }]}>
            <ScrollView keyboardShouldPersistTaps="handled">
              <Serif size={20} style={{ marginBottom: 10 }}>Tilføj ejer</Serif>
              <Pressable onPress={() => setVisPicker(true)} style={{ paddingVertical: 6 }}>
                {person
                  ? <Body size={14}>{person.navn}</Body>
                  : <Mono size={9} color={Colors.bordeaux}>Vælg person</Mono>}
              </Pressable>
              <Mono size={9} color={Colors.goldInk} style={{ marginTop: 8 }}>ROLLE</Mono>
              <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: 10, marginVertical: 6 }}>
                {EJERFORHOLD_ROLLER.map((r) => (
                  <Pressable key={r.kode} onPress={() => setRolle(r.kode)}
                    accessibilityRole="radio" accessibilityState={{ selected: rolle === r.kode }}>
                    <Mono size={10} color={rolle === r.kode ? Colors.bordeaux : Colors.inkMuted}>
                      {(rolle === r.kode ? '● ' : '○ ') + r.label}
                    </Mono>
                  </Pressable>
                ))}
              </View>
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
              <TextInput style={[editorStyles.addInput, { marginTop: 8 }]} placeholder="Bogens ordlyd"
                accessibilityLabel="Bogens ordlyd for ejerforholdet"
                placeholderTextColor={Colors.inkMuted} value={citat} onChangeText={setCitat} multiline />
              <TextInput style={[editorStyles.addInput, { marginTop: 8 }]} placeholder="Trykt side (valgfri)"
                accessibilityLabel="Trykt side for ejerforholdet"
                placeholderTextColor={Colors.inkMuted} value={side} onChangeText={setSide} />
              <TextInput style={[editorStyles.addInput, { marginTop: 8 }]} placeholder="Periode (valgfri)"
                accessibilityLabel="Periode for ejerforholdet"
                placeholderTextColor={Colors.inkMuted} value={periode} onChangeText={setPeriode} />
              {!kanGemme ? (
                <Mono size={9} color={Colors.inkMuted} style={{ marginTop: 8 }}>
                  Mangler: {[!person && 'person', !kilde && 'kilde', citat.trim() === '' && 'bogens ordlyd']
                    .filter(Boolean).join(', ')}
                </Mono>
              ) : null}
              <SheetButtons
                gemDisabled={!kanGemme}
                onClose={onClose}
                onGem={() => {
                  if (!kanGemme || !person || !kilde) return;
                  onGem({
                    personId: person.personId, rolle, periodeRaw: periode.trim() || null,
                    sourceId: kilde, sideTrykt: side.trim() || null, citat: citat.trim(),
                  });
                }} />
            </ScrollView>
          </View>
        </TastaturRamme>
      </Modal>
      {visPicker ? (
        <PersonPicker onClose={() => setVisPicker(false)} onValg={(v) => setPerson(v)} />
      ) : null}
    </>
  );
}
