import { aarbogsfotoKaede, type AarbogsfotoKaede, type AarbogsfotoPlatform } from '@daa/feed';
import { Image, type ImageProps } from 'expo-image';
import { useId, useState } from 'react';
import { Platform, StyleSheet, View, type LayoutChangeEvent, type StyleProp, type ViewStyle } from 'react-native';
import Svg, { Defs, FeColorMatrix, FeComposite, Filter, Image as SvgImage } from 'react-native-svg';
import { Colors } from '../theme/tokens';
import { SignedImage } from './SignedImage';
import { INSTALLERET_SVG, aarbogsfotoUnderstoettet } from './aarbogsfotoVersion';

type Props = ({ uri: string; source?: never } | { source: number; uri?: never }) & {
  style?: StyleProp<ViewStyle>;
  contentFit?: 'contain' | 'cover';
  onLoad?: ImageProps['onLoad'];
  platform?: AarbogsfotoPlatform;
  /** Kun udviklerskærmen: vis filtret, selv om react-native-svg ikke er den afprøvede version. */
  afproevning?: boolean;
};

const kaeder: Partial<Record<AarbogsfotoPlatform, AarbogsfotoKaede | null>> = {};
const farver = {
  ink: Colors.ink,
  inkMuted: Colors.inkMuted,
  inkMutedOnInverse: Colors.inkMutedOnInverse,
  papir: Colors.surfaceRaised,
};

function kaedeFor(platform: AarbogsfotoPlatform) {
  if (kaeder[platform] === undefined) {
    try {
      kaeder[platform] = aarbogsfotoKaede(farver, platform);
    } catch (fejl) {
      console.warn('Kunne ikke bygge årbogsfotoets filter.', fejl);
      kaeder[platform] = null;
    }
  }
  return kaeder[platform];
}

let advaret = false;

export function AarbogsfotoBillede(props: Props) {
  if (!aarbogsfotoUnderstoettet() && !props.afproevning) {
    // Hellere originalfarver end forkert farvede billeder (se aarbogsfotoVersion.ts).
    if (__DEV__ && !advaret) {
      advaret = true;
      console.warn(`Årbogstonen er slået fra: react-native-svg ${INSTALLERET_SVG} er ikke afprøvet (se /dev/aarbogsfoto).`);
    }
    const { uri, source, style, contentFit = 'contain', onLoad } = props;
    const originalProps = { style: StyleSheet.absoluteFill, contentFit, onLoad };
    return (
      <View style={[style, { overflow: 'hidden' }]}>
        {uri !== undefined ? <SignedImage uri={uri} {...originalProps} /> : <Image source={source} {...originalProps} />}
      </View>
    );
  }
  return <Billedlag key={props.uri ?? props.source} {...props} />;
}

function Billedlag({ uri, source, style, contentFit = 'contain', onLoad, platform }: Props) {
  const id = `aarbogsfoto-${useId().replace(/:/g, '')}`;
  const [svgKlar, setSvgKlar] = useState(false);
  // react-native-svg tegner ikke filtret om, når Svg'en skifter størrelse (fx når feedstriben giver feltet
  // billedets bredde efter indlæsning). Derfor måles feltet, og Svg'en monteres forfra ved hver ny størrelse;
  // imens vises originalen.
  const [stoerrelse, setStoerrelse] = useState<{ b: number; h: number } | null>(null);
  const onLayout = (e: LayoutChangeEvent) => {
    const { width: b, height: h } = e.nativeEvent.layout;
    if (b <= 0 || h <= 0) return;
    if (stoerrelse && Math.abs(stoerrelse.b - b) < 0.5 && Math.abs(stoerrelse.h - h) < 0.5) return;
    setSvgKlar(false);
    setStoerrelse({ b, h });
  };
  const telefon = Platform.OS === 'ios' ? 'ios' : 'android';
  const kaede = kaedeFor(platform ?? telefon);
  // Prøven skifter kurven. Multiplikationens enheder følger altid telefonens native kode.
  const k1 = kaedeFor(telefon)?.k1;
  const originalProps = {
    style: [StyleSheet.absoluteFill, { opacity: svgKlar && kaede ? 0 : 1 }],
    contentFit,
    onLoad,
  };

  return (
    <View style={[style, { overflow: 'hidden' }]} onLayout={onLayout}>
      {uri !== undefined
        ? <SignedImage uri={uri} {...originalProps} />
        : <Image source={source} {...originalProps} />}
      {kaede && k1 !== undefined && stoerrelse && Platform.OS !== 'web' && (
        <Svg key={`${stoerrelse.b}x${stoerrelse.h}`} style={StyleSheet.absoluteFill} width={stoerrelse.b} height={stoerrelse.h} pointerEvents="none">
          <Defs>
            <Filter id={id} x="0%" y="0%" width="100%" height="100%" filterUnits="objectBoundingBox">
              <FeColorMatrix type="matrix" values={kaede.luma} result="L" />
              <FeColorMatrix in="L" type="matrix" values={kaede.s1} result="s1" />
              <FeComposite in="L" in2="s1" operator="arithmetic" k1={k1} k2={0} k3={0} k4={0} result="m1" />
              <FeColorMatrix in="m1" type="matrix" values={kaede.s2} result="s2" />
              <FeComposite in="L" in2="s2" operator="arithmetic" k1={k1} k2={0} k3={0} k4={0} result="m2" />
              <FeColorMatrix in="m2" type="matrix" values={kaede.slut} />
            </Filter>
          </Defs>
          <SvgImage
            href={uri ?? source}
            width="100%"
            height="100%"
            preserveAspectRatio={contentFit === 'cover' ? 'xMidYMid slice' : 'xMidYMid meet'}
            filter={`url(#${id})`}
            onLoad={(event) => {
              // SVG melder om billedet, men har ingen særskilt hændelse for filtertegningen.
              // Ved cachetræf på Android kan onLoad udeblive, så originalen bliver liggende.
              const { width, height } = event.nativeEvent.source;
              if (width > 0 && height > 0) setSvgKlar(true);
            }}
          />
        </Svg>
      )}
    </View>
  );
}
