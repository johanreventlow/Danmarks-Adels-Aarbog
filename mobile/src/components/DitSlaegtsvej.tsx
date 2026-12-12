import { useRouter } from 'expo-router';
import { useState, type Ref } from 'react';
import { Pressable, StyleSheet, View } from 'react-native';
import Svg, { Line } from 'react-native-svg';
import type { VejTrin } from '@daa/core';
import { Colors, DitTraeSize, NavigationSize, Radius, Space, Type } from '@/theme/tokens';
import { PersonPicker } from './PersonPicker';
import { Body, Kicker, Mono, Serif } from './Typography';

const spoergsmaal = 'Er vi i familie med …?';

export function DitSlaegtsfelt({ navn, onPick, fraNavn, onVaelgFra }: {
  navn?: string;
  fraNavn: string | null;
  onVaelgFra: () => void;
  onPick: (id: string | null) => void;
}) {
  const [aaben, setAaben] = useState(false);
  return (
    <View>
      <Pressable accessibilityRole="button" accessibilityLabel={fraNavn ? `Fra: ${fraNavn}. Skift` : 'Fra: vælg person'}
        style={styles.fra} onPress={onVaelgFra}>
        <Mono color={Colors.bordeaux}>fra {fraNavn ?? 'vælg person'} ▾</Mono>
      </Pressable>
      <View style={styles.felt}>
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={navn ? `Er vi i familie med ${navn}?` : spoergsmaal}
          onPress={() => setAaben(true)}
          style={styles.feltValg}>
          <Body size={Type.bodySm.fontSize} color={Colors.inkMuted}>{navn ? 'Er vi i familie med' : spoergsmaal}</Body>
          {navn && <Serif size={Type.body.fontSize} style={styles.feltNavn} numberOfLines={1}>{navn}</Serif>}
        </Pressable>
        {navn && (
          <Pressable accessibilityRole="button" accessibilityLabel="Ryd valget" style={styles.ryd} onPress={() => onPick(null)}>
            <Body size={Type.lead.fontSize} color={Colors.inkMuted}>×</Body>
          </Pressable>
        )}
      </View>
      <PersonPicker visible={aaben} title={spoergsmaal} onClose={() => setAaben(false)}
        onPick={(id) => { onPick(id); setAaben(false); }} />
    </View>
  );
}

export function DitSlaegtsSvar({ svar, trin, liveRegion = true }: {
  svar: string;
  trin: readonly VejTrin[];
  liveRegion?: boolean;
}) {
  const usikre = trin.filter((t) => t.usikkertLed);
  const tvivl = usikre[0]?.usikkertLed;
  const tvivlslinje = usikre.length === 1
    ? `Ét led er ${tvivl === 'sandsynlig' ? 'sandsynligt' : tvivl} i Aarbogen.`
    : usikre.length > 1 ? `${usikre.length} led er usikre i Aarbogen.` : null;
  return (
    <View accessibilityLiveRegion={liveRegion ? 'polite' : undefined} style={styles.svar}>
      {trin.length > 1 && <Kicker color={Colors.bordeaux}>JA · {trin.length - 1} LED</Kicker>}
      <Serif size={Type.title.fontSize}>{svar}</Serif>
      {tvivlslinje && <Body size={Type.bodySm.fontSize}>{tvivlslinje}</Body>}
    </View>
  );
}

export function DitSlaegtsvej({ svar, trin, startEtiket, onTrin, fokusTrinId, fokusTrinRef, liveRegion = true }: {
  svar?: string;
  trin: readonly VejTrin[];
  startEtiket: string;
  onTrin?: (id: string) => void;
  fokusTrinId?: string | null;
  fokusTrinRef?: Ref<View>;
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
        const naeste = trin[i + 1];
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
              <View style={[styles.prik, { borderColor: prik, backgroundColor: t.usikkertLed && !t.faellesAne ? Colors.surfaceRaised : prik }]} />
              {naeste && (
                <View style={styles.streg}>
                  <Svg width={DitTraeSize.streg} height="100%">
                    <Line
                      testID={naeste.usikkertLed ? 'usikkert-led' : undefined}
                      x1={DitTraeSize.streg / 2} x2={DitTraeSize.streg / 2} y1={0} y2="100%"
                      stroke={Colors.bordeaux} strokeWidth={DitTraeSize.streg}
                      strokeDasharray={naeste.usikkertLed ? [Space[1], Space[1]] : undefined}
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
  felt: {
    flexDirection: 'row', alignItems: 'center', minHeight: DitTraeSize.felt,
    marginHorizontal: Space[4], borderWidth: DitTraeSize.kant,
    borderColor: Colors.lineStrong, borderRadius: Radius.field, backgroundColor: Colors.surfaceRaised,
  },
  feltValg: {
    flex: 1, minHeight: NavigationSize.pressTarget, flexDirection: 'row', alignItems: 'center',
    flexWrap: 'wrap', columnGap: Space[2], paddingLeft: DitTraeSize.feltInset, paddingVertical: Space[1],
  },
  feltNavn: { flexShrink: 1 },
  ryd: {
    minWidth: NavigationSize.pressTarget, minHeight: NavigationSize.pressTarget, justifyContent: 'center', alignItems: 'center',
  },
  fra: { minHeight: NavigationSize.pressTarget, justifyContent: 'center', alignItems: 'center', paddingHorizontal: Space[4] },
  indhold: { paddingHorizontal: Space[4], marginTop: Space[3] },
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
  streg: { flex: 1, width: DitTraeSize.streg, marginBottom: -DitTraeSize.feltInset },
  trinTekst: { flex: 1, paddingVertical: Space[2] },
});
