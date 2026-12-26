import { useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, Switch, TextInput, View } from 'react-native';
import { useRouter } from 'expo-router';
import { ESTATE_SLAGS } from '@daa/core';
import { SkrivePreviewSheet } from './SkrivePreviewSheet';
import { pickerSheetStyles } from './pickerSheetStyles';
import { genindlaesRedaktion } from '../../store/genindlaesRedaktion';
import { Border, Colors, Radius } from '../../theme/tokens';
import { Body, BtnLabel, Mono, Serif } from '../Typography';
import type { Change } from '../../data/redaktionWrite';

type EntType = 'person' | 'estate' | 'kilde' | 'organisation';
const TYPER: { key: EntType; label: string }[] = [
  { key: 'person', label: 'Person' }, { key: 'estate', label: 'Gods' },
  { key: 'kilde', label: 'Kilde' }, { key: 'organisation', label: 'Organisation' },
];
const KOEN = ['mand', 'kvinde', 'ukendt'];
const KILDE_SLAGS = ['kirkebog', 'DAA-udgave', 'bog', 'artikel', 'diplomsamling'];
const ORG_SLAGS = ['amt', 'regiment', 'hof', 'institution', 'ridderorden'];
// Eksplicit map (ikke ternary-fallthrough): en type uden slags-entry får tom liste, ikke ORG_SLAGS.
const SLAGS_BY_TYPE: Partial<Record<EntType, string[]>> = {
  // ikke_gods er en markering af en eksisterende række (arket i #471), ikke noget, man opretter et nyt gods som.
  estate: ESTATE_SLAGS.filter((s) => s !== 'ikke_gods'), kilde: KILDE_SLAGS, organisation: ORG_SLAGS,
};

function Pille({ valgt, label, onPress }: { valgt: boolean; label: string; onPress: () => void }) {
  return (
    <Pressable onPress={onPress}
      style={[styles.pille, valgt && styles.pilleAktiv]}>
      <Mono size={11} color={valgt ? Colors.inkOnInverse : Colors.inkSecondary}>{label}</Mono>
    </Pressable>
  );
}

export function OpretSheet({ visible, onClose }: { visible: boolean; onClose: () => void }) {
  const router = useRouter();
  const [type, setType] = useState<EntType | null>(null);
  // person
  const [navn, setNavn] = useState('');
  const [koen, setKoen] = useState<string | null>(null);
  const [levende, setLevende] = useState(false);
  const [foedt, setFoedt] = useState('');
  const [doed, setDoed] = useState('');
  const [titel, setTitel] = useState('');
  // fælles tekst
  const [slags, setSlags] = useState<string | null>(null);
  const [udgave, setUdgave] = useState('');
  const [ekstern, setEkstern] = useState(false);
  const [pending, setPending] = useState<Change | null>(null);
  const [uafklaret, setUafklaret] = useState(false);

  function nulstil() {
    setType(null); setNavn(''); setKoen(null); setLevende(false); setFoedt('');
    setDoed(''); setTitel(''); setSlags(null); setUdgave(''); setEkstern(false); setPending(null); setUafklaret(false);
  }
  // Fik oprettelsen intet svar, bliver formularen stående, så redaktøren kan se efter på listen og komme tilbage.
  function luk() { if (!uafklaret) nulstil(); onClose(); }

  function byg(): Change | null {
    if (type === 'person') {
      if (!navn.trim()) return null;
      return { art: 'opretPerson', subjektType: 'person', subjektId: '',
        payload: { navn: navn.trim(), koen: koen ?? undefined, levende,
          foedtRaw: foedt.trim(), doedRaw: doed.trim(), titelRaw: titel.trim() } };
    }
    if (type === 'estate') {
      if (!navn.trim()) return null;
      return { art: 'opretEstate', subjektType: 'estate', subjektId: '',
        payload: { navn: navn.trim(), slags: slags ?? undefined } };
    }
    if (type === 'kilde') {
      if (!navn.trim()) return null;
      return { art: 'opretKilde', subjektType: 'source', subjektId: '',
        payload: { titel: navn.trim(), slags: slags ?? undefined, udgave: udgave.trim(), ekstern } };
    }
    if (type === 'organisation') {
      if (!navn.trim()) return null;
      return { art: 'opretOrganisation', subjektType: 'organisation', subjektId: '',
        payload: { navn: navn.trim(), slags: slags ?? undefined } };
    }
    return null;
  }

  async function efterOpret(result?: unknown) {
    const t = type; // bevares før nulstil
    await genindlaesRedaktion(() => {
      if (t === 'person' && result != null) router.push(`/redaktion/person/${result}` as never);
    });
    nulstil();
    onClose();
  }

  const navnLabel = type === 'kilde' ? 'Titel' : 'Navn';
  const slagsListe = type ? SLAGS_BY_TYPE[type] ?? [] : [];
  const kanGemme = navn.trim().length > 0;

  // KUN én native Modal synlig ad gangen (Codex: nested native Modal upålidelig på iOS).
  // Opret-Modal skjules mens preview er åben; SkrivePreviewSheet rendres som SØSKENDE, ikke inde i.
  return (
    <>
    <Modal visible={visible && !pending} transparent animationType="slide" onRequestClose={luk}>
      <Pressable style={pickerSheetStyles.backdrop} onPress={luk} />
      <View style={styles.sheet}>
        {!type ? (
          <>
            <Serif size={20} style={{ marginBottom: 14 }}>Opret ny post</Serif>
            <View style={styles.grid}>
              {TYPER.map((t) => (
                <Pressable key={t.key} style={styles.cell} onPress={() => setType(t.key)}>
                  <Serif size={17} color={Colors.bordeaux}>{t.label}</Serif>
                </Pressable>
              ))}
            </View>
          </>
        ) : (
          <ScrollView style={{ maxHeight: 460 }}>
            <Serif size={20} style={{ marginBottom: 12 }}>Ny {TYPER.find((t) => t.key === type)!.label.toLowerCase()}</Serif>
            <Mono size={9} color={Colors.goldInk}>{navnLabel.toUpperCase()} *</Mono>
            <TextInput style={pickerSheetStyles.input} value={navn} onChangeText={setNavn}
              placeholder={navnLabel} placeholderTextColor={Colors.inkMuted} autoFocus />

            {type === 'person' ? (
              <>
                <Mono size={9} color={Colors.goldInk} style={{ marginTop: 10 }}>KØN</Mono>
                <View style={styles.pilleRad}>
                  {KOEN.map((k) => <Pille key={k} label={k} valgt={koen === k} onPress={() => setKoen(koen === k ? null : k)} />)}
                </View>
                <View style={styles.switchRad}>
                  <Body size={13}>Nulevende</Body>
                  <Switch value={levende} onValueChange={setLevende} />
                </View>
                <Mono size={9} color={Colors.goldInk} style={{ marginTop: 6 }}>FØDT</Mono>
                <TextInput style={pickerSheetStyles.input} value={foedt} onChangeText={setFoedt}
                  placeholder="fx 1700" placeholderTextColor={Colors.inkMuted} />
                <Mono size={9} color={Colors.goldInk} style={{ marginTop: 6 }}>DØD</Mono>
                <TextInput style={pickerSheetStyles.input} value={doed} onChangeText={setDoed}
                  placeholder="fx 1755" placeholderTextColor={Colors.inkMuted} />
                <Mono size={9} color={Colors.goldInk} style={{ marginTop: 6 }}>TITEL</Mono>
                <TextInput style={pickerSheetStyles.input} value={titel} onChangeText={setTitel}
                  placeholder="fx greve" placeholderTextColor={Colors.inkMuted} />
              </>
            ) : (
              <>
                <Mono size={9} color={Colors.goldInk} style={{ marginTop: 10 }}>SLAGS</Mono>
                <View style={styles.pilleRad}>
                  {slagsListe.map((s) => <Pille key={s} label={s} valgt={slags === s} onPress={() => setSlags(slags === s ? null : s)} />)}
                </View>
                {type === 'kilde' ? (
                  <>
                    <Mono size={9} color={Colors.goldInk} style={{ marginTop: 6 }}>UDGAVE</Mono>
                    <TextInput style={pickerSheetStyles.input} value={udgave} onChangeText={setUdgave}
                      placeholder="fx DAA 2018-20" placeholderTextColor={Colors.inkMuted} />
                    <View style={styles.switchRad}>
                      <Body size={13}>Eksternt værk</Body>
                      <Switch value={ekstern} onValueChange={setEkstern} />
                    </View>
                  </>
                ) : null}
              </>
            )}

            {uafklaret ? (
              <Body size={12} color={Colors.danger} style={{ marginTop: 10 }}>
                Vi fik intet svar. Se efter på listen, før du opretter igen.
              </Body>
            ) : null}
            <Pressable style={[styles.btn, !kanGemme && styles.btnDisabled]} disabled={!kanGemme}
              onPress={() => { const c = byg(); if (c) setPending(c); }}>
              <BtnLabel color="#fff">Gennemse & opret</BtnLabel>
            </Pressable>
            <Pressable style={styles.cancel} onPress={nulstil}>
              <BtnLabel color={Colors.inkSecondary}>Tilbage</BtnLabel>
            </Pressable>
          </ScrollView>
        )}
      </View>
    </Modal>
    <SkrivePreviewSheet change={pending} onClose={() => setPending(null)} onApplied={efterOpret}
      onUafklaret={(gemt) => { if (gemt) { nulstil(); onClose(); } else setUafklaret(true); void genindlaesRedaktion(undefined, { uafklaret: true }); }} />
    </>
  );
}

const styles = StyleSheet.create({
  sheet: { backgroundColor: Colors.surfaceGround, borderTopLeftRadius: Radius.sheet, borderTopRightRadius: Radius.sheet,
    padding: 20, paddingBottom: 36, borderTopWidth: 1, borderColor: Border.light },
  grid: { flexDirection: 'row', flexWrap: 'wrap', gap: 9 },
  cell: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light, borderRadius: 13,
    padding: 18, minWidth: '47%', alignItems: 'center' },
  pilleRad: { flexDirection: 'row', flexWrap: 'wrap', gap: 6, marginTop: 4 },
  pille: { borderWidth: 1, borderColor: Border.medium, borderRadius: 14, paddingVertical: 5, paddingHorizontal: 11 },
  pilleAktiv: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  switchRad: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', marginTop: 10 },
  btn: { backgroundColor: Colors.bordeaux, borderRadius: Radius.field, padding: 14, alignItems: 'center', marginTop: 16 },
  btnDisabled: { opacity: 0.5 },
  cancel: { padding: 12, alignItems: 'center', marginTop: 4 },
});
