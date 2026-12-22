// Root-layout: loader fonte (holder splash), initialiserer data-store, wrapper i
// gesture-root (variant C senere) + safe-area, og lægger tekstur-overlay øverst i z-stakken.
import { Stack, type ErrorBoundaryProps } from 'expo-router';
import * as SplashScreen from 'expo-splash-screen';
import { StatusBar } from 'expo-status-bar';
import { useEffect } from 'react';
import { AppState, Pressable, View } from 'react-native';
import { GestureHandlerRootView } from 'react-native-gesture-handler';
import { SafeAreaProvider } from 'react-native-safe-area-context';
import { TextureOverlay } from '../components/TextureOverlay';
import { Body, BtnLabel, Serif } from '../components/Typography';
import { BogmaerkerProvider } from '../navigation/BogmaerkerProvider';
import { lytPaaAuth, useStore } from '../store/useStore';
import { useAppFonts } from '../theme/fonts';
import { Colors, Radius } from '../theme/tokens';

SplashScreen.preventAutoHideAsync().catch(() => {});

// Eksplicit fejl-fald-tilbage for rod-layoutet (review 27 R3). expo-router pakker enhver
// route-fil der eksporterer en navngivet `ErrorBoundary` ind i sin egen fejlgrænse (Try/
// getDerivedStateFromError) og gen-renderer denne ved render-fejl i stedet for den
// indbyggede, u-redaktionelle standardvisning. `retry` nulstiller fejl-tilstanden og
// forsøger at rendere routen igen.
export function ErrorBoundary({ error, retry }: ErrorBoundaryProps) {
  return (
    <View style={{ flex: 1, backgroundColor: Colors.surfaceGround, alignItems: 'center', justifyContent: 'center', padding: 32, gap: 12 }}>
      <Serif size={22} style={{ textAlign: 'center' }}>Der opstod en fejl</Serif>
      <Body color={Colors.inkMuted} style={{ textAlign: 'center' }}>{error.message}</Body>
      <Pressable
        accessibilityRole="button" onPress={retry}
        style={{ marginTop: 12, backgroundColor: Colors.bordeaux, borderRadius: Radius.field, paddingVertical: 12, paddingHorizontal: 24 }}>
        <BtnLabel color={Colors.inkOnInverse}>Prøv igen</BtnLabel>
      </Pressable>
    </View>
  );
}

export const unstable_settings = { initialRouteName: '(tabs)' };

export default function RootLayout() {
  const fontsLoaded = useAppFonts();
  const load = useStore((s) => s.load);
  const hydrateMe = useStore((s) => s.hydrateMe);
  const hydrateAuth = useStore((s) => s.hydrateAuth);

  // Auth-skift (udløb, mislykket token-fornyelse, logout/brugerskift) skal nå storen — ellers står en forældet
  // session og rolle tilbage (review 37 W4+W5). Abonnementet lægges før hydrateAuth i effekten nedenfor.
  useEffect(() => lytPaaAuth(), []);

  useEffect(() => {
    hydrateMe();
    hydrateAuth(); // genskab logget-ind session fra storage ved boot/reload (ellers "glemmes" login)
    load();
  }, [hydrateMe, hydrateAuth, load]);

  // Tilbage i forgrunden: hent slægtens og linjernes våben igen, så en ændring i redaktionen (fx på web) ses uden at
  // lukke appen helt (genhentVaaben springer over, hvis det skete for nylig).
  useEffect(() => {
    const sub = AppState.addEventListener('change', (tilstand) => {
      if (tilstand === 'active') void useStore.getState().genhentVaaben();
    });
    return () => sub.remove();
  }, []);

  useEffect(() => {
    if (fontsLoaded) SplashScreen.hideAsync().catch(() => {});
  }, [fontsLoaded]);

  if (!fontsLoaded) return null;

  return (
    <GestureHandlerRootView style={{ flex: 1 }}>
      <SafeAreaProvider>
        <View style={{ flex: 1, backgroundColor: Colors.surfaceGround }}>
          <BogmaerkerProvider>
            <Stack
              screenOptions={{
                headerShown: false,
                contentStyle: { backgroundColor: Colors.surfaceGround },
                // iOS spørger skærmene, ikke <StatusBar> nedenfor; uden værdi følger skriften telefonens mørke tilstand.
                statusBarStyle: 'dark',
              }}>
              <Stack.Screen name="(tabs)" />
              <Stack.Screen name="person/[id]" options={{ presentation: 'card' }} />
              <Stack.Screen name="slaegtskab" />
              <Stack.Screen name="besiddelse/[id]" />
              <Stack.Screen name="min-side/index" />
              <Stack.Screen name="min-side/bogmaerker" />
            </Stack>
          </BogmaerkerProvider>
          <TextureOverlay />
        </View>
        <StatusBar style="dark" />
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}
