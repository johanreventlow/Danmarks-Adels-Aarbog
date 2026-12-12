import { synligeLinjer, type AarSpaend, type LinjeEntry, type Periode } from '@daa/core';
import { useMemo, useState } from 'react';
import { Keyboard, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import type { KortLag } from '@daa/core';
import type { KortFiltre } from '../../data/kortFiltre';
import { Border, Colors, NavigationSize, Radius, Space } from '../../theme/tokens';

// Pillen er synligt lavere end trykfladen; hitSlop giver de manglende punkter over og under.
const LODRET_SLOP = Math.ceil((NavigationSize.pressTarget - NavigationSize.mapChip) / 2);
const SLOP = { top: LODRET_SLOP, bottom: LODRET_SLOP };
import { BtnLabel } from '../Typography';
import { LinjeArk, linjeNavn } from './LinjeArk';
import { PeriodeArk } from './PeriodeArk';

// Midlertidig bro til de to gamle piller (erstattes af »Lag«-pillen): Besiddelser = godslaget, Personer = de fire begivenhedslag.
const PERSONLAG: readonly KortLag[] = ['foedsel', 'vielse', 'doed', 'begravelse'];

type Props = {
  filtre: KortFiltre;
  linjer: LinjeEntry[];
  spaend: AarSpaend[];
  antalUdenAar(periode: Periode): number;
  onFiltre(f: KortFiltre): void;
};

export function KortPiller({ filtre, linjer, spaend, antalUdenAar, onFiltre }: Props) {
  const [arkSynligt, saetArkSynligt] = useState(false);
  const [periodeArk, saetPeriodeArk] = useState(false);
  const { periode, visUdenAar } = filtre;
  const periodeTekst = periode ? `${periode.fra}–${periode.til}` : 'Periode ▾';
  const valgbareLinjer = useMemo(() => synligeLinjer(linjer), [linjer]);
  const valgtLinje = valgbareLinjer.find(({ linje }) => linje === filtre.linje);
  const besiddelserValgt = filtre.lag.includes('gods');
  const personerValgt = PERSONLAG.some((l) => filtre.lag.includes(l));
  const saetPersoner = (til: boolean): KortLag[] => til
    ? [...new Set([...filtre.lag, ...PERSONLAG])]
    : filtre.lag.filter((l) => !PERSONLAG.includes(l));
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
        <View style={[styles.pille, periode && styles.valgt]}>
          <Pressable accessibilityRole="button" accessibilityLabel={periode ? `Periode ${periodeTekst}` : periodeTekst}
            accessibilityState={{ selected: !!periode, expanded: periodeArk }}
            hitSlop={SLOP} style={[styles.tryk, styles.etiket]}
            onPress={() => { Keyboard.dismiss(); saetPeriodeArk(true); }}>
            <BtnLabel color={periode ? Colors.inkOnInverse : Colors.ink}>{periodeTekst}</BtnLabel>
          </Pressable>
          {periode && (
            <Pressable accessibilityRole="button" accessibilityLabel="Fjern periodefilter"
              hitSlop={SLOP} style={[styles.tryk, styles.fjern]}
              onPress={() => onFiltre({ ...filtre, periode: null, visUdenAar: true })}>
              <BtnLabel color={Colors.inkOnInverse}>×</BtnLabel>
            </Pressable>
          )}
        </View>
        <FilterPille tekst="Besiddelser" valgt={besiddelserValgt} laast={!personerValgt}
          onTryk={() => onFiltre({ ...filtre, lag: besiddelserValgt ? filtre.lag.filter((l) => l !== 'gods') : [...filtre.lag, 'gods'] })} />
        <FilterPille tekst="Personer" valgt={personerValgt} laast={!besiddelserValgt}
          onTryk={() => onFiltre({ ...filtre, lag: saetPersoner(!personerValgt) })} />
      </ScrollView>
      {periodeArk && (
        <PeriodeArk spaend={spaend} periode={periode} visUdenAar={visUdenAar} antalUdenAar={antalUdenAar}
          onLuk={() => saetPeriodeArk(false)}
          onVaelg={(nyPeriode, medUdenAar) => {
            saetPeriodeArk(false);
            onFiltre({ ...filtre, periode: nyPeriode, visUdenAar: medUdenAar });
          }} />
      )}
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
