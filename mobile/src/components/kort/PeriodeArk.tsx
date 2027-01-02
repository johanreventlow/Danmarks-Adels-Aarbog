import type { AarSpaend, Periode } from '@daa/core';
import { useMemo, useState } from 'react';
import { Modal, Pressable, ScrollView, StyleSheet, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { Border, Colors, NavigationSize, Radius, Space } from '../../theme/tokens';
import { Body, BtnLabel, Serif } from '../Typography';
import { Tidslinje } from './Tidslinje';

type Props = {
  spaend: AarSpaend[];
  periode: Periode | null;
  visUdenAar: boolean;
  antalUdenAar(periode: Periode): number;
  onVaelg(periode: Periode | null, visUdenAar: boolean): void;
  onLuk(): void;
};

function aartrin(fra: number, til: number, trin: number): number[] {
  const aar: number[] = [];
  for (let n = Math.floor(fra / trin) * trin; n <= til; n += trin) aar.push(n);
  return aar;
}

export function PeriodeArk({ spaend, periode, visUdenAar, antalUdenAar, onVaelg, onLuk }: Props) {
  const { bottom } = useSafeAreaInsets();
  const { aartier, aarhundreder } = useMemo(() => {
    const graenser = spaend.flatMap(({ fra, til }) => [fra, til].filter((aar): aar is number => aar != null));
    const senest = Math.max(...graenser);
    return {
      aartier: graenser.length ? [...new Set([...aartrin(Math.min(...graenser), senest, 10), senest])] : [],
      aarhundreder: [...new Set(spaend.flatMap(({ fra, til }) => {
        const start = fra ?? til;
        const slut = til ?? fra;
        return start == null || slut == null ? [] : aartrin(start, slut, 100);
      }))].sort((a, b) => a - b),
    };
  }, [spaend]);
  const [udkast, saetUdkast] = useState(periode);
  const [medUdenAar, saetMedUdenAar] = useState(visUdenAar);
  const [aaben, saetAaben] = useState<'fra' | 'til' | null>(null);
  const valgt = udkast ?? (aartier.length ? { fra: aartier[0], til: aartier[aartier.length - 1] } : null);
  const aarvalg = valgt && aaben
    ? [...new Set([...aartier, valgt[aaben]])].filter((aar) => aaben === 'fra' || aar >= valgt.fra).sort((a, b) => a - b)
    : [];
  const udenAarTekst = valgt ? `Vis også dem uden årstal (${antalUdenAar(valgt)})` : '';

  return (
    <Modal visible transparent animationType="slide" onRequestClose={onLuk}>
      <View accessibilityViewIsModal style={styles.baggrund}>
        <Pressable accessibilityRole="button" accessibilityLabel="Luk periodevælger" style={styles.skrim} onPress={onLuk} />
        <View style={[styles.ark, { paddingBottom: Math.max(bottom, Space[4]) }]}>
          <View style={styles.haandtag} />
          <View style={styles.hoved}>
            <Serif accessibilityRole="header">Periode</Serif>
            <Valg tekst="Luk" onTryk={onLuk} />
          </View>
          <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={styles.liste}>
            {valgt ? (
              <>
                <Tidslinje spaend={spaend} periode={valgt} onVaelg={(p) => { saetUdkast(p); saetAaben(null); }} />
                <View style={styles.valg}>
                  <Valg tekst={`Fra ${valgt.fra}`} udvidet={aaben === 'fra'} onTryk={() => saetAaben(aaben === 'fra' ? null : 'fra')} />
                  <Valg tekst={`Til ${valgt.til}`} udvidet={aaben === 'til'} onTryk={() => saetAaben(aaben === 'til' ? null : 'til')} />
                </View>
                {aaben && (
                  <View style={styles.valg}>
                    {aarvalg.map((aar) => (
                      <Valg key={aar} tekst={String(aar)} valgt={aar === valgt[aaben]} onTryk={() => {
                        saetUdkast(aaben === 'fra' ? { fra: aar, til: Math.max(aar, valgt.til) } : { fra: valgt.fra, til: aar });
                        saetAaben(null);
                      }} />
                    ))}
                  </View>
                )}
                <View style={styles.valg}>
                  {aarhundreder.map((start) => (
                    <Valg key={start} tekst={`${start}-tallet`} valgt={udkast?.fra === start && udkast.til === start + 99}
                      onTryk={() => { saetUdkast({ fra: start, til: start + 99 }); saetAaben(null); }} />
                  ))}
                </View>
                <Pressable accessibilityRole="checkbox" accessibilityLabel={udenAarTekst} accessibilityState={{ checked: medUdenAar }}
                  onPress={() => saetMedUdenAar(!medUdenAar)} style={styles.afkrydsning}>
                  <BtnLabel accessible={false} color={Colors.bordeaux}>{medUdenAar ? '☑' : '☐'}</BtnLabel>
                  <Body>{udenAarTekst}</Body>
                </Pressable>
              </>
            ) : <Body>Ingen årstal at vælge imellem.</Body>}
          </ScrollView>
          <View style={styles.handlinger}>
            <Valg tekst="Hele perioden" onTryk={() => onVaelg(null, true)} />
            {valgt && (
              <Pressable accessibilityRole="button" onPress={() => onVaelg(valgt, medUdenAar)}
                style={[styles.knap, styles.anvend]}>
                <BtnLabel color={Colors.inkOnInverse}>Vis periode</BtnLabel>
              </Pressable>
            )}
          </View>
        </View>
      </View>
    </Modal>
  );
}

function Valg({ tekst, valgt, udvidet, onTryk }: { tekst: string; valgt?: boolean; udvidet?: boolean; onTryk(): void }) {
  return (
    <Pressable accessibilityRole="button" accessibilityState={{ selected: valgt, expanded: udvidet }}
      onPress={onTryk} style={[styles.knap, valgt && styles.valgt]}>
      <BtnLabel color={valgt ? Colors.bordeaux : Colors.ink}>{tekst}</BtnLabel>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  baggrund: { flex: 1, backgroundColor: Colors.scrim, justifyContent: 'flex-end' },
  skrim: { flex: 1 },
  ark: {
    backgroundColor: Colors.surfaceGround, maxHeight: NavigationSize.sheetMaxHeight,
    borderTopLeftRadius: Radius.sheet, borderTopRightRadius: Radius.sheet,
    paddingHorizontal: Space[4], paddingTop: Space[3],
  },
  haandtag: {
    width: NavigationSize.sheetHandleWidth, height: Space[1],
    borderRadius: Radius.round, backgroundColor: Colors.lineStrong, alignSelf: 'center',
  },
  hoved: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', marginTop: Space[1] },
  liste: { gap: Space[2], paddingVertical: Space[2] },
  valg: { flexDirection: 'row', flexWrap: 'wrap', gap: Space[2] },
  handlinger: { flexDirection: 'row', flexWrap: 'wrap', justifyContent: 'space-between', gap: Space[2], paddingTop: Space[2] },
  afkrydsning: { flexDirection: 'row', alignItems: 'center', gap: Space[2], minHeight: NavigationSize.pressTarget },
  knap: {
    minHeight: NavigationSize.pressTarget, minWidth: NavigationSize.pressTarget, justifyContent: 'center',
    alignItems: 'center', paddingHorizontal: Space[2], borderRadius: Radius.field,
    borderWidth: StyleSheet.hairlineWidth, borderColor: Border.light, backgroundColor: Colors.surfaceRaised,
  },
  valgt: { backgroundColor: Colors.bordeauxTint, borderColor: Colors.bordeaux },
  anvend: { backgroundColor: Colors.bordeaux, borderColor: Colors.bordeaux },
});
