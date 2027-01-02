import { synligeLinjer, type AarSpaend, type LinjeEntry, type Periode } from '@daa/core';
import { KORT_LAG, type KortLag } from '@daa/core';
import { useMemo, useState } from 'react';
import { Keyboard, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import type { KortFiltre } from '../../data/kortFiltre';
import type { Slaegt } from '../../data/slaegter';
import { Border, Colors, Fonts, NavigationSize, Radius, Shadow, Space } from '../../theme/tokens';

// Pillen er synligt lavere end trykfladen; hitSlop giver de manglende punkter over og under.
const LODRET_SLOP = Math.ceil((NavigationSize.pressTarget - NavigationSize.mapChip) / 2);
const SLOP = { top: LODRET_SLOP, bottom: LODRET_SLOP };
import { BtnLabel } from '../Typography';
import { KortSlaegtArk } from './KortSlaegtArk';
import { LagArk } from './LagArk';
import { LinjeArk, linjeNavn } from './LinjeArk';
import { PeriodeArk } from './PeriodeArk';

type Props = {
  filtre: KortFiltre;
  linjer: LinjeEntry[] | null; // null: ingen linjepille, fordi der ikke er valgt netop én slægt
  slaegter?: readonly Slaegt[]; // at vælge imellem; udeladt på en slægts eget kort
  aner?: { navn: string; valgt: boolean; onVaelg(): void }; // læserens aner som genvej i valget af slægter
  spaend: AarSpaend[];
  antalUdenAar(periode: Periode): number;
  lagtal: Record<KortLag, number>;
  onFiltre(f: KortFiltre): void;
};

export function KortPiller({ filtre, linjer, slaegter = [], aner, spaend, antalUdenAar, lagtal, onFiltre }: Props) {
  const [arkSynligt, saetArkSynligt] = useState(false);
  const [periodeArk, saetPeriodeArk] = useState(false);
  const { periode, visUdenAar } = filtre;
  const periodeTekst = periode ? `${periode.fra}–${periode.til}` : 'Alle år ▾';
  const valgbareLinjer = useMemo(() => synligeLinjer(linjer ?? []), [linjer]);
  const valgtLinje = valgbareLinjer.find(({ linje }) => linje === filtre.linje);
  const [lagArk, saetLagArk] = useState(false);
  const lagTilbage = filtre.lag.length < KORT_LAG.length;
  const lagTekst = lagTilbage ? `${filtre.lag.length} af ${KORT_LAG.length} slags ▾` : 'Alt ▾';
  const [slaegtArk, saetSlaegtArk] = useState(false);
  const valgteNavne = slaegter.filter(({ slug }) => filtre.slaegter.includes(slug)).map(({ navn }) => navn);
  const slaegtTekst = aner?.valgt ? `${aner.navn} ▾` : valgteNavne.length === 0 ? 'Alle slægter ▾'
    : valgteNavne.length === 1 ? valgteNavne[0] : `${valgteNavne[0]} + ${valgteNavne.length - 1}`;
  // En linje hører til én slægt, så den falder væk, når slægterne skifter.
  const vaelgSlaegter = (slugs: string[]) => onFiltre({ ...filtre, slaegter: slugs, linje: null });
  const foran = (ord: string, valgt: boolean) => <BtnLabel color={valgt ? Colors.inkOnInverse : Colors.inkMuted} style={styles.foran}>{ord}</BtnLabel>;
  const linjeTekst = valgtLinje ? linjeNavn(valgtLinje) : 'Linje ▾';

  return (
    <>
      <ScrollView
        horizontal
        showsHorizontalScrollIndicator={false}
        keyboardShouldPersistTaps="handled"
        contentContainerStyle={styles.piller}
      >
        {(slaegter.length > 1 || aner) && (
          <View style={[styles.pille, valgteNavne.length > 0 && styles.valgt]}>
            <Pressable accessibilityRole="button" accessibilityLabel={valgteNavne.length > 0 ? `Slægter: ${valgteNavne.join(', ')}` : slaegtTekst}
              accessibilityState={{ selected: valgteNavne.length > 0, expanded: slaegtArk }}
              hitSlop={SLOP} style={[styles.tryk, styles.etiket]}
              onPress={() => { Keyboard.dismiss(); saetSlaegtArk(true); }}>
              {foran('Viser', valgteNavne.length > 0)}
              <BtnLabel color={valgteNavne.length > 0 ? Colors.inkOnInverse : Colors.ink}>{slaegtTekst}</BtnLabel>
            </Pressable>
            {valgteNavne.length > 0 && (
              <Pressable accessibilityRole="button" accessibilityLabel="Vis alle slægter"
                hitSlop={SLOP} style={[styles.tryk, styles.fjern]} onPress={() => vaelgSlaegter([])}>
                <BtnLabel color={Colors.inkOnInverse}>×</BtnLabel>
              </Pressable>
            )}
          </View>
        )}
        {linjer && <View style={[styles.pille, valgtLinje && styles.valgt]}>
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
        </View>}
        <Pressable accessibilityRole="button" accessibilityLabel={`Med ${lagTekst}`}
          accessibilityState={{ selected: lagTilbage, expanded: lagArk }}
          hitSlop={SLOP} style={[styles.pille, styles.tryk, styles.etiket, lagTilbage && styles.valgt]}
          onPress={() => { Keyboard.dismiss(); saetLagArk(true); }}>
          {foran('Med', lagTilbage)}
          <BtnLabel color={lagTilbage ? Colors.inkOnInverse : Colors.ink}>{lagTekst}</BtnLabel>
        </Pressable>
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
      </ScrollView>
      {slaegtArk && (
        <KortSlaegtArk slaegter={slaegter} valgte={filtre.slaegter} aner={aner} onValgte={vaelgSlaegter} onLuk={() => saetSlaegtArk(false)} />
      )}
      {periodeArk && (
        <PeriodeArk spaend={spaend} periode={periode} visUdenAar={visUdenAar} antalUdenAar={antalUdenAar}
          onLuk={() => saetPeriodeArk(false)}
          onVaelg={(nyPeriode, medUdenAar) => {
            saetPeriodeArk(false);
            onFiltre({ ...filtre, periode: nyPeriode, visUdenAar: medUdenAar });
          }} />
      )}
      <LagArk synlig={lagArk} valgte={filtre.lag} lagtal={lagtal}
        onLuk={() => saetLagArk(false)} onValgte={(lag) => onFiltre({ ...filtre, lag })} />
      <LinjeArk synlig={arkSynligt} linjer={valgbareLinjer} valgt={filtre.linje}
        onLuk={() => saetArkSynligt(false)}
        onVaelg={(linje) => {
          saetArkSynligt(false);
          onFiltre({ ...filtre, linje });
        }} />
    </>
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
    ...Shadow.card,
  },
  valgt: { backgroundColor: Colors.ink, borderColor: Colors.ink }, // som på web: bordeaux er til det, man kan trykke på
  tryk: {
    minHeight: NavigationSize.mapChip,
    minWidth: NavigationSize.mapChip,
    alignItems: 'center',
    justifyContent: 'center',
  },
  etiket: { paddingHorizontal: Space[3], flexDirection: 'row', gap: 4 },
  foran: { fontFamily: Fonts.sans },
  fjern: { minWidth: NavigationSize.pressTarget },
});
