import { StyleSheet, View } from 'react-native';
import {
  bogensNavnTekst, faktaLinjeVaerdi, faktaTypeNavn, grupperKunI, ogsaaSomTekst, redaktionensMaerke, redaktionensTekst, udgaveNoteTekst, vaerdierMedSted, visningForFoedtISlaegten,
} from '@daa/core';
import type { RedaktionensKilde, RedaktionensOplysning, UdgaveFaktaVisning } from '@daa/core';
import { FaktaKilde } from './FaktaKilde';
import { Body, Mono } from './Typography';
import { Border, Colors } from '../theme/tokens';

// #552: redaktionens kilder, hver på sin linje.
const redaktionensKildelinjer = (kilder: RedaktionensKilde[]) =>
  kilder.map((k) => <FaktaKilde key={`${k.tekst}:${k.vurdering}`} source={{ label: k.tekst, vurdering: k.vurdering }} />);

// #552: redaktionens oplysning under bogens ord, i notens skrift og farve. Uden ⓘ læser skærmlæseren oplysning og kilde
// som ét element; med ⓘ må gruppen ikke være ét element (så kan knappen ikke nås), og teksten siger selv kilderne.
function Redaktionens({ oplysninger }: { oplysninger: RedaktionensOplysning[] }) {
  return oplysninger.map((o) => {
    const medKnap = o.kilder.some((k) => k.vurdering);
    const tekst = redaktionensTekst(o);
    return (
      <View key={`${o.ved ?? ''}:${o.vaerdi}`} accessible={!medKnap}>
        <Body size={12} color={Colors.bordeaux} accessibilityLabel={medKnap ? [tekst, ...o.kilder.map((k) => k.tekst)].join('. ') : undefined}>{tekst}</Body>
        {redaktionensKildelinjer(o.kilder)}
      </View>
    );
  });
}

// Fakta for den valgte udgave — port af web's PersonFakta (web/src/components/PersonFakta.tsx): faktanavn og værdi;
// kun uenighed med en anden udgave vises (»… skriver: …«), enighed er støj; kilden står kun under »Andre udsagn«
// (omstridte fakta), ellers nederst under »Kilde i Aarbogen«; det, kun en anden udgave har, samles under »Kun i …«.
// `foedt`: navne-rækken hedder »Fornavne« for født i slægten og for en ingift med udskilte fornavne (#537,
// `l.fornavne`; fødenavnet står da i egen række), ellers »Navn« (core faktaTypeNavn).
export function FaktaListe({ visning: raa, foedt = false, koen = null }: { visning: UdgaveFaktaVisning; foedt?: boolean; koen?: string | null }) {
  // født i slægten: ingen Fødenavn-række og ingen deling (projektejeren 30/11, #537 variant A)
  const visning = foedt ? visningForFoedtISlaegten(raa) : raa;
  return (
    <View>
      {visning.linjer.map((l) => (
        <View key={l.noegle} style={styles.faktaRaekke}>
          <Mono size={9.5} color={Colors.inkMuted} style={styles.faktaNavn}>{faktaTypeNavn(l.faktatype, { foedtISlaegten: foedt, fornavne: l.fornavne != null, medSlaegtsnavn: l.valgtNavn?.medSlaegtsnavn === true })}</Mono>
          <View style={{ flex: 1, minWidth: 0, gap: 4 }}>
            {l.omstridt ? <Mono size={9.5} color={Colors.bordeaux} style={styles.omstridt}>omstridt</Mono> : null}
            {/* #541: hele linjen er en dæmpet note (hovedopslaget mangler typen) */}
            {l.daempet ? <Body size={12} color={Colors.inkMuted}>{ogsaaSomTekst(l.daempet, koen)}</Body> : null}
            {!l.daempet && l.vaerdi !== '' ? <Body size={13.5} color={Colors.inkSecondary} style={{ lineHeight: 13.5 * 1.3 }}>{faktaLinjeVaerdi(l)}{l.sted ? <Body size={12} color={Colors.inkMuted} style={{ lineHeight: 13.5 * 1.3 }}>{` · ${l.sted}`}</Body> : null}</Body> : null}
            {/* #537/#521/#543: navnet er taget fra det rensede navn — bogens egen tekst står under (som web) */}
            {!l.daempet && l.vaerdi !== '' && bogensNavnTekst(l) ? <Body size={12} color={Colors.inkMuted}>{bogensNavnTekst(l)}</Body> : null}
            {/* #552: linjens egen værdi er redaktionens */}
            {l.erRedaktionens ? <View>{redaktionensKildelinjer(redaktionensMaerke(l.erRedaktionens))}</View> : null}
            {l.ogsaaSom?.map((o) => <Body key={`${o.udgave.sourceId}:${o.frase}:${o.vaerdi}`} size={12} color={Colors.inkMuted}>{ogsaaSomTekst(o, koen)}</Body>)}
            {l.vaerdi !== '' ? l.noter.filter((n) => n.art !== 'enig').map((n) => (
              <Body key={`${n.art}:${n.udgave.sourceId}`} size={12} color={Colors.bordeaux}>{udgaveNoteTekst(n, l)}</Body>
            )) : null}
            {l.andre.length ? (
              <View style={{ gap: 4 }}>
                <Mono size={10} color={Colors.inkMuted}>Andre udsagn</Mono>
                {l.andre.map((o, i) => (
                  <View key={`${o.assertionId}:${i}`}>
                    <Body size={13.5} color={Colors.inkSecondary}>{o.value}</Body>
                    <FaktaKilde source={o.source} />
                  </View>
                ))}
              </View>
            ) : null}
            {l.redaktionens ? <Redaktionens oplysninger={l.redaktionens} /> : null}
          </View>
        </View>
      ))}
      {grupperKunI(visning.kunI).map((g) => (
        <View key={g.udgave.sourceId} style={{ paddingTop: 10, gap: 3 }}>
          <Mono size={9.5} color={Colors.inkMuted} style={{ textTransform: 'uppercase', letterSpacing: 0.6 }}>{`Kun i ${g.udgave.label}`}</Mono>
          {g.raekker.map((k) => {
            const raekke = <Body key={k.faktatype} size={13} color={Colors.inkSecondary}>{`${faktaTypeNavn(k.faktatype, { foedtISlaegten: foedt })}: ${vaerdierMedSted(k.vaerdier, k.steder).join('; ')}`}</Body>;
            return k.redaktionens ? <View key={k.faktatype}>{raekke}<Redaktionens oplysninger={k.redaktionens} /></View> : raekke;
          })}
        </View>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  faktaRaekke: {
    flexDirection: 'row',
    gap: 12,
    paddingVertical: 8,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: Border.faint,
  },
  faktaNavn: { width: 84, paddingTop: 3, textTransform: 'uppercase', letterSpacing: 0.6 },
  omstridt: { alignSelf: 'flex-start', borderWidth: 1, borderColor: Colors.bordeaux, borderRadius: 4, paddingHorizontal: 5 },
});
