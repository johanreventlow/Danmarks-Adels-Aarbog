// Stedets fortælling øverst i kortets ark: læserens egen forbindelse, hvad slægternes møde består i, og godsets ejere gennem tiden
// (spec 2026-12-29-web-og-kort-flere-slaegter, spor B). Reglerne er @daa/core's kortHistorie.
import {
  anekreds, ejefald, godsHistorie, godsPeriodeAar, konfTekst, medStort, moedeTekst, punktSlaegter, stedetsForbindelser, stedetsSlaegter,
  type GodsHistorie, type StedForbindelse,
} from '@daa/core';
import { useMemo, useState } from 'react';
import { Pressable, StyleSheet, View } from 'react-native';
import type { StedIndhold } from '../../data/kort';
import { useStore } from '../../store/useStore';
import { Border, Colors, NavigationSize, Radius, Space, Type } from '../../theme/tokens';
import { SlaegtsMaerke } from '../SlaegtsMaerke';
import { Body, BtnLabel, Kicker, Serif } from '../Typography';

const VIST = 3; // forbindelser og perioder, før læseren beder om alle
const LILLE_VAABEN = 24;

/** `personId`: den, kortet handler om; ellers læseren selv. `slaegter`: kortets valgte slægter. */
export function StedFortaelling({ indhold, personId, slaegter: valgte, onPerson }: {
  indhold: StedIndhold; personId: string | null; slaegter: readonly string[]; onPerson(id: string): void;
}) {
  const model = useStore((s) => s.model);
  const slaegter = useStore((s) => s.slaegter);
  const estates = useStore((s) => s.aux?.estateList);
  const meId = useStore((s) => s.meId);
  const erMig = useStore((s) => s.meRolle === 'mig');
  const fraId = personId ?? (model && meId ? model.canonicalIdById?.[meId] ?? meId : null);
  const kreds = useMemo(() => (model && fraId ? anekreds(model, fraId) : null), [model, fraId]);
  const ejere = useMemo(() => indhold.grupper.flatMap((g) => (g.art === 'gods' ? g.ejere.raekker : [])), [indhold]);
  const forbindelser = useMemo(() => (model && kreds ? stedetsForbindelser(model, kreds, indhold.punkter, ejere) : []), [model, kreds, indhold, ejere]);
  const moede = useMemo(() => {
    if (!model || valgte.length < 2) return null;
    const af = punktSlaegter(model, slaegter, estates ?? []);
    return moedeTekst(indhold.punkter, af, stedetsSlaegter(indhold.punkter, af, valgte));
  }, [model, slaegter, estates, valgte, indhold]);
  const historier = useMemo(() => (model ? indhold.grupper.flatMap((g) => {
    if (g.art !== 'gods') return [];
    const historie = godsHistorie(g.ejere.raekker, model, slaegter);
    return historie.perioder.length > 1 ? [{ navn: g.navn, estateId: g.estateId, historie }] : [];
  }) : []), [model, indhold, slaegter]);
  if (!model) return null;
  const fra = fraId ? model.byId[fraId] : undefined;
  return (
    <>
      {fra && forbindelser.length > 0 && (
        <Forbindelser forbindelser={forbindelser} hvem={erMig && fraId !== null && (personId === null || personId === meId) ? null : fra.name} sted={indhold.overskrift} onPerson={onPerson} />
      )}
      {moede && (
        <View style={styles.boks}>
          <Kicker accessibilityRole="header">Her mødes slægterne</Kicker>
          <Body>{moede}</Body>
        </View>
      )}
      {historier.map(({ navn, estateId, historie }) => (
        <Historie key={estateId} titel={historier.length > 1 ? `${navn} gennem tiden` : 'Godsets ejere gennem tiden'} historie={historie} onPerson={onPerson} />
      ))}
    </>
  );
}

/** hvem: null = læseren selv. */
function Forbindelser({ forbindelser, hvem, sted, onPerson }: { forbindelser: StedForbindelse[]; hvem: string | null; sted: string; onPerson(id: string): void }) {
  const model = useStore((s) => s.model)!;
  const [alle, saetAlle] = useState(false);
  const [vej, saetVej] = useState<string | null>(null);
  const hvis = hvem === null ? 'Din' : ejefald(hvem);
  const navn = (id: string) => model.byId[id]?.name ?? '';
  return (
    <View style={styles.boks}>
      <Kicker accessibilityRole="header">{`${hvis} forbindelse til ${sted}`}</Kicker>
      {(alle ? forbindelser : forbindelser.slice(0, VIST)).map((f) => (
        <View key={f.id} style={styles.forbindelse}>
          <Pressable accessibilityRole="link" onPress={() => onPerson(f.id)} style={styles.tryk}>
            <Serif size={Type.name.fontSize}>
              {f.led === 0 ? `${hvem ?? 'Du'} ${f.gjorde}.` : `${medStort(hvis)} ${f.ord}, ${navn(f.id)}, ${f.gjorde}.`}
            </Serif>
          </Pressable>
          {f.usikker && <Body size={Type.label.fontSize}>Vejen dertil går gennem et usikkert slægtskab.</Body>}
          {f.led > 1 && (
            <Pressable accessibilityRole="button" accessibilityState={{ expanded: vej === f.id }} onPress={() => saetVej(vej === f.id ? null : f.id)} style={styles.tryk}>
              <BtnLabel color={Colors.bordeaux}>{vej === f.id ? 'Skjul slægtskabet' : 'Vis slægtskabet'}</BtnLabel>
            </Pressable>
          )}
          {vej === f.id && f.vej.map((id, i) => {
            const usikker = i > 0 && (konfTekst(model.indexes.konfByEdge?.[`${f.vej[i - 1]}|${id}`])
              || (model.indexes.udgaveUenigByEdge?.[`${f.vej[i - 1]}|${id}`] ? 'udgaverne er uenige' : ''));
            return (
              <Body key={id} size={Type.label.fontSize}>
                {[`${i + 1}. ${navn(id)}`, model.byId[id]?.years, usikker].filter(Boolean).join(' · ')}
              </Body>
            );
          })}
        </View>
      ))}
      {forbindelser.length > VIST && !alle && (
        <Pressable accessibilityRole="button" onPress={() => saetAlle(true)} style={styles.tryk}>
          <BtnLabel color={Colors.bordeaux}>{`Vis alle ${forbindelser.length}`}</BtnLabel>
        </Pressable>
      )}
    </View>
  );
}

function Historie({ titel, historie: { perioder, udenAar }, onPerson }: { titel: string; historie: GodsHistorie; onPerson(id: string): void }) {
  const [alle, saetAlle] = useState(false);
  const slugs = [...new Set(perioder.flatMap((p) => (p.slags === 'ejer' ? [p.slaegt?.slug ?? ''] : [])))];
  return (
    <View style={styles.boks}>
      <Kicker accessibilityRole="header">{titel}</Kicker>
      {/* Bjælken er billedet; rækkerne under den siger det samme med ord. */}
      <View accessibilityElementsHidden importantForAccessibility="no-hide-descendants" style={styles.bjaelke}>
        {perioder.map((p, i) => (
          <View key={i} style={[styles.stykke, { flex: p.andel }, p.slags === 'hul' ? styles.hul : slugs.indexOf(p.slaegt?.slug ?? '') % 2 ? styles.anden : styles.foerste]}>
            {p.slags === 'ejer' && p.slaegt && p.andel > 0.12 && <SlaegtsMaerke slaegt={p.slaegt} storrelse={LILLE_VAABEN} />}
          </View>
        ))}
      </View>
      {(alle ? perioder : perioder.slice(0, VIST + 2)).map((p, i) => {
        if (p.slags === 'hul') return <Body key={i} size={Type.label.fontSize} color={Colors.inkMuted} style={styles.periode}>{`${godsPeriodeAar(p)} · Ingen ejer oplyst`}</Body>;
        const tekst = `${godsPeriodeAar(p)} · ${p.navn}${p.personIds.length > 1 ? ` · ${p.personIds.length} ejere` : ''}`;
        return p.personIds.length > 1 ? <Body key={i} size={Type.label.fontSize} style={styles.periode}>{tekst}</Body> : (
          <Pressable key={i} accessibilityRole="link" onPress={() => onPerson(p.personIds[0])} style={styles.tryk}>
            <Body size={Type.label.fontSize}>{tekst}</Body>
          </Pressable>
        );
      })}
      {perioder.length > VIST + 2 && !alle && (
        <Pressable accessibilityRole="button" onPress={() => saetAlle(true)} style={styles.tryk}>
          <BtnLabel color={Colors.bordeaux}>{`Vis alle ${perioder.length} perioder`}</BtnLabel>
        </Pressable>
      )}
      {udenAar > 0 && <Body size={Type.label.fontSize} color={Colors.inkMuted}>{udenAar === 1 ? 'Én ejer står uden årstal.' : `${udenAar} ejere står uden årstal.`}</Body>}
    </View>
  );
}

const styles = StyleSheet.create({
  boks: { marginTop: Space[3], paddingTop: Space[2], borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: Border.light },
  forbindelse: { paddingBottom: Space[1] },
  tryk: { minHeight: NavigationSize.pressTarget, justifyContent: 'center' },
  bjaelke: { flexDirection: 'row', height: 32, marginVertical: Space[2], borderRadius: Radius.field, overflow: 'hidden' },
  stykke: { alignItems: 'center', justifyContent: 'center', overflow: 'hidden', borderRightWidth: StyleSheet.hairlineWidth, borderRightColor: Colors.surfaceRaised },
  foerste: { backgroundColor: Colors.surfaceSunken },
  anden: { backgroundColor: Colors.gold },
  hul: { borderWidth: StyleSheet.hairlineWidth, borderStyle: 'dashed', borderColor: Border.medium },
  periode: { paddingVertical: Space[1] },
});
