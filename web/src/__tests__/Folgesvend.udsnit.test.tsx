// @vitest-environment jsdom
// Slægtens side og kort på slægtens udsnit (#622 punkt 1b, trin 2), prøvet på hele læsersiden. Routeren, bogmærkerne, hentUdsnit og byggerne er de
// rigtige; kun databasen og sidernes udseende er attrapper. Opdigtede data.
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeAll, beforeEach, describe, expect, test, vi } from 'vitest';
import { kredsSvar, personRaekke, raekker } from '../test/kredsSvar';

const mocks = vi.hoisted(() => ({
  loadModel: vi.fn(), rpc: vi.fn(), slaegter: vi.fn(), estates: vi.fn(), currentSession: vi.fn(),
  auth: null as null | ((event: string, userId: string | null) => void),
  lister: [] as ((event: string, session: null) => void)[], // slægtslistens egen lytter
  bogmaerker: [] as string[], fjernet: [] as string[],
}));
vi.mock('../supabase', () => ({ supabase: {
  rpc: mocks.rpc, auth: { onAuthStateChange: (f: (event: string, session: null) => void) => { mocks.lister.push(f); return { data: { subscription: { unsubscribe: () => {} } } }; } },
  from: (t: string) => {
    const q: Record<string, unknown> = {};
    let slet = false;
    const svar = () => Promise.resolve({ data: t === 'bookmark' ? mocks.bogmaerker.map((person_id) => ({ person_id })) : [], error: null });
    for (const m of ['select', 'order', 'in', 'is', 'not', 'limit', 'or']) q[m] = () => q;
    q.range = svar;
    q.delete = () => { slet = true; return q; };
    q.eq = (_k: string, id: string) => { if (slet) mocks.fjernet.push(id); return q; };
    q.then = (ja: never, nej: never) => svar().then(ja, nej);
    return q;
  },
} }));
vi.mock('../useSmalSkaerm', () => ({ useSmalSkaerm: () => false }));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/slaegtRaekker', () => ({ hentSlaegtRaekker: mocks.slaegter, glemSlaegtRaekker: () => {} }));
vi.mock('../data/public', async (importOriginal) => ({ ...await importOriginal<typeof import('../data/public')>(), fetchEstates: mocks.estates, fetchAbout: () => new Promise(() => {}) }));
vi.mock('../data/auth', () => ({
  LOGIN_UDFALD: 'LOGIN_UDFALD', currentSession: mocks.currentSession, signIn: vi.fn(), signOut: vi.fn(), loginFejlTekst: () => '',
  onAuthChange: (f: (event: string, userId: string | null) => void) => { mocks.auth = f; return () => {}; },
}));
vi.mock('../components/AboutView', () => ({
  AboutView: ({ slaegt, model, estateCount }: { slaegt: { navn: string }; model: { persons: { name: string }[] } | null; estateCount: number | null }) => (
    <section data-testid="side">{`${slaegt.navn}: ${model ? model.persons.map((p) => p.name).sort().join(', ') : 'henter'}; ${estateCount ?? 'ukendt antal'} besiddelser`}</section>),
}));
vi.mock('../components/OverviewMapView', () => ({ OverviewMapView: ({ model }: { model: { persons: unknown[] } | null }) => <section data-testid="side">{model ? `kort over ${model.persons.length}` : 'kort henter'}</section> }));
vi.mock('../components/MinSide', () => ({ MinSide: () => <section data-testid="side">Min side</section> }));

import Folgesvend from '../Folgesvend';
import { fuldModel } from '../test/fuldModel';
import { hentAlleSider } from '../test/hentSider';
import { navigate } from '../router';

// Slægt 1 (Reventlow): 1, hans kopi 11 og 2. Slægt 2 (Ask): 3 og 4. Ingen af slægterne har linjer; bogen regner dem til slægten.
const NAVNE: Record<string, string> = { 1: 'Otto', 2: 'Karen', 3: 'Asger', 4: 'Berta', 11: 'Otto' };
const SLAEGT: Record<string, string[]> = { 1: ['1', '2', '11'], 2: ['3', '4'] };
const tom = { fakta: [], konklusioner: [], paastande: [] };
const alt = (ider: string[]) => ({
  personer: ider.map((id) => personRaekke({ id, visning_navn: NAVNE[id] })), familiemedlemmer: [], samme_som: ider.includes('11') ? [{ alias: '11', canonical: '1' }] : [],
  slaegter_uden_linje: Object.entries(SLAEGT).flatMap(([s, p]) => p.filter((id) => ider.includes(id)).map((person_id) => ({ person_id, slaegt_id: s }))),
});
const udsnitSvar = (id: string) => ({ data: {
  version: 1, slaegter: [id], kant: [], koordinater: [], ugifte_familier: [], postmarkeringer: [], skilsmisser: tom, foedenavne: tom, adelsnavne: tom,
  foraeldre_ukendt: { ...tom, henvisninger: [] }, ...alt(SLAEGT[id]),
}, error: null });
const ALT = raekker(alt(Object.keys(NAVNE)) as never);
const LISTE = [[1, 'reventlow', 'Reventlow'], [2, 'ask', 'Ask']].map(([id, slug, navn]) => ({ id, slug, navn, sorteringsnavn: navn, status: 'active' }));
const TRAVL = { data: null, error: { code: '57014', message: 'opdigtet' } };
const MEDLEM = { email: 'm@example.test', role: 'medlem', userId: 'u1' };
const FEJLSIDE = 'Aarbogen svarer ikke lige nu';

let udsnit: (id: string) => unknown;
const kald = (fn: string) => mocks.rpc.mock.calls.filter(([f]) => f === fn);
const udsnitKald = () => kald('public_slaegt_udsnit').map(([, a]) => String((a as { p_slaegt_id: string }).p_slaegt_id));
const ro = (ms = 15) => act(async () => { await new Promise((r) => setTimeout(r, ms)); });
const gaa = async (sti: string) => { act(() => navigate(sti)); await ro(); };
const start = async (sti: string) => { window.history.replaceState(null, '', sti); render(<Folgesvend />); await ro(); await ro(); };
const side = () => screen.queryByTestId('side')?.textContent ?? null;
const udskudt = () => { let loes!: (v: unknown) => void; const p = new Promise((r) => { loes = r; }); return { p, loes: async (v: unknown) => { await act(async () => { loes(v); }); await ro(); } }; };

beforeAll(hentAlleSider);
beforeEach(() => {
  vi.resetAllMocks();
  window.localStorage.clear();
  for (const f of mocks.lister) f('SIGNED_OUT', null); // listen er fælles for hele filen og skal hentes forfra
  mocks.bogmaerker = []; mocks.fjernet = [];
  udsnit = udsnitSvar;
  mocks.currentSession.mockResolvedValue(null);
  mocks.slaegter.mockResolvedValue(LISTE);
  mocks.loadModel.mockImplementation(async () => fuldModel(ALT));
  const gods = (id: string, ejerIds: string[]) => ({ id, navn: `Gods ${id}`, slags: 'gods', ownerCount: ejerIds.length, ejerIds });
  mocks.estates.mockResolvedValue({ estates: [gods('70', ['1']), gods('71', ['3']), gods('72', [])], sammenlagt: new Map(), hoererUnder: [], ikkeGods: [] });
  mocks.rpc.mockImplementation(async (fn: string, a: Record<string, string>) => {
    if (fn === 'public_slaegt_udsnit') return udsnit(String(a.p_slaegt_id));
    if (fn === 'public_besiddelse_slaegter') return { data: { besiddelser: [{ estate_id: 70, slaegter: [1] }, { estate_id: 71, slaegter: [2] }, { estate_id: 72, slaegter: [] }] }, error: null };
    if (fn === 'public_person_kreds') return { data: kredsSvar(ALT, a.p_person_id), error: null };
    return { data: [], error: null };
  });
  vi.spyOn(console, 'warn').mockImplementation(() => {});
});
afterEach(cleanup);

describe('hvilket grundlag siden bruger', () => {
  test('gæst: slægtens side henter kun udsnittet, og besiddelserne står hos databasens slægt', async () => {
    await start('/slaegt/reventlow');
    expect(side()).toBe('Reventlow: Karen, Otto; 2 besiddelser'); // også den uden kendt ejer, som i dag
    await gaa('/slaegt/ask');
    expect(side()).toBe('Ask: Asger, Berta; 1 besiddelser');
    await gaa('/slaegt/ask/besiddelser?visning=kort');
    expect(side()).toBe('kort over 2');
    await gaa('/slaegt/reventlow');
    expect(side()).toBe('Reventlow: Karen, Otto; 2 besiddelser');
    expect([udsnitKald(), kald('public_besiddelse_slaegter').length]).toEqual([['1', '2'], 1]);
    expect(mocks.loadModel).not.toHaveBeenCalled();
  });
  test('en side, der skal bruge alle, henter hele registret; derefter bruges det overalt', async () => {
    await start('/slaegt/ask');
    await gaa('/min-side');
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
    await gaa('/slaegt/reventlow');
    expect(side()).toBe('Reventlow: Karen, Otto; 2 besiddelser');
    expect([udsnitKald(), mocks.loadModel.mock.calls.length]).toEqual([['2'], 1]);
  });
  test('redaktøren bruger hele registret', async () => {
    mocks.currentSession.mockResolvedValue({ email: 'r@example.test', role: 'redaktion', userId: 'u2' });
    await start('/slaegt/ask');
    expect(side()).toContain('Asger, Berta');
    expect([udsnitKald().length, mocks.loadModel.mock.calls.length]).toEqual([0, 1]);
  });
  test('slægtslisten kan ikke hentes: Reventlows side vises af hele registret', async () => {
    mocks.slaegter.mockRejectedValue(new Error('net'));
    await start('/slaegt/reventlow');
    expect(side()).toContain('Otto');
    expect([udsnitKald().length, mocks.loadModel.mock.calls.length]).toEqual([0, 1]);
  });
  test('databasen kender ikke funktionen: hele registret', async () => {
    udsnit = () => ({ data: null, error: { code: 'PGRST202', message: 'x' } });
    await start('/slaegt/ask');
    expect(side()).toBe('Ask: Asger, Berta; 1 besiddelser');
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
  });
});

describe('når noget går galt eller skifter', () => {
  test('travl database: fejlside uden det større kald, og »Prøv igen« virker', async () => {
    udsnit = () => TRAVL;
    await start('/slaegt/ask');
    await ro(900);
    expect(screen.getByText(FEJLSIDE)).toBeTruthy();
    expect([udsnitKald().length, mocks.loadModel.mock.calls.length]).toEqual([2, 0]);
    udsnit = udsnitSvar;
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    await ro();
    expect(side()).toContain('Asger, Berta');
  });
  test('slægten findes ikke for læseren', async () => {
    udsnit = () => ({ data: null, error: null });
    await start('/slaegt/ask');
    expect(screen.getByText('Slægten findes ikke her')).toBeTruthy();
    expect(mocks.loadModel).not.toHaveBeenCalled();
  });
  test('to hurtige skift: kun den sidste slægt vises', async () => {
    const a = udskudt(), b = udskudt();
    udsnit = (id) => (id === '2' ? a.p : b.p);
    await start('/slaegt/ask');
    await gaa('/slaegt/reventlow');
    await a.loes(udsnitSvar('2'));
    expect(side()).toContain('Reventlow: henter');
    await b.loes(udsnitSvar('1'));
    expect(side()).toContain('Reventlow: Karen, Otto');
  });
  test('login, mens udsnittet er på vej: gæstens svar vises aldrig, og alt hentes igen', async () => {
    const gaest = udskudt();
    udsnit = () => gaest.p;
    await start('/slaegt/ask');
    udsnit = udsnitSvar;
    mocks.currentSession.mockResolvedValue(MEDLEM);
    await act(async () => { mocks.auth!('SIGNED_IN', 'u1'); });
    await ro();
    const ja = udsnitSvar('2');
    await gaest.loes({ ...ja, data: { ...ja.data, personer: [personRaekke({ id: '3', visning_navn: 'Gæstens svar' })] } });
    expect(side()).toBe('Ask: Asger, Berta; 1 besiddelser');
    expect([udsnitKald().length, mocks.loadModel.mock.calls.length]).toEqual([2, 0]);
  });
  test('login efter besøget: også besiddelsernes slægt hentes igen', async () => {
    await start('/slaegt/ask');
    mocks.currentSession.mockResolvedValue(MEDLEM);
    await act(async () => { mocks.auth!('SIGNED_IN', 'u1'); });
    await ro();
    expect(side()).toBe('Ask: Asger, Berta; 1 besiddelser');
    expect([udsnitKald().length, kald('public_besiddelse_slaegter').length]).toEqual([2, 2]);
  });
});

test('»Din plads i slægten« står også på en anden slægts side', async () => {
  window.localStorage.setItem('daa_me_id', '1');
  await start('/slaegt/ask');
  expect(screen.getByRole('link', { name: 'Din plads i slægten' }).getAttribute('href')).toBe('/person/1');
  expect(mocks.loadModel).not.toHaveBeenCalled();
});
test('bogmærker uden for udsnittet bliver stående', async () => {
  mocks.bogmaerker = ['11', '4'];
  mocks.currentSession.mockResolvedValue(MEDLEM);
  await start('/slaegt/ask');
  await gaa('/slaegt/reventlow');
  expect(mocks.fjernet).toEqual([]);
});
