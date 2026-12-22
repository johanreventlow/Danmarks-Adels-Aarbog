// Indlæsnings-gate med spinner og banner, når appen viser eksempeldata, en lokal kopi efter fejl eller ufuldstændige data.
import { ActivityIndicator, Pressable, StyleSheet, View } from 'react-native';
import { formaterKopiDato } from '../lib/kopiDato';
import { useStore } from '../store/useStore';
import { Colors } from '../theme/tokens';
import { Kicker } from './Typography';
import { UfuldstaendigBesked } from './UfuldstaendigBesked';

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
        <View style={styles.center}>
          <ActivityIndicator color={Colors.bordeaux} />
          <Kicker style={{ marginTop: 12 }}>Henter slægtsdata…</Kicker>
        </View>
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
  banner: {
    backgroundColor: Colors.bordeauxTint,
    paddingVertical: 5,
    alignItems: 'center',
  },
});
