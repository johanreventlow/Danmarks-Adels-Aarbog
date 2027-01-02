// @vitest-environment jsdom
// #553: en redaktør kan oprette en person fra personlisten og fra »Vælg partner«, hvor den nye person kobles straks.
// I dry-run oprettes intet og intet kobles. Eksempeldata er opdigtede.
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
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
  fetchForaeldreKonfliktAntal: vi.fn(),
  loadModel: vi.fn(),
  submitChange: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()),
  hentHistorik: vi.fn().mockResolvedValue({ saet: [], naeste_foer_id: null }),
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
  fetchBarnFamilie: mocks.fetchBarnFamilie,
  fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const person = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/1');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([person('1', 'Test Testesen')]);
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
  mocks.fetchForaeldreKonfliktAntal.mockResolvedValue(0);
  mocks.loadModel.mockResolvedValue(null);
  mocks.submitChange.mockImplementation(async (c: { art: string }, o: { dryRun: boolean }) => (o.dryRun
    ? { dryRun: true, call: { fn: 'x', args: {} }, direkte: true }
    : { dryRun: false, call: { fn: 'x', args: {} }, direkte: true, result: c.art === 'opretPerson' ? 77 : null }));
});

test('opret fra listen: navnet fra søgefeltet, personen åbnes efter LIVE', async () => {
  render(<Redaktion />);
  await screen.findByRole('button', { name: '+ Opret person' });
  fireEvent.change(screen.getByPlaceholderText('Søg…'), { target: { value: 'Ny Prøveperson' } });
  fireEvent.click(screen.getByRole('button', { name: '+ Opret person »Ny Prøveperson«' }));
  const dialog = await screen.findByRole('dialog', { name: 'Opret person' });
  expect((screen.getByLabelText('Navn') as HTMLInputElement).value).toBe('Ny Prøveperson');
  expect(dialog.textContent).toMatch(/oprettes som privat/);
  mocks.fetchRedaktionPersoner.mockResolvedValue([person('1', 'Test Testesen'), person('77', 'Ny Prøveperson')]);
  fireEvent.change(screen.getByLabelText('Født (som kilden skriver det)'), { target: { value: '1.1.1800' } });
  fireEvent.click(screen.getByRole('button', { name: 'Opret person' }));
  await waitFor(() => expect(window.location.pathname).toBe('/redaktion/person/77'));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'opretPerson', payload: { navn: 'Ny Prøveperson', foedtRaw: '1.1.1800' } });
  expect(mocks.fetchRedaktionPersoner).toHaveBeenCalledTimes(2);
  expect(screen.queryByRole('dialog', { name: 'Opret person' })).toBeNull();
});

test('opret fra »Opret et nyt forhold« kobler den nye person som partner', async () => {
  render(<Redaktion />);
  const nyt = await screen.findByText('+ Opret et nyt forhold');
  fireEvent.click(nyt);
  const pickerInput = screen.getAllByPlaceholderText('Søg…').at(-1)!;
  fireEvent.change(pickerInput, { target: { value: 'Prøvepartner' } });
  fireEvent.click(screen.getByRole('button', { name: '+ Findes ikke? Opret »Prøvepartner«' }));
  expect((await screen.findByRole('dialog', { name: 'Opret person' })).textContent).toMatch(/kobles personen som partner/);
  fireEvent.click(screen.getByRole('button', { name: 'Opret person' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'opretPerson', payload: { navn: 'Prøvepartner' } });
  expect(mocks.submitChange.mock.calls[1][0]).toMatchObject({ art: 'opretUnion', subjektId: '1', payload: { partnerA: '1', partnerB: '77' } });
  // Oprettelse og kobling er én handling: samme nøgle (#552).
  const [foerste, anden] = mocks.submitChange.mock.calls.map((c) => c[1].noegle);
  expect(foerste).toMatch(/^[0-9a-f-]{36}$/);
  expect(anden).toBe(foerste);
});

// »+ Opret et nyt forhold« og »+ Tilføj den anden part« blev forvekslet (#552).
describe('nyt forhold eller den anden part', () => {
  const medlem = (personId: string, navn: string) => ({ personId, navn, aar: '', rolle: 'barn', konfidens: null, ordinal: null });
  const forhold = (familyId: string, partnere: unknown[], boern: unknown[]) => ({ familyId, type: 'vielse', partnere, boern });

  test('kun et forhold, der mangler en part, tilbyder »+ Tilføj den anden part«, og personen sættes ind i det forhold', async () => {
    mocks.fetchRedaktionPersoner.mockResolvedValue([person('1', 'Test Testesen'), person('2', 'Anna Eksempel')]);
    mocks.fetchPersonFamilie.mockResolvedValue({ somBarn: [], somPartner: [
      forhold('5', [medlem('3', 'Clara Eksempel')], []), forhold('6', [], [medlem('4', 'Dorte Eksempel')])] });
    render(<Redaktion />);
    const knapper = await screen.findAllByRole('button', { name: '+ Tilføj den anden part' });
    expect(knapper).toHaveLength(1);
    fireEvent.click(knapper[0]);
    expect(screen.getByText('Personen sættes ind i det forhold, der allerede findes, og bliver også forælder til: Dorte Eksempel.')).toBeTruthy();
    fireEvent.click(screen.getAllByText('Anna Eksempel').at(-1)!);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'tilfoejPartner', payload: { familyId: '6', personId: '2' } });
  });

  test.each([['mangler en part', [], true], ['har begge parter', [medlem('3', 'Clara Eksempel')], false]])(
    '»+ Opret et nyt forhold« henviser til det, der findes, når det %s: %s', async (_navn, partnere, henviser) => {
      mocks.fetchPersonFamilie.mockResolvedValue({ somBarn: [], somPartner: [forhold('6', partnere, [])] });
      render(<Redaktion />);
      fireEvent.click(await screen.findByRole('button', { name: '+ Opret et nyt forhold' }));
      const tekst = screen.getByText(/^Der oprettes et nyt forhold\./).textContent!;
      expect(tekst.includes('»+ Tilføj den anden part« dér i stedet')).toBe(henviser);
    });
});

test('i dry-run oprettes og kobles intet', async () => {
  render(<Redaktion />);
  await slaaOevetilstandTil();
  fireEvent.click(await screen.findByText('+ Opret et nyt forhold'));
  fireEvent.change(screen.getAllByPlaceholderText('Søg…').at(-1)!, { target: { value: 'Prøvepartner' } });
  fireEvent.click(screen.getByRole('button', { name: '+ Findes ikke? Opret »Prøvepartner«' }));
  fireEvent.click(await screen.findByRole('button', { name: 'Opret person' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
  expect(window.location.pathname).toBe('/redaktion/person/1');
  // I øvetilstand bliver oprettelsesdialogen åben (det indtastede kasseres ikke), og kvitteringen siger, at intet er gemt.
  expect(screen.getByRole('dialog', { name: 'Opret person' })).toBeTruthy();
  expect((await screen.findByRole('status')).textContent).toContain('Øvetilstand: ville oprette en person. Intet er gemt.');
});

test('en bruger uden redaktørrolle ser ingen opret-knap', async () => {
  mocks.currentSession.mockResolvedValue(session('medlem'));
  render(<Redaktion />);
  await screen.findByRole('navigation', { name: 'Redaktionen' });
  expect(screen.queryByRole('button', { name: /Opret person/ })).toBeNull();
});

const foedt = () => screen.getByLabelText('Født (som kilden skriver det)') as HTMLInputElement;
test('umulige årstal: der spørges før oprettelsen, »Annullér« beholder det skrevne, og »Gem alligevel« gemmer (R40-02)', async () => {
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: '+ Opret person' }));
  fireEvent.change(screen.getByLabelText('Navn'), { target: { value: 'Ny Prøveperson' } });
  fireEvent.change(foedt(), { target: { value: '1890' } });
  fireEvent.change(screen.getByLabelText('Død (som kilden skriver det)'), { target: { value: '1740' } });
  fireEvent.click(screen.getByRole('button', { name: 'Opret person' }));
  const spoergsmaal = await screen.findByRole('dialog', { name: 'Kan årstallene passe?' });
  expect(spoergsmaal.textContent).toContain('Ny Prøveperson er født 1890 og død 1740.');
  fireEvent.click(within(spoergsmaal).getByRole('button', { name: 'Annullér' }));
  await waitFor(() => expect(screen.queryByRole('dialog', { name: 'Kan årstallene passe?' })).toBeNull());
  expect(mocks.submitChange).not.toHaveBeenCalled();
  expect(foedt().value).toBe('1890');
  await waitFor(() => expect((screen.getByRole('button', { name: 'Opret person' }) as HTMLButtonElement).disabled).toBe(false));
  fireEvent.click(screen.getByRole('button', { name: 'Opret person' }));
  fireEvent.click(await screen.findByRole('button', { name: 'Gem alligevel' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
});

test('umulige årstal: opret barn med kobling spørger én gang, før personen oprettes (R40-02)', async () => {
  mocks.fetchRedaktionPersoner.mockResolvedValue([{ ...person('1', 'Test Testesen'), born: 1692 }]);
  mocks.fetchPersonFamilie.mockResolvedValue({ somPartner: [{ familyId: '9', type: 'vielse', partnere: [], boern: [] }], somBarn: [] });
  render(<Redaktion />);
  fireEvent.click(await screen.findByText('+ Tilføj barn'));
  fireEvent.click(await screen.findByRole('button', { name: '+ Findes ikke? Opret ny person' }));
  fireEvent.change(screen.getByLabelText('Navn'), { target: { value: 'Ny Prøveperson' } });
  fireEvent.change(foedt(), { target: { value: '1868' } });
  fireEvent.click(screen.getByRole('button', { name: 'Opret person' }));
  expect((await screen.findByRole('dialog', { name: 'Kan årstallene passe?' })).textContent).toContain('Ny Prøveperson er født 1868, men forælderen Test Testesen er født 1692.');
  expect(mocks.submitChange).not.toHaveBeenCalled();
  fireEvent.click(screen.getByRole('button', { name: 'Gem alligevel' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
  expect(mocks.submitChange.mock.calls[1][0]).toMatchObject({ art: 'tilfoejBarn', payload: { familyId: '9', barnId: '77' } });
  expect(screen.queryByRole('dialog', { name: 'Kan årstallene passe?' })).toBeNull();
});
