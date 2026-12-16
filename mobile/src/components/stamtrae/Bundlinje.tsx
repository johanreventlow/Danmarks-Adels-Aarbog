import type { Ref } from 'react';
import { Pressable, StyleSheet, View, type LayoutChangeEvent } from 'react-native';
import type { Visning } from '@/store/useStore';
import { Border, Colors, NavigationSize, Radius, Space } from '@/theme/tokens';
import { BtnLabel } from '../Typography';
import { FamilieIkon, GenerationerIkon, SlaegtledIkon, SlaegtskabIkon } from './ikoner';

// Overgang: Familie-ikonet tegnes nu mod en baggrund; bundlinjen afløses af skifteren (#714).
function FamilieIkonIBundlinje({ color, size }: { color: string; size: number }) {
  return <FamilieIkon color={color} size={size} baggrund={color === Colors.onBordeaux ? Colors.bordeaux : Colors.surfaceRaised} />;
}

const VISNINGER = [
  { id: 'familie', navn: 'Familier', label: 'Familier – familien omkring personen', Ikon: FamilieIkonIBundlinje },
  { id: 'generationer', navn: 'Generationer', label: 'Generationer – op og ned gennem generationerne', Ikon: GenerationerIkon },
  { id: 'slaegtled', navn: 'Slægtled', label: 'Slægtled – slægtleddene side om side', Ikon: SlaegtledIkon },
] as const;
const SLAEGTSKAB_NAVN = 'Find familieforbindelse';

export function Bundlinje({ visning, onVisning, slaegtskab, slaegtskabRef, onLayout }: {
  visning: Visning;
  onVisning: (v: Visning) => void;
  slaegtskab?: { aaben: boolean; onPress: () => void };
  slaegtskabRef?: Ref<View>;
  onLayout?: (e: LayoutChangeEvent) => void;
}) {
  return (
    <View style={styles.bundlinje} onLayout={onLayout}>
      <View style={styles.visninger}>
        {VISNINGER.map(({ id, navn, label, Ikon }) => {
          const valgt = id === visning;
          return (
            <Pressable key={id} accessibilityRole="button" accessibilityLabel={label}
              accessibilityState={{ selected: valgt }} onPress={() => onVisning(id)}
              style={[styles.knap, valgt && styles.valgt]}>
              <Ikon size={NavigationSize.smallCrest} color={valgt ? Colors.onBordeaux : Colors.inkMuted} />
              {valgt && (
                <BtnLabel color={Colors.onBordeaux} numberOfLines={1} style={styles.navn}>{navn}</BtnLabel>
              )}
            </Pressable>
          );
        })}
      </View>
      {slaegtskab && (
        <Pressable ref={slaegtskabRef} style={[styles.knap, styles.omrids]}
          onPress={slaegtskab.onPress} accessibilityRole="button" accessibilityLabel={SLAEGTSKAB_NAVN}
          accessibilityState={{ expanded: slaegtskab.aaben }}>
          <SlaegtskabIkon size={NavigationSize.smallCrest} color={Colors.bordeaux} />
        </Pressable>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  bundlinje: {
    flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: Space[3],
    paddingHorizontal: Space[4], paddingVertical: Space[1],
    backgroundColor: Colors.surfaceRaised, borderTopColor: Border.light, borderTopWidth: StyleSheet.hairlineWidth,
  },
  visninger: { flexDirection: 'row', alignItems: 'center', flexShrink: 1, gap: Space[1] },
  knap: {
    flexDirection: 'row', alignItems: 'center', justifyContent: 'center',
    minWidth: NavigationSize.pressTarget, minHeight: NavigationSize.pressTarget,
  },
  valgt: {
    flexShrink: 1, gap: Space[1], paddingHorizontal: Space[2], paddingVertical: Space[1],
    borderRadius: Radius.round, backgroundColor: Colors.bordeaux,
  },
  navn: { flexShrink: 1 },
  omrids: { borderWidth: 1.5, borderColor: Colors.bordeaux, borderRadius: Radius.round },
});
