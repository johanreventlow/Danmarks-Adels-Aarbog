import { useEffect, useRef, useState, type Ref } from 'react';
import { Pressable, StyleSheet, View, type LayoutChangeEvent, type ViewInstance } from 'react-native';
import Animated, { useAnimatedStyle, useSharedValue, withTiming } from 'react-native-reanimated';
import { runOnUISync, scheduleOnRN } from 'react-native-worklets';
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
  slaegtskabRef?: Ref<ViewInstance>;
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

  // Skærmen får først besked, når knoppen er fremme (se vaelg); kun den seneste glidning melder.
  const onVisningRef = useRef(onVisning);
  onVisningRef.current = onVisning;
  const venter = useRef<SkifterVisning | null>(null);
  const [afbrudt, setAfbrudt] = useState(0);
  const nodUr = useRef<ReturnType<typeof setTimeout> | null>(null);
  useEffect(() => () => { if (nodUr.current) clearTimeout(nodUr.current); }, []);
  const slutGlid = (id: SkifterVisning, faerdig: boolean) => {
    if (faerdig) { meld(id); return; }
    // Afbrudt af systemet (ikke af et nyt tryk, som selv har overtaget `venter`): lås ikke skifteren.
    if (venter.current !== id) return;
    venter.current = null;
    knopMaal.current = null;
    setAfbrudt((n) => n + 1);
  };
  const meld = (id: SkifterVisning) => {
    if (venter.current !== id) return;
    venter.current = null;
    onVisningRef.current(id);
  };

  const startGlid = (x: number, width: number, efter: SkifterVisning | null) => {
    'worklet';
    // Reanimated 4's standard (ReduceMotion.System) giver et brat skift ved reduceret bevægelse (så kaldes
    // slut-callbacken straks). En glidning, der afbrydes af et nyt tryk, melder ikke (faerdig = false).
    venstre.value = withTiming(x, { duration: KNOP_VARIGHED });
    bredde.value = withTiming(width, { duration: KNOP_VARIGHED }, (faerdig) => {
      if (efter !== null) scheduleOnRN(slutGlid, efter, faerdig === true);
    });
  };

  /** Sender knoppen mod rammen; sand, hvis en glidning blev sat i gang. */
  const flytKnop = (ramme: { x: number; width: number }, efter: SkifterVisning | null = null) => {
    if (knopMaal.current?.x === ramme.x && knopMaal.current?.width === ramme.width) return false;
    knopMaal.current = ramme;
    if (!placeret.current) {
      venstre.value = ramme.x;
      bredde.value = ramme.width;
      placeret.current = true;
      return false;
    }
    // Synkront på UI-tråden: en delt værdi sat fra JS går ellers gennem reanimateds kø (microtask + JS-frame) og
    // starter først, når JS-tråden er ledig.
    runOnUISync(startGlid, ramme.x, ramme.width, efter);
    return true;
  };

  // Ydre skift (fx tryk på den aktive fane, »Vis Til«) og første placering.
  // En ny tegning under glidningen (visningen er stadig den gamle) må ikke trække knoppen tilbage.
  useEffect(() => {
    if (valgtRamme && venter.current === null) flytKnop(valgtRamme);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- kun visning, rammens mål og afbrydelser udløser
  }, [visning, valgtRamme?.x, valgtRamme?.width, afbrudt]);

  // Telefontest 16/12 (videoklip): reanimated (iOS uden IOS_SYNCHRONOUSLY_UPDATE_UI_PROPS) sætter sine
  // opdateringer på pause, mens React lægger en tung visning ind, så knoppen stod stille og sprang. Knoppen
  // glider derfor færdig, før skærmen skifter.
  const vaelg = (id: SkifterVisning) => {
    if (venter.current === id) return; // knoppen er allerede på vej dertil og melder selv
    const ramme = rammer[id];
    venter.current = id;
    if (ramme && placeret.current && flytKnop(ramme, id)) {
      // Sikkerhedsnet: udebliver glidningens slut-signal, melder et ur skiftet lidt efter. `meld` melder kun én
      // gang pr. tryk, så et sent signal efter uret gør intet.
      if (nodUr.current) clearTimeout(nodUr.current);
      nodUr.current = setTimeout(() => meld(id), KNOP_VARIGHED + 150);
      return;
    }
    meld(id);
  };
  const knopStil = useAnimatedStyle(() => ({ left: venstre.value, width: bredde.value }));
  const kopiStil = useAnimatedStyle(() => ({ transform: [{ translateX: -venstre.value }] }));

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
        {SIDER.map(({ id, navn, label, Ikon }, i) => {
          const valgt = id === visning;
          // Fanerne står gråt på lyst; knoppen maler den valgte. Kun før knoppen er målt, farves den valgte selv.
          const markeret = valgt && !knopKlar;
          const farve = markeret ? Colors.onBordeaux : Colors.inkMuted;
          const bg = markeret ? Colors.bordeaux : Colors.surfaceRaised;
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
        {knopKlar && (
          <Animated.View testID="skifter-knop" pointerEvents="none" style={[styles.knop, knopStil]}>
            {/* Knoppen tegnes oven på fanerne (deres grå tekst ville ellers dække kopien).
                Knoppens lyse kopi af fanerne, flyttet modsat knoppen og beskåret af den: farven følger knoppen,
                ikke visningen, så tekst og ikon ikke springer, når skærmen skifter (videoklip 16/12). */}
            <Animated.View testID="skifter-knop-kopi" pointerEvents="none" accessibilityElementsHidden
              importantForAccessibility="no-hide-descendants" style={[styles.kopi, { width: faner }, kopiStil]}>
              {SIDER.map(({ id, navn, Ikon }) => (
                <View key={id} style={styles.side}>
                  <Ikon size={NavigationSize.smallCrest} color={Colors.onBordeaux} baggrund={Colors.bordeaux} />
                  <BtnLabel color={Colors.onBordeaux} numberOfLines={1} style={styles.navn}>{navn}</BtnLabel>
                </View>
              ))}
            </Animated.View>
          </Animated.View>
        )}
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
  knop: {
    position: 'absolute', top: 3, bottom: 3, borderRadius: Radius.round, backgroundColor: Colors.bordeaux,
    overflow: 'hidden',
  },
  // Kopien ligger som fanerækken (samme polstring og mellemrum) med pillens øverste kant som udgangspunkt.
  kopi: { position: 'absolute', top: -3, left: 0, flexDirection: 'row', alignItems: 'center', padding: 3, gap: 2 },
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
