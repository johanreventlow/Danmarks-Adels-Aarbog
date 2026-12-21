// @vitest-environment jsdom
// #552: menuen er grupperet efter redaktørens opgave (Indhold / Arbejdskøer / Styring), »Embeder & hverv« og
// »Narrativer« er ude af menuen (projektejeren 1/12), »Familier« forklarer sig i stedet for en tom liste, og
// arbejdskøen Forældre-konflikter viser antal ventende.
import { render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(),
  fetchRedaktionPersoner: vi.fn(),
  fetchSources: vi.fn(),
  fetchEntityRecords: vi.fn(),
  fetchForaeldreKonfliktAntal: vi.fn(),
  loadModel: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({
  currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn(),
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner,
  fetchSources: mocks.fetchSources,
  fetchEntityRecords: mocks.fetchEntityRecords,
  fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));

import Redaktion from '../Redaktion';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/family');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchEntityRecords.mockResolvedValue([]);
  mocks.fetchForaeldreKonfliktAntal.mockResolvedValue(7);
  mocks.loadModel.mockResolvedValue(null);
});

test('menuen har tre grupper i fast rækkefølge, uden Embeder & hverv og Narrativer', async () => {
  render(<Redaktion />);
  const indhold = await screen.findByRole('navigation', { name: 'Indhold' });
  const koeer = screen.getByRole('navigation', { name: 'Arbejdskøer' });
  const styring = screen.getByRole('navigation', { name: 'Styring' });
  expect(within(indhold).getByText('Personer')).toBeTruthy();
  expect(within(indhold).getByText('Familier')).toBeTruthy();
  expect(within(indhold).getByText('Majorater')).toBeTruthy();
  expect(within(koeer).getByText('Forældre-konflikter')).toBeTruthy();
  expect(within(koeer).getByText('Kildepersonaer')).toBeTruthy();
  expect(within(styring).getByText('Feed-styring')).toBeTruthy();
  expect(within(styring).getByText('Slettede personer')).toBeTruthy();
  expect(screen.queryByText('Embeder & hverv')).toBeNull();
  expect(screen.queryByText('Narrativer')).toBeNull();
  expect(screen.queryByText('Familier & relationer')).toBeNull();
});

test('Forældre-konflikter viser antal ventende', async () => {
  render(<Redaktion />);
  expect(await screen.findByLabelText('7 venter')).toBeTruthy();
});

test('ingen tal ved en tom kø eller en fejl — aldrig et »0«, der ligner en tom kø', async () => {
  mocks.fetchForaeldreKonfliktAntal.mockRejectedValue(new Error('permission denied'));
  render(<Redaktion />);
  await screen.findByRole('navigation', { name: 'Arbejdskøer' });
  await waitFor(() => expect(mocks.fetchForaeldreKonfliktAntal).toHaveBeenCalled());
  expect(screen.queryByLabelText(/venter$/)).toBeNull();
});

test('køtallet hentes ikke for en bruger uden redaktørrolle', async () => {
  mocks.currentSession.mockResolvedValue(session('medlem'));
  render(<Redaktion />);
  await screen.findByRole('navigation', { name: 'Indhold' });
  expect(mocks.fetchForaeldreKonfliktAntal).not.toHaveBeenCalled();
});

test('en organisation lover ikke længere et forslag, der aldrig behandles', async () => {
  window.history.pushState(null, '', '/redaktion/org/5');
  mocks.fetchEntityRecords.mockResolvedValue([{ id: '5', label: 'Testamt', sub: 'amt', badge: '◈' }]);
  render(<Redaktion />);
  expect(await screen.findByText(/Organisationer kan endnu ikke rettes her/)).toBeTruthy();
  expect(screen.queryByText('Foreslå ændring')).toBeNull();
  expect(screen.queryByText(/afventer redaktionel godkendelse/)).toBeNull();
});

test('Familier forklarer en ikke-redaktør, hvor familier redigeres, i stedet for en tom liste', async () => {
  mocks.currentSession.mockResolvedValue(session('medlem'));
  render(<Redaktion />);
  expect(await screen.findByText(/Familier redigeres indtil videre inde på personen/)).toBeTruthy();
  expect(screen.queryByText('Ingen liste-kilde for denne entitet endnu.')).toBeNull();
  expect(screen.getByRole('link', { name: 'Gå til Personer →' }).getAttribute('href')).toBe('/redaktion/person');
});
