// @vitest-environment jsdom
import { fireEvent, render, screen, within } from '@testing-library/react';
import { beforeEach, expect, it, vi } from 'vitest';
import { FoelgKnap } from '../FoelgKnap';
import { HomeView } from '../HomeView';
import { SlaegterView } from '../SlaegterView';

const NAVNE = ['Ask', 'Birk', 'Bøg', 'Eg', 'El', 'Gran', 'Pil'];
const liste = vi.hoisted(() => ({ slaegter: [] as { id: string; slug: string; navn: string }[], klar: true, fejl: false, proevIgen: () => {} }));
vi.mock('../../data/useSlaegter', () => ({ useSlaegter: () => liste }));
vi.mock('../../data/useSlaegtsVaaben', () => ({ useSlaegtsVaaben: () => null }));
vi.mock('../../data/feedPins', () => ({ fetchFeedPins: async () => [] }));
beforeEach(() => { window.localStorage.clear(); liste.slaegter = NAVNE.map((navn, i) => ({ id: `${i}`, slug: navn.toLowerCase(), navn })); });

const nul = () => {};
const Forside = () => <HomeView model={null} estates={null} onPickPerson={nul} onBrowseAll={nul} onOpenEstate={nul} arms={null} meId={null} focusId={null} bookmarkedIds={[]}
  bookmarksReady bookmarkHydrationVersion={0} bookmarkOwnerId={null} hasBookmark={() => false} onSaveBookmark={nul} onOpenArms={nul} onOpenSlaegt={nul} />;
const kort = () => within(screen.getByRole('region', { name: 'Slægtsregistret' })).getAllByRole('link').map((l) => l.getAttribute('href'));

it('forsiden viser højst seks slægter, den fulgte først, og fører til resten og »Er vi i familie?«', () => {
  const { unmount } = render(<FoelgKnap slug="pil" />);
  fireEvent.click(screen.getByRole('button', { name: 'Følg' }));
  expect(screen.getByRole('button', { name: 'Følger ✓' }).getAttribute('aria-pressed')).toBe('true');
  unmount();
  render(<Forside />);
  expect(kort()).toEqual(['/slaegt/pil', '/slaegt/ask', '/slaegt/birk', '/slaegt/bøg', '/slaegt/eg', '/slaegt/el', '/slaegter']);
  expect(screen.getByRole('link', { name: 'Se alle 7 slægter →' })).toBeTruthy();
  expect(screen.getByRole('link', { name: /^Er vi i familie\?/ }).getAttribute('href')).toBe('/slaegtskab');
});

it('med seks slægter eller færre er der intet link til resten', () => {
  liste.slaegter = liste.slaegter.slice(0, 6);
  render(<Forside />);
  expect(kort()).toHaveLength(6);
});

it('/slaegter viser alle og kan søges', () => {
  render(<SlaegterView model={null} />);
  expect(screen.getAllByRole('listitem')).toHaveLength(7);
  fireEvent.change(screen.getByLabelText('Find slægt'), { target: { value: 'gr' } });
  expect(screen.getAllByRole('listitem')).toHaveLength(1);
  fireEvent.change(screen.getByLabelText('Find slægt'), { target: { value: 'Elm' } });
  expect(screen.getByText('Ingen slægt her hedder »Elm«.')).toBeTruthy();
});
