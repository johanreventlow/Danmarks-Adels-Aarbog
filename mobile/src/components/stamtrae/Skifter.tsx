import { useEffect, useRef, useState, type Ref } from 'react';
import { Pressable, StyleSheet, View, type LayoutChangeEvent } from 'react-native';
import Animated, { useAnimatedStyle, useSharedValue, withTiming } from 'react-native-reanimated';
import { runOnUISync } from 'react-native-worklets';
import { Border, Colors, NavigationSize, Radius, Shadow, Space } from '@/theme/tokens';
import { BtnLabel } from '../Typography';
import { FamilieIkon, IFamilieIkon, SlaegtIkon } from './ikoner';

type SkifterVisning = 'familie' | 'generationer';

const SIDER = [
  { id: 'familie', navn: 'Familie', label: 'Familie – familien omkring personen', Ikon: FamilieIkon },
  { id: 'generationer', navn: 'Slægt', label: 'Slægt – op og ned gennem slægten', Ikon: SlaegtIkon },
] as const;
const SLAEGTSKAB_NAVN = 'Find familieforbindelse';
const KNOP_VARIGHED = 220;

/**
 * Dit stamtræs svævende kontrol: skifteren Familie | Slægt (to afstande af samme træ) og knappen »I familie?«.
 * Knappen er en handling, ikke en visning, og står derfor altid i bordeaux.
 */
export function Skifter({ visning, onVisning, slaegtskab, slaegtskabRef, onLayout }: {
  visning: SkifterVisning;
  onVisning: (v: SkifterVisning) => void;
  slaegtskab: { aaben: boolean; onPress: () => void };
  slaegtskabRef?: Ref<View>;
  onLayout?: (e: LayoutChangeEvent) => void;
}) {
  const [rammer, setRammer] = useState<Partial<Record<SkifterVisning, { x: number; width: number }>>>({});
  const [bredder, setBredder] = useState<{ raekke?: number; faner?: number; maal?: number }>({});
  const venstre = useSharedValue(0);
  const bredde = useSharedValue(0);
  const placeret = useRef(false);
  // Den ramme, knoppen sidst blev sendt mod; undgår at genstarte glidningen, når forælderen indhenter trykket.
  const knopMaal = useRef<{ x: number; width: number } | null>(null);
  const valgtRamme = rammer[visning];
  const knopKlar = valgtRamme !== undefined;

  const startGlid = (x: number, width: number) => {
    'worklet';
    // Reanimated 4's standard (ReduceMotion.System) giver et brat skift ved reduceret bevægelse.
    venstre.value = withTiming(x, { duration: KNOP_VARIGHED });
    bredde.value = withTiming(width, { duration: KNOP_VARIGHED });
  };

  const flytKnop = (ramme: { x: number; width: number }) => {
    if (knopMaal.current?.x === ramme.x && knopMaal.current?.width === ramme.width) return;
    knopMaal.current = ramme;
    if (!placeret.current) {
      venstre.value = ramme.x;
      bredde.value = ramme.width;
      placeret.current = true;
      return;
    }
    // Synkront på UI-tråden: en delt værdi sat fra JS går ellers gennem reanimateds kø (microtask + JS-frame) og
    // starter først, når JS-tråden er ledig, dvs. efter at den tunge Slægt-visning er tegnet (hak 16/12).
    runOnUISync(startGlid, ramme.x, ramme.width);
  };

  // Ydre skift (fx tryk på den aktive fane, »Vis Til«) og første placering.
  useEffect(() => {
    if (valgtRamme) flytKnop(valgtRamme);
  });

  // Knoppen sættes i gang ved selve trykket: glidningen kører på UI-tråden, mens den nye visning tegnes,
  // i stedet for at vente på, at den tunge Slægt-visning er færdig (hak set på telefonen 16/12).
  const vaelg = (id: SkifterVisning) => {
    const ramme = rammer[id];
    if (ramme && placeret.current) flytKnop(ramme);
    onVisning(id);
  };
  const knopStil = useAnimatedStyle(() => ({ left: venstre.value, width: bredde.value }));

  // Navnet vises, når der er plads til knappen med navn ved siden af skifteren; indtil alt er målt, vises det.
  const { raekke, faner, maal } = bredder;
  const visNavn = raekke === undefined || faner === undefined || maal === undefined
    || raekke - 2 * Space[4] - Space[3] - faner >= maal;
  const maalBredde = (noegle: 'raekke' | 'faner' | 'maal') => (e: LayoutChangeEvent) => {
    const w = e.nativeEvent.layout.width;
    setBredder((b) => (b[noegle] === w ? b : { ...b, [noegle]: w }));
  };

  return (
    <View onLayout={(e) => { maalBredde('raekke')(e); onLayout?.(e); }} testID="skifter-raekke"
      pointerEvents="box-none" style={styles.raekke}>
      <View accessibilityRole="tablist" testID="skifter-faner" onLayout={maalBredde('faner')}
        style={[styles.pille, styles.faner]}>
        {knopKlar && <Animated.View testID="skifter-knop" pointerEvents="none" style={[styles.knop, knopStil]} />}
        {SIDER.map(({ id, navn, label, Ikon }, i) => {
          const valgt = id === visning;
          const farve = valgt ? Colors.onBordeaux : Colors.inkMuted;
          const bg = valgt ? Colors.bordeaux : Colors.surfaceRaised;
          return (
            <Pressable key={id} accessibilityRole="tab" accessibilityLabel={label}
              accessibilityState={{ selected: valgt }} accessibilityHint={`${i + 1} af ${SIDER.length}`}
              onPress={() => vaelg(id)}
              onLayout={(e) => {
                const { x, width } = e.nativeEvent.layout;
                setRammer((r) => (r[id]?.x === x && r[id]?.width === width ? r : { ...r, [id]: { x, width } }));
              }}
              style={[styles.side, valgt && !knopKlar && { backgroundColor: Colors.bordeaux }]}>
              <Ikon size={NavigationSize.smallCrest} color={farve} baggrund={bg} />
              <BtnLabel color={farve} numberOfLines={1} style={styles.navn}>{navn}</BtnLabel>
            </Pressable>
          );
        })}
      </View>
      <Pressable ref={slaegtskabRef} onPress={slaegtskab.onPress} accessibilityRole="button"
        accessibilityLabel={SLAEGTSKAB_NAVN} accessibilityState={{ expanded: slaegtskab.aaben }}
        style={[styles.pille, styles.knap, !visNavn && styles.kunIkon]}>
        <IFamilieIkon size={NavigationSize.smallCrest} color={Colors.bordeaux} baggrund={Colors.surfaceRaised} />
        {visNavn && <BtnLabel color={Colors.bordeaux} numberOfLines={1} style={styles.navn}>I familie?</BtnLabel>}
      </Pressable>
      {/* Usynlig målekopi af knappen med navn: afgør, om navnet kan være der. */}
      <View testID="ifamilie-maal" onLayout={maalBredde('maal')} pointerEvents="none" accessibilityElementsHidden
        importantForAccessibility="no-hide-descendants" style={[styles.pille, styles.knap, styles.maal]}>
        <IFamilieIkon size={NavigationSize.smallCrest} color={Colors.bordeaux} baggrund={Colors.surfaceRaised} />
        <BtnLabel color={Colors.bordeaux} numberOfLines={1}>I familie?</BtnLabel>
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  raekke: {
    flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: Space[3],
    paddingHorizontal: Space[4], paddingTop: Space[1], paddingBottom: Space[2],
  },
  pille: {
    flexDirection: 'row', alignItems: 'center', padding: 3, gap: 2,
    backgroundColor: Colors.surfaceRaised, borderRadius: Radius.round,
    borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light, ...Shadow.cardSelected,
  },
  knop: { position: 'absolute', top: 3, bottom: 3, borderRadius: Radius.round, backgroundColor: Colors.bordeaux },
  side: {
    flexDirection: 'row', alignItems: 'center', gap: Space[1], minHeight: NavigationSize.pressTarget,
    paddingHorizontal: Space[3], borderRadius: Radius.round, flexShrink: 1,
  },
  // Ved meget stor tekst skrumper fanerne (navnene afkortes), mens knappen med kun ikon beholder sin trykflade.
  faner: { flexShrink: 1 },
  knap: { flexShrink: 1, gap: Space[1], minHeight: NavigationSize.pressTarget + 6, paddingHorizontal: Space[3] },
  kunIkon: { flexShrink: 0, minWidth: NavigationSize.pressTarget + 6, justifyContent: 'center' },
  navn: { flexShrink: 1 },
  maal: { position: 'absolute', opacity: 0, left: 0, top: 0 },
});
