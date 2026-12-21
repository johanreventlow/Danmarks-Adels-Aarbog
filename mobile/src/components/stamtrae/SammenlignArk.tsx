import { useEffect, useEffectEvent, useMemo, useRef, useState, type RefObject } from 'react';
import {
  AccessibilityInfo, findNodeHandle, Modal, Platform, Pressable, ScrollView, StyleSheet,
  View, type ScrollViewInstance, type ViewInstance,
} from 'react-native';
import { useShallow } from 'zustand/react/shallow';
import { DitSlaegtsSvar, DitSlaegtsvej } from '@/components/DitSlaegtsvej';
import { PersonPicker } from '@/components/PersonPicker';
import { TastaturRamme } from '@/components/TastaturRamme';
import { Body, BtnLabel, Kicker, Serif } from '@/components/Typography';
import { sammenlignSvar, type StartEtiket } from '@/data/ditStamtrae';
import { gaaTilForslag, type GaaTilForslag } from '@/data/gaaTilForslag';
import { traeSlot } from '@/data/hjem';
import { selectMeId, useStore } from '@/store/useStore';
import { Border, Colors, NavigationSize, Space, Type } from '@/theme/tokens';

type Props = {
  visible: boolean;
  fraId: string | null;
  tilId: string | null;
  startEtiket: StartEtiket;
  offlineTilMangler: boolean;
  fokusTrinId?: string | null;
  startScrollY?: number;
  fraForslag?: GaaTilForslag[];
  onVaelgFra: (id: string) => void;
  onVaelgTil: (id: string | null) => void;
  onTrin: (id: string, scrollY: number) => void;
  onVisTil: (id: string) => void;
  onLuk: () => void;
  onLukket?: () => void;
  onGenoptaget?: () => void;
};

function givFokus(node: ViewInstance | null) {
  const tag = node && findNodeHandle(node);
  if (tag != null) AccessibilityInfo.setAccessibilityFocus(tag);
}

export function SammenlignArk(props: Props) {
  const { visible, onLuk, onLukket } = props;
  const titel = useRef<ViewInstance>(null);
  const varSynlig = useRef(visible);
  const meldLukket = useEffectEvent(() => onLukket?.());
  // Indholdet bliver stående, mens arket glider ned (iOS tegner modalen til onDismiss), og nulstilles ved næste åbning.
  const [forrigeSynlig, setForrigeSynlig] = useState(visible);
  const [aabningNr, setAabningNr] = useState(0);
  if (visible !== forrigeSynlig) {
    setForrigeSynlig(visible);
    if (visible) setAabningNr((n) => n + 1);
  }

  useEffect(() => {
    const lukket = varSynlig.current && !visible;
    varSynlig.current = visible;
    if (Platform.OS !== 'android' || !lukket) return;
    const frame = requestAnimationFrame(() => meldLukket());
    return () => cancelAnimationFrame(frame);
  }, [visible]);

  return (
    <Modal
      visible={visible}
      presentationStyle="pageSheet"
      animationType="slide"
      allowSwipeDismissal
      onRequestClose={onLuk}
      onDismiss={Platform.OS === 'ios' ? onLukket : undefined}
      backdropColor={Colors.surfaceGround}
      onShow={() => givFokus(titel.current)}>
      <ArkIndhold key={aabningNr} {...props} titel={titel} />
    </Modal>
  );
}

type Felt = 'Fra' | 'Til';

function ArkIndhold({
  fraId, tilId, startEtiket, offlineTilMangler, fokusTrinId, startScrollY, fraForslag,
  onVaelgFra, onVaelgTil, onTrin, onVisTil, onLuk, onGenoptaget, titel,
}: Props & { titel: RefObject<ViewInstance | null> }) {
  const model = useStore((s) => s.model);
  const forslagsgrundlag = useStore(useShallow((s) => fraForslag ? null : {
    meId: selectMeId(s),
    meRolle: s.meRolle,
    rootId: s.rootId,
    senestSet: traeSlot(s, 'dit').senestSet,
  }));
  const forslag = useMemo(() => {
    if (fraForslag) return fraForslag;
    if (!model || !forslagsgrundlag) return [];
    const { meId, meRolle, rootId, senestSet } = forslagsgrundlag;
    const mig = meId ? model.byId[meId] : undefined;
    const hjem = mig ? {
      id: mig.id, etiket: meRolle === 'forfar' ? '★ Min forfar' : '★ Mig', undertekst: mig.name,
    } : null;
    return gaaTilForslag(model, { hjem, rootId, senestSet });
  }, [fraForslag, forslagsgrundlag, model]);
  const resultat = useMemo(() => sammenlignSvar(model, fraId, tilId, startEtiket), [model, fraId, tilId, startEtiket]);
  const svar = resultat.art === 'foer-valg' ? 'Vælg Fra og Til for at se slægtskabet.' : resultat.svar;
  const trin = resultat.art === 'blod' || resultat.art === 'aegteskab' ? resultat.trin : [];
  const fra = fraId ? model?.byId[fraId] : undefined;
  const til = model && tilId ? model.byId[model.canonicalIdById?.[tilId] ?? tilId] : undefined;
  const [soegefelt, setSoegefelt] = useState<Felt | null>(null);
  const [feltTilFokus, setFeltTilFokus] = useState<Felt | null>(null);
  const fraKnap = useRef<ViewInstance>(null);
  const tilKnap = useRef<ViewInstance>(null);

  const scroll = useRef<ScrollViewInstance>(null);
  const scrollY = useRef(startScrollY ?? 0);
  const trinKnap = useRef<ViewInstance>(null);
  const [genoptagelse] = useState(() => fokusTrinId || startScrollY !== undefined
    ? { id: fokusTrinId, y: startScrollY ?? 0 }
    : null);
  const [harLayout, setHarLayout] = useState(false);
  const [harIndhold, setHarIndhold] = useState(false);
  const meldGenoptaget = useEffectEvent(() => onGenoptaget?.());

  useEffect(() => {
    if (!genoptagelse || !harLayout || !harIndhold) return;
    scroll.current?.scrollTo({ y: genoptagelse.y, animated: false });
    const frame = requestAnimationFrame(() => {
      givFokus(trinKnap.current);
      meldGenoptaget();
    });
    return () => cancelAnimationFrame(frame);
  }, [genoptagelse, harLayout, harIndhold]);

  useEffect(() => {
    if (!feltTilFokus || soegefelt) return;
    const frame = requestAnimationFrame(() => {
      givFokus(feltTilFokus === 'Fra' ? fraKnap.current : tilKnap.current);
    });
    return () => cancelAnimationFrame(frame);
  }, [feltTilFokus, soegefelt]);

  const forrigeSvar = useRef({ art: resultat.art, svar });
  useEffect(() => {
    if (soegefelt) return;
    const forrige = forrigeSvar.current;
    forrigeSvar.current = { art: resultat.art, svar };
    if (Platform.OS === 'ios' && (forrige.art !== resultat.art || forrige.svar !== svar)) {
      AccessibilityInfo.announceForAccessibility(svar);
    }
  }, [resultat.art, soegefelt, svar]);

  function aabnSoegning(felt: Felt) {
    setFeltTilFokus(null);
    setSoegefelt(felt);
  }

  return (
    <TastaturRamme>
      <View style={styles.ark}>
        <View style={styles.titellinje}>
          <View ref={genoptagelse ? undefined : titel} accessible accessibilityRole="header" accessibilityLabel="Find familieforbindelse"
            style={styles.titel}>
            <Serif size={Type.title.fontSize}>Find familieforbindelse</Serif>
          </View>
          <Pressable accessibilityRole="button" onPress={onLuk} style={[styles.knap, styles.centreret]}>
            <BtnLabel color={Colors.bordeaux}>Luk</BtnLabel>
          </Pressable>
        </View>
        <ScrollView
          style={soegefelt ? styles.skjult : styles.fyld}
          contentContainerStyle={styles.indhold}
          ref={scroll}
          keyboardShouldPersistTaps="handled"
          scrollEventThrottle={16}
          onScroll={(event) => { scrollY.current = event.nativeEvent.contentOffset.y; }}
          onLayout={genoptagelse ? () => setHarLayout(true) : undefined}
          onContentSizeChange={genoptagelse ? () => setHarIndhold(true) : undefined}>
          <View style={styles.felter}>
            <Personfelt felt="Fra" navn={fra?.name} knap={fraKnap} onSkift={() => aabnSoegning('Fra')} />
            <Personfelt felt="Til" navn={til?.name} knap={tilKnap} onSkift={() => aabnSoegning('Til')}
              onRyd={til || offlineTilMangler ? () => onVaelgTil(null) : undefined} />
            {offlineTilMangler && !til && <Body>Personen findes ikke i eksempeldata. Målet bruges, når de rigtige data er klar.</Body>}
          </View>
          <DitSlaegtsSvar svar={svar} trin={trin} visLed={resultat.art === 'blod'} liveRegion={Platform.OS === 'android'} />
          {trin.length > 0 && (
            <DitSlaegtsvej
              trin={trin}
              startEtiket={startEtiket}
              onTrin={(id) => onTrin(id, scrollY.current)}
              fokusTrinId={genoptagelse?.id}
              fokusTrinRef={trinKnap}
              liveRegion={false}
            />
          )}
          {til && (
            <Pressable accessibilityRole="button" onPress={() => onVisTil(til.id)} style={[styles.knap, styles.visITrae]}>
              <Body color={Colors.bordeaux}>{`Vis ${til.name} i træet`}</Body>
            </Pressable>
          )}
        </ScrollView>
        {soegefelt && (
          <PersonPicker
            inline
            visible
            title={`Vælg ${soegefelt}`}
            forslag={forslag}
            onClose={() => {
              setFeltTilFokus(soegefelt);
              setSoegefelt(null);
            }}
            onPick={(id) => {
              if (soegefelt === 'Fra') onVaelgFra(id);
              else onVaelgTil(id);
              setSoegefelt(null);
            }}
          />
        )}
      </View>
    </TastaturRamme>
  );
}

function Personfelt({ felt, navn, knap, onSkift, onRyd }: {
  felt: Felt;
  navn?: string;
  knap: RefObject<ViewInstance | null>;
  onSkift: () => void;
  onRyd?: () => void;
}) {
  return (
    <View style={styles.personfelt}>
      <Pressable
        ref={knap}
        accessibilityRole="button"
        accessibilityLabel={navn ? `${felt}: ${navn}. Skift` : `${felt}: vælg person`}
        style={styles.skiftPerson}
        onPress={onSkift}>
        <View style={styles.person}>
          <Kicker color={Colors.goldInk}>{felt.toUpperCase()}</Kicker>
          <Serif size={Type.name.fontSize}>{navn ?? 'Vælg person'}</Serif>
        </View>
        <BtnLabel color={Colors.bordeaux}>Skift</BtnLabel>
      </Pressable>
      {onRyd && (
        <Pressable accessibilityRole="button" accessibilityLabel="Ryd valget" onPress={onRyd}
          style={[styles.knap, styles.centreret, styles.ryd]}>
          <BtnLabel size={Type.name.fontSize} color={Colors.inkMuted}>×</BtnLabel>
        </Pressable>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  ark: { flex: 1, backgroundColor: Colors.surfaceGround },
  fyld: { flex: 1 },
  skjult: { display: 'none' },
  titellinje: {
    flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between',
    paddingHorizontal: Space[4], paddingVertical: Space[2],
    borderBottomWidth: StyleSheet.hairlineWidth, borderColor: Border.medium,
  },
  indhold: { paddingHorizontal: Space[4], paddingVertical: Space[4] },
  titel: { flex: 1, paddingRight: Space[2] },
  felter: { marginBottom: Space[4] },
  personfelt: {
    flexDirection: 'row', alignItems: 'center',
    borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.medium,
  },
  skiftPerson: {
    flex: 1, flexDirection: 'row', alignItems: 'center', gap: Space[3],
    minHeight: NavigationSize.pressTarget, paddingVertical: Space[2],
  },
  person: { flex: 1 },
  knap: { minHeight: NavigationSize.pressTarget, minWidth: NavigationSize.pressTarget, justifyContent: 'center' },
  centreret: { alignItems: 'center' },
  ryd: { width: NavigationSize.pressTarget, height: NavigationSize.pressTarget },
  visITrae: { marginTop: Space[3] },
});
