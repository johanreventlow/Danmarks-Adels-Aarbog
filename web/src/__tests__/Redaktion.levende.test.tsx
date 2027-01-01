// @vitest-environment jsdom
// Review 37 R37P11-2 (review-fund): personlisten hentes kun én gang, så knapperne »Levende« og »Privat« skal opdateres
// efter en direkte ændring. Ellers viste knappen den gamle tilstand og tilbød samme retning igen (tomt ændringssæt).
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(),
  fetchRedaktionPersoner: vi.fn(),
  fetchSources: vi.fn(),
  fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(),
  fetchStoriesForPerson: vi.fn(),
  fetchNarrativer: vi.fn(),
  fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(),
  fetchSammeSomLinks: vi.fn(),
  fetchRedPersonMedia: vi.fn(),
  fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(),
  fetchBarnFamilie: vi.fn(),
  fetchSletPreview: vi.fn(),
  loadModel: vi.fn(),
  submitChange: vi.fn(),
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
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner,
  fetchSources: mocks.fetchSources,
  fetchPersonEvidence: mocks.fetchPersonEvidence,
  fetchHaendelserForPerson: mocks.fetchHaendelserForPerson,
  fetchStoriesForPerson: mocks.fetchStoriesForPerson,
  fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: mocks.fetchPersonFamilie,
  fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchSammeSomLinks: mocks.fetchSammeSomLinks,
  fetchRedPersonMedia: mocks.fetchRedPersonMedia,
  fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering,
  fetchForaeldreSlot: mocks.fetchForaeldreSlot,
  fetchBarnFamilie: mocks.fetchBarnFamilie, fetchSletPreview: mocks.fetchSletPreview,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });

let linje: { id: string; navn: string; aar: string; born: null; levende: boolean; privat: boolean; efternavnAfledt: boolean }; // personens linje i databasen

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/1559');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  linje = { id: '1559', navn: 'Sophie von Sperling', aar: '', born: null, levende: true, privat: false, efternavnAfledt: false };
  mocks.fetchRedaktionPersoner.mockImplementation(async () => [linje]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
  mocks.fetchHaendelserForPerson.mockResolvedValue([]);
  mocks.fetchStoriesForPerson.mockResolvedValue([]);
  mocks.fetchNarrativer.mockResolvedValue([]);
  mocks.fetchPersonFamilie.mockResolvedValue({ somPartner: [], somBarn: [] });
  mocks.fetchPersonRelationer.mockResolvedValue([]);
  mocks.fetchSammeSomLinks.mockResolvedValue([]);
  mocks.fetchRedPersonMedia.mockResolvedValue([]);
  mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(null);
  mocks.fetchForaeldreSlot.mockResolvedValue(null);
  mocks.fetchBarnFamilie.mockResolvedValue(null);
  mocks.fetchSletPreview.mockResolvedValue({ antalRelationer: 0, antalFacts: 0, antalNarrativer: 0, antalBindinger: 0, antalMedlemskaber: 0,
    relationer: [], kanFortrydes: true, aarsag: null, spaerring: null });
  mocks.loadModel.mockResolvedValue(null);
  mocks.submitChange.mockImplementation(async (c: { payload?: object }, o: { dryRun: boolean }) => {
    if (!o.dryRun) linje = { ...linje, ...c.payload };
    return o.dryRun ? { dryRun: true, call: { fn: 'red_set_levende', args: {} }, direkte: true }
      : { dryRun: false, call: { fn: 'red_set_levende', args: {} }, direkte: true, result: null };
  });
});

// LevendeKnap nulstiller sin bekræftelse i en effekt efter første tegning. findByRole kan svare før den, og så lukkede
// effekten dialogen igen lige efter klikket. En tom act kører effekterne til ende først.
const findLevendeKnap = async () => {
  await screen.findByRole('button', { name: 'Levende' });
  await act(async () => {});
  return screen.getByRole('button', { name: 'Levende' });
};

test('efter »Ja, sæt som afdød« i LIVE viser knappen afdød og tilbyder kun levende-retningen', async () => {
  render(<Redaktion />);
  const knap = await findLevendeKnap();
  expect(knap.getAttribute('aria-pressed')).toBe('true');
  fireEvent.click(knap);
  fireEvent.click(screen.getByRole('button', { name: 'Ja, sæt som afdød' }));
  await waitFor(() => expect(screen.getByRole('button', { name: 'Levende' }).getAttribute('aria-pressed')).toBe('false'));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'setLevende', payload: { levende: false } });
  // Næste klik går den anden vej (skjul) uden advarsel.
  fireEvent.click(screen.getByRole('button', { name: 'Levende' }));
  expect(screen.queryByRole('alertdialog')).toBeNull();
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
  expect(mocks.submitChange.mock.calls[1][0]).toMatchObject({ art: 'setLevende', payload: { levende: true } });
});

test('i dry-run ændres knappens tilstand ikke', async () => {
  render(<Redaktion />);
  await slaaOevetilstandTil();
  fireEvent.click(await findLevendeKnap());
  fireEvent.click(screen.getByRole('button', { name: 'Ja, sæt som afdød' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
  expect(screen.getByRole('button', { name: 'Levende' }).getAttribute('aria-pressed')).toBe('true');
});

// R39-10 (#860): navn og år kommer fra personlisten, som kun blev hentet én gang. Et gem her står for enhver rettelse af personen.
const gem = () => fireEvent.click(screen.getByRole('button', { name: 'Levende' }));
const etGem = async () => {
  linje = { ...linje, levende: false };
  render(<Redaktion />);
  await screen.findByRole('button', { name: 'Levende' });
  await act(async () => {});
};

test('efter et gem viser listen, overskriften og sletteboksen det nye navn og årstal', async () => {
  await etGem();
  linje = { ...linje, navn: 'Eksempel Rettet', aar: '1701–1750' };
  gem();
  await waitFor(() => expect(screen.queryByText('Sophie von Sperling')).toBeNull());
  expect(mocks.fetchRedaktionPersoner).toHaveBeenLastCalledWith('1559');
  expect(screen.getAllByText('Eksempel Rettet').length).toBeGreaterThanOrEqual(2);
  expect(screen.getAllByText(/1701–1750/).length).toBeGreaterThanOrEqual(1);
  fireEvent.click(screen.getByRole('button', { name: /Slet person…/ }));
  expect((await screen.findByText(/Du er ved at slette/)).textContent).toContain('Eksempel Rettet');
});

test('kan linjen ikke hentes igen, siges det, og »Hent igen« henter den', async () => {
  await etGem();
  linje = { ...linje, navn: 'Eksempel Rettet' };
  mocks.fetchRedaktionPersoner.mockRejectedValueOnce(new Error('eksempelfejl')).mockRejectedValueOnce(new Error('eksempelfejl'));
  gem();
  fireEvent.click(await screen.findByRole('button', { name: 'Hent linjen igen' }));
  await screen.findByText('Det lykkedes ikke. Prøv igen om lidt.'); // også andet forsøg fejlede
  fireEvent.click(screen.getByRole('button', { name: 'Hent linjen igen' }));
  expect((await screen.findAllByText('Eksempel Rettet')).length).toBeGreaterThanOrEqual(2);
  expect(screen.queryByText(/kunne ikke hentes igen for/)).toBeNull();
});

test('et ældre svar overskriver ikke et nyere', async () => {
  await etGem();
  let land!: (v: unknown) => void;
  mocks.fetchRedaktionPersoner.mockReturnValueOnce(new Promise((r) => { land = r; }));
  gem();
  await waitFor(() => expect(mocks.fetchRedaktionPersoner).toHaveBeenLastCalledWith('1559'));
  const gammel = { ...linje, navn: 'Eksempel Forældet' };
  const foer = mocks.fetchRedaktionPersoner.mock.calls.length;
  linje = { ...linje, navn: 'Eksempel Nyest' };
  await act(async () => { gem(); });
  if (screen.queryByRole('button', { name: 'Ja, sæt som afdød' })) fireEvent.click(screen.getByRole('button', { name: 'Ja, sæt som afdød' }));
  await waitFor(() => expect(mocks.fetchRedaktionPersoner.mock.calls.length).toBe(foer + 1));
  await screen.findAllByText('Eksempel Nyest');
  await act(async () => { land([gammel]); });
  expect(screen.queryByText('Eksempel Forældet')).toBeNull();
});

test('sletteboksen følger med, når linjen først lander, efter at den er åbnet', async () => {
  await etGem();
  let land!: (v: unknown) => void;
  mocks.fetchRedaktionPersoner.mockReturnValueOnce(new Promise((r) => { land = r; }));
  gem();
  await waitFor(() => expect(mocks.fetchRedaktionPersoner).toHaveBeenLastCalledWith('1559'));
  fireEvent.click(screen.getByRole('button', { name: /Slet person…/ }));
  expect((await screen.findByText(/Du er ved at slette/)).textContent).toContain('Sophie von Sperling');
  await act(async () => { land([{ ...linje, navn: 'Eksempel Rettet' }]); });
  expect(screen.getByText(/Du er ved at slette/).textContent).toContain('Eksempel Rettet');
});
