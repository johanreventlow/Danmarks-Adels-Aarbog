import { fireEvent, render, screen, within } from '@testing-library/react-native';
import type { FeedCard } from '@daa/feed';
import { StyleSheet, View } from 'react-native';
import { FeedCardView } from '../FeedCardView';
import { PersonFeedCardView } from '../PersonFeedCardView';
import { usePersonVaaben } from '../../../data/vaaben';
import { useMobileFeedMedia, type MobileFeedMediaItem } from '../../../lib/feedMedia';
import { Colors, Fonts } from '../../../theme/tokens';

jest.mock('../../../lib/feedMedia', () => ({
  useMobileFeedMedia: jest.fn(),
}));

jest.mock('../../../store/useStore', () => ({ useStore: () => null }));
jest.mock('../../../data/vaaben', () => ({ usePersonVaaben: jest.fn() }));
const mockVaaben = jest.mocked(usePersonVaaben);

const portrait: Extract<FeedCard, { kind: 'portrait' }> = {
  kind: 'portrait', id: 'portrait:42', personId: '42', name: 'Kortets gamle navn',
  years: '1700–1760', initials: 'KG', title: 'Kammerherre', bio: 'En kort biografi.', kicker: 'Portræt',
};
const person = { name: 'Anna Reventlow', years: '1732–1794' };
const media: MobileFeedMediaItem[] = [
  { id: 'm1', slags: 'portræt', titel: 'Portræt fra arkivet', kunstner: 'Maler', datering: '1760', mediumUri: 'https://example.test/medium-1.jpg', largeUri: 'https://example.test/large-1.jpg' },
  { id: 'm2', slags: 'maleri', titel: 'Slægtsbillede', kunstner: 'Maler', datering: '1770', mediumUri: 'https://example.test/medium-2.jpg', largeUri: 'https://example.test/large-2.jpg' },
];

const mockUseMobileFeedMedia = jest.mocked(useMobileFeedMedia);

function renderPersonCard(overrides: Partial<React.ComponentProps<typeof PersonFeedCardView>> = {}) {
  const onOpen = jest.fn();
  const onSave = jest.fn();
  render(<PersonFeedCardView card={portrait} person={person} rawMedia={[]} onOpen={onOpen} onSave={onSave} bookmarked={false} {...overrides} />);
  return { onOpen, onSave };
}

describe('PersonFeedCardView', () => {
  beforeEach(() => {
    mockUseMobileFeedMedia.mockReturnValue(media);
  });

  test('viser modelidentitet, indhold og to billedkontroller', () => {
    renderPersonCard();

    expect(screen.queryByText('A', { includeHiddenElements: true })).toBeNull(); // ingen cirkel (projektejeren 23/12)
    expect(screen.getByText('Anna Reventlow')).toBeTruthy();
    expect(screen.getByText('1732–1794')).toBeTruthy();
    expect(screen.getByText('Portræt')).toBeTruthy();
    expect(screen.getByText('En kort biografi.')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Åbn billede: Portræt fra arkivet' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Åbn billede: Slægtsbillede' })).toBeTruthy();
  });

  test('våbnet vises foran navnet, og pladsen holdes kun under hentning', () => {
    const maerke = { uri: 'https://img.invalid/v.jpg', thumbUri: 'https://img.invalid/v-t.jpg' };
    mockVaaben.mockReturnValue({ maerke, henter: false } as never);
    renderPersonCard({ person: { ...person, linjeIder: ['5'], personIder: ['7'] } });
    expect(mockVaaben).toHaveBeenCalledWith(null, 'reventlow', ['5'], ['7']);
    expect(JSON.stringify(screen.toJSON())).toContain(maerke.thumbUri);

    mockVaaben.mockReturnValue({ maerke: null, henter: true });
    renderPersonCard({ person: { ...person, linjeIder: [] } });
    expect(screen.getByTestId('vaaben-pladsholder')).toBeTruthy();

    mockVaaben.mockReturnValue({ maerke: null, henter: false });
    renderPersonCard({ person: { ...person, linjeIder: [] } });
    expect(screen.queryByTestId('vaaben-pladsholder')).toBeNull();
  });

  test('en indgift får intet våben', () => {
    mockVaaben.mockClear();
    renderPersonCard({ person: { ...person, linjeIder: null } });
    expect(mockVaaben).not.toHaveBeenCalled();
  });

  test('åbner profilen fra den store profilkontrol', () => {
    const { onOpen } = renderPersonCard();

    fireEvent.press(screen.getByRole('button', { name: 'Anna Reventlow' }));

    expect(onOpen).toHaveBeenCalledWith(portrait);
  });

  test('åbner lightbox fra billede uden profilnavigation', () => {
    const { onOpen } = renderPersonCard();

    fireEvent.press(screen.getByRole('button', { name: 'Åbn billede: Portræt fra arkivet' }));

    expect(screen.getByRole('button', { name: 'Luk billedevisning' })).toBeTruthy();
    expect(onOpen).not.toHaveBeenCalled();
  });

  test('gemmer uden profilnavigation', () => {
    const { onOpen, onSave } = renderPersonCard();

    fireEvent.press(screen.getByRole('button', { name: 'Gem Anna Reventlow' }));

    expect(onSave).toHaveBeenCalledWith('42');
    expect(onOpen).not.toHaveBeenCalled();
  });

  test('lader vandret scroll være uafhængig af profilnavigation', () => {
    const { onOpen } = renderPersonCard();
    const strip = screen.getByLabelText('Billeder tilknyttet personen');

    fireEvent.scroll(strip, { nativeEvent: { contentOffset: { x: 80, y: 0 } } });
    fireEvent(strip, 'momentumScrollEnd', { nativeEvent: { contentOffset: { x: 80, y: 0 } } });

    expect(onOpen).not.toHaveBeenCalled();
  });

  test('knappen har ingen etiket, der erstatter kortets tekst for en skærmlæser (#820, R38-05)', () => {
    renderPersonCard();
    const knap = screen.getByRole('button', { name: 'Anna Reventlow' });
    expect(knap.props.accessibilityLabel).toBeUndefined();
    expect(within(knap).getByText('En kort biografi.')).toBeTruthy();
  });

  test('udelader billedstriben, når signering ikke gav nogen medier', () => {
    mockUseMobileFeedMedia.mockReturnValue([]);
    renderPersonCard();

    expect(screen.queryByLabelText('Billeder tilknyttet personen')).toBeNull();
    expect(screen.queryByRole('button', { name: /^Åbn billede:/ })).toBeNull();
  });

  test('erstatter Læs mere med den store profilkontrol', () => {
    renderPersonCard();

    expect(screen.queryByText('Læs mere ›')).toBeNull();
  });

  test('bevarer arkivets klausul, år, kategori og kilde i personshellen', () => {
    const arkiv: Extract<FeedCard, { kind: 'arkiv' }> = {
      kind: 'arkiv', id: 'arkiv:42', personId: '42', name: 'Kortets gamle navn', kicker: 'Arkivfund',
      klausul: 'Arvede godset i 1764.', aarLabel: '1764', kategori: 'Arv', kilde: 'Familiearkivet',
    };
    render(<FeedCardView card={arkiv} person={person} rawMedia={[]} onOpen={jest.fn()} onSave={jest.fn()} bookmarked={false} />);

    expect(screen.getByRole('button', { name: 'Anna Reventlow' })).toBeTruthy();
    expect(screen.getByText('Arkivfund')).toBeTruthy();
    expect(screen.getByText('Arvede godset i 1764.')).toBeTruthy();
    expect(screen.getByText('1764')).toBeTruthy();
    expect(screen.getByText('Arv')).toBeTruthy();
    expect(screen.getByText('efter Familiearkivet')).toBeTruthy();
  });

  test('bevarer gods som eksisterende ikke-persongren', () => {
    const gods: Extract<FeedCard, { kind: 'gods' }> = {
      kind: 'gods', id: 'gods:1', estateId: '1', navn: 'Pederstrup', meta: 'Lolland', ownerDots: 2, kicker: 'Gods',
    };
    render(<FeedCardView card={gods} onOpen={jest.fn()} onSave={jest.fn()} bookmarked={false} />);

    expect(screen.getByText('Pederstrup')).toBeTruthy();
  });

  test('viser Fra bogen på en lys flade med kursivt citat og monokilde', () => {
    const citat: Extract<FeedCard, { kind: 'citat' }> = {
      kind: 'citat', id: 'citat:42', personId: '42', quote: '»Hun førte dagbogen videre.«',
      source: 'Danmarks Adels Aarbog · prøveudgave', kicker: 'Fra Aarbogen',
    };
    mockUseMobileFeedMedia.mockReturnValue([]);
    render(<FeedCardView card={citat} person={{ name: 'Alma Prøvesen', years: '1720–1790' }} onOpen={jest.fn()} onSave={jest.fn()} bookmarked={false} />);

    expect(StyleSheet.flatten(screen.UNSAFE_getAllByType(View)[0].props.style)).toMatchObject({
      backgroundColor: Colors.surfaceSunken, borderColor: Colors.lineStrong,
    });
    expect(screen.getByText('Fra bogen')).toHaveStyle({ color: Colors.goldInk });
    expect(screen.getByText(citat.quote)).toHaveStyle({ color: Colors.ink, fontFamily: Fonts.serifItalic });
    expect(screen.getByText(citat.source)).toHaveStyle({ color: Colors.inkMuted, fontFamily: Fonts.mono });
  });

  test('viser slægtskab på en lys flade med bordeaux navne', () => {
    const slaegt: Extract<FeedCard, { kind: 'slaegt' }> = {
      kind: 'slaegt', id: 'slaegt:42:43', aId: '42', bId: '43', aName: 'Alma Prøvesen',
      bName: 'Bertel Eksempelsen', rel: 'søskende', foot: 'Se stien i Dit stamtræ ›', kicker: 'Slægtskab',
    };
    render(<FeedCardView card={slaegt} onOpen={jest.fn()} onSave={jest.fn()} bookmarked={false} />);

    expect(StyleSheet.flatten(screen.UNSAFE_getAllByType(View)[0].props.style)).toMatchObject({
      backgroundColor: Colors.surfaceSunken, borderColor: Colors.lineStrong,
    });
    expect(screen.getByText(slaegt.kicker)).toHaveStyle({ color: Colors.goldInk });
    expect(screen.getByText(slaegt.aName, { exact: false })).toHaveStyle({ color: Colors.bordeaux });
    expect(screen.getByText(slaegt.bName, { exact: false })).toHaveStyle({ color: Colors.bordeaux });
  });
});
