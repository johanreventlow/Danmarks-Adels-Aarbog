// @vitest-environment jsdom
// Slægtens side og kort på slægtens udsnit (#622 punkt 1b, trin 2), prøvet på hele læsersiden. Routeren, bogmærkerne, hentUdsnit og byggerne er de
// rigtige; kun databasen og sidernes udseende er attrapper. Opdigtede data.
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, beforeAll, beforeEach, describe, expect, test, vi } from 'vitest';
import { kredsSvar, personRaekke, raekker } from '../test/kredsSvar';

type Feed = { estates: { id: string; ownerCount: number }[] | null; hasBookmark: (id: string) => boolean; onSaveBookmark: (id: string) => void };
const mocks = vi.hoisted(() => ({
  loadModel: vi.fn(), rpc: vi.fn(), slaegter: vi.fn(), estates: vi.fn(), currentSession: vi.fn(),
  auth: null as null | ((event: string, userId: string | null) => void),
  lister: [] as ((event: string, session: null) => void)[], // slægtslistens egen lytter
  skemaer: [] as object[], bogmaerker: [] as string[], fjernet: [] as string[], travle: new Set<string>(), signIn: vi.fn(), feed: null as null | Feed,
}));
vi.mock('../supabase', () => ({ supabase: {
  rpc: mocks.rpc, auth: { onAuthStateChange: (f: (event: string, session: null) => void) => { mocks.lister.push(f); return { data: { subscription: { unsubscribe: () => {} } } }; } },
  from: (t: string) => {
    const q: Record<string, unknown> = {};
    let slet = false;
    const raekker = (): unknown[] => (t === 'bookmark' ? mocks.bogmaerker.map((person_id) => ({ person_id }))
      : t === 'lineage_scheme' ? mocks.skemaer
      : t === 'place' ? [{ id: 1, navn: 'Prøveby', lat: 55, lon: 11, parent_id: null, type: 'by', koord_sikkerhed: 'sikker', wikidata_qid: null, koord_kilde: null }]
      : t === 'fact' ? [1, 3, 4].map((id) => ({ id, subjekt_type: 'person', subjekt_id: id, faktatype: 'fødsel', sted_id: 1 }))
      : t === 'estate' ? [{ id: 71, navn: 'Gods 71', slags: 'gods', sted_id: null, godssted_id: 1 }] : []);
    const svar = () => Promise.resolve(mocks.travle.has(t) ? { data: null, error: { code: '57014', message: 'opdigtet' } } : { data: raekker(), error: null });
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
  LOGIN_UDFALD: 'LOGIN_UDFALD', currentSession: mocks.currentSession, signIn: mocks.signIn, signOut: vi.fn(), loginFejlTekst: () => '',
  onAuthChange: (f: (event: string, userId: string | null) => void) => { mocks.auth = f; return () => {}; },
}));
vi.mock('../components/AboutView', () => ({
  AboutView: ({ slaegt, model, estateCount, feed }: { slaegt: { navn: string }; model: { persons: { name: string }[] } | null; estateCount: number | null; feed: Feed }) => {
    mocks.feed = feed;
    return <section data-testid="side">{`${slaegt.navn}: ${model ? model.persons.map((p) => p.name).sort().join(', ') : 'henter'}; ${estateCount ?? 'ukendt antal'} besiddelser`}</section>;
  },
}));
vi.mock('../components/OverviewMapView', () => ({ OverviewMapView: ({ model, geoLoading }: { model: { persons: unknown[]; geo?: { points: unknown[] } } | null; geoLoading: boolean }) => (
  <section data-testid="side">{model ? `kort over ${model.persons.length}, ${model.geo?.points.length ?? 0} punkter${geoLoading ? ', henter' : ''}` : 'kort henter'}</section>) }));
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
const REDAKTOER = { email: 'r@example.test', role: 'redaktion', userId: 'u2' };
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

beforeAll(async () => { await hentAlleSider(); await import('../data/udsnit'); }); // første hentning af filen er langsommere end ro()
beforeEach(() => {
  vi.resetAllMocks();
  window.localStorage.clear();
  for (const f of mocks.lister) f('SIGNED_OUT', null); // listen er fælles for hele filen og skal hentes forfra
  mocks.skemaer = []; mocks.bogmaerker = []; mocks.fjernet = []; mocks.feed = null; mocks.travle.clear();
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
    await waitFor(() => expect(side()).toBe('Reventlow: Karen, Otto; 1 besiddelser')); // den uden kendt ejer hører ikke under en slægt
    await gaa('/slaegt/ask');
    await waitFor(() => expect(side()).toBe('Ask: Asger, Berta; 1 besiddelser'));
    await gaa('/slaegt/ask/besiddelser?visning=kort');
    await waitFor(() => expect(side()).toBe('kort over 2, 3 punkter')); // to fødesteder og besiddelsen
    await gaa('/slaegt/reventlow');
    await waitFor(() => expect(side()).toBe('Reventlow: Karen, Otto; 1 besiddelser'));
    expect([udsnitKald(), kald('public_besiddelse_slaegter').length]).toEqual([['1', '2'], 1]);
    expect(mocks.loadModel).not.toHaveBeenCalled();
  });
  test('en side, der skal bruge alle, henter hele registret; derefter bruges det overalt', async () => {
    await start('/slaegt/ask');
    await gaa('/min-side');
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
    await gaa('/slaegt/reventlow');
    await waitFor(() => expect(side()).toBe('Reventlow: Karen, Otto; 1 besiddelser'));
    expect([udsnitKald(), mocks.loadModel.mock.calls.length]).toEqual([['2'], 1]);
  });
  test.each(['active', 'inactive'])('redaktørens side venter kun på udsnittet, og præsenslisten står i bjælken (slægten er %s)', async (status) => {
    mocks.currentSession.mockResolvedValue(REDAKTOER);
    mocks.slaegter.mockResolvedValue(LISTE.map((s) => (s.id === 2 ? { ...s, status } : s)));
    mocks.loadModel.mockReturnValue(new Promise(() => {})); // resten er stadig på vej
    mocks.skemaer = [{ id: 1, slaegt_id: 2, source_id: 1, kind: 'presensliste' }];
    await start('/slaegt/ask');
    await waitFor(() => expect(side()).toBe('Ask: Asger, Berta; 1 besiddelser'));
    expect(screen.getByRole('link', { name: 'Præsensliste' })).toBeTruthy();
    await gaa('/slaegt/ask/besiddelser?visning=kort');
    await waitFor(() => expect(side()).toBe('kort over 2, 3 punkter'));
    expect(udsnitKald()).toEqual(['2']);
  });
  test('redaktøren: hele registret hentes én gang i baggrunden, først når slægtens egne kald er færdige, og siden bliver stående', async () => {
    mocks.currentSession.mockResolvedValue(REDAKTOER);
    const slaegter = udskudt(), ellers = mocks.rpc.getMockImplementation()!;
    mocks.rpc.mockImplementation((fn: string, a: unknown) => (fn === 'public_besiddelse_slaegter' ? slaegter.p : ellers(fn, a)));
    await start('/slaegt/ask');
    await waitFor(() => expect(side()).toContain('Asger, Berta'));
    expect(mocks.loadModel).not.toHaveBeenCalled();
    await slaegter.loes(await ellers('public_besiddelse_slaegter', {}));
    await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(1));
    await ro();
    expect(side()).toBe('Ask: Asger, Berta; 1 besiddelser');
    await gaa('/slaegt/reventlow');
    await waitFor(() => expect(side()).toBe('Reventlow: Karen, Otto; 1 besiddelser'));
    expect([udsnitKald(), mocks.loadModel.mock.calls.length]).toEqual([['2'], 1]);
  });
  test('redaktøren: bogmærkerne hentes ikke igen, når resten lander under siden', async () => {
    mocks.currentSession.mockResolvedValue(REDAKTOER);
    mocks.bogmaerker = ['3'];
    const hentet = () => (mocks.feed as unknown as { bookmarkHydrationVersion: number }).bookmarkHydrationVersion; // tælles op ved hver hentning
    const resten = udskudt(), model = await mocks.loadModel.getMockImplementation()!();
    mocks.loadModel.mockReturnValue(resten.p);
    await start('/slaegt/ask');
    await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(1));
    await ro();
    const foer = hentet();
    expect(foer).toBeGreaterThan(0);
    await resten.loes(model);
    await ro();
    expect(hentet()).toBe(foer);
  });
  test('redaktøren: fejler hentningen i baggrunden, siges det ikke på siden', async () => {
    mocks.currentSession.mockResolvedValue(REDAKTOER);
    mocks.loadModel.mockRejectedValue(new Error('net'));
    await start('/slaegt/ask');
    await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(1));
    await ro();
    expect([side(), screen.queryByText(FEJLSIDE), mocks.loadModel.mock.calls.length]).toEqual(['Ask: Asger, Berta; 1 besiddelser', null, 1]);
  });
  test('en slægt uden præsensliste får den ikke i bjælken, heller ikke hos redaktøren', async () => {
    mocks.currentSession.mockResolvedValue(REDAKTOER);
    await start('/slaegt/ask');
    await waitFor(() => expect(side()).toContain('Asger, Berta'));
    expect(screen.queryByRole('link', { name: 'Præsensliste' })).toBeNull();
  });
  test('redaktøren logger ud: hendes udsnit er væk, og gæstens hentes', async () => {
    mocks.currentSession.mockResolvedValue(REDAKTOER);
    await start('/slaegt/ask');
    await waitFor(() => expect(side()).toContain('Asger, Berta'));
    const gaest = udskudt();
    udsnit = () => gaest.p;
    mocks.currentSession.mockResolvedValue(null);
    await act(async () => { mocks.auth!('SIGNED_OUT', null); });
    await ro();
    expect(side()).toContain('Ask: henter');
    await gaest.loes(udsnitSvar('2'));
    await waitFor(() => expect(side()).toContain('Asger, Berta'));
    expect(udsnitKald()).toEqual(['2', '2']);
  });
  test('slægtslisten kan ikke hentes: Reventlows side vises af hele registret', async () => {
    mocks.slaegter.mockRejectedValue(new Error('net'));
    await start('/slaegt/reventlow');
    await waitFor(() => expect(side()).toContain('Otto'));
    expect([udsnitKald().length, mocks.loadModel.mock.calls.length]).toEqual([0, 1]);
  });
  test('databasen kender ikke funktionen: hele registret', async () => {
    udsnit = () => ({ data: null, error: { code: 'PGRST202', message: 'x' } });
    await start('/slaegt/ask');
    await waitFor(() => expect(side()).toBe('Ask: Asger, Berta; 1 besiddelser'));
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
  });
});

describe('når noget går galt eller skifter', () => {
  test('travl database: fejlside uden det større kald, og »Prøv igen« virker', async () => {
    udsnit = () => TRAVL;
    await start('/slaegt/ask');
    await ro(900);
    await waitFor(() => expect(screen.getByText(FEJLSIDE)).toBeTruthy());
    expect([udsnitKald().length, mocks.loadModel.mock.calls.length]).toEqual([2, 0]);
    udsnit = udsnitSvar;
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    await ro();
    await waitFor(() => expect(side()).toContain('Asger, Berta'));
  });
  test('slægten findes ikke for læseren', async () => {
    udsnit = () => ({ data: null, error: null });
    await start('/slaegt/ask');
    await waitFor(() => expect(screen.getByText('Slægten findes ikke her')).toBeTruthy());
    expect(mocks.loadModel).not.toHaveBeenCalled();
  });
  test('to hurtige skift: kun den sidste slægt vises', async () => {
    const a = udskudt(), b = udskudt();
    udsnit = (id) => (id === '2' ? a.p : b.p);
    await start('/slaegt/ask');
    await gaa('/slaegt/reventlow');
    await a.loes(udsnitSvar('2'));
    await waitFor(() => expect(side()).toContain('Reventlow: henter'));
    await b.loes(udsnitSvar('1'));
    await waitFor(() => expect(side()).toContain('Reventlow: Karen, Otto'));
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
    await waitFor(() => expect(side()).toBe('Ask: Asger, Berta; 1 besiddelser'));
    expect([udsnitKald().length, mocks.loadModel.mock.calls.length]).toEqual([2, 0]);
  });
  test('login efter besøget: også besiddelsernes slægt hentes igen', async () => {
    await start('/slaegt/ask');
    mocks.currentSession.mockResolvedValue(MEDLEM);
    await act(async () => { mocks.auth!('SIGNED_IN', 'u1'); });
    await ro();
    await waitFor(() => expect(side()).toBe('Ask: Asger, Berta; 1 besiddelser'));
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
  // Gemt under kopien 11: vises og fjernes på hovedposten 1, også når kun udsnittet kender de to.
  expect(['1', '2'].map(mocks.feed!.hasBookmark)).toEqual([true, false]);
  act(() => mocks.feed!.onSaveBookmark('1'));
  await ro();
  expect(mocks.fjernet).toContain('11');
});
test('ejertallet siges kun, når udsnittet kender alle ejerne', async () => {
  const gods = (id: string, ejerIds: string[]) => ({ id, navn: `Gods ${id}`, slags: 'gods', ownerCount: ejerIds.length, ejerIds });
  mocks.estates.mockResolvedValue({ estates: [gods('70', ['1', '11', '2']), gods('71', ['2', '3'])], sammenlagt: new Map(), hoererUnder: [], ikkeGods: [] });
  await start('/slaegt/reventlow');
  expect(mocks.feed!.estates!.map((e) => [e.id, e.ownerCount])).toEqual([['70', 2]]); // 11 er 1
  await gaa('/slaegt/ask');
  await waitFor(() => expect(mocks.feed!.estates!.map((e) => [e.id, e.ownerCount])).toEqual([['71', 0]]));
});

describe('fund fra gennemgangen af PR 1034', () => {
  const KORT = '/slaegt/ask/besiddelser?visning=kort', KORTET = 'kort over 2, 3 punkter', MANGLER = /der kan mangle noget/;
  const igen = () => fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
  const slaegterneFejler = (gange: number) => {
    const ellers = mocks.rpc.getMockImplementation()!;
    let n = 0;
    mocks.rpc.mockImplementation(async (fn: string, a: unknown) => (fn === 'public_besiddelse_slaegter' && n++ < gange ? TRAVL : ellers(fn, a)));
  };
  test('besiddelsernes slægt: én fejl mærkes ikke', async () => {
    slaegterneFejler(1);
    await start('/slaegt/ask');
    await ro(600);
    await waitFor(() => expect([side(), screen.queryByText(MANGLER)]).toEqual(['Ask: Asger, Berta; 1 besiddelser', null]));
  });
  test.each([['/slaegt/ask', 'Ask: Asger, Berta; ukendt antal besiddelser', 'Ask: Asger, Berta; 1 besiddelser'], [KORT, 'kort over 2, 2 punkter', KORTET]])(
    'besiddelsernes slægt fejler to gange på %s: det siges, og »Prøv igen« henter dem', async (sti, foer, efter) => {
      slaegterneFejler(2);
      await start(sti);
      await ro(600);
      await waitFor(() => expect(side()).toBe(foer));
      await waitFor(() => expect(screen.getByText(MANGLER)).toBeTruthy());
      igen();
      await ro();
      await waitFor(() => expect([side(), screen.queryByText(MANGLER)]).toEqual([efter, null]));
    });
  test('besiddelsernes slægt fejlede: en anden slægt prøver selv igen, og listen over besiddelser er ikke ramt', async () => {
    slaegterneFejler(2);
    await start('/slaegt/ask');
    await ro(600);
    await gaa('/slaegt/reventlow');
    await waitFor(() => expect(side()).toBe('Reventlow: Karen, Otto; 1 besiddelser'));
    cleanup();
    slaegterneFejler(99);
    await start('/slaegt/ask');
    await ro(600);
    await gaa('/slaegt/ask/besiddelser');
    expect(screen.queryByText(/kunne ikke hentes/)).toBeNull();
    await waitFor(() => expect(screen.getByText('Gods 71')).toBeTruthy());
  });
  test('et login glemmer både fejlen og den forrige læsers sammenlægninger', async () => {
    slaegterneFejler(2);
    mocks.bogmaerker = ['11'];
    await start('/slaegt/reventlow');
    await ro(600);
    await waitFor(() => expect(screen.getByText(MANGLER)).toBeTruthy());
    const ja = udsnitSvar('1');
    udsnit = () => ({ ...ja, data: { ...ja.data, samme_som: [] } }); // for den nye læser er 11 ikke lagt sammen med 1
    mocks.currentSession.mockResolvedValue(MEDLEM);
    await act(async () => { mocks.auth!('SIGNED_IN', 'u1'); });
    await ro(); await ro();
    await waitFor(() => expect([side(), screen.queryByText(MANGLER)]).toEqual(['Reventlow: Karen, Otto, Otto; 1 besiddelser', null]));
    expect(['1', '11'].map(mocks.feed!.hasBookmark)).toEqual([false, true]);
  });
  test('rollen hænger: »Prøv igen« slår den op igen', async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      const vent = (ms: number) => act(async () => { await vi.advanceTimersByTimeAsync(ms); });
      mocks.currentSession.mockReturnValue(new Promise(() => {}));
      window.history.replaceState(null, '', '/slaegt/ask');
      render(<Folgesvend />);
      await vent(10); await vent(10_500);
      const foer = mocks.currentSession.mock.calls.length;
      mocks.currentSession.mockResolvedValue(null);
      await waitFor(() => expect(screen.getByText('Det tager længere end normalt.')).toBeTruthy());
      igen();
      await vent(50); await vent(50);
      expect(mocks.currentSession.mock.calls.length).toBe(foer + 1);
      await waitFor(() => expect(side()).toContain('Asger, Berta'));
    } finally { vi.useRealTimers(); }
  });
  test.each(['/slaegt/ask', KORT])('forkert adgangskode: %s bliver stående bag dialogen', async (sti) => {
    await start(sti);
    await waitFor(() => expect(side()).toMatch(/1 besiddelser|3 punkter$/));
    const foer = side(), nej = udskudt();
    mocks.signIn.mockImplementation(() => nej.p.then(() => { throw new Error('forkert'); }));
    fireEvent.click(screen.getAllByRole('button', { name: /Log ind/ })[0]);
    fireEvent.change(screen.getByLabelText('E-mail'), { target: { value: 'a@example.test' } });
    fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'x' } });
    await act(async () => { fireEvent.submit(screen.getByRole('dialog')); });
    await ro();
    expect(mocks.signIn).toHaveBeenCalledTimes(1);
    expect([foer?.includes('henter'), side()]).toEqual([false, foer]);
    await nej.loes(null);
    await waitFor(() => expect([side(), udsnitKald()]).toEqual([foer, ['2']]));
  });
  test('hele registret lander, mens kortet vises: kortet bliver stående', async () => {
    const m = udskudt();
    mocks.loadModel.mockImplementation(() => m.p);
    await start(KORT);
    await gaa('/min-side');
    await gaa(KORT);
    await waitFor(() => expect(side()).toBe(KORTET));
    await m.loes(fuldModel(ALT));
    await waitFor(() => expect(side()).toBe(KORTET));
    await gaa('/slaegt/reventlow'); // næste slægt bruger det, der er hentet
    await waitFor(() => expect([side(), udsnitKald()]).toEqual(['Reventlow: Karen, Otto; 1 besiddelser', ['2']]));
  });
  test('ufuldstændigt udsnit: det siges, og »Prøv igen« tømmer ikke kortet', async () => {
    mocks.travle.add('source');
    await start(KORT);
    await ro(900);
    await waitFor(() => expect(side()).toBe(KORTET));
    mocks.travle.clear();
    const nyt = udskudt();
    udsnit = () => nyt.p;
    const set: (string | null)[] = [];
    const ser = new MutationObserver(() => set.push(side()));
    ser.observe(document.body, { subtree: true, childList: true, characterData: true });
    await waitFor(() => expect(screen.getByText(MANGLER)).toBeTruthy());
    igen();
    await nyt.loes(udsnitSvar('2'));
    await ro();
    ser.disconnect();
    await waitFor(() => expect([side(), screen.queryByText(MANGLER)]).toEqual([KORTET, null]));
    expect(set.filter((s) => s !== KORTET)).toEqual([]);
  });
});
