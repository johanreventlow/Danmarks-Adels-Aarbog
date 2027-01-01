// @vitest-environment jsdom
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { FeedCard } from '@daa/feed';
import { FeedCardView } from '../feed/FeedCardView';
import { PersonFeedCardView } from '../feed/PersonFeedCardView';
import type { WebFeedMediaItem } from '../../data/feedMedia';

const brugSlaegtsVaaben = vi.hoisted(() => vi.fn());
vi.mock('../../data/useSlaegtsVaaben', () => ({ useSlaegtsVaaben: brugSlaegtsVaaben }));
beforeEach(() => { brugSlaegtsVaaben.mockReset(); });

const portrait: Extract<FeedCard, { kind: 'portrait' }> = {
  kind: 'portrait', id: 'portrait:42', personId: '42', name: 'Kortets gamle navn',
  years: '1700–1760', initials: 'KG', title: 'Kammerherre', bio: 'En kort biografi.', kicker: 'Portræt',
};
const person = { name: 'Anna Reventlow', years: '1732–1794' };
const SKOV = { slug: 'skov', navn: 'Skov' };
const media: WebFeedMediaItem[] = [
  { id: 'm1', slags: 'portræt', titel: 'Portræt fra arkivet', kunstner: 'Maler', datering: '1760', mediumUrl: 'https://example.test/medium-1.jpg', largeUrl: 'https://example.test/large-1.jpg' },
  { id: 'm2', slags: 'maleri', titel: 'Slægtsbillede', kunstner: 'Maler', datering: '1770', mediumUrl: 'https://example.test/medium-2.jpg', largeUrl: 'https://example.test/large-2.jpg' },
];

function renderPersonCard(overrides: Partial<React.ComponentProps<typeof PersonFeedCardView>> = {}) {
  const onOpen = vi.fn();
  const onSave = vi.fn();
  render(<PersonFeedCardView card={portrait} person={person} media={media} onOpen={onOpen} onSave={onSave} bookmarked={false} {...overrides} />);
  return { onOpen, onSave };
}

describe('PersonFeedCardView', () => {
  it('viser den modelafledte identitet, kortets indhold og alle medier', () => {
    renderPersonCard();

    expect(screen.queryByText('AR')).toBeNull(); // ingen cirkel med forbogstaver (projektejeren 23/12)
    expect(screen.getByText('Anna Reventlow')).toBeTruthy();
    expect(screen.getByText('1732–1794')).toBeTruthy();
    expect(screen.getByText('Portræt')).toBeTruthy();
    expect(screen.getByText('En kort biografi.')).toBeTruthy();
    expect(screen.getByRole('img', { name: 'Portræt fra arkivet' })).toBeTruthy();
    expect(screen.getByRole('img', { name: 'Slægtsbillede' })).toBeTruthy();
  });

  // Profilkontrollen er et ægte link, ikke en knap: at åbne en profil ER navigation. Derfor
  // rollen 'link', et href højreklik-menuen kan bruge — og derfor ingen Space-aktivering,
  // som er knappers tastatur-kontrakt, ikke ankres.
  it('åbner personkortet med klik og Enter på den store profilkontrol', async () => {
    const { onOpen } = renderPersonCard();
    const profile = screen.getByRole('link', { name: /Anna Reventlow/ });
    const user = userEvent.setup();

    expect(profile.getAttribute('href')).toBe('/person/42');

    fireEvent.click(profile);
    profile.focus();
    await user.keyboard('{Enter}');

    expect(onOpen).toHaveBeenCalledTimes(2);
    expect(onOpen).toHaveBeenLastCalledWith(portrait);
  });

  it('linkets navn er kortets eget indhold, så en skærmlæser hører citatet og kilden (#820, R38-05)', () => {
    const citat: Extract<FeedCard, { kind: 'citat' }> = {
      kind: 'citat', id: 'citat:42', personId: '42', kicker: 'Citat', quote: 'Et opdigtet citat.', source: 'DAA 1939',
    };
    render(<PersonFeedCardView card={citat} person={person} media={[]} onOpen={vi.fn()} onSave={vi.fn()} bookmarked={false} />);
    const navn = screen.getByRole('link', { name: /Anna Reventlow.*Et opdigtet citat\..*DAA 1939/ });
    expect(navn.getAttribute('aria-label')).toBeNull();
  });

  describe('våbnet foran navnet', () => {
    const vaaben = (id: string) => ({ vaaben: { id }, maerke: { url: `https://img.invalid/${id}.png` } });
    const oversigt = { slaegt: vaaben('slaegt'), linjer: [{ linje: { id: '5', navn: 'Linje' }, vaaben: vaaben('linje') }] };
    const vaabenSrc = () => screen.queryByRole('presentation', { hidden: true })?.getAttribute('src') ?? null;

    it.each([
      ['linjens eget', ['5'], 'https://img.invalid/linje.png'],
      ['slægtens, når linjen intet har', ['4'], 'https://img.invalid/slaegt.png'],
      ['slægtens uden kendt linje', [], 'https://img.invalid/slaegt.png'],
    ])('%s', (_navn, linjeIder, src) => {
      brugSlaegtsVaaben.mockReturnValue(oversigt);
      renderPersonCard({ person: { ...person, slaegt: SKOV, linjeIder } });
      expect(vaabenSrc()).toBe(src);
      expect(screen.getByRole('presentation', { hidden: true }).style.filter).toContain('#daa-vaabenblaek'); // blæk, ikke farve
      expect(screen.getByRole('img', { name: 'Slægtsbillede' })).toBeTruthy(); // kortets billeder bliver
    });

    it('en indgift får intet våben', () => {
      brugSlaegtsVaaben.mockReturnValue(oversigt);
      renderPersonCard({ person: { ...person, slaegt: SKOV, linjeIder: null } });
      expect(vaabenSrc()).toBeNull();
    });

    it('våbnet er den slægts, personen er født ind i; er der ingen eller flere, vises intet', () => {
      brugSlaegtsVaaben.mockReturnValue(oversigt);
      renderPersonCard({ person: { ...person, slaegt: SKOV, linjeIder: [] } });
      expect(brugSlaegtsVaaben).toHaveBeenCalledWith('skov');
      cleanup();
      renderPersonCard({ person: { ...person, slaegt: null, linjeIder: [] } });
      expect(vaabenSrc()).toBeNull();
    });

    it('pladsen holdes kun, mens våbnene hentes', () => {
      brugSlaegtsVaaben.mockReturnValue(null);
      renderPersonCard({ person: { ...person, slaegt: SKOV, linjeIder: [] } });
      expect(screen.getByTestId('vaaben-pladsholder')).toBeTruthy();
      cleanup();
      brugSlaegtsVaaben.mockReturnValue({ slaegt: null, linjer: [] });
      renderPersonCard({ person: { ...person, slaegt: SKOV, linjeIder: [] } });
      expect(screen.queryByTestId('vaaben-pladsholder')).toBeNull();
      expect(vaabenSrc()).toBeNull();
    });
  });

  it('åbner lightboxen fra et billede uden at navigere til personen', () => {
    const { onOpen } = renderPersonCard();

    fireEvent.click(screen.getByRole('button', { name: 'Åbn billede: Portræt fra arkivet' }));

    expect(screen.getByTitle('Luk (Esc)')).toBeTruthy();
    expect(onOpen).not.toHaveBeenCalled();
  });

  it('gemmer personen uden at åbne dens profil', () => {
    const { onOpen, onSave } = renderPersonCard();

    fireEvent.click(screen.getByRole('button', { name: 'Bogmærk denne person' }));

    expect(onSave).toHaveBeenCalledWith('42');
    expect(onOpen).not.toHaveBeenCalled();
  });

  it('viser medier i en vandret stribe med fast højde og naturlig bredde pr. billede', () => {
    render(<PersonFeedCardView card={portrait} person={person} media={media} onOpen={vi.fn()} onSave={vi.fn()} bookmarked={false} />);
    const first = screen.getByRole('button', { name: 'Åbn billede: Portræt fra arkivet' });
    const img = first.querySelector('img');

    expect(first.parentElement?.style.display).toBe('flex');
    expect(first.parentElement?.style.overflowX).toBe('auto');
    expect(first.style.flex).toBe('0 0 auto');
    expect(first.style.maxWidth).toBe('100%');
    expect(img?.style.height).toBe('240px');
    expect(img?.style.width).toBe('auto');
  });

  it('udelader media-striben, når kortet ikke har tilgængelige medier', () => {
    renderPersonCard({ media: [] });

    expect(screen.queryByRole('button', { name: /^Åbn billede:/ })).toBeNull();
  });

  it('giver et arkivkort samme personshell og bevarer klausul, år, kategori og kilde', () => {
    const arkiv: Extract<FeedCard, { kind: 'arkiv' }> = {
      kind: 'arkiv', id: 'arkiv:42', personId: '42', name: 'Kortets gamle navn', kicker: 'Arkivfund',
      klausul: 'Arvede godset i 1764.', aarLabel: '1764', kategori: 'Arv', kilde: 'Familiearkivet',
    };
    render(<FeedCardView card={arkiv} person={person} media={[]} onOpen={vi.fn()} onSave={vi.fn()} bookmarked={false} />);

    expect(screen.getByRole('link', { name: /Anna Reventlow/ })).toBeTruthy();
    expect(screen.getByText('Arkivfund')).toBeTruthy();
    expect(screen.getByText('Arvede godset i 1764.')).toBeTruthy();
    expect(screen.getByText('1764')).toBeTruthy();
    expect(screen.getByText('Arv')).toBeTruthy();
    expect(screen.getByText('efter Familiearkivet')).toBeTruthy();
  });

  it('bevarer gods-kortets eksisterende gren uden personshell', () => {
    const gods: Extract<FeedCard, { kind: 'gods' }> = {
      kind: 'gods', id: 'gods:1', estateId: '1', navn: 'Pederstrup', meta: 'Lolland', ownerDots: 2, kicker: 'Gods',
    };
    render(<FeedCardView card={gods} onOpen={vi.fn()} onSave={vi.fn()} bookmarked={false} />);

    expect(screen.getByText('Pederstrup')).toBeTruthy();
  });

  // Kortskallens display er en DEFAULT, ikke en overstyring: <a> er inline, så en skal uden
  // eget display skal blokke — men et kort der selv layouter (våben = billede + tekst side om
  // side) skal beholde sit flex. Ankeret må ikke ændre kortets layout.
  it('lader kortets eget layout vinde over ankerets blok-default', () => {
    const vaaben: Extract<FeedCard, { kind: 'vaaben' }> = {
      kind: 'vaaben', id: 'vaaben:1', armsId: '1', blazon: 'to skjolde', foot: 'DAA', kicker: 'Våben',
    };
    const gods: Extract<FeedCard, { kind: 'gods' }> = {
      kind: 'gods', id: 'gods:1', estateId: '1', navn: 'Pederstrup', meta: 'Lolland', ownerDots: 2, kicker: 'Gods',
    };

    const { rerender } = render(<FeedCardView card={vaaben} href="/arms" onOpen={vi.fn()} onSave={vi.fn()} bookmarked={false} />);
    expect(screen.getByRole('link').style.display).toBe('flex');

    rerender(<FeedCardView card={gods} href="/estate/1" onOpen={vi.fn()} onSave={vi.fn()} bookmarked={false} />);
    expect(screen.getByRole('link').style.display).toBe('block');
  });

  it('forsidens kort viser ikke bogens placering (§) — den hører til personsiden (projektejeren 2026-11-24)', () => {
    renderPersonCard({ media: [] });
    expect(screen.queryByText(/§/)).toBeNull();
  });

  it('nævnt-kortet viser overskrift og forældre, intet § — uden påstand om, at bogen intet mere skriver', () => {
    const naevnt: Extract<FeedCard, { kind: 'naevnt' }> = {
      kind: 'naevnt', id: 'naevnt:7', personId: '7', name: 'Sophie', years: '† 1702',
      relation: 'Barn af Conrad Reventlow og Anna Margrethe Gabel', kilde: 'Linje I, nr. 7', kicker: 'Nævnt i Aarbogen',
    };
    render(<FeedCardView card={naevnt} person={{ name: 'Sophie Reventlow', years: '† 1702' }} onOpen={vi.fn()} onSave={vi.fn()} bookmarked={false} />);
    expect(screen.getByText('Nævnt i Aarbogen')).toBeTruthy();
    expect(screen.getByText('Barn af Conrad Reventlow og Anna Margrethe Gabel')).toBeTruthy();
    expect(screen.queryByText(/§/)).toBeNull();
    expect(screen.getByRole('link', { name: /Sophie Reventlow/ }).textContent).not.toMatch(/kun et navn|siger ikke mere/i);
  });
});
