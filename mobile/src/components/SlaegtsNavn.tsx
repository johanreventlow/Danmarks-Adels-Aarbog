// En slægts navn, med dødskors når slægten er uddød (forsiden og slægtsoversigterne; aldrig ved personer).
// Korset er tegnet som på web (Doedskors.tsx), fordi skriftens † er pyntet.
import { erUddoed } from '@daa/core';
import { StyleSheet, View } from 'react-native';
import Svg, { Path } from 'react-native-svg';
import { Colors, scaleType, Type } from '../theme/tokens';
import { Serif } from './Typography';
import type { ComponentProps } from 'react';

type Props = Omit<ComponentProps<typeof Serif>, 'children' | 'size'> & { slaegt: { slug: string; navn: string }; size: number };

/** Det, skærmlæseren siger om slægten. */
export const slaegtEtiket = ({ slug, navn }: Props['slaegt']) => (erUddoed(slug) ? `${navn}, uddød slægt` : navn);

export function SlaegtsNavn({ slaegt, size, style, ...rest }: Props) {
  const uddoed = erUddoed(slaegt.slug);
  const navn = <Serif {...rest} accessibilityLabel={uddoed ? slaegtEtiket(slaegt) : undefined} size={size} style={[style, uddoed && styles.navn]}>{slaegt.navn}</Serif>;
  if (!uddoed) return navn;
  const hoejde = scaleType(size) * 0.6;
  return (
    <View style={[styles.raekke, { gap: hoejde * 0.35 }]}>
      {navn}
      <View testID="doedskors" aria-hidden>
        <Svg width={hoejde * 0.625} height={hoejde} viewBox="0 0 40 64">
          <Path d="M20 0V64M2 20H38" stroke={Colors.inkMuted} strokeWidth={size >= Type.displayXl.fontSize ? 4 : 5.5 /* i små størrelser bliver den tynde streg for utydelig */} />
        </Svg>
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  raekke: { flexDirection: 'row', alignItems: 'baseline' },
  navn: { flexShrink: 1 },
});
