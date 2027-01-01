// @vitest-environment jsdom
// Redaktionen skelner slægterne (7b L4): linjer står under deres egen slægt, også når den ikke er udgivet. Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import { buildLineage, buildModel, slaegtsnavnePrSlaegt, type RawExtId, type RawLineageContext } from '@daa/core';

const mocks = vi.hoisted(() => ({
  rpc: vi.fn(), currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchPersonNarrativeRecords: vi.fn(),
  fetchEntityRecords: vi.fn(), fetchLineages: vi.fn(), fetchVaabenEjere: vi.fn(), fetchMediaBibliotek: vi.fn(),
  fetchFamilieArk: vi.fn(), fetchMatchPersoner: vi.fn(), hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: vi.fn(), loadModel: vi.fn(), hentSlaegtRaekker: vi.fn(), auth: vi.fn(),
}));

vi.mock('../supabase', () => {
  // Enhver tabellæsning, testene ikke selv mocker, er tom.
  const tom: unknown = new Proxy(function kaede() {}, {
    get: (_t, p) => (p === 'then' ? (r: (v: unknown) => unknown) => r({ data: [], error: null }) : () => tom),
  });
  return { supabase: { rpc: mocks.rpc, from: () => tom, storage: { from: () => tom }, auth: { onAuthStateChange: mocks.auth } } };
});
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources,
  fetchPersonEvidence: vi.fn(async () => ({ felter: {}, koen: null })), fetchHaendelserForPerson: vi.fn(async () => []),
  fetchStoriesForPerson: vi.fn(async () => []), fetchNarrativer: vi.fn(async () => []),
  fetchPersonFamilie: vi.fn(async () => ({ somPartner: [], somBarn: [] })), fetchPersonRelationer: vi.fn(async () => []),
  fetchSammeSomLinks: vi.fn(async () => []), fetchRedPersonMedia: vi.fn(async () => []), fetchRedObjectMedia: vi.fn(async () => []),
  fetchForaeldreUkendtMarkering: vi.fn(async () => null), fetchForaeldreSlot: vi.fn(async () => null),
  fetchBarnFamilie: vi.fn(async () => null), fetchForaeldreKonfliktAntal: vi.fn(async () => 0),
  fetchPersonNarrativeRecords: mocks.fetchPersonNarrativeRecords, fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchEntityRecords: mocks.fetchEntityRecords, fetchLineages: mocks.fetchLineages, fetchVaabenEjere: mocks.fetchVaabenEjere,
  fetchHoererUnder: vi.fn(async () => []), fetchMediaBibliotek: mocks.fetchMediaBibliotek,
  fetchMediaAnvendelse: vi.fn(async () => ({ afbildet: [], mentions: [] })), fetchSammeSomPar: vi.fn(async () => []),
  fetchMatchPersoner: mocks.fetchMatchPersoner, fetchIkkeSammeSomPar: vi.fn(async () => []),
  fetchFamilyGraph: vi.fn(async () => ({ unions: [], parentChild: [] })), fetchMatchAudit: vi.fn(async () => []),
}));
vi.mock('../data/familieArk', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/familieArk')>()), fetchFamilieArk: mocks.fetchFamilieArk,
}));
vi.mock('../data/media', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/media')>()), fetchMediaFakta: vi.fn(async () => new Map()),
}));
vi.mock('../data/kortredaktoer', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/kortredaktoer')>()),
  hentKortredaktoerListe: mocks.hentKortredaktoerListe, hentStedRegister: vi.fn(async () => []), hentStedTyper: vi.fn(async () => []),
  hentStedBrug: vi.fn(async () => ({
    sted: { id: '-30', navn: null, type: null, parent_id: null, parent_navn: null },
    fakta: [], godser: [], boern: [], antal: { fakta: 0, godser: 0, boern: 0 }, afkortet: false,
  })),
  hentNavneformer: vi.fn(async () => []),
}));
vi.mock('../components/kortredaktoer/PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/slaegtRaekker', () => ({ hentSlaegtRaekker: mocks.hentSlaegtRaekker, glemSlaegtRaekker: vi.fn() }));

import Redaktion from '../Redaktion';

const LINJER = [
  { id: 10, source_id: 5, kode: null, navn: 'Reventlow', slaegt_id: 1, slaegtsnavn: 'Reventlow', parent_lineage_id: null },
  { id: 11, source_id: 5, kode: 'I', navn: 'Nordre Linje', slaegt_id: 1, parent_lineage_id: 10 },
  { id: 20, source_id: 5, kode: null, navn: 'Ask', slaegt_id: 2, slaegtsnavn: 'Ask', parent_lineage_id: null },
  { id: 21, source_id: 5, kode: 'S9', navn: 'Ask', slaegt_id: 2, parent_lineage_id: 20 },
];
const EXT = [{ person_id: '101', source_id: 5, linje: 'I', nr: 1 }, { person_id: '202', source_id: 5, linje: 'S9', nr: 1 }] as unknown as RawExtId[];
const pers = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });

beforeEach(() => {
  for (const [lyt] of mocks.auth.mock.calls) lyt('SIGNED_OUT', null); // slægtslisten er delt og overlever ellers fra test til test
  window.localStorage.clear();
  mocks.rpc.mockResolvedValue({ data: { saet: [], naeste_foer_id: null }, error: null });
  mocks.currentSession.mockResolvedValue({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' });
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('101', 'Anna Eksempel'), pers('202', 'Bent Eksempel')]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonNarrativeRecords.mockResolvedValue({ records: [], legacyPublications: [] });
  mocks.fetchEntityRecords.mockResolvedValue([]);
  mocks.fetchLineages.mockResolvedValue(LINJER);
  mocks.fetchMediaBibliotek.mockResolvedValue([]);
  mocks.hentSlaegtRaekker.mockResolvedValue([{ id: 1, slug: 'reventlow', navn: 'Reventlow', status: 'active' }, { id: 2, slug: 'ask', navn: 'Ask', status: 'inactive' }]);
  mocks.loadModel.mockResolvedValue({
    ...buildModel({ persons: ['101', '202'].map((id) => ({ id, name: id, born: null, died: null, years: '', title: '', bio: '', privat: false })), unions: [], parentChild: [] } as never),
    lineage: buildLineage(EXT, LINJER as unknown as RawLineageContext[]), slaegtsnavne: slaegtsnavnePrSlaegt(LINJER),
  });
});

test('kan slægterne ikke hentes, vises linjerne ikke, for de kan høre til en skjult slægt; de kan hentes igen', async () => {
  mocks.hentSlaegtRaekker.mockRejectedValueOnce(new Error('Eksempelfejl'));
  vi.spyOn(console, 'warn').mockImplementation(() => {});
  window.history.pushState(null, '', '/redaktion/slaegt/generelt');
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: 'Hent slægterne igen' }));
  expect(await screen.findByText('Nordre Linje')).toBeTruthy();
});

test('»Slægten«: kun Reventlow og linjer i udgivne slægter; rødder vises ikke', async () => {
  window.history.pushState(null, '', '/redaktion/slaegt/generelt');
  render(<Redaktion />);
  expect(await screen.findByRole('heading', { name: 'Reventlow' })).toBeTruthy();
  expect(screen.getByText('Nordre Linje')).toBeTruthy();
  expect(screen.getAllByText('Generelt om Reventlow').length).toBeGreaterThan(1); // listen og selve posten
  expect(screen.queryByText(/^Ask$|S9|Linje null/)).toBeNull();
});

test('en linje i en slægt, der ikke er udgivet, kan heller ikke åbnes på adressen; efter udgivelsen kan den', async () => {
  window.history.pushState(null, '', '/redaktion/slaegt/21');
  const { unmount } = render(<Redaktion />);
  expect(await screen.findByText('Nordre Linje')).toBeTruthy();
  expect(screen.getByText('Vælg »Generelt om Reventlow« eller en linje.')).toBeTruthy();
  unmount();
  for (const [lyt] of mocks.auth.mock.calls) lyt('SIGNED_OUT', null);
  mocks.hentSlaegtRaekker.mockResolvedValue([{ id: 1, slug: 'reventlow', navn: 'Reventlow', status: 'active' }, { id: 2, slug: 'ask', navn: 'Ask', status: 'historical' }]);
  render(<Redaktion />);
  expect(await screen.findByRole('heading', { name: 'Ask' })).toBeTruthy(); // teknisk linje: hedder som slægten
  expect(screen.queryByText(/^Vælg »/)).toBeNull();
});

test.each(['hentes', 'kan ikke hentes'])('slægtslisten hentes igen, mens en linjetekst er åben (den %s): ugemt tekst bliver stående', async (udfald) => {
  window.history.pushState(null, '', '/redaktion/slaegt/11');
  render(<Redaktion />);
  const felt = await waitFor(() => { const f = document.querySelector('textarea'); expect(f).toBeTruthy(); return f as HTMLTextAreaElement; });
  await screen.findAllByText('Nordre Linje');
  fireEvent.change(felt, { target: { value: 'Ugemt opdigtet tekst' } });
  vi.spyOn(console, 'warn').mockImplementation(() => {});
  const foer = mocks.hentSlaegtRaekker.mock.calls.length;
  if (udfald !== 'hentes') mocks.hentSlaegtRaekker.mockRejectedValueOnce(new Error('Eksempelfejl'));
  act(() => { for (const [lyt] of mocks.auth.mock.calls) lyt('USER_UPDATED', { user: { id: 'u1' } }); });
  await waitFor(() => expect(mocks.hentSlaegtRaekker.mock.calls.length).toBeGreaterThan(foer));
  await act(async () => { await new Promise((r) => setTimeout(r, 50)); });
  expect(document.querySelector('textarea')?.value).toBe('Ugemt opdigtet tekst');
  expect(screen.queryByText(/linjerne vises ikke/)).toBeNull(); // de vises jo stadig
});

test('personlistens linjefilter står pr. slægt', async () => {
  window.history.pushState(null, '', '/redaktion/person');
  render(<Redaktion />);
  const ask = await screen.findByRole('group', { name: 'Ask' });
  expect(within(ask).getByText('Ikke udgivet')).toBeTruthy();
  expect(within(screen.getByRole('group', { name: 'Reventlow' })).getByText('Nordre Linje')).toBeTruthy();
  fireEvent.click(within(ask).getAllByText('Ask')[1]);
  expect(await screen.findByRole('heading', { name: 'Personer · 1 af 2' })).toBeTruthy();
});
