// Rækken over fokus i Generationer (#715): én side pr. mulig forælder (far, mor, forælder), som man bladrer i. Den
// viste side er stiens række; en skjult side viser forælderen med sine søskende. Prikkerne ligger over kortene uden
// for deres gennemsigtighed, så de aldrig dæmpes.
import { traeTitel, UDGAVERNE_ER_UENIGE } from '@daa/core';
import { useRouter } from 'expo-router';
import { useEffect, useMemo, useRef } from 'react';
import { AccessibilityInfo, Animated, findNodeHandle, Pressable, ScrollView, StyleSheet, View, type ScrollViewInstance, type ViewInstance } from 'react-native';
import { BtnLabel, Mono, Serif } from '@/components/Typography';
import { CARD_GAP, CARD_H, CARD_W, ETIKET_OVER_KORT, HSTEP } from '@/components/generationerGeometri';
import { foraeldreSider, sideIndeks, type ForaelderSide } from '@/data/foraeldreSider';
import { boernIBogensOrden, buildSnapPath, kunAarstal } from '@/data/selectors';
import type { Model } from '@/data/types';
import { selectMeId, useStore, type TraeNoegle } from '@/store/useStore';
import { Border, Colors, Fonts, Shadow, Type } from '@/theme/tokens';

// Forælderkortet i ro (Mor-6). Kortets gennemsigtighed sættes kun herfra, så falmningen har ét sted at styre.
export const FORAELDER_HVILE = 0.45;
const FORAELDER_FREM = 0.75; // under et bekræftet vandret træk og mens vejviseren peger på rækken
const SOESKENDE_OPACITET = 0.45;
const AnimeretKort = Animated.createAnimatedComponent(Pressable);
const PAA_SIDEN = 2; // pt: et slut-offset så tæt på en side regnes som landet på den
const ROLLE: Record<ForaelderSide['rolle'], string> = { far: 'Far', mor: 'Mor', forælder: 'Forælder' };

type Side = ForaelderSide & { raekke: string[]; idx: number };

export function ForaelderRaekke({ model, barn, vist, vistRaekke, bredde, traeNoegle, stiVersion, maalForaelder, note, onTraekStatus, onVaelg, onSoeskende }: {
  model: Model; barn: string; vist: string; vistRaekke: string[]; bredde: number; traeNoegle: TraeNoegle;
  stiVersion: number; maalForaelder: string | null;
  /** »Forældre ikke registreret« om den viste forælder; står på FAR/MOR's linje. */
  note: string | null;
  onTraekStatus: (s: 'vandret' | 'slip') => void; onVaelg: (foraelder: string) => void;
  onSoeskende: (id: string) => void; // tryk på en af den viste forælders søskende
}) {
  const router = useRouter();
  const meId = useStore(selectMeId);
  const visForfar = useStore((s) => traeNoegle === 'dit' && s.meRolle === 'forfar');
  const foraeldreValg = useStore((s) => s.foraeldreValg);
  const sporLinje = useStore((s) => s.sporLinje);
  const rulRef = useRef<ScrollViewInstance>(null);
  const kortRefs = useRef<Record<string, ViewInstance | null>>({});
  const traekAabent = useRef(false);
  const ventFokus = useRef<{ id: string; version: number } | null>(null);
  // Et skift ved iOS-slip, hvor den native deceleration allerede er på vej til den nye side: synken må ikke afbryde den.
  const slipSkift = useRef<{ side: number; version: number } | null>(null);
  const stiVersionNu = useRef(stiVersion);
  stiVersionNu.current = stiVersion;
  // Rækken er én instans pr. træ (nøglen følger ikke barnet); et nyt barn eller et linjeskift (ny sideorden) lukker et
  // åbent træk og et ventende fokus.
  const sidsteBarn = useRef(barn);
  const sidsteLinje = useRef(sporLinje);
  if (sidsteBarn.current !== barn || sidsteLinje.current !== sporLinje) {
    sidsteBarn.current = barn;
    sidsteLinje.current = sporLinje;
    traekAabent.current = false;
    ventFokus.current = null;
    slipSkift.current = null;
  }

  // Forælderkortets gennemsigtighed: frem under stryget, tilbage 1000 ms efter slip. Reduceret bevægelse: ingen overgang.
  const opacitet = useRef(new Animated.Value(maalForaelder ? FORAELDER_FREM : FORAELDER_HVILE)).current;
  const maalNu = useRef(maalForaelder);
  maalNu.current = maalForaelder;
  const reduceretBevaegelse = useRef(false);
  const falmTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const traekFrem = useRef(false); // et vandret træk er begyndt og ikke sluppet endnu
  const slipTaelt = useRef(false);
  const ryd = () => { if (falmTimer.current) clearTimeout(falmTimer.current); falmTimer.current = null; };
  const tilOpacitet = (til: number, varighed: number) => {
    opacitet.stopAnimation();
    if (reduceretBevaegelse.current) opacitet.setValue(til);
    else Animated.timing(opacitet, { toValue: til, duration: varighed, useNativeDriver: true }).start();
  };
  const planlaegFalm = () => {
    ryd();
    falmTimer.current = setTimeout(() => { falmTimer.current = null; tilOpacitet(FORAELDER_HVILE, 300); }, 1000);
  };
  const traekBegynd = () => {
    ryd();
    traekFrem.current = true;
    slipTaelt.current = false;
    tilOpacitet(FORAELDER_FREM, 150);
  };
  const traekSlip = () => {
    if (slipTaelt.current) return;
    slipTaelt.current = true;
    traekFrem.current = false;
    if (!maalNu.current) planlaegFalm();
  };
  useEffect(() => {
    let aktiv = true;
    AccessibilityInfo.isReduceMotionEnabled?.()?.then((r) => { if (aktiv) reduceretBevaegelse.current = !!r; }).catch(() => {});
    return () => { aktiv = false; ryd(); opacitet.stopAnimation(); };
  }, []);
  // Vejviserens målforælder holder kortet fremme uden timer; slipper den, falmer kortet 1000 ms efter.
  const harMaal = !!maalForaelder;
  const sidsteMaal = useRef(harMaal);
  useEffect(() => {
    if (harMaal) { ryd(); tilOpacitet(FORAELDER_FREM, 150); }
    else if (sidsteMaal.current && !traekFrem.current) planlaegFalm();
    sidsteMaal.current = harMaal;
  }, [harMaal]);
  // Et nyt barn stopper en løbende falmning og går tilbage til hvilen (eller holdet fra vejviseren).
  const falmBarn = useRef(barn);
  useEffect(() => {
    if (falmBarn.current === barn) return;
    falmBarn.current = barn;
    ryd();
    traekFrem.current = false;
    slipTaelt.current = false;
    opacitet.stopAnimation();
    opacitet.setValue(maalNu.current ? FORAELDER_FREM : FORAELDER_HVILE);
  }, [barn]);

  const sider = useMemo((): Side[] => {
    const liste = foraeldreSider(model, barn, vist, sporLinje);
    const ramme: ForaelderSide[] = sideIndeks(liste, vist) >= 0 ? liste
      : [{ id: vist, rolle: rolleAf(model, vist), gyldig: false, uenig: false, udgave: null }];
    return ramme.map((s) => {
      let raekke = vistRaekke;
      if (s.id !== vist) {
        // Forælderens egen sti har en efterkommerhale; søskendene er børn af leddet lige over forælderen.
        const sti = buildSnapPath(model, s.id, null, sporLinje, foraeldreValg);
        raekke = sti.depth === 0 ? [s.id] : boernIBogensOrden(model, sti.path[sti.depth - 1]).map((p) => p.id);
      }
      if (!raekke.includes(s.id)) raekke = [s.id];
      return { ...s, raekke, idx: raekke.indexOf(s.id) };
    });
  }, [model, barn, vist, vistRaekke, foraeldreValg, sporLinje]);
  const indeks = Math.max(0, sideIndeks(sider, vist));
  const flere = sider.length > 1;
  // contentOffset gælder kun ved oprettelsen; ændres værdien bagefter, anvender iOS Fabric den igen midt i et stryg.
  const startOffset = useRef({ x: indeks * bredde, y: 0 }).current;

  // Synk efter hvert skift, nyt barn og layout: rækken står på den viste side, og et kort, der lige er valgt, får fokus.
  useEffect(() => {
    if (!bredde) return;
    const slip = slipSkift.current;
    slipSkift.current = null;
    const paaVej = slip?.version === stiVersion && slip.side === indeks;
    if (!paaVej) rulRef.current?.scrollTo({ x: indeks * bredde, animated: false });
    const v = ventFokus.current;
    if (!v) return;
    if (v.version < stiVersion || v.id !== vist) { ventFokus.current = null; return; }
    if (v.version === stiVersion && kortRefs.current[v.id]) {
      ventFokus.current = null;
      fokuserKort(kortRefs.current[v.id]);
    }
  }, [stiVersion, bredde, indeks, vist, barn]);

  const kortLagtUd = (id: string) => {
    const v = ventFokus.current;
    if (v?.id !== id || v.version !== stiVersionNu.current) return;
    ventFokus.current = null;
    fokuserKort(kortRefs.current[id]);
  };

  const vaelg = (id: string) => {
    ventFokus.current = { id, version: stiVersionNu.current + 1 };
    onVaelg(id);
    const s = useStore.getState();
    const skiftet = s.snapPath[s.snapDepth - 1] === id;
    if (!skiftet) ventFokus.current = null;
    return skiftet;
  };

  // Forælderrækkens sider og den vistes plads lige nu, læst i storen; null når barnet ikke længere er i fokus.
  const nuTilstand = () => {
    const s = useStore.getState();
    const nuVist = s.snapPath[s.snapDepth - 1];
    if (!s.model || s.aktivtTrae !== traeNoegle || s.focusId !== barn || s.snapPath[s.snapDepth] !== barn || !nuVist) return null;
    const nuSider = foraeldreSider(s.model, barn, nuVist, s.sporLinje);
    const nu = sideIndeks(nuSider, nuVist);
    return nu === -1 ? null : { nuSider, nu };
  };

  // Træk-kontrakten: et slut-event afgøres kun ud fra sit offset og storens tilstand nu (aldrig eventhistorik).
  // kunSkift: iOS' mål ved slip kan kun give et skift; tilbagerul afgøres først af hvilepositionen (momentum-slut).
  const afgoer = (x: number, kunSkift = false) => {
    if (!traekAabent.current || !bredde) return;
    if (kunSkift && Math.abs(x - Math.round(x / bredde) * bredde) > PAA_SIDEN) return;
    const tilstand = nuTilstand();
    if (!tilstand) return;
    const { nuSider, nu } = tilstand;
    const side = Math.round(x / bredde);
    if (Math.abs(x - side * bredde) > PAA_SIDEN) { rulRulTil(nu); return; } // mellem to sider
    if (side === nu) return;
    const maal = nuSider[nu + Math.sign(side - nu)]; // et hurtigt træk når højst nabosiden
    if (!maal) { rulRulTil(nu); return; }
    traekAabent.current = false;
    if (kunSkift) slipSkift.current = { side, version: stiVersionNu.current + 1 };
    if (!vaelg(maal.id)) { slipSkift.current = null; rulRulTil(nu); }
  };
  const rulRulTil = (side: number) => rulRef.current?.scrollTo({ x: side * bredde, animated: true });

  // Et linjeskift eller nyt barn lukker trækket, men rækkens momentum kan stadig lande på den gamle plads: rul
  // tilbage til den viste side uden at vælge nogen.
  const retTilVist = (x: number) => {
    const tilstand = nuTilstand();
    if (!bredde || !tilstand || Math.abs(x - tilstand.nu * bredde) <= PAA_SIDEN) return;
    rulRef.current?.scrollTo({ x: tilstand.nu * bredde, animated: false });
  };

  const naboer = [sider[indeks - 1], sider[indeks + 1]].filter((s): s is Side => !!s && s.gyldig);
  const handlinger = naboer.map((s) => ({ name: `vis-${s.id}`, label: handlingTekst(model, sider, s) }));

  return (
    <View style={{ width: bredde, height: CARD_H }}>
      <ScrollView
        ref={rulRef}
        horizontal
        pagingEnabled
        showsHorizontalScrollIndicator={false}
        scrollEnabled={flere}
        contentOffset={startOffset}
        onScrollBeginDrag={() => { traekAabent.current = true; traekBegynd(); onTraekStatus('vandret'); }}
        onScrollEndDrag={(e) => {
          traekSlip();
          onTraekStatus('slip');
          // Kun iOS kender målet ved slip; Android afgøres ved momentum-slut.
          const maal = e.nativeEvent.targetContentOffset;
          if (maal) afgoer(maal.x, true);
        }}
        onMomentumScrollEnd={(e) => {
          const { x } = e.nativeEvent.contentOffset;
          if (traekAabent.current) afgoer(x);
          else retTilVist(x);
        }}
      >
        {sider.map((side, si) => {
          const erVist = si === indeks;
          return (
            <View key={side.id} testID={`foraelder-side-${side.id}`} style={[styles.side, { width: bredde }]}
              accessibilityElementsHidden={!erVist} importantForAccessibility={erVist ? 'auto' : 'no-hide-descendants'}>
              {si > 0 ? <View pointerEvents="none" style={styles.sideKant} /> : null}
              {side.raekke.slice(1).map((_, i) => (
                <View key={`bus-${i}`} pointerEvents="none"
                  style={[styles.bus, { left: kortX(bredde, i, side.idx) + CARD_W }]} />
              ))}
              {side.raekke.map((id, i) => {
                const x = kortX(bredde, i, side.idx);
                if (x + CARD_W < 0 || x > bredde) return null;
                const p = model.byId[id];
                if (!p) return null;
                const mig = id === meId ? (visForfar ? '★ DIN FORFAR' : '★ DIG') : null;
                const navn = (
                  <>
                    {mig ? <Mono size={visForfar ? Type.label.fontSize : 7.5} color={Colors.bordeaux} style={styles.mig}>{mig}</Mono> : null}
                    <Serif size={17} style={{ lineHeight: 18 }} numberOfLines={2}>{p.name}</Serif>
                    {kunAarstal(p) ? <Mono size={9} color={Colors.inkMuted} style={{ marginTop: 2 }}>{kunAarstal(p)}</Mono> : null}
                  </>
                );
                const titel = traeTitel(model, id);
                const titelLinje = titel
                  ? <BtnLabel size={10.5} color={Colors.bordeaux} numberOfLines={1} style={styles.titel}>{titel}</BtnLabel>
                  : null;
                if (i !== side.idx) {
                  return (
                    <Pressable key={id} disabled={!erVist} onPress={() => onSoeskende(id)} accessibilityRole="button"
                      accessibilityHint="Flytter visningen hertil"
                      style={[styles.kort, mig && styles.kortMig, { left: x, opacity: SOESKENDE_OPACITET }]}>
                      {navn}
                      {titelLinje}
                    </Pressable>
                  );
                }
                return (
                  <AnimeretKort key={id} ref={(el) => { kortRefs.current[id] = el as ViewInstance | null; }}
                    accessibilityRole="button" accessibilityLabel={kortTekst(model, sider, si)}
                    accessibilityActions={erVist ? handlinger : undefined}
                    onAccessibilityAction={(e) => {
                      const navnet = e.nativeEvent.actionName;
                      if (navnet.startsWith('vis-')) vaelg(navnet.slice(4));
                    }}
                    onLayout={() => kortLagtUd(id)}
                    onPress={() => router.push(`/person/${id}`)}
                    style={[styles.kort, mig && styles.kortMig, side.uenig && styles.kortMedPrikker, { left: x, opacity: opacitet }]}>
                    {navn}
                    {/* Samme linjer som søskendekortene, så navnet står i samme højde. Ved uenige udgaver
                        bruges pladsen til forbeholdet i stedet for titlen. */}
                    {side.uenig ? null : titelLinje}
                    {side.uenig ? <Mono size={8} color={Colors.danger} style={styles.uenig}>{UDGAVERNE_ER_UENIGE}</Mono> : null}
                    {side.uenig && side.udgave ? <Mono size={8} color={Colors.danger}>{side.udgave}</Mono> : null}
                  </AnimeretKort>
                );
              })}
            </View>
          );
        })}
      </ScrollView>
      {/* FAR/MOR over kortets øverste kant, så kortet har samme linjer som søskendekortene. Falmer med kortet;
          skærmlæseren hører rollen i kortets egen tekst. Noten står efter etiketten, falmer ikke og læses op. */}
      <View pointerEvents="none" testID="foraelder-etiketlinje"
        style={[styles.etiketLinje, note ? styles.etiketLinjeMedNote : { left: bredde / 2 - CARD_W / 2 + 14 }]}>
        <Animated.View testID="foraelder-etiket" accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
          style={[styles.etiket, { opacity: opacitet }]}>
          <Mono size={8} color={Colors.goldInk} style={{ letterSpacing: 8 * 0.12 }}>{sider[indeks]?.rolle.toUpperCase()}</Mono>
        </Animated.View>
        {note ? (
          <>
            <Mono size={9} color={Colors.inkMuted} accessibilityElementsHidden importantForAccessibility="no-hide-descendants">
              {' · '}
            </Mono>
            <Mono testID="foraelder-note" size={9} color={Colors.inkMuted} numberOfLines={1} adjustsFontSizeToFit
              style={styles.note}>{note}</Mono>
          </>
        ) : null}
      </View>
      {flere ? (
        <View pointerEvents="none" style={styles.prikker}>
          {sider.map((s, i) => {
            const prik = <View key={s.id} testID={i === indeks ? 'foraelder-prik-aktiv' : 'foraelder-prik'}
              style={[styles.prik, i === indeks && styles.prikAktiv]} />;
            return s.id === maalForaelder
              ? <View key={s.id} testID="foraelder-prik-glorie" style={styles.glorie}>{prik}</View>
              : prik;
          })}
        </View>
      ) : null}
    </View>
  );
}

const kortX = (bredde: number, i: number, idx: number) => bredde / 2 - CARD_W / 2 + (i - idx) * HSTEP;

function rolleAf(model: Model, id: string): ForaelderSide['rolle'] {
  const koen = model.byId[id]?.koen;
  return koen === 'mand' ? 'far' : koen === 'kvinde' ? 'mor' : 'forælder';
}

function kortTekst(model: Model, sider: Side[], i: number): string {
  const s = sider[i];
  const dele = [ROLLE[s.rolle], model.byId[s.id]?.name ?? ''];
  if (sider.length > 1) dele.push(`${i + 1} af ${sider.length}`);
  if (s.uenig) dele.push(UDGAVERNE_ER_UENIGE, ...(s.udgave ? [s.udgave] : []));
  return dele.join(', ');
}

// »Vis mor«; står flere sider med samme rolle, nævnes navn og position: »Vis mor, Else Brun, 3 af 3«.
function handlingTekst(model: Model, sider: Side[], s: Side): string {
  const tekst = `Vis ${s.rolle}`;
  if (sider.filter((x) => x.rolle === s.rolle).length < 2) return tekst;
  return `${tekst}, ${model.byId[s.id]?.name ?? ''}, ${sider.indexOf(s) + 1} af ${sider.length}`;
}

function fokuserKort(kort: ViewInstance | null | undefined) {
  const tag = kort && findNodeHandle(kort);
  if (tag != null) AccessibilityInfo.setAccessibilityFocus(tag);
}

const PRIK = 7;
const styles = StyleSheet.create({
  side: { height: CARD_H, overflow: 'hidden' },
  sideKant: { position: 'absolute', left: 0, top: 0, bottom: 0, width: 1, backgroundColor: Border.medium },
  bus: { position: 'absolute', top: CARD_H / 2 - 0.75, width: CARD_GAP, height: 1.5, backgroundColor: 'rgba(34,31,26,0.13)' },
  kort: {
    position: 'absolute', top: 0, width: CARD_W, height: CARD_H, backgroundColor: Colors.surfaceRaised,
    borderWidth: 1.5, borderColor: Border.medium, borderRadius: 15, paddingHorizontal: 14, justifyContent: 'center', ...Shadow.card,
  },
  kortMig: { borderColor: Colors.bordeaux, borderWidth: 2 },
  // Kun når udgaverne er uenige: de ekstra linjer under navnet må ikke ramme prikkerne.
  kortMedPrikker: { paddingBottom: PRIK + 6 },
  mig: { position: 'absolute', top: 6, right: 9, letterSpacing: 0.8 },
  // Lige over kortets kant, i mellemrummet til rækken ovenover (GAP_V = 34 pt).
  etiketLinje: { position: 'absolute', top: -ETIKET_OVER_KORT, flexDirection: 'row' },
  etiketLinjeMedNote: { left: 8, right: 8, justifyContent: 'center' },
  etiket: { flexShrink: 0 },
  note: { flexShrink: 1, letterSpacing: 9 * 0.04 },
  uenig: { marginTop: 3, letterSpacing: 0.4, textTransform: 'uppercase' },
  titel: { marginTop: 7, fontFamily: Fonts.sansMedium },
  prikker: {
    position: 'absolute', left: 0, right: 0, top: CARD_H - PRIK - 8, flexDirection: 'row', justifyContent: 'center',
    alignItems: 'center', gap: 6,
  },
  prik: {
    width: PRIK, height: PRIK, borderRadius: PRIK / 2, borderWidth: 1,
    backgroundColor: Colors.surfaceSunken, borderColor: Colors.inkMutedOnInverse,
  },
  prikAktiv: { backgroundColor: Colors.inkMuted, borderColor: Colors.inkMuted },
  glorie: { padding: 2, borderRadius: PRIK, backgroundColor: 'rgba(101,93,79,0.18)' },
});
