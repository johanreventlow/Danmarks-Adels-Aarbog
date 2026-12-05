import { forwardRef, useCallback, useEffect, useImperativeHandle, useMemo, useRef, useState } from 'react';
import { Linking, StyleSheet } from 'react-native';
import { WebView, type WebViewMessageEvent } from 'react-native-webview';
import type { KortSted } from '../../data/kort';
import { Colors } from '../../theme/tokens';
import { KORT_ORIGIN, skalAabnesEksternt } from '../geoMapHtml';
import { daaKortHtml } from './daaKortHtml';
import { kodTilKort, laesFraKort, type FraKort, type TilKort } from './daaKortProtokol';

type Udsnit = Extract<FraKort, { t: 'udsnit' }>;
type KameraKommando = Extract<TilKort, { t: 'flyvTil' | 'visUdsnit' }>;

type DaaKortProps = {
  steder: KortSted[];
  valgt: string | null;
  minPlacering: Extract<TilKort, { t: 'placering' }>['her'];
  bundPadding: number;
  onStedTryk(noegle: string): void;
  onKlyngeTryk(noegler: string[]): void;
  onUdsnitAendret(bbox: Udsnit['bbox'], zoom: number): void;
};

export type DaaKortRef = {
  flyvTil(lat: number, lon: number, zoom?: number): void;
  visUdsnit(steder: KortSted[]): void;
};

export const DaaKort = forwardRef<DaaKortRef, DaaKortProps>(function DaaKort({
  steder, valgt, minPlacering, bundPadding, onStedTryk, onKlyngeTryk, onUdsnitAendret,
}, ref) {
  const webView = useRef<WebView>(null);
  const klar = useRef(false);
  const version = useRef(0);
  const sidsteUdsnit = useRef<Udsnit | null>(null);
  const springStartudsnitOver = useRef(false);
  const fastPadding = useRef<number | null>(null);
  const ventendeKommandoer = useRef<KameraKommando[]>([]);
  const instans = useRef(0);
  const [webViewNoegle, setWebViewNoegle] = useState(0);
  const source = useMemo(() => ({
    html: daaKortHtml(process.env.EXPO_PUBLIC_PROTOMAPS_KEY), baseUrl: KORT_ORIGIN,
  }), []);

  const send = useCallback((besked: TilKort) => {
    if (klar.current) webView.current?.postMessage(kodTilKort(besked));
  }, []);

  const sendSteder = useCallback((nyeSteder: KortSted[]) => {
    if (klar.current) send({ t: 'steder', v: ++version.current, steder: nyeSteder });
  }, [send]);

  useEffect(() => { sendSteder(steder); }, [sendSteder, steder]);
  useEffect(() => { send({ t: 'valgt', noegle: valgt }); }, [send, valgt]);
  useEffect(() => { send({ t: 'placering', her: minPlacering }); }, [send, minPlacering]);

  useEffect(() => {
    const timer = setTimeout(() => {
      if (fastPadding.current === bundPadding) return;
      fastPadding.current = bundPadding;
      send({ t: 'padding', bund: bundPadding });
    }, 150);
    return () => clearTimeout(timer);
  }, [bundPadding, send]);

  useImperativeHandle(ref, () => {
    const kamera = (kommando: KameraKommando) => {
      if (klar.current) send(kommando);
      else ventendeKommandoer.current.push(kommando);
    };
    return {
      flyvTil(lat, lon, zoom) { kamera({ t: 'flyvTil', lat, lon, zoom }); },
      visUdsnit(udsnitSteder) {
        const foerste = udsnitSteder[0];
        if (!foerste) return;
        let { lat: syd, lon: vest } = foerste;
        let nord = syd;
        let oest = vest;
        for (const { lat, lon } of udsnitSteder) {
          syd = Math.min(syd, lat);
          nord = Math.max(nord, lat);
          vest = Math.min(vest, lon);
          oest = Math.max(oest, lon);
        }
        kamera({ t: 'visUdsnit', bbox: [vest, syd, oest, nord] });
      },
    };
  }, [send]);

  const modtag = (e: WebViewMessageEvent) => {
    if (webViewNoegle !== instans.current) return;
    const besked = laesFraKort(e.nativeEvent.data);
    if (!besked) return;
    if (besked.t === 'klar') {
      if (klar.current) return;
      klar.current = true;
      sendSteder(steder);
      send({ t: 'valgt', noegle: valgt });
      send({ t: 'placering', her: minPlacering });
      if (fastPadding.current !== null) send({ t: 'padding', bund: fastPadding.current });
      if (sidsteUdsnit.current) {
        const { center, zoom } = sidsteUdsnit.current;
        // HTML sender sit Danmarksudsnit lige efter klar og inden gendan når frem.
        springStartudsnitOver.current = true;
        send({ t: 'gendan', center, zoom });
      }
      ventendeKommandoer.current.forEach(send);
      ventendeKommandoer.current = [];
      return;
    }
    if (!klar.current) return;
    switch (besked.t) {
      case 'stedTryk':
        onStedTryk(besked.noegle);
        break;
      case 'klyngeTryk':
        onKlyngeTryk(besked.noegler);
        break;
      case 'udsnit':
        if (springStartudsnitOver.current) {
          springStartudsnitOver.current = false;
          break;
        }
        sidsteUdsnit.current = besked;
        onUdsnitAendret(besked.bbox, besked.zoom);
        break;
    }
  };

  return (
    <WebView
      key={webViewNoegle}
      ref={webView}
      source={source}
      originWhitelist={['*']}
      onMessage={modtag}
      onContentProcessDidTerminate={() => {
        klar.current = false;
        webView.current?.reload();
      }}
      onRenderProcessGone={() => {
        if (webViewNoegle !== instans.current) return;
        klar.current = false;
        // Android kan ikke genbruge en WebView, når dens renderproces er død.
        setWebViewNoegle(++instans.current);
      }}
      onShouldStartLoadWithRequest={(req) => {
        if (!skalAabnesEksternt(req.url)) return true;
        void Linking.openURL(req.url);
        return false;
      }}
      automaticallyAdjustContentInsets={false}
      scrollEnabled={false}
      style={styles.kort}
    />
  );
});

const styles = StyleSheet.create({
  kort: { backgroundColor: Colors.surfaceGround },
});
