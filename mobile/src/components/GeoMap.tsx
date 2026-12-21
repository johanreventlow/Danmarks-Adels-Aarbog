// GeoMap (mobil) — WebView der hoster MapLibre GL JS via CDN, samme kort-logik og
// DAA-kortstil (@daa/map-style, Protomaps) som web/src/components/GeoMap.tsx. Ingen native modul, ingen custom dev
// client-genbygning: virker i almindelig Expo Go. Se claude.md kort-plan for begrundelsen
// (native @maplibre/maplibre-react-native kan efterfølges senere — grænsefladen her er ens).
//
// v1-forenkling: punkterne bages ind i HTML'en ved mount (ingen postMessage-datastrøm efter
// load) — komponenten remountes naturligt når screenet skifter (ny person/gods), så det er
// tilstrækkeligt for nu. Klynge-/marker-logikken er BEVIDST duplikeret fra web (vanilla JS i en
// statisk HTML-streng kan ikke importere web's TS-modul) — en fælles kerne er en senere /simplify.
import { useEffect, useMemo, useRef } from 'react';
import { Linking, StyleSheet, View } from 'react-native';
import { WebView, type WebViewMessageEvent } from 'react-native-webview';
import { Colors, Radius } from '../theme/tokens';
import type { GeoPoint } from '../data/types';
import { geoMapHtml, KORT_ORIGIN, skalAabnesEksternt } from './geoMapHtml';

export function GeoMap({
  points, mode = 'explorer', onPointPress, height, tilpasMaxZoom, visTal,
}: {
  points: GeoPoint[];
  mode?: 'mini' | 'explorer';
  onPointPress?: (point: GeoPoint) => void;
  height?: number;
  /** Loft for den automatiske tilpasning til punkterne (ikke for brugerens zoom); se geoMapHtml. */
  tilpasMaxZoom?: number;
  /** Tal på seglene og klyngesummen i explorer (standard: ja). */
  visTal?: boolean;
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

  const handleMessage = (e: WebViewMessageEvent) => {
    try {
      const point = JSON.parse(e.nativeEvent.data) as GeoPoint;
      onPointPressRef.current?.(point);
    } catch {
      // ignorér ugyldige beskeder
    }
  };

  return (
    <View style={[styles.container, { height: height ?? (mode === 'mini' ? 160 : undefined), flex: height ? undefined : mode === 'mini' ? undefined : 1 }]}>
      <WebView
        originWhitelist={['*']}
        source={{ html, baseUrl: KORT_ORIGIN }}
        onMessage={handleMessage}
        onShouldStartLoadWithRequest={(req) => {
          if (!skalAabnesEksternt(req.url)) return true;
          void Linking.openURL(req.url);
          return false;
        }}
        scrollEnabled={false}
        style={{ backgroundColor: Colors.surfaceGround }}
      />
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
});
