// @vitest-environment jsdom
// #556: familiearket — liste med navne, vielsesår og udgave; arket med parter, vielse og skilsmisse, børn og
// tvillinger; børn kan ordnes, have tillid og tilføjes, og arket genhentes efter en LIVE-ændring. Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import type { FamilieArk } from '../data/familieArk';
import { buildRpcCall, type Change } from '../data/redaktionWrite';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchSammeSomPar: vi.fn(),
  fetchForaeldreKonfliktAntal: vi.fn(), fetchFamilieArk: vi.fn(), loadModel: vi.fn(), submitChange: vi.fn(),
  hentStedRegister: vi.fn(), hentFaktaDetaljer: vi.fn(), hentNavneformer: vi.fn(),
}));
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources,
  fetchSammeSomPar: mocks.fetchSammeSomPar, fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal,
}));
vi.mock('../data/familieArk', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/familieArk')>()),
  fetchFamilieArk: mocks.fetchFamilieArk,
}));
vi.mock('../data/kortredaktoer', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/kortredaktoer')>()),
  hentStedRegister: mocks.hentStedRegister, hentFaktaDetaljer: mocks.hentFaktaDetaljer, hentNavneformer: mocks.hentNavneformer,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';
import { navigate } from '../router';
import { FamilieArkVisning } from '../components/FamilieArkVisning';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const p = (id: string, navn: string, aar = '') => ({ id, navn, aar, born: null, levende: false, privat: false, efternavnAfledt: false });
const medlem = (personId: string, rolle = 'barn', ordinal: number | null = null) => ({ personId, rolle, ordinal, konfidens: null });
const ark = (): FamilieArk[] => [
  { familyId: '5', type: 'vielse', partnere: [medlem('1', 'partner'), medlem('2', 'partner')], boern: [medlem('3', 'barn', 10), medlem('4', 'barn', 20)],
    begivenheder: [{ factId: '90', faktatype: 'vielse', stedId: 101, sted: 'Prøvested Kirke', tilbagetrukket: false, paastande: [
      { assertionId: '91', dateRaw: '3.5.1801', dateMin: '1801-05-03', dateMax: '1801-05-03', valgt: true, sourceIds: [3], sideTrykt: '55', uforanderlig: true },
      { assertionId: '92', dateRaw: '1802', dateMin: '1802-01-01', dateMax: '1802-12-31', valgt: false, sourceIds: [1], sideTrykt: null, uforanderlig: false }] }],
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
  mocks.hentStedRegister.mockResolvedValue([
    { id: '101', navn: 'Prøvested Kirke', type: 'kirke', parent_id: null, lat: null, lon: null, wikidata_qid: null },
    { id: '900002', navn: 'Eksempel Kapel', type: 'kirke', parent_id: null, lat: null, lon: null, wikidata_qid: null },
  ]);
  mocks.hentFaktaDetaljer.mockResolvedValue(new Map());
  mocks.hentNavneformer.mockResolvedValue([]);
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
  expect(screen.queryByText('Stedet kan endnu ikke rettes her.')).toBeNull();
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

test('en tilbagetrukket vielse er markeret, har ingen valgt påstand og intet vielsesår i listen (#587)', async () => {
  const a = ark();
  a[0].begivenheder[0].tilbagetrukket = true;
  a[0].begivenheder[0].paastande.forEach((pa) => { pa.valgt = false; });
  mocks.fetchFamilieArk.mockResolvedValue(a);
  render(<Redaktion />);
  await screen.findByRole('heading', { name: 'Test Testesen ⚭ Prøve Prøvesen' });
  expect(screen.getByText('TRUKKET TILBAGE')).toBeTruthy();
  expect(screen.getByText(/Læserne ser den ikke\. Vælg en påstand for at gøre den gældende igen\./)).toBeTruthy();
  expect(screen.queryByText('VALGT')).toBeNull();
  expect(screen.queryByText(/forskellige datoer/)).toBeNull();
  expect(screen.getByRole('button', { name: 'Vælg 3.5.1801 som vielse' })).toBeTruthy();
  expect(screen.getByText('2 børn · Udgave A')).toBeTruthy();
});

test('flyt barn ned og sæt tillid sender de samme kald som person-editoren og genhenter arket efter LIVE', async () => {
  render(<Redaktion />);
  await screen.findByRole('heading', { name: 'Test Testesen ⚭ Prøve Prøvesen' });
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
  await slaaOevetilstandTil();
  await screen.findByRole('heading', { name: 'Test Testesen ⚭ Prøve Prøvesen' });
  const raekke = screen.getByRole('button', { name: 'Fjern Barn To fra familien' });
  fireEvent.click(raekke);
  fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Fjern barnet' })); // spørger først (#552)
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
  expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(1);
  expect(within(document.body).queryByText('Familie #6')).toBeTruthy();
});

test('ret vielse: datoen forudfyldes med de gemte grænser; gem sender en familie-redigering med ny dato og kilde', async () => {
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: 'Ret vielse 3.5.1801' }, { timeout: 5000 }));
  const g = screen.getByRole('group', { name: 'Ret vielse' });
  expect((within(g).getByLabelText('Dato') as HTMLInputElement).value).toBe('3.5.1801');
  expect(within(g).getByText('Forstået som 3.5.1801 (uændret)')).toBeTruthy();
  fireEvent.change(within(g).getByLabelText('Dato'), { target: { value: '1803' } });
  expect(within(g).getByText('Forstået som år 1803')).toBeTruthy();
  fireEvent.click(within(g).getByLabelText('Bogen siger dette (rettet læsning)'));
  fireEvent.click(within(g).getByRole('button', { name: 'Gem ændring' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  const c = mocks.submitChange.mock.calls[0][0] as Change;
  expect(c).toMatchObject({ art: 'redigerOplysning', subjektType: 'family', subjektId: '5', felt: 'vielse', vaerdi: '1803', assertionId: '91',
    kildeSourceId: 3, kildeSideTrykt: '55' });
  expect(buildRpcCall(c)?.args).toMatchObject({ p_assertion_id: 91, p_vaerdi: null, p_date_raw: '1803', p_date_min: '1803-01-01', p_date_max: '1803-12-31' });
});

test('ret vielse i øvetilstand: formularen og det indtastede bliver stående, og arket genhentes ikke', async () => {
  render(<Redaktion />);
  await slaaOevetilstandTil();
  fireEvent.click(await screen.findByRole('button', { name: 'Ret vielse 3.5.1801' }, { timeout: 5000 }));
  const g = screen.getByRole('group', { name: 'Ret vielse' });
  fireEvent.change(within(g).getByLabelText('Dato'), { target: { value: '1803' } });
  fireEvent.click(within(g).getByLabelText('Bogen siger dette (rettet læsning)'));
  fireEvent.click(within(g).getByRole('button', { name: 'Gem ændring' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
  expect((await screen.findByRole('status')).textContent).toMatch(/^Øvetilstand: ville rette vielse til »1803«\. Intet er gemt\./);
  expect(screen.getByRole('group', { name: 'Ret vielse' })).toBe(g);
  expect((within(g).getByLabelText('Dato') as HTMLInputElement).value).toBe('1803');
  expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(1);
});

test('kun redaktørens egen påstand kan slettes; slet sender en familie-sletning af den påstand', async () => {
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: 'Slet vielse 1802' }, { timeout: 5000 }));
  expect(screen.queryByRole('button', { name: 'Slet vielse 3.5.1801' })).toBeNull();
  fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Slet oplysning' })); // spørger først (#552)
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  const c = mocks.submitChange.mock.calls[0][0] as Change;
  expect(c).toMatchObject({ art: 'sletOplysning', subjektType: 'family', subjektId: '5', assertionId: '92' });
  expect(buildRpcCall(c)).toEqual({ fn: 'red_slet_oplysning', args: { p_assertion_id: 92 } });
});

test('en begivenheds eneste påstand kan ikke slettes, heller ikke redaktørens egen', async () => {
  const a = ark();
  a[0].begivenheder[0].paastande = [a[0].begivenheder[0].paastande[1]];
  mocks.fetchFamilieArk.mockResolvedValue(a);
  render(<Redaktion />);
  expect(await screen.findByRole('button', { name: 'Ret vielse 1802' }, { timeout: 5000 })).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Slet vielse 1802' })).toBeNull();
});

test('vælg en anden påstand som konklusion', async () => {
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: 'Vælg 1802 som vielse' }, { timeout: 5000 }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'setKonklusion', subjektType: 'family', assertionId: '92' });
});

test('en familie uden vielse kan få en oprettet; skilsmisse tilbydes også', async () => {
  window.history.pushState(null, '', '/redaktion/family/6');
  render(<Redaktion />);
  expect(await screen.findByRole('button', { name: '+ Tilføj skilsmisse' }, { timeout: 5000 })).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: '+ Tilføj vielse' }));
  const g = screen.getByRole('group', { name: 'Ny vielse' });
  expect((within(g).getByRole('button', { name: 'Registrér' }) as HTMLButtonElement).disabled).toBe(true);
  fireEvent.change(within(g).getByLabelText('Dato'), { target: { value: '3. maj s.å.' } });
  expect(within(g).getByText(/Kan ikke læses som dato/)).toBeTruthy();
  fireEvent.change(within(g).getByLabelText('Dato'), { target: { value: '1777' } });
  fireEvent.click(within(g).getByRole('button', { name: 'Registrér' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  const c = mocks.submitChange.mock.calls[0][0] as Change;
  expect(c).toMatchObject({ art: 'opretFakta', subjektType: 'family', subjektId: '6', felt: 'vielse', vaerdi: '1777' });
  expect(buildRpcCall(c)?.fn).toBe('red_opret_fakta');
});

test('LIVE: en gemt vielse lukker formularen og genhenter arket', async () => {
  render(<Redaktion />);
  await screen.findByRole('heading', { name: 'Test Testesen ⚭ Prøve Prøvesen' });
  fireEvent.click(screen.getByRole('button', { name: 'Ret vielse 1802' }));
  const g = screen.getByRole('group', { name: 'Ret vielse' });
  fireEvent.change(within(g).getByLabelText('Dato'), { target: { value: '1804' } });
  fireEvent.click(within(g).getByLabelText('Bogen siger dette (rettet læsning)'));
  fireEvent.click(within(g).getByRole('button', { name: 'Gem ændring' }));
  await waitFor(() => expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(2));
  expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: false });
  expect(screen.queryByRole('group', { name: 'Ret vielse' })).toBeNull();
});

// Opgave 5 (#552): sletning af en påstand og fjernelse af et barn spørger først, med samme ordlyd som personens side.
test('slet påstand spørger først: felt, værdi og kilde vises, Annullér sender intet, bekræft sender ét kald', async () => {
  render(<Redaktion />);
  fireEvent.click(await screen.findByRole('button', { name: 'Slet vielse 1802' }, { timeout: 5000 }));
  const d = await screen.findByRole('dialog');
  expect(within(d).getByRole('heading', { name: 'Slet oplysningen?' })).toBeTruthy();
  for (const t of ['Vielse', '1802', 'Udgave B']) expect(d.textContent).toContain(t);
  expect(d.textContent).toContain('Kan fortrydes i kvitteringen og under Historik.');
  expect(mocks.submitChange).not.toHaveBeenCalled();
  expect(document.activeElement).toBe(within(d).getByRole('button', { name: 'Annullér' }));
  fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
  expect(screen.queryByRole('dialog')).toBeNull();
  expect(mocks.submitChange).not.toHaveBeenCalled();
  fireEvent.click(screen.getByRole('button', { name: 'Slet vielse 1802' }));
  fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Slet oplysning' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'sletOplysning', subjektType: 'family', subjektId: '5', assertionId: '92' });
  await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  expect(mocks.submitChange).toHaveBeenCalledTimes(1);
});

test('fjern barn spørger først: barnets og forældrenes navne vises, og fortrydelsen står på barnets side', async () => {
  render(<Redaktion />);
  await screen.findByRole('heading', { name: 'Test Testesen ⚭ Prøve Prøvesen' });
  fireEvent.click(screen.getByRole('button', { name: 'Fjern Barn To fra familien' }));
  const d = await screen.findByRole('dialog');
  expect(within(d).getByRole('heading', { name: 'Fjern barnet fra familien?' })).toBeTruthy();
  for (const t of ['Barn To', 'Test Testesen', 'Prøve Prøvesen', 'Personen slettes ikke.']) expect(d.textContent).toContain(t);
  expect(d.textContent).toContain('Kan fortrydes i historikken på barnets side.');
  expect(mocks.submitChange).not.toHaveBeenCalled();
  fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
  expect(screen.queryByRole('dialog')).toBeNull();
  expect(mocks.submitChange).not.toHaveBeenCalled();
  fireEvent.click(screen.getByRole('button', { name: 'Fjern Barn To fra familien' }));
  fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Fjern barnet' }));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'sletFamilieLink', subjektType: 'person', subjektId: '4', familyId: '5', personId: '4', rolle: 'barn' });
});

// 2e (#552): stedet for en vielse eller skilsmisse kan skiftes, når der allerede er et (red_flyt_fakta_sted).
async function aabnSkiftSted(felt: 'vielse' | 'skilsmisse' = 'vielse') {
  fireEvent.click(await screen.findByRole('button', { name: `Skift sted for ${felt}` }, { timeout: 5000 }));
  return screen.findByRole('dialog');
}
async function vaelgOgSkift(dialog: HTMLElement) {
  fireEvent.change(await within(dialog).findByPlaceholderText('Søg på navn'), { target: { value: 'Eksempel' } });
  fireEvent.click(within(dialog).getByText(/Eksempel Kapel/, { selector: '[role="option"]' }));
  const knap = within(dialog).getByRole('button', { name: 'Skift sted' }) as HTMLButtonElement;
  await waitFor(() => expect(knap.disabled).toBe(false));
  fireEvent.click(knap);
}

test('skift_sted_sender_faktum: ét flytFaktaSted med begivenhedens faktum', async () => {
  render(<Redaktion />);
  const dialog = await aabnSkiftSted();
  expect(dialog.textContent).toContain('Vielse: nu Prøvested Kirke.');
  await vaelgOgSkift(dialog);
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][0]).toEqual({
    art: 'flytFaktaSted', subjektType: 'place', subjektId: '900002',
    payload: { factIds: ['90'], tilId: '900002', navneform: 'Prøvested Kirke', detalje: null },
  });
});

test('skilsmissens sted skiftes med skilsmissens faktum og etiket', async () => {
  const a = ark();
  a[0].begivenheder.push({ factId: '93', faktatype: 'skilsmisse', stedId: 101, sted: 'Prøvested Kirke', tilbagetrukket: false, paastande: [] });
  a[0].begivenheder[0].stedId = null;
  a[0].begivenheder[0].sted = null;
  mocks.fetchFamilieArk.mockResolvedValue(a);
  render(<Redaktion />);
  const dialog = await aabnSkiftSted('skilsmisse');
  expect(dialog.textContent).toContain('Skilsmisse: nu Prøvested Kirke.');
  await vaelgOgSkift(dialog);
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][0].payload.factIds).toEqual(['93']);
});

test('uden_sted_forklares: ingen knap, men en forklaring', async () => {
  const a = ark();
  a[0].begivenheder[0].stedId = null;
  a[0].begivenheder[0].sted = null;
  mocks.fetchFamilieArk.mockResolvedValue(a);
  render(<Redaktion />);
  expect(await screen.findByText('Stedet mangler. Det kan ikke tilføjes endnu.', {}, { timeout: 5000 })).toBeTruthy();
  expect(screen.queryByRole('button', { name: /^Skift sted/ })).toBeNull();
});

test('tilbagetrukket_ingen_knap', async () => {
  const a = ark();
  a[0].begivenheder[0].tilbagetrukket = true;
  mocks.fetchFamilieArk.mockResolvedValue(a);
  render(<Redaktion />);
  await screen.findByText('TRUKKET TILBAGE', {}, { timeout: 5000 });
  expect(screen.queryByRole('button', { name: /^Skift sted/ })).toBeNull();
  expect(screen.queryByText(/Stedet mangler/)).toBeNull();
});

test('tilbagetrukket uden sted: hverken knap eller »Stedet mangler«', async () => {
  const a = ark();
  a[0].begivenheder[0] = { ...a[0].begivenheder[0], tilbagetrukket: true, stedId: null, sted: null };
  mocks.fetchFamilieArk.mockResolvedValue(a);
  render(<Redaktion />);
  await screen.findByText('TRUKKET TILBAGE', {}, { timeout: 5000 });
  expect(screen.queryByRole('button', { name: /^Skift sted/ })).toBeNull();
  expect(screen.queryByText(/Stedet mangler/)).toBeNull();
});

const medBegge = () => {
  const a = ark();
  a[0].begivenheder.push({ factId: '93', faktatype: 'skilsmisse', stedId: 101, sted: 'Prøvested Kirke', tilbagetrukket: false, paastande: [] });
  return a;
};

test('to begivenheder med sted har hver sin knap, og hver sender sit eget faktum', async () => {
  mocks.fetchFamilieArk.mockResolvedValue(medBegge());
  render(<Redaktion />);
  for (const [felt, factId] of [['skilsmisse', '93'], ['vielse', '90']] as const) {
    mocks.submitChange.mockClear();
    await vaelgOgSkift(await aabnSkiftSted(felt));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0].payload.factIds).toEqual([factId]);
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  }
});

const gaaTil = (sti: string) => act(async () => { navigate(sti); });

test('familie 5 → 6 → 5 med dialogen åben: den følger hverken med eller dukker op igen', async () => {
  render(<Redaktion />);
  await aabnSkiftSted();
  await gaaTil('/redaktion/family/6');
  expect(screen.queryByRole('dialog')).toBeNull();
  await gaaTil('/redaktion/family/5');
  await screen.findByRole('button', { name: 'Skift sted for vielse' });
  expect(screen.queryByRole('dialog')).toBeNull();
});

test('et sent svar lukker ikke en dialog, der er åbnet siden', async () => {
  let loes!: (v: unknown) => void;
  mocks.submitChange.mockReturnValueOnce(new Promise((r) => { loes = r; }));
  mocks.fetchFamilieArk.mockResolvedValue(medBegge());
  render(<Redaktion />);
  await vaelgOgSkift(await aabnSkiftSted('vielse'));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  await gaaTil('/redaktion/family/6');
  await gaaTil('/redaktion/family/5');
  const ny = await aabnSkiftSted('skilsmisse');
  await act(async () => { loes({ dryRun: false, call: { fn: 'x', args: {} }, direkte: true, result: null }); });
  await waitFor(() => expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(2));
  expect(screen.getByRole('dialog')).toBe(ny);
});

test('praecisering_henviser: en præcisering henviser til Steder, og intet sendes', async () => {
  mocks.hentFaktaDetaljer.mockResolvedValue(new Map([['90', 'i koret']]));
  render(<Redaktion />);
  const dialog = await aabnSkiftSted();
  expect(await within(dialog).findByText(/præciseringen ›i koret‹\. Skift sted i Steder-redaktionen/)).toBeTruthy();
  expect(within(dialog).getByRole('link', { name: 'Åbn Steder-redaktionen' })).toBeTruthy();
  expect(within(dialog).queryByRole('button', { name: 'Skift sted' })).toBeNull();
  expect(mocks.submitChange).not.toHaveBeenCalled();
});

test('laeser_ingen_knap: uden redigeringsret hverken knap, forklaring eller opslag', () => {
  const a = ark()[0];
  a.begivenheder.push({ factId: '93', faktatype: 'skilsmisse', stedId: null, sted: null, tilbagetrukket: false, paastande: [] });
  const onSkiftSted = vi.fn();
  render(<FamilieArkVisning ark={a} tvillinger={[]} personInfo={(id) => ({ navn: `Eksempel ${id}`, aar: '' })} kildeNavn={String}
    link={(_e, _id, tekst) => tekst} kanRedigere={false} run={vi.fn()} spoerg={vi.fn()} onTilfoejBarn={vi.fn()} onAendret={vi.fn()}
    onSkiftSted={onSkiftSted} />);
  expect(screen.getByText(/Vielse · Prøvested Kirke/)).toBeTruthy();
  expect(screen.queryByRole('button', { name: /^Skift sted/ })).toBeNull();
  expect(screen.queryByText(/Stedet mangler/)).toBeNull();
  expect(mocks.hentStedRegister).not.toHaveBeenCalled();
  expect(mocks.hentFaktaDetaljer).not.toHaveBeenCalled();
});

test('oevetilstand_intet_kald: kun et øvekald, dialogen bliver stående, og arket genhentes ikke', async () => {
  render(<Redaktion />);
  await slaaOevetilstandTil();
  const dialog = await aabnSkiftSted();
  await vaelgOgSkift(dialog);
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
  await waitFor(() => expect(screen.getByRole('status').textContent).toMatch(/Øvetilstand: ville/));
  expect(screen.getByRole('dialog')).toBe(dialog);
  expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(1);
});

test('ark_genhentes: efter »Skift sted« lukker dialogen, og det nye sted står på arket', async () => {
  const nyt = ark();
  nyt[0].begivenheder[0].stedId = 900002;
  nyt[0].begivenheder[0].sted = 'Eksempel Kapel';
  mocks.fetchFamilieArk.mockResolvedValueOnce(ark()).mockResolvedValue(nyt);
  render(<Redaktion />);
  await vaelgOgSkift(await aabnSkiftSted());
  expect(await screen.findByText(/Vielse · Eksempel Kapel/)).toBeTruthy();
  expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(2);
  expect(screen.queryByRole('dialog')).toBeNull();
});
