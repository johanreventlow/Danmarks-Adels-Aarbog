import { synligeLinjer, type LinjeEntry } from '@daa/core';
import { useMemo, useState } from 'react';
import { Keyboard, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import type { KortFiltre } from '../../data/kortFiltre';
import { Border, Colors, NavigationSize, Radius, Space } from '../../theme/tokens';

// Pillen er synligt lavere end trykfladen; hitSlop giver de manglende punkter over og under.
const LODRET_SLOP = Math.ceil((NavigationSize.pressTarget - NavigationSize.mapChip) / 2);
const SLOP = { top: LODRET_SLOP, bottom: LODRET_SLOP };
import { BtnLabel } from '../Typography';
import { LinjeArk, linjeNavn } from './LinjeArk';

type Props = {
  filtre: KortFiltre;
  linjer: LinjeEntry[];
  onFiltre(f: KortFiltre): void;
};

export function KortPiller({ filtre, linjer, onFiltre }: Props) {
  const [arkSynligt, saetArkSynligt] = useState(false);
  const valgbareLinjer = useMemo(() => synligeLinjer(linjer), [linjer]);
  const valgtLinje = valgbareLinjer.find(({ linje }) => linje === filtre.linje);
  const linjeTekst = valgtLinje ? linjeNavn(valgtLinje) : 'Linje ▾';

  return (
    <>
      <ScrollView
        horizontal
        showsHorizontalScrollIndicator={false}
        keyboardShouldPersistTaps="handled"
        contentContainerStyle={styles.piller}
      >
        <View style={[styles.pille, valgtLinje && styles.valgt]}>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={linjeTekst}
            accessibilityState={{ selected: !!valgtLinje, expanded: arkSynligt }}
            hitSlop={SLOP}
            style={[styles.tryk, styles.etiket]}
            onPress={() => {
              Keyboard.dismiss();
              saetArkSynligt(true);
            }}
          >
            <BtnLabel color={valgtLinje ? Colors.inkOnInverse : Colors.ink}>{linjeTekst}</BtnLabel>
          </Pressable>
          {valgtLinje && (
            <Pressable
              accessibilityRole="button"
              accessibilityLabel="Fjern linjefilter"
              hitSlop={SLOP}
              style={[styles.tryk, styles.fjern]}
              onPress={() => onFiltre({ ...filtre, linje: null })}
            >
              <BtnLabel color={Colors.inkOnInverse}>×</BtnLabel>
            </Pressable>
          )}
        </View>
        <FilterPille tekst="Besiddelser" valgt={filtre.besiddelser} laast={!filtre.personer}
          onTryk={() => onFiltre({ ...filtre, besiddelser: !filtre.besiddelser })} />
        <FilterPille tekst="Personer" valgt={filtre.personer} laast={!filtre.besiddelser}
          onTryk={() => onFiltre({ ...filtre, personer: !filtre.personer })} />
      </ScrollView>
      <LinjeArk synlig={arkSynligt} linjer={valgbareLinjer} valgt={filtre.linje}
        onLuk={() => saetArkSynligt(false)}
        onVaelg={(linje) => {
          saetArkSynligt(false);
          onFiltre({ ...filtre, linje });
        }} />
    </>
  );
}

function FilterPille({ tekst, valgt, laast, onTryk }: {
  tekst: string; valgt: boolean; laast: boolean; onTryk(): void;
}) {
  const disabled = valgt && laast;
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={tekst}
      accessibilityState={{ selected: valgt, disabled }}
      accessibilityHint={disabled ? 'Mindst én kategori skal være slået til.' : undefined}
      disabled={disabled} onPress={onTryk} hitSlop={SLOP}
      style={[styles.pille, styles.tryk, styles.etiket, valgt && styles.valgt]}>
      <BtnLabel color={valgt ? Colors.inkOnInverse : Colors.ink}>{tekst}</BtnLabel>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  // Luft til søgefeltet over og plads til trykfladens hitSlop under.
  piller: { gap: Space[2], alignItems: 'center', paddingTop: Space[2], paddingBottom: LODRET_SLOP },
  pille: {
    flexDirection: 'row',
    borderRadius: Radius.round,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: Border.medium,
    backgroundColor: Colors.surfaceRaised,
  },
  valgt: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
  tryk: {
    minHeight: NavigationSize.mapChip,
    minWidth: NavigationSize.mapChip,
    alignItems: 'center',
    justifyContent: 'center',
  },
  etiket: { paddingHorizontal: Space[3] },
  fjern: { minWidth: NavigationSize.pressTarget },
});
