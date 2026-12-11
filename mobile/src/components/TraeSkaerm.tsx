// Stamtræ (README §5.2) — tre varianter + §9.2 linje-hop.
//  A · Fokus     — lodret kort-fokus (bedsteforældre→begge forældre→søskende→børn); søskende og børn i Aarbogens
//                  rækkefølge med »Kun i …«-mærket (paritetsplanens batch 6).
//  B · Kolonner  — vandret-scrollende drill-down kolonner, én pr. generation.
//  C · Spor      — fuldskærms native snap-scroll-spor (lodret=generation, vandret=søskende;
//                  flydende momentum + snap til midte; haptik pr. landing).
import * as Haptics from 'expo-haptics';
import { useFocusEffect, useRouter } from 'expo-router';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Pressable, ScrollView, StyleSheet, View, type LayoutRectangle } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { DitSlaegtsfelt, DitSlaegtsvej } from '@/components/DitSlaegtsvej';
import { DitStamtraeStart } from '@/components/DitStamtraeStart';
import { LoadGate } from '@/components/LoadGate';
import { TabTopBar } from '@/components/TabTopBar';
import { TopBar } from '@/components/TopBar';
import { BtnLabel, Kicker, Mono, Serif } from '@/components/Typography';
import { buildBidirectionalColumns, byggFokusRaekker, kanoniskeLinjerPrPerson, kunIAeldreTekst, synligeLinjer, traeTitel, visCentrer } from '@daa/core';
import { PersonPicker } from '@/components/PersonPicker';
import { fokusRulY, naboSoeskende } from '@/data/fokusRul';
import { hjemEtiket, hjemMaal, traeSlot } from '@/data/hjem';
import { gaaTilForslag } from '@/data/gaaTilForslag';
import { useDitSlaegtsvej } from '@/data/ditStamtrae';
import { boernIBogensOrden, childrenOf, parentsOf, sporLinje, sporRute, treeFocusA, wayToMe, type WayStep } from '@/data/selectors';
import type { Model, ModelPerson } from '@/data/types';
import { selectMeId, useStore, type TraeNoegle } from '@/store/useStore';
import { Border, Colors, Fonts, NavigationSize, Radius, Shadow, Space, Type } from '@/theme/tokens';

// Den synlige træskærm aktiverer sin plads i storen. Et fokus fra adressen
// anvendes igen ved ny model, men ikke når man kommer tilbage fra en personside.
export function TraeSkaerm({ trae, fokus, onVaelgTil }:
  | { trae: 'dit'; fokus?: never; onVaelgTil: (id: string | null) => void }
  | { trae: 'slaegt'; fokus?: string; onVaelgTil?: never }
) {
  const loadEpoch = useStore((s) => s.loadEpoch);
  const anvendt = useRef<{ id: string; loadEpoch: number } | null>(null);
  useFocusEffect(useCallback(() => {
    const state = useStore.getState();
    state.aktiverTrae(trae);
    if (!fokus || typeof fokus !== 'string') {
      anvendt.current = null;
      return;
    }
    const id = state.canonicalId(fokus);
    if (!state.model?.byId[id] || (anvendt.current?.loadEpoch === loadEpoch && anvendt.current.id === id)) return;
    anvendt.current = { id, loadEpoch };
    state.setFocus(id);
  }, [trae, fokus, loadEpoch]));
  const insets = useSafeAreaInsets();
  const erAktiv = useStore((s) => s.aktivtTrae === trae);
  const model = useStore((s) => s.model);
  const visning = useStore((s) => s.visning);
  const setVisning = useStore((s) => s.setVisning);
  const activeLinje = useStore((s) => s.activeLinje);
  const pickLinje = useStore((s) => s.pickLinje);
  const clearLinje = useStore((s) => s.clearLinje);

  // Én chip pr. kanonisk linje på tværs af udgaver (6e): 1939 »IV« og 2018-20 »V« for samme linje er én chip, og en
  // teknisk nøgle er aldrig en chip. Opslaget person → linjer bruger samme nøglerum.
  const linjeList = useMemo(() => synligeLinjer(model?.lineage?.list ?? []), [model]);
  const linjeByPerson = useMemo(() => kanoniskeLinjerPrPerson(model?.lineage), [model]);

  const rootId = useStore((s) => s.rootId);
  const meId = useStore(selectMeId);
  const meRolle = useStore((s) => s.meRolle);
  const offlineMedGemtValg = useStore((s) => s.source !== 'live' && s.harGemtMe);
  const startId = useStore((s) => trae === 'dit' ? s.ditStartId ?? selectMeId(s) : s.focusId);
  const setDitStart = useStore((s) => s.setDitStart);
  const tilId = useStore((s) => trae === 'dit' ? s.ditTilId : null);
  const senestSet = useStore((s) => s.senestSet);
  const setFocus = useStore((s) => s.setFocus);
  const [gaaTilAaben, setGaaTilAaben] = useState(false);
  const fokusId = useStore((s) => traeSlot(s, trae).focusId);
  const fokusperson = fokusId ? model?.byId[fokusId] : undefined;
  const startperson = startId ? model?.byId[startId] : undefined;
  const foersteGang = trae === 'dit' && !offlineMedGemtValg && !(meId && model?.byId[meId]);
  const vej = useDitSlaegtsvej(foersteGang ? null : startId, tilId);
  const startEtiket = startId === meId ? (meRolle === 'forfar' ? 'Din forfar' : 'Dig') : 'Startperson';
  const selvSvar = startEtiket === 'Dig' ? 'Det er dig selv'
    : startEtiket === 'Din forfar' ? 'Det er din forfar' : 'Det er startpersonen';
  const forslag = useMemo(() => model
    ? gaaTilForslag(model, { meId, meRolle, trae, rootId, senestSet })
    : [], [model, meId, meRolle, trae, rootId, senestSet]);
  const [fraAaben, setFraAaben] = useState(false);
  const [feltH, setFeltH] = useState<number | null>(null);
  const visSammenligning = trae === 'dit' && erAktiv && (visning === 'familie' || !!vej) && !!startperson;

  const aabnGaaTil = () => setGaaTilAaben(true);
  const kontroller = trae === 'slaegt' && model && (
    <View style={styles.controls}>
      {startperson ? (
        <View style={styles.startFra}>
          <Mono color={Colors.goldInk} style={styles.viser}>Viser</Mono>
          <Serif size={Type.body.fontSize} numberOfLines={1} style={{ flex: 1 }}>{startperson.name}</Serif>
          <Pressable onPress={aabnGaaTil} style={styles.skift} accessibilityRole="button" accessibilityLabel="Skift person i fokus">
            <BtnLabel color={Colors.bordeaux}>Skift ▾</BtnLabel>
          </Pressable>
        </View>
      ) : null}
      {linjeList.length ? (
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.linjeRow}>
          <LinjeChip label="Hele slægten" active={!activeLinje} onPress={() => clearLinje()} />
          {linjeList.map((l) => (
            <LinjeChip key={l.linje} label={l.navn ?? `Linje ${l.linje}`} active={activeLinje === l.linje} onPress={() => pickLinje(l.linje, l.headId)} />
          ))}
        </ScrollView>
      ) : null}
    </View>
  );
  const header = trae === 'dit' ? (
    <TabTopBar title="Dit stamtræ" subtitle={!foersteGang && (fokusperson ? (
      <Pressable onPress={aabnGaaTil} accessibilityRole="button" accessibilityLabel={`Gå til person. Viser ${fokusperson.name}`} style={styles.ditStartFra}>
        <Mono numberOfLines={1} style={styles.startnavn}>{fokusperson.name}</Mono>
        <Mono>▾</Mono>
      </Pressable>
    ) : model && (
      <Pressable onPress={aabnGaaTil} accessibilityRole="button" style={styles.ditStartFra}>
        <Mono>Gå til person ▾</Mono>
      </Pressable>
    ))} />
  ) : (
    <TopBar title="Slægtens stamtræ">{kontroller}</TopBar>
  );

  return (
    <LoadGate header={header}>
      {foersteGang ? <DitStamtraeStart /> : (
        <View style={{ flex: 1 }}>
          <PersonPicker visible={gaaTilAaben} title={trae === 'dit' ? 'Gå til person' : 'Start fra'} forslag={forslag}
            onClose={() => setGaaTilAaben(false)}
            onPick={(id) => { setFocus(id, trae); setGaaTilAaben(false); }} />
          {trae === 'dit' && (
            <PersonPicker visible={fraAaben} title="Start fra" forslag={forslag}
              onClose={() => setFraAaben(false)}
              onPick={(id) => { setDitStart(id); setFraAaben(false); }} />
          )}

          {/* Den skjulte træskærm tegner ikke det andet træs tilstand. */}
          {!model || !erAktiv ? null : vej ? (
            <DitSlaegtsvej svar={vej.til.id === startId ? selvSvar : vej.svar} trin={vej.trin} startEtiket={startEtiket} feltH={feltH ?? 0} />
          ) : (
            <>
              {visning !== 'familie' && <TraeKnap label="‹ Fokus" onPress={() => setVisning('familie')} />}
              {visning === 'slaegtled' ? <VariantB model={model} insets={insets} /> :
                visning === 'generationer' ? (
                  <VariantC model={model} activeLinje={activeLinje} linjeByPerson={linjeByPerson}
                    linjeNavn={model.lineage?.navn ?? {}} visForfar={trae === 'dit' && meRolle === 'forfar'} />
                ) :
                  <VariantA key={fokusId} trae={trae} model={model} insets={insets} feltH={visSammenligning ? feltH : 0} />}
            </>
          )}
          {visSammenligning && (
            <View style={styles.sammenligning} onLayout={(e) => setFeltH(e.nativeEvent.layout.height)}>
              <DitSlaegtsfelt navn={vej?.til.name} onPick={onVaelgTil}
                fraNavn={startperson.name} onVaelgFra={() => setFraAaben(true)} />
            </View>
          )}
        </View>
      )}
    </LoadGate>
  );
}

// ── Variant A · Fokus ────────────────────────────────────────────────────────
function VariantA({ trae, model, insets, feltH }: {
  trae: TraeNoegle; model: Model; insets: { bottom: number }; feltH: number | null;
}) {
  const router = useRouter();
  const focusId = useStore((s) => s.focusId);
  const setFocus = useStore((s) => s.setFocus);
  const setVisning = useStore((s) => s.setVisning);
  const gaaHjem = useStore((s) => s.gaaHjem);
  const hjem = useStore((s) => hjemMaal(s, trae));
  const meRolle = useStore((s) => s.meRolle);
  const hjemMangler = useStore((s) => s.source !== 'live' && s.harGemtMe);
  const offlineHjem = trae === 'dit' && hjemMangler && (!hjem || !model.byId[hjem]);
  const visHjem = trae === 'dit' && (offlineHjem || (!!hjem && hjem !== focusId));
  const view = useMemo(() => (focusId ? treeFocusA(model, focusId) : null), [model, focusId]);
  const fam = useMemo(() => (view?.focus ? byggFokusRaekker(model, view.focus.id) : null), [model, view]);
  const bedste = useMemo(() => (fam ? bedsteforaeldre(model, fam.foraeldre) : []), [model, fam]);
  // VariantA får en ny nøgle ved fokusskift, så målene altid kommer fra den nye persons layout.
  const yderRef = useRef<ScrollView>(null);
  const raekkeRef = useRef<ScrollView>(null);
  const [viewportH, setViewportH] = useState(0);
  const [indholdH, setIndholdH] = useState(0);
  const [foraeldreY, setForaeldreY] = useState<number | null>(null);
  const [generationY, setGenerationY] = useState<number | null>(null);
  const [raekkeBredde, setRaekkeBredde] = useState(0);
  const [fokuskort, setFokuskort] = useState<LayoutRectangle | null>(null);
  const sidsteRulY = useRef<number | null>(null);
  const visForaeldre = !!(fam?.foraeldre.length || fam?.manglendeForaelder);
  const rulY = viewportH > 0 && feltH !== null && generationY !== null && fokuskort
    && (!visForaeldre || foraeldreY !== null)
    ? fokusRulY({ foraeldreY, generationY, fokusBund: generationY + fokuskort.y + fokuskort.height, viewportH, feltH })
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

  if (!view?.focus) {
    return <View style={{ padding: 24 }}><Kicker color={Colors.inkMuted}>Vælg en person med »Gå til person«.</Kicker></View>;
  }
  const { forrige, naeste } = naboSoeskende(fam?.soeskende.map(({ person }) => person.id) ?? [], view.focus.id);
  return (
    <ScrollView ref={yderRef} style={{ flex: 1 }}
      onLayout={(e) => setViewportH(e.nativeEvent.layout.height)}
      onContentSizeChange={(_bredde, hoejde) => setIndholdH(hoejde)}
      contentContainerStyle={{
        paddingHorizontal: 16, paddingTop: 8, paddingBottom: insets.bottom + 80 + (feltH ?? 0),
        // Korte træer skal også kunne rulle forbi bedsteforældrene.
        minHeight: Math.ceil(viewportH + (rulY ?? 0)),
      }}>
      <CenterKicker text="Aner" style={{ marginTop: 6, marginBottom: 2 }} />
      {/* Bedsteforældre: én pille pr. kendt forælder til hver forælder (farfar/farmor, morfar/mormor). Mødre er oftest
          indgiftede, og deres forældre står sjældent i stamtavlen — så morsiden er i praksis tom. */}
      {bedste.length ? (
        <>
          <View style={styles.foraelderRaekke}>
            {bedste.map((b) => (
              <Pressable key={b.person.id} accessibilityRole="button" style={styles.grandPill} onPress={() => setFocus(b.person.id)}>
                <Mono size={13} color={Colors.inkMuted}>▲</Mono>
                <Serif size={15} color="#5a5246">{b.rolle}: {b.person.name}</Serif>
              </Pressable>
            ))}
          </View>
          <Connector height={14} />
        </>
      ) : null}
      {/* Forældre fra @daa/core's byggFokusRaekker — begge forældre som på web's fokus-stamtræ, med stiplet kant ved
          usikkert slægtskab og bogens forbehold, når en forælder ikke er angivet. */}
      {fam && visForaeldre ? (
        <>
          <View style={styles.foraelderRaekke} onLayout={(e) => setForaeldreY(e.nativeEvent.layout.y)}>
            {fam.foraeldre.map((p) => (
              <Pressable key={p.person.id} style={[styles.parentCard, p.konf ? styles.parentCardUsikker : null]} onPress={() => setFocus(p.person.id)}>
                <View>
                  <Kicker size={8.5} color={Colors.goldInk} style={{ letterSpacing: 8.5 * 0.12 }}>{p.rolle} ▲</Kicker>
                  <Serif size={19} style={{ marginTop: 1, lineHeight: 20 }}>{p.person.name}</Serif>
                  {p.person.years ? <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 2 }}>{p.person.years}</Mono> : null}
                  {p.konf ? <Mono size={8.5} color={Colors.danger} style={{ marginTop: 3, letterSpacing: 0.6, textTransform: 'uppercase' }}>{p.konf}</Mono> : null}
                </View>
              </Pressable>
            ))}
            {fam.manglendeForaelder ? (
              <View style={styles.parentMangler}>
                <Mono size={10.5} color={Colors.inkMuted}>{fam.manglendeForaelder}</Mono>
              </View>
            ) : null}
          </View>
          {fam.foraeldre.length ? <Connector height={18} /> : null}
        </>
      ) : null}
      <CenterKicker text="Denne generation" style={{ marginVertical: 8 }} />
      <View style={styles.vandretRaekke} onLayout={(e) => setGenerationY(e.nativeEvent.layout.y)}>
        {forrige && <TraeKnap label="‹" accessibilityLabel="Forrige søskende" onPress={() => setFocus(forrige)} />}
        <ScrollView ref={raekkeRef} horizontal showsHorizontalScrollIndicator={false}
          contentContainerStyle={{ gap: 11, paddingHorizontal: 2, paddingBottom: 6 }}
          onLayout={(e) => setRaekkeBredde(e.nativeEvent.layout.width)}>
          {(fam?.soeskende ?? []).map(({ person: s, halv, konf, iFokus }) => (
            <SiblingCard key={s.id} onLayout={iFokus ? setFokuskort : undefined} person={s}
              childCount={childrenOf(model, s.id).length} kunI={kunIAeldreTekst(model, s.id)?.maerke}
              kunIFejl={kunIAeldreTekst(model, s.id)?.fejl} titel={traeTitel(model, s.id)} halv={halv} konf={konf}
              selected={iFokus} onFocus={() => (iFokus ? router.push(`/person/${s.id}`) : setFocus(s.id))}
              onOpen={() => router.push(`/person/${s.id}`)} />
          ))}
        </ScrollView>
        {naeste && <TraeKnap label="›" accessibilityLabel="Næste søskende" onPress={() => setFocus(naeste)} />}
      </View>
      <View style={styles.turRaekke}>
        <TraeKnap label="Spor" onPress={() => setVisning('generationer')} />
        <TraeKnap label="Slægtled" onPress={() => setVisning('slaegtled')} />
        {visHjem && (
          <TraeKnap label={offlineHjem ? '★ Du findes ikke i eksemplet' : hjemEtiket(trae, meRolle)}
            disabled={offlineHjem} onPress={() => gaaHjem(trae)} />
        )}
      </View>
      {/* Ægteskaber og børn pr. ægteskab fra @daa/core's byggFokusRaekker — samme rækker som personskærmen og web's
          fokus-stamtræ: alle ægteskaber på ⚭-linjen, og ved flere ægteskaber en overskrift »Med …« over hver børneflok
          (bogens rækkefølge); børn uden kendt ægteskab samles under »Ægteskab ikke angivet« med bogens forbehold. */}
      {fam?.aegteskaber.length ? (
        <Serif size={15} italic color={Colors.inkMuted} style={{ textAlign: 'center', marginTop: 10, fontFamily: Fonts.serifItalic }}>
          {fam.aegteskaber.map((a) => `⚭ ${a.navn}${a.skilt ? ', skilt' : ''}`).join('  ·  ')}
        </Serif>
      ) : null}
      {fam?.antalBoern ? (
        <>
          <Connector height={18} style={{ marginTop: 14 }} />
          <CenterKicker text="Børn og grene" style={{ marginVertical: 8 }} />
          {fam.boerneGrupper.map((g, gi) => (
            <View key={g.aegteskab?.unionId ?? g.aegteskab?.navn ?? `uden-${gi}`} style={{ marginTop: gi > 0 ? 12 : 0 }}>
              {fam.aegteskaber.length > 1 ? (
                <Serif size={15} italic color={Colors.inkSecondary} style={{ fontFamily: Fonts.serifItalic, marginBottom: 6, paddingHorizontal: 2 }}>
                  {g.aegteskab ? `Med ${g.aegteskab.navn}` : 'Ægteskab ikke angivet'}
                </Serif>
              ) : null}
              {!g.aegteskab && fam.boerneNote ? (
                <Mono size={10} color={Colors.inkMuted} style={{ marginBottom: 6, paddingHorizontal: 2 }}>{fam.boerneNote}</Mono>
              ) : null}
              <BoerneRaekke boern={g.boern} model={model} onFocus={setFocus} />
            </View>
          ))}
        </>
      ) : null}
    </ScrollView>
  );
}

function BoerneRaekke({ boern, model, onFocus }: {
  boern: readonly { person: ModelPerson }[]; model: Model; onFocus: (id: string) => void;
}) {
  const scrollRef = useRef<ScrollView>(null);
  const [viewportBredde, setViewportBredde] = useState(0);
  const [indholdBredde, setIndholdBredde] = useState(0);
  const [kortBredde, setKortBredde] = useState(0);
  const [x, setX] = useState(0);
  const slut = Math.max(0, indholdBredde - viewportBredde);
  const visKnapper = viewportBredde > 0 && kortBredde > 0 && slut > 0;
  const ryk = (retning: -1 | 1) => {
    const naesteX = Math.max(0, Math.min(slut, x + retning * (kortBredde + Space[2])));
    scrollRef.current?.scrollTo({ x: naesteX, animated: false });
    setX(naesteX);
  };

  return (
    <View>
      <ScrollView ref={scrollRef} horizontal showsHorizontalScrollIndicator={false}
        contentContainerStyle={{ gap: Space[2], paddingHorizontal: 2, paddingBottom: 6 }}
        onLayout={(e) => setViewportBredde(e.nativeEvent.layout.width)}
        onContentSizeChange={setIndholdBredde}
        onScroll={(e) => setX(e.nativeEvent.contentOffset.x)} scrollEventThrottle={16}>
        {boern.map(({ person }, i) => {
          const kunI = kunIAeldreTekst(model, person.id);
          return (
            <Pressable key={person.id} style={styles.childCard} onPress={() => onFocus(person.id)}
              onLayout={i === 0 ? (e) => setKortBredde(e.nativeEvent.layout.width) : undefined}>
              <Serif size={18} style={{ lineHeight: 19 }}>{person.name}</Serif>
              {person.years ? <Mono size={9.5} color={Colors.inkMuted} style={{ marginTop: 3 }}>{person.years}</Mono> : null}
              {kunI ? <Mono size={8.5} color={kunI.fejl ? Colors.danger : Colors.goldInk} style={{ marginTop: 4, letterSpacing: 0.6, textTransform: 'uppercase' }}>{kunI.maerke}</Mono> : null}
            </Pressable>
          );
        })}
      </ScrollView>
      {visKnapper && (
        <View style={styles.boerneKnapper}>
          <TraeKnap label="‹" accessibilityLabel="Forrige barn" disabled={x <= 0} onPress={() => ryk(-1)} />
          <TraeKnap label="›" accessibilityLabel="Næste barn" disabled={x >= slut} onPress={() => ryk(1)} />
        </View>
      )}
    </View>
  );
}

// ── Variant B · Kolonner (bidirektionel: aner venstre · fokus · efterkommere højre) ───────────
const B_STRIDE = 176; // kolonnebredde 166 + gap 10
function VariantB({ model, insets }: { model: Model; insets: { bottom: number } }) {
  const router = useRouter();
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
  const scrollRef = useRef<ScrollView>(null);
  const viewW = useRef(0);
  const prevUp = useRef(0), prevDown = useRef(0), prevAnchor = useRef<string | null>(null);
  const cols = useMemo(
    () => (anchorId ? buildBidirectionalColumns(model, anchorId, up, down, childrenOf, parentsOf, genCoordsByPerson, parentsUnknownByPerson) : []),
    [model, anchorId, up, down, genCoordsByPerson, parentsUnknownByPerson],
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
            <Mono size={9} color={Colors.goldInk} style={{ letterSpacing: 9 * 0.1, textTransform: 'uppercase', paddingBottom: 2, marginBottom: col.candidate ? 2 : 8, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.light }}>
              {col.label}
            </Mono>
            {col.candidate && col.candidateNote ? (
              <Mono size={8.5} color={Colors.inkMuted} style={{ marginBottom: 8, lineHeight: 11 }}>{col.candidateNote}</Mono>
            ) : null}
            <ScrollView style={{ flex: 1 }} showsVerticalScrollIndicator={false} contentContainerStyle={{ gap: 8, paddingBottom: insets.bottom + 90 }}>
            {col.candidate ? (
              <>
                {Object.entries(col.kuldGroups ?? {}).map(([kuld, people]) => (
                  <View key={kuld} style={{ gap: 8 }}>
                    {kuld !== '—' ? (
                      <Mono size={8} color={Colors.inkMuted} style={{ letterSpacing: 8 * 0.08, textTransform: 'uppercase' }}>Kuld {kuld}</Mono>
                    ) : null}
                    {people.map((p) => (
                      <Pressable key={p.id} onPress={() => setFocus(p.id, undefined, { noter: false })} style={styles.bCardFallback}>
                        <View style={{ flexDirection: 'row', alignItems: 'center', gap: 10 }}>
                          <View style={{ flex: 1, minWidth: 0 }}>
                            <Serif size={16} style={{ lineHeight: 17 }} numberOfLines={2}>{p.name}</Serif>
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
              const canAnc = col.kind === 'ancestor' && (model.indexes.parentsByChild[p.id]?.length ?? 0) > 0;
              const canDesc = col.kind === 'descendant' && childrenOf(model, p.id).length > 0;
              // Én tryk-regel: tryk = vælg; tryk på personen i fokus = profil. Langt tryk = ny midte.
              const onPress = p.id === focusId ? () => router.push(`/person/${p.id}`)
                : col.kind === 'ancestor' ? () => selectAncestor(col.depth, p.id)
                : col.kind === 'descendant' ? () => selectDescendant(col.depth, p.id)
                : () => setFocus(p.id, undefined, { noter: false });
              return (
                <Pressable key={p.id} onPress={onPress} onLongPress={() => nyMidte(p.id)} style={[styles.bCard, sel ? styles.bCardSelected : styles.bCardIdle]}>
                  <View style={{ flexDirection: 'row', alignItems: 'center', gap: 10 }}>
                    {canAnc ? <Serif size={16} color="#bcae93">‹</Serif> : null}
                    <View style={{ flex: 1, minWidth: 0 }}>
                      <Serif size={16} style={{ lineHeight: 17 }} numberOfLines={2}>{p.name}</Serif>
                      {p.years ? <Mono size={9} color={Colors.inkMuted} style={{ marginTop: 2 }}>{p.years}</Mono> : null}
                    </View>
                    {canDesc ? <Serif size={16} color="#bcae93">›</Serif> : null}
                  </View>
                  {sel ? (
                    <Pressable onPress={() => router.push(`/person/${p.id}`)} style={styles.bOpenBtn}>
                      <BtnLabel size={11.5} color={Colors.inkOnInverse}>Åbn profil ›</BtnLabel>
                    </Pressable>
                  ) : null}
                  {visCentrer(p.id, focusId, anchorId) ? (
                    <Pressable onPress={() => nyMidte(p.id)} style={styles.bMidteBtn} accessibilityRole="button">
                      <BtnLabel size={11.5} color={Colors.bordeaux}>⌖ Centrér</BtnLabel>
                    </Pressable>
                  ) : null}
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
                      <Pressable key={person.id} onPress={() => setFocus(person.id, undefined, { noter: false })} style={styles.bCardFallback}>
                        <View style={{ flexDirection: 'row', alignItems: 'center', gap: 10 }}>
                          <View style={{ flex: 1, minWidth: 0 }}>
                            <Serif size={15} style={{ lineHeight: 16 }} numberOfLines={2}>{person.name}</Serif>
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
const ARROW: Record<Exclude<WayStep, 'arrived'>, string> = { up: '▲', down: '▼', left: '◂', right: '▸' };
const STEPY = 138; // lodret afstand mellem generationer
const CARD_W = 150;
const CARD_H = 104;
const CARD_GAP = 14; // vandret mellemrum mellem søskende-kort
const FRAME_NUDGE = 17; // løfter fokus-ramme + badge så det centrerede kort lander i rammen (juster ved skævhed)
const FRAME_NUDGE_X = 0.5; // skubber fokus-ramme en anelse mod højre (afbalancerer venstre/højre margin)
const GAP_V = STEPY - CARD_H; // tomt lodret mellemrum under et (top-justeret) kort = rygrad-segment-højde

function VariantC({ model, activeLinje, linjeByPerson, linjeNavn, visForfar }: {
  model: Model;
  activeLinje: string | null;
  linjeByPerson: Record<string, string[]>;
  linjeNavn: Record<string, string>;
  visForfar: boolean;
}) {
  const router = useRouter();
  const snapPath = useStore((s) => s.snapPath);
  const snapDepth = useStore((s) => s.snapDepth);
  const meId = useStore(selectMeId);
  const way = useMemo(
    () => (meId ? wayToMe(model, snapPath, snapDepth, meId) : undefined),
    [meId, model, snapPath, snapDepth],
  );
  const moveSnapGen = useStore((s) => s.moveSnapGen);
  const moveSnapSib = useStore((s) => s.moveSnapSib);
  const setFocus = useStore((s) => s.setFocus);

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

  // Rød streg som faldlinje ud fra forælder→barn-kanterne (sporRute), ikke gestusserne. Lodret langs sporet;
  // hvor vejen går til et andet barn end sporets, går stregen fra forælderen over rækken og ned i det barn.
  const rute = useMemo(
    () => (meId ? sporRute(model, snapPath, snapDepth, meId) : null),
    [meId, model, snapPath, snapDepth],
  );
  const redV = useMemo(() => new Set(rute?.lodret ?? []), [rute]);

  // Native nested snap-scroll: lodret ScrollView = generationer (snap pr. STEPY), hver række =
  // horisontal ScrollView med søskende (snap pr. HSTEP). Centrering bages ind i padding, så
  // contentOffset = indeks*pitch lander kortet i midten. onMomentumScrollEnd → opdater store.
  const [size, setSize] = useState({ w: 0, h: 0 });
  const hRefs = useRef<Record<number, ScrollView | null>>({});
  const HSTEP = CARD_W + CARD_GAP;
  const vPad = Math.max(0, size.h / 2 - STEPY / 2);
  const hPad = Math.max(0, size.w / 2 - CARD_W / 2);
  const haptic = () => Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light).catch(() => {});

  const onVEnd = (y: number) => {
    const d = Math.round(y / STEPY);
    if (d !== snapDepth && d >= 0 && d < snapPath.length) { moveSnapGen(d - snapDepth); haptic(); }
  };
  const onHEnd = (d: number, selIndex: number, len: number, x: number) => {
    if (d !== snapDepth) return; // kun fokus-rækken styrer valget
    const idx = Math.round(x / HSTEP);
    if (idx !== selIndex && idx >= 0 && idx < len) { moveSnapSib(idx - selIndex); haptic(); }
  };
  const tapCard = (d: number, i: number, selIndex: number, id: string) => {
    if (d !== snapDepth) return;
    if (i === selIndex) { router.push(`/person/${id}`); return; }
    hRefs.current[d]?.scrollTo({ x: i * HSTEP, animated: true });
    moveSnapSib(i - selIndex, { aktivt: true }); haptic();
  };

  const focusPerson = snapPath[snapDepth] ? model.byId[snapPath[snapDepth]] : null;
  const gen = snapDepth + 1;
  const linje = sporLinje(focusPerson ? linjeByPerson[focusPerson.id] : undefined, activeLinje);
  // Sporet går op gennem den primære forælder (faderen, når han er kendt; loaderens compareParentOrder). Den anden
  // forælder — i praksis moderen — vises i topbjælken. Står hendes egne forældre i data (sjældent: kun når hun selv
  // er født i slægten), flytter et tryk sporet over på hendes linje; ellers åbner det hendes personside.
  const andenForaelder = useMemo(() => {
    if (!focusPerson) return null;
    const p = parentsOf(model, focusPerson.id).find((x) => x.id !== focusPerson.parentId);
    if (!p) return null;
    const rolle = p.koen === 'mand' ? 'Far' : p.koen === 'kvinde' ? 'Mor' : 'Forælder';
    return { person: p, rolle, harSlaegt: parentsOf(model, p.id).length > 0 };
  }, [model, focusPerson]);

  return (
    <View style={styles.snapContainer} onLayout={(e) => setSize({ w: e.nativeEvent.layout.width, h: e.nativeEvent.layout.height })}>
      {size.h > 0 ? (
        <ScrollView
          style={{ flex: 1 }}
          showsVerticalScrollIndicator={false}
          snapToOffsets={rows.map((_, i) => i * STEPY)}
          decelerationRate="fast"
          contentOffset={{ x: 0, y: snapDepth * STEPY }}
          onMomentumScrollEnd={(e) => onVEnd(e.nativeEvent.contentOffset.y)}
          contentContainerStyle={{ paddingTop: vPad, paddingBottom: vPad }}
        >
          {rows.map((r) => {
            const isFocusRow = r.d === snapDepth;
            return (
              <View key={`${r.d}:${r.sibIds[0]}`} style={{ height: STEPY, justifyContent: 'center' }}>
                {/* Lodret rygrad-segment i mellemrummet UNDER kortet (kortet er top-justeret),
                    kun mellem kort der har en efterfølger → ingen gennemskin, intet dingl.
                    Rødt når det er på ruten til "mig". */}
                {r.d < rows.length - 1 && <View pointerEvents="none" style={[styles.spineSeg, redV.has(r.d) && styles.routeSeg]} />}
                {rute?.skraa && rute.skraa.gap === r.d && (() => {
                  const midt = size.w / 2;
                  const maal = midt + (rute.skraa.til - rute.skraa.fra) * HSTEP;
                  const synlig = maal >= CARD_W / 4 && maal <= size.w - CARD_W / 4;
                  const slut = Math.max(10, Math.min(size.w - 10, maal));
                  const venstre = Math.min(midt, slut);
                  return (
                    <View pointerEvents="none" style={{ position: 'absolute', left: 0, right: 0, bottom: 0, height: GAP_V }}>
                      <View style={{ position: 'absolute', left: midt - 1, top: 0, width: 2, height: GAP_V / 2 + 1, backgroundColor: Colors.bordeaux }} />
                      <View style={{ position: 'absolute', left: venstre, top: GAP_V / 2 - 1, width: Math.abs(slut - midt), height: 2, backgroundColor: Colors.bordeaux }} />
                      {synlig ? (
                        <View style={{ position: 'absolute', left: slut - 1, top: GAP_V / 2 - 1, width: 2, height: GAP_V / 2 + 1, backgroundColor: Colors.bordeaux }} />
                      ) : (
                        <Mono size={13} color={Colors.bordeaux} style={{ position: 'absolute', top: GAP_V / 2 - 9, left: slut < midt ? slut - 2 : slut - 10 }}>{slut < midt ? '◂' : '▸'}</Mono>
                      )}
                    </View>
                  );
                })()}
                <ScrollView
                  ref={(el) => { hRefs.current[r.d] = el; }}
                  horizontal
                  showsHorizontalScrollIndicator={false}
                  snapToOffsets={r.sibIds.map((_, i) => i * HSTEP)}
                  decelerationRate="fast"
                  scrollEnabled={isFocusRow}
                  contentOffset={{ x: r.selIndex * HSTEP, y: 0 }}
                  onMomentumScrollEnd={(e) => onHEnd(r.d, r.selIndex, r.sibIds.length, e.nativeEvent.contentOffset.x)}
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
                    return (
                      <Pressable key={id} onPress={() => tapCard(r.d, i, r.selIndex, id)} style={[styles.snapCard, isMe && styles.snapCardMe, { opacity: isFocusRow ? (isSel ? 1 : 0.62) : 0.45 }]}>
                        {isMe && (
                          <Mono size={visForfar ? Type.label.fontSize : 7.5} color={Colors.bordeaux}
                            style={{ position: 'absolute', top: 6, right: 9, letterSpacing: 0.8 }}>
                            {visForfar ? '★ DIN FORFAR' : '★ DIG'}
                          </Mono>
                        )}
                        <View style={{ flexDirection: 'row', alignItems: 'center', gap: 9 }}>
                          <View style={{ flex: 1, minWidth: 0 }}>
                            <Serif size={17} style={{ lineHeight: 18 }} numberOfLines={2}>{p.name}</Serif>
                            {p.years ? <Mono size={9} color={Colors.inkMuted} style={{ marginTop: 2 }}>{p.years}</Mono> : null}
                          </View>
                        </View>
                        {traeTitel(model, id) ? <BtnLabel size={10.5} color={Colors.bordeaux} numberOfLines={1} style={{ marginTop: 7, fontFamily: Fonts.sansMedium }}>{traeTitel(model, id)}</BtnLabel> : null}
                      </Pressable>
                    );
                  })}
                  {/* A: rute fortsætter off-screen ned fra dette søskende-kort */}
                  {rute?.fortsaetter && rute.fortsaetter.d === r.d && (
                    <Mono size={13} color={Colors.bordeaux} style={{ position: 'absolute', top: CARD_H - 17, left: hPad + rute.fortsaetter.idx * HSTEP, width: CARD_W, textAlign: 'center' }}>▾</Mono>
                  )}
                </ScrollView>
              </View>
            );
          })}
        </ScrollView>
      ) : null}
      {/* Center-fokus-ramme */}
      <View style={styles.snapFrame} pointerEvents="none" />
      {/* Wayfinder-badge på linjen, over fokus-rammen */}
      {meId == null ? (
        <View style={styles.wayBadge} pointerEvents="none">
          <View style={styles.wayPill}>
            <Mono size={8} color={Colors.bordeaux} style={{ letterSpacing: 8 * 0.08, textTransform: 'uppercase' }}>Vælg dig selv i en profil</Mono>
          </View>
        </View>
      ) : way?.step === 'arrived' ? (
        <View style={styles.wayBadge} pointerEvents="none">
          <View style={styles.wayPill}>
            <Mono size={visForfar ? Type.label.fontSize : 9} color={Colors.bordeaux} style={{ letterSpacing: 9 * 0.08 }}>
              {visForfar ? '★ Din forfar er her' : '★ Du er her'}
            </Mono>
          </View>
        </View>
      ) : way ? (
        <View style={styles.wayBadge} pointerEvents="none">
          <View style={styles.wayPill}>
            <Mono size={10} color={Colors.bordeaux}>{ARROW[way.step]} {way.led} slægtled{way.side ? ` · ${way.side} til siden` : ''}</Mono>
          </View>
        </View>
      ) : null}
      {/* Top-overlay */}
      <View style={styles.snapTopBox} pointerEvents="box-none">
        <View style={styles.snapTop} pointerEvents="none">
          <Mono size={9} color={Colors.goldInk} style={{ letterSpacing: 9 * 0.16, textTransform: 'uppercase' }}>
            Gen {gen}{linje ? ` · ${linjeNavn[linje] ?? `Linje ${linje}`}` : ''}
          </Mono>
          <View style={{ flex: 1 }} />
          {focusPerson ? <Serif size={13} italic color={Colors.inkMuted} numberOfLines={1} style={{ maxWidth: 155, fontFamily: Fonts.serifItalic }}>{focusPerson.name}</Serif> : null}
        </View>
        {andenForaelder ? (
          <Pressable
            style={styles.snapAnden}
            accessibilityRole="button"
            accessibilityHint={andenForaelder.harSlaegt ? 'Flytter sporet over på denne forælders slægtslinje' : 'Åbner personsiden'}
            onPress={() => {
              if (andenForaelder.harSlaegt) { setFocus(andenForaelder.person.id, undefined, { noter: false }); haptic(); }
              else router.push(`/person/${andenForaelder.person.id}`);
            }}>
            <Mono size={9} color={Colors.inkMuted} style={{ letterSpacing: 9 * 0.08, textTransform: 'uppercase' }}>{andenForaelder.rolle}</Mono>
            <Serif size={14} numberOfLines={1} style={{ flexShrink: 1 }}>{andenForaelder.person.name}</Serif>
            <View style={{ flex: 1 }} />
            <Mono size={9} color={andenForaelder.harSlaegt ? Colors.bordeaux : Colors.inkMuted} style={{ letterSpacing: 9 * 0.06 }}>
              {andenForaelder.harSlaegt ? (andenForaelder.rolle === 'Mor' ? '▲ hendes slægt' : '▲ følg linjen') : 'slægt ikke i stamtavlen ›'}
            </Mono>
          </Pressable>
        ) : null}
      </View>
      {/* Bund-hjælpetekst */}
      <Mono size={8} color="#bcae93" style={styles.snapHint} pointerEvents="none">
        træk ↕ generationer · ↔ søskende · tryk for profil
      </Mono>
      {/* Forklaring på, at Spor er én linje: årbogens stamtavle følger faderens linje, og indgiftede mødres egen slægt
          står kun i data, når de selv er født i slægten (5 af 222 mødre i prod, 8/12). */}
      <Mono size={8} color="#bcae93" style={[styles.snapHint, { bottom: 26 }]} pointerEvents="none">
        sporet følger faderens linje · moderen står øverst
      </Mono>
    </View>
  );
}

// ── Delte små komponenter ────────────────────────────────────────────────────

function TraeKnap({ label, accessibilityLabel, onPress, disabled = false }: {
  label: string; accessibilityLabel?: string; onPress: () => void; disabled?: boolean;
}) {
  return (
    <Pressable onPress={onPress} accessibilityRole="button" accessibilityLabel={accessibilityLabel} disabled={disabled}
      accessibilityState={{ disabled }} style={styles.traeKnap}>
      <BtnLabel size={12.5} color={disabled ? Colors.inkMuted : Colors.bordeaux}>{label}</BtnLabel>
    </Pressable>
  );
}

function LinjeChip({ label, active, onPress }: { label: string; active: boolean; onPress: () => void }) {
  return (
    <Pressable onPress={onPress} style={[styles.linjeChip, active ? styles.linjeChipActive : styles.linjeChipIdle]}>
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

// Bedsteforældre som piller over forældrene: hver forælders egne forældre, med rollen set fra barnebarnet.
function bedsteforaeldre(model: Model, foraeldre: { person: ModelPerson; rolle: 'Far' | 'Mor' | 'Forælder' }[]) {
  const ud: { person: ModelPerson; rolle: string }[] = [];
  for (const f of foraeldre) {
    const side = f.rolle === 'Far' ? 'Far' : f.rolle === 'Mor' ? 'Mor' : null;
    for (const b of parentsOf(model, f.person.id)) {
      const led = b.koen === 'mand' ? 'far' : b.koen === 'kvinde' ? 'mor' : 'forælder';
      ud.push({ person: b, rolle: side ? `${side}${led}` : `Bedste${led}` });
    }
  }
  return ud;
}

function SiblingCard({ person, childCount, kunI, kunIFejl, titel, halv, konf, selected, onFocus, onOpen, onLayout }: { person: ModelPerson; childCount: number; kunI?: string; kunIFejl?: boolean; titel: string | null; halv?: boolean; konf?: string; selected: boolean; onFocus: () => void; onOpen: () => void; onLayout?: (layout: LayoutRectangle) => void }) {
  return (
    <Pressable onPress={onFocus} accessible={!selected} accessibilityRole={selected ? undefined : 'button'}
      onLayout={onLayout ? (e) => onLayout(e.nativeEvent.layout) : undefined} style={[styles.sibCard, selected ? styles.sibCardSelected : styles.sibCardIdle]}>
      {selected ? <Mono size={8} color={Colors.bordeaux} style={{ alignSelf: 'flex-end', letterSpacing: 0.8 }}>I FOKUS</Mono> : null}
      <Serif size={23} style={{ marginTop: selected ? 2 : 14, lineHeight: 24 }}>{person.name}</Serif>
      {person.years ? <Mono size={10.5} color={Colors.inkMuted} style={{ marginTop: 4 }}>{person.years}</Mono> : null}
      {titel ? <BtnLabel size={12} color={Colors.bordeaux} style={{ marginTop: 6, fontFamily: Fonts.sansMedium }}>{titel}</BtnLabel> : null}
      {kunI ? <Mono size={9} color={kunIFejl ? Colors.danger : Colors.goldInk} style={{ marginTop: 6, letterSpacing: 0.6, textTransform: 'uppercase' }}>{kunI}</Mono> : null}
      {halv ? <Mono size={9} color={Colors.inkMuted} style={{ marginTop: 6, letterSpacing: 0.6, textTransform: 'uppercase' }}>halvsøskende</Mono> : null}
      {konf ? <Mono size={9} color={Colors.danger} style={{ marginTop: 6, letterSpacing: 0.6, textTransform: 'uppercase' }}>{konf}</Mono> : null}
      {childCount ? <Mono size={11} color={Colors.inkMuted} style={{ marginTop: 8 }}>↓ {childCount} {childCount === 1 ? 'barn' : 'børn'}</Mono> : null}
      {selected ? <Pressable onPress={onOpen} accessibilityRole="button" accessibilityLabel="Åbn profil" style={styles.openBtn}><BtnLabel size={12} color={Colors.inkOnInverse}>Åbn profil ›</BtnLabel></Pressable> : null}
    </Pressable>
  );
}

const styles = StyleSheet.create({
  sammenligning: {
    position: 'absolute', left: 0, right: 0, bottom: 0, backgroundColor: Colors.surfaceRaised,
    ...Shadow.card, shadowOffset: { width: 0, height: -1 },
  },
  ditStartFra: {
    minHeight: NavigationSize.pressTarget, flexDirection: 'row', justifyContent: 'center',
    alignItems: 'center', gap: Space[1], paddingHorizontal: Space[2],
  },
  startnavn: { flexShrink: 1 },
  controls: { paddingHorizontal: Space[4], paddingBottom: Space[2] },
  vandretRaekke: { flexDirection: 'row', gap: Space[1] },
  boerneKnapper: { flexDirection: 'row', justifyContent: 'space-between' },
  turRaekke: { flexDirection: 'row', flexWrap: 'wrap', gap: Space[2] },
  traeKnap: {
    minHeight: NavigationSize.pressTarget, minWidth: NavigationSize.pressTarget, alignSelf: 'flex-start',
    alignItems: 'center', justifyContent: 'center', paddingHorizontal: Space[3],
    backgroundColor: Colors.surfaceSunken, borderRadius: Radius.field,
  },
  linjeRow: { gap: Space[2], paddingTop: Space[2], paddingRight: Space[4] },
  linjeChip: {
    minHeight: NavigationSize.pressTarget, justifyContent: 'center', paddingHorizontal: Space[3],
    borderRadius: Radius.chip, borderWidth: StyleSheet.hairlineWidth,
  },
  linjeChipActive: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  linjeChipIdle: { backgroundColor: Colors.surfaceSunken, borderColor: Border.light },
  connector: { width: 1, backgroundColor: 'rgba(34,31,26,0.22)', alignSelf: 'center', marginVertical: 5 },
  grandPill: { minHeight: NavigationSize.pressTarget, flexDirection: 'row', alignItems: 'center', gap: 8, backgroundColor: Colors.surfaceSunken, borderWidth: StyleSheet.hairlineWidth, borderColor: 'rgba(34,31,26,0.07)', borderRadius: 20, paddingVertical: 7, paddingHorizontal: 14, opacity: 0.78, marginTop: 6 },
  foraelderRaekke: { flexDirection: 'row', flexWrap: 'wrap', justifyContent: 'center', gap: 10 },
  parentCardUsikker: { borderWidth: 1.5, borderStyle: 'dashed', borderColor: Colors.danger },
  parentMangler: { justifyContent: 'center', borderWidth: 1, borderStyle: 'dashed', borderColor: Border.medium, borderRadius: 14, paddingVertical: 11, paddingHorizontal: 14 },
  parentCard: { maxWidth: '100%', flexDirection: 'row', alignItems: 'center', gap: 12, backgroundColor: Colors.surfaceRaised, borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light, borderRadius: 14, paddingVertical: 11, paddingLeft: 12, paddingRight: 16, ...Shadow.card },
  sibCard: { width: 178, borderRadius: 16, paddingVertical: 16, paddingHorizontal: 15, borderWidth: 1.5 },
  sibCardIdle: { backgroundColor: Colors.surfaceRaised, borderColor: Border.light, ...Shadow.card },
  sibCardSelected: { backgroundColor: Colors.surfaceRaised, borderColor: Colors.bordeaux, ...Shadow.cardSelected },
  openBtn: { minHeight: NavigationSize.pressTarget, justifyContent: 'center', marginTop: 13, alignSelf: 'flex-start', backgroundColor: Colors.bordeaux, borderRadius: 9, paddingVertical: 8, paddingHorizontal: 14 },
  childCard: { width: 138, backgroundColor: Colors.surfaceRaised, borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light, borderRadius: 13, padding: 13, ...Shadow.card },
  // Variant B
  bCard: { borderRadius: 12, padding: 12, borderWidth: 1.5 },
  bCardIdle: { backgroundColor: Colors.surfaceRaised, borderColor: Border.light, ...Shadow.card },
  bCardSelected: { backgroundColor: Colors.surfaceRaised, borderColor: Colors.bordeaux, ...Shadow.cardSelected },
  // Fallback-ring (ubevist generations-nabo): dæmpet gul kant+baggrund, adskiller sig klart fra
  // bevist parentsOf-kæde (bCardIdle/bCardSelected) — spejler web (Folgesvend.tsx §Kolonner).
  bCardFallback: { borderRadius: 12, padding: 12, borderWidth: 1.5, borderStyle: 'dashed', borderColor: Colors.gold, backgroundColor: '#faf1dc' },
  startFra: { flexDirection: 'row', alignItems: 'center', gap: Space[2] },
  viser: { fontSize: Type.label.fontSize, textTransform: 'uppercase' },
  skift: { minHeight: NavigationSize.pressTarget, minWidth: NavigationSize.pressTarget, justifyContent: 'center', alignItems: 'center' },
  bMidteBtn: { marginTop: 6, alignSelf: 'flex-start', paddingVertical: 4 },
  bOpenBtn: { marginTop: 10, backgroundColor: Colors.bordeaux, borderRadius: 8, paddingVertical: 7, alignItems: 'center' },
  // Variant C
  snapContainer: { flex: 1, overflow: 'hidden', backgroundColor: Colors.surfaceGround },
  spineSeg: { position: 'absolute', left: '50%', marginLeft: -0.75, bottom: 0, width: 1.5, height: GAP_V, backgroundColor: 'rgba(34,31,26,0.13)' },
  routeSeg: { width: 2, marginLeft: -1, backgroundColor: Colors.bordeaux }, // rød rute-tråd-segment
  wayBadge: { position: 'absolute', left: 0, right: 0, top: '50%', marginTop: -94 - FRAME_NUDGE, alignItems: 'center' },
  wayPill: { backgroundColor: Colors.surfaceRaised, borderWidth: StyleSheet.hairlineWidth, borderColor: 'rgba(136,26,51,0.30)', borderRadius: 14, paddingVertical: 5, paddingHorizontal: 12, ...Shadow.card },
  snapSpacer: { width: CARD_W, height: CARD_H },
  snapCard: { width: CARD_W, height: CARD_H, backgroundColor: Colors.surfaceRaised, borderWidth: 1.5, borderColor: Border.medium, borderRadius: 15, paddingHorizontal: 14, justifyContent: 'center', ...Shadow.card },
  snapCardMe: { borderColor: Colors.bordeaux, borderWidth: 2 }, // mig-kortet: rød ring
  // marginTop = -(højde/2) - FRAME_NUDGE; nudge løfter rammen op så det centrerede kort lander inni den.
  snapFrame: { position: 'absolute', left: '50%', top: '50%', width: 166, height: 118, marginLeft: -83 + FRAME_NUDGE_X, marginTop: -59 - FRAME_NUDGE, borderWidth: 1.5, borderColor: Colors.bordeaux, borderRadius: 18 },
  // Tæt baggrund: kort og tekst, der ruller ind under, gjorde »Gen N · linje« ulæselig (telefontest 29/11).
  snapTopBox: { position: 'absolute', top: 0, left: 0, right: 0, zIndex: 5 },
  // Den anden forælder (i praksis moderen) under topbjælken; samme tætte baggrund, så kortene ikke skinner igennem.
  snapAnden: { flexDirection: 'row', alignItems: 'center', gap: 8, minHeight: NavigationSize.pressTarget, paddingHorizontal: 16,
    backgroundColor: Colors.surfaceGround, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.faint },
  snapTop: { flexDirection: 'row', alignItems: 'center', gap: 8, paddingHorizontal: 16, paddingTop: 9, paddingBottom: 9,
    backgroundColor: Colors.surfaceGround, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.faint },
  snapHint: { position: 'absolute', bottom: 10, left: 0, right: 0, textAlign: 'center', letterSpacing: 8 * 0.08, textTransform: 'uppercase' },
});
