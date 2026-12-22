import { Pressable, StyleSheet, useWindowDimensions, View } from 'react-native';
import { BtnLabel } from '@/components/Typography';
import { VAELGER_H } from '@/components/generationerGeometri';
import type { SporLinje } from '@/data/sporLinje';
import { Border, Colors, NavigationSize, Radius, Space } from '@/theme/tokens';

const SIDER = [
  { id: 'mand', navn: 'Mandslinje', label: 'Mandslinje – far først' },
  { id: 'kvinde', navn: 'Kvindelinje', label: 'Kvindelinje – mor først' },
] as const;
const PILLE_TOP = 2;
const PILLE_H = 28;

/**
 * Slægts linjevalg: hvem står først i hvert led. Tegnes lavt og roligt (ingen bordeaux, ingen glidning), så
 * Familie | Slægt forbliver den tydeligste kontrol. Ved normal tekst optager den kun VAELGER_H, og resten af
 * trykfladen rækker ned over båndet, der ikke tager imod tryk.
 */
export function SporLinjeVaelger({ valgt, onVaelg }: { valgt: SporLinje; onVaelg: (l: SporLinje) => void }) {
  const stor = useWindowDimensions().fontScale > 1.2;
  return (
    <View testID="spor-linje" accessibilityRole="tablist" style={[styles.raekke, stor ? styles.stor : styles.normal]}>
      {SIDER.map(({ id, navn, label }, i) => {
        const erValgt = id === valgt;
        return (
          <Pressable key={id} accessibilityRole="tab" accessibilityLabel={label}
            accessibilityState={{ selected: erValgt }} onPress={() => onVaelg(id)} style={styles.flade}>
            {/* Ved normal tekst danner de to halvdele én pille; brudt på to linjer er hver sin. */}
            <View style={[styles.side, stor ? styles.hel : i === 0 ? styles.venstre : styles.hoejre,
              erValgt && styles.sideValgt]}>
              <BtnLabel size={12} color={erValgt ? Colors.ink : Colors.inkMuted}>{navn}</BtnLabel>
            </View>
          </Pressable>
        );
      })}
    </View>
  );
}

const styles = StyleSheet.create({
  raekke: { flexDirection: 'row', justifyContent: 'center', minHeight: NavigationSize.pressTarget, zIndex: 1 },
  normal: { marginBottom: VAELGER_H - NavigationSize.pressTarget },
  stor: { marginBottom: 0, flexWrap: 'wrap', paddingHorizontal: Space[4] },
  flade: { minHeight: NavigationSize.pressTarget, paddingTop: PILLE_TOP, flexShrink: 1 },
  side: {
    minHeight: PILLE_H, justifyContent: 'center', alignItems: 'center', paddingHorizontal: Space[3],
    borderColor: Border.light, borderTopWidth: StyleSheet.hairlineWidth, borderBottomWidth: StyleSheet.hairlineWidth,
  },
  venstre: {
    borderLeftWidth: StyleSheet.hairlineWidth, borderTopLeftRadius: Radius.round, borderBottomLeftRadius: Radius.round,
  },
  hoejre: {
    borderRightWidth: StyleSheet.hairlineWidth, borderTopRightRadius: Radius.round, borderBottomRightRadius: Radius.round,
  },
  hel: { borderWidth: StyleSheet.hairlineWidth, borderRadius: Radius.round },
  sideValgt: { backgroundColor: Colors.surfaceSunken },
});
