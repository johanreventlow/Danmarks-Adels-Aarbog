// GeoMap (mobil) — WebView der hoster MapLibre GL JS via CDN, samme kort-logik og
// DAA-kortstil (@daa/map-style, Protomaps) som web/src/components/GeoMap.tsx. Ingen native modul, ingen custom dev
// client-genbygning: virker i almindelig Expo Go. Se claude.md kort-plan for begrundelsen
// (native @maplibre/maplibre-react-native kan efterfølges senere — grænsefladen her er ens).
//
// v1-forenkling: punkterne bages ind i HTML'en ved mount (ingen postMessage-datastrøm efter
// load) — komponenten remountes naturligt når screenet skifter (ny person/gods), så det er
// tilstrækkeligt for nu. Klynge-/marker-logikken er BEVIDST duplikeret fra web (vanilla JS i en
// statisk HTML-streng kan ikke importere web's TS-modul) — en fælles kerne er en senere /simplify.
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Linking, Pressable, StyleSheet, View } from 'react-native';
import { WebView, type WebViewMessageEvent } from 'react-native-webview';
import { Colors, Radius } from '../theme/tokens';
import type { GeoPoint } from '../data/types';
import { geoMapHtml, KORT_KLAR, KORT_ORIGIN, skalAabnesEksternt } from './geoMapHtml';
import { Body, BtnLabel } from './Typography';

export function GeoMap({
  points, mode = 'explorer', onPointPress, height, tilpasMaxZoom, visTal, onFejl,
}: {
  points: GeoPoint[];
  mode?: 'mini' | 'explorer';
  onPointPress?: (point: GeoPoint) => void;
  height?: number;
  /** Loft for den automatiske tilpasning til punkterne (ikke for brugerens zoom); se geoMapHtml. */
  tilpasMaxZoom?: number;
  /** Tal på seglene og klyngesummen i explorer (standard: ja). */
  visTal?: boolean;
  /** Kaldes med true, når kortet ikke kom frem, og med false, når der prøves igen. */
  onFejl?: (fejl: boolean) => void;
}) {
  const onPointPressRef = useRef(onPointPress);
  // Ref-opdatering SKAL ske i en effect, ikke under render (react-hooks/refs).
  useEffect(() => { onPointPressRef.current = onPointPress; });
  // useMemo: undgår at genopbygge (og dermed genindlæse) HTML-strengen ved hver render —
  // kun når punkterne, mode, loftet eller tal-valget reelt ændrer sig.
  const html = useMemo(
    () => geoMapHtml(points, mode, process.env.EXPO_PUBLIC_PROTOMAPS_KEY, { tilpasMaxZoom, visTal }),
    [points, mode, tilpasMaxZoom, visTal],
  );

  // Kortet kan ikke hentes uden net, og telefonen kan lukke det i baggrunden; så blev det tomt og forblev det (R39-44).
  const [forsoeg, setForsoeg] = useState(0);
  const [fejl, setFejl] = useState(false);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => { onFejl?.(fejl); }, [fejl, onFejl]);
  useEffect(() => {
    timer.current = setTimeout(() => setFejl(true), 15_000);
    return () => clearTimeout(timer.current);
  }, [forsoeg, html]);
  const proevIgen = useCallback(() => { setFejl(false); setForsoeg((n) => n + 1); }, []);

  const handleMessage = (e: WebViewMessageEvent) => {
    try {
      const besked = JSON.parse(e.nativeEvent.data) as GeoPoint | typeof KORT_KLAR;
      if (besked === KORT_KLAR) {
        clearTimeout(timer.current);
        setFejl(false);
        return;
      }
      onPointPressRef.current?.(besked);
    } catch {
      // ignorér ugyldige beskeder
    }
  };

  return (
    <View style={[styles.container, { height: height ?? (mode === 'mini' ? 160 : undefined), flex: height ? undefined : mode === 'mini' ? undefined : 1 }]}>
      <WebView
        key={forsoeg}
        originWhitelist={['*']}
        source={{ html, baseUrl: KORT_ORIGIN }}
        onMessage={handleMessage}
        onContentProcessDidTerminate={proevIgen}
        onRenderProcessGone={proevIgen}
        onShouldStartLoadWithRequest={(req) => {
          if (!skalAabnesEksternt(req.url)) return true;
          void Linking.openURL(req.url);
          return false;
        }}
        scrollEnabled={false}
        style={{ backgroundColor: Colors.surfaceGround }}
      />
      {fejl ? (
        <View style={[StyleSheet.absoluteFill, styles.fejl]}>
          <Body accessibilityLiveRegion="polite">Kortet kunne ikke indlæses</Body>
          <Pressable accessibilityRole="button" onPress={proevIgen} hitSlop={12}>
            <BtnLabel color={Colors.bordeaux}>Prøv igen</BtnLabel>
          </Pressable>
        </View>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    width: '100%',
    borderRadius: Radius.card,
    overflow: 'hidden',
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: Colors.line,
  },
  fejl: { backgroundColor: Colors.surfaceGround, alignItems: 'center', justifyContent: 'center', gap: 8 },
});
