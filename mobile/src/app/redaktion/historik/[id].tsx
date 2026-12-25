// Ændringshistorik for en person (D1) — viser change_set-poster m. fortryd-knap +
// en samlet døde-links-rapport (D3). Redaktion-only API (hist_for_subjekt/red_doede_links).
// Fortryd ruter gennem SkrivePreviewSheet (samme dry-run/LIVE-bekræftelses-flow som resten
// af editoren) — ikke et direkte submitChange-kald, som ville være et tavst no-op i dry-run.
import React, { useCallback, useEffect, useState } from 'react';
import { Alert, ActivityIndicator, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { useLocalSearchParams } from 'expo-router';
import { TopBar } from '../../../components/TopBar';
import { CenterMsg } from '../../../components/CenterMsg';
import { SkrivePreviewSheet } from '../../../components/redaktion/SkrivePreviewSheet';
import { Body, BtnLabel, Mono, Serif } from '../../../components/Typography';
import { fetchHistorik, fetchDoedeLinks, type HistPost, type DoedLink } from '../../../data/redaktionRead';
import { type Change, oversaetLaeseFejl, erFortrydKonflikt } from '../../../data/redaktionWrite';
import { genindlaesRedaktion } from '../../../store/genindlaesRedaktion';
import { useStore } from '../../../store/useStore';
import { Border, Colors, Radius } from '../../../theme/tokens';

export default function HistorikSkaerm() {
  const { id } = useLocalSearchParams<{ id: string }>();
  // #763: posterne holdes i skærmens egen tilstand; nøglen gør, at de ikke overlever logout eller brugerskift.
  const brugerId = useStore((s) => s.session?.user?.id);
  if (!brugerId) return <CenterMsg title="Ændringshistorik">Log ind for at redigere.</CenterMsg>;
  return <HistorikVisning key={`${brugerId}:${id ?? ''}`} id={id} />;
}

function HistorikVisning({ id }: { id: string | undefined }) {
  const [poster, setPoster] = useState<HistPost[]>([]);
  const [doede, setDoede] = useState<DoedLink[]>([]);
  const [status, setStatus] = useState<'loading' | 'ready' | 'error'>('loading');
  const [fejl, setFejl] = useState<string | null>(null);
  const [pending, setPending] = useState<Change | null>(null);

  const indlæs = useCallback(async () => {
    try {
      setStatus('loading');
      const [hist, dl] = await Promise.all([fetchHistorik(String(id)), fetchDoedeLinks()]);
      setPoster(hist);
      setDoede(dl);
      setStatus('ready');
    } catch (e: any) {
      setFejl(oversaetLaeseFejl(e.message));
      setStatus('error');
    }
  }, [id]);
  useEffect(() => { indlæs(); }, [indlæs]);

  const startFortryd = useCallback((post: HistPost, force: boolean) => {
    // changeSetId bevares som post.id (allerede streng) — buildRpcCall konverterer til
    // Number ved RPC-grænsen; ingen grund til en Number→String-tur-retur her i mellemtiden.
    setPending({ art: 'fortryd', subjektType: 'person', subjektId: String(id),
      payload: { changeSetId: post.id, force } });
  }, [id]);

  const handleError = useCallback((rawMessage: string) => {
    if (erFortrydKonflikt(rawMessage) && pending?.payload?.force !== true) {
      const post = poster.find((p) => p.id === pending?.payload?.changeSetId);
      if (post) {
        Alert.alert('Nyere ændring rører samme data', 'Fortryd alligevel?', [
          { text: 'Annullér', style: 'cancel' },
          { text: 'Fortryd alligevel', style: 'destructive', onPress: () => startFortryd(post, true) },
        ]);
      }
    }
  }, [pending, poster, startFortryd]);

  return (
    <View style={{ flex: 1, backgroundColor: Colors.surfaceGround }}>
      <TopBar title="Ændringshistorik" />
      {status === 'loading' ? <ActivityIndicator style={{ marginTop: 40 }} /> : null}
      {status === 'error' ? <Body color={Colors.danger} style={{ padding: 16 }}>{fejl}</Body> : null}
      {status === 'ready' ? (
        <ScrollView contentContainerStyle={{ paddingBottom: 28 }}>
          {poster.length === 0 ? (
            <Body color={Colors.inkMuted} style={{ padding: 16 }}>Ingen ændringer registreret.</Body>
          ) : null}
          {poster.map((post) => (
            <View key={post.id} style={[styles.kort, post.reverteret && styles.kortReverteret]}>
              <Body size={14}>{post.resume}</Body>
              <Mono size={11} color={Colors.inkMuted} style={{ marginTop: 4 }}>
                {post.hvem} · {post.hvornaar}
              </Mono>
              {post.reverteret ? (
                <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 8 }}>Fortrudt</Mono>
              ) : post.renset ? (
                <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 8 }}>Kan ikke fortrydes: en tekst er fjernet</Mono>
              ) : post.erFortryd ? null : ( // en fortrydelse har ingen events at spille baglæns (R37C2-1)
                <Pressable style={styles.fortrydKnap} onPress={() => startFortryd(post, false)}>
                  <BtnLabel color={Colors.danger}>Fortryd</BtnLabel>
                </Pressable>
              )}
            </View>
          ))}

          <View style={styles.doedeSektion}>
            <Serif size={18} style={{ marginBottom: 8 }}>Døde links ({doede.length})</Serif>
            {doede.length === 0 ? (
              <Body size={13} color={Colors.inkMuted}>Ingen.</Body>
            ) : (
              doede.map((d, i) => (
                <Mono key={i} size={11} color={Colors.inkMuted} style={{ marginBottom: 4 }}>
                  {d.kilde} → {d.maalType}:{d.maalId}
                </Mono>
              ))
            )}
          </View>
        </ScrollView>
      ) : null}
      <SkrivePreviewSheet
        change={pending}
        onClose={() => setPending(null)}
        onApplied={() => { setPending(null); indlæs(); void genindlaesRedaktion(); }}
        onUafklaret={() => { indlæs(); void genindlaesRedaktion(undefined, { uafklaret: true }); }}
        onError={handleError}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  kort: {
    backgroundColor: Colors.surfaceRaised,
    marginHorizontal: 16,
    marginTop: 12,
    padding: 12,
    borderRadius: Radius.card,
    borderWidth: 1,
    borderColor: Border.light,
  },
  kortReverteret: { opacity: 0.55 },
  fortrydKnap: { alignSelf: 'flex-start', marginTop: 8 },
  doedeSektion: { padding: 16, marginTop: 12, borderTopWidth: 1, borderTopColor: Border.light },
});
