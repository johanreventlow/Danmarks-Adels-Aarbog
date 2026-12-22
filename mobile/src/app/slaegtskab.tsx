// Er vi i familie? (README §5.4) — tro port af v2-designet (linje 546-597).
// To person-felter A & B (→ person-vælger M1), "sæt mig"-genvej, mørkt resultat-kort med
// relations-etiket + fælles ane, og "Forbindelsen, trin for trin"-tidslinje (A → LCA → B).
import { useFocusEffect, useLocalSearchParams, useRouter } from 'expo-router';
import { useCallback, useMemo, useRef, useState } from 'react';
import { AccessibilityInfo, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { LoadGate } from '@/components/LoadGate';
import { PersonPicker } from '@/components/PersonPicker';
import { TopBar } from '@/components/TopBar';
import { Body, Kicker, Mono, Serif } from '@/components/Typography';
import { BEGYND_MED_AFDOED, computeRelationship, ingenForbindelseTekst, trinLed, uenighedsTekst, type RelationLine, type RelationResult } from '@daa/core';
import type { Konfidens } from '@/data/types';
import { chooseMeSlot } from '@/lib/relateSlot';
import { selectMeId, useStore } from '@/store/useStore';
import { Border, Colors, Fonts, Radius, Shadow, Space } from '@/theme/tokens';

// Sandsynlig/formodet/omstridt vises som usikre; sikker/uangivet flages ikke.
function konfTekst(k?: Konfidens): string {
  return k === 'omstridt' ? 'omstridt' : k === 'formodet' ? 'formodet' : k === 'sandsynlig' ? 'sandsynligt' : '';
}

// Core tæller veje med uangivet/'sikker' på hvert led. Sandsynlig/formodet/omstridt
// er ikke sikker bekræftelse, heller ikke som alternativ til den viste usikre sti.
function korroborationsTekst(rel: RelationResult): string {
  const p = rel.lines[0];
  if (!p) return '';
  if (p.uafhaengige >= 2) return `Bekræftet ad ${p.uafhaengige} uafhængige linjer`;
  if (rel.alternativSolidLinje) return 'Bekræftet ad en anden, sikker linje';
  return '';
}

export default function RelateScreen() {
  const insets = useSafeAreaInsets();
  const router = useRouter();
  const { a: aParam, b: bParam } = useLocalSearchParams<{ a?: string; b?: string }>();
  const anvendt = useRef<{ a?: string; b?: string } | null>(null);
  useFocusEffect(useCallback(() => {
    const a = typeof aParam === 'string' ? aParam : undefined;
    const b = typeof bParam === 'string' ? bParam : undefined;
    // Et link anvendes én gang: hverken et genbesøg eller en genindlæsning må overskrive det, læseren har valgt siden.
    if (anvendt.current && anvendt.current.a === a && anvendt.current.b === b) return;
    anvendt.current = { a, b };
    if (a === undefined && b === undefined) return;
    const { canonicalId } = useStore.getState();
    // Linket bestemmer begge felter, som på web: ?a=7 giver et tomt andet felt, ikke en tidligere valgt person.
    useStore.setState({ relA: a ? canonicalId(a) : null, relB: b ? canonicalId(b) : null });
  }, [aParam, bParam]));
  const model = useStore((s) => s.model);
  const relA = useStore((s) => s.relA);
  const relB = useStore((s) => s.relB);
  const setRelA = useStore((s) => s.setRelA);
  const setRelB = useStore((s) => s.setRelB);
  const meId = useStore(selectMeId);
  const [picking, setPicking] = useState<'A' | 'B' | null>(null);

  const a = relA && model ? model.byId[relA] : null;
  const b = relB && model ? model.byId[relB] : null;
  const rel = useMemo(
    () => (model && a && b ? computeRelationship(model, a.id, b.id) : null),
    [model, a, b],
  );
  const me = meId && model ? model.byId[meId] : null;
  const meSlot = me && meId ? chooseMeSlot(a?.id ?? null, b?.id ?? null, meId) : null;
  // Trinene følger den nærmeste vej, til læseren vælger en anden; valget hører til parret (#820, lav 10).
  const [valgtVej, setValgtVej] = useState<{ par: string; lcaId: string } | null>(null);
  const par = `${relA}|${relB}`;
  const vej = rel?.found && valgtVej?.par === par ? rel.lines.slice(1).find((l) => l.lcaId === valgtVej.lcaId) : undefined;
  const trin = vej?.steps ?? rel?.steps ?? [];
  // Trinene skifter længere nede på skærmen, så skærmlæseren får valget sagt.
  const vaelgVej = (l: RelationLine | null) => {
    setValgtVej(l ? { par, lcaId: l.lcaId } : null);
    const forklaring = model && l ? uenighedsTekst(model, l) : null;
    AccessibilityInfo.announceForAccessibilityWithOptions(l ? `Trinene viser nu: ${l.label} via ${l.aner[0]}.${forklaring ? ` ${forklaring}` : ''}` : 'Trinene viser nu den nærmeste vej.', { queue: true });
  };
  const korrob = rel && rel.found ? korroborationsTekst(rel) : '';
  const ingen = model && rel && !rel.found && a && b ? ingenForbindelseTekst(model, a.id, b.id) : null;

  // R38-30: svaret kommer længere nede på skærmen, så VoiceOver og TalkBack får det sagt. Kun et nyt svar siges, ikke
  // det samme igen ved et genbesøg, og kun når skærmen er fremme.
  const linje = rel?.found ? rel.lines[0] : null;
  const forbehold = !linje?.usikker ? '' : linje.weakestKonfidens === 'omstridt' ? 'Omstridt: ' : 'Sandsynligvis ';
  const uenighed = model && linje ? uenighedsTekst(model, linje) : null;
  const vejUenighed = model && vej ? uenighedsTekst(model, vej) : null;
  const svar = !a || !b || !rel ? '' : ingen ? `${ingen.overskrift}. ${ingen.tekst}` : `${forbehold}${rel.label}. ${a.name} og ${b.name}.${uenighed ? ` ${uenighed}` : ''}`;
  const sagt = useRef('');
  useFocusEffect(useCallback(() => {
    // Et link sætter sit par i storen i samme omgang: så hører svaret her til det forrige par og må ikke siges.
    const nu = useStore.getState();
    if (nu.relA !== relA || nu.relB !== relB) return;
    if (svar && svar !== sagt.current) AccessibilityInfo.announceForAccessibilityWithOptions(svar, { queue: true });
    sagt.current = svar;
  }, [svar, relA, relB]));

  return (
    <LoadGate header={<TopBar title="Er vi i familie?" />}>
      <ScrollView style={{ flex: 1 }} contentContainerStyle={{ padding: 18, paddingTop: Space[4], paddingBottom: insets.bottom + 80 }}>
        {/* Sæt mig som den ledige/relevante person — udfylder A hvis tom, ellers B (se relateSlot.ts) */}
        {meSlot ? (
          <Pressable accessibilityRole="button" style={styles.meShortcut} onPress={() => (meSlot === 'A' ? setRelA(meId!) : setRelB(meId!))}>
            <Body size={12.5} color={Colors.bordeaux} style={{ fontFamily: Fonts.sansSemi }}>
              ★ Sæt mig ({me!.name}) som {meSlot === 'A' ? 'første' : 'anden'} person
            </Body>
          </Pressable>
        ) : null}

        {/* A & B felter */}
        <View style={{ flexDirection: 'row', alignItems: 'stretch', gap: 10 }}>
          <PersonField plads="Første person" label={a?.name} init={a ? a.name[0]?.toUpperCase() : '?'} onPress={() => setPicking('A')} />
          <View style={{ justifyContent: 'center' }}>
            <Serif size={20} italic color={Colors.goldInk} style={{ fontFamily: Fonts.serifItalic }}>&</Serif>
          </View>
          <PersonField plads="Anden person" label={b?.name} init={b ? b.name[0]?.toUpperCase() : '?'} onPress={() => setPicking('B')} />
        </View>

        {/* Resultat-kort */}
        {rel ? (
          <View style={styles.result}>
            <Mono size={9.5} color={Colors.goldOnInverse} style={{ letterSpacing: 9.5 * 0.16, textTransform: 'uppercase' }}>Slægtskab</Mono>
            <Serif size={25} color={Colors.inkOnInverse} style={{ marginTop: 7, lineHeight: 27, textAlign: 'center' }}>{ingen ? ingen.overskrift : rel.label}</Serif>
            {ingen ? (
              <Body size={12.5} color={Colors.inkMutedOnInverse} style={{ marginTop: 8, textAlign: 'center' }}>
                {ingen.tekst}
              </Body>
            ) : null}
            {rel.found && rel.lines[0]?.aner.length ? (
              <Body size={12.5} color={Colors.inkMutedOnInverse} style={{ marginTop: 8 }}>
                {rel.lines[0].multiplicitet > 1 ? 'Fælles aner' : 'Fælles ane'}: {rel.lines[0].aner.join(' · ')}
              </Body>
            ) : null}
            {rel.found && rel.lines[0]?.usikker ? (
              <Body size={11.5} color={Colors.goldOnInverse} style={{ marginTop: 7, textAlign: 'center' }}>
                ⚠ Forbindelsen går gennem et {konfTekst(rel.lines[0].weakestKonfidens)} led
              </Body>
            ) : null}
            {uenighed ? (
              <Body size={12.5} color={Colors.goldOnInverse} style={{ marginTop: 8, textAlign: 'center' }}>{uenighed}</Body>
            ) : null}
            {korrob ? (
              <Body size={11.5} color="#a9c2a0" style={{ marginTop: 7, textAlign: 'center' }}>
                ✓ {korrob}
              </Body>
            ) : null}
          </View>
        ) : (
          <View style={styles.resultEmpty}>
            <Body size={13} color={Colors.inkMuted}>Vælg to personer for at finde slægtskabet.</Body>
          </View>
        )}

        {/* Øvrige linjer — i en sammengift slægt er to personer ofte beslægtet ad flere veje. */}
        {rel && rel.found && rel.lines.length > 1 ? (
          <View style={styles.alsoBox}>
            <Kicker size={9.5} style={{ marginBottom: 6, letterSpacing: 9.5 * 0.14 }}>Også beslægtet</Kicker>
            {rel.lines.slice(1).map((l) => (
              <Pressable key={l.lcaId} accessibilityRole="button" accessibilityState={{ selected: vej === l }} accessibilityHint="Viser trinene ad denne vej"
                onPress={() => vaelgVej(vej === l ? null : l)} style={[styles.alsoRow, vej === l && styles.alsoRowValgt]}>
                <Serif size={14} style={{ flex: 1, lineHeight: 16 }}>{l.label}</Serif>
                {l.usikker ? <Mono size={8} color={Colors.bordeaux} style={{ flexShrink: 0, textTransform: 'uppercase', letterSpacing: 0.5 }}>{konfTekst(l.weakestKonfidens)}</Mono> : null}
                <Body size={11} color={Colors.inkMuted} style={{ flexShrink: 0 }}>via {l.aner.join(' · ')}</Body>
              </Pressable>
            ))}
          </View>
        ) : null}

        {/* Trin for trin */}
        {trin.length ? (
          <View style={{ marginTop: 20 }}>
            <Kicker size={9.5} style={{ marginBottom: 4, letterSpacing: 9.5 * 0.14 }}>Forbindelsen, trin for trin</Kicker>
            {vej ? (
              <Pressable accessibilityRole="button" onPress={() => vaelgVej(null)} style={{ minHeight: 44, justifyContent: 'center' }}>
                <Body size={12.5} color={Colors.bordeaux}>{vej.label} via {vej.aner[0]}. Vis den nærmeste vej igen</Body>
              </Pressable>
            ) : null}
            {vejUenighed ? <Body size={12.5} color={Colors.inkSecondary} style={{ marginBottom: 8 }}>{vejUenighed}</Body> : null}
            {trin.map((s, i) => {
              const linkKonf = i < trin.length - 1 ? konfTekst(trin[i + 1]?.edgeKonfidens) : '';
              return (
                <View key={`${s.id}-${i}`}>
                  <View style={styles.stepRow}>
                    <View style={styles.dotCol}>
                      <View style={[styles.dot, { backgroundColor: s.isLca ? Colors.gold : Colors.bordeaux, borderColor: s.isLca ? Colors.gold : 'rgba(136,26,51,0.25)' }]} />
                    </View>
                    <Pressable accessibilityRole="link" onPress={() => router.push(`/person/${s.id}`)} style={[styles.stepCard, s.isLca ? styles.stepCardLca : styles.stepCardNormal]}>
                      <View style={{ flex: 1, minWidth: 0 }}>
                        <Serif size={17} style={{ lineHeight: 18 }}>{s.name}</Serif>
                        {s.years ? <Mono size={9.5} color={Colors.inkMuted} style={{ marginTop: 2 }}>{s.years}</Mono> : null}
                      </View>
                      {s.isLca ? <Mono size={8} color={Colors.goldInk} style={{ letterSpacing: 0.6, textTransform: 'uppercase' }}>Fælles ane</Mono> : null}
                    </Pressable>
                  </View>
                  {i < trin.length - 1 ? (
                    <View style={styles.stepLink}>
                      <View style={styles.stepArrow} />
                      {trinLed(trin, i + 1) ? (
                        <Body size={12} color={Colors.inkSecondary} style={{ flexShrink: 1 }}>{trinLed(trin, i + 1)}</Body>
                      ) : null}
                      {linkKonf ? (
                        <Mono size={8} color={Colors.bordeaux} style={{ textTransform: 'uppercase', letterSpacing: 0.5 }}>{linkKonf} led</Mono>
                      ) : null}
                    </View>
                  ) : null}
                </View>
              );
            })}
          </View>
        ) : null}
      </ScrollView>

      <PersonPicker
        visible={picking !== null}
        title={picking === 'A' ? 'Vælg første person' : 'Vælg anden person'}
        raadVedIngen={BEGYND_MED_AFDOED}
        onClose={() => setPicking(null)}
        onPick={(id) => {
          if (picking === 'A') setRelA(id);
          else if (picking === 'B') setRelB(id);
          setPicking(null);
        }}
      />
    </LoadGate>
  );
}

function PersonField({ plads, label, init, onPress }: { plads: 'Første person' | 'Anden person'; label?: string; init?: string; onPress: () => void }) {
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={label ? `${plads}: ${label}. Skift` : `Vælg ${plads.toLowerCase()}`} style={styles.field} onPress={onPress}>
      <View style={styles.fieldAvatar}><Serif size={20} color={Colors.bordeaux}>{init ?? '?'}</Serif></View>
      <Serif size={17} style={{ marginTop: 9, lineHeight: 18, textAlign: 'center' }}>{label ?? 'Vælg person'}</Serif>
      <Body size={11} color={Colors.bordeaux} style={{ marginTop: 6, fontFamily: Fonts.sansSemi }}>{label ? 'skift ▾' : 'vælg ▾'}</Body>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  meShortcut: {
    alignItems: 'center',
    marginBottom: 12,
    backgroundColor: Colors.bordeauxTint,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: 'rgba(136,26,51,0.2)',
    borderRadius: Radius.field,
    paddingVertical: 10,
  },
  field: {
    flex: 1,
    backgroundColor: Colors.surfaceRaised,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: Border.light,
    borderRadius: 14,
    padding: 14,
    alignItems: 'center',
    ...Shadow.card,
  },
  fieldAvatar: {
    width: 48, height: 48, borderRadius: Radius.round, backgroundColor: Colors.surfaceSunken,
    borderWidth: StyleSheet.hairlineWidth, borderColor: Border.faint, alignItems: 'center', justifyContent: 'center',
  },
  result: { marginTop: 18, backgroundColor: Colors.surfaceInverse, borderRadius: 14, paddingVertical: 18, paddingHorizontal: 18, alignItems: 'center' },
  resultEmpty: { marginTop: 18, backgroundColor: Colors.surfaceRaised, borderRadius: 14, padding: 18, alignItems: 'center', borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light },
  alsoBox: { marginTop: 14, backgroundColor: Colors.surfaceRaised, borderRadius: 12, paddingVertical: 12, paddingHorizontal: 14, borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light },
  alsoRow: { flexDirection: 'row', alignItems: 'center', gap: 10, paddingVertical: 5, minHeight: 44 },
  alsoRowValgt: { backgroundColor: Colors.bordeauxTint, borderRadius: 8, paddingHorizontal: 8, marginHorizontal: -8 },
  stepRow: { flexDirection: 'row', alignItems: 'center', gap: 13, paddingVertical: 3 },
  dotCol: { width: 26, alignItems: 'center' },
  dot: { width: 11, height: 11, borderRadius: Radius.round, borderWidth: 2 },
  stepCard: { flex: 1, flexDirection: 'row', alignItems: 'center', gap: 8, borderRadius: 11, paddingVertical: 10, paddingHorizontal: 13, borderWidth: StyleSheet.hairlineWidth },
  stepCardNormal: { backgroundColor: Colors.surfaceRaised, borderColor: Border.light },
  stepCardLca: { backgroundColor: '#f3ecdb', borderColor: 'rgba(185,160,106,0.5)' },
  // Strækker sig med ordet ved siden af (»far til …«, #444), så stregen forbinder kortene.
  stepArrow: { marginLeft: 12, width: 2, minHeight: 9, alignSelf: 'stretch', backgroundColor: Colors.lineStrong },
  stepLink: { flexDirection: 'row', alignItems: 'center', gap: 8 },
});
