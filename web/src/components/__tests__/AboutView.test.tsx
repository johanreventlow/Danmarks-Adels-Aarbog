// @vitest-environment jsdom
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { FeedPinInput } from '@daa/feed';
import type { Model, ModelPerson } from '../../data/types';
import type { AboutSection } from '../../data/public';

const brugSlaegtsVaaben = vi.hoisted(() => vi.fn());
vi.mock('../../data/useSlaegtsVaaben', () => ({ useSlaegtsVaaben: brugSlaegtsVaaben }));

const pins = vi.hoisted(() => ({ value: [] as FeedPinInput[] }));
vi.mock('../../router', () => ({ navigate: vi.fn() }));
vi.mock('../../data/feedPins', () => ({ fetchFeedPins: () => Promise.resolve(pins.value) }));
vi.mock('../feed/FeedStreamView', () => ({ FeedStreamView: () => <div data-testid="feed" /> }));
vi.mock('../NarrativRenderer', () => ({
  NarrativRenderer: ({ tekst, kunFoersteAfsnit }: { tekst: string; kunFoersteAfsnit?: boolean }) => <span>{kunFoersteAfsnit ? tekst.split('\n\n')[0] : tekst}</span>,
}));

import { AboutView, indledningHarMere, indledningKilde } from '../AboutView';

const SLAEGT = { slug: 'skovstjerne', navn: 'Skovstjerne' };
const maerke = { url: 'https://img.invalid/maerke.png', maerke: true };
const farve = { url: 'https://img.invalid/farve.png', thumbUrl: 'https://img.invalid/farve-lille.png' };
const slaegtensVaaben = (note = '') => ({ slaegt: { vaaben: { note }, farve, maerke } });
const person = (id: string, name: string, o: Partial<ModelPerson> = {}) =>
  ({ id, name, born: 1600, died: 1660, years: '1600–1660', title: '', bio: '', privat: false, parentId: null, spouse: '', ...o }) as ModelPerson;
const ps = [person('1', 'Henning Reventlow'), person('2', 'Conrad Reventlow', { title: 'Storkansler', years: '† 1708', died: 1708 })];
const model = {
  persons: ps, byId: Object.fromEntries(ps.map((p) => [p.id, p])), indexes: { childIdx: {} },
  lineage: { byPerson: {}, navn: {}, list: [{ linje: 'slaegt:1:lineage:1:scheme:canonical', count: 120, headId: '1', navn: 'I. linje' }, { linje: 'slaegt:1:lineage:2:scheme:canonical', count: 80, headId: null, navn: null }, { linje: 'legacy-source:9:X', count: 3, headId: null, navn: 'Teknisk' }] },
} as unknown as Model;
const about: AboutSection[] = [
  { lineageId: null, lineageNavn: null, lineageKode: null, tekst: 'Første afsnit om slægten.\n\nAndet afsnit.', kilde: 'DAA 2018-20', aar: 2020 },
  { lineageId: '1', lineageNavn: 'I. linje', lineageKode: 'I', tekst: 'Om første linje.', kilde: 'Reventlow, stamtavle', aar: 1939 },
];
const feed = {
  estates: [], arms: [], meId: null, focusId: null, bookmarkedIds: [], bookmarksReady: true, bookmarkHydrationVersion: 0,
  bookmarkOwnerId: null, hasBookmark: () => false, onSaveBookmark: vi.fn(), onOpenPerson: vi.fn(), onOpenEstate: vi.fn(),
  onOpenArms: vi.fn(), onOpenSlaegt: vi.fn(), onBrowseAll: vi.fn(),
};
const vis = (o: Partial<Parameters<typeof AboutView>[0]> = {}) =>
  render(<AboutView slaegt={SLAEGT} model={model} about={about} estateCount={186} onPick={vi.fn()} feed={feed} {...o} />);

beforeEach(() => { pins.value = []; brugSlaegtsVaaben.mockReturnValue(null); });

describe('AboutView (slægtens forside)', () => {
  it('viser farvetegningen (ikke mærket) i den lille udgave, uden note og slægtens navn som overskrift', async () => {
    brugSlaegtsVaaben.mockReturnValue(slaegtensVaaben());
    const { container } = vis();
    expect(screen.getByRole('img', { name: 'Skovstjernes våben' }).getAttribute('src')).toBe(farve.thumbUrl);
    expect(container.querySelector('figcaption')).toBeNull();
    expect(screen.getByRole('heading', { level: 1, name: 'Skovstjerne' })).toBeTruthy();
    await screen.findByTestId('feed');
  });

  it('viser slægtens andre skrivemåder under navnet, og kun denne slægts', async () => {
    const medFormer = { ...model, slaegtsnavne: { 1: 'Skovstjerne', 2: 'Birk' }, navneformer: { 1: ['Skowstierne', 'Skovstierne'], 2: ['Bjerk'] } } as Model;
    const { unmount } = vis({ slaegt: { ...SLAEGT, id: '1' }, model: medFormer });
    expect(screen.getByText('Skrives også Skowstierne og Skovstierne')).toBeTruthy();
    await screen.findByTestId('feed');
    unmount();
    vis({ slaegt: { ...SLAEGT, id: '1' } });
    expect(screen.queryByText(/Skrives også/)).toBeNull();
    await screen.findByTestId('feed');
  });

  it('sætter et dødskors ved navnet på en uddød slægt, og kun dér', async () => {
    const { unmount } = vis({ slaegt: { slug: 'revenfeld', navn: 'Revenfeld' } });
    expect(screen.getByRole('heading', { level: 1, name: 'Revenfeld uddød slægt' })).toBeTruthy();
    await screen.findByTestId('feed');
    unmount();
    vis();
    expect(screen.getByRole('heading', { level: 1, name: 'Skovstjerne' })).toBeTruthy();
    expect(screen.queryByRole('img', { name: 'uddød slægt' })).toBeNull();
    await screen.findByTestId('feed');
  });

  it('viser en våbennote, når slægten har en', async () => {
    brugSlaegtsVaaben.mockReturnValue(slaegtensVaaben('Tegnet i blæk'));
    vis();
    expect(screen.getByText('Tegnet i blæk').tagName).toBe('FIGCAPTION');
    await screen.findByTestId('feed');
  });

  it('viser intet våbenbillede, mens grundlaget mangler', async () => {
    vis();
    expect(screen.queryByRole('img', { name: 'Skovstjernes våben' })).toBeNull();
    await screen.findByTestId('feed');
  });

  it('indledningen viser uddrag og kilde, og kan foldes helt ud', async () => {
    vis();
    expect(screen.getByText('Første afsnit om slægten.')).toBeTruthy();
    expect(screen.getByText('Kilde: DAA 2018-20')).toBeTruthy();
    const knap = screen.getByRole('button', { name: 'Læs hele indledningen' });
    expect(knap.getAttribute('aria-expanded')).toBe('false');
    fireEvent.click(knap);
    expect(screen.getByText(/Andet afsnit\./)).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Vis kun begyndelsen' }).getAttribute('aria-expanded')).toBe('true');
    await screen.findByTestId('feed');
  });

  it('linjerne med antal og stamfader som link; linjens indledning kan foldes ud', async () => {
    vis();
    const linjer = await screen.findByRole('region', { name: 'Linjerne' });
    expect(within(linjer).getByText('I. linje')).toBeTruthy();
    expect(within(linjer).getByText('Linje uden navn')).toBeTruthy();
    expect(within(linjer).queryByText('Teknisk')).toBeNull();
    expect(within(linjer).queryByText(/slaegt:1:lineage/)).toBeNull();
    expect(within(linjer).getByText('120 personer')).toBeTruthy();
    expect(within(linjer).getByRole('link', { name: 'Henning Reventlow' }).getAttribute('href')).toBe('/person/1');
    expect(within(linjer).getByText('Om I. linje')).toBeTruthy();
    expect(within(linjer).getByText('Om første linje.')).toBeTruthy();
    await screen.findByTestId('feed');
  });

  it('afsnittene under indledningen vises samlet, når den er hentet — og senest efter 3 sekunder (R38-21)', async () => {
    vi.useFakeTimers();
    try {
      vis({ about: null });
      await act(async () => { await vi.advanceTimersByTimeAsync(2900); });
      expect(screen.queryByRole('region', { name: 'Linjerne' })).toBeNull();
      expect(screen.queryByTestId('feed')).toBeNull();
      await act(async () => { await vi.advanceTimersByTimeAsync(200); });
      expect(screen.getByRole('region', { name: 'Linjerne' })).toBeTruthy();
      expect(screen.getByTestId('feed')).toBeTruthy();
    } finally { vi.useRealTimers(); }
  });

  it('»Redaktionen foreslår« kun når redaktionen har fastgjort portrætter', async () => {
    const { unmount } = vis();
    await screen.findByTestId('feed');
    expect(screen.queryByText('Redaktionen foreslår')).toBeNull();
    unmount();
    pins.value = [{ kortNoegle: 'portrait:2', handling: 'pin' }];
    vis();
    const sektion = await screen.findByRole('region', { name: 'Redaktionen foreslår' });
    const link = within(sektion).getByRole('link', { name: /Conrad Reventlow/ });
    expect(link.getAttribute('href')).toBe('/person/2');
    expect(within(link).getByText('Storkansler')).toBeTruthy();
  });

  it('siger det med ord, når slægten ingen indledning har', async () => {
    vis({ about: [] });
    expect(screen.getByText('Der er endnu ikke lagt en indledning ind for slægten.')).toBeTruthy();
    await waitFor(() => expect(screen.getByTestId('feed')).toBeTruthy());
  });
});

describe('indledningens hjælpere', () => {
  it('kilde er udgavens etiket alene; året bruges kun, når etiketten mangler', () => {
    expect(indledningKilde({ kilde: 'DAA 2018-20', aar: 2020 })).toBe('Kilde: DAA 2018-20');
    expect(indledningKilde({ kilde: null, aar: 1939 })).toBe('Kilde: Danmarks Adels Aarbog 1939');
    expect(indledningKilde({ kilde: null, aar: null })).toBe('Kilde ikke registreret');
  });
  it('kan foldes ud, når der er mere end første afsnit (efter rendererens blokke)', () => {
    expect(indledningHarMere('Kun ét afsnit.')).toBe(false);
    expect(indledningHarMere('## Indledning\nFørste afsnit.')).toBe(true);
    expect(indledningHarMere('Første.\n\nAndet.')).toBe(true);
    // Slægtsindledningens navneblok (»# von REVENTLOW«) er overskrifter; uddraget er prosaen, resten kan foldes ud.
    expect(indledningHarMere('# von REVENTLOW\n\nHolstensk uradel.')).toBe(true);
  });
});

it('en fejlet hentning siges og kan prøves igen; den bliver ikke til »ingen indledning« eller »0 besiddelser« (#820, R38-12)', () => {
  const igen = vi.fn();
  vis({ about: null, aboutFejl: true, onProevAboutIgen: igen, estateCount: null });
  expect(screen.getByText('Indledningen kunne ikke hentes.', { exact: false })).toBeTruthy();
  expect(screen.queryByText(/ingen indledning/)).toBeNull();
  expect(screen.queryByText(/besiddelser/)).toBeNull();
  fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(igen).toHaveBeenCalledTimes(1);
});
