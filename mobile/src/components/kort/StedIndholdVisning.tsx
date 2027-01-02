import { BEGIVENHED_VERBUM, kortStedTalTekst, periodeVisning, stedEtiket } from '@daa/core';
import { Ionicons } from '@expo/vector-icons';
import type { ReactNode } from 'react';
import { FlatList, Pressable, StyleSheet, View } from 'react-native';
import { afstandTekst, type BegivenhedLinje, type KortEjer, type KortSted, type NaerSted, type StedGruppe, type StedIndhold, type VielseRaekke } from '../../data/kort';
import { Border, Colors, NavigationSize, Radius, Space, Type } from '../../theme/tokens';
import { Body, BtnLabel, Kicker, Serif } from '../Typography';
import { arkKanRulle, type ArkHoejde } from './KortArk';
import { VisVejKnap } from './VisVejKnap';

function personerTekst(antal: number) {
  return `${antal} ${antal === 1 ? 'person' : 'personer'}`;
}

function slagsTekst(slags: KortSted['slags']) {
  return slags === 'gods' ? 'Gods' : 'Sted';
}

export function afstandOgRetning({ km, retning }: NaerSted, noejagtighedM: number | null) {
  return [afstandTekst(km, noejagtighedM), retning].filter(Boolean).join(' ');
}

// Tallene som seglet på kortet: rækkerne i stedets boks (personer, vielser, godser), nuller udeladt.
export function stedTal({ personer, vielser, godser }: Pick<KortSted, 'personer' | 'vielser' | 'godser'>) {
  return kortStedTalTekst({ personer, vielser, godser });
}

export function StedRaekke({ sted, afstand, onTryk }: {
  sted: KortSted;
  afstand?: string;
  onTryk(sted: KortSted): void;
}) {
  const detaljer = [slagsTekst(sted.slags), stedTal(sted)].filter(Boolean).join(' · ');
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={[sted.navn, detaljer, afstand].filter(Boolean).join(', ')}
      onPress={() => onTryk(sted)} style={[styles.trykmaal, styles.sted]}>
      <View style={styles.tekstKolonne}>
        <Serif size={Type.name.fontSize}>{sted.navn}</Serif>
        <Body size={Type.label.fontSize} color={Colors.inkMuted}>{detaljer}</Body>
      </View>
      {afstand && <Body size={Type.label.fontSize} color={Colors.inkMuted}>{afstand}</Body>}
    </Pressable>
  );
}

type Raekke = { noegle: string } & (
  | { art: 'overskrift'; tekst: string }
  | { art: 'gruppe'; gruppe: StedGruppe }
  | { art: 'ejer'; ejer: KortEjer }
  | { art: 'begivenhed'; linje: BegivenhedLinje }
  | { art: 'vielse'; vielse: VielseRaekke }
  | { art: 'godsside'; estateId: string; navn: string }
  | { art: 'andetSted'; naer: NaerSted }
);

function stedetsRaekker(indhold: StedIndhold, hoejde: ArkHoejde, andreSteder: NaerSted[]): Raekke[] {
  if (hoejde === 'lille' || hoejde === 'skjult') return [];

  const raekker: Raekke[] = [];
  for (const gruppe of indhold.grupper) {
    if (gruppe.art === 'gods') {
      const noegle = `gods:${gruppe.estateId}`;
      raekker.push({ art: 'gruppe', noegle, gruppe });
      gruppe.ejere.raekker.forEach((ejer, i) => {
        raekker.push({ art: 'ejer', noegle: `${noegle}:${ejer.personId}:${i}`, ejer });
      });
    } else {
      raekker.push({ art: 'gruppe', noegle: `sted:${gruppe.placeId}`, gruppe });
    }
  }

  // En vielse med to synlige partnere vises som én række (indhold.vielser); personlinjerne beholder resten.
  // Med fokus (en persons eget kort) har alle vielser en række; ellers kun dem med to synlige partnere.
  const fokusRaekker = indhold.vielser.some((v) => v.fokus);
  const iVielseRaekke = (b: BegivenhedLinje['begivenheder'][number]) =>
    b.kind === 'vielse' && (fokusRaekker || b.partnere?.length === 1);
  const personlinjer = indhold.begivenheder
    .map((linje) => ({ ...linje, begivenheder: linje.begivenheder.filter((b) => !iVielseRaekke(b)) }))
    .filter((linje) => linje.begivenheder.length > 0);
  if (personlinjer.length || indhold.vielser.length) {
    raekker.push({ art: 'overskrift', noegle: 'begivenheder', tekst: 'Begivenheder her' });
    // Person- og vielsesrækker sorteres samlet efter første viste år (kun de begivenheder, der vises), så navn.
    const aarAf = (aar: (number | null)[]) => Math.min(Infinity, ...aar.filter((a): a is number => a != null));
    const sorteret = [
      ...personlinjer.map((linje) => ({
        aar: aarAf(linje.begivenheder.map((b) => b.aar)), navn: linje.navn,
        raekke: { art: 'begivenhed', noegle: `person:${linje.personId}`, linje } as Raekke,
      })),
      ...indhold.vielser.map((vielse) => ({
        aar: vielse.fra ?? Infinity, navn: vielse.partnere[0]?.navn ?? '',
        raekke: { art: 'vielse', noegle: vielse.noegle, vielse } as Raekke,
      })),
    ].sort((a, b) => (a.aar === b.aar ? 0 : a.aar - b.aar) || a.navn.localeCompare(b.navn, 'da'));
    for (const { raekke } of sorteret) raekker.push(raekke);
  }

  if (hoejde === 'hel') {
    for (const gruppe of indhold.grupper) {
      if (gruppe.art === 'gods') {
        raekker.push({ art: 'godsside', noegle: `side:${gruppe.estateId}`, estateId: gruppe.estateId, navn: gruppe.navn });
      }
    }
    if (andreSteder.length) {
      raekker.push({ art: 'overskrift', noegle: 'andre', tekst: 'Andre steder inden for 10 km' });
      for (const naer of andreSteder) {
        raekker.push({ art: 'andetSted', noegle: `andet:${naer.sted.noegle}`, naer });
      }
    }
  }
  return raekker;
}

export function begivenhedsTekst({ kind, aar, partnere, etiket, sted }: BegivenhedLinje['begivenheder'][number]) {
  const med = partnere?.length ? ` med ${partnere.map(({ navn }) => navn).join(' og ')}` : '';
  const aarTekst = (kind === 'fødsel' || kind === 'død') && aar !== null ? ` ${aar}` : '';
  // Stedet nævnes kun, når bogen præciserer det (»Testrup Kirke (koret)«); ellers står det allerede i overskriften.
  const stedTekst = sted.detalje?.trim() ? ` · ${stedEtiket(sted)}` : '';
  return `${BEGIVENHED_VERBUM[kind]}${med}${aarTekst}${stedTekst}${etiket ? ` · ${etiket}` : ''}`;
}

export function StedIndholdHoved({ overskrift, onLuk }: { overskrift: string; onLuk(): void }) {
  return (
    <View style={styles.hovedlinje}>
      <Serif accessibilityRole="header" style={styles.tekstKolonne}>{overskrift}</Serif>
      <Pressable accessibilityRole="button" accessibilityLabel="Luk valgt sted" onPress={onLuk} style={styles.luk}>
        <Ionicons name="close" size={NavigationSize.smallCrest} color={Colors.ink} />
      </Pressable>
    </View>
  );
}

export function StedIndholdVisning({ sted, indhold, hoejde, afstand, andreSteder, fortaelling, onPerson, onGods, onSted }: {
  sted: KortSted;
  indhold: StedIndhold;
  hoejde: ArkHoejde;
  afstand?: string;
  andreSteder: NaerSted[];
  fortaelling?: ReactNode; // læserens forbindelse, mødet og godsets historie; før rækkerne
  onPerson(id: string): void;
  onGods(id: string): void;
  onSted(sted: KortSted): void;
}) {
  const godser = indhold.grupper.filter((gruppe) => gruppe.art === 'gods');
  const metadata = (
    <View style={styles.metadata}>
      <Body size={Type.label.fontSize} color={Colors.inkMuted}>
        {[slagsTekst(indhold.slags), afstand, personerTekst(indhold.antalPersoner)].filter(Boolean).join(' · ')}
      </Body>
      {godser.map(({ estateId, navn, ejerTekst }) => (
        <Body key={estateId} size={Type.label.fontSize}>
          {godser.length > 1 ? `${navn} · ` : ''}{ejerTekst}
        </Body>
      ))}
      <View style={styles.vejraekke}>
        <VisVejKnap sted={sted} />
      </View>
      {indhold.ogsaa.length > 0 && <Body size={Type.label.fontSize}>også: {indhold.ogsaa.join(', ')}</Body>}
      {hoejde === 'lille' && indhold.grupper.map((gruppe) => gruppe.omtrentligTekst && (
        <Body key={gruppe.art === 'gods' ? `gods:${gruppe.estateId}` : `sted:${gruppe.placeId}`} size={Type.label.fontSize}>
          {indhold.grupper.length > 1 ? `${gruppe.navn} · ` : ''}{gruppe.omtrentligTekst}
        </Body>
      ))}
      {hoejde !== 'lille' && hoejde !== 'skjult' && fortaelling}
    </View>
  );

  function visRaekke({ item }: { item: Raekke }) {
    switch (item.art) {
      case 'overskrift':
        return <Kicker style={styles.afsnit}>{item.tekst}</Kicker>;
      case 'gruppe': {
        const { gruppe } = item;
        return (
          <View style={styles.afsnit}>
            {gruppe.navn !== indhold.overskrift && <BtnLabel>{gruppe.navn}</BtnLabel>}
            {gruppe.art === 'gods' && <Kicker>Ejere</Kicker>}
            {gruppe.omtrentligTekst && <Body size={Type.label.fontSize}>{gruppe.omtrentligTekst}</Body>}
          </View>
        );
      }
      case 'ejer': {
        const bogensPeriode = item.ejer.periode ? item.ejer.periodeRaw : periodeVisning(item.ejer);
        const periode = item.ejer.etiket ? `${bogensPeriode} · ${item.ejer.etiket}` : bogensPeriode;
        return (
          <Pressable accessibilityRole="link" accessibilityLabel={`${item.ejer.navn}, ${periode}`}
            onPress={() => onPerson(item.ejer.personId)} style={styles.person}>
            <Serif size={Type.name.fontSize}>{item.ejer.navn}</Serif>
            <Body size={Type.label.fontSize}>{periode}</Body>
          </Pressable>
        );
      }
      case 'begivenhed': {
        const { linje } = item;
        const tekster = linje.begivenheder.map(begivenhedsTekst);
        return (
          <Pressable accessibilityRole="link" accessibilityLabel={[linje.navn, ...tekster].join(', ')}
            onPress={() => onPerson(linje.personId)} style={styles.person}>
            <Serif size={Type.name.fontSize}>{linje.navn}</Serif>
            {tekster.map((tekst, i) => <Body key={i} size={Type.label.fontSize}>{tekst}</Body>)}
          </Pressable>
        );
      }
      case 'vielse': {
        const { vielse } = item;
        const aar = vielse.fra == null ? '' : vielse.til == null || vielse.til === vielse.fra ? ` ${vielse.fra}` : ` ${vielse.fra}–${vielse.til}`;
        const [foerste, anden] = vielse.partnere;
        const erPar = !vielse.fokus && vielse.partnere.length === 2;
        const tekst = [erPar ? `${BEGIVENHED_VERBUM.vielse}${aar}` : aar.trim(), ...vielse.steder, vielse.etiket].filter(Boolean).join(' · ');
        // Ingen accessible på forælderen: hver Pressable er sit eget link. Etiketten begynder med den synlige tekst.
        return (
          <View style={styles.vielse}>
            {erPar ? (
              <>
                <Pressable accessibilityRole="link" accessibilityLabel={`${foerste.navn}, viet${aar} med ${anden.navn}`}
                  onPress={() => onPerson(foerste.id)} style={styles.vielseNavn}>
                  <Serif size={Type.name.fontSize}>{foerste.navn}</Serif>
                </Pressable>
                <View style={styles.vielseOg}>
                  <Body size={Type.label.fontSize}>og</Body>
                  <Pressable accessibilityRole="link" accessibilityLabel={`${anden.navn}, viet${aar} med ${foerste.navn}`}
                    onPress={() => onPerson(anden.id)} style={styles.vielseNavn}>
                    <Serif size={Type.name.fontSize}>{anden.navn}</Serif>
                  </Pressable>
                </View>
              </>
            ) : foerste ? (
              <Pressable accessibilityRole="link" accessibilityLabel={`Viet med ${foerste.navn}${aar ? `, ${aar.trim()}` : ''}`}
                onPress={() => onPerson(foerste.id)} style={styles.vielseNavn}>
                <Serif size={Type.name.fontSize}>{`Viet med ${foerste.navn}`}</Serif>
              </Pressable>
            ) : (
              <Serif size={Type.name.fontSize}>Viet</Serif>
            )}
            {tekst !== '' && <Body size={Type.label.fontSize}>{tekst}</Body>}
          </View>
        );
      }
      case 'godsside':
        return (
          <Pressable accessibilityRole="link" accessibilityLabel={godser.length === 1 ? 'Åbn godset' : `Åbn godset ${item.navn}`}
            onPress={() => onGods(item.estateId)} style={[styles.trykmaal, styles.godsside]}>
            <BtnLabel color={Colors.bordeaux}>Åbn godset</BtnLabel>
            {godser.length > 1 && <Body size={Type.label.fontSize}>{item.navn}</Body>}
          </Pressable>
        );
      case 'andetSted':
        return <StedRaekke sted={item.naer.sted}
          afstand={afstandTekst(item.naer.km, null)} onTryk={onSted} />;
    }
  }

  return <FlatList data={stedetsRaekker(indhold, hoejde, andreSteder)} keyExtractor={(item) => item.noegle}
    scrollEnabled={arkKanRulle(hoejde)} ListHeaderComponent={metadata} renderItem={visRaekke} contentContainerStyle={styles.liste} />;
}

const trykmaal = { minHeight: NavigationSize.pressTarget, minWidth: NavigationSize.pressTarget };
const styles = StyleSheet.create({
  trykmaal,
  liste: { paddingBottom: Space[3] },
  metadata: { paddingBottom: Space[2] },
  vejraekke: { marginTop: Space[3] },
  hovedlinje: { flexDirection: 'row', gap: Space[2], alignItems: 'center', justifyContent: 'space-between' },
  tekstKolonne: { flex: 1 },
  luk: {
    width: NavigationSize.pressTarget, height: NavigationSize.pressTarget,
    alignItems: 'center', justifyContent: 'center', borderRadius: Radius.round, backgroundColor: Colors.surfaceSunken,
  },
  afsnit: { paddingTop: Space[2], paddingBottom: Space[1] },
  sted: {
    flexDirection: 'row', alignItems: 'center', gap: Space[2], paddingVertical: Space[1],
    borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.light,
  },
  person: {
    ...trykmaal, justifyContent: 'center', paddingVertical: Space[1],
    borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.light,
  },
  vielse: { paddingVertical: Space[1], borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.light },
  vielseNavn: { ...trykmaal, justifyContent: 'center' },
  vielseOg: { flexDirection: 'row', alignItems: 'center', gap: Space[1] },
  godsside: {
    alignSelf: 'flex-start', justifyContent: 'center', marginVertical: Space[2],
    paddingHorizontal: Space[3], borderRadius: Radius.field, backgroundColor: Colors.surfaceGround,
  },
});
