// Bogmærker-skærm (konto-bogmærker, spec 2026-07-06). Login-eksklusivt: udlogget viser tom-
// tilstand med login-CTA i stedet for en liste.
import { useRouter } from 'expo-router';
import { useMemo } from 'react';
import { Pressable, ScrollView, View } from 'react-native';
import { BogmaerkeKnap } from '@/components/BogmaerkeKnap';
import { InitialBadge } from '@/components/InitialBadge';
import { LoadGate } from '@/components/LoadGate';
import { TopBar } from '@/components/TopBar';
import { Body, BtnLabel, Serif } from '@/components/Typography';
import { useFaellesBogmaerker } from '@/navigation/BogmaerkerProvider';
import { aarOgSlaegt } from '@/data/slaegter';
import { useStore } from '@/store/useStore';
import { Border, Colors, Space } from '@/theme/tokens';

export default function BogmaerkerScreen() {
  const router = useRouter();
  const model = useStore((s) => s.model);
  const slaegter = useStore((s) => s.slaegter);
  const { ids, canSave, fejl, genindlaes } = useFaellesBogmaerker();

  const people = useMemo(
    () => (model ? [...ids].map((id) => model.byId[id]).filter(Boolean) : []),
    [ids, model],
  );

  return (
    <LoadGate header={<TopBar title="Bogmærker" />}>
      <ScrollView
        style={{ flex: 1, backgroundColor: Colors.surfaceGround }}
        contentContainerStyle={{ paddingTop: Space[3], paddingHorizontal: 18, paddingBottom: 30 }}>
        {!canSave ? (
          <View style={{ marginTop: 24 }}>
            <Body size={13} color={Colors.inkMuted}>
              Log ind for at samle dine bogmærker på tværs af dine enheder.
            </Body>
            <Pressable accessibilityRole="link" onPress={() => router.push('/min-side')} style={{ marginTop: 12 }}>
              <BtnLabel size={13} color={Colors.bordeaux}>Log ind ›</BtnLabel>
            </Pressable>
          </View>
        ) : fejl && people.length === 0 ? (
          <View style={{ marginTop: 24 }}>
            <Serif size={18}>Dine bogmærker kunne ikke hentes</Serif>
            <Body size={13} color={Colors.inkMuted} style={{ marginTop: 6 }}>
              Forbindelsen til arkivet svigtede et øjeblik. Dine bogmærker er ikke væk — prøv igen om lidt.
            </Body>
            <Pressable accessibilityRole="button" onPress={genindlaes} style={{ marginTop: 12 }}>
              <BtnLabel size={13} color={Colors.bordeaux}>Prøv igen ›</BtnLabel>
            </Pressable>
          </View>
        ) : people.length === 0 ? (
          <Body size={13} color={Colors.inkMuted} style={{ marginTop: 24 }}>
            Du har ikke gemt nogen endnu. Tryk på bogmærket på en personside eller et kort på forsiden.
          </Body>
        ) : (
          <>
            <Body size={13} color={Colors.inkMuted} style={{ marginBottom: 14 }}>
              Personer, du har gemt.
            </Body>
            {people.map((p) => (
              <View key={p.id} style={{ flexDirection: 'row', alignItems: 'center', borderBottomWidth: 1, borderBottomColor: Border.faint }}>
              <Pressable
                accessibilityRole="button"
                onPress={() => router.push(`/person/${p.id}`)}
                style={{ flex: 1, minWidth: 0, flexDirection: 'row', alignItems: 'center', gap: 13, paddingVertical: 12 }}>
                <InitialBadge name={p.name} size={42} bg={Colors.surfaceSunken} />
                <View style={{ flex: 1, minWidth: 0 }}>
                  <Serif size={18} style={{ lineHeight: 19 }}>{p.name}</Serif>
                  {aarOgSlaegt(p, model, slaegter) ? <Body size={11.5} color={Colors.inkMuted}>{aarOgSlaegt(p, model, slaegter)}</Body> : null}
                </View>
                <Serif size={18} color="#bcae93">›</Serif>
              </Pressable>
              <BogmaerkeKnap id={p.id} navn={p.name} />
              </View>
            ))}
          </>
        )}
      </ScrollView>
    </LoadGate>
  );
}
