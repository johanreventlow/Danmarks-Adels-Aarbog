import { forwardRef, useCallback, useEffect, useImperativeHandle, useMemo, useRef, useState } from 'react';
import { Linking, Pressable, StyleSheet, View } from 'react-native';
import { WebView, type WebViewMessageEvent } from 'react-native-webview';
import { kortSkygger } from '@daa/core';
import type { KortSted } from '../../data/kort';
import { Colors, NavigationSize, Radius, Space } from '../../theme/tokens';
import { Body, BtnLabel } from '../Typography';
import { KORT_ORIGIN, skalAabnesEksternt } from '../geoMapHtml';
import { daaKortHtml } from './daaKortHtml';
import { kodTilKort, laesFraKort, type FraKort, type KortOverblik, type KortVaaben, type TilKort } from './daaKortProtokol';

type Udsnit = Extract<FraKort, { t: 'udsnit' }>;
type KameraKommando = Extract<TilKort, { t: 'flyvTil' | 'visUdsnit' }>;

type DaaKortProps = {
  steder: KortSted[];
  overblik: KortOverblik | null;
  vaaben?: (KortVaaben & { slug: string })[];
  valgt: string | null;
  minPlacering: Extract<TilKort, { t: 'placering' }>['her'];
  bundPadding: number;
  onStedTryk(noegle: string): void;
  onKlyngeTryk(noegler: string[]): void;
  onLandsdelTryk(id: string): void;
  onUdsnitAendret(bbox: Udsnit['bbox'], zoom: number, bruger: boolean, center?: Udsnit['center']): void;
};

export type DaaKortRef = {
  flyvTil(lat: number, lon: number, zoom?: number): void;
  visUdsnit(steder: { lat: number; lon: number }[], bund?: number, minZoom?: number): void;
};

const INGEN_VAABEN: NonNullable<DaaKortProps['vaaben']> = [];

export const DaaKort = forwardRef<DaaKortRef, DaaKortProps>(function DaaKort({
  steder, overblik, vaaben = INGEN_VAABEN, valgt, minPlacering, bundPadding, onStedTryk, onKlyngeTryk, onLandsdelTryk, onUdsnitAendret,
}, ref) {
  const webView = useRef<WebView<{}>>(null);
  const klar = useRef(false);
  const version = useRef(0);
  const sidsteUdsnit = useRef<Udsnit | null>(null);
  const springStartudsnitOver = useRef(false);
  const fastPadding = useRef<number | null>(null);
  const ventendeKommando = useRef<KameraKommando | null>(null);
  const instans = useRef(0);
  const klarTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const [webViewNoegle, setWebViewNoegle] = useState(0);
  const [indlaesningsfejl, setIndlaesningsfejl] = useState(false);
  const source = useMemo(() => ({
    html: daaKortHtml(process.env.EXPO_PUBLIC_PROTOMAPS_KEY), baseUrl: KORT_ORIGIN,
  }), []);

  const send = useCallback((besked: TilKort) => {
    if (klar.current) webView.current?.postMessage(kodTilKort(besked));
  }, []);

  const sendSteder = useCallback((nyeSteder: KortSted[], nytOverblik: KortOverblik | null, slugs: readonly string[]) => {
    if (!klar.current) return;
    const skygger = kortSkygger(nyeSteder.filter((s) => !s.daempet));
    send({
      t: 'steder', v: ++version.current,
      visTal: nyeSteder[0]?.egenskaber.visTal ?? true,
      // Forklaringen vises, når et sted er tegnet hult (omtrentlig placering).
      forklaring: nyeSteder.some(({ egenskaber: { variant } }) => variant === 'hul' || variant === 'graa-hul'),
      skygger, skyggeForklaring: skygger.length > 0, overblik: nytOverblik,
      steder: nyeSteder.map(({ egenskaber, lat, lon, slugs: her }) => ({
        ...egenskaber, lat, lon, ...Object.fromEntries(slugs.flatMap((s, i) => (her?.includes(s) ? [[`v${i}`, true]] : []))),
      })),
    });
  }, [send]);

  const slugliste = vaaben.map(({ slug }) => slug).join(',');
  const slugs = useMemo(() => (slugliste ? slugliste.split(',') : []), [slugliste]);
  // Kun når der er våben, eller når de lige er slået fra.
  const harSendtVaaben = useRef(false);
  const sendVaaben = useCallback(() => {
    if (vaaben.length === 0 && !harSendtVaaben.current) return;
    harSendtVaaben.current = vaaben.length > 0;
    send({ t: 'vaaben', vaaben: vaaben.map(({ navn, uri }) => ({ navn, uri })) });
  }, [send, vaaben]);
  useEffect(() => { sendVaaben(); }, [sendVaaben]);
  useEffect(() => { sendSteder(steder, overblik, slugs); }, [sendSteder, steder, overblik, slugs]);
  useEffect(() => { send({ t: 'valgt', noegle: valgt }); }, [send, valgt]);
  useEffect(() => { send({ t: 'placering', her: minPlacering }); }, [send, minPlacering]);

  useEffect(() => {
    const timer = setTimeout(() => {
      if (webViewNoegle === instans.current && !klar.current) setIndlaesningsfejl(true);
    }, 15_000);
    klarTimer.current = timer;
    return () => clearTimeout(timer);
  }, [webViewNoegle]);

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
      else ventendeKommando.current = kommando;
    };
    return {
      flyvTil(lat, lon, zoom) { kamera({ t: 'flyvTil', lat, lon, zoom }); },
      visUdsnit(udsnitSteder, bund, minZoom) {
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
        if (bund !== undefined) fastPadding.current = bund;
        kamera({ t: 'visUdsnit', bbox: [vest, syd, oest, nord], ...(bund === undefined ? {} : { bund }), ...(minZoom === undefined ? {} : { minZoom }) });
      },
    };
  }, [send]);

  function genmonter() {
    if (webViewNoegle !== instans.current) return;
    klar.current = false;
    ventendeKommando.current = null;
    setIndlaesningsfejl(false);
    // Begge platforme skal have en ny WebView med den oprindelige HTML-kilde.
    setWebViewNoegle(++instans.current);
  }

  const modtag = (e: WebViewMessageEvent) => {
    if (webViewNoegle !== instans.current) return;
    const besked = laesFraKort(e.nativeEvent.data);
    if (!besked) return;
    if (besked.t === 'klar') {
      if (klar.current) return;
      klar.current = true;
      clearTimeout(klarTimer.current);
      setIndlaesningsfejl(false);
      sendVaaben();
      sendSteder(steder, overblik, slugs);
      send({ t: 'valgt', noegle: valgt });
      send({ t: 'placering', her: minPlacering });
      if (fastPadding.current !== null) send({ t: 'padding', bund: fastPadding.current });
      if (sidsteUdsnit.current) {
        const { center, zoom } = sidsteUdsnit.current;
        // HTML sender sit Danmarksudsnit lige efter klar og inden gendan når frem.
        springStartudsnitOver.current = true;
        send({ t: 'gendan', center, zoom });
      }
      if (ventendeKommando.current) send(ventendeKommando.current);
      ventendeKommando.current = null;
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
      case 'landsdelTryk':
        onLandsdelTryk(besked.id);
        break;
      case 'udsnit':
        if (springStartudsnitOver.current) {
          springStartudsnitOver.current = false;
          if (!besked.bruger) break;
        }
        sidsteUdsnit.current = besked;
        onUdsnitAendret(besked.bbox, besked.zoom, besked.bruger, besked.center);
        break;
    }
  };

  return (
    <View style={styles.ramme}>
      <WebView
        key={webViewNoegle}
        ref={webView}
        source={source}
        originWhitelist={['*']}
        onMessage={modtag}
        onContentProcessDidTerminate={genmonter}
        onRenderProcessGone={genmonter}
        onShouldStartLoadWithRequest={(req) => {
          if (!skalAabnesEksternt(req.url)) return true;
          void Linking.openURL(req.url);
          return false;
        }}
        automaticallyAdjustContentInsets={false}
        scrollEnabled={false}
        accessibilityElementsHidden={indlaesningsfejl}
        importantForAccessibility={indlaesningsfejl ? 'no-hide-descendants' : 'auto'}
        style={styles.kort}
      />
      {indlaesningsfejl && (
        <View style={[StyleSheet.absoluteFill, styles.fejl, { bottom: bundPadding }]}>
          <Body accessibilityLiveRegion="polite">Kortet kunne ikke indlæses</Body>
          <Pressable accessibilityRole="button" onPress={genmonter} style={styles.genforsoeg}>
            <BtnLabel color={Colors.bordeaux}>Prøv igen</BtnLabel>
          </Pressable>
        </View>
      )}
    </View>
  );
});

const styles = StyleSheet.create({
  ramme: { flex: 1, backgroundColor: Colors.surfaceGround },
  kort: { backgroundColor: Colors.surfaceGround },
  fejl: { backgroundColor: Colors.surfaceGround, alignItems: 'center', justifyContent: 'center', gap: Space[2] },
  genforsoeg: {
    minWidth: NavigationSize.pressTarget, minHeight: NavigationSize.pressTarget,
    alignItems: 'center', justifyContent: 'center', paddingHorizontal: Space[3],
    backgroundColor: Colors.surfaceRaised, borderRadius: Radius.field,
  },
});
