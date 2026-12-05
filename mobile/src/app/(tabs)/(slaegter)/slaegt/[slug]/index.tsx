import { Ionicons } from '@expo/vector-icons';
import { useLocalSearchParams, useRouter, type Href } from 'expo-router';
import { useMemo, useState } from 'react';
import { Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { BookmarkIcon } from '@/components/BookmarkIcon';
import { CrestRing } from '@/components/CrestRing';
import { MenuDrawer } from '@/components/MenuDrawer';
import { SignedImage } from '@/components/SignedImage';
import { useAabnSlaegtArk } from '@/components/SlaegtArk';
import { Body, BtnLabel, Kicker, Mono, Serif } from '@/components/Typography';
import { counts } from '@/data/selectors';
import { findSlaegt } from '@/data/slaegter';
import type { RawMedia } from '@/data/types';
import { vaabenSide } from '@/data/vaaben';
import { useObjektMedia } from '@/lib/media';
import { usePraesensGrundlag } from '@/navigation/PraesensGrundlag';
import { useStore } from '@/store/useStore';
import { Border, Colors, NavigationSize, Radius, Space, Type } from '@/theme/tokens';

const INGEN_MEDIER: RawMedia[] = [];

type Felt = { etiket: string; titel: string; tekst: string; href: Href };

export default function SlaegtensSide() {
  const { slug } = useLocalSearchParams<{ slug: string }>();
  const router = useRouter();
  const { top } = useSafeAreaInsets();
  const aabnArk = useAabnSlaegtArk();
  const [menuAaben, setMenuAaben] = useState(false);
  const [hovedHoejde, setHovedHoejde] = useState(0);
  const [visNavn, setVisNavn] = useState(false);
  const model = useStore((s) => s.model);
  const aux = useStore((s) => s.aux);
  const { data } = usePraesensGrundlag();
  const medier = useMemo(() => (aux ? vaabenSide(aux).hoved?.media : null) ?? INGEN_MEDIER, [aux]);
  const billede = useObjektMedia(medier).items[0];
  const [fejletUri, setFejletUri] = useState<string>();
  const vaabenUri = billede && billede.uri !== fejletUri ? billede.uri : undefined;
  const slaegt = findSlaegt(slug);
  if (!slaegt) return null; // ukendte slægter håndteres i layoutet

  const { personer, linjer } = counts(model, aux);
  const params = { slug };
  const raekker: [Felt, Felt | null][] = [
    [
      { etiket: 'Stamtavle', titel: 'Stamtræ', tekst: 'Følg slægtens linjer', href: { pathname: '/slaegt/[slug]/stamtrae', params } },
      { etiket: 'Kort', titel: 'Slægtens kort', tekst: 'Find steder på kortet', href: { pathname: '/slaegt/[slug]/besiddelser', params: { ...params, visning: 'kort' } } },
    ],
    [
      { etiket: 'Godser', titel: 'Besiddelser', tekst: 'Godser, gårde og len', href: { pathname: '/slaegt/[slug]/besiddelser', params } },
      { etiket: 'Heraldik', titel: 'Våben', tekst: 'Se slægtens våben', href: { pathname: '/slaegt/[slug]/vaaben', params } },
    ],
    [
      { etiket: 'Bogen', titel: 'Om slægten', tekst: 'Læs den historiske indledning', href: { pathname: '/slaegt/[slug]/om', params } },
      data?.harNulevende
        ? { etiket: 'Nulevende', titel: 'Præsens', tekst: 'Se linjer og grene', href: { pathname: '/slaegt/[slug]/praesens', params } }
        : null,
    ],
  ];

  const vaaben = (size: number) => vaabenUri ? (
    <SignedImage
      uri={vaabenUri}
      style={{ width: size, height: size }}
      contentFit="contain"
      onError={() => setFejletUri(vaabenUri)}
    />
  ) : (
    <CrestRing letter={slaegt.navn[0]} size={size} />
  );

  return (
    <View style={styles.screen}>
      <View style={[styles.top, { paddingTop: top, minHeight: top + NavigationSize.bar }]}>
        <Pressable accessibilityRole="button" accessibilityLabel="Åbn menu" onPress={() => setMenuAaben(true)} style={styles.iconButton}>
          <Ionicons name="menu-outline" size={NavigationSize.smallCrest} color={Colors.ink} />
        </Pressable>
        <View style={styles.brand}>
          {visNavn && (
            <>
              {vaaben(NavigationSize.smallCrest)}
              <Serif size={Type.name.fontSize} numberOfLines={1} style={styles.brandName}>{slaegt.navn}</Serif>
            </>
          )}
        </View>
        <Pressable accessibilityRole="button" onPress={aabnArk} style={styles.skift}>
          <View style={styles.pille}><BtnLabel color={Colors.bordeaux}>Skift slægt ▾</BtnLabel></View>
        </Pressable>
        <Pressable
          accessibilityRole="link"
          accessibilityLabel="Bogmærker"
          onPress={() => router.push('/min-side/bogmaerker')}
          style={styles.iconButton}>
          <BookmarkIcon />
        </Pressable>
      </View>
      <ScrollView
        contentContainerStyle={styles.content}
        onScroll={(e) => setVisNavn(hovedHoejde > 0 && e.nativeEvent.contentOffset.y >= hovedHoejde + Space[5])}
        scrollEventThrottle={32}>
        <View style={styles.hero} onLayout={(e) => setHovedHoejde(e.nativeEvent.layout.height)}>
          {vaaben(NavigationSize.heroCrest)}
          <Kicker color={Colors.goldInk} style={styles.kicker}>
            SLÆGT{slaegt.udgave ? ` · ${slaegt.udgave}` : ''}
          </Kicker>
          <Serif accessibilityRole="header" size={Type.displayXl.fontSize}>{slaegt.navn}</Serif>
          {model && <Mono>{personer} {personer === 1 ? 'person' : 'personer'} · {linjer} {linjer === 1 ? 'linje' : 'linjer'}</Mono>}
        </View>
        <View style={styles.grid}>
          {raekker.map(([venstre, hoejre]) => (
            <View style={styles.row} key={venstre.titel}>
              {[venstre, hoejre].map((felt) => felt ? (
                <Pressable
                  key={felt.titel}
                  accessibilityRole="link"
                  accessibilityLabel={felt.titel}
                  style={styles.card}
                  onPress={() => router.push(felt.href)}>
                  <Kicker color={Colors.goldInk}>{felt.etiket}</Kicker>
                  <Serif size={NavigationSize.cardTitle}>{felt.titel}</Serif>
                  <Body size={12} color={Colors.inkMuted} numberOfLines={1}>{felt.tekst}</Body>
                </Pressable>
              ) : <View key="tom" style={styles.placeholder} />)}
            </View>
          ))}
        </View>
      </ScrollView>
      <MenuDrawer visible={menuAaben} onClose={() => setMenuAaben(false)} />
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: Colors.surfaceGround },
  top: { flexDirection: 'row', alignItems: 'center', paddingHorizontal: Space[2], borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.light },
  iconButton: { width: NavigationSize.pressTarget, height: NavigationSize.pressTarget, alignItems: 'center', justifyContent: 'center' },
  brand: { flex: 1, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: Space[1] },
  brandName: { flexShrink: 1 },
  skift: { minHeight: NavigationSize.pressTarget, justifyContent: 'center', marginHorizontal: Space[1] },
  pille: { height: NavigationSize.switchPill, justifyContent: 'center', paddingHorizontal: Space[3], borderWidth: 1, borderColor: Border.light, borderRadius: Radius.round },
  content: { padding: Space[5], gap: Space[5] },
  hero: { alignItems: 'center' },
  kicker: { marginTop: Space[3] },
  grid: { gap: NavigationSize.cardGap },
  row: { flexDirection: 'row', gap: NavigationSize.cardGap },
  placeholder: { flex: 1 },
  card: { flex: 1, minHeight: NavigationSize.card, justifyContent: 'center', padding: Space[3], borderWidth: 1, borderColor: Border.light, borderRadius: Radius.card, backgroundColor: Colors.surfaceRaised },
});
