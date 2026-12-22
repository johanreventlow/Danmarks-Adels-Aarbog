// Indlæsnings-gate med spinner og banner, når appen viser eksempeldata, en lokal kopi efter fejl eller ufuldstændige data.
import { useEffect, useState } from 'react';
import { AccessibilityInfo, ActivityIndicator, Platform, Pressable, StyleSheet, View } from 'react-native';
import { formaterKopiDato } from '../lib/kopiDato';
import { useStore } from '../store/useStore';
import { Colors } from '../theme/tokens';
import { Body, BtnLabel, Kicker } from './Typography';
import { UfuldstaendigBesked } from './UfuldstaendigBesked';

// #820, R38-14: svarer nettet ikke, stod der »Henter slægtsdata…« for evigt.
const LANGSOMT_MS = 10_000;
const LANGSOMT = 'Det tager længere end normalt.';

function Henter() {
  const [forsoeg, setForsoeg] = useState(0);
  const [langsomt, setLangsomt] = useState(false);
  useEffect(() => {
    const t = setTimeout(() => {
      setLangsomt(true);
      if (Platform.OS === 'ios') AccessibilityInfo.announceForAccessibilityWithOptions(LANGSOMT, { queue: true });
    }, LANGSOMT_MS);
    return () => clearTimeout(t);
  }, [forsoeg]);
  const proevIgen = () => {
    setLangsomt(false);
    setForsoeg((n) => n + 1);
    // load() deler ellers den hentning, der hænger; kun 'idle' åbner for en ny.
    useStore.setState({ status: 'idle' });
    void useStore.getState().load();
  };
  return (
    <View style={styles.center}>
      <ActivityIndicator color={Colors.bordeaux} />
      <Kicker style={{ marginTop: 12 }}>Henter slægtsdata…</Kicker>
      {langsomt ? (
        <>
          <Body accessibilityLiveRegion="polite" size={13} style={{ marginTop: 12 }}>{LANGSOMT}</Body>
          <Pressable accessibilityRole="button" onPress={proevIgen} style={styles.proevIgen}>
            <BtnLabel color={Colors.bordeaux}>Prøv igen</BtnLabel>
          </Pressable>
        </>
      ) : null}
    </View>
  );
}

export function LoadGate({ children, header }: { children: React.ReactNode; header?: React.ReactNode }) {
  const status = useStore((s) => s.status);
  const source = useStore((s) => s.source);
  const error = useStore((s) => s.error);
  const load = useStore((s) => s.load);
  const friskFejl = useStore((s) => s.friskFejl);
  const kopiSkrevet = useStore((s) => s.kopiSkrevet);
  const genhentFrisk = useStore((s) => s.genhentFrisk);
  const kopiDato = formaterKopiDato(kopiSkrevet);

  return (
    <>
      {header}
      {status === 'loading' || status === 'idle' ? (
        <Henter />
      ) : (
        <View style={{ flex: 1 }}>
          {source === 'seed' ? (
            <View style={styles.banner}>
              <Kicker color={Colors.bordeaux} size={9}>
                Offline-visning · begrænset seed-data
              </Kicker>
              {/* Fejlteksten vises, fordi et Release-build ingen konsol har: uden den er næste fejl blind. */}
              {error ? (
                <Kicker color={Colors.bordeaux} size={8} style={{ marginTop: 2, textTransform: 'none' }} numberOfLines={2}>
                  {error}
                </Kicker>
              ) : null}
              <Pressable onPress={() => { void load(); }} accessibilityRole="button" hitSlop={8} style={{ marginTop: 4 }}>
                <Kicker color={Colors.bordeaux} size={9} style={{ textDecorationLine: 'underline' }}>Prøv igen</Kicker>
              </Pressable>
            </View>
          ) : source === 'cache' && friskFejl ? (
            <View style={styles.banner}>
              <Kicker color={Colors.bordeaux} size={9} style={{ textTransform: 'none' }}>
                {kopiDato ? `Viser data fra ${kopiDato}` : 'Viser gemte data'} · kunne ikke hente nyt
              </Kicker>
              <Pressable onPress={() => { void genhentFrisk(); }} accessibilityRole="button" hitSlop={8} style={{ marginTop: 4 }}>
                <Kicker color={Colors.bordeaux} size={9} style={{ textDecorationLine: 'underline' }}>Prøv igen</Kicker>
              </Pressable>
            </View>
          ) : null}
          <UfuldstaendigBesked />
          {children}
        </View>
      )}
    </>
  );
}

const styles = StyleSheet.create({
  center: { flex: 1, alignItems: 'center', justifyContent: 'center', backgroundColor: Colors.surfaceGround },
  proevIgen: { minHeight: 44, minWidth: 44, justifyContent: 'center', alignItems: 'center', paddingHorizontal: 16 },
  banner: {
    backgroundColor: Colors.bordeauxTint,
    paddingVertical: 5,
    alignItems: 'center',
  },
});
