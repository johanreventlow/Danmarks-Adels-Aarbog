import type { Maerke } from '@daa/core';
import { Ionicons } from '@expo/vector-icons';
import type { ReactNode } from 'react';
import { Pressable, SectionList, StyleSheet, Text, View } from 'react-native';
import { ejerTekst } from '../../data/besiddelser';
import type { KortSted } from '../../data/kort';
import type { KortSoegeresultat } from '../../data/kortSoegning';
import { fremhaevDele } from '../../data/soegning';
import { useArkKanRulle } from './KortArk';
import { Border, Colors, NavigationSize, Radius, Space, Type } from '../../theme/tokens';
import { InitialBadge } from '../InitialBadge';
import { Body, Kicker, Serif } from '../Typography';
import { StedRaekke } from './StedIndholdVisning';

type Gods = KortSoegeresultat['godser'][number];
type Slaegtstraef = KortSoegeresultat['slaegter'][number];
type Resultat = { noegle: string } & (
  | { art: 'slaegt'; traef: Slaegtstraef }
  | { art: 'person'; person: KortSoegeresultat['personer'][number] }
  | { art: 'sted'; sted: KortSted }
  | { art: 'gods'; gods: Gods }
);

export function KortSoegeresultater({ resultater, onSlaegt, onPerson, onSted, onGods }: {
  resultater: KortSoegeresultat;
  onSlaegt(slug: string): void;
  onPerson(id: string): void;
  onSted(sted: KortSted): void;
  onGods(gods: Gods): void;
}) {
  const kanRulle = useArkKanRulle();
  const grupper: { title: string; data: Resultat[] }[] = [
    { title: 'Slægter', data: resultater.slaegter.map((traef) => ({ art: 'slaegt', noegle: `slaegt:${traef.slaegt.slug}`, traef })) },
    { title: 'Personer', data: resultater.personer.map((person) => ({ art: 'person', noegle: person.id, person })) },
    { title: 'Steder', data: resultater.steder.map((sted) => ({ art: 'sted', noegle: sted.noegle, sted })) },
    { title: 'Godser', data: resultater.godser.map((gods) => ({ art: 'gods', noegle: gods.id, gods })) },
  ];

  return (
    <SectionList
      scrollEnabled={kanRulle}
      sections={grupper.filter(({ data }) => data.length > 0)}
      keyExtractor={(item) => item.noegle}
      keyboardShouldPersistTaps="handled"
      contentContainerStyle={styles.liste}
      ListEmptyComponent={<Body accessibilityLiveRegion="polite">Intet her hedder sådan</Body>}
      renderSectionHeader={({ section }) => <Kicker accessibilityRole="header">{section.title}</Kicker>}
      renderItem={({ item }) => {
        switch (item.art) {
          case 'slaegt': {
            const { slaegt: { slug, navn, ikkeUdgivet }, maerker } = item.traef;
            return (
              <Soegeraekke navn={navn} maerker={maerker} detaljer={`Vis slægten på kortet${ikkeUdgivet ? ' · ikke udgivet' : ''}`}
                onTryk={() => onSlaegt(slug)}>
                <InitialBadge name={navn} size={NavigationSize.listCrest} bg={Colors.surfaceSunken} />
              </Soegeraekke>
            );
          }
          case 'sted':
            return <StedRaekke sted={item.sted} onTryk={onSted} />;
          case 'person': {
            const { id, name, years, title, maerker } = item.person;
            return (
              <Soegeraekke navn={name} maerker={maerker} detaljer={[years, title].filter(Boolean).join(' · ')}
                onTryk={() => onPerson(id)}>
                <InitialBadge name={name} size={NavigationSize.listCrest} bg={Colors.surfaceSunken} />
              </Soegeraekke>
            );
          }
          case 'gods': {
            const { navn, ejere, maerker } = item.gods;
            return (
              <Soegeraekke navn={navn} maerker={maerker} detaljer={ejerTekst(ejere)} onTryk={() => onGods(item.gods)}>
                <View style={styles.godsmaerke}>
                  <Ionicons name="home-outline" size={NavigationSize.smallCrest} color={Colors.bordeaux} />
                </View>
              </Soegeraekke>
            );
          }
        }
      }}
    />
  );
}

function Soegeraekke({ navn, detaljer, maerker, onTryk, children }: {
  navn: string;
  detaljer: string;
  maerker: Maerke[];
  onTryk(): void;
  children: ReactNode;
}) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={[navn, detaljer].filter(Boolean).join(', ')}
      onPress={onTryk}
      style={styles.raekke}
    >
      {children}
      <View style={styles.tekst}>
        <Serif size={Type.name.fontSize}>
          {fremhaevDele(navn, maerker).map(({ tekst, mark }, i) => <Text key={i} style={mark && styles.match}>{tekst}</Text>)}
        </Serif>
        {!!detaljer && <Body size={Type.label.fontSize} color={Colors.inkMuted}>{detaljer}</Body>}
      </View>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  liste: { paddingVertical: Space[3] },
  raekke: {
    flexDirection: 'row', alignItems: 'center', gap: Space[3], minHeight: NavigationSize.pressTarget,
    borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: Border.faint, paddingVertical: Space[2],
  },
  tekst: { flex: 1 },
  match: { backgroundColor: Colors.bordeauxTint },
  godsmaerke: {
    width: NavigationSize.listCrest, height: NavigationSize.listCrest,
    backgroundColor: Colors.surfaceSunken, borderRadius: Radius.badge,
    justifyContent: 'center', alignItems: 'center',
  },
});
