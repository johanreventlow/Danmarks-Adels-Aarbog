import { useRouter } from 'expo-router';
import type { Ref } from 'react';
import { Pressable, StyleSheet, View, type ViewInstance } from 'react-native';
import Svg, { Line } from 'react-native-svg';
import type { SammenlignTrin } from '@/data/ditStamtrae';
import { Colors, DitTraeSize, NavigationSize, Radius, Space, Type } from '@/theme/tokens';
import { Body, Kicker, Mono, Serif } from './Typography';

export function DitSlaegtsSvar({ svar, trin, uenighed, visLed = true, liveRegion = true }: {
  svar: string;
  uenighed?: string;
  trin: readonly SammenlignTrin[];
  visLed?: boolean;
  liveRegion?: boolean;
}) {
  const usikre = trin.filter((t) => t.usikkertLed);
  const tvivl = usikre[0]?.usikkertLed;
  const tvivlslinje = usikre.length === 1
    ? `Ét led er ${tvivl === 'sandsynlig' ? 'sandsynligt' : tvivl} i Aarbogen.`
    : usikre.length > 1 ? `${usikre.length} led er usikre i Aarbogen.` : null;
  return (
    <View accessibilityLiveRegion={liveRegion ? 'polite' : undefined} style={styles.svar}>
      {visLed && trin.length > 1 && <Kicker color={Colors.bordeaux}>JA · {trin.length - 1} LED</Kicker>}
      <Serif size={Type.title.fontSize}>{svar}</Serif>
      {tvivlslinje && <Body size={Type.bodySm.fontSize}>{tvivlslinje}</Body>}
      {uenighed && <Body size={Type.bodySm.fontSize}>{uenighed}</Body>}
    </View>
  );
}

export function DitSlaegtsvej({ svar, trin, startEtiket, onTrin, fokusTrinId, fokusTrinRef, liveRegion = true }: {
  svar?: string;
  trin: readonly SammenlignTrin[];
  startEtiket: string;
  onTrin?: (id: string) => void;
  fokusTrinId?: string | null;
  fokusTrinRef?: Ref<ViewInstance>;
  liveRegion?: boolean;
}) {
  const router = useRouter();
  return (
    <View style={styles.indhold}>
      {svar !== undefined && <DitSlaegtsSvar svar={svar} trin={trin} liveRegion={liveRegion} />}
      {trin.map((t, i) => {
        const etiket = [
          t.foerste ? startEtiket : null,
          t.faellesAne ? 'Fælles ane' : t.led,
          t.usikkertLed,
        ].filter(Boolean).join(' · ').toLocaleUpperCase('da-DK');
        const prik = t.faellesAne ? Colors.gold : Colors.bordeaux;
        const hul = t.aegteskab || (t.usikkertLed && !t.faellesAne);
        const naeste = trin[i + 1];
        const stiplet = naeste?.usikkertLed && !naeste.aegteskab;
        return (
          <Pressable
            key={t.id}
            ref={t.id === fokusTrinId ? fokusTrinRef : undefined}
            accessibilityRole="link"
            accessibilityLabel={[etiket, t.name, t.years].filter(Boolean).join(', ')}
            style={styles.trin}
            onPress={() => {
              if (onTrin) onTrin(t.id);
              else router.push(`/person/${t.id}`);
            }}>
            <View style={styles.spor} accessible={false}>
              <View
                testID={t.aegteskab ? 'aegteskab-led' : undefined}
                style={[styles.prik, { borderColor: prik, backgroundColor: hul ? Colors.surfaceRaised : prik },
                  t.aegteskab && styles.rude]}
              />
              {naeste && (
                <View style={styles.streg}>
                  <Svg width={DitTraeSize.streg} height="100%">
                    <Line
                      testID={stiplet ? 'usikkert-led' : undefined}
                      x1={DitTraeSize.streg / 2} x2={DitTraeSize.streg / 2} y1={0} y2="100%"
                      stroke={Colors.bordeaux} strokeWidth={DitTraeSize.streg}
                      strokeDasharray={stiplet ? [Space[1], Space[1]] : undefined}
                    />
                  </Svg>
                </View>
              )}
            </View>
            <View style={styles.trinTekst}>
              <Kicker color={t.usikkertLed ? Colors.danger : t.foerste ? Colors.bordeaux : Colors.goldInk}>{etiket}</Kicker>
              <Serif size={Type.name.fontSize}>{t.name}</Serif>
              {t.years ? <Mono size={Type.data.fontSize}>{t.years}</Mono> : null}
            </View>
          </Pressable>
        );
      })}
    </View>
  );
}

const styles = StyleSheet.create({
  indhold: { marginTop: Space[3] + Space[2] },
  svar: {
    paddingVertical: DitTraeSize.feltInset, paddingHorizontal: Space[4], gap: Space[1],
    backgroundColor: Colors.surfaceSunken, borderWidth: DitTraeSize.kant, borderColor: Colors.bordeaux,
    borderRadius: Radius.card, marginBottom: Space[3],
  },
  trin: { flexDirection: 'row', minHeight: NavigationSize.pressTarget, gap: Space[3] },
  spor: { width: DitTraeSize.kolonne, alignItems: 'center' },
  prik: {
    marginTop: DitTraeSize.feltInset, width: DitTraeSize.prik, height: DitTraeSize.prik,
    borderWidth: DitTraeSize.streg, borderRadius: Radius.round,
  },
  rude: { borderRadius: 0, borderColor: Colors.bordeaux, transform: [{ rotate: '45deg' }] },
  streg: { flex: 1, width: DitTraeSize.streg, marginBottom: -DitTraeSize.feltInset },
  trinTekst: { flex: 1, paddingVertical: Space[2] },
});
