// #558: de fem sjældne oplysninger (dekoration, tilnavn, adling, klosterindgang, dødsårsag). Et kort vises KUN, når
// personen har typen (ingen tomme kort), og manglende typer tilføjes via ét samlet valg »+ Tilføj anden oplysning«.
// En orden kan forekomme flere gange (»Endnu en orden/dekoration«) — hver er sit eget fakta.
import { useState } from 'react';
import { kildefeltTekst } from '@daa/core';
import { Pressable, StyleSheet, TextInput, View } from 'react-native';
import type { FeltEvidens } from '../../data/redaktionRead';
import { EKSTRA_FELT_DEFS, FELT_FAKTATYPE, MANGE_FELT, TEKST_DATO_FELT } from '../../data/redaktionWrite';
import { Border, Colors, Radius } from '../../theme/tokens';
import { Body, BtnLabel, Mono } from '../Typography';
import { FaktaKort, type FaktaAction } from './FaktaKort';

export function EkstraOplysninger({ skjult, felter, onAction, onOpret }: {
  skjult: boolean; // læserne kan ikke se personen
  felter: Record<string, FeltEvidens[]>;
  onAction: (a: FaktaAction) => void;
  // dato er '' når feltet er tomt eller typen ikke har en dato.
  onOpret: (felt: string, vaerdi: string, dato: string, kilde: string) => void;
}) {
  const [valg, setValg] = useState(false);
  const [ny, setNy] = useState<string | null>(null);
  const [scratch, setScratch] = useState({ vaerdi: '', dato: '', kilde: '' });
  const label = (felt: string) => EKSTRA_FELT_DEFS.find(([f]) => f === felt)?.[1] ?? felt;
  const harFelt = (felt: string) => (felter[felt]?.length ?? 0) > 0;
  const kanTilfoejes = EKSTRA_FELT_DEFS.filter(([felt]) => !harFelt(felt) || MANGE_FELT.has(felt));

  function vaelg(felt: string) {
    setNy(felt);
    setValg(false);
    setScratch({ vaerdi: '', dato: '', kilde: '' });
  }
  function opret() {
    if (!ny || !scratch.vaerdi.trim()) return;
    onOpret(ny, scratch.vaerdi.trim(), TEKST_DATO_FELT.has(ny) ? scratch.dato.trim() : '', scratch.kilde.trim());
    setNy(null);
  }

  const laeserne = kildefeltTekst({ faktatype: ny ? FELT_FAKTATYPE[ny] ?? ny : '', kilde: 'ingen', skjult });
  return (
    <View style={{ marginTop: 6 }}>
      {EKSTRA_FELT_DEFS.flatMap(([felt, lbl]) =>
        (felter[felt] ?? []).map((fe) => (
          <FaktaKort skjult={skjult} key={fe.factId} felt={felt} label={lbl} evidens={fe} medDato={TEKST_DATO_FELT.has(felt)} onAction={onAction} />
        )))}
      {ny ? (
        <View style={styles.form}>
          <Mono size={9} color={Colors.inkMuted} style={{ marginBottom: 6 }}>{`NY ${label(ny).toUpperCase()}`}</Mono>
          <TextInput style={styles.field} value={scratch.vaerdi} placeholder="Værdi" placeholderTextColor={Colors.inkMuted}
            onChangeText={(v) => setScratch((s) => ({ ...s, vaerdi: v }))} autoFocus />
          {TEKST_DATO_FELT.has(ny) ? (
            <TextInput style={[styles.field, { marginTop: 6 }]} value={scratch.dato}
              placeholder="Dato, som kilden skriver den — valgfri" placeholderTextColor={Colors.inkMuted}
              onChangeText={(v) => setScratch((s) => ({ ...s, dato: v }))} />
          ) : null}
          <TextInput style={[styles.field, { marginTop: 6 }]} value={scratch.kilde}
            placeholder="Kilde (valgfri)" placeholderTextColor={Colors.inkMuted} accessibilityHint={laeserne}
            onChangeText={(v) => setScratch((s) => ({ ...s, kilde: v }))} />
          <Body size={12} color={Colors.inkMuted} style={{ marginTop: 4 }}>{laeserne}</Body>
          <View style={{ flexDirection: 'row', gap: 8, marginTop: 10 }}>
            <Pressable style={[styles.gemBtn, { flex: 1 }]} onPress={opret}><BtnLabel color="#fff">Registrér</BtnLabel></Pressable>
            <Pressable style={[styles.annullerBtn, { flex: 1 }]} onPress={() => setNy(null)}><BtnLabel color={Colors.ink}>Annullér</BtnLabel></Pressable>
          </View>
        </View>
      ) : null}
      {valg ? (
        <View style={styles.valg}>
          {kanTilfoejes.map(([felt, lbl]) => (
            <Pressable key={felt} style={styles.pille} onPress={() => vaelg(felt)}>
              <BtnLabel size={12} color={Colors.bordeaux}>{harFelt(felt) ? `Endnu en ${lbl.toLowerCase()}` : lbl}</BtnLabel>
            </Pressable>
          ))}
        </View>
      ) : (
        <Pressable onPress={() => setValg(true)} style={{ paddingVertical: 6 }}>
          <Mono size={9} color={Colors.bordeaux}>+ Tilføj anden oplysning</Mono>
        </Pressable>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  form: { backgroundColor: Colors.surfaceGround, borderWidth: 1, borderColor: Border.medium, borderRadius: Radius.card, padding: 12, marginBottom: 8 },
  field: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light, borderRadius: Radius.field, padding: 10, fontSize: 15, color: Colors.ink },
  gemBtn: { backgroundColor: Colors.success, borderRadius: Radius.field, padding: 12, alignItems: 'center' },
  annullerBtn: { backgroundColor: Colors.surfaceSunken, borderRadius: Radius.field, padding: 12, alignItems: 'center' },
  valg: { flexDirection: 'row', flexWrap: 'wrap', gap: 8, paddingVertical: 6 },
  pille: { borderWidth: 1, borderColor: Border.medium, borderRadius: Radius.field, paddingHorizontal: 10, paddingVertical: 6, backgroundColor: Colors.surfaceRaised },
});
