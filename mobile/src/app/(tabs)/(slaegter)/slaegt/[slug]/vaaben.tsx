// Slægtens og linjernes våben samt bogens våbengalleri. Kun billedsigneringen sker ved åbning.
import { useLocalSearchParams } from 'expo-router';
import { useMemo, useState } from 'react';
import { Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { Lightbox } from '@/components/Lightbox';
import { LoadGate } from '@/components/LoadGate';
import { SignedImage } from '@/components/SignedImage';
import { StripedPlaceholder } from '@/components/StripedPlaceholder';
import { TopBar } from '@/components/TopBar';
import { Body, Mono, Serif } from '@/components/Typography';
import { baererTekst } from '@daa/core';
import { vaabenSide, vaabenSideMedier, variantTitel } from '@/data/vaaben';
import { useObjektMedia } from '@/lib/media';
import { useStore } from '@/store/useStore';
import { Border, Colors, Fonts, Radius, Shadow } from '@/theme/tokens';

type VaabenKort = {
  id: string;
  titel: string;
  billede: NonNullable<ReturnType<typeof vaabenSide>['slaegt']>['farve'];
};

function VaabenGruppe({ titel, kort, onAabn }: { titel: string; kort: VaabenKort[]; onAabn: (id: string) => void }) {
  if (!kort.length) return null;
  return (
    <>
      <Mono accessibilityRole="header" size={10} color={Colors.inkMuted} style={styles.gruppeTitel}>{titel}</Mono>
      <View style={styles.grid}>
        {kort.map(({ id, titel, billede }) => (
          <View key={id} style={styles.variant}>
            {billede ? (
              <Pressable onPress={() => onAabn(billede.id)} accessibilityRole="imagebutton" accessibilityLabel={titel}>
                <SignedImage uri={billede.thumbUri} style={styles.variantBillede} contentFit="contain" />
              </Pressable>
            ) : (
              <StripedPlaceholder radius={8} style={{ width: '100%', aspectRatio: 0.82 }} />
            )}
            <Serif size={15} style={{ marginTop: 7, lineHeight: 16 }}>{titel}</Serif>
          </View>
        ))}
      </View>
    </>
  );
}

export default function ArmsScreen() {
  const { slug } = useLocalSearchParams<{ slug: string }>();
  const aux = useStore((s) => s.aux);
  const [aabentMedieId, setAabentMedieId] = useState<string | null>(null);
  const medier = useMemo(() => vaabenSideMedier(aux), [aux]);
  const { items } = useObjektMedia(medier);
  const side = vaabenSide(aux, slug, items);
  const hovedBillede = side.slaegt?.farve;
  const linjer: VaabenKort[] = side.linjer.map(({ linje, vaaben }) => ({
    id: linje.id, titel: linje.navn, billede: vaaben.farve,
  }));
  const personer: VaabenKort[] = side.personer.map(({ personId, baerer, vaaben }) => ({ id: personId, titel: baererTekst(baerer), billede: vaaben.farve }));
  const oevrige: VaabenKort[] = side.oevrige.map(({ vaaben, farve }) => ({
    id: vaaben.id, titel: variantTitel(vaaben), billede: farve,
  }));

  const lightboxItems = [...new Map([
    hovedBillede, ...linjer.map((k) => k.billede), ...personer.map((k) => k.billede), ...oevrige.map((k) => k.billede), ...side.galleri,
  ].flatMap((b) => {
    if (!b) return [];
    const { id, titel, kunstner, datering } = b.media;
    return [[String(id), { id: String(id), uri: b.uri, titel, kunstner, datering }] as const];
  })).values()];
  const lightboxIndex = lightboxItems.findIndex((b) => b.id === aabentMedieId);

  return (
    <View style={{ flex: 1 }}>
      <TopBar title="Slægtens våben" />
      <LoadGate>
        <ScrollView style={{ flex: 1 }} contentContainerStyle={{ padding: 22, paddingBottom: 40 }}>
          <View style={styles.armCard}>
            {hovedBillede ? (
              <Pressable onPress={() => setAabentMedieId(hovedBillede.id)} accessibilityRole="imagebutton"
                accessibilityLabel={hovedBillede.media.titel ? String(hovedBillede.media.titel) : 'Slægtens våben'}>
                <SignedImage uri={hovedBillede.thumbUri || hovedBillede.uri} style={{ width: 150, height: 185, borderRadius: 10 }} contentFit="contain" />
              </Pressable>
            ) : (
              <StripedPlaceholder width={150} height={185} radius={10} label="våbenskjold" />
            )}
            <Mono size={8.5} color={Colors.goldInk} style={{ marginTop: 14, letterSpacing: 8.5 * 0.1, textTransform: 'uppercase' }}>
              Blasonering
            </Mono>
            <Serif size={16} italic color={Colors.inkSecondary} style={{ textAlign: 'center', marginTop: 5, lineHeight: 16 * 1.45, fontFamily: Fonts.serifItalic }}>
              {side.slaegt?.vaaben.blasonering || 'Blasonering ikke registreret.'}
            </Serif>
            {side.slaegt?.vaaben.note ? (
              <Body size={12} color={Colors.inkMuted} style={{ textAlign: 'center', marginTop: 8, lineHeight: 12 * 1.45 }}>
                {side.slaegt.vaaben.note}
              </Body>
            ) : null}
          </View>

          <VaabenGruppe titel="Linjernes våben" kort={linjer} onAabn={setAabentMedieId} />
          <VaabenGruppe titel="Personer og grene" kort={personer} onAabn={setAabentMedieId} />
          <VaabenGruppe titel="Øvrige gengivelser" kort={oevrige} onAabn={setAabentMedieId} />

          {side.galleri.length > 0 && (
            <>
              <Mono accessibilityRole="header" size={10} color={Colors.inkMuted} style={styles.gruppeTitel}>
                Våben i Danmarks Adels Aarbog 2018-20
              </Mono>
              <View style={styles.grid}>
                {side.galleri.map((g) => (
                  <View key={String(g.media.id)} style={styles.variant}>
                    <Pressable onPress={() => setAabentMedieId(String(g.media.id))} accessibilityRole="imagebutton"
                      accessibilityLabel={g.media.titel ? String(g.media.titel) : 'Våben'}>
                      <SignedImage uri={g.thumbUri} style={styles.variantBillede} contentFit="contain" />
                    </Pressable>
                    {g.media.titel ? (
                      <Body size={12} color={Colors.inkSecondary} style={{ marginTop: 7, lineHeight: 12 * 1.3 }}>{g.media.titel}</Body>
                    ) : null}
                  </View>
                ))}
              </View>
            </>
          )}

          <View style={styles.note}>
            <Body size={12} color={Colors.inkMuted} style={{ lineHeight: 12 * 1.5 }}>
              Varianter, briseringer og daterede segl tilføjes efterhånden som de digitaliseres.
            </Body>
          </View>
        </ScrollView>
      </LoadGate>
      {lightboxIndex >= 0 && (
        <Lightbox items={lightboxItems} index={lightboxIndex} onClose={() => setAabentMedieId(null)}
          onNavigate={(index) => setAabentMedieId(lightboxItems[index]?.id ?? null)} />
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  armCard: {
    backgroundColor: Colors.surfaceRaised,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: Border.medium,
    borderRadius: 16,
    padding: 22,
    alignItems: 'center',
    ...Shadow.card,
  },
  gruppeTitel: { marginTop: 26, marginBottom: 14, letterSpacing: 1, textTransform: 'uppercase' },
  variantBillede: { width: '100%', aspectRatio: 0.82, borderRadius: 8 },
  grid: { flexDirection: 'row', flexWrap: 'wrap', gap: 11 },
  variant: {
    width: '47%',
    flexGrow: 1,
    backgroundColor: Colors.surfaceRaised,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: Border.light,
    borderRadius: 12,
    padding: 11,
  },
  note: {
    marginTop: 14,
    borderWidth: 1,
    borderStyle: 'dashed',
    borderColor: 'rgba(34,31,26,0.2)',
    borderRadius: Radius.field,
    padding: 13,
    backgroundColor: Colors.surfaceRaised,
  },
});
