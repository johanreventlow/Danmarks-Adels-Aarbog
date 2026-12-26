// #389 (projektejeren 1/12): kildelinjen under »Andre udsagn« på personsiden — port af web's PersonFakta `Kilde`.
// Redaktionens vurdering (`source.vurdering` fra @daa/core's factSource) står som »jf. …« med et ⓘ; et tryk på ⓘ viser
// og skjuler forklaringen inline (touch har ingen hover). Kun RN-kerneprimitiver (Pressable, View), som skærmen i forvejen.
import { useState } from 'react';
import { Pressable, View } from 'react-native';
import { VURDERING_FORKLARING } from '@daa/core';
import type { PersonFactSource } from '@daa/core';
import { Body, Mono } from './Typography';
import { Colors } from '../theme/tokens';

export const VURDERING_INFO_NAVN = 'Hvad betyder »jf.«?';

export function FaktaKilde({ source }: { source: Pick<PersonFactSource, 'label'> & { vurdering?: boolean } }) {
  const [aaben, setAaben] = useState(false);
  if (!source.vurdering) {
    return <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 2 }}>{source.label}</Mono>;
  }
  return (
    <View style={{ marginTop: 2 }}>
      <View style={{ flexDirection: 'row', alignItems: 'center', gap: 4 }}>
        <Mono size={10} color={Colors.inkMuted} style={{ flexShrink: 1 }}>{source.label}</Mono>
        <Pressable onPress={() => setAaben((a) => !a)} accessibilityRole="button" accessibilityLabel={VURDERING_INFO_NAVN}
          accessibilityState={{ expanded: aaben }} hitSlop={10}>
          <Mono size={11} color={Colors.inkMuted}>ⓘ</Mono>
        </Pressable>
      </View>
      {aaben ? <Body size={12} color={Colors.inkSecondary} style={{ marginTop: 2 }}>{VURDERING_FORKLARING}</Body> : null}
    </View>
  );
}
