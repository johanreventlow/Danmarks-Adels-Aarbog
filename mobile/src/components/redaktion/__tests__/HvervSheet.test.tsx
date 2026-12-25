// »+ Tilføj hverv« med kilde (#552): fra personsiden gennem forhåndsvisningen til RPC'en. Opdigtede data.
import { buildModel } from '@daa/core';
import { act, fireEvent, render, screen, within } from '@testing-library/react-native';

const mockPush = jest.fn();
jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '900001' }),
  useRouter: () => ({ push: mockPush, back: jest.fn(), navigate: jest.fn() }),
  useFocusEffect: jest.fn(),
}));
jest.mock('../../TopBar', () => ({ TopBar: () => null }));
type Vaelger = { type: string; onValg: (v: { objektType: string; objektId: string; navn: string }) => void; onLukket: () => void };
let mockVaelger: Vaelger | null = null;
jest.mock('../EntitetPicker', () => ({ EntitetPicker: (p: unknown) => { mockVaelger = p as never; return null; } }));
jest.mock('../../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../../data/load', () => ({ loadFromSupabase: jest.fn(() => new Promise(() => undefined)) }));
const mockRpc = jest.fn(); // kun red_*-kald; skærmens egne læsninger hænger
jest.mock('../../../lib/supabase', () => {
  const haenger: unknown = new Proxy(function kaede() {}, {
    get: (_t, p) => (p === 'then' ? () => undefined : () => haenger),
  });
  return {
    sessionsloesKlient: () => null,
    supabase: {
      rpc: (fn: string, args: unknown) => (fn.startsWith('red_') ? mockRpc(fn, args) : haenger), from: () => haenger,
      auth: { getSession: () => new Promise(() => undefined), onAuthStateChange: jest.fn() },
    },
  };
});
const mockRelationer = jest.fn();
jest.mock('../../../data/redaktionRead', () => ({
  ...jest.requireActual('../../../data/redaktionRead'),
  fetchPersonEvidence: () => new Promise(() => undefined),
  fetchPersonRelationer: () => mockRelationer(),
}));

import PersonEditor from '../../../app/redaktion/person/[id]';
import { HvervSheet } from '../HvervSheet';
import { useStore } from '../../../store/useStore';

const INTET_SVAR = 'Vi fik intet svar, så vi ved ikke, om ændringen er gemt. Se efter, før du prøver igen.';
const HVERV = { relationId: 900004, art: 'hverv', navn: 'Eksempelrådet', rolle: 'formand', periode: '1900-1910' };

beforeEach(() => {
  mockPush.mockClear();
  mockVaelger = null;
  mockRpc.mockReset().mockResolvedValue({ data: 900004, error: null });
  mockRelationer.mockReset().mockResolvedValue([]);
  useStore.setState({
    session: { user: { id: 'u1', email: 'u1@example.dk' } } as never, rolle: 'redaktion', model: null, dryRun: false,
    loadRedaktionModel: jest.fn(async () => 'ok' as const),
    redaktionModel: buildModel({
      persons: [{ id: '900001', name: 'Eksempel Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
      unions: [], parentChild: [],
    }) as never,
    redaktionStatus: 'ready',
    redaktionAux: { sourcesBy: {}, orgListe: [{ id: '900002', navn: 'Eksempelrådet' }],
      kildeListe: [{ id: '900003', titel: 'Eksempelbogen', slags: 'bog', udgave: '' }] } as never,
  });
});

const ark = () => within(screen.getByTestId('hverv-ark'));
const skriv = (felt: string, tekst: string) => fireEvent.changeText(ark().getByLabelText(`${felt} for hvervet`), tekst);
const gem = () => fireEvent.press(ark().getByText('Gem'));

async function vaelgOrganisation() {
  await fireEvent.press(await screen.findByText('+ Tilføj hverv'));
  expect(mockVaelger!.type).toBe('organisation');
  const v = mockVaelger!;
  await act(async () => { v.onValg({ objektType: 'organisation', objektId: '900002', navn: 'Eksempelrådet' }); });
  expect(screen.queryByTestId('hverv-ark')).toBeNull(); // vælgeren er ikke lukket endnu
  await act(async () => { v.onLukket(); });
}
async function udfyld() {
  await render(<PersonEditor />);
  await vaelgOrganisation();
  await skriv('Rolle', 'formand');
  await skriv('Periode', '1900-1910');
  await skriv('Trykt side', '12');
  await skriv('Bogens ordlyd', 'Formand for rådet 1900-1910.');
  await fireEvent.press(ark().getByText('Eksempelbogen'));
}
const annuller = () => act(async () => { fireEvent.press(screen.getByText('Annullér')); });
const skrivTilBasen = () => act(async () => { fireEvent.press(screen.getByText('Skriv til basen')); });

test('kalder_med_alle_otte: ét kald, og arket lukker', async () => {
  await udfyld();
  await gem();
  expect(screen.queryByTestId('hverv-ark')).toBeNull(); // kun forhåndsvisningen er synlig
  expect(mockRpc).not.toHaveBeenCalled();
  await skrivTilBasen();
  expect(mockRpc.mock.calls).toEqual([['red_tilfoej_embede', { p_person_id: 900001, p_organisation_id: 900002,
    p_rolle: 'formand', p_periode_raw: '1900-1910', p_naevnt_som: false, p_source_id: 900003, p_side_trykt: '12',
    p_citat: 'Formand for rådet 1900-1910.' }]]);
  expect(screen.queryByTestId('hverv-ark')).toBeNull();
  expect(screen.queryByText('Skriv til basen')).toBeNull();
});

test('kilde_og_ordlyd_kraeves: Gem sender intet, før rolle, kilde og bogens ordlyd er der', async () => {
  await render(<PersonEditor />);
  await vaelgOrganisation();
  const afvist = async () => { await gem(); expect(screen.queryByText('Skriv til basen')).toBeNull(); };
  await afvist();
  expect(ark().getByText('Mangler: rolle, kilde, bogens ordlyd')).toBeTruthy();
  await skriv('Rolle', 'formand');
  await skriv('Bogens ordlyd', '   ');
  await fireEvent.press(ark().getByText('Eksempelbogen'));
  await afvist();
  expect(ark().getByText('Mangler: bogens ordlyd')).toBeTruthy();
});

test('naevnt_som_sendes', async () => {
  await udfyld();
  await fireEvent.press(ark().getByRole('checkbox'));
  await gem();
  await skrivTilBasen();
  expect(mockRpc.mock.calls[0][1]).toMatchObject({ p_naevnt_som: true });
});

test('periode_uden_aar_afvises_paa_dansk', async () => {
  await udfyld();
  await skriv('Periode', 'i mange aar');
  expect(ark().getByRole('alert')).toHaveTextContent('Perioden mangler et årstal. Skriv et årstal, eller lad feltet stå tomt.');
  await gem();
  expect(screen.queryByText('Skriv til basen')).toBeNull();
});

test('netfejl_bevarer_felter', async () => {
  mockRpc.mockResolvedValue({ data: null, error: { message: 'Error: fetch failed: The network connection was lost.' } });
  await udfyld();
  await gem();
  await skrivTilBasen();
  expect(screen.getByText(INTET_SVAR)).toBeTruthy();
  expect(screen.queryByText(/fetch failed/)).toBeNull();
  await annuller();
  expect(ark().getByLabelText('Rolle for hvervet').props.value).toBe('formand');
  expect(ark().getByLabelText('Bogens ordlyd for hvervet').props.value).toBe('Formand for rådet 1900-1910.');
  // Næste forsøg kan gennemføres.
  mockRpc.mockResolvedValue({ data: 900004, error: null });
  await gem();
  await skrivTilBasen();
  expect(screen.queryByTestId('hverv-ark')).toBeNull();
});

test('netfejl_bevarer_felter: kaster onGem, står fejlen i arket, og felterne består', async () => {
  await render(<HvervSheet organisation={{ id: '900002', navn: 'Eksempelrådet' }}
    kilder={[{ id: '900003', titel: 'Eksempelbogen', udgave: '' }]} onClose={() => undefined}
    onGem={() => Promise.reject(new Error('fetch failed: The network connection was lost.'))} />);
  await skriv('Rolle', 'formand');
  await skriv('Bogens ordlyd', 'Formand for rådet.');
  await fireEvent.press(ark().getByText('Eksempelbogen'));
  await act(async () => { gem(); });
  expect(ark().getByRole('alert')).toHaveTextContent(INTET_SVAR);
  expect(ark().getByLabelText('Rolle for hvervet').props.value).toBe('formand');
});

test('gentaget_viser_et: samme hverv to gange står én gang (databasen giver den fundne relation tilbage)', async () => {
  mockRelationer.mockResolvedValueOnce([]).mockResolvedValue([HVERV]); // tom, før der er gemt
  await udfyld();
  expect(screen.queryByText('Eksempelrådet · formand')).toBeNull();
  await gem();
  await skrivTilBasen();
  await vaelgOrganisation();
  await skriv('Rolle', 'formand');
  await skriv('Bogens ordlyd', 'Formand for rådet 1900-1910.');
  await fireEvent.press(ark().getByText('Eksempelbogen'));
  await gem();
  await skrivTilBasen();
  expect(mockRpc).toHaveBeenCalledTimes(2);
  expect(mockRelationer.mock.calls.length).toBeGreaterThanOrEqual(3); // hentet igen efter hver skrivning
  expect(screen.getAllByText('Eksempelrådet · formand')).toHaveLength(1);
});

test('oevetilstand_intet_kald: forhåndsvisning uden kald, og felterne består', async () => {
  useStore.setState({ dryRun: true });
  await udfyld();
  await gem();
  await act(async () => { fireEvent.press(screen.getByText('Forhåndsvis')); });
  expect(screen.getByText(/rpc red_tilfoej_embede/)).toBeTruthy();
  expect(mockRpc).not.toHaveBeenCalled();
  await annuller();
  expect(ark().getByLabelText('Rolle for hvervet').props.value).toBe('formand');
});

test('aldrig_tilfoejRelation_for_organisation', async () => {
  await udfyld();
  await gem();
  await skrivTilBasen();
  expect(mockRpc.mock.calls.map((c) => c[0])).toEqual(['red_tilfoej_embede']);
  expect(mockPush).not.toHaveBeenCalled();
});

// Et udskudt svar: forhåndsvisningen kan ikke lukkes, mens der skrives.
async function sendOgVent() {
  let svar!: (v: unknown) => void;
  mockRpc.mockReturnValue(new Promise((r) => { svar = r; }));
  await udfyld();
  await gem();
  await skrivTilBasen();
  await act(async () => {
    fireEvent.press(screen.getByTestId('preview-baggrund'));
    fireEvent(screen.getByText(/rpc red_tilfoej_embede/), 'requestClose');
  });
  expect(screen.getByText(/rpc red_tilfoej_embede/)).toBeTruthy();
  expect(screen.queryByTestId('hverv-ark')).toBeNull();
  return (v: unknown) => act(async () => { svar(v); });
}

test('sent_svar_efter_forsoeg_paa_at_lukke: skrivningen lukker sit eget ark', async () => {
  const svar = await sendOgVent();
  await svar({ data: 900004, error: null });
  expect(screen.queryByTestId('hverv-ark')).toBeNull();
  expect(screen.queryByText(/rpc red_tilfoej_embede/)).toBeNull();
});

test('sent_fejlsvar_efter_forsoeg_paa_at_lukke: intet tekst tabt', async () => {
  const svar = await sendOgVent();
  await svar({ data: null, error: { message: 'Error: fetch failed: The network connection was lost.' } });
  expect(screen.getByText(INTET_SVAR)).toBeTruthy();
  await annuller();
  expect(ark().getByLabelText('Rolle for hvervet').props.value).toBe('formand');
});

test('arket står oven på tastaturet', async () => {
  await render(<PersonEditor />);
  await vaelgOrganisation();
  expect(within(screen.getByTestId('tastatur-ramme')).getByTestId('hverv-ark')).toBeTruthy();
});

test('tom kildeliste forklares', async () => {
  useStore.setState({ redaktionAux: { ...useStore.getState().redaktionAux!, kildeListe: [] } });
  await render(<PersonEditor />);
  await vaelgOrganisation();
  expect(ark().getByText('Kilderne kunne ikke hentes. Prøv igen senere.')).toBeTruthy();
});

test('intet_svar_i_60_sekunder: arket kan lukkes, og et sent svar rører intet', async () => {
  let svar!: (v: unknown) => void;
  mockRpc.mockReturnValue(new Promise((r) => { svar = r; }));
  await udfyld();
  await gem();
  jest.useFakeTimers();
  try {
    await skrivTilBasen();
    await act(async () => { await jest.advanceTimersByTimeAsync(60_000); });
    expect(screen.getByText(INTET_SVAR)).toBeTruthy();
    await act(async () => { svar({ data: 900004, error: null }); });
    expect(screen.getByText(INTET_SVAR)).toBeTruthy();
    expect(screen.queryByText(/Udført/)).toBeNull();
    await annuller();
    expect(ark().getByLabelText('Rolle for hvervet').props.value).toBe('formand');
  } finally { jest.useRealTimers(); }
});
