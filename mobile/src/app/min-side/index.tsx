// Offentlig Konto-fane — login er ikke forbeholdt redaktører. Alle kan logge ind som
// medlem (bogmærker på tværs af enheder); redaktør-rollen får derudover en genvej ind.
// Levende personer ser i POC'en kun redaktører (RLS), så kortet lover ikke medlemmer dem.
import { useRouter } from 'expo-router';
import { useState } from 'react';
import { Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { HENTFEJL_TITEL, ProevIgen } from '@/components/HentFejl';
import { InitialBadge } from '@/components/InitialBadge';
import { MigValg } from '@/components/MigValg';
import { TopBar } from '@/components/TopBar';
import { LoginSheet } from '@/components/redaktion/LoginSheet';
import { Body, BtnLabel, Mono, Serif } from '@/components/Typography';
import { selectMeBeskrivelse } from '@/data/ditStamtrae';
import { useStore } from '@/store/useStore';
import { Border, Colors, Radius, Space, Type } from '@/theme/tokens';

export default function Konto() {
  const router = useRouter();
  const session = useStore((s) => s.session);
  const rolle = useStore((s) => s.rolle);
  const rolleFejl = useStore((s) => s.rolleFejl);
  const hydrateAuth = useStore((s) => s.hydrateAuth);
  const doSignOut = useStore((s) => s.doSignOut);
  const hentFejlet = useStore((s) => s.status === 'error');
  const harModel = useStore((s) => s.model !== null);
  const mig = useStore(selectMeBeskrivelse);
  const [loginOpen, setLoginOpen] = useState(false);
  const email = session?.user?.email ?? '';

  return (
    <View style={{ flex: 1, backgroundColor: Colors.surfaceGround }}>
      <TopBar title="Min side" />
      <ScrollView contentContainerStyle={{ padding: 18 }}>
        {session ? (
          <View style={styles.card}>
            <View style={{ flexDirection: 'row', alignItems: 'center', gap: 12 }}>
              <InitialBadge name={email || '?'} size={52} bg={Colors.bordeaux} color="#fff" />
              <View>
                <Body>{email}</Body>
                <Mono size={9} color={Colors.inkMuted}>{rolle.toUpperCase()}</Mono>
              </View>
            </View>
            {rolleFejl ? (
              <Pressable accessibilityRole="button" onPress={() => hydrateAuth()} style={{ marginTop: 10 }}>
                <Mono size={11} color={Colors.bordeaux}>{rolleFejl} — tryk for at prøve igen</Mono>
              </Pressable>
            ) : null}
          </View>
        ) : (
          <View style={[styles.card, { backgroundColor: Colors.surfaceInverse }]}>
            <Serif size={20} color={Colors.inkOnInverse}>Log ind</Serif>
            <Body size={13} color={Colors.inkMutedOnInverse} style={{ marginTop: 4 }}>
              Log ind for at gemme bogmærker på tværs af dine enheder. Redaktører kan
              derudover bidrage med rettelser.
            </Body>
            <Pressable accessibilityRole="button" style={styles.loginBtn} onPress={() => setLoginOpen(true)}>
              <BtnLabel color={Colors.ink}>Log ind</BtnLabel>
            </Pressable>
          </View>
        )}

        {harModel ? (
          <View style={[styles.card, styles.mig]}>
            <Serif size={Type.name.fontSize}>Hvem er du i Aarbogen?</Serif>
            {mig && <Body>{mig}</Body>}
            <MigValg />
          </View>
        ) : hentFejlet ? (
          <View style={[styles.card, styles.mig]}>
            <Serif size={Type.name.fontSize}>Hvem er du i Aarbogen?</Serif>
            <Body>{HENTFEJL_TITEL}. Dit valg kan ses og ændres, når den er hentet.</Body>
            <ProevIgen />
          </View>
        ) : null}

        {session && rolle === 'redaktion' ? (
          <Pressable accessibilityRole="link" style={styles.redaktionBtn} onPress={() => router.push('/redaktion')}>
            <BtnLabel color="#fff">Gå til redaktion</BtnLabel>
          </Pressable>
        ) : null}

        {session ? (
          <Pressable accessibilityRole="button" style={styles.logout} onPress={doSignOut}>
            <BtnLabel color={Colors.danger}>Log ud</BtnLabel>
          </Pressable>
        ) : null}
      </ScrollView>
      <LoginSheet visible={loginOpen} onClose={() => setLoginOpen(false)} />
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: Colors.surfaceRaised, borderWidth: 1, borderColor: Border.light,
    borderRadius: Radius.card, padding: 16, marginBottom: 12 },
  loginBtn: { backgroundColor: Colors.goldLight, borderRadius: Radius.field, padding: 12,
    alignItems: 'center', marginTop: 12 },
  mig: { gap: Space[2] },
  redaktionBtn: { backgroundColor: Colors.bordeaux, borderRadius: Radius.field, padding: 14,
    alignItems: 'center', marginBottom: 12 },
  logout: { borderWidth: 1, borderColor: 'rgba(138,43,43,0.3)', borderRadius: Radius.field,
    padding: 12, alignItems: 'center' },
});
