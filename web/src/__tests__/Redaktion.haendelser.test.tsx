// @vitest-environment jsdom
// »Ret i kilden« ved en hændelse (decisions 2026-12-02, #558): fejlen rettes i bogteksten, og redaktøren tilbydes at
// skjule hændelsen i samme klik, til hændelserne er bygget igen. Opdigtede data.
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import type { HaendelsePost } from '../data/redaktionRead';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(), fetchStoriesForPerson: vi.fn(), fetchNarrativer: vi.fn(), fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(), fetchSammeSomLinks: vi.fn(), fetchRedPersonMedia: vi.fn(), fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(), fetchBarnFamilie: vi.fn(), fetchForaeldreKonfliktAntal: vi.fn(), loadModel: vi.fn(), submitChange: vi.fn(),
}));
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()), fetchHistorik: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources, fetchPersonEvidence: mocks.fetchPersonEvidence,
  fetchHaendelserForPerson: mocks.fetchHaendelserForPerson, fetchStoriesForPerson: mocks.fetchStoriesForPerson, fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: mocks.fetchPersonFamilie, fetchPersonRelationer: mocks.fetchPersonRelationer, fetchSammeSomLinks: mocks.fetchSammeSomLinks,
  fetchRedPersonMedia: mocks.fetchRedPersonMedia, fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering,
  fetchForaeldreSlot: mocks.fetchForaeldreSlot, fetchBarnFamilie: mocks.fetchBarnFamilie, fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()), submitChange: mocks.submitChange,
}));

import Redaktion from '../Redaktion';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const haendelse = (over: Partial<HaendelsePost> = {}): HaendelsePost => ({
  id: 71, klausul: 'blev kammerjunker 1777', kategori: 'embede',
  dato: { min: '1777-01-01', max: '1777-12-31', qualifier: null, raw: '1777' },
  feedStatus: 'kandidat', narrativeId: 9, spanStart: null, spanLaengde: null,
  sourceId: 1, sourceTitel: 'DAA 2018-20', side: '12', factId: null, relationId: null, ...over,
});

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/1');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([{ id: '1', navn: 'Test Testesen', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
  mocks.fetchHaendelserForPerson.mockResolvedValue([haendelse()]);
  mocks.fetchNarrativer.mockResolvedValue([{ id: 9, sourceId: 1, tekst: 'Han blev kammerjunker 1777 og døde ugift.', privat: false, side: '12' }]);
  for (const m of [mocks.fetchStoriesForPerson, mocks.fetchPersonRelationer, mocks.fetchSammeSomLinks, mocks.fetchRedPersonMedia]) m.mockResolvedValue([]);
  mocks.fetchPersonFamilie.mockResolvedValue({ somPartner: [], somBarn: [] });
  for (const m of [mocks.fetchForaeldreUkendtMarkering, mocks.fetchForaeldreSlot, mocks.fetchBarnFamilie, mocks.loadModel]) m.mockResolvedValue(null);
  mocks.fetchForaeldreKonfliktAntal.mockResolvedValue(0);
  mocks.submitChange.mockResolvedValue({ dryRun: true, call: { fn: 'x', args: {} }, direkte: true });
});

test('»Ret i kilden« tilbyder at skjule; »Skjul og gå til teksten« skjuler hændelsen', async () => {
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: 'Ret i kilden' }));
  const g = screen.getByRole('group', { name: 'Ret i kilden' });
  expect(mocks.submitChange).not.toHaveBeenCalled();
  fireEvent.click(within(g).getByRole('button', { name: 'Skjul og gå til teksten' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'haendelseStatus', haendelseId: 71, status: 'skjult' });
  expect(screen.queryByRole('group', { name: 'Ret i kilden' })).toBeNull();
});

test('»Gå til teksten uden at skjule« skriver intet', async () => {
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: 'Ret i kilden' }));
  fireEvent.click(within(screen.getByRole('group', { name: 'Ret i kilden' })).getByRole('button', { name: 'Gå til teksten uden at skjule' }));
  expect(screen.queryByRole('group', { name: 'Ret i kilden' })).toBeNull();
  expect(mocks.submitChange).not.toHaveBeenCalled();
});

test('en allerede skjult hændelse går direkte til teksten uden tilbud', async () => {
  mocks.fetchHaendelserForPerson.mockResolvedValue([haendelse({ feedStatus: 'skjult' })]);
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: 'Ret i kilden' }));
  expect(screen.queryByRole('group', { name: 'Ret i kilden' })).toBeNull();
  expect(mocks.submitChange).not.toHaveBeenCalled();
});
