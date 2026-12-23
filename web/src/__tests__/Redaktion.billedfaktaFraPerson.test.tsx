// @vitest-environment jsdom
// #552 N2: billedvinduet åbnet fra en PERSONS materiale (ikke fra billedbiblioteket) kvitterer en fjernet billedoplysning som
// billedoplysning, ikke som »forældre ukendt«. RPC-kaldets argumenter er uændrede. Opdigtede data.
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import { buildRpcCall } from '../data/redaktionWrite';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(), fetchStoriesForPerson: vi.fn(), fetchNarrativer: vi.fn(), fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(), fetchSammeSomLinks: vi.fn(), fetchRedPersonMedia: vi.fn(), fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(), fetchBarnFamilie: vi.fn(), loadModel: vi.fn(), submitChange: vi.fn(), hentHistorik: vi.fn(), fetchMediaFakta: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources,
  fetchPersonEvidence: mocks.fetchPersonEvidence, fetchHaendelserForPerson: mocks.fetchHaendelserForPerson,
  fetchStoriesForPerson: mocks.fetchStoriesForPerson, fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: mocks.fetchPersonFamilie, fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchSammeSomLinks: mocks.fetchSammeSomLinks, fetchRedPersonMedia: mocks.fetchRedPersonMedia,
  fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering, fetchForaeldreSlot: mocks.fetchForaeldreSlot,
  fetchBarnFamilie: mocks.fetchBarnFamilie,
}));
vi.mock('../data/media', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/media')>()),
  fetchMediaFakta: mocks.fetchMediaFakta,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()),
  hentHistorik: mocks.hentHistorik,
}));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';

const session: RedSession = { email: 'red@example.dk', role: 'redaktion', userId: 'u1' };
const pers = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });
const medie = {
  id: '42', slags: 'foto', titel: 'Testfoto', storagePath: 'x.jpg', kunstner: null, datering: null, rettighederStatus: 'ukendt',
  mimeType: 'application/pdf', byteSize: 100, bredde: 10, hoejde: 20, originalFilnavn: 'x.jpg', uploadStatus: 'klar', maaPubliceres: true,
  createdAt: null, primaer: false, sha256: 'abc123', url: 'signed:large', thumbUrl: 'signed:thumb', antalAfbildet: 1, antalMentions: 0,
  koeer: [], relationId: 'r1',
};

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/-1559');
  mocks.currentSession.mockResolvedValue(session);
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1559', 'Opdigtet Person')]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
  mocks.fetchHaendelserForPerson.mockResolvedValue([]);
  mocks.fetchStoriesForPerson.mockResolvedValue([]);
  mocks.fetchNarrativer.mockResolvedValue([]);
  mocks.fetchPersonFamilie.mockResolvedValue({ somPartner: [], somBarn: [] });
  mocks.fetchPersonRelationer.mockResolvedValue([]);
  mocks.fetchSammeSomLinks.mockResolvedValue([]);
  mocks.fetchRedPersonMedia.mockResolvedValue([medie]);
  mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(null);
  mocks.fetchForaeldreSlot.mockResolvedValue(null);
  mocks.fetchBarnFamilie.mockResolvedValue(null);
  mocks.loadModel.mockResolvedValue(null);
  mocks.hentHistorik.mockResolvedValue({ saet: [], naeste_foer_id: null });
  mocks.fetchMediaFakta.mockResolvedValue(new Map([
    ['42', { fotograf: { factId: '77', vaerdi: 'Eksisterende', dateMin: null, dateMax: null, dateQualifier: null, dateRaw: null } }]]));
  mocks.submitChange.mockImplementation(async (_c: unknown, o: { dryRun: boolean }) =>
    ({ dryRun: o.dryRun, call: { fn: 'red_tilbagetraek_fakta', args: { p_fact_id: 77 } }, direkte: true }));
});

test('fjernet billedoplysning fra personens materiale kvitteres som billedoplysning, med uændret RPC-kald', async () => {
  render(<Redaktion />);
  await slaaOevetilstandTil();
  fireEvent.click(await screen.findByText('▤')); // personens materiale (ikke billedbiblioteket)
  await screen.findByText('Kilde og beskrivelse');
  fireEvent.click(await screen.findByRole('button', { name: 'Fjern Fotograf' }));
  fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Fjern oplysningen' })); // spørger først (#552)
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  const [change] = mocks.submitChange.mock.calls[0];
  expect(change).toMatchObject({ art: 'tilbagetraekFakta', subjektType: 'person', factId: '77', mediaId: '42' });
  const kvittering = await waitFor(() => {
    const t = screen.getByRole('status').textContent ?? '';
    expect(t).toMatch(/ville fjerne en billedoplysning/);
    return t;
  });
  expect(kvittering).not.toMatch(/forældre ukendt/);
  // RPC-argumenterne er de samme som før: kun p_fact_id.
  expect(buildRpcCall(change)).toEqual({ fn: 'red_tilbagetraek_fakta', args: { p_fact_id: 77 } });
});
