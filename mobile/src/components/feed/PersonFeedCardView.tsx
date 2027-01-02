import { fmtDagDato } from '@daa/core';
import type { FeedCard } from '@daa/feed';
import { Pressable, View } from 'react-native';
import type { RawMedia } from '../../data/types';
import { useMobileFeedMedia } from '../../lib/feedMedia';
import { Border, Colors, Fonts, NavigationSize, Radius, Shadow, Space } from '../../theme/tokens';
import { BookmarkIcon } from '../BookmarkIcon';
import { Body, Kicker, Mono, Serif } from '../Typography';
import { FeedMediaStrip } from './FeedMediaStrip';
import { STANDARD_SLAEGT } from '../../data/slaegter';
import { PersonVaaben } from './PersonVaaben';

export type PersonCard = Extract<FeedCard, { personId: string }>;
// linjeIder: vaabenLinjeIder i @daa/core; null/udeladt = intet våben (fx en indgift), så står navnet alene.
export type PersonIdentity = { name: string; years: string; linjeIder?: readonly string[] | null; personIder?: readonly string[]; slaegtSlug?: string | null };

const cardBase = {
  backgroundColor: Colors.surfaceRaised,
  borderWidth: 1,
  borderColor: Border.light,
  borderRadius: Radius.card,
  padding: 15,
  ...Shadow.card,
} as const;
const quoteSurface = { backgroundColor: Colors.surfaceSunken, borderColor: Colors.lineStrong } as const;

export function PersonFeedCardView({ card, person, rawMedia, onOpen, onSave, bookmarked }: {
  card: PersonCard;
  person: PersonIdentity;
  rawMedia: RawMedia[];
  onOpen: (card: FeedCard) => void;
  onSave: (personId: string) => void;
  bookmarked: boolean;
}) {
  const media = useMobileFeedMedia(card, card.personId, rawMedia);

  return (
    <View style={[cardBase, { position: 'relative' }, card.kind === 'citat' && quoteSurface]}>
      {/* Ingen accessibilityLabel: den ville erstatte citatet, historien og kilden for en skærmlæser (#820, R38-05). */}
      <Pressable accessibilityRole="button" accessibilityHint="Åbner profilen" onPress={() => onOpen(card)} style={{ paddingRight: 28 }}>
        <View style={{ flexDirection: 'row', alignItems: 'center', gap: 11 }}>
          {person.linjeIder && person.slaegtSlug !== null ? <PersonVaaben slug={person.slaegtSlug ?? STANDARD_SLAEGT} linjeIder={person.linjeIder} personIder={person.personIder} /> : null}
          <View style={{ flex: 1, minWidth: 0 }}>
            <Serif size={22} style={{ lineHeight: 24 }}>{person.name}</Serif>
            {person.years ? <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 3 }}>{person.years}</Mono> : null}
          </View>
        </View>
        <Kicker color={Colors.goldInk} style={{ marginTop: 12 }}>{card.kind === 'citat' ? 'Fra bogen' : card.kicker}</Kicker>
        <PersonCardBody card={card} />
      </Pressable>
      <Pressable
        accessibilityRole="button"
        accessibilityLabel={bookmarked ? `Fjern gemning af ${person.name}` : `Gem ${person.name}`}
        onPress={() => onSave(card.personId)}
        style={{ position: 'absolute', top: Space[1], right: Space[1], width: NavigationSize.pressTarget,
          height: NavigationSize.pressTarget, alignItems: 'center', justifyContent: 'center' }}
      >
        <BookmarkIcon filled={bookmarked} />
      </Pressable>
      <FeedMediaStrip media={media} />
    </View>
  );
}

function PersonCardBody({ card }: { card: PersonCard }) {
  const source = (kilde: string | null) => kilde ? <Body size={10.5} color={Colors.inkMuted} style={{ marginTop: 12 }}>efter {kilde}</Body> : null;

  switch (card.kind) {
    case 'portrait':
    case 'dagensperson':
      return <>
        {card.title ? <Body size={12} color={Colors.bordeaux} style={{ marginTop: 7, fontFamily: Fonts.sansMedium }}>{card.title}</Body> : null}
        <Body size={13} color={Colors.inkSecondary} numberOfLines={5} style={{ marginTop: 10, lineHeight: 20 }}>{card.bio}</Body>
      </>;
    case 'citat':
      return <>
        <Serif size={21} italic style={{ marginTop: 10, lineHeight: 29, fontFamily: Fonts.serifItalic }}>{card.quote}</Serif>
        <Mono style={{ marginTop: 14 }}>{card.source}</Mono>
      </>;
    case 'arkiv':
      return <>
        <ArchiveMeta aarLabel={card.aarLabel} kategori={card.kategori} />
        <Serif size={20} italic style={{ marginTop: 9, lineHeight: 27, fontFamily: Fonts.serifItalic }}>{card.klausul}</Serif>
        {source(card.kilde)}
      </>;
    case 'historie':
      return <>
        <ArchiveMeta aarLabel={card.aarLabel} kategori={card.kategori} nyPubliceret={card.nyPubliceret} />
        {card.titel ? <Serif size={22} style={{ marginTop: 8, lineHeight: 25 }}>{card.titel}</Serif> : null}
        <Body size={13.5} color={Colors.ink} style={{ marginTop: 8, lineHeight: 21 }}>{card.tekst}</Body>
        {source(card.kilde)}
      </>;
    case 'embede':
      return <>
        <Serif size={18} italic style={{ marginTop: 8, fontFamily: Fonts.serifItalic }}>{card.label}</Serif>
        <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 6 }}>{card.period}</Mono>
      </>;
    case 'jubilaeum':
      return <>
        <Serif size={30} color={Colors.bordeaux} style={{ marginTop: 9, lineHeight: 30 }}>{card.num}</Serif>
        <Mono size={10} color={Colors.inkMuted} style={{ marginTop: 2, textTransform: 'uppercase' }}>år siden</Mono>
        <Body size={12} color={Colors.inkMuted} style={{ marginTop: 6 }}>{card.sub}</Body>
      </>;
    case 'paadennedag':
      return <>
        {/* Fuld dato, under den kun hvad der skete — året står ikke to gange (som web, projektejeren 2026-11-24). */}
        <Mono size={12} color={Colors.bordeaux} style={{ marginTop: 9 }}>{fmtDagDato(card.dato) || card.aarstal}</Mono>
        <Body size={12} color={Colors.inkMuted} style={{ marginTop: 4 }}>
          {card.hvad === 'hændelse' ? card.klausul : card.hvad === 'født' ? 'Født' : 'Død'}
        </Body>
      </>;
    // Mobilen sender intet naevntGrundlag, så motoren bygger ikke kortet her; visningen tåler det dog.
    case 'naevnt':
      return <>
        {card.relation ? <Body size={12} color={Colors.inkSecondary} style={{ marginTop: 7 }}>{card.relation}</Body> : null}
        {source(card.kilde)}
      </>;
  }
}

function ArchiveMeta({ aarLabel, kategori, nyPubliceret }: { aarLabel: string | null; kategori: string | null; nyPubliceret?: boolean }) {
  if (!aarLabel && !kategori && !nyPubliceret) return null;
  return (
    <View style={{ flexDirection: 'row', gap: 8, marginTop: 9, alignItems: 'center', flexWrap: 'wrap' }}>
      {aarLabel ? <Mono size={10} color={Colors.bordeaux}>{aarLabel}</Mono> : null}
      {kategori ? <Mono size={10} color={Colors.inkMuted}>{kategori}</Mono> : null}
      {nyPubliceret ? <Mono size={10} color={Colors.goldInk}>Nyt i arkivet</Mono> : null}
    </View>
  );
}
