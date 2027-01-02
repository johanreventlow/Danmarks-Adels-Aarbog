import { aartierFordeling, type AarSpaend, type Periode } from '@daa/core';
import { useMemo, useRef, useState } from 'react';
import { StyleSheet, View, type GestureResponderEvent } from 'react-native';
import { Colors, NavigationSize, Radius } from '../../theme/tokens';

const SOEJLER = 48;
const GREB = 20;

/**
 * Tidslinjen: en søjle pr. årti efter, hvor meget der er, og to håndtag. Fingeren tager det nærmeste håndtag. Årsknapperne og
 * århundrederne under den gør det samme, så skærmlæseren springer tegningen over.
 */
export function Tidslinje({ spaend, periode, onVaelg }: { spaend: AarSpaend[]; periode: Periode; onVaelg(periode: Periode): void }) {
  const fordeling = useMemo(() => aartierFordeling(spaend), [spaend]);
  const [bredde, saetBredde] = useState(0);
  const traek = useRef<{ ende: 'fra' | 'til'; x: number; pageX: number } | null>(null);
  if (fordeling.length < 2) return null;
  const foerst = fordeling[0][0];
  const slut = foerst + fordeling.length * 10;
  const hoejest = Math.max(...fordeling.map(([, antal]) => antal));
  const px = (aar: number) => Math.min(1, Math.max(0, (aar - foerst) / (slut - foerst))) * bredde;
  const grebFra = px(periode.fra), grebTil = px(periode.til + 1);

  const flyt = (x: number) => {
    const ende = traek.current?.ende;
    if (!ende || !bredde) return;
    const aarti = foerst + Math.round((Math.min(1, Math.max(0, x / bredde)) * (slut - foerst)) / 10) * 10;
    const ny = ende === 'fra' ? { fra: Math.min(aarti, Math.floor(periode.til / 10) * 10), til: periode.til }
      : { fra: periode.fra, til: Math.max(aarti - 1, Math.floor(periode.fra / 10) * 10 + 9) };
    if (ny.fra !== periode.fra || ny.til !== periode.til) onVaelg(ny);
  };
  const start = ({ nativeEvent: { locationX: x, pageX } }: GestureResponderEvent) => {
    const tilFra = Math.abs(x - grebFra), tilTil = Math.abs(x - grebTil);
    traek.current = { ende: tilFra < tilTil || (tilFra === tilTil && x < grebFra) ? 'fra' : 'til', x, pageX };
    flyt(x);
  };

  return (
    <View testID="tidslinje" accessibilityElementsHidden importantForAccessibility="no-hide-descendants" style={styles.linje}
      onLayout={(e) => saetBredde(e.nativeEvent.layout.width)}
      onStartShouldSetResponder={() => true} onResponderTerminationRequest={() => false} onResponderGrant={start}
      onResponderMove={(e) => traek.current && flyt(traek.current.x + e.nativeEvent.pageX - traek.current.pageX)}
      onResponderRelease={() => { traek.current = null; }}>
      <View pointerEvents="none" style={styles.soejler}>
        {fordeling.map(([aarti, antal]) => (
          <View key={aarti} style={[styles.soejle, {
            height: antal ? Math.max(2, (antal / hoejest) * SOEJLER) : 0,
            backgroundColor: aarti + 9 >= periode.fra && aarti <= periode.til ? Colors.bordeaux : Colors.lineStrong,
          }]} />
        ))}
      </View>
      {bredde > 0 && [grebFra, grebTil].map((x, i) => <View key={i} pointerEvents="none" style={[styles.greb, { left: x - GREB / 2 }]} />)}
    </View>
  );
}

const styles = StyleSheet.create({
  linje: { height: SOEJLER + NavigationSize.pressTarget / 2, marginHorizontal: GREB / 2 },
  soejler: {
    height: SOEJLER, flexDirection: 'row', alignItems: 'flex-end', gap: 1,
    borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Colors.lineStrong,
  },
  soejle: { flex: 1 },
  greb: {
    position: 'absolute', top: SOEJLER - GREB / 2, width: GREB, height: GREB, borderRadius: Radius.round,
    backgroundColor: Colors.surfaceRaised, borderWidth: 2, borderColor: Colors.bordeaux,
  },
});
