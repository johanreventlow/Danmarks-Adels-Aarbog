// @vitest-environment jsdom
// #552 I1: vælgere og bekræftelser i personeditoren lukker kun, når skrivningen er GEMT (LIVE-svar). I øvetilstand (intet
// gemt) og ved en fejl bliver de stående, så redaktøren ikke mister sit valg. Opdigtede data (negative id'er).
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(), fetchStoriesForPerson: vi.fn(), fetchNarrativer: vi.fn(), fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(), fetchSammeSomLinks: vi.fn(), fetchRedPersonMedia: vi.fn(), fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(), fetchBarnFamilie: vi.fn(), loadModel: vi.fn(), submitChange: vi.fn(), hentHistorik: vi.fn(),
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
const partner = (personId: string, navn: string) => ({ personId, navn, aar: '', konfidens: null, ordinal: null });

const FAMILIE = {
  somPartner: [
    { familyId: '-71', type: 'vielse', partnere: [partner('-1559', 'Opdigtet Person'), partner('-1560', 'Opdigtet Partner')],
      boern: [{ personId: '-1561', navn: 'Opdigtet Barn', aar: '', rolle: 'barn', konfidens: null, ordinal: null }] },
    { familyId: '-72', type: 'vielse', partnere: [partner('-1559', 'Opdigtet Person')], boern: [] },
  ],
  somBarn: [],
};

const svar = (dryRun: boolean) => ({ dryRun, call: { fn: 'red_x', args: {} }, direkte: true, result: null });

type Sted = { navn: string; aabn: () => Promise<void>; handling: () => void; staar: () => HTMLElement | null };
const STEDER: Sted[] = [
  { navn: 'vælger: tilføj barn', staar: () => screen.queryByText('Vælg barn'),
    aabn: async () => { fireEvent.click((await screen.findAllByText('+ Tilføj barn'))[0]); await screen.findByText('Vælg barn'); },
    handling: () => { fireEvent.click(screen.getAllByText('Opdigtet Partner').at(-1)!); } },
  { navn: 'samme person (Gem)', staar: () => screen.queryByText('FOLDES IND I OVENSTÅENDE'),
    aabn: async () => {
      fireEvent.click(await screen.findByText('+ Marker som samme person'));
      await screen.findByText('Vælg samme person');
      fireEvent.click(screen.getAllByText('Opdigtet Barn').at(-1)!);
      await screen.findByText('FOLDES IND I OVENSTÅENDE');
    },
    handling: () => { fireEvent.click(screen.getByText('Gem')); } },
  // »Fjern part« bruger nu den fælles bekræftelsesdialog, der lukker, når kaldet er afsluttet (også ved fejl og i øvetilstand;
  // run viser selv fejlen/kvitteringen). Dens adfærd testes i Redaktion.spoergFoerst.
  { navn: 'flyt barn', staar: () => screen.queryByText(/Flyt Opdigtet Barn til…/),
    aabn: async () => { fireEvent.click(await screen.findByText('flyt→')); await screen.findByText(/Flyt Opdigtet Barn til…/); },
    handling: () => { fireEvent.click(screen.getAllByText('Opdigtet Person').at(-1)!); } },
];

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/-1559');
  mocks.currentSession.mockResolvedValue(session);
  mocks.fetchRedaktionPersoner.mockResolvedValue([
    pers('-1559', 'Opdigtet Person'), pers('-1560', 'Opdigtet Partner'), pers('-1561', 'Opdigtet Barn')]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
  mocks.fetchHaendelserForPerson.mockResolvedValue([]);
  mocks.fetchStoriesForPerson.mockResolvedValue([]);
  mocks.fetchNarrativer.mockResolvedValue([]);
  mocks.fetchPersonFamilie.mockResolvedValue(FAMILIE);
  mocks.fetchPersonRelationer.mockResolvedValue([]);
  mocks.fetchSammeSomLinks.mockResolvedValue([]);
  mocks.fetchRedPersonMedia.mockResolvedValue([]);
  mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(null);
  mocks.fetchForaeldreSlot.mockResolvedValue(null);
  mocks.fetchBarnFamilie.mockResolvedValue(null);
  mocks.loadModel.mockResolvedValue(null);
  mocks.hentHistorik.mockResolvedValue({ saet: [], naeste_foer_id: null });
});

describe.each(STEDER)('Redaktion — $navn lukker kun ved gemt skrivning', (sted) => {
  test('øvetilstand (intet gemt): står åben', async () => {
    mocks.submitChange.mockResolvedValue(svar(true));
    render(<Redaktion />);
    await sted.aabn();
    await slaaOevetilstandTil();
    sted.handling();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    await waitFor(() => expect(screen.getByRole('status').textContent).toMatch(/Øvetilstand: ville/)); // kvitteringen er kommet
    expect(sted.staar()).toBeTruthy();
  });

  test('fejl: står åben', async () => {
    mocks.submitChange.mockRejectedValue(new Error('LEVENDE_UAENDRET'));
    render(<Redaktion />);
    await sted.aabn();
    sted.handling();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await screen.findByRole('dialog'); // fejlvinduet
    expect(sted.staar()).toBeTruthy();
  });

  // Lukkes den, mens svaret er på vej, kan svaret lukke en ny, der er åbnet imens.
  test('kan ikke lukkes, mens der gemmes; efter en fejl kan den', async () => {
    let afvis!: (e: Error) => void;
    mocks.submitChange.mockReturnValue(new Promise((_, rej) => { afvis = rej; }));
    render(<Redaktion />);
    await sted.aabn();
    const baggrund = sted.staar()!.closest('div[style*="position: fixed"]')!;
    sted.handling();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    fireEvent.click(baggrund);
    const annuller = screen.queryByText('Annullér');
    if (annuller) fireEvent.click(annuller);
    expect(sted.staar()).toBeTruthy();
    await act(async () => { afvis(new Error('LEVENDE_UAENDRET')); });
    fireEvent.click(baggrund);
    expect(sted.staar()).toBeNull();
  });

  test('LIVE (gemt): lukker', async () => {
    mocks.submitChange.mockResolvedValue(svar(false));
    render(<Redaktion />);
    await sted.aabn();
    sted.handling();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await waitFor(() => expect(sted.staar()).toBeNull());
  });
});

// »Fjern« ved »forældre ukendt« genindlæser kun efter en gemt skrivning; ellers ville markeringen forsvinde fra skærmen.
describe.each([
  ['øvetilstand', () => mocks.submitChange.mockResolvedValue(svar(true)), 1],
  ['fejl', () => mocks.submitChange.mockRejectedValue(new Error('LEVENDE_UAENDRET')), 1],
  ['LIVE', () => mocks.submitChange.mockResolvedValue(svar(false)), 2],
] as const)('Redaktion — »Fjern« forældre ukendt: %s', (_navn, saet, hentninger) => {
  test(`markeringen hentes ${hentninger} gang(e)`, async () => {
    saet();
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue({ factId: 9001, assertionId: 9002, grade: 'foraelder_ukendt', kilde: null });
    render(<Redaktion />);
    if (_navn === 'øvetilstand') await slaaOevetilstandTil();
    fireEvent.click(await screen.findByRole('button', { name: 'Fjern markeringen af forældre ukendt' }));
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Fjern oplysningen' })); // spørger først (#552)
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: _navn === 'øvetilstand' });
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'tilbagetraekFakta', factId: '9001' });
    await waitFor(() => expect(mocks.fetchForaeldreUkendtMarkering).toHaveBeenCalledTimes(hentninger));
    await new Promise((r) => setTimeout(r, 50));
    expect(mocks.fetchForaeldreUkendtMarkering).toHaveBeenCalledTimes(hentninger);
  });
});
