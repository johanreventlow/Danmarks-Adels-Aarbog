// @vitest-environment jsdom
// #775: »Skift sted« på personsidens faktakort (kun rolle redaktion): stedet vises på kortet, og en dialog med
// stedvælgeren sender red_flyt_fakta_sted gennem det almindelige dry-run/LIVE-flow.
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import type { FeltEvidens, Oplysning } from '../data/redaktionRead';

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
  loadModel: vi.fn(),
  submitChange: vi.fn(),
  hentStedRegister: vi.fn(),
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
  fetchBarnFamilie: mocks.fetchBarnFamilie,
}));
vi.mock('../data/kortredaktoer', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/kortredaktoer')>()),
  hentStedRegister: mocks.hentStedRegister,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import Redaktion from '../Redaktion';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });

const oplysning = (over: Partial<Oplysning> = {}): Oplysning => ({
  assertionId: 501, vaerdi: '1700', kilder: [{ sourceId: 3, sourceTitel: 'Opdigtet Udgave' }], erKonklusion: true, uforanderlig: true, ...over,
});
const fakta = (over: Partial<FeltEvidens>): FeltEvidens => ({
  felt: 'foedt', faktatype: 'fødsel', factId: 11315, konklusionAssertionId: 501, oplysninger: [oplysning()], uenig: false,
  stedId: null, stedNavn: null, ...over,
});
const sted = (id: string, navn: string, type: string) =>
  ({ id, navn, type, parent_id: null, lat: null, lon: null, wikidata_qid: null });

const svar = (dryRun: boolean) => ({ dryRun, call: { fn: 'red_flyt_fakta_sted', args: {} }, direkte: true });

function evidens(...f: FeltEvidens[]) {
  const felter: Record<string, FeltEvidens[]> = {};
  for (const x of f) (felter[x.felt] ??= []).push(x);
  return { felter, koen: null };
}

async function aabnKort(titel: string) {
  render(<Redaktion />);
  fireEvent.click(await screen.findByText(titel));
}

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/1559');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([
    { id: '1559', navn: 'Sophie von Sperling', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false },
  ]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockResolvedValue(evidens(fakta({ stedId: 101, stedNavn: 'Opdigtby Kirke' })));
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
  mocks.loadModel.mockResolvedValue(null);
  mocks.hentStedRegister.mockResolvedValue([
    sted('101', 'Opdigtby Kirke', 'kirke'), sted('202', 'Fiktivgaard Kapel', 'kirke'),
    sted('303', 'Fiktivland', 'land'), sted('404', 'Fiktivgaard s.st.', 'relativ_henvisning'),
  ]);
  mocks.submitChange.mockResolvedValue(svar(true));
});

describe('Redaktion — Skift sted (#775)', () => {
  test('kortet viser nuværende sted og knappen', async () => {
    await aabnKort('1 oplysning');
    expect(await screen.findByText('Sted: Opdigtby Kirke')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Skift sted' })).toBeTruthy();
  });

  test('faktum uden sted viser »Sted: intet«', async () => {
    mocks.fetchPersonEvidence.mockResolvedValue(evidens(fakta({})));
    await aabnKort('1 oplysning');
    expect(await screen.findByText('Sted: intet')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Skift sted' })).toBeTruthy();
  });

  test('titel (faktatype uden sted) har hverken sted eller knap', async () => {
    mocks.fetchPersonEvidence.mockResolvedValue(evidens(fakta({ felt: 'titel', faktatype: 'titel', factId: 77 })));
    await aabnKort('1 oplysning');
    await screen.findByText('+ Tilføj oplysning');
    expect(screen.queryByRole('button', { name: 'Skift sted' })).toBeNull();
    expect(screen.queryByText(/^Sted:/)).toBeNull();
  });

  test('ikke-redaktør ser hverken sted eller knap', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    await aabnKort('1 oplysning');
    await screen.findByText('+ Tilføj oplysning');
    expect(screen.queryByRole('button', { name: 'Skift sted' })).toBeNull();
    expect(screen.queryByText(/^Sted:/)).toBeNull();
  });

  test('vælg nyt sted: forudfylder navneform og sender flytFaktaSted; land, relativ og nuværende sted tilbydes ikke', async () => {
    await aabnKort('1 oplysning');
    fireEvent.click(await screen.findByRole('button', { name: 'Skift sted' }));
    const dialog = await screen.findByRole('dialog');
    const soeg = await within(dialog).findByPlaceholderText('Søg på navn');
    await waitFor(() => expect(mocks.hentStedRegister).toHaveBeenCalled());
    fireEvent.change(soeg, { target: { value: 'fiktiv' } });
    const hits = within(dialog).getAllByRole('option').map((o) => o.textContent ?? '');
    expect(hits.some((h) => h.includes('Fiktivgaard Kapel'))).toBe(true);
    expect(hits.some((h) => h.includes('Fiktivland'))).toBe(false);
    expect(hits.some((h) => h.includes('s.st.'))).toBe(false);
    fireEvent.change(soeg, { target: { value: 'opdigtby' } });
    expect(within(dialog).queryAllByRole('option')).toHaveLength(0); // nuværende sted er udeladt
    fireEvent.change(soeg, { target: { value: 'fiktiv' } });
    fireEvent.click(within(dialog).getByText(/Fiktivgaard Kapel/, { selector: '[role="option"]' }));
    expect((within(dialog).getByLabelText(/Navneform/) as HTMLInputElement).value).toBe('Opdigtby Kirke');
    fireEvent.change(within(dialog).getByLabelText(/Navneform/), { target: { value: 'Kapellet' } });
    fireEvent.click(within(dialog).getByRole('button', { name: 'Skift sted' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toEqual({
      art: 'flytFaktaSted', subjektType: 'place', subjektId: '202',
      payload: { factIds: ['11315'], tilId: '202', navneform: 'Kapellet', detalje: null },
    });
  });

  test('faktum uden sted: navneformen er tom, og tom navneform sendes som null', async () => {
    mocks.fetchPersonEvidence.mockResolvedValue(evidens(fakta({})));
    await aabnKort('1 oplysning');
    fireEvent.click(await screen.findByRole('button', { name: 'Skift sted' }));
    const dialog = await screen.findByRole('dialog');
    await waitFor(() => expect(mocks.hentStedRegister).toHaveBeenCalled());
    expect((within(dialog).getByLabelText(/Navneform/) as HTMLInputElement).value).toBe('');
    fireEvent.change(await within(dialog).findByPlaceholderText('Søg på navn'), { target: { value: 'fiktivgaard' } });
    fireEvent.click(within(dialog).getByText(/Fiktivgaard Kapel/, { selector: '[role="option"]' }));
    fireEvent.click(within(dialog).getByRole('button', { name: 'Skift sted' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({
      art: 'flytFaktaSted', subjektId: '202', payload: { factIds: ['11315'], tilId: '202', navneform: null, detalje: null },
    });
  });

  test('knappen i dialogen er slået fra, før et sted er valgt', async () => {
    await aabnKort('1 oplysning');
    fireEvent.click(await screen.findByRole('button', { name: 'Skift sted' }));
    const dialog = await screen.findByRole('dialog');
    expect((within(dialog).getByRole('button', { name: 'Skift sted' }) as HTMLButtonElement).disabled).toBe(true);
    expect(mocks.submitChange).not.toHaveBeenCalled();
  });

  test('øvetilstand: dialogen står åben, og personen genindlæses ikke', async () => {
    await aabnKort('1 oplysning');
    fireEvent.click(await screen.findByRole('button', { name: 'Skift sted' }));
    const dialog =await screen.findByRole('dialog');
    fireEvent.change(await within(dialog).findByPlaceholderText('Søg på navn'), { target: { value: 'fiktivgaard' } });
    fireEvent.click(within(dialog).getByText(/Fiktivgaard Kapel/, { selector: '[role="option"]' }));
    fireEvent.click(within(dialog).getByRole('button', { name: 'Skift sted' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await waitFor(() => expect(screen.getByRole('status').textContent).toMatch(/Øvetilstand: ville/));
    expect(screen.queryByRole('dialog')).not.toBeNull();
    expect(mocks.fetchPersonEvidence).toHaveBeenCalledTimes(1);

  });

  test('LIVE (øvetilstand slået fra): dialogen lukker, og personens evidens genindlæses', async () => {
    mocks.submitChange.mockResolvedValue(svar(false));
    await aabnKort('1 oplysning');
    fireEvent.click(screen.getByRole('button', { name: 'Slå fra' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Skift sted' }));
    const dialog = await screen.findByRole('dialog');
    fireEvent.change(await within(dialog).findByPlaceholderText('Søg på navn'), { target: { value: 'fiktivgaard' } });
    fireEvent.click(within(dialog).getByText(/Fiktivgaard Kapel/, { selector: '[role="option"]' }));
    fireEvent.click(within(dialog).getByRole('button', { name: 'Skift sted' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: false, role: 'redaktion' });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    await waitFor(() => expect(mocks.fetchPersonEvidence).toHaveBeenCalledTimes(2));
  });

  test('PLACE_*-fejl vises på dansk, og dialogen står åben', async () => {
    mocks.submitChange.mockRejectedValue(new Error('PLACE_7B_LAAST: Faktum 11315 er skrevet af en 7b-import'));
    await aabnKort('1 oplysning');
    fireEvent.click(await screen.findByRole('button', { name: 'Skift sted' }));
    const dialog = await screen.findByRole('dialog');
    fireEvent.change(await within(dialog).findByPlaceholderText('Søg på navn'), { target: { value: 'fiktivgaard' } });
    fireEvent.click(within(dialog).getByText(/Fiktivgaard Kapel/, { selector: '[role="option"]' }));
    fireEvent.click(within(dialog).getByRole('button', { name: 'Skift sted' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(await screen.findByText(/skrevet af en import, der stadig kan fortrydes/)).toBeTruthy();
  });
});
