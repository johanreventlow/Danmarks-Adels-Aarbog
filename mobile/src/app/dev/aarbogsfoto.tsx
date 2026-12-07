import { useState } from 'react';
import { Image } from 'expo-image';
import { Redirect } from 'expo-router';
import { Platform, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import type { AarbogsfotoPlatform } from '@daa/feed';
import { AarbogsfotoBillede } from '@/components/AarbogsfotoBillede';
import { AARBOGSFOTO_AFPROEVET_SVG, INSTALLERET_SVG, aarbogsfotoUnderstoettet } from '@/components/aarbogsfotoVersion';
import { TopBar } from '@/components/TopBar';
import { Body, BtnLabel, Mono, Serif } from '@/components/Typography';
import { Border, Colors, Radius, Space } from '@/theme/tokens';

const billeder = [
  { navn: 'Gråskala', original: require('../../../assets/aarbogsfoto-proeve/graaskala.png'), facit: require('../../../assets/aarbogsfoto-proeve/graaskala-facit.png') },
  { navn: 'Maleri', original: require('../../../assets/aarbogsfoto-proeve/maleri.jpg'), facit: require('../../../assets/aarbogsfoto-proeve/maleri-facit.jpg') },
  { navn: 'Våben', original: require('../../../assets/aarbogsfoto-proeve/vaaben.jpg'), facit: require('../../../assets/aarbogsfoto-proeve/vaaben-facit.jpg') },
  { navn: 'Kobberstik', original: require('../../../assets/aarbogsfoto-proeve/kobberstik.jpg'), facit: require('../../../assets/aarbogsfoto-proeve/kobberstik-facit.jpg') },
];
const valg: { platform?: AarbogsfotoPlatform; etiket: string }[] = [
  { etiket: `Automatisk (${Platform.OS === 'ios' ? 'iPhone' : 'Android'})` },
  { platform: 'android', etiket: 'Android-tal (sRGB)' },
  { platform: 'ios', etiket: 'iPhone-tal (lineært lys)' },
];

export default function AarbogsfotoProeve() {
  const [platform, setPlatform] = useState<AarbogsfotoPlatform>();
  if (!__DEV__) return <Redirect href="/" />;

  return (
    <View style={styles.skaerm}>
      <TopBar title="Årbogsfoto-prøve" />
      <ScrollView contentContainerStyle={styles.indhold}>
        <Body>Skift mellem de to sæt tal, og se hvilket der får telefonens billeder til at ligne webudgaven mest.</Body>
        {!aarbogsfotoUnderstoettet() && (
          <View style={styles.advarsel}>
            <Body>
              {`react-native-svg ${INSTALLERET_SVG} er ikke afprøvet (tallene er afstemt til ${AARBOGSFOTO_AFPROEVET_SVG}), `
                + 'så feedet viser originalbillederne uden tone. Filtret vises kun her. Passer det med facit på både '
                + 'Android og iPhone, rettes versionen i aarbogsfotoVersion.ts.'}
            </Body>
          </View>
        )}
        <View accessibilityRole="radiogroup" style={styles.vaelger}>
          {valg.map(({ platform: vaerdi, etiket }) => {
            const valgt = platform === vaerdi;
            return (
              <Pressable key={etiket} accessibilityRole="radio" accessibilityState={{ checked: valgt }}
                onPress={() => setPlatform(vaerdi)} style={[styles.knap, valgt && styles.valgt]}>
                <BtnLabel color={valgt ? Colors.bordeaux : Colors.ink}>{etiket}</BtnLabel>
              </Pressable>
            );
          })}
        </View>

        {billeder.map(({ navn, original, facit }, i) => {
          const billede = [styles.billede, i === 0 && styles.graaskala];
          return (
            <View key={navn}>
              <Serif accessibilityRole="header">{navn}</Serif>
              <View style={styles.raekke}>
                <View style={styles.felt}>
                  <Image source={original} style={billede} contentFit="contain" />
                  <Mono size={10}>Original</Mono>
                </View>
                <View style={styles.felt}>
                  <AarbogsfotoBillede source={original} style={billede} platform={platform} afproevning />
                  <Mono size={10}>Telefonens filter</Mono>
                </View>
                <View style={styles.felt}>
                  <Image source={facit} style={billede} contentFit="contain" />
                  <Mono size={10}>Facit (web)</Mono>
                </View>
              </View>
            </View>
          );
        })}
      </ScrollView>
    </View>
  );
}

const styles = StyleSheet.create({
  skaerm: { flex: 1, backgroundColor: Colors.surfaceGround },
  indhold: { padding: Space[4], gap: Space[4] },
  vaelger: { flexDirection: 'row', flexWrap: 'wrap', gap: Space[2] },
  knap: {
    minHeight: 44, justifyContent: 'center', paddingHorizontal: Space[3],
    borderWidth: 1, borderColor: Border.light, borderRadius: Radius.card,
  },
  valgt: { backgroundColor: Colors.surfaceRaised, borderColor: Colors.bordeaux },
  advarsel: {
    padding: Space[3], borderWidth: 1, borderColor: Colors.bordeaux, borderRadius: Radius.card,
    backgroundColor: Colors.surfaceRaised,
  },
  raekke: { flexDirection: 'row', gap: Space[2] },
  felt: { flex: 1, gap: Space[1] },
  billede: { width: '100%', height: 128, backgroundColor: Colors.surfaceSunken },
  graaskala: { height: 36 },
});
