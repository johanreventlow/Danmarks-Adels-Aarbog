import { useRouter } from 'expo-router';
import { Pressable, ScrollView, StyleSheet, View } from 'react-native';
import Svg, { Circle, Path } from 'react-native-svg';
import { Colors, DitTraeSize, Fonts, NavigationSize, Space, Type } from '@/theme/tokens';
import { MigValg } from './MigValg';
import { useAabnSlaegtArk } from './SlaegtArk';
import { Body, BtnLabel, Serif } from './Typography';

export function DitStamtraeStart() {
  const aabnArk = useAabnSlaegtArk();
  const router = useRouter();
  return (
    <ScrollView contentContainerStyle={styles.indhold}>
      <View style={styles.intro}>
        <Svg width={DitTraeSize.diagramWidth} height={DitTraeSize.diagramHeight} viewBox="0 0 96 80" accessible={false}>
          <Circle cx={48} cy={66} r={9} stroke={Colors.gold} fill="none" strokeWidth={DitTraeSize.streg} />
          <Circle cx={24} cy={16} r={9} stroke={Colors.gold} fill="none" strokeWidth={DitTraeSize.streg} />
          <Circle cx={72} cy={16} r={9} stroke={Colors.gold} fill="none" strokeWidth={DitTraeSize.streg} />
          <Path d="M48 57V40M24 25v7a8 8 0 0 0 8 8h32a8 8 0 0 0 8-8v-7" stroke={Colors.gold} fill="none" strokeWidth={DitTraeSize.streg} />
        </Svg>
        <Serif accessibilityRole="header" size={Type.displayLg.fontSize} style={styles.titel}>Hvem er du i Aarbogen?</Serif>
        <Body size={Type.body.fontSize} style={styles.centreret}>
          Dit stamtræ starter i dig. Står du ikke selv i bogen, så vælg din nærmeste forfar, der gør: fx din farfar eller oldemor.
        </Body>
      </View>
      <View style={styles.valg}>
        <MigValg medSoegefelt />
        <Body size={Type.bodySm.fontSize} color={Colors.inkMuted} style={styles.centreret}>
          Levende personer vises kun med samtykke. Du kan altid ændre valget under Min side.
        </Body>
        <Pressable onPress={() => router.push('/slaegtskab')} accessibilityRole="button" style={styles.springOver}>
          <BtnLabel color={Colors.bordeaux} style={styles.centreret}>Er vi i familie? Sammenlign to personer ›</BtnLabel>
        </Pressable>
        <Pressable onPress={aabnArk} accessibilityRole="button" style={styles.springOver}>
          <BtnLabel color={Colors.bordeaux} style={styles.centreret}>Spring over – udforsk en slægts stamtræ ›</BtnLabel>
        </Pressable>
      </View>
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  indhold: { paddingTop: DitTraeSize.introTop, paddingBottom: Space[5], gap: Space[5] },
  intro: { alignItems: 'center', paddingHorizontal: DitTraeSize.introInset, gap: Space[2] },
  titel: {
    marginTop: Space[2], textAlign: 'center', fontFamily: Fonts.serif, lineHeight: Type.displayLg.lineHeight,
  },
  centreret: { textAlign: 'center' },
  valg: { marginHorizontal: DitTraeSize.valgInset, gap: Space[3] },
  springOver: {
    marginTop: Space[3], paddingTop: Space[3], minHeight: NavigationSize.pressTarget,
    justifyContent: 'center', alignItems: 'center', borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: Colors.line,
  },
});
