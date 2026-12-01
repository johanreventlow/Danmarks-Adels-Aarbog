// @vitest-environment jsdom
// #556: familiearket — liste med navne, vielsesår og udgave; arket med parter, vielse (kun visning), børn og
// tvillinger; børn kan ordnes, have tillid og tilføjes, og arket genhentes efter en LIVE-ændring. Opdigtede data.
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import type { FamilieArk } from '../data/familieArk';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchSammeSomPar: vi.fn(),
  fetchForaeldreKonfliktAntal: vi.fn(), fetchFamilieArk: vi.fn(), loadModel: vi.fn(), submitChange: vi.fn(),
}));
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources,
  fetchSammeSomPar: mocks.fetchSammeSomPar, fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal,
}));
vi.mock('../data/familieArk', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/familieArk')>()),
  fetchFamilieArk: mocks.fetchFamilieArk,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import Redaktion from '../Redaktion';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const p = (id: string, navn: string, aar = '') => ({ id, navn, aar, born: null, levende: false, privat: false, efternavnAfledt: false });
const medlem = (personId: string, rolle = 'barn', ordinal: number | null = null) => ({ personId, rolle, ordinal, konfidens: null });
const ark = (): FamilieArk[] => [
  { familyId: '5', type: 'vielse', partnere: [medlem('1', 'partner'), medlem('2', 'partner')], boern: [medlem('3', 'barn', 10), medlem('4', 'barn', 20)],
    begivenheder: [{ factId: '90', faktatype: 'vielse', sted: 'Prøvested Kirke', paastande: [
      { assertionId: '91', dateRaw: '3.5.1801', valgt: true, sourceIds: [3] }, { assertionId: '92', dateRaw: '1802', valgt: false, sourceIds: [1] }] }],
    sourceIds: [3] },
  { familyId: '6', type: 'vielse', partnere: [medlem('11', 'partner'), medlem('12', 'partner')], boern: [], begivenheder: [], sourceIds: [1] },
];

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/family/5');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([p('1', 'Test Testesen', '1770–1830'), p('2', 'Prøve Prøvesen'), p('3', 'Barn Et'), p('4', 'Barn To'),
    p('11', 'Test Testesen'), p('12', 'Prøve Prøvesen'), p('8', 'Nyt Barn')]);
  mocks.fetchSources.mockResolvedValue([{ id: 1, titel: 'Nyere bog', udgave: 'Udgave B', slags: 'DAA-udgave', aar: 2000 },
    { id: 3, titel: 'Ældre bog', udgave: 'Udgave A', slags: 'DAA-udgave', aar: 1900 }]);
  // 11 og 12 er aliaser for 1 og 2 → familie 6 er samme par i en anden udgave.
  mocks.fetchSammeSomPar.mockResolvedValue([{ relationId: 'r1', aId: '11', bId: '1' }, { relationId: 'r2', aId: '12', bId: '2' }]);
  mocks.fetchForaeldreKonfliktAntal.mockResolvedValue(0);
  mocks.fetchFamilieArk.mockResolvedValue(ark());
  mocks.loadModel.mockResolvedValue(null);
  mocks.submitChange.mockImplementation(async (_c: unknown, o: { dryRun: boolean }) => (o.dryRun
    ? { dryRun: true, call: { fn: 'x', args: {} }, direkte: true } : { dryRun: false, call: { fn: 'x', args: {} }, direkte: true, result: null }));
});

test('arket viser parter, vielse med alle påstande og sted, børn i rækkefølge og tvillingen', async () => {
  render(<Redaktion />);
  expect(await screen.findByRole('heading', { name: 'Test Testesen ⚭ Prøve Prøvesen' })).toBeTruthy();
  expect(screen.getByText('Fra Udgave A')).toBeTruthy();
  expect(screen.getByText(/Vielse · Prøvested Kirke/)).toBeTruthy();
  expect(screen.getByText('3.5.1801')).toBeTruthy();
  expect(screen.getByText('1802')).toBeTruthy();
  expect(screen.getByText(/forskellige datoer/)).toBeTruthy();
  expect(screen.getByText('Vielse og skilsmisse kan endnu ikke rettes her.')).toBeTruthy();
  const boern = screen.getAllByRole('link').map((a) => a.textContent).filter((x) => x?.startsWith('Barn'));
  expect(boern).toEqual(['Barn Et', 'Barn To']);
  expect(screen.getByRole('link', { name: 'Familie #6' }).getAttribute('href')).toBe('/redaktion/family/6');
});

test('listen viser par, vielsesår, antal børn og udgave', async () => {
  render(<Redaktion />);
  await screen.findByRole('heading', { name: 'Test Testesen ⚭ Prøve Prøvesen' });
  expect(screen.getByText('⚭ 1801 · 2 børn · Udgave A')).toBeTruthy();
  expect(screen.getByText('0 børn · Udgave B')).toBeTruthy();
});

test('flyt barn ned og sæt tillid sender de samme kald som person-editoren og genhenter arket efter LIVE', async () => {
  render(<Redaktion />);
  await screen.findByRole('heading', { name: 'Test Testesen ⚭ Prøve Prøvesen' });
  fireEvent.click(screen.getByText('Dry-run · skriver ikke'));
  expect((screen.getByRole('button', { name: 'Flyt Barn Et op' }) as HTMLButtonElement).disabled).toBe(true);
  fireEvent.click(screen.getByRole('button', { name: 'Flyt Barn Et ned' }));
  await waitFor(() => expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(2));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'setFamilieOrdinal', familyId: '5', personId: '3', rolle: 'barn', ordinal: 21 });
  fireEvent.change(screen.getByLabelText('Tillid til Barn To som barn'), { target: { value: 'sandsynlig' } });
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
  expect(mocks.submitChange.mock.calls[1][0]).toMatchObject({ art: 'setFamilieKonfidens', familyId: '5', personId: '4', konfidens: 'sandsynlig' });
});

test('+ Tilføj barn åbner vælgeren og kobler barnet til familien', async () => {
  render(<Redaktion />);
  await screen.findByRole('heading', { name: 'Test Testesen ⚭ Prøve Prøvesen' });
  fireEvent.click(screen.getByText('Dry-run · skriver ikke'));
  fireEvent.click(screen.getByRole('button', { name: '+ Tilføj barn' }));
  fireEvent.change(screen.getAllByPlaceholderText('Søg…').at(-1)!, { target: { value: 'Nyt' } });
  fireEvent.click(await screen.findByText('Nyt Barn'));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'tilfoejBarn', payload: { familyId: '5', barnId: '8' } });
  await waitFor(() => expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(2));
});

test('en hentefejl vises som fejl', async () => {
  mocks.fetchFamilieArk.mockRejectedValue(new Error('permission denied'));
  render(<Redaktion />);
  expect(await screen.findByText(/Kunne ikke hente familierne/)).toBeTruthy();
});

test('dry-run ændrer intet og genhenter ikke', async () => {
  render(<Redaktion />);
  await screen.findByRole('heading', { name: 'Test Testesen ⚭ Prøve Prøvesen' });
  const raekke = screen.getByRole('button', { name: 'Fjern Barn To fra familien' });
  fireEvent.click(raekke);
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
  expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(1);
  expect(within(document.body).queryByText('Familie #6')).toBeTruthy();
});
