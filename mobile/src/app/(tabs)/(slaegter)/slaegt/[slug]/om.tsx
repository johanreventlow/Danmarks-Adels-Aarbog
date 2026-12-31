// Om slægten (README §5.6). Bygget fra bunden (billeder-i-narrativer 2026-07-05, Slice C4) —
// tidligere en hårdkodet pladsholder uden datahentning; nu en port af web/src/data/public.ts's
// fetchAbout-mønster. Hver linje/"Generelt" kan have flere udgaver (Slice C3's edition-faner) —
// pickPreferredBio vælger én pr. subjekt. NarrativRenderer (Slice C1) giver ##-overskrifter/
// linjeskift/indlejrede billeder i selve prosaen, ikke kun rå tekst. 6e: hvert afsnit nævner sin udgave (»§ Kilde:
// DAA 2018-20«), så linjeafsnit fra forskellige udgaver ikke står umærkede side om side (som web's AboutView).
import { skrivesOgsaa } from '@daa/core';
import { useLocalSearchParams } from 'expo-router';
import { useEffect, useRef, useState } from 'react';
import { AccessibilityInfo, Platform, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { LoadGate } from '@/components/LoadGate';
import { TopBar } from '@/components/TopBar';
import { NarrativRenderer } from '@/components/NarrativRenderer';
import { Body, BtnLabel, Mono, Serif } from '@/components/Typography';
import { fetchAbout, indledningKilde, type AboutSection } from '@/data/about';
import { findSlaegt, slaegtsId } from '@/data/slaegter';
import { useStore } from '@/store/useStore';
import { Border, Colors, Radius } from '@/theme/tokens';

const LANGSOMT_MS = 10_000;

export default function AboutScreen() {
  const { slug } = useLocalSearchParams<{ slug: string }>();
  const slaegt = useStore((s) => findSlaegt(slug, s.slaegter));
  const slaegtId = useStore((s) => slaegtsId(s.model, s.slaegter, slug));
  const ogsaa = useStore((s) => skrivesOgsaa(slaegtId === null ? undefined : s.model?.navneformer?.[slaegtId]));
  const klar = useStore((s) => s.status === 'ready');
  const [sections, setSections] = useState<AboutSection[] | null>(null);
  // En fejlet hentning er ikke »ingen indledning« (#820, R38-12).
  const [fejl, setFejl] = useState<string | null>(null);
  const [forsoeg, setForsoeg] = useState(0);
  const monteret = useRef(true);
  const faerdig = useRef(false); // et sent svar er landet: intet forsøg må melde fejl bagefter
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);
  useEffect(() => {
    if (!klar || slaegtId === null) return;
    let nyeste = true; // en fejl fra et ældre forsøg tæller ikke, men et sent svar gør
    const meld = (tekst: string) => {
      if (!nyeste || faerdig.current) return;
      setFejl(tekst);
      if (Platform.OS === 'ios') AccessibilityInfo.announceForAccessibilityWithOptions(tekst, { queue: true });
    };
    setFejl(null);
    const t = setTimeout(() => meld('Det tager længere end normalt at hente indledningen.'), LANGSOMT_MS);
    fetchAbout(slaegtId).then(
      (s) => { clearTimeout(t); faerdig.current = true; if (monteret.current) { setSections(s); setFejl(null); } },
      () => { clearTimeout(t); meld('Indledningen kunne ikke hentes.'); },
    );
    return () => { nyeste = false; clearTimeout(t); };
  }, [forsoeg, klar, slaegtId]);

  return (
    <View style={{ flex: 1 }}>
      <TopBar title="Om slægten" />
      <LoadGate>
        <ScrollView style={{ flex: 1 }} contentContainerStyle={{ padding: 22, paddingBottom: 40 }}>
          <Serif size={34} style={{ lineHeight: 35 }}>Slægten {slaegt?.navn}</Serif>
          {ogsaa ? <Body size={15} color={Colors.inkMuted} style={{ marginTop: 6 }}>{ogsaa}</Body> : null}
          <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 8, letterSpacing: 10 * 0.1, textTransform: 'uppercase' }}>
            Indledning til stamtavlen · Danmarks Adels Aarbog
          </Mono>
          <View style={styles.rule} />

          {klar && slaegtId === null ? (
            // Hverken listen eller modellen siger, hvilken slægt det er: hent intet frem for alle slægters tekster.
            <View>
              <Body size={13} color={Colors.inkMuted} accessibilityLiveRegion="polite">Slægterne kunne ikke hentes.</Body>
              <Pressable accessibilityRole="button" onPress={() => { void useStore.getState().load(); }} style={{ minHeight: 44, justifyContent: 'center', alignSelf: 'flex-start' }}>
                <BtnLabel color={Colors.bordeaux}>Prøv igen</BtnLabel>
              </Pressable>
            </View>
          ) : fejl && !sections ? (
            <View>
              <Body size={13} color={Colors.inkMuted} accessibilityLiveRegion="polite">{fejl}</Body>
              <Pressable accessibilityRole="button" onPress={() => setForsoeg((n) => n + 1)} style={{ minHeight: 44, justifyContent: 'center', alignSelf: 'flex-start' }}>
                <BtnLabel color={Colors.bordeaux}>Prøv igen</BtnLabel>
              </Pressable>
            </View>
          ) : sections == null ? (
            <Body size={13} color={Colors.inkMuted}>Henter…</Body>
          ) : sections.length === 0 ? (
            <View style={styles.placeholder}>
              <Body size={13} color={Colors.inkMuted} style={{ lineHeight: 13 * 1.5 }}>
                Der er endnu ikke lagt en indledning ind for slægten.
              </Body>
            </View>
          ) : (
            sections.map((s) => (
              <View key={s.lineageId ?? 'slaegt'} style={{ marginBottom: 22 }}>
                {s.lineageId ? <Serif size={22} color={Colors.bordeaux} style={{ marginBottom: 8 }}>Om {s.lineageNavn ?? `linje ${s.lineageKode}`}</Serif> : null}
                <NarrativRenderer tekst={s.tekst} size={14} color={Colors.ink} />
                <Mono size={10.5} color={Colors.inkMuted} style={{ marginTop: 8 }}>
                  <Serif size={14} color={Colors.bordeaux}>§ </Serif>{indledningKilde(s)}
                </Mono>
              </View>
            ))
          )}
        </ScrollView>
      </LoadGate>
    </View>
  );
}

const styles = StyleSheet.create({
  rule: { height: 1, backgroundColor: Border.medium, marginVertical: 18 },
  placeholder: {
    borderWidth: 1,
    borderStyle: 'dashed',
    borderColor: 'rgba(34,31,26,0.2)',
    borderRadius: Radius.field,
    padding: 16,
    backgroundColor: Colors.surfaceRaised,
  },
});
