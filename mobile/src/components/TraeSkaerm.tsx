// Stamtræ (README §5.2) — tre varianter + §9.2 linje-hop.
//  A · Fokus     — lodret kort-fokus (bedsteforældre→begge forældre→søskende→børn); søskende og børn i Aarbogens
//                  rækkefølge med »Kun i …«-mærket (paritetsplanens batch 6).
//  B · Kolonner  — vandret-scrollende drill-down kolonner, én pr. generation.
//  C · Spor      — fuldskærms native snap-scroll-spor (lodret=generation, vandret=søskende;
//                  flydende momentum + snap til midte; haptik pr. landing).
import * as Haptics from 'expo-haptics';
import { useFocusEffect, useNavigation, useRouter } from 'expo-router';
import { useCallback, useEffect, useMemo, useRef, useState, type Ref, type RefObject } from 'react';
import { AccessibilityInfo, ActivityIndicator, findNodeHandle, Platform, Pressable, ScrollView, StyleSheet, View, type LayoutRectangle, type ScrollViewInstance, type ViewInstance } from 'react-native';
import Animated, { Keyframe, LayoutAnimationConfig, ReduceMotion, useAnimatedStyle, withTiming } from 'react-native-reanimated';
import Svg, { Line } from 'react-native-svg';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { useShallow } from 'zustand/react/shallow';
import { DitStamtraeStart } from '@/components/DitStamtraeStart';
import { LoadGate } from '@/components/LoadGate';
import { TabTopBar } from '@/components/TabTopBar';
import { TopBar } from '@/components/TopBar';
import { Skifter } from '@/components/stamtrae/Skifter';
import { RaekkePil } from '@/components/stamtrae/RaekkePil';
import { SammenlignArk } from '@/components/stamtrae/SammenlignArk';
import { SporLinjeVaelger } from '@/components/stamtrae/SporLinjeVaelger';
import { Soegefelt } from '@/components/stamtrae/Soegefelt';
import { Body, BtnLabel, Kicker, Mono, Serif } from '@/components/Typography';
import { boerneGruppeTitel, buildBidirectionalColumns, byggFokusRaekker, erIndgiftet, indgiftetsSlaegter, erHalvSoeskende, konfTekst, kunIAeldreTekst, slaegtledTalTekst, slaegtledVisning, synligeLinjer, traeTitel, uenigOmForaelder, visCentrer, type FokusRelation, type KolonneVisning } from '@daa/core';
import { PersonPicker } from '@/components/PersonPicker';
import { fokusRulY, naboSoeskende } from '@/data/fokusRul';
import { hjemForslag, traeSlot } from '@/data/hjem';
import { gaaTilForslag } from '@/data/gaaTilForslag';
import { slaegtsId, slaegtsmodel } from '@/data/slaegter';
import { boernIBogensOrden, childrenOf, kunAarstal, parentsOf } from '@/data/selectors';
import type { Model, ModelPerson } from '@/data/types';
import { BAAND_MIN_H, CARD_GAP, CARD_H, CARD_W, HSTEP, NOTE_BUND, STEPY, fokusMidte, lodretLuft, skraaGeometri, soeskendeMidte } from '@/components/generationerGeometri';
import { ForaelderRaekke } from '@/components/ForaelderRaekke';
import { restFra, vejRute, vejTilMig, type Restvej, type Vej, type VejRute, type VejVisning } from '@/data/vejviser';
import { selectMeId, useStore, type TraeNoegle } from '@/store/useStore';
import { Border, Colors, Fonts, NavigationSize, Radius, Shadow, Space, Type } from '@/theme/tokens';

type SoeskendeSkift = { id: string; flytVoiceOver: boolean };

// Den synlige træskærm aktiverer sin plads i storen. Et fokus fra adressen
// anvendes igen ved ny model, men ikke når man kommer tilbage fra en personside.
export function TraeSkaerm({ trae, slug, fokus }:
  | { trae: 'dit'; slug?: never; fokus?: never }
  | { trae: 'slaegt'; slug: string; fokus?: string }
) {
  const navigation = useNavigation();
  const router = useRouter();
  useEffect(() => {
    if (trae !== 'slaegt') return;
    // React Navigation 8 (Expo SDK 58) har ingen »beforeRemove« mere; »removed« kommer efter
    // fjernelsen, så isFocused()-vagten kan ikke bruges. forladTrae er idempotent (noterer kun
    // seneste fokus), og faneskift er allerede dækket i (tabs)/_layout.
    const afmeld = navigation.addListener('removed', () => {
      useStore.getState().forladTrae('slaegt');
    });
    // »removed« udsendes efter at effekt-oprydningen er kørt, så afmeldingen skal udskydes.
    return () => queueMicrotask(afmeld);
  }, [navigation, trae]);

  const loadEpoch = useStore((s) => s.loadEpoch);
  const anvendt = useRef<{ id: string; loadEpoch: number } | null>(null);
  useFocusEffect(useCallback(() => {
    const state = useStore.getState();
    // Har en anden slægts træ været åbent ovenpå (#792), skal personen fra adressen sættes igen.
    if (trae === 'slaegt' && slug && slug !== state.slaegtTraeSlug) anvendt.current = null;
    if (trae === 'slaegt' && slug) state.aabnSlaegtTrae(slug);
    state.aktiverTrae(trae);
    if (!fokus || typeof fokus !== 'string') {
      anvendt.current = null;
      return;
    }
    const id = state.canonicalId(fokus);
    if (!state.model?.byId[id] || (anvendt.current?.loadEpoch === loadEpoch && anvendt.current.id === id)) return;
    anvendt.current = { id, loadEpoch };
    // Kendt rest (#715): vagten anvender samme ?fokus=-id kun én gang pr. loadEpoch, fordi den ikke kan skelne et
    // nyt link fra profil → tilbage. Et gentaget link til samme person på samme skærm nulstiller derfor ikke valgene.
    state.setFocus(id, undefined, { nulstilValg: true });
  }, [trae, slug, fokus, loadEpoch]));
  const insets = useSafeAreaInsets();
  const erAktiv = useStore((s) => s.aktivtTrae === trae);
  const model = useStore((s) => s.model);
  const visning = useStore((s) => traeSlot(s, trae).visning);
  const setVisning = useStore((s) => s.setVisning);
  const activeLinje = useStore((s) => s.activeLinje);
  const pickLinje = useStore((s) => s.pickLinje);
  const clearLinje = useStore((s) => s.clearLinje);

  // Én chip pr. kanonisk linje på tværs af udgaver (6e): 1939 »IV« og 2018-20 »V« for samme linje er én chip, og en
  // teknisk nøgle er aldrig en chip. Opslaget person → linjer bruger samme nøglerum.
  const slaegter = useStore((s) => s.slaegter);
  // Slægtens stamtræ har kun slægtens egne linjer og stamfædre; familien kan stadig følges ind i en anden slægt.
  const slaegtens = useMemo(() => model && (trae === 'slaegt' ? slaegtsmodel(model, slaegter, slug) : model), [model, slaegter, slug, trae]);
  const linjeList = useMemo(() => synligeLinjer(slaegtens?.lineage?.list ?? []), [slaegtens]);

  const rootId = useStore((s) => s.rootId);
  const meId = useStore(selectMeId);
  const meRolle = useStore((s) => s.meRolle);
  const ditVenter = useStore((s) => trae === 'dit' && s.ditVenter);
  const friskFejl = useStore((s) => trae === 'dit' && s.friskFejl);
  const genhentFrisk = useStore((s) => s.genhentFrisk);
  const startId = useStore((s) => trae === 'dit' ? s.ditStartId ?? selectMeId(s) : null);
  const setDitStart = useStore((s) => s.setDitStart);
  const setDitTil = useStore((s) => s.setDitTil);
  const tilId = useStore((s) => trae === 'dit' ? s.ditTilId : null);
  const ditVistUdefra = useStore((s) => s.ditVistUdefra);
  const ditSammenlignAaben = useStore((s) => trae === 'dit' && s.ditSammenlignAaben);
  const ditSammenlignPause = useStore((s) => trae === 'dit' ? s.ditSammenlignPause : null);
  const ditCentrerTaeller = useStore((s) => trae === 'dit' ? s.ditCentrerTaeller : 0);
  const setDitSammenlignAaben = useStore((s) => s.setDitSammenlignAaben);
  const pauseDitSammenlign = useStore((s) => s.pauseDitSammenlign);
  const rydDitSammenlignPause = useStore((s) => s.rydDitSammenlignPause);
  const visTilITraeet = useStore((s) => s.visTilITraeet);
  const senestSet = useStore((s) => traeSlot(s, trae).senestSet);
  const gaaTil = useStore((s) => s.gaaTil);
  const [gaaTilAaben, setGaaTilAaben] = useState(false);
  const fokusId = useStore((s) => traeSlot(s, trae).focusId);
  const fokusperson = fokusId ? model?.byId[fokusId] : undefined;
  const harPersoner = !!model?.persons.length;
  const fraId = startId && model?.byId[startId] ? startId : null;
  const foersteGang = trae === 'dit' && harPersoner && !ditVistUdefra && !(meId && model?.byId[meId]);
  const startEtiket = fraId && fraId === meId ? (meRolle === 'forfar' ? 'Din forfar' : 'Dig') : 'Startperson';
  const hjem = useStore(useShallow((s) => hjemForslag(s, trae, traeSlot(s, trae).focusId)));
  const forslag = useMemo(() => slaegtens
    ? gaaTilForslag(slaegtens, { hjem, rootId, senestSet, slaegter: trae === 'dit' ? slaegter : [] })
    : [], [slaegtens, hjem, rootId, senestSet, slaegter, trae]);
  const [skifterH, setSkifterH] = useState<number | null>(null);
  // Dit stamtræ: Familie (nær) eller Slægt (fjern). Slægtens stamtræ: kun Aarbogen, uden skifter (#714).
  const vist = trae === 'slaegt' ? 'slaegtled' : visning === 'generationer' ? 'generationer' : 'familie';
  const bundlinjeH = trae === 'dit' ? skifterH : 0;
  const soeskendeSkift = useRef<SoeskendeSkift | null>(null);
  const slaegtskabRef = useRef<ViewInstance>(null);
  const genaabningsFrame = useRef<number | null>(null);
  const titelRef = useRef<ViewInstance>(null);
  useEffect(() => () => {
    if (genaabningsFrame.current !== null) cancelAnimationFrame(genaabningsFrame.current);
  }, []);
  useEffect(() => {
    if (soeskendeSkift.current?.id !== fokusId || !erAktiv || visning !== 'familie') {
      soeskendeSkift.current = null;
    }
  }, [fokusId, erAktiv, visning]);

  function aabnSammenlignArk() {
    if (genaabningsFrame.current !== null) return;
    if (!useStore.getState().ditSammenlignAaben) {
      setDitSammenlignAaben(true);
      return;
    }

    setDitSammenlignAaben(false);
    genaabningsFrame.current = requestAnimationFrame(() => {
      genaabningsFrame.current = null;
      setDitSammenlignAaben(true);
    });
  }

  function lukSammenlignArk() {
    const state = useStore.getState();
    // Et almindeligt luk afslutter enhver pause (også en, der hang fra et luk uden fokus).
    if (state.ditSammenlignAaben && state.ditSammenlignPause) state.rydDitSammenlignPause();
    state.setDitSammenlignAaben(false);
  }

  function sammenlignArkLukket() {
    const state = useStore.getState();
    if (state.ditSammenlignAaben) return;
    const pause = state.ditSammenlignPause;
    if (pause?.fase === 'lukker' && navigation.isFocused()) {
      // Markér pausen før navigatøren kan sende blur.
      state.markerDitSammenlignProfil();
      router.push(`/person/${pause.trinId}`);
    } else if (pause?.fase === 'lukker') {
      // Skærmen mistede fokus under lukningen: profilen åbnes ikke senere.
      state.rydDitSammenlignPause();
    } else if (!pause && navigation.isFocused()) {
      fokuserKort(slaegtskabRef.current ?? titelRef.current);
    }
  }

  const soegefelt = !ditVenter && !foersteGang && harPersoner && (
    <Soegefelt navn={fokusperson?.name ?? null} onPress={() => setGaaTilAaben(true)} />
  );
  const header = trae === 'dit' ? (
    <TabTopBar title="Stamtræ" titelRef={titelRef}>{fokusperson ? soegefelt : null}</TabTopBar>
  ) : (
    <TopBar title="Aarbogen">
      {fokusperson ? soegefelt : null}
      {linjeList.length > 0 && (
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.linjeRow}>
          <LinjeChip label="Hele slægten" active={!activeLinje} onPress={clearLinje} />
          {linjeList.map((l) => (
            <LinjeChip key={l.linje} label={l.navn ?? `Linje ${l.linje}`} active={activeLinje === l.linje} onPress={() => pickLinje(l.linje, l.headId)} />
          ))}
        </ScrollView>
      )}
    </TopBar>
  );

  return (
    <>
      <LoadGate header={header}>
        {ditVenter ? (
          <View testID="dit-venter" style={styles.ditVenter}>
            {friskFejl ? (
              <>
                <Body>Dit træ kan ikke vises uden forbindelse</Body>
                <Pressable onPress={() => { void genhentFrisk(); }} accessibilityRole="button" hitSlop={8}>
                  <BtnLabel color={Colors.bordeaux} style={{ textDecorationLine: 'underline' }}>Prøv igen</BtnLabel>
                </Pressable>
              </>
            ) : (
              <>
                <ActivityIndicator color={Colors.bordeaux} accessibilityRole="progressbar" />
                <Body>Henter dit træ …</Body>
              </>
            )}
          </View>
        ) : foersteGang ? <DitStamtraeStart /> : (
          <View style={{ flex: 1 }}>
            <PersonPicker visible={gaaTilAaben} title="Gå til person" forslag={forslag}
              onClose={() => setGaaTilAaben(false)}
              onPick={(id) => { gaaTil(id, trae); setGaaTilAaben(false); }} />
            {/* Den skjulte træskærm tegner ikke det andet træs tilstand. */}
            {model && erAktiv && (
              <>
                {!harPersoner || !fokusperson ? (
                  <View style={styles.tomTilstand}>
                    {harPersoner ? soegefelt : <Body style={styles.foerValg}>Ingen personer tilgængelige</Body>}
                  </View>
                ) : vist === 'slaegtled' ? (
                  <VariantB model={model} slug={slug} bundpadding={insets.bottom + 90 + (bundlinjeH ?? 0)} />
                ) : (
                  // Lagene ligger oven på hinanden, så det gamle kan fade ud, mens det nye fader ind. Laget har
                  // kun visningen som nøgle: Familie, der tegnes forfra ved nyt fokus, udløser ingen overgang.
                  // Første visning efter åbning glider ikke ind (LayoutAnimationConfig skipEntering).
                  <LayoutAnimationConfig skipEntering>
                    <View style={styles.lagFlade}>
                      <Animated.View key={vist} testID={`visningslag-${vist}`} style={StyleSheet.absoluteFill}
                        entering={OVERGANG[vist].entering} exiting={OVERGANG[vist].exiting}>
                        {vist === 'generationer' ? (
                          // Gitteret går ned under den svævende skifter (gennemsigtig bund, projektejeren 16/12);
                          // VariantC regner midte og bundluft af den synlige del.
                          <View style={{ flex: 1, backgroundColor: Colors.surfaceGround }}>
                            <VariantC model={model} visForfar={trae === 'dit' && meRolle === 'forfar'}
                              daekket={bundlinjeH ?? 0} />
                          </View>
                        ) : (
                          <VariantA key={trae === 'dit' ? `${fokusperson.id}:${ditCentrerTaeller}` : fokusperson.id}
                            model={model} fokusId={fokusperson.id} trae={trae}
                            insets={insets} bundlinjeH={bundlinjeH} soeskendeSkift={soeskendeSkift} />
                        )}
                      </Animated.View>
                    </View>
                  </LayoutAnimationConfig>
                )}
                {trae === 'dit' && vist !== 'slaegtled' && (
                  <View style={styles.bundKontroller} pointerEvents="box-none">
                    <Skifter visning={vist} onVisning={(v) => setVisning(v, trae)}
                      slaegtskab={{ aaben: ditSammenlignAaben, onPress: aabnSammenlignArk }}
                      slaegtskabRef={slaegtskabRef}
                      onLayout={(e) => setSkifterH(e.nativeEvent.layout.height)} />
                  </View>
                )}
              </>
            )}
          </View>
        )}
      </LoadGate>
      {trae === 'dit' && !ditVenter && model && (
        <SammenlignArk
          visible={ditSammenlignAaben}
          fraId={fraId}
          tilId={tilId}
          startEtiket={startEtiket}
          fokusTrinId={ditSammenlignPause?.fase === 'profil' ? ditSammenlignPause.trinId : undefined}
          startScrollY={ditSammenlignPause?.fase === 'profil' ? ditSammenlignPause.scrollY : undefined}
          onVaelgFra={setDitStart}
          onVaelgTil={setDitTil}
          onTrin={pauseDitSammenlign}
          onVisTil={(id) => {
            soeskendeSkift.current = null;
            visTilITraeet(id);
          }}
          onLuk={lukSammenlignArk}
          onLukket={sammenlignArkLukket}
          onGenoptaget={rydDitSammenlignPause}
        />
      )}
    </>
  );
}

// ── Variant A · Fokus ────────────────────────────────────────────────────────
function VariantA({ model, fokusId, trae, insets, bundlinjeH, soeskendeSkift }: {
  model: Model; fokusId: string; trae: TraeNoegle; insets: { bottom: number }; bundlinjeH: number | null;
  soeskendeSkift: RefObject<SoeskendeSkift | null>;
}) {
  const router = useRouter();
  const setFocus = useStore((s) => s.setFocus);
  const fam = useMemo(() => byggFokusRaekker(model, fokusId), [model, fokusId]);
  const bedste = useMemo(() => (fam ? bedsteforaeldre(model, fam.foraeldre) : []), [model, fam]);
  const harBedste = bedste.some((kolonne) => kolonne.length > 0);
  // VariantA får en ny nøgle ved fokusskift, så målene altid kommer fra den nye persons layout.
  const yderRef = useRef<ScrollViewInstance>(null);
  const raekkeRef = useRef<ScrollViewInstance>(null);
  const fokusMaalRef = useRef<ViewInstance>(null);
  const [viewportH, setViewportH] = useState(0);
  const [indholdH, setIndholdH] = useState(0);
  const [foraeldreY, setForaeldreY] = useState<number | null>(null);
  const [generationY, setGenerationY] = useState<number | null>(null);
  const [raekkeBredde, setRaekkeBredde] = useState(0);
  const [fokuskort, setFokuskort] = useState<LayoutRectangle | null>(null);
  const sidsteRulY = useRef<number | null>(null);
  const soeskendeIds = fam?.soeskende.map(({ person }) => person.id) ?? [];
  const soeskendePosition = `${soeskendeIds.indexOf(fokusId) + 1}. af ${soeskendeIds.length} søskende`; // ordenstal (PE 16/12)
  const visForaeldre = !!(fam?.foraeldre.length || fam?.manglendeForaelder);
  const rulY = viewportH > 0 && bundlinjeH !== null && generationY !== null && fokuskort
    && (!visForaeldre || foraeldreY !== null)
    ? fokusRulY({ foraeldreY, generationY, fokusBund: generationY + fokuskort.y + fokuskort.height, viewportH, bundlinjeH })
    : null;

  useEffect(() => {
    if (rulY === null || indholdH < viewportH + rulY || sidsteRulY.current === rulY) return;
    yderRef.current?.scrollTo({ y: rulY, animated: false });
    sidsteRulY.current = rulY;
  }, [rulY, indholdH, viewportH]);

  useEffect(() => {
    if (!raekkeBredde || !fokuskort) return;
    const x = Math.max(0, fokuskort.x - (raekkeBredde - fokuskort.width) / 2);
    raekkeRef.current?.scrollTo({ x, animated: false });
  }, [fokuskort, raekkeBredde]);

  useEffect(() => {
    const skift = soeskendeSkift.current;
    if (skift?.id !== fokusId || rulY === null || sidsteRulY.current !== rulY || !raekkeBredde) return;
    // Vent til både den nye række og skærmen er rullet til fokuskortet.
    const frame = requestAnimationFrame(() => {
      soeskendeSkift.current = null;
      if (skift.flytVoiceOver) fokuserKort(fokusMaalRef.current);
      if (Platform.OS === 'ios') {
        AccessibilityInfo.announceForAccessibilityWithOptions(soeskendePosition, { queue: true });
      }
    });
    return () => cancelAnimationFrame(frame);
  }, [soeskendeSkift, fokusId, soeskendePosition, rulY, indholdH, viewportH, raekkeBredde]);

  if (!fam) return null;
  const { forrige, naeste } = naboSoeskende(soeskendeIds, fokusId);
  // Far og mor (eller én forælder og »… ikke registreret«) er et par: to lige brede rammer side om side, så et langt
  // navn deler sig over flere linjer i stedet for at skubbe den anden ramme ned under (#718). Én ramme står centreret.
  // Tre eller flere forældre (udgaverne nævner hver sin anden forælder) ombrydes som før: tredjedele er for smalle.
  const antalRammer = fam.foraeldre.length + (fam.manglendeForaelder ? 1 : 0);
  const toRammer = antalRammer === 2;
  const raekkeStil = antalRammer > 2 ? styles.foraelderRaekkeOmbrudt : styles.foraelderParRaekke;
  const vaelgSoeskende = (id: string) => {
    const flytVoiceOver = id === soeskendeIds[0] || id === soeskendeIds[soeskendeIds.length - 1];
    soeskendeSkift.current = { id, flytVoiceOver };
    setFocus(id, trae);
  };
  return (
    <ScrollView ref={yderRef} style={{ flex: 1 }}
      onLayout={(e) => setViewportH(e.nativeEvent.layout.height)}
      onContentSizeChange={(_bredde, hoejde) => setIndholdH(hoejde)}
      contentContainerStyle={{
        paddingHorizontal: Space[4], paddingTop: 8, paddingBottom: insets.bottom + 80 + (bundlinjeH ?? 0),
        // Korte træer skal også kunne rulle forbi bedsteforældrene.
        minHeight: Math.ceil(viewportH + (rulY ?? 0)),
      }}>
      <CenterKicker text={harBedste ? 'Bedsteforældre' : 'Aner'} style={{ marginTop: 6, marginBottom: 2 }} />
      {/* Bedsteforældre: én kolonne pr. forælder, lige så bred som forælderens ramme nedenunder, så pladsen viser siden
          (#718). Rollen (farfar/farmor, morfar/mormor) står kun i VoiceOver-etiketten. Mødre er oftest indgiftede, og
          deres forældre står sjældent i stamtavlen — så morsidens kolonne er i praksis tom. */}
      {harBedste && fam ? (
        <View testID="bedste-raekke" style={[raekkeStil, { marginTop: 6 }]}>
          {[...bedste, ...(fam.manglendeForaelder ? [[]] : [])].map((kolonne, i) => (
            <View key={fam.foraeldre[i]?.person.id ?? 'mangler'} style={[styles.bedsteKolonne, toRammer ? styles.foraelderHalvdel : null]}>
              {kolonne.map((b) => (
                <Pressable key={b.person.id} accessibilityRole="button" accessibilityLabel={`${b.rolle}: ${b.person.name}`}
                  style={styles.bedsteKort} onPress={() => setFocus(b.person.id)}>
                  <Mono size={13} color={Colors.inkMuted}>▲</Mono>
                  {/* Kun to kolonner viser siden ved pladsen; ellers står rollen på som før. */}
                  <Serif size={15} color="#5a5246" style={{ flexShrink: 1, lineHeight: 18 }}>{toRammer ? b.person.name : `${b.rolle}: ${b.person.name}`}</Serif>
                </Pressable>
              ))}
              {/* Stregen vokser, så den også når forælderen, når nabokolonnen er højere. */}
              {kolonne.length ? <Connector height={14} style={{ flexGrow: 1 }} /> : null}
            </View>
          ))}
        </View>
      ) : null}
      {/* Forældre fra @daa/core's byggFokusRaekker — begge forældre som på web's fokus-stamtræ, med stiplet kant ved
          usikkert slægtskab og bogens forbehold, når en forælder ikke er angivet. */}
      {fam && visForaeldre ? (
        <>
          <View testID="foraelder-raekke" style={raekkeStil} onLayout={(e) => setForaeldreY(e.nativeEvent.layout.y)}>
            {fam.foraeldre.map((p) => (
              <Pressable key={p.person.id} accessibilityRole="button" style={[styles.parentCard, toRammer ? styles.foraelderHalvdel : null, p.konf ? styles.kortUsikker : null]}
                onPress={() => setFocus(p.person.id)}>
                <View style={{ flexShrink: 1 }}>
                  <Kicker size={8.5} color={Colors.goldInk} style={{ letterSpacing: 8.5 * 0.12 }}>{p.rolle} ▲</Kicker>
                  <Serif size={19} style={{ marginTop: 1, lineHeight: 20 }}>{p.person.name}</Serif>
                  {p.person.years ? <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 2 }}>{p.person.years}</Mono> : null}
                  {p.konf ? <Mono size={8.5} color={Colors.danger} style={{ marginTop: 3, letterSpacing: 0.6, textTransform: 'uppercase' }}>{p.konf}</Mono> : null}
                </View>
              </Pressable>
            ))}
            {fam.manglendeForaelder ? (
              <View style={[styles.parentMangler, toRammer ? styles.foraelderHalvdel : null]}>
                <Mono size={10.5} color={Colors.inkMuted}>{fam.manglendeForaelder}</Mono>
              </View>
            ) : null}
          </View>
          {fam.foraeldre.length ? <Connector height={18} /> : null}
        </>
      ) : null}
      <CenterKicker text="Denne generation" style={{ marginTop: Space[2], marginBottom: Space[1] }} />
      <Mono accessibilityLiveRegion="polite" style={styles.soeskendePosition}>{soeskendePosition}</Mono>
      <View style={styles.vandretRaekke} onLayout={(e) => setGenerationY(e.nativeEvent.layout.y)}>
        <ScrollView ref={raekkeRef} horizontal showsHorizontalScrollIndicator={false}
          contentContainerStyle={{ gap: 11, paddingHorizontal: Space[4], paddingBottom: 6 }}
          onLayout={(e) => setRaekkeBredde(e.nativeEvent.layout.width)}>
          {fam.soeskende.map(({ person: s, halv, konf, iFokus }) => (
            <SiblingCard key={s.id} onLayout={iFokus ? setFokuskort : undefined}
              fokusMaalRef={iFokus ? fokusMaalRef : undefined} person={s}
              childCount={childrenOf(model, s.id).length} kunI={kunIAeldreTekst(model, s.id)?.maerke}
              kunIFejl={kunIAeldreTekst(model, s.id)?.fejl} titel={traeTitel(model, s.id)} halv={halv} konf={konf}
              selected={iFokus} onFocus={() => (iFokus ? router.push(`/person/${s.id}`) : setFocus(s.id))}
              onOpen={() => router.push(`/person/${s.id}`)} />
          ))}
        </ScrollView>
        {forrige && <RaekkePil retning="forrige" label={`Forrige søskende: ${model.byId[forrige].name}`}
          onPress={() => vaelgSoeskende(forrige)} />}
        {naeste && <RaekkePil retning="naeste" label={`Næste søskende: ${model.byId[naeste].name}`}
          onPress={() => vaelgSoeskende(naeste)} />}
      </View>
      {/* Ægteskaber og børn pr. ægteskab fra @daa/core's byggFokusRaekker — samme rækker som personskærmen og web's
          fokus-stamtræ: alle ægteskaber på ⚭-linjen, og ved flere ægteskaber en overskrift »Med …« over hver børneflok
          (bogens rækkefølge); børn uden kendt ægteskab samles under »Ægteskab ikke registreret« med bogens forbehold. */}
      {fam?.aegteskaber.length ? (
        <Serif size={15} italic color={Colors.inkMuted} style={{ textAlign: 'center', marginTop: 10, fontFamily: Fonts.serifItalic }}>
          {fam.aegteskaber.map((a) => `⚭ ${a.navn}${a.skilt ? ', skilt' : ''}`).join('  ·  ')}
        </Serif>
      ) : null}
      {fam?.antalBoern ? (
        <>
          <Connector height={18} style={{ marginTop: 14 }} />
          <CenterKicker text="Børn" style={{ marginVertical: 8 }} />
          {fam.boerneGrupper.map((g, gi) => (
            <View key={g.aegteskab?.unionId ?? g.aegteskab?.navn ?? `uden-${gi}`} style={{ marginTop: gi > 0 ? 12 : 0 }}>
              {boerneGruppeTitel(fam, g) ? (
                <Serif size={15} italic color={Colors.inkSecondary} style={{ fontFamily: Fonts.serifItalic, marginBottom: 6, paddingHorizontal: 2 }}
                  {...(g.aegteskab?.ugift ? { accessibilityRole: 'link' as const, onPress: () => router.push(`/person/${g.aegteskab!.aegtefaelleId}`) } : {})}>
                  {boerneGruppeTitel(fam, g)}
                </Serif>
              ) : null}
              {!g.aegteskab && fam.boerneNote ? (
                <Mono size={10} color={Colors.inkMuted} style={{ marginBottom: 6, paddingHorizontal: 2 }}>{fam.boerneNote}</Mono>
              ) : null}
              <BoerneRaekke boern={g.boern} foraelderId={fokusId} model={model} onFocus={(id) => setFocus(id, trae)} />
            </View>
          ))}
        </>
      ) : null}
    </ScrollView>
  );
}

// Eksporteret, så børnekortene kan prøves uden hele skærmen.
export function BoerneRaekke({ boern, foraelderId, model, onFocus }: {
  boern: readonly FokusRelation[]; foraelderId: string; model: Model; onFocus: (id: string) => void;
}) {
  const scrollRef = useRef<ScrollViewInstance>(null);
  const foersteKort = useRef<ViewInstance>(null);
  const sidsteKort = useRef<ViewInstance>(null);
  const fokusFrame = useRef<number | null>(null);
  const [viewportBredde, setViewportBredde] = useState(0);
  const [indholdBredde, setIndholdBredde] = useState(0);
  const [kortBredde, setKortBredde] = useState(0);
  const [x, setX] = useState(0);
  const slut = Math.max(0, indholdBredde - viewportBredde);
  const position = Math.max(0, Math.min(slut, x));
  const kanRulle = boern.length > 1 && viewportBredde > 0 && kortBredde > 0 && slut > 0;
  const foersteKortX = Space[4];
  const sidsteKortKant = indholdBredde - Space[4];
  const visForrige = kanRulle && position > foersteKortX;
  const visFlere = kanRulle && position + viewportBredde < sidsteKortKant;

  useEffect(() => () => {
    if (fokusFrame.current !== null) cancelAnimationFrame(fokusFrame.current);
  }, []);

  const ryk = (retning: -1 | 1) => {
    const naesteX = Math.max(0, Math.min(slut, position + retning * (kortBredde + Space[2])));
    scrollRef.current?.scrollTo({ x: naesteX, animated: false });
    setX(naesteX);
    if (fokusFrame.current !== null) cancelAnimationFrame(fokusFrame.current);
    fokusFrame.current = null;
    const vedKanten = retning === -1
      ? naesteX <= foersteKortX
      : naesteX + viewportBredde >= sidsteKortKant;
    if (vedKanten) {
      const kort = retning === -1 ? foersteKort : sidsteKort;
      fokusFrame.current = requestAnimationFrame(() => {
        fokusFrame.current = null;
        fokuserKort(kort.current);
      });
    }
  };

  return (
    <View style={styles.vandretRaekke}>
      <ScrollView ref={scrollRef} horizontal showsHorizontalScrollIndicator={false}
        contentContainerStyle={{ gap: Space[2], paddingHorizontal: Space[4], paddingBottom: 6 }}
        onLayout={(e) => setViewportBredde(e.nativeEvent.layout.width)}
        onContentSizeChange={setIndholdBredde}
        onScroll={(e) => setX(e.nativeEvent.contentOffset.x)} scrollEventThrottle={16}>
        {boern.map(({ person, konf, udgaveUenig }, i) => {
          const kunI = kunIAeldreTekst(model, person.id);
          // Er udgaverne uenige om netop personen i fokus, forklarer mærket det, og »omstridt« udelades (som på web).
          const konfOrd = uenigOmForaelder(udgaveUenig, foraelderId) ? null : konf;
          return (
            <Pressable key={person.id} ref={i === 0 ? foersteKort : i === boern.length - 1 ? sidsteKort : undefined}
              style={[styles.childCard, konf ? styles.kortUsikker : null]} onPress={() => onFocus(person.id)}
              accessibilityRole="button"
              accessibilityLabel={[person.name, person.years, kunI?.maerke, konfOrd, udgaveUenig?.kortMaerke, udgaveUenig?.linje].filter(Boolean).join(', ')}
              onLayout={i === 0 ? (e) => setKortBredde(e.nativeEvent.layout.width) : undefined}>
              <Serif size={18} style={{ lineHeight: 19 }}>{person.name}</Serif>
              {person.years ? <Mono size={9.5} color={Colors.inkMuted} style={{ marginTop: 3 }}>{person.years}</Mono> : null}
              {kunI ? <Mono size={8.5} color={kunI.fejl ? Colors.danger : Colors.goldInk} style={{ marginTop: 4, letterSpacing: 0.6, textTransform: 'uppercase' }}>{kunI.maerke}</Mono> : null}
              {konfOrd ? <Mono size={8.5} color={Colors.danger} style={{ marginTop: 3, letterSpacing: 0.6, textTransform: 'uppercase' }}>{konfOrd}</Mono> : null}
              {udgaveUenig ? <Mono size={8.5} color={Colors.goldInk} style={{ marginTop: 3, letterSpacing: 0.6, textTransform: 'uppercase' }}>{udgaveUenig.kortMaerke}</Mono> : null}
            </Pressable>
          );
        })}
      </ScrollView>
      {visForrige && <RaekkePil retning="forrige" label="Forrige børn" onPress={() => ryk(-1)} />}
      {visFlere && <RaekkePil retning="naeste" label="Flere børn" onPress={() => ryk(1)} />}
    </View>
  );
}

// ── Variant B · Kolonner (bidirektionel: aner venstre · fokus · efterkommere højre) ───────────
// Familie og Slægt er nær og fjern af samme træ (#714): skiftet fader med en let zoom. Familie hører til
// 0,96-siden (trækker sig væk, når man går ud), Slægt til 1,04-siden (kommer fra lidt for tæt på).
// »Reducer bevægelse« slår overgangen fra (ReduceMotion.System).
const SKIFT_VARIGHED = 220;
const skiftLag = (fraSkala: number, tilSkala: number, fraLys: number, tilLys: number) => new Keyframe({
  0: { opacity: fraLys, transform: [{ scale: fraSkala }] },
  100: { opacity: tilLys, transform: [{ scale: tilSkala }] },
}).duration(SKIFT_VARIGHED).reduceMotion(ReduceMotion.System);
const OVERGANG = {
  familie: { entering: skiftLag(0.96, 1, 0, 1), exiting: skiftLag(1, 0.96, 1, 0) },
  generationer: { entering: skiftLag(1.04, 1, 0, 1), exiting: skiftLag(1, 1.04, 1, 0) },
};

const B_STRIDE = 176; // kolonnebredde 166 + gap 10

function SlaegtledKolonneoverskrift({ slaegtskab, tal, afvigendeLinjenavn }: KolonneVisning) {
  if (!slaegtskab && !tal && !afvigendeLinjenavn) return null;
  return (
    <View style={styles.bKolonneEtiket}>
      {slaegtskab ? <Mono size={10} color={Colors.goldInk} style={styles.bEtiketVersaler}>{slaegtskab}</Mono> : null}
      {tal ? <Mono size={10} style={styles.bEtiketVersaler}>{slaegtledTalTekst(tal)}</Mono> : null}
      {afvigendeLinjenavn ? <Serif size={14} italic>{afvigendeLinjenavn}</Serif> : null}
    </View>
  );
}

function VariantB({ model, slug, bundpadding }: { model: Model; slug?: string; bundpadding: number }) {
  const router = useRouter();
  const slaegter = useStore((s) => s.slaegter);
  // Kolonnerne stopper ved indgiftede og viser vej til deres egen slægt (#792).
  const slaegtId = slug ? slaegtsId(model, slaegter, slug) : null;
  const stop = useMemo(() => (slaegtId ? (id: string) => erIndgiftet(model, slaegtId, id) : undefined), [model, slaegtId]);
  // Skærmen husker personen i sin egen adresse, så ‹ tilbage fører til hende og ikke til stamfaderen.
  const visEgenSlaegt = (id: string, til: string) => {
    router.setParams({ fokus: id });
    router.push({ pathname: '/slaegt/[slug]/stamtrae', params: { slug: til, fokus: id } });
  };
  const anchorId = useStore((s) => s.anchorId);
  const up = useStore((s) => s.up);
  const down = useStore((s) => s.down);
  const selectAncestor = useStore((s) => s.selectAncestor);
  const selectDescendant = useStore((s) => s.selectDescendant);
  const setFocus = useStore((s) => s.setFocus);
  const focusId = useStore((s) => s.focusId);
  const nyMidte = (id: string) => { setFocus(id, undefined, { noter: false }); Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Medium).catch(() => {}); };
  const genCoordsByPerson = useStore((s) => s.genCoordsByPerson);
  const parentsUnknownByPerson = useStore((s) => s.parentsUnknownByPerson);
  const scrollRef = useRef<ScrollViewInstance>(null);
  const viewW = useRef(0);
  const prevUp = useRef(0), prevDown = useRef(0), prevAnchor = useRef<string | null>(null);
  const cols = useMemo(
    () => (anchorId ? buildBidirectionalColumns(model, anchorId, up, down, childrenOf, parentsOf, genCoordsByPerson, parentsUnknownByPerson, stop) : []),
    [model, anchorId, up, down, genCoordsByPerson, parentsUnknownByPerson, stop],
  );
  const vis = useMemo(
    () => anchorId ? slaegtledVisning(model, cols, genCoordsByPerson, anchorId) : null,
    [model, cols, genCoordsByPerson, anchorId],
  );
  const anchorIdx = cols.findIndex((c) => c.kind === 'anchor');

  // Auto-scroll (spec §5.5): centrér anker ved reset; afslør nyeste kolonne ved drill (ned → højre,
  // op → venstre). setTimeout venter på RN-layout (samme mønster som før; verificeres manuelt i Expo).
  useEffect(() => {
    const t = setTimeout(() => {
      const sc = scrollRef.current;
      if (!sc) return;
      if (anchorId !== prevAnchor.current) {
        const x = Math.max(0, anchorIdx * B_STRIDE - Math.max(0, (viewW.current - 166) / 2));
        sc.scrollTo({ x, animated: false });          // centrér anker
      } else if (down.length > prevDown.current) {
        sc.scrollToEnd({ animated: true });           // ny efterkommer → højre
      } else if (up.length > prevUp.current) {
        sc.scrollTo({ x: 0, animated: true });        // ny ane → afslør venstre
      }
      prevUp.current = up.length; prevDown.current = down.length; prevAnchor.current = anchorId;
    }, 60);
    return () => clearTimeout(t);
  }, [anchorId, up.length, down.length, anchorIdx]);

  return (
    <View style={{ flex: 1, paddingTop: 8 }}>
      {vis?.baand ? (
        <View testID="slaegtled-baand" style={styles.bLinjeBaand}>
          <Kicker>Linje</Kicker>
          <Serif size={18} italic>{vis.baand.navn}</Serif>
        </View>
      ) : null}
      <ScrollView
        ref={scrollRef}
        horizontal
        showsHorizontalScrollIndicator={false}
        style={{ flex: 1 }}
        contentContainerStyle={{ gap: 10, paddingHorizontal: 16, paddingVertical: 8, alignItems: 'stretch' }}
        onLayout={(e) => { viewW.current = e.nativeEvent.layout.width; }}
      >
        {cols.map((col) => (
          <View key={col.key} style={{ width: 166 }}>
            <ScrollView style={{ flex: 1 }} showsVerticalScrollIndicator={false} contentContainerStyle={{ gap: 8, paddingBottom: bundpadding }}>
            {vis ? <SlaegtledKolonneoverskrift {...vis.kolonner[col.key]} /> : null}
            {col.candidate && col.candidateNote ? (
              <Mono size={8.5} color={Colors.inkMuted} style={{ lineHeight: 11 }}>{col.candidateNote}</Mono>
            ) : null}
            {col.candidate ? (
              <>
                {Object.entries(col.kuldGroups ?? {}).map(([kuld, people]) => (
                  <View key={kuld} style={{ gap: 8 }}>
                    {kuld !== '—' ? (
                      <Mono size={8} color={Colors.inkMuted} style={{ letterSpacing: 8 * 0.08, textTransform: 'uppercase' }}>Kuld {kuld}</Mono>
                    ) : null}
                    {people.map((p) => (
                      <Pressable key={p.id} accessibilityRole="button" onPress={() => setFocus(p.id, undefined, { noter: false })} style={styles.bCardFallback}>
                        <View style={{ flexDirection: 'row', alignItems: 'center', gap: 10 }}>
                          <View style={{ flex: 1, minWidth: 0 }}>
                            <Serif size={16}>{p.name}</Serif>
                            {p.years ? <Mono size={9} color={Colors.inkMuted} style={{ marginTop: 2 }}>{p.years}</Mono> : null}
                            <Mono size={8} color={Colors.goldInk} style={{ letterSpacing: 8 * 0.06, textTransform: 'uppercase', marginTop: 2 }}>muligt slægtled</Mono>
                          </View>
                        </View>
                      </Pressable>
                    ))}
                  </View>
                ))}
                {col.kilde ? <Mono size={8} color={Colors.inkMuted} style={{ marginTop: 4, lineHeight: 11 }}>Kilde: {col.kilde}</Mono> : null}
              </>
            ) : col.people.map((p) => {
              const sel = p.id === col.selectedId;
              const canAnc = col.kind === 'ancestor' && (model.indexes.parentsByChild[p.id]?.length ?? 0) > 0 && !stop?.(p.id);
              const egne = slaegtId && col.kind !== 'descendant' ? indgiftetsSlaegter(model, p.id, slaegtId, slaegter) : [];
              const canDesc = col.kind === 'descendant' && childrenOf(model, p.id).length > 0;
              // Én tryk-regel: tryk = vælg; tryk på personen i fokus = profil. Langt tryk = ny midte.
              const onPress = p.id === focusId ? () => router.push(`/person/${p.id}`)
                : col.kind === 'ancestor' ? () => selectAncestor(col.depth, p.id)
                : col.kind === 'descendant' ? () => selectDescendant(col.depth, p.id)
                : () => setFocus(p.id, undefined, { noter: false });
              return (
                <Pressable key={p.id} accessibilityRole="button" accessibilityState={{ selected: sel }}
                  // Knapperne inde i kortet kan VoiceOver ikke nå; de samme handlinger ligger derfor på kortet.
                  accessibilityActions={[{ name: 'profil', label: 'Åbn profil' }, ...(visCentrer(p.id, focusId, anchorId) ? [{ name: 'centrer', label: 'Centrér' }] : []), ...egne.map((s) => ({ name: `slaegt:${s.slug}`, label: s.tekst }))]}
                  onAccessibilityAction={(e) => { if (e.nativeEvent.actionName === 'profil') router.push(`/person/${p.id}`); else if (e.nativeEvent.actionName === 'centrer') nyMidte(p.id); else if (e.nativeEvent.actionName.startsWith('slaegt:')) visEgenSlaegt(p.id, e.nativeEvent.actionName.slice(7)); }}
                  onPress={onPress} onLongPress={() => nyMidte(p.id)} style={[styles.bCard, sel ? styles.bCardSelected : styles.bCardIdle]}>
                  <View style={{ flexDirection: 'row', alignItems: 'center', gap: 10 }}>
                    {canAnc ? <Serif size={16} color="#bcae93">‹</Serif> : null}
                    <View style={{ flex: 1, minWidth: 0 }}>
                      <Serif size={16}>{p.name}</Serif>
                      {p.years ? <Mono size={9} color={Colors.inkMuted} style={{ marginTop: 2 }}>{p.years}</Mono> : null}
                    </View>
                    {canDesc ? <Serif size={16} color="#bcae93">›</Serif> : null}
                  </View>
                  {sel ? (
                    <Pressable accessibilityRole="link" onPress={() => router.push(`/person/${p.id}`)} style={styles.bOpenBtn}>
                      <BtnLabel size={11.5} color={Colors.inkOnInverse}>Åbn profil ›</BtnLabel>
                    </Pressable>
                  ) : null}
                  {visCentrer(p.id, focusId, anchorId) ? (
                    <Pressable onPress={() => nyMidte(p.id)} style={styles.bMidteBtn} accessibilityRole="button">
                      <BtnLabel size={11.5} color={Colors.bordeaux}>⌖ Centrér</BtnLabel>
                    </Pressable>
                  ) : null}
                  {egne.map((s) => (
                    <Pressable key={s.slug} accessibilityRole="link" onPress={() => visEgenSlaegt(p.id, s.slug)} style={styles.bMidteBtn}>
                      <BtnLabel size={11.5} color={Colors.bordeaux}>{s.tekst} ›</BtnLabel>
                    </Pressable>
                  ))}
                </Pressable>
              );
            })}
            {col.unconnectedChildren && col.unconnectedChildren.length > 0 ? (
              <View style={{ marginTop: 4, paddingTop: 8, borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: Border.light }}>
                <Mono size={8} color={Colors.inkMuted} style={{ letterSpacing: 8 * 0.08, textTransform: 'uppercase', marginBottom: 6 }}>Uforbundne — placeret efter slægtled, ikke forældreskab</Mono>
                {col.unconnectedChildren.map((group) => (
                  <View key={group.grade} style={{ gap: 8, marginBottom: 6 }}>
                    <Mono size={9} color={Colors.inkMuted} style={{ lineHeight: 12 }}>{group.note}</Mono>
                    {group.people.map(({ person, kilde }) => (
                      <Pressable key={person.id} accessibilityRole="button" onPress={() => setFocus(person.id, undefined, { noter: false })} style={styles.bCardFallback}>
                        <View style={{ flexDirection: 'row', alignItems: 'center', gap: 10 }}>
                          <View style={{ flex: 1, minWidth: 0 }}>
                            <Serif size={15}>{person.name}</Serif>
                            {person.years ? <Mono size={8.5} color={Colors.inkMuted} style={{ marginTop: 1 }}>{person.years}</Mono> : null}
                            {kilde ? <Mono size={7.5} color={Colors.inkMuted} style={{ marginTop: 2 }}>Kilde: {kilde}</Mono> : null}
                          </View>
                        </View>
                      </Pressable>
                    ))}
                  </View>
                ))}
              </View>
            ) : null}
            </ScrollView>
          </View>
        ))}
      </ScrollView>
    </View>
  );
}

// ── Variant C · Spor (gestus-snap) ───────────────────────────────────────────
const FRAME_H = 118; // fokusrammens højde; rammen er centreret om fokusMidte
const FRAME_NUDGE_X = 0.5; // skubber fokus-ramme en anelse mod højre (afbalancerer venstre/højre margin)
const SPINE_COLOR = 'rgba(34,31,26,0.13)';
const GAP_V = STEPY - CARD_H; // tomt lodret mellemrum under et (top-justeret) kort = rygrad-segment-højde
// Den røde vej og vejteksten toner ud, mens en række trækkes vandret: fokus skifter først, når rækken falder til ro,
// og indtil da ville stregen pege ud fra det forrige kort (projektejeren 17/12).
const VEJ_UD_MS = 120;
const VEJ_IND_MS = 200;
const VEJ_EFTER_SLIP_MS = 350; // forælderrækken: siden glider på plads efter slip
const VEJ_UDEN_MOMENTUM_MS = 400; // slip uden fart giver intet momentum-slut
const SPORSKIFT_VENT_MS = 500; // efter linjeskift: ventetid på et sent slut-event fra et rul, der var i gang
const PAA_PLADS = 2; // pt: et slut-offset så tæt på sit mål skal ikke rettes ind

function VariantC({ model, visForfar, daekket = 0 }: {
  model: Model;
  visForfar: boolean;
  /** Hvor mange pt i bunden af gitteret den svævende skifter dækker. */
  daekket?: number;
}) {
  const router = useRouter();
  const snapPath = useStore((s) => s.snapPath);
  const snapDepth = useStore((s) => s.snapDepth);
  const meId = useStore(selectMeId);
  const foraeldreValg = useStore((s) => s.foraeldreValg);
  const sporLinje = useStore((s) => s.sporLinje);
  const aktivtTrae = useStore((s) => s.aktivtTrae);

  const [vejSkjult, setVejSkjult] = useState(false);
  const vejStil = useAnimatedStyle(
    () => ({ opacity: withTiming(vejSkjult ? 0 : 1, { duration: vejSkjult ? VEJ_UD_MS : VEJ_IND_MS }) }),
    [vejSkjult],
  );
  const visTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const stopVisTimer = () => { if (visTimer.current) { clearTimeout(visTimer.current); visTimer.current = null; } };
  const skjulVej = () => { stopVisTimer(); setVejSkjult(true); };
  const visVej = (efter: number) => {
    stopVisTimer();
    visTimer.current = setTimeout(() => { visTimer.current = null; setVejSkjult(false); }, efter);
  };
  useEffect(() => stopVisTimer, []);
  const foraelderTraek = (s: 'vandret' | 'slip') => (s === 'vandret' ? skjulVej() : visVej(VEJ_EFTER_SLIP_MS));
  // Pille og rød streg bæres af den samme vej (vejTilMig/vejRute). Den sidste vej huskes, så en efterprøvet restvej
  // beholdes; en vej fra et andet meId, et andet kantsæt eller et andet træ vises aldrig.
  const sidsteVej = useRef<{ vej: Vej; meId: string; indexes: Model['indexes']; trae: TraeNoegle } | null>(null);
  const { way, rute }: { way: VejVisning | null; rute: VejRute | null } = useMemo(() => {
    if (!meId) return { way: null, rute: null };
    const t = { snapPath, snapDepth, foraeldreValg, sporLinje };
    const husk = sidsteVej.current;
    const gyldigHusk = husk && husk.meId === meId && husk.indexes === model.indexes && husk.trae === aktivtTrae;
    const rest: Restvej | null = gyldigHusk ? restFra(husk.vej, t) : null;
    const visning = vejTilMig(model, t, meId, rest ?? undefined);
    sidsteVej.current = visning.status === 'vej'
      ? { vej: visning.vej, meId, indexes: model.indexes, trae: aktivtTrae } : null;
    return { way: visning, rute: visning.status === 'vej' ? vejRute(model, t, visning.vej) : null };
  }, [meId, model, snapPath, snapDepth, foraeldreValg, sporLinje, aktivtTrae]);
  const moveSnapGen = useStore((s) => s.moveSnapGen);
  const moveSnapSib = useStore((s) => s.moveSnapSib);
  const vaelgForaelder = useStore((s) => s.vaelgForaelder);
  const setSporLinje = useStore((s) => s.setSporLinje);
  // Stiversionen tælles op ved hver ny sti eller dybde; synk og fokusflytning efter et skift hænger på den.
  const stiTaeller = useRef({ snapPath, snapDepth, version: 0 });
  if (stiTaeller.current.snapPath !== snapPath || stiTaeller.current.snapDepth !== snapDepth) {
    stiTaeller.current = { snapPath, snapDepth, version: stiTaeller.current.version + 1 };
  }
  const stiVersion = stiTaeller.current.version;

  // Hver generation (depth d) = en vandret snap-ScrollView med ALLE søskende; den valgte
  // centreres. d=0 er kun roden. Rækkefølgen er bogens (boernIBogensOrden); først i bogen = indeks 0.
  const rows = useMemo(() => {
    const out: { d: number; sibIds: string[]; selIndex: number }[] = [];
    for (let d = 0; d < snapPath.length; d++) {
      const sibIds = d === 0 ? [snapPath[0]] : boernIBogensOrden(model, snapPath[d - 1]).map((p) => p.id);
      const selIndex = Math.max(0, sibIds.indexOf(snapPath[d]));
      out.push({ d, sibIds, selIndex });
    }
    return out;
  }, [model, snapPath]);
  // Forælderrækken er én instans pr. træ, så den overlever forældreskift, søskendeskift og dybdeskift (offset, træk,
  // fokus; React flytter den nøglede række); de øvrige rækker identificeres af den forælder, de viser børn af.
  const raekkeNoegle = (d: number) => d === snapDepth - 1
    ? `foraeldre:${aktivtTrae}`
    : `${d}:${snapPath[d - 1] ?? 'rod'}`;

  // Rød streg som faldlinje ud fra forælder→barn-kanterne (vejRute), ikke gestusserne. Lodret langs sporet; hvor
  // vejen går til et andet barn end sporets, går stregen fra forælderen over rækken og ned i det barn; kræver den en
  // anden forælder, drejer den mod hendes side (skift).
  const redV = useMemo(() => new Set(rute?.lodret ?? []), [rute]);

  // Native nested snap-scroll: lodret ScrollView = generationer (snap pr. STEPY), hver række =
  // horisontal ScrollView med søskende (snap pr. HSTEP). Centrering bages ind i padding, så
  // contentOffset = indeks*pitch lander kortet i fokusMidte. onMomentumScrollEnd → opdater store.
  const [size, setSize] = useState({ w: 0, h: 0 });
  const hRefs = useRef<Record<number, ScrollViewInstance | null>>({});
  const vRef = useRef<ScrollViewInstance | null>(null);
  const glidX = useRef<number | null>(null); // x et søskendetryk lige har sendt fokusrækken til (animeret)
  // iOS kan anvende contentOffset, før rækkerne er lagt ud, og klemme startpositionen til et for kort indhold
  // (rammen sad et halvt trin over fokuskortet). Når indholdet har sin endelige højde, rettes positionen.
  const retLodret = () => vRef.current?.scrollTo({ x: 0, y: useStore.getState().snapDepth * STEPY, animated: false });
  // Fokuskortet står lavere end midten (fokusMidte); kortet er topjusteret i sin række. Skifteren dækker
  // gitterets nederste `daekket` pt: midten regnes af den synlige del, og bundluften får det dækkede stykke
  // oveni, så sidste række kan rulles fri af skifteren.
  const synligH = Math.max(0, size.h - daekket);
  const luft = lodretLuft(synligH);
  const vPad = Math.max(0, luft.top);
  const vBund = Math.max(0, luft.bund) + daekket;
  const midte = fokusMidte(synligH);
  const hPad = Math.max(0, size.w / 2 - CARD_W / 2);
  const haptic = () => Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => {});

  // Efter et linjeskift kan et rul, der var i gang, stadig melde sig færdigt mod det nye spor. Slut-events skifter derfor
  // ikke fokus, men retter kun gitteret ind, før læseren selv trækker igen, og senest efter SPORSKIFT_VENT_MS
  // (skærmlæseren ruller uden træk).
  const sporSkift = useRef({ linje: sporLinje, afventer: false });
  if (sporSkift.current.linje !== sporLinje) sporSkift.current = { linje: sporLinje, afventer: true };
  useEffect(() => {
    if (!sporSkift.current.afventer) return;
    const timer = setTimeout(() => { sporSkift.current.afventer = false; }, SPORSKIFT_VENT_MS);
    return () => clearTimeout(timer);
  }, [sporLinje]);
  const nytTraek = () => { sporSkift.current.afventer = false; };

  // Slut-events kan komme sent; de afgøres mod storens tilstand nu, ikke mod den render, der lagde dem ind.
  const onVEnd = (y: number) => {
    const { snapPath: sti, snapDepth: dybde } = useStore.getState();
    // Synken ved skiftet kan være overhalet af et træk, der stadig var i gang: ret ind uden at skifte fokus.
    if (sporSkift.current.afventer) {
      if (Math.abs(y - dybde * STEPY) > PAA_PLADS) retLodret();
      return;
    }
    const d = Math.round(y / STEPY);
    if (d !== dybde && d >= 0 && d < sti.length) { moveSnapGen(d - dybde); haptic(); }
  };
  const onHEnd = (d: number, raekkeForaelder: string | undefined, x: number) => {
    const { snapPath: sti, snapDepth: dybde } = useStore.getState();
    if (d !== dybde || sti[d - 1] !== raekkeForaelder) return; // kun fokus-rækken styrer valget
    const sibIds = d === 0 ? [sti[0]] : boernIBogensOrden(model, sti[d - 1]).map((p) => p.id);
    const selIndex = sibIds.indexOf(sti[d]);
    if (sporSkift.current.afventer) {
      if (selIndex >= 0 && Math.abs(x - selIndex * HSTEP) > PAA_PLADS) hRefs.current[d]?.scrollTo({ x: selIndex * HSTEP, animated: false });
      return;
    }
    const idx = Math.round(x / HSTEP);
    if (selIndex >= 0 && idx !== selIndex && idx >= 0 && idx < sibIds.length) { moveSnapSib(idx - selIndex); haptic(); }
  };
  const tapCard = (d: number, i: number, selIndex: number, id: string) => {
    if (d !== snapDepth) {
      // Et kort i en anden generation: flyt visningen dertil, og vælg personen (R38-32).
      moveSnapGen(d - snapDepth);
      if (i !== selIndex) moveSnapSib(i - selIndex, { aktivt: true });
      haptic();
      return;
    }
    if (i === selIndex) { router.push(`/person/${id}`); return; }
    hRefs.current[d]?.scrollTo({ x: i * HSTEP, animated: true });
    glidX.current = i * HSTEP;
    moveSnapSib(i - selIndex, { aktivt: true }); haptic();
  };

  // Synk efter hvert skift og layout, også når rækkernes antal og højde er uændret (intet onContentSizeChange):
  // lodret til dybden og fokusrækken til fokuspersonen. Forælderrækken synker sig selv.
  // Kun stiversion og layout udløser synken; en ny model med samme sti (fx biografier) gør ikke.
  const raekkerNu = useRef(rows);
  raekkerNu.current = rows;
  useEffect(() => {
    const dybde = useStore.getState().snapDepth;
    vRef.current?.scrollTo({ x: 0, y: dybde * STEPY, animated: false });
    const r = raekkerNu.current[dybde];
    // Et tryk på et søskendekort glider allerede dertil (animeret); en ikke-animeret synk til samme x ville afbryde det.
    const glider = glidX.current;
    glidX.current = null;
    if (r && !(glider !== null && glider === r.selIndex * HSTEP)) hRefs.current[dybde]?.scrollTo({ x: r.selIndex * HSTEP, animated: false });
  }, [stiVersion, size.w, size.h, daekket]);

  // Står stiens øverste person uden forældre og er hun ikke en mand, siges det (intet snaptrin): ved hendes FAR/MOR,
  // når barnet er i fokus, ellers over rækken.
  const oeverst = model.byId[snapPath[0]];
  const note = oeverst && oeverst.koen !== 'mand' && parentsOf(model, oeverst.id).length === 0
    ? (oeverst.koen === 'kvinde' ? 'Hendes forældre er ikke registreret' : 'Forældrene er ikke registreret')
    : null;
  const noteVedEtiket = snapDepth === 1;
  const fokusId = snapPath[snapDepth];
  const vistForaelder = snapDepth > 0 ? snapPath[snapDepth - 1] : null;
  const maalForaelder = way?.status === 'vej' ? way.maalForaelder : null;

  return (
    <View style={{ flex: 1 }}>
      <SporLinjeVaelger valgt={sporLinje} onVaelg={setSporLinje} />
      {/* Bånd over rullefladen med vejbeskrivelsen (højde efter teksten, mindst BAAND_MIN_H). Projektejeren 16/12
          (#714): båndet flyttede op, så den svævende skifter står på træets farve. */}
      <View testID="generationer-baand" style={styles.snapHintBand} pointerEvents="none">
        {meId == null ? (
          <Mono size={8} color={Colors.bordeaux} style={[styles.snapVej, { letterSpacing: 8 * 0.08, textTransform: 'uppercase' }]}>Vælg dig selv i en profil</Mono>
        ) : way?.status === 'fremme' ? (
          <Mono size={visForfar ? Type.label.fontSize : 9} color={Colors.bordeaux} style={[styles.snapVej, { letterSpacing: 9 * 0.08 }]}>
            {visForfar ? '★ Din forfar er her' : '★ Du er her'}
          </Mono>
        ) : way?.status === 'vej' ? (
          <Animated.View testID="generationer-vejtekst" style={vejStil}>
            {/* Kvindelinjens veje gennem fædre bliver lange; én linje, så gitteret ikke hopper. Kun visningen
                afkortes: skærmlæseren får hele teksten. */}
            <Mono size={10} color={Colors.bordeaux} style={styles.snapVej}
              numberOfLines={sporLinje === 'kvinde' ? 1 : undefined}>{`${way.pil} ${way.tekst}`}</Mono>
          </Animated.View>
        ) : null}
      </View>
      <View style={styles.snapContainer} testID="generationer-gitter"
        onLayout={(e) => setSize({ w: e.nativeEvent.layout.width, h: e.nativeEvent.layout.height })}>
        {/* contentOffset gælder kun, når rullefladen oprettes. Den oprettes derfor først, når højden er målt og
            rækkerne kan tegnes; ellers klemmes startpositionen til toppen (stamfaderen) af et tomt indhold. */}
        {size.h > 0 ? (
        <ScrollView
          ref={vRef}
          style={{ flex: 1 }}
          showsVerticalScrollIndicator={false}
          onContentSizeChange={retLodret}
          snapToOffsets={rows.map((_, i) => i * STEPY)}
          decelerationRate="fast"
          contentOffset={{ x: 0, y: snapDepth * STEPY }}
          onScrollBeginDrag={nytTraek}
          onMomentumScrollEnd={(e) => onVEnd(e.nativeEvent.contentOffset.y)}
          contentContainerStyle={{ paddingBottom: vBund }}
        >
          <View style={[styles.snapTopLuft, { height: vPad }]}>
            {note && !noteVedEtiket ? <Mono size={9} color={Colors.inkMuted} style={styles.snapNote}>{note}</Mono> : null}
          </View>
          {rows.map((r) => {
            const isFocusRow = r.d === snapDepth;
            const usikkerKant = (barn: string, foraelder: string = snapPath[r.d]) =>
              !!konfTekst(model.indexes.konfByEdge?.[`${barn}|${foraelder}`]);
            const stiplet = usikkerKant(snapPath[r.d + 1]);
            // Knækker stregen til en søskende i dette mellemrum, tegner den selv sin halvdel ved midten; rygraden er grå.
            const skraaHer = rute?.skraa && rute.skraa.gap === r.d ? rute.skraa : null;
            const roed = redV.has(r.d) && !skraaHer;
            const fortsaetterX = rute?.fortsaetter && rute.fortsaetter.d === r.d
              ? soeskendeMidte(size.w, rute.fortsaetter.idx, r.selIndex) : null;
            return (
              <View key={raekkeNoegle(r.d)} style={{ height: STEPY, justifyContent: 'flex-start' }}>
                {/* Lodret rygrad-segment i mellemrummet UNDER kortet (kortet er top-justeret),
                    kun mellem kort der har en efterfølger → ingen gennemskin, intet dingl.
                    Rødt når det er på ruten til "mig". */}
                {r.d < rows.length - 1 && (
                  <View pointerEvents="none" style={[styles.spineSeg, stiplet && styles.stipletSegment]}>
                    {stiplet && <StipletSporstreg farve={SPINE_COLOR} bredde={1.5} />}
                  </View>
                )}
                {/* Rødt rutesegment oven på den grå rygrad, så det kan tones ud under et træk. */}
                {r.d < rows.length - 1 && roed && (
                  <Animated.View testID={`rute-lodret-${r.d}`} pointerEvents="none"
                    style={[styles.spineSeg, styles.routeSeg, stiplet && styles.stipletSegment, vejStil]}>
                    {stiplet && <StipletSporstreg farve={Colors.bordeaux} bredde={2} />}
                  </Animated.View>
                )}
                {skraaHer && (() => {
                  // Står fokus under forælderen, går vejen op fra sporets barn og knækker midt i mellemrummet (kun den
                  // nederste halvdel er rød); står fokus på forælderen, går den ned fra hende (øverste halvdel).
                  const { midt, slut, synlig, halvdel } = skraaGeometri(size.w, skraaHer.fra, skraaHer.til, snapDepth > r.d);
                  const venstre = Math.min(midt, slut);
                  const stipletRute = usikkerKant(rows[r.d + 1].sibIds[skraaHer.til]);
                  const stipletMidt = halvdel === 'nedre' ? stiplet : stipletRute;
                  return (
                    <Animated.View pointerEvents="none" style={[{ position: 'absolute', left: 0, right: 0, bottom: 0, height: GAP_V }, vejStil]}>
                      <View testID={`rute-skraa-${halvdel}`} style={{ position: 'absolute', left: midt - 1, top: halvdel === 'nedre' ? GAP_V / 2 - 1 : 0, width: 2, height: GAP_V / 2 + 1, backgroundColor: stipletMidt ? 'transparent' : Colors.bordeaux }}>
                        {stipletMidt && <StipletSporstreg farve={Colors.bordeaux} bredde={2} />}
                      </View>
                      <View style={{ position: 'absolute', left: venstre, top: GAP_V / 2 - 1, width: Math.abs(slut - midt), height: 2, backgroundColor: Colors.bordeaux }} />
                      {synlig ? (
                        <View style={{ position: 'absolute', left: slut - 1, top: GAP_V / 2 - 1, width: 2, height: GAP_V / 2 + 1, backgroundColor: stipletRute ? 'transparent' : Colors.bordeaux }}>
                          {stipletRute && <StipletSporstreg farve={Colors.bordeaux} bredde={2} />}
                        </View>
                      ) : (
                        <Mono size={13} color={Colors.bordeaux} style={{ position: 'absolute', top: GAP_V / 2 - 9, left: slut < midt ? slut - 2 : slut - 10 }}>{slut < midt ? '◂' : '▸'}</Mono>
                      )}
                    </Animated.View>
                  );
                })()}
                {rute?.skift && rute.skift.d === r.d && (() => {
                  // Vejen kræver en anden forælder: stregen går op fra fokuskortet i mellemrummet og drejer mod
                  // forælderens side, hvor mærket står ved rækkens kant (Mor-3). Den fravalgte kant er ikke rød.
                  const { side, rolle } = rute.skift;
                  const midt = size.w / 2;
                  const kant = side === 'hoejre' ? size.w - 10 : 10;
                  const mark = rolle.toUpperCase();
                  const stipletSkift = usikkerKant(snapPath[r.d + 1], rute.skift.maalForaelder);
                  return (
                    <Animated.View pointerEvents="none" style={[{ position: 'absolute', left: 0, right: 0, bottom: 0, height: GAP_V }, vejStil]}>
                      <View style={{ position: 'absolute', left: midt - 1, top: GAP_V / 2 - 1, width: 2, height: GAP_V / 2 + 1, backgroundColor: stipletSkift ? 'transparent' : Colors.bordeaux }}>
                        {stipletSkift && <StipletSporstreg farve={Colors.bordeaux} bredde={2} />}
                      </View>
                      <View style={{ position: 'absolute', left: Math.min(midt, kant), top: GAP_V / 2 - 1, width: Math.abs(kant - midt), height: 2, backgroundColor: Colors.bordeaux }} />
                      <Mono size={8} color={Colors.bordeaux}
                        style={{ position: 'absolute', top: GAP_V / 2 - 16, ...(side === 'hoejre' ? { right: 10 } : { left: 10 }), letterSpacing: 8 * 0.08 }}>
                        {side === 'hoejre' ? `${mark} ›` : `‹ ${mark}`}
                      </Mono>
                    </Animated.View>
                  );
                })()}
                {r.d === snapDepth - 1 && vistForaelder ? (
                  <>
                    <ForaelderRaekke model={model} barn={fokusId} vist={vistForaelder} vistRaekke={r.sibIds} bredde={size.w}
                      traeNoegle={aktivtTrae} stiVersion={stiVersion} maalForaelder={maalForaelder} note={noteVedEtiket ? note : null}
                      onTraekStatus={foraelderTraek} onVaelg={(f) => vaelgForaelder(fokusId, f)}
                      onSoeskende={(id) => tapCard(r.d, r.sibIds.indexOf(id), r.selIndex, id)} />
                  </>
                ) : (
                <ScrollView
                  ref={(el) => { hRefs.current[r.d] = el; }}
                  horizontal
                  showsHorizontalScrollIndicator={false}
                  snapToOffsets={r.sibIds.map((_, i) => i * HSTEP)}
                  decelerationRate="fast"
                  scrollEnabled={isFocusRow}
                  contentOffset={{ x: r.selIndex * HSTEP, y: 0 }}
                  onScrollBeginDrag={isFocusRow ? () => { nytTraek(); skjulVej(); } : undefined}
                  onScrollEndDrag={isFocusRow ? () => visVej(VEJ_UDEN_MOMENTUM_MS) : undefined}
                  onMomentumScrollBegin={isFocusRow ? stopVisTimer : undefined}
                  onMomentumScrollEnd={(e) => { onHEnd(r.d, snapPath[r.d - 1], e.nativeEvent.contentOffset.x); if (isFocusRow) visVej(0); }}
                  contentContainerStyle={{ paddingHorizontal: hPad, gap: CARD_GAP }}
                >
                  {/* Søskende-forbindelser: ét kort segment i HVERT mellemrum (kant-til-kant),
                      aldrig bag et kort → ingen gennemskin. Følger kortene ved scroll. */}
                  {r.sibIds.slice(1).map((_, i) => (
                    <View key={`bus-${i}`} pointerEvents="none" style={{ position: 'absolute', top: CARD_H / 2 - 0.75, left: hPad + i * HSTEP + CARD_W, width: CARD_GAP, height: 1.5, backgroundColor: 'rgba(34,31,26,0.13)' }} />
                  ))}
                  {r.sibIds.map((id, i) => {
                    const p = model.byId[id];
                    if (!p) return <View key={id} style={styles.snapSpacer} />;
                    const isSel = isFocusRow && i === r.selIndex;
                    const isMe = id === meId;
                    const titel = traeTitel(model, id);
                    const years = kunAarstal(p);
                    const digMaerke = visForfar ? '★ DIN FORFAR' : '★ DIG';
                    // Halvsøskende i forhold til den viste forælder, beregnet som i core (mulige helsøskende mærkes ikke).
                    const halv = isFocusRow && !isSel && !!vistForaelder && erHalvSoeskende(model, fokusId, id, vistForaelder);
                    return (
                      <Pressable key={id} accessibilityRole="button" accessibilityState={{ selected: isSel }} accessibilityHint={isSel ? 'Åbner profilen' : 'Flytter visningen hertil'} onPress={() => tapCard(r.d, i, r.selIndex, id)}
                        style={[styles.snapCard, isMe && styles.snapCardMe, { opacity: isFocusRow ? (isSel ? 1 : 0.62) : 0.45 }]}>
                        {isMe && (
                          <Mono size={visForfar ? Type.label.fontSize : 7.5} color={Colors.bordeaux}
                            style={{ position: 'absolute', top: 6, right: 9, letterSpacing: 0.8 }}>
                            {digMaerke}
                          </Mono>
                        )}
                        <View style={{ flexDirection: 'row', alignItems: 'center', gap: 9 }}>
                          <View style={{ flex: 1, minWidth: 0 }}>
                            <Serif size={17} style={{ lineHeight: 18 }} numberOfLines={2}>{p.name}</Serif>
                            {years ? <Mono size={9} color={Colors.inkMuted} style={{ marginTop: 2 }}>{years}</Mono> : null}
                            {halv ? <Mono size={8} color={Colors.inkMuted} style={styles.snapHalv}>HALV</Mono> : null}
                          </View>
                        </View>
                        {titel ? <BtnLabel size={10.5} color={Colors.bordeaux} numberOfLines={1} style={{ marginTop: 7, fontFamily: Fonts.sansMedium }}>{titel}</BtnLabel> : null}
                      </Pressable>
                    );
                  })}
                </ScrollView>
                )}
                {/* Vejen fortsætter ned fra søskendekortet uden for de viste rækker: en rød stump ud af kortets bund og
                    en pil, så stregen hænger sammen med knækket over kortet. */}
                {fortsaetterX != null && (
                  <Animated.View testID="rute-fortsaetter" pointerEvents="none" style={[{ position: 'absolute', left: fortsaetterX - CARD_W / 2, top: CARD_H, width: CARD_W, alignItems: 'center' }, vejStil]}>
                    <View style={{ width: 2, height: GAP_V / 2, backgroundColor: Colors.bordeaux }} />
                    <Mono size={13} color={Colors.bordeaux} style={{ marginTop: -6, lineHeight: 15 }}>▾</Mono>
                  </Animated.View>
                )}
              </View>
            );
          })}
        </ScrollView>
        ) : null}
        {/* Fokusramme om fokuskortet */}
        <View testID="generationer-ramme" style={[styles.snapFrame, { top: midte - FRAME_H / 2 }]} pointerEvents="none" />
      </View>
    </View>
  );
}

function StipletSporstreg({ farve, bredde }: { farve: string; bredde: number }) {
  return (
    <Svg width="100%" height="100%">
      <Line x1="50%" x2="50%" y1={0} y2="100%" stroke={farve} strokeWidth={bredde} strokeDasharray={[4, 3]} />
    </Svg>
  );
}

// ── Delte små komponenter ────────────────────────────────────────────────────

function fokuserKort(kort: ViewInstance | null) {
  const tag = kort && findNodeHandle(kort);
  if (tag != null) AccessibilityInfo.setAccessibilityFocus(tag);
}

function LinjeChip({ label, active, onPress }: { label: string; active: boolean; onPress: () => void }) {
  return (
    <Pressable accessibilityRole="button" accessibilityState={{ selected: active }} onPress={onPress} style={[styles.linjeChip, active ? styles.linjeChipActive : styles.linjeChipIdle]}>
      <BtnLabel size={12} color={active ? Colors.inkOnInverse : Colors.inkMuted}>{label}</BtnLabel>
    </Pressable>
  );
}

function CenterKicker({ text, style }: { text: string; style?: object }) {
  return <Kicker size={9.5} color={Colors.inkMuted} style={[{ textAlign: 'center', letterSpacing: 9.5 * 0.14 }, style]}>{text}</Kicker>;
}

function Connector({ height, style }: { height: number; style?: object }) {
  return <View style={[styles.connector, { height }, style]} />;
}

// Bedsteforældre over forældrene: én kolonne pr. forælder (samme rækkefølge som forældrene) med forælderens egne
// forældre og rollen set fra barnebarnet.
function bedsteforaeldre(model: Model, foraeldre: { person: ModelPerson; rolle: 'Far' | 'Mor' | 'Forælder' }[]) {
  return foraeldre.map((f) => {
    const side = f.rolle === 'Far' ? 'Far' : f.rolle === 'Mor' ? 'Mor' : null;
    return parentsOf(model, f.person.id).map((b) => {
      const led = b.koen === 'mand' ? 'far' : b.koen === 'kvinde' ? 'mor' : 'forælder';
      return { person: b, rolle: side ? `${side}${led}` : `Bedste${led}` };
    });
  });
}

function SiblingCard({ person, childCount, kunI, kunIFejl, titel, halv, konf, selected, onFocus, onOpen, onLayout, fokusMaalRef }: {
  person: ModelPerson; childCount: number; kunI?: string; kunIFejl?: boolean; titel: string | null;
  halv?: boolean; konf?: string; selected: boolean; onFocus: () => void; onOpen: () => void;
  onLayout?: (layout: LayoutRectangle) => void; fokusMaalRef?: Ref<ViewInstance>;
}) {
  return (
    <Pressable onPress={onFocus} accessible={!selected} accessibilityRole={selected ? undefined : 'button'}
      onLayout={onLayout ? (e) => onLayout(e.nativeEvent.layout) : undefined} style={[styles.sibCard, selected ? styles.sibCardSelected : styles.sibCardIdle]}>
      {/* Kortet i fokus er selv knappen til profilen, som personkortene på forsiden; »›« viser, at et tryk nu åbner
          profilen i stedet for at skifte fokus (#718). For VoiceOver er det indre View knappen, fordi det også er målet,
          når fokus flyttes ved søskendeskift. */}
      <View ref={fokusMaalRef} accessible={selected}
        accessibilityRole={selected ? 'button' : undefined} accessibilityHint={selected ? 'Åbner profilen' : undefined}
        onAccessibilityTap={selected ? onOpen : undefined}>
        {selected ? <Mono size={8} color={Colors.bordeaux} style={{ alignSelf: 'flex-end', letterSpacing: 0.8 }}>I FOKUS</Mono> : null}
        <Serif size={23} style={{ marginTop: selected ? 2 : 14, lineHeight: 24 }}>{person.name}</Serif>
        {person.years ? <Mono size={10.5} color={Colors.inkMuted} style={{ marginTop: 4 }}>{person.years}</Mono> : null}
        {titel ? <BtnLabel size={12} color={Colors.bordeaux} style={{ marginTop: 6, fontFamily: Fonts.sansMedium }}>{titel}</BtnLabel> : null}
        {kunI ? <Mono size={9} color={kunIFejl ? Colors.danger : Colors.goldInk} style={{ marginTop: 6, letterSpacing: 0.6, textTransform: 'uppercase' }}>{kunI}</Mono> : null}
        {halv ? <Mono size={9} color={Colors.inkMuted} style={{ marginTop: 6, letterSpacing: 0.6, textTransform: 'uppercase' }}>halvsøskende</Mono> : null}
        {konf ? <Mono size={9} color={Colors.danger} style={{ marginTop: 6, letterSpacing: 0.6, textTransform: 'uppercase' }}>{konf}</Mono> : null}
        {childCount ? <Mono size={11} color={Colors.inkMuted} style={{ marginTop: 8 }}>↓ {childCount} {childCount === 1 ? 'barn' : 'børn'}</Mono> : null}
      </View>
      {/* »›« ligger oven på kortets nederste højre hjørne, så den ikke tager bredde fra navnet; kortets nederste linjer
          (år, titel, »↓ n børn«) er korte. */}
      {selected ? (
        <Serif testID="fokus-aabn-profil" size={26} color={Colors.bordeaux} accessibilityElementsHidden
          importantForAccessibility="no-hide-descendants" style={styles.fokusPil}>›</Serif>
      ) : null}
    </Pressable>
  );
}

const styles = StyleSheet.create({
  // Skifteren svæver over træet med sin egen skygge; beholderen har ingen baggrund.
  bundKontroller: { position: 'absolute', left: 0, right: 0, bottom: 0 },
  lagFlade: { flex: 1 },
  foerValg: { marginHorizontal: Space[4], marginTop: Space[3] },
  tomTilstand: { flex: 1, paddingTop: Space[3] },
  ditVenter: { flex: 1, alignItems: 'center', justifyContent: 'center', paddingHorizontal: Space[4], gap: Space[2] },
  vandretRaekke: { marginHorizontal: -Space[4], minHeight: NavigationSize.pressTarget },
  soeskendePosition: { textAlign: 'center', marginBottom: Space[2] },
  linjeRow: { gap: Space[2], paddingHorizontal: Space[4], paddingBottom: Space[2] },
  linjeChip: {
    minHeight: NavigationSize.pressTarget, justifyContent: 'center', paddingHorizontal: Space[3],
    borderRadius: Radius.chip, borderWidth: StyleSheet.hairlineWidth,
  },
  linjeChipActive: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  linjeChipIdle: { backgroundColor: Colors.surfaceSunken, borderColor: Border.light },
  connector: { width: 1, backgroundColor: 'rgba(34,31,26,0.22)', alignSelf: 'center', marginVertical: 5 },
  bedsteKolonne: { gap: 6 },
  bedsteKort: { minHeight: NavigationSize.pressTarget, flexDirection: 'row', alignItems: 'center', gap: 8, backgroundColor: Colors.surfaceSunken, borderWidth: StyleSheet.hairlineWidth, borderColor: 'rgba(34,31,26,0.07)', borderRadius: 14, paddingVertical: 7, paddingHorizontal: 12, opacity: 0.78 },
  foraelderParRaekke: { flexDirection: 'row', justifyContent: 'center', gap: 10 },
  foraelderRaekkeOmbrudt: { flexDirection: 'row', flexWrap: 'wrap', justifyContent: 'center', gap: 10 },
  foraelderHalvdel: { flex: 1 },
  kortUsikker: { borderWidth: 1.5, borderStyle: 'dashed', borderColor: Colors.danger },
  parentMangler: { justifyContent: 'center', borderWidth: 1, borderStyle: 'dashed', borderColor: Border.medium, borderRadius: 14, paddingVertical: 11, paddingHorizontal: 14 },
  parentCard: { maxWidth: '100%', flexDirection: 'row', alignItems: 'center', gap: 12, backgroundColor: Colors.surfaceRaised, borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light, borderRadius: 14, paddingVertical: 11, paddingLeft: 12, paddingRight: 16, ...Shadow.card },
  sibCard: { width: 178, borderRadius: 16, paddingVertical: 16, paddingHorizontal: 15, borderWidth: 1.5 },
  sibCardIdle: { backgroundColor: Colors.surfaceRaised, borderColor: Border.light, ...Shadow.card },
  fokusPil: { position: 'absolute', right: 14, bottom: 8 },
  sibCardSelected: { backgroundColor: Colors.surfaceRaised, borderColor: Colors.bordeaux, ...Shadow.cardSelected },
  childCard: { width: 138, backgroundColor: Colors.surfaceRaised, borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light, borderRadius: 13, padding: 13, ...Shadow.card },
  // Variant B
  bLinjeBaand: {
    marginHorizontal: 16, marginBottom: 8, paddingHorizontal: 12, paddingVertical: 6,
    backgroundColor: Colors.surfaceRaised, borderRadius: 8,
    borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light,
  },
  bKolonneEtiket: { paddingBottom: 2, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.light },
  bEtiketVersaler: { textTransform: 'uppercase' },
  bCard: { borderRadius: 12, padding: 12, borderWidth: 1.5 },
  bCardIdle: { backgroundColor: Colors.surfaceRaised, borderColor: Border.light, ...Shadow.card },
  bCardSelected: { backgroundColor: Colors.surfaceRaised, borderColor: Colors.bordeaux, ...Shadow.cardSelected },
  // Fallback-ring (ubevist generations-nabo): dæmpet gul kant+baggrund, adskiller sig klart fra
  // bevist parentsOf-kæde (bCardIdle/bCardSelected) — spejler web (Folgesvend.tsx §Kolonner).
  bCardFallback: { borderRadius: 12, padding: 12, borderWidth: 1.5, borderStyle: 'dashed', borderColor: Colors.gold, backgroundColor: '#faf1dc' },
  bMidteBtn: {
    marginTop: 6, alignSelf: 'flex-start', paddingVertical: 4, justifyContent: 'center',
    minHeight: NavigationSize.pressTarget, minWidth: NavigationSize.pressTarget,
  },
  bOpenBtn: {
    marginTop: 10, backgroundColor: Colors.bordeaux, borderRadius: 8, paddingVertical: 7,
    alignItems: 'center', justifyContent: 'center', minHeight: NavigationSize.pressTarget,
  },
  // Variant C
  snapContainer: { flex: 1, overflow: 'hidden', backgroundColor: Colors.surfaceGround },
  spineSeg: { position: 'absolute', left: '50%', marginLeft: -0.75, bottom: 0, width: 1.5, height: GAP_V, backgroundColor: SPINE_COLOR },
  routeSeg: { width: 2, marginLeft: -1, backgroundColor: Colors.bordeaux }, // rød rute-tråd-segment
  stipletSegment: { backgroundColor: 'transparent' },
  snapSpacer: { width: CARD_W, height: CARD_H },
  snapCard: { width: CARD_W, height: CARD_H, backgroundColor: Colors.surfaceRaised, borderWidth: 1.5, borderColor: Border.medium, borderRadius: 15, paddingHorizontal: 14, justifyContent: 'center', ...Shadow.card },
  snapCardMe: { borderColor: Colors.bordeaux, borderWidth: 2 }, // mig-kortet: rød ring
  // top sættes fra fokusMidte (kortets midte).
  snapFrame: { position: 'absolute', left: '50%', width: 166, height: FRAME_H, marginLeft: -83 + FRAME_NUDGE_X, borderWidth: 1.5, borderColor: Colors.bordeaux, borderRadius: 18 },
  snapTopLuft: { paddingHorizontal: Space[4], justifyContent: 'flex-end', alignItems: 'center' },
  snapNote: { marginBottom: NOTE_BUND, textAlign: 'center', letterSpacing: 9 * 0.04 },
  snapHalv: { marginTop: 3, letterSpacing: 0.8 },
  snapHintBand: { minHeight: BAAND_MIN_H, justifyContent: 'center', paddingVertical: 4, backgroundColor: Colors.surfaceGround },
  snapVej: { textAlign: 'center' },
});
