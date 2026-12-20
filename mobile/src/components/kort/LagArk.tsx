import { KORT_LAG, type KortLag } from '@daa/core';
import { seglSvg } from '@daa/map-style/tegn';
import { Modal, Pressable, ScrollView, StyleSheet, Switch, View } from 'react-native';
import { SvgXml } from 'react-native-svg';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { Border, Colors, NavigationSize, Radius, Space } from '../../theme/tokens';
import { Body, BtnLabel, Serif } from '../Typography';
import { KORT_FORKLARING_SKYGGE } from '../geoMapHtml';

// Som webbens LagVaelger.
export const LAG_NAVN: Record<KortLag, string> = {
  foedsel: 'Fødsel', vielse: 'Vielse', doed: 'Død', begravelse: 'Begravelse', gods: 'Godser',
};
const SEGL_PX = 28;

type Props = {
  synlig: boolean;
  valgte: KortLag[];
  lagtal: Record<KortLag, number>;
  onValgte(lag: KortLag[]): void;
  onLuk(): void;
};

export function LagArk({ synlig, valgte, lagtal, onValgte, onLuk }: Props) {
  const { bottom } = useSafeAreaInsets();
  const skift = (lag: KortLag) => onValgte(KORT_LAG.filter((l) => (l === lag ? !valgte.includes(l) : valgte.includes(l))));
  return (
    <Modal visible={synlig} transparent animationType="slide" onRequestClose={onLuk}>
      <View accessibilityViewIsModal style={styles.baggrund}>
        <Pressable accessibilityRole="button" accessibilityLabel="Luk lagvælger" style={styles.skrim} onPress={onLuk} />
        <View style={[styles.ark, { paddingBottom: Math.max(bottom, Space[4]) }]}>
          <View style={styles.haandtag} />
          <View style={styles.hoved}>
            <Serif accessibilityRole="header">Lag</Serif>
            <Pressable accessibilityRole="button" accessibilityLabel="Luk" onPress={onLuk} style={styles.luk}>
              <BtnLabel color={Colors.bordeaux}>Luk</BtnLabel>
            </Pressable>
          </View>
          <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={styles.liste}>
            {KORT_LAG.map((lag) => {
              const til = valgte.includes(lag);
              return (
                <View key={lag} style={styles.raekke}>
                  <SvgXml xml={seglSvg(lag, 'fuld')} width={SEGL_PX} height={SEGL_PX} />
                  <Serif size={NavigationSize.cardTitle} style={styles.navn}>{LAG_NAVN[lag]}</Serif>
                  <Body color={Colors.inkMuted}>{String(lagtal[lag])}</Body>
                  <Switch accessibilityLabel={LAG_NAVN[lag]} value={til} onValueChange={() => skift(lag)}
                    trackColor={{ true: Colors.bordeaux }} />
                </View>
              );
            })}
            <View style={styles.forklaring}>
              <SvgXml xml={seglSvg('foedsel', 'hul')} width={SEGL_PX} height={SEGL_PX} />
              <Body size={13} color={Colors.inkMuted}>{KORT_FORKLARING_SKYGGE}</Body>
            </View>
          </ScrollView>
        </View>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  baggrund: { flex: 1, backgroundColor: Colors.scrim, justifyContent: 'flex-end' },
  skrim: { flex: 1 },
  ark: {
    backgroundColor: Colors.surfaceGround,
    borderTopLeftRadius: Radius.sheet,
    borderTopRightRadius: Radius.sheet,
    maxHeight: NavigationSize.sheetMaxHeight,
    paddingHorizontal: Space[4],
    paddingTop: Space[3],
  },
  haandtag: {
    width: NavigationSize.sheetHandleWidth,
    height: Space[1],
    borderRadius: Radius.round,
    backgroundColor: Colors.lineStrong,
    alignSelf: 'center',
  },
  hoved: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', marginTop: Space[1] },
  luk: {
    minHeight: NavigationSize.pressTarget,
    minWidth: NavigationSize.pressTarget,
    alignItems: 'center',
    justifyContent: 'center',
  },
  liste: { gap: Space[2], paddingTop: Space[3] },
  raekke: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: Space[3],
    minHeight: NavigationSize.pressTarget,
    padding: Space[2],
    borderWidth: StyleSheet.hairlineWidth,
    borderRadius: Radius.card,
    backgroundColor: Colors.surfaceRaised,
    borderColor: Border.light,
  },
  navn: { flex: 1 },
  forklaring: { flexDirection: 'row', alignItems: 'center', gap: Space[3], paddingTop: Space[2] },
});
