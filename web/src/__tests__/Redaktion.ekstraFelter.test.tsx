// @vitest-environment jsdom
// #558: dekoration, tilnavn, adling, klosterindgang og dødsårsag vises, når personen har dem (med dato ved siden af
// teksten), kan tilføjes via »+ Tilføj anden oplysning«, og en ekstra orden oprettes som nyt faktum. Opdigtede data.
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(), fetchStoriesForPerson: vi.fn(), fetchNarrativer: vi.fn(), fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(), fetchSammeSomLinks: vi.fn(), fetchRedPersonMedia: vi.fn(), fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(), fetchBarnFamilie: vi.fn(), fetchForaeldreKonfliktAntal: vi.fn(), loadModel: vi.fn(), submitChange: vi.fn(),
}));
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()), hentHistorik: vi.fn().mockResolvedValue({ saet: [], naeste_foer_id: null }),
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources, fetchPersonEvidence: mocks.fetchPersonEvidence,
  fetchHaendelserForPerson: mocks.fetchHaendelserForPerson, fetchStoriesForPerson: mocks.fetchStoriesForPerson, fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: mocks.fetchPersonFamilie, fetchPersonRelationer: mocks.fetchPersonRelationer, fetchSammeSomLinks: mocks.fetchSammeSomLinks,
  fetchRedPersonMedia: mocks.fetchRedPersonMedia, fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering,
  fetchForaeldreSlot: mocks.fetchForaeldreSlot, fetchBarnFamilie: mocks.fetchBarnFamilie, fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal,
  // Umocket ramte den netværket og loggede efter testens slutning (EnvironmentTeardownError i CI).
  fetchOverviewMarks: vi.fn().mockResolvedValue({ bySource: new Map(), byNarrative: new Map() }),
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()), submitChange: mocks.submitChange,
}));

import Redaktion from '../Redaktion';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const orden = (factId: number, tekst: string, dato: string | null) => ({
  felt: 'dekoration', faktatype: 'dekoration', factId, konklusionAssertionId: factId * 10, uenig: false, stedId: null, stedNavn: null,
  oplysninger: [{ assertionId: factId * 10, vaerdi: tekst, vaerdiTekst: tekst, dateRaw: dato, kilder: [], erKonklusion: true, uforanderlig: true }],
});

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/1');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([{ id: '1', navn: 'Test Testesen', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: { dekoration: [orden(7, 'R.', '1801 (3. maj)'), orden(8, 'DM.', null)] }, koen: null });
  for (const m of [mocks.fetchHaendelserForPerson, mocks.fetchStoriesForPerson, mocks.fetchNarrativer, mocks.fetchPersonRelationer, mocks.fetchSammeSomLinks, mocks.fetchRedPersonMedia]) m.mockResolvedValue([]);
  mocks.fetchPersonFamilie.mockResolvedValue({ somPartner: [], somBarn: [] });
  for (const m of [mocks.fetchForaeldreUkendtMarkering, mocks.fetchForaeldreSlot, mocks.fetchBarnFamilie, mocks.loadModel]) m.mockResolvedValue(null);
  mocks.fetchForaeldreKonfliktAntal.mockResolvedValue(0);
  mocks.submitChange.mockImplementation(async (_c: unknown, o: { dryRun: boolean }) => ({ dryRun: o.dryRun, call: { fn: 'x', args: {} }, direkte: true, result: null }));
});

test('ordener vises hver for sig med dato; typer personen ikke har, vises som tilføj-knapper', async () => {
  render(<Redaktion />);
  expect(await screen.findByText('R. · 1801 (3. maj)')).toBeTruthy();
  expect(screen.getByText('DM.')).toBeTruthy();
  for (const navn of ['Tilnavn', 'Adling', 'Klosterindgang', 'Dødsårsag']) expect(screen.getByRole('button', { name: navn })).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Orden/dekoration' })).toBeNull();
  expect(screen.getByRole('button', { name: 'Endnu en orden/dekoration' })).toBeTruthy();
});

test('endnu en orden oprettes som nyt faktum med tekst og dato', async () => {
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: 'Endnu en orden/dekoration' }));
  fireEvent.change(screen.getAllByPlaceholderText('Værdi').at(-1)!, { target: { value: 'SK.' } });
  fireEvent.change(screen.getAllByPlaceholderText(/Dato, som kilden skriver den/).at(-1)!, { target: { value: '1810' } });
  fireEvent.click(screen.getAllByText('Registrér oplysning').at(-1)!);
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'opretFakta', felt: 'dekoration', vaerdi: 'SK.', payload: { dateRaw: '1810' } });
});

test('et tilnavn tilføjes som almindeligt faktum uden datofelt', async () => {
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: 'Tilnavn' }));
  expect(screen.queryByRole('button', { name: 'Tilnavn' })).toBeNull();
  const vaerdi = screen.getAllByPlaceholderText('Værdi').at(-1)!;
  expect(screen.queryAllByPlaceholderText(/Dato, som kilden skriver den/)).toHaveLength(0);
  fireEvent.change(vaerdi, { target: { value: 'den Lange' } });
  fireEvent.click(screen.getAllByText('Registrér oplysning').at(-1)!);
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'fakta', felt: 'tilnavn', vaerdi: 'den Lange' });
  expect(mocks.submitChange.mock.calls[0][0].payload).toBeUndefined();
});

test('en ukendt slags oplysning vises som læse-kort med værdi, dato og kilde', async () => {
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null, ukendte: [{
    felt: 'opdigtet_slags', faktatype: 'opdigtet_slags', factId: 9, konklusionAssertionId: 90, uenig: false, stedId: null, stedNavn: null,
    oplysninger: [{ assertionId: 90, vaerdi: 'Opdigtet', vaerdiTekst: 'Opdigtet', dateRaw: '1777', erKonklusion: true, uforanderlig: true,
      kilder: [{ sourceId: 1, sourceUdgave: 'DAA 2018-20' }] }],
  }] });
  render(<Redaktion />);
  const g = await screen.findByRole('group', { name: 'Andre oplysninger' }, { timeout: 5000 });
  expect(g.textContent).toContain('opdigtet_slags');
  expect(g.textContent).toContain('Opdigtet · 1777');
  expect(g.textContent).toContain('DAA 2018-20');
  expect(g.querySelector('button')).toBeNull();
});
