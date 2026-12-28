import { erUddoed } from '@daa/core';
import { useFocusEffect, useLocalSearchParams, useRouter, type Href } from 'expo-router';
import { useCallback, useState } from 'react';
import { Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { SignedImage } from '@/components/SignedImage';
import { CrestRing } from '@/components/CrestRing';
import { useAabnSlaegtArk } from '@/components/SlaegtArk';
import { HentFejl } from '@/components/HentFejl';
import { TabTopBar } from '@/components/TabTopBar';
import { UfuldstaendigBesked } from '@/components/UfuldstaendigBesked';
import { Body, BtnLabel, Kicker, Mono, Serif } from '@/components/Typography';
import { counts } from '@/data/selectors';
import { useSlaegtsVaaben } from '@/data/vaaben';
import { findSlaegt, harPraesens, slaegtsmodel, STANDARD_SLAEGT } from '@/data/slaegter';
import { IkkeUdgivet } from '@/components/IkkeUdgivet';
import { usePraesensGrundlag } from '@/navigation/PraesensGrundlag';
import { useStore } from '@/store/useStore';
import { Border, Colors, NavigationSize, Radius, Space, Type } from '@/theme/tokens';

type Felt = { etiket: string; titel: string; tekst: string; href: Href };

export default function SlaegtensSide() {
  const { slug } = useLocalSearchParams<{ slug: string }>();
  const router = useRouter();
  const aabnArk = useAabnSlaegtArk();
  const [hovedHoejde, setHovedHoejde] = useState(0);
  const [visNavn, setVisNavn] = useState(false);
  const hele = useStore((s) => s.model);
  const slaegter = useStore((s) => s.slaegter);
  const model = hele && slaegtsmodel(hele, slaegter, slug);
  const aux = useStore((s) => s.aux);
  const fejlet = useStore((s) => s.status === 'error');
  const { data } = usePraesensGrundlag();
  const slaegt = findSlaegt(slug, slaegter);
  const vaaben = useSlaegtsVaaben(aux, slug);
  // Våbnet indstilles i redaktionen (også på web): hent det igen, når siden vises, så et nyt våben eller mærke ses
  // uden genstart. Begrænset i storen til højst ét kald pr. halve minut.
  useFocusEffect(useCallback(() => { void useStore.getState().genhentVaaben(); }, []));
  if (!slaegt) return null; // ukendte slægter håndteres i layoutet

  const { personer, linjer } = counts(model, aux);
  const params = { slug };
  const raekker: [Felt, Felt | null][] = [
    [
      { etiket: 'Stamtavle', titel: 'Aarbogen', tekst: 'Slægten som i bogen', href: { pathname: '/slaegt/[slug]/stamtrae', params } },
      { etiket: 'Kort', titel: 'Slægtens kort', tekst: 'Find steder på kortet', href: { pathname: '/slaegt/[slug]/besiddelser', params: { ...params, visning: 'kort' } } },
    ],
    [
      { etiket: 'Godser', titel: 'Besiddelser', tekst: 'Godser, gårde og len', href: { pathname: '/slaegt/[slug]/besiddelser', params } },
      { etiket: 'Heraldik', titel: 'Våben', tekst: 'Se slægtens våben', href: { pathname: '/slaegt/[slug]/vaaben', params } },
    ],
    [
      { etiket: 'Bogen', titel: 'Om slægten', tekst: 'Læs den historiske indledning', href: { pathname: '/slaegt/[slug]/om', params } },
      data?.harNulevende && harPraesens(hele, slaegt)
        ? { etiket: 'Nulevende', titel: 'Præsens', tekst: 'Se linjer og grene', href: { pathname: '/slaegt/[slug]/praesens', params } }
        : null,
    ],
  ];

  const visVaaben = (size: number, slags: 'farve' | 'maerke') => {
    const billede = vaaben?.[slags];
    return billede ? (
      <SignedImage
        uri={billede.thumbUri || billede.uri}
        style={{ width: size, height: size }}
        contentFit="contain"
        accessible={slags === 'farve'}
        accessibilityLabel={slags === 'farve' ? `${slaegt.navn}s våben` : undefined}
      />
    ) : (
      <CrestRing letter={slaegt.navn[0]} size={size} />
    );
  };

  return (
    <View style={styles.screen}>
      <TabTopBar
        title={slaegt.navn}
        brand={{ synligt: visNavn, ikon: visNavn ? visVaaben(NavigationSize.smallCrest, 'maerke') : null }}
        action={
          <Pressable accessibilityRole="button" onPress={aabnArk} style={styles.skift}>
            <View style={styles.pille}><BtnLabel color={Colors.bordeaux}>Skift slægt ▾</BtnLabel></View>
          </Pressable>
        }
      />
      <UfuldstaendigBesked />
      {fejlet ? <HentFejl /> : <ScrollView
        contentContainerStyle={styles.content}
        onScroll={(e) => setVisNavn(hovedHoejde > 0 && e.nativeEvent.contentOffset.y >= hovedHoejde + Space[5])}
        scrollEventThrottle={32}>
        <View style={styles.hero} onLayout={(e) => setHovedHoejde(e.nativeEvent.layout.height)}>
          {visVaaben(NavigationSize.heroCrest, 'farve')}
          <Kicker color={Colors.goldInk} style={styles.kicker}>
            SLÆGT{slug === STANDARD_SLAEGT ? ' · DAA 2018-20' : ''}
          </Kicker>
          <View style={styles.navn}>
            <Serif accessibilityRole="header" accessibilityLabel={erUddoed(slug) ? `${slaegt.navn}, uddød slægt` : undefined} size={Type.displayXl.fontSize}>{slaegt.navn}</Serif>
            {erUddoed(slug) && <Serif aria-hidden size={Type.displayXl.fontSize * 1.15} color={Colors.inkMuted} style={styles.kors}>†</Serif>}
          </View>
          {slaegt.ikkeUdgivet && <IkkeUdgivet />}
          {model && <Mono>{personer} {personer === 1 ? 'person' : 'personer'}{linjer > 0 || slaegter.length === 1 ? ` · ${linjer} ${linjer === 1 ? 'linje' : 'linjer'}` : ''}</Mono>}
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
      </ScrollView>}
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: Colors.surfaceGround },
  skift: { minHeight: NavigationSize.pressTarget, justifyContent: 'center', marginHorizontal: Space[1] },
  pille: { height: NavigationSize.switchPill, justifyContent: 'center', paddingHorizontal: Space[3], borderWidth: 1, borderColor: Border.light, borderRadius: Radius.round },
  content: { padding: Space[5], gap: Space[5] },
  hero: { alignItems: 'center' },
  kicker: { marginTop: Space[3] },
  navn: { flexDirection: 'row', alignItems: 'baseline', gap: Space[2] },
  kors: { transform: [{ translateY: Type.displayXl.fontSize * 0.23 }] }, // tegnet svæver i skriften; ned på linjen, så det ikke ligner et notetegn
  grid: { gap: NavigationSize.cardGap },
  row: { flexDirection: 'row', gap: NavigationSize.cardGap },
  placeholder: { flex: 1 },
  card: { flex: 1, minHeight: NavigationSize.card, justifyContent: 'center', padding: Space[3], borderWidth: 1, borderColor: Border.light, borderRadius: Radius.card, backgroundColor: Colors.surfaceRaised },
});
