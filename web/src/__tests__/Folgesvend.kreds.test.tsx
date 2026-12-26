// @vitest-environment jsdom
// Personsiden på personens kreds (#622 trin 4, opgave 8): planens tabel »Hvornår bruger klienten kredsen?« og kapløbene omkring login, prøvet på hele
// læsersiden. Routeren, bogmærkerne, hentKreds og byggerne er de rigtige; kun databasen, detaljen og sidernes udseende er attrapper. Opdigtede data.
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeAll, beforeEach, describe, expect, test, vi } from 'vitest';
import { kredsSvar, personRaekke, raekker } from '../test/kredsSvar';

type Udsat<T> = { p: Promise<T>; loesNu: (v: T) => void; loes: (v: T) => Promise<void>; afvis: (e: unknown) => Promise<void> };
const mocks = vi.hoisted(() => ({
  loadModel: vi.fn(), rpc: vi.fn(), from: vi.fn(), fetchPersonDetail: vi.fn(), kredsGeo: vi.fn(),
  currentSession: vi.fn(), signIn: vi.fn(), signOut: vi.fn(),
  auth: null as null | ((event: string, userId: string | null) => void),
  bogmaerker: [] as string[], fjernet: [] as string[],
  detaljer: [] as string[], // »person: biografi« for hver tegning med en detalje
}));
vi.mock('../supabase', () => ({ supabase: { rpc: mocks.rpc, from: mocks.from, auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe: () => {} } } }) } } }));
vi.mock('../useSmalSkaerm', () => ({ useSmalSkaerm: () => false }));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/kredsGeo', () => ({ hentKredsGeo: mocks.kredsGeo }));
vi.mock('../data/public', async (importOriginal) => ({ ...await importOriginal<typeof import('../data/public')>(), fetchPersonDetail: mocks.fetchPersonDetail }));
vi.mock('../data/auth', () => ({
  LOGIN_UDFALD: 'LOGIN_UDFALD',
  currentSession: mocks.currentSession, signIn: mocks.signIn, signOut: mocks.signOut, loginFejlTekst: () => 'Login lykkedes ikke.',
  onAuthChange: (f: (event: string, userId: string | null) => void) => { mocks.auth = f; return () => {}; },
}));
vi.mock('../components/PersonSide', () => ({
  PersonSide: (p: {
    model: object & { byId: Record<string, { name: string }>; geo?: { points: unknown[] } }; focusId: string; detail: { bio: string } | null; detailError: string | null;
    onVisPerson: (id: string) => void; erBogmaerket: boolean; onToggleBogmaerke: () => void; loggetInd: boolean;
    geoLoading: boolean; geoFejl: boolean; onBehovGeo: () => void; onProevGeoIgen: () => void; ramme?: boolean; slaegtskabVenter?: boolean;
  }) => (mocks.detaljer.push(...(p.detail ? [`${p.focusId}: ${p.detail.bio}`] : [])), (
    <section data-testid="side" data-grundlag={'persons' in p.model ? 'fuld' : 'kreds'}>
      <h1>{p.model.byId[p.focusId].name}</h1>
      {p.ramme && <p>familien hentes</p>}
      {p.slaegtskabVenter && <p>plads til slægtskab</p>}
      <p>{p.detailError ? 'detaljefejl' : p.detail?.bio ?? 'henter detalje'}</p>
      <p>{p.geoLoading ? 'kort henter' : p.geoFejl ? 'kortfejl' : `kort ${p.model.geo?.points.length ?? 0}`}</p>
      {Object.entries(p.model.byId).filter(([id]) => id !== p.focusId).map(([id, x]) => <button key={id} type="button" onClick={() => p.onVisPerson(id)}>{`til ${x.name}`}</button>)}
      {p.loggetInd && <button type="button" onClick={p.onToggleBogmaerke}>{p.erBogmaerket ? 'Gemt' : 'Gem'}</button>}
      <button type="button" onClick={p.onBehovGeo}>rul til kort</button>
      <button type="button" onClick={p.onProevGeoIgen}>prøv kort igen</button>
    </section>
  )),
}));
vi.mock('../components/TreeView', () => ({ TreeView: ({ model }: { model: object | null }) => <div>{model ? 'Stamtræ med model' : 'Stamtræ henter'}</div> }));
vi.mock('../components/DetailPanel', () => ({
  DetailPanel: (p: { detail: { navneFejl?: boolean } | null; onRetry?: () => void }) => (p.detail?.navneFejl ? <button type="button" onClick={p.onRetry}>prøv panelet igen</button> : null),
}));

import Folgesvend from '../Folgesvend';
import { fuldModel } from '../test/fuldModel';
import { hentAlleSider } from '../test/hentSider';
import { navigate } from '../router';
import { begynd } from '../data/tidligKreds';

// 1 og 2 er gift og har barnet 3; 11 er en post for 1; 9 er uden for familien.
const ALT = raekker({
  personer: [['1', 'Far'], ['2', 'Mor'], ['3', 'Søn'], ['9', 'Fjern'], ['11', 'Far (kopi)']].map(([id, visning_navn]) => personRaekke({ id, visning_navn })),
  familiemedlemmer: [['1', 'partner'], ['2', 'partner'], ['3', 'barn']].map(([person_id, rolle]) => ({ family_id: '50', person_id, rolle, ordinal: 1, konfidens: 'sikker' })),
  samme_som: [{ alias: '11', canonical: '1' }],
});
const MEDLEM = { email: 'm@example.test', role: 'medlem', userId: 'u1' };
const REDAKTOER = { email: 'r@example.test', role: 'redaktion', userId: 'u2' };
const DETALJE = { bio: 'Biografi', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null };
const LANGSOMT = 'Det tager længere end normalt.';
const FEJLSIDE = 'Aarbogen svarer ikke lige nu';
const geo = (antal: number) => ({ geo: { points: Array.from({ length: antal }, (_, id) => ({ id })) }, fejl: false });

function udsat<T = unknown>(): Udsat<T> {
  let ja!: (v: T) => void, nej!: (e: unknown) => void;
  const p = new Promise<T>((r, a) => { ja = r; nej = a; });
  return { p, loesNu: ja, loes: (v) => act(async () => { ja(v); }), afvis: (e) => act(async () => { nej(e); }) };
}
const kredsKald = () => mocks.rpc.mock.calls.filter(([fn]) => fn === 'public_person_kreds').map(([, a]) => (a as { p_person_id: string }).p_person_id);
const tabeller = () => mocks.from.mock.calls.map(([t]) => t as string);
const svarFor = (id: string) => ({ data: kredsSvar(ALT, id), error: null });
const ro = () => act(async () => { await new Promise((r) => setTimeout(r, 15)); });
const start = async (sti: string) => { window.history.replaceState(null, '', sti); const r = render(<Folgesvend />); await ro(); return r; };
const side = () => screen.queryByTestId('side');
const navn = () => side()?.querySelector('h1')?.textContent ?? null;
const grundlag = () => side()?.dataset.grundlag ?? null;
const klik = async (tekst: string) => { fireEvent.click(screen.getByRole('button', { name: tekst })); await ro(); };
const haendelse = (navnet: string, bruger: string | null) => act(async () => { mocks.auth!(navnet, bruger); });
const udfyldLogin = () => {
  fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
  fireEvent.change(screen.getByLabelText('E-mail'), { target: { value: 'x@example.test' } });
  fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'opdigtet' } });
  fireEvent.submit(screen.getByRole('dialog'));
};

let advarsler: string[];
beforeAll(hentAlleSider);
beforeEach(() => {
  vi.resetAllMocks();
  window.localStorage.clear();
  mocks.bogmaerker = [];
  mocks.fjernet = [];
  mocks.detaljer = [];
  mocks.currentSession.mockResolvedValue(null);
  mocks.signOut.mockResolvedValue(undefined);
  mocks.fetchPersonDetail.mockImplementation(async (id: string) => ({ ...DETALJE, bio: `Biografi ${id}` }));
  mocks.loadModel.mockImplementation(async () => fuldModel(ALT));
  mocks.rpc.mockImplementation(async (fn: string, a: { p_person_id: string }) => (fn === 'public_person_kreds' ? svarFor(a.p_person_id) : { data: [], error: null }));
  mocks.from.mockImplementation((t: string) => {
    const q: Record<string, unknown> = {};
    let slet = false;
    for (const m of ['select', 'order', 'in', 'is', 'limit', 'range', 'or']) q[m] = () => q;
    q.upsert = (r: { person_id: string }) => { mocks.bogmaerker.push(r.person_id); return q; };
    q.delete = () => { slet = true; return q; };
    q.eq = (_k: string, id: string) => { if (slet) { mocks.fjernet.push(id); mocks.bogmaerker = mocks.bogmaerker.filter((x) => x !== id); } return q; };
    q.then = (ja: (v: unknown) => unknown, nej: (e: unknown) => unknown) => Promise.resolve({ data: t === 'bookmark' ? mocks.bogmaerker.map((person_id) => ({ person_id })) : [], error: null }).then(ja, nej);
    return q;
  });
  advarsler = [];
  vi.spyOn(console, 'warn').mockImplementation((...a: unknown[]) => { advarsler.push(a.map(String).join(' ')); });
});
afterEach(() => { cleanup(); vi.useRealTimers(); });
// Et tilbagefald til den fulde model ville gøre en test om kredsen grøn uden at prøve den.
const ingenTilbagefald = () => expect(advarsler.filter((a) => a.includes('bruger den fulde model'))).toEqual([]);

describe('tabellen: hvem og hvad', () => {
  test('gæst: kredsen; hverken den fulde model, person-tabellen eller et naboopslag', async () => {
    await start('/person/1');
    expect([navn(), grundlag()]).toEqual(['Far', 'kreds']);
    expect(screen.getByText('Biografi 1')).toBeTruthy();
    expect(kredsKald()).toEqual(['1']);
    expect(mocks.fetchPersonDetail.mock.calls[0].slice(0, 2)).toEqual(['1', ['1', '11']]);
    expect(mocks.loadModel).not.toHaveBeenCalled();
    expect(tabeller()).toEqual([]);
    expect(document.title).toBe('Far · Danmarks Adels Aarbog');
    ingenTilbagefald();
  });

  test('medlem: der ventes på rollen, og så hentes kredsen én gang', async () => {
    const rolle = udsat();
    mocks.currentSession.mockReturnValue(rolle.p);
    await start('/person/1');
    expect(screen.getByText('Henter …')).toBeTruthy();
    expect([kredsKald(), mocks.loadModel.mock.calls]).toEqual([[], []]);
    await rolle.loes(MEDLEM);
    await ro();
    expect([navn(), grundlag(), kredsKald().length]).toEqual(['Far', 'kreds', 1]);
    expect(mocks.loadModel).not.toHaveBeenCalled();
  });

  test('redaktør: fuld model, så snart rollen er kendt; kredsen spørges aldrig', async () => {
    const rolle = udsat();
    mocks.currentSession.mockReturnValue(rolle.p);
    await start('/person/1');
    expect(mocks.loadModel).not.toHaveBeenCalled();
    await rolle.loes(REDAKTOER);
    await ro();
    expect([navn(), grundlag()]).toEqual(['Far', 'fuld']);
    await klik('til Søn');
    expect(navn()).toBe('Søn');
    expect(kredsKald()).toEqual([]);
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
  });

  test('null: »Personen kan ikke vises«, ingen fuld model', async () => {
    await start('/person/404');
    expect(screen.getByText('Personen kan ikke vises')).toBeTruthy();
    expect(kredsKald()).toEqual(['404']);
    expect(mocks.loadModel).not.toHaveBeenCalled();
    ingenTilbagefald();
  });

  test('et id, der ikke er et tal: »Siden findes ikke« som i dag, intet kald', async () => {
    await start('/person/abc');
    expect(screen.getByText('Siden findes ikke')).toBeTruthy();
    expect([kredsKald(), mocks.loadModel.mock.calls]).toEqual([[], []]);
  });

  test.each([
    ['ukendt funktion', { data: null, error: { code: 'PGRST202', message: '' } }],
    ['ukendt version', { data: { ...kredsSvar(ALT, '1')!, version: 2 }, error: null }],
    ['22023', { data: null, error: { code: '22023', message: '' } }],
    ['anden fejl', { data: null, error: { message: 'net' } }],
    ['karantæne', { data: { ...kredsSvar(ALT, '1')!, samme_som: [{ alias: '3', canonical: '1' }] }, error: null }],
  ])('%s: fuld model, og kredsen vises ikke i mellemtiden', async (_n, svar) => {
    const model = udsat();
    mocks.rpc.mockResolvedValue(svar);
    mocks.loadModel.mockReturnValue(model.p);
    await start('/person/1');
    expect(side()).toBeNull();
    expect(screen.getByText('Henter …')).toBeTruthy();
    await model.loes(fuldModel(ALT));
    await ro();
    expect([navn(), grundlag()]).toEqual(['Far', 'fuld']);
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
  });

  test('kopi-link på den fulde model: ?udgave= følger med til hovedposten (#552)', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: { code: 'PGRST202', message: '' } });
    mocks.loadModel.mockResolvedValue({ ...fuldModel(ALT), canonicalIdById: { '11': '1' } });
    await start('/person/11?udgave=7');
    await ro();
    expect(window.location.pathname + window.location.search).toBe('/person/1?udgave=7');
  });

  test('tilbagefaldets model fejler: dens egen fejlside med »Prøv igen«', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: { code: 'PGRST202', message: '' } });
    mocks.loadModel.mockRejectedValueOnce(new Error('net'));
    await start('/person/1');
    expect(screen.getByText(FEJLSIDE)).toBeTruthy();
    await klik('Prøv igen');
    expect([navn(), grundlag()]).toEqual(['Far', 'fuld']);
  });

  test('kredsen er længe om at komme: beskeden, og »Prøv igen« spørger om kredsen, ikke om modellen', async () => {
    vi.useFakeTimers();
    mocks.rpc.mockReturnValueOnce(new Promise(() => {}));
    window.history.replaceState(null, '', '/person/1');
    render(<Folgesvend />);
    await act(async () => { await vi.advanceTimersByTimeAsync(1); }); // rollen er kendt, og kredsen spurgt
    await act(async () => { await vi.advanceTimersByTimeAsync(9_900); });
    expect(screen.queryByText(LANGSOMT)).toBeNull();
    await act(async () => { await vi.advanceTimersByTimeAsync(200); });
    expect(screen.getByText(LANGSOMT)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    await act(async () => { await vi.advanceTimersByTimeAsync(50); });
    expect(navn()).toBe('Far');
    expect(screen.queryByText(LANGSOMT)).toBeNull();
    expect(kredsKald()).toEqual(['1', '1']);
    expect(mocks.loadModel).not.toHaveBeenCalled();
  });
});

describe('tabellen: videre og tilbage', () => {
  test('klik til en person uden for kredsen: »Henter …«, aldrig »kan ikke vises«', async () => {
    await start('/person/1');
    const b = udsat();
    mocks.rpc.mockReturnValueOnce(b.p);
    await act(async () => { navigate('/person/9'); });
    expect(screen.getByText('Henter …')).toBeTruthy();
    expect(screen.queryByText('Personen kan ikke vises')).toBeNull();
    await b.loes(svarFor('9'));
    await ro();
    expect(navn()).toBe('Fjern');
  });

  test('tilbage til en person: den gemte kreds og detalje straks, uden nye kald', async () => {
    await start('/person/1');
    await klik('til Søn');
    expect([navn(), kredsKald()]).toEqual(['Søn', ['1', '3']]);
    await act(async () => { navigate('/person/1'); });
    expect(navn()).toBe('Far');
    expect(screen.getByText('Biografi 1')).toBeTruthy();
    await ro();
    expect(kredsKald()).toEqual(['1', '3']);
    expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(2);
  });

  test('klik til stamtræet henter modellen dér; er den landet først, bruges den på personsiden', async () => {
    const model = udsat();
    mocks.loadModel.mockReturnValue(model.p);
    await start('/person/1');
    await act(async () => { navigate('/slaegt/reventlow/stamtrae'); });
    expect(screen.getByText('Stamtræ henter')).toBeTruthy();
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
    await model.loes(fuldModel(ALT));
    expect(screen.getByText('Stamtræ med model')).toBeTruthy();
    await act(async () => { navigate('/person/3'); });
    expect([navn(), grundlag()]).toEqual(['Søn', 'fuld']);
    expect(kredsKald()).toEqual(['1']);
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
  });

  test('delt link til en kopi: adressen rettes, og der er ét kredskald', async () => {
    await start('/person/11');
    expect(window.location.pathname).toBe('/person/1');
    expect(navn()).toBe('Far');
    expect(kredsKald()).toEqual(['11']);
    ingenTilbagefald();
  });

  test('delt link til en kopi: ?udgave= følger med til hovedposten (#552)', async () => {
    await start('/person/11?udgave=7');
    expect(window.location.pathname + window.location.search).toBe('/person/1?udgave=7');
    expect(mocks.detaljer.at(-1)).toMatch(/^1: /); // »Ret« bygger på sidens focusId: hovedposten
  });

  test('en vist personside noteres i »Senest set« med sit rigtige id', async () => {
    await start('/person/11');
    expect(JSON.parse(window.localStorage.getItem('daa_senest_set') ?? '[]')).toEqual(['1']);
  });
});

describe('tabellen: »Det er mig« er valgt', () => {
  beforeEach(() => { window.localStorage.setItem('daa_me_id', '3'); });
  const maerke = () => screen.queryByRole('link', { name: 'Din plads i slægten' });

  test('modellen hentes først, når siden er vist, og går kun til mærket: siden skifter ikke grundlag', async () => {
    const detalje = udsat();
    mocks.fetchPersonDetail.mockReturnValue(detalje.p);
    await start('/person/1');
    expect(navn()).toBe('Far');
    expect(mocks.loadModel).not.toHaveBeenCalled();
    await detalje.loes(DETALJE);
    await ro();
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
    expect(maerke()).not.toBeNull();
    expect(grundlag()).toBe('kreds');
    await klik('til Søn');
    expect([navn(), grundlag(), kredsKald().length]).toEqual(['Søn', 'fuld', 1]);
  });

  test('baggrundshentningen fejler: ingen fejlside, ingen langsomt-besked, og stamtræet henter igen', async () => {
    mocks.loadModel.mockRejectedValueOnce(new Error('net'));
    await start('/person/1');
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
    expect(navn()).toBe('Far');
    expect(document.title).toBe('Far · Danmarks Adels Aarbog');
    expect([screen.queryByText(FEJLSIDE), screen.queryByText(LANGSOMT), maerke()]).toEqual([null, null, null]);
    await act(async () => { navigate('/slaegt/reventlow/stamtrae'); });
    await ro();
    expect(screen.queryByText(FEJLSIDE)).toBeNull();
    expect(screen.getByText('Stamtræ med model')).toBeTruthy();
    expect(mocks.loadModel).toHaveBeenCalledTimes(2);
  });

  test('en ufuldstændig baggrundsmodel siges ikke på kredsens side, men på stamtræet', async () => {
    mocks.loadModel.mockResolvedValue(fuldModel(ALT, { ufuldstaendig: true }));
    await start('/person/1');
    expect(maerke()).not.toBeNull();
    expect(screen.queryByRole('status')).toBeNull();
    await act(async () => { navigate('/slaegt/reventlow/stamtrae'); });
    expect(screen.getByText(/der kan mangle noget på siden/)).toBeTruthy();
  });

  test('en langsom baggrundsmodel siges ikke på kredsens side', async () => {
    vi.useFakeTimers();
    mocks.loadModel.mockReturnValue(new Promise(() => {}));
    window.history.replaceState(null, '', '/person/1');
    render(<Folgesvend />);
    for (let i = 0; i < 4; i++) await act(async () => { await vi.advanceTimersByTimeAsync(1); }); // rolle, kreds, detalje, model bestilt
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
    await act(async () => { await vi.advanceTimersByTimeAsync(15_000); });
    expect(navn()).toBe('Far');
    expect(screen.queryByText(LANGSOMT)).toBeNull();
  });
});

describe('sessionsskift: intet fra en tidligere læser bliver stående', () => {
  const foerst = { personer: ALT.personer.map((p) => ({ ...p, visning_navn: `${p.visning_navn} (login)` })) };
  const loginSvar = (id: string) => ({ data: kredsSvar({ ...ALT, ...foerst }, id), error: null });
  const somMedlem = async () => {
    mocks.currentSession.mockResolvedValue(MEDLEM);
    mocks.rpc.mockImplementation(async (_f: string, a: { p_person_id: string }) => loginSvar(a.p_person_id));
    mocks.fetchPersonDetail.mockResolvedValue({ ...DETALJE, bio: 'Medlemmets' });
    await start('/person/1');
    expect(navn()).toBe('Far (login)');
    mocks.rpc.mockImplementation(async (_f: string, a: { p_person_id: string }) => svarFor(a.p_person_id));
    mocks.fetchPersonDetail.mockResolvedValue({ ...DETALJE, bio: 'Gæstens' });
  };
  const altErGaestens = () => {
    expect(navn()).toBe('Far');
    expect(screen.getByText('Gæstens')).toBeTruthy();
    expect(screen.queryByText('Medlemmets')).toBeNull();
    expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
  };

  test('log ud: kreds, gemte kredse og detaljer glemmes, før noget nyt hentes', async () => {
    await somMedlem();
    await klik('til Søn (login)');
    expect(navn()).toBe('Søn');
    const nyt = udsat();
    mocks.rpc.mockReturnValueOnce(nyt.p);
    const kald = kredsKald().length;
    await klik('Log ud');
    expect(side()).toBeNull();
    expect(kredsKald()).toHaveLength(kald + 1);
    await nyt.loes(svarFor('3'));
    await act(async () => { navigate('/person/1'); });
    await ro();
    altErGaestens();
  });

  test('logout i en anden fane rydder straks, og et sent svar fra før kasseres', async () => {
    await somMedlem();
    const gammelt = udsat();
    mocks.rpc.mockReturnValueOnce(gammelt.p);
    await act(async () => { navigate('/person/9'); });
    await haendelse('SIGNED_OUT', null);
    await gammelt.loes(loginSvar('9'));
    await ro();
    expect(navn()).toBe('Fjern');
    await act(async () => { navigate('/person/1'); });
    await ro();
    altErGaestens();
  });

  test('redaktørens model er på vej ved logout: lander den bagefter, bruges den heller ikke på næste side', async () => {
    const model = udsat();
    mocks.currentSession.mockResolvedValue(REDAKTOER);
    mocks.loadModel.mockReturnValueOnce(model.p);
    await start('/person/1');
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
    await haendelse('SIGNED_OUT', null);
    await ro();
    expect([navn(), grundlag()]).toEqual(['Far', 'kreds']);
    await model.loes(fuldModel({ ...ALT, ...foerst }));
    await klik('til Søn');
    expect([navn(), grundlag()]).toEqual(['Søn', 'kreds']);
  });

  test('medlemmets biografi er på vej ved logout: lander den efter gæstens, er det stadig gæstens, der står', async () => {
    const medlemmets = udsat();
    mocks.currentSession.mockResolvedValue(MEDLEM);
    mocks.fetchPersonDetail.mockReturnValueOnce(medlemmets.p).mockResolvedValue({ ...DETALJE, bio: 'Gæstens' });
    await start('/person/1');
    expect(screen.getByText('henter detalje')).toBeTruthy();
    await haendelse('SIGNED_OUT', null);
    await ro();
    altErGaestens();
    await medlemmets.loes({ ...DETALJE, bio: 'Medlemmets' });
    await ro();
    altErGaestens();
    expect(mocks.detaljer.filter((d) => d.includes('Medlemmets'))).toEqual([]);
  });

  test('kredsens svar og logout i samme øjeblik, før React har tegnet: medlemmets kreds kommer aldrig frem', async () => {
    const medlemmets = udsat();
    mocks.currentSession.mockResolvedValue(MEDLEM);
    mocks.rpc.mockReturnValueOnce(medlemmets.p);
    await start('/person/1');
    expect([side(), kredsKald()]).toEqual([null, ['1']]);
    // Uden act: ellers tegner React mellem de to, og effektens egen oprydning kasserer svaret først.
    const miljoe = globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean };
    miljoe.IS_REACT_ACT_ENVIRONMENT = false;
    vi.stubGlobal('event', undefined); // et klik fra en tidligere test hænger ved i jsdom, og så tegner React straks
    try {
      medlemmets.loesNu(loginSvar('1'));
      mocks.auth!('SIGNED_OUT', null);
      await new Promise((r) => setTimeout(r, 30));
    } finally { miljoe.IS_REACT_ACT_ENVIRONMENT = true; vi.unstubAllGlobals(); }
    await ro();
    expect([navn(), grundlag(), kredsKald()]).toEqual(['Far', 'kreds', ['1', '1']]);
    expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
  });

  test('logout, mens rollen stadig slås op: ventetiden slutter, og siden hentes som gæst', async () => {
    const rolle = udsat();
    mocks.currentSession.mockReturnValue(rolle.p);
    await start('/person/1');
    expect(kredsKald()).toEqual([]);
    await haendelse('SIGNED_OUT', null);
    await ro();
    expect([navn(), kredsKald().length]).toEqual(['Far', 1]);
    await rolle.loes(REDAKTOER);
    await ro();
    expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
    expect([grundlag(), mocks.loadModel.mock.calls.length]).toEqual(['kreds', 0]);
  });

  test('egen »Log ud«, mens signOut er på vej: intet nyt hentes med det gamle login', async () => {
    await somMedlem();
    const ud = udsat();
    mocks.signOut.mockReturnValue(ud.p);
    const kald = kredsKald().length;
    fireEvent.click(screen.getByRole('button', { name: 'Log ud' }));
    await act(async () => { navigate('/person/9'); });
    await ro();
    expect(kredsKald()).toHaveLength(kald);
    await ud.loes(undefined);
    await ro();
    expect([navn(), kredsKald().length]).toEqual(['Fjern', kald + 1]);
  });

  test('en anden bruger logger ind i en anden fane, mens eget logout er på vej: der ventes stadig på den nye rolle', async () => {
    await somMedlem();
    const ud = udsat(), rolle = udsat();
    mocks.signOut.mockReturnValue(ud.p);
    mocks.currentSession.mockReturnValue(rolle.p);
    const kald = kredsKald().length;
    fireEvent.click(screen.getByRole('button', { name: 'Log ud' }));
    await haendelse('SIGNED_IN', 'u2');
    await ud.loes(undefined);
    await ro();
    expect([side(), kredsKald().length]).toEqual([null, kald]);
    await rolle.loes(REDAKTOER);
    await ro();
    expect([grundlag(), kredsKald().length]).toEqual(['fuld', kald]);
  });

  test('login i en anden fane: der ventes på den nye rolle; en redaktør spørger aldrig om kredsen', async () => {
    await start('/person/1');
    const rolle = udsat();
    mocks.currentSession.mockReturnValue(rolle.p);
    await haendelse('SIGNED_IN', 'u2');
    await ro();
    expect(side()).toBeNull();
    expect([kredsKald(), mocks.loadModel.mock.calls.length]).toEqual([['1'], 0]);
    await rolle.loes(REDAKTOER);
    await ro();
    expect([grundlag(), kredsKald(), mocks.loadModel.mock.calls.length]).toEqual(['fuld', ['1'], 1]);
  });

  test('en anden fane logger ind og ud, før rollen er kendt', async () => {
    await start('/person/1');
    const rolle = udsat();
    mocks.currentSession.mockReturnValueOnce(rolle.p).mockResolvedValue(null);
    await haendelse('SIGNED_IN', 'u2');
    await ro();
    await haendelse('SIGNED_OUT', null);
    await ro();
    expect([navn(), grundlag()]).toEqual(['Far', 'kreds']);
    await rolle.loes(REDAKTOER);
    await ro();
    expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
    expect([grundlag(), mocks.loadModel.mock.calls.length]).toEqual(['kreds', 0]);
  });

  test('et gammelt rolleopslag, der slutter efter et nyere, bestemmer intet', async () => {
    const gammel = udsat(), ny = udsat();
    const laest = (userId: string, rolle: Udsat<unknown>) => (vedLogin: (l: object) => void) => { vedLogin({ userId, token: 'opdigtet' }); return rolle.p; };
    mocks.rpc.mockImplementation((_fn: string, a: { p_person_id: string }) => { const p = Promise.resolve(svarFor(a.p_person_id)); return Object.assign(p, { setHeader: () => p }); });
    mocks.currentSession.mockImplementationOnce(laest('u1', gammel)).mockImplementationOnce(laest('u2', ny));
    await start('/person/1');
    await haendelse('SIGNED_IN', 'u2');
    await ro();
    await gammel.loes(MEDLEM);
    await ro();
    expect([mocks.currentSession.mock.calls.length, navn()]).toEqual([2, null]); // stadig i vente på det nyeste opslag
    await ny.loes(REDAKTOER);
    await ro();
    expect(grundlag()).toBe('fuld');
  });

  test('eget login som redaktør: intet kredskald fra før signIn, til rollen er kendt; så den fulde model', async () => {
    await start('/person/1');
    const login = udsat();
    mocks.signIn.mockReturnValue(login.p);
    udfyldLogin();
    await act(async () => { navigate('/person/9'); });
    await ro();
    expect(kredsKald()).toEqual(['1']);
    await login.loes(REDAKTOER);
    await ro();
    expect([navn(), grundlag(), kredsKald()]).toEqual(['Fjern', 'fuld', ['1']]);
    await act(async () => { navigate('/person/1'); });
    await ro();
    expect([grundlag(), kredsKald()]).toEqual(['fuld', ['1']]);
  });

  test('et svar fra før login, der lander bagefter, kasseres', async () => {
    const foer = udsat(), login = udsat();
    mocks.rpc.mockReturnValueOnce(foer.p);
    await start('/person/1');
    mocks.signIn.mockReturnValue(login.p);
    udfyldLogin();
    await foer.loes(svarFor('1'));
    expect(side()).toBeNull();
    mocks.rpc.mockImplementation(async (_f: string, a: { p_person_id: string }) => loginSvar(a.p_person_id));
    await login.loes(MEDLEM);
    await ro();
    expect([navn(), kredsKald().length]).toEqual(['Far (login)', 2]);
  });

  test('forkert adgangskode: siden bag dialogen bliver stående uden nye kald', async () => {
    await start('/person/1');
    mocks.signIn.mockRejectedValue(new Error('forkert'));
    udfyldLogin();
    await ro();
    expect(screen.getByRole('alert').textContent).toContain('Login lykkedes ikke');
    expect([navn(), kredsKald().length, mocks.fetchPersonDetail.mock.calls.length]).toEqual(['Far', 1, 1]);
    expect(screen.getByText('Biografi 1')).toBeTruthy();
  });

  test('forkert adgangskode, mens rollen stadig slås op: opslaget begynder forfra, og siden venter ikke for evigt', async () => {
    const foerste = udsat();
    mocks.currentSession.mockReturnValueOnce(foerste.p);
    await start('/person/1');
    mocks.signIn.mockRejectedValue(new Error('forkert'));
    udfyldLogin();
    await ro();
    await foerste.loes(REDAKTOER); // forældet: login'et afbrød opslaget
    await ro();
    expect([navn(), grundlag(), kredsKald().length]).toEqual(['Far', 'kreds', 1]);
  });

  test('eget login når ind, men rollen kan ikke hentes: alt fra ventetiden glemmes', async () => {
    await start('/person/1');
    const login = udsat();
    mocks.signIn.mockReturnValue(login.p);
    udfyldLogin();
    await haendelse('SIGNED_IN', 'u2'); // login'et virkede; rolleopslaget fejler bagefter, og signIn logger ud igen
    await haendelse('SIGNED_OUT', null);
    await login.afvis(new Error('ROLLE_UDFALD'));
    await ro();
    expect([navn(), grundlag()]).toEqual(['Far', 'kreds']);
    expect(screen.queryByRole('button', { name: 'Log ud' })).toBeNull();
    expect(kredsKald().length).toBeGreaterThan(1);
  });

  test('rolleopslaget fejler, og »Prøv igen« venter på rollen: medlemmets kreds kommer ikke frem imens', async () => {
    await somMedlem();
    const kald = kredsKald().length;
    mocks.currentSession.mockRejectedValueOnce(new Error('ROLLE_UDFALD'));
    await haendelse('USER_UPDATED', 'u1');
    await ro();
    expect(screen.getByText('Din rolle kunne ikke hentes')).toBeTruthy();
    const rolle = udsat();
    mocks.currentSession.mockReturnValue(rolle.p);
    await klik('Prøv igen');
    expect(side()).toBeNull();
    expect([kredsKald().length, mocks.loadModel.mock.calls.length]).toEqual([kald, 0]);
    await rolle.loes(REDAKTOER);
    await ro();
    expect([navn(), grundlag(), kredsKald().length]).toEqual(['Far', 'fuld', kald]);
  });

  test('rolleopslaget fejler, og læseren logger ud: siden hentes som gæst', async () => {
    await somMedlem();
    mocks.currentSession.mockRejectedValueOnce(new Error('ROLLE_UDFALD'));
    await haendelse('USER_UPDATED', 'u1');
    await ro();
    await klik('Log ud');
    altErGaestens();
  });

  test('samme bruger får en anden rolle: medlemmets kreds afløses af den fulde model', async () => {
    await somMedlem();
    mocks.currentSession.mockResolvedValue({ ...MEDLEM, role: 'redaktion' });
    await haendelse('USER_UPDATED', 'u1');
    await ro();
    expect([navn(), grundlag()]).toEqual(['Far', 'fuld']);
    expect(screen.queryByText('Medlemmets')).toBeNull();
  });
});

describe('ventetiden på rollen: »Henter …« står aldrig uden en udvej', () => {
  const gaa = (ms: number) => act(async () => { await vi.advanceTimersByTimeAsync(ms); });
  const aabn = async () => { window.history.replaceState(null, '', '/person/1'); render(<Folgesvend />); await gaa(50); };
  const videre = async (sti: string) => { await act(async () => { navigate(sti); }); await gaa(50); };
  const proev = async () => { fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' })); await gaa(50); };
  // jsdom kan ikke genindlæse; resten af adressen er den rigtige.
  const genindlaes = () => {
    const reload = vi.fn(), rigtig = window.location;
    vi.stubGlobal('location', new Proxy({}, { get: (_t, k) => (k === 'reload' ? reload : Reflect.get(rigtig, k)) }));
    return reload;
  };
  beforeEach(() => { vi.useFakeTimers(); });
  afterEach(() => { vi.unstubAllGlobals(); });

  test('rolleopslaget svarer aldrig: beskeden efter 10 s, og »Prøv igen« slår rollen op igen', async () => {
    mocks.currentSession.mockReturnValueOnce(new Promise(() => {}));
    await aabn();
    await gaa(9_900);
    expect(screen.queryByText(LANGSOMT)).toBeNull();
    await gaa(100);
    expect(screen.getAllByText(LANGSOMT)).toHaveLength(1);
    expect([kredsKald(), mocks.loadModel.mock.calls.length, mocks.fetchPersonDetail.mock.calls.length]).toEqual([[], 0, 0]);
    const rolle = udsat();
    mocks.currentSession.mockReturnValueOnce(rolle.p);
    await proev();
    expect([screen.queryByText(LANGSOMT), kredsKald()]).toEqual([null, []]); // der ventes stadig på rollen
    await gaa(10_000);
    expect(screen.getByText(LANGSOMT)).toBeTruthy();
    await rolle.loes(MEDLEM);
    await gaa(50);
    expect([navn(), grundlag(), kredsKald(), screen.queryByText(LANGSOMT)]).toEqual(['Far', 'kreds', ['1'], null]);
  });

  test('en ny læser i en anden fane, hvis rolle ikke kan slås op: beskeden, og intet hentes, før rollen er kendt', async () => {
    await aabn();
    mocks.currentSession.mockReturnValueOnce(new Promise(() => {}));
    await haendelse('SIGNED_IN', 'u2');
    await gaa(10_050);
    expect(screen.getByText(LANGSOMT)).toBeTruthy();
    expect([side(), kredsKald(), mocks.loadModel.mock.calls.length]).toEqual([null, ['1'], 0]);
    mocks.currentSession.mockResolvedValue(REDAKTOER);
    await proev();
    expect([grundlag(), kredsKald(), screen.queryByText(LANGSOMT)]).toEqual(['fuld', ['1'], null]);
  });

  test('eget logout hænger: klik videre giver beskeden, og »Prøv igen« genindlæser siden', async () => {
    const reload = genindlaes();
    mocks.currentSession.mockResolvedValue(MEDLEM);
    await aabn();
    mocks.signOut.mockReturnValue(new Promise(() => {}));
    fireEvent.click(screen.getByRole('button', { name: 'Log ud' }));
    await gaa(20_000);
    expect([navn(), screen.queryByText(LANGSOMT)]).toEqual(['Far', null]); // det viste bliver stående
    await videre('/person/9');
    await gaa(10_000);
    expect(screen.getByText(LANGSOMT)).toBeTruthy();
    expect(kredsKald()).toEqual(['1']);
    const opslag = mocks.currentSession.mock.calls.length;
    await proev();
    expect([reload.mock.calls.length, mocks.currentSession.mock.calls.length, kredsKald()]).toEqual([1, opslag, ['1']]);
  });

  test('eget login hænger, og dialogen er lukket: klik videre giver beskeden, og »Prøv igen« genindlæser siden', async () => {
    const reload = genindlaes();
    await aabn();
    mocks.signIn.mockReturnValue(new Promise(() => {}));
    udfyldLogin();
    fireEvent.click(screen.getByRole('button', { name: 'Annullér' }));
    await videre('/person/9');
    await gaa(10_000);
    expect(screen.getByText(LANGSOMT)).toBeTruthy();
    await proev();
    expect([reload.mock.calls.length, kredsKald()]).toEqual([1, ['1']]);
  });
});

test('stamtræets panel: »Prøv igen« ved besiddelserne henter personens oplysninger igen', async () => {
  mocks.fetchPersonDetail.mockResolvedValueOnce({ ...DETALJE, offices: null, estates: null, navneSenere: Promise.resolve({ offices: null, estates: null, navneFejl: true }) });
  await start('/slaegt/reventlow/stamtrae?fokus=1');
  await klik('prøv panelet igen');
  expect(mocks.fetchPersonDetail).toHaveBeenCalledTimes(2);
  expect(screen.queryByRole('button', { name: 'prøv panelet igen' })).toBeNull();
});

describe('kortet på kredsen', () => {
  test.each([['uden', null], ['med', '3']])('%s »mig«: stederne hentes til kredsens egen person, først når kortet nærmer sig', async (_n, mig) => {
    if (mig) window.localStorage.setItem('daa_me_id', mig);
    const modelGeo = vi.fn();
    mocks.loadModel.mockImplementation(async () => fuldModel(ALT, { loadGeo: modelGeo }));
    mocks.kredsGeo.mockImplementation(async (_sb: unknown, _b: unknown, id: string) => geo(Number(id)));
    await start('/person/1');
    expect(mocks.kredsGeo).not.toHaveBeenCalled();
    await klik('rul til kort');
    expect(screen.getByText('kort 1')).toBeTruthy();
    expect(mocks.kredsGeo.mock.calls.map((k) => k[2])).toEqual(['1']);
    expect(modelGeo).not.toHaveBeenCalled();
  });

  test('ønsket, fejlen og ventetiden følger ikke med til den næste person, og stederne huskes', async () => {
    mocks.kredsGeo.mockImplementation(async (_sb: unknown, _b: unknown, id: string) => (id === '1' ? geo(2) : { geo: { points: [] }, fejl: true }));
    await start('/person/1');
    await klik('rul til kort');
    await act(async () => { navigate('/person/3'); });
    await ro();
    expect(screen.getByText('kort 0')).toBeTruthy();
    expect(mocks.kredsGeo).toHaveBeenCalledTimes(1);
    await klik('rul til kort');
    expect(screen.getByText('kortfejl')).toBeTruthy();
    await act(async () => { navigate('/person/1'); });
    expect(screen.getByText('kort 2')).toBeTruthy();
    await ro();
    expect(mocks.kredsGeo).toHaveBeenCalledTimes(2);
  });

  test('fejl og »Prøv igen« på kredsen', async () => {
    mocks.kredsGeo.mockResolvedValueOnce({ geo: { points: [] }, fejl: true }).mockResolvedValueOnce(geo(3));
    await start('/person/1');
    await klik('rul til kort');
    expect(screen.getByText('kortfejl')).toBeTruthy();
    await klik('prøv kort igen');
    expect(screen.getByText('kort 3')).toBeTruthy();
  });

  test('stederne lander, efter læseren er gået videre: de gemmes hos den rigtige person', async () => {
    const sen = udsat();
    mocks.kredsGeo.mockReturnValueOnce(sen.p);
    await start('/person/1');
    await klik('rul til kort');
    expect(screen.getByText('kort henter')).toBeTruthy();
    await act(async () => { navigate('/person/3'); });
    await ro();
    expect(screen.getByText('kort 0')).toBeTruthy();
    await sen.loes(geo(4));
    expect(screen.getByText('kort 0')).toBeTruthy();
    await act(async () => { navigate('/person/1'); });
    expect(screen.getByText('kort 4')).toBeTruthy();
  });
});

describe('bogmærket på kredsen', () => {
  beforeEach(() => { mocks.currentSession.mockResolvedValue(MEDLEM); });

  test('gemt under en kopi: knappen siger »Gemt«, og et tryk fjerner det id, der er gemt', async () => {
    mocks.bogmaerker = ['11'];
    await start('/person/1');
    await klik('Gemt');
    expect(mocks.fjernet).toEqual(['11']);
    expect(screen.getByRole('button', { name: 'Gem' })).toBeTruthy();
  });

  test('den fulde model lander i baggrunden: »Gemt« bliver ikke kortvarigt til »Gem«', async () => {
    window.localStorage.setItem('daa_me_id', '3');
    mocks.bogmaerker = ['11'];
    const model = udsat();
    mocks.loadModel.mockReturnValue(model.p);
    await start('/person/1');
    const set: string[] = [];
    const tjek = () => { const k = screen.queryByRole('button', { name: /^Gemt?$/ }); if (k) set.push(k.textContent!); };
    const o = new MutationObserver(tjek);
    o.observe(document.body, { subtree: true, childList: true, characterData: true });
    tjek();
    await model.loes(fuldModel(ALT));
    await ro();
    o.disconnect();
    expect(screen.getByRole('link', { name: 'Din plads i slægten' })).toBeTruthy();
    expect(new Set(set)).toEqual(new Set(['Gemt']));
  });
});

describe('klik videre, mens den næste kreds er på vej (opgave 9)', () => {
  const ventPaa = () => { const b = udsat(); mocks.rpc.mockReturnValueOnce(b.p); return b; };

  test('far → søn: sønnens navn straks, familien hentes, og siden er den samme, når kredsen lander', async () => {
    await start('/person/1');
    const b = ventPaa();
    await klik('til Søn');
    expect([navn(), window.location.pathname]).toEqual(['Søn', '/person/3']);
    expect(screen.getByText('familien hentes')).toBeTruthy();
    expect(screen.getByText('henter detalje')).toBeTruthy(); // farens detalje når aldrig sønnens side
    expect(screen.queryByRole('button', { name: /^til / })).toBeNull(); // ingen halv familie
    expect(document.title).toBe('Søn · Danmarks Adels Aarbog');
    const h1 = side()!.querySelector('h1');
    await b.loes(svarFor('3'));
    await ro();
    expect(side()!.querySelector('h1')).toBe(h1);
    expect(screen.queryByText('familien hentes')).toBeNull();
    expect(screen.getByRole('button', { name: 'til Far' })).toBeTruthy();
    expect(screen.getByText('Biografi 3')).toBeTruthy();
    expect(mocks.loadModel).not.toHaveBeenCalled();
  });

  const detaljeKald = () => mocks.fetchPersonDetail.mock.calls.map((k) => k[1]);

  test.each(['detaljen', 'kredsen'])('detaljen hentes samtidig med kredsen, én gang; %s lander først', async (foerst) => {
    await start('/person/1');
    const b = ventPaa(), detalje = udsat();
    mocks.fetchPersonDetail.mockReturnValueOnce(detalje.p);
    await klik('til Søn');
    expect([kredsKald(), detaljeKald()]).toEqual([['1', '3'], [['1', '11'], ['3']]]); // begge er på vej
    const land = [() => detalje.loes({ ...DETALJE, bio: 'Sønnens' }), () => b.loes(svarFor('3'))];
    if (foerst === 'kredsen') land.reverse();
    await land[0]();
    expect(screen.getByText('henter detalje')).toBeTruthy(); // rammen viser aldrig en detalje
    await land[1]();
    expect(screen.getByText('Sønnens')).toBeTruthy();
    await ro();
    expect(detaljeKald()).toHaveLength(2);
  });

  test('en person med flere poster: alle kommer med fra start, og kilderne, når bogens nummer mangler', async () => {
    await start('/person/3');
    const b = ventPaa();
    await klik('til Far');
    expect(mocks.fetchPersonDetail.mock.calls.map((k) => k.slice(0, 3))).toEqual([['3', ['3'], true], ['1', ['1', '11'], true]]);
    await b.loes(svarFor('1'));
    await ro();
    expect(screen.getByText('Biografi 1')).toBeTruthy();
    expect(detaljeKald()).toHaveLength(2);
  });

  test.each(['før', 'efter'])('forkert gæt: kredsen har en post mere. Teksten lander %s kredsen, vises aldrig og hentes igen med alle poster', async (hvornaar) => {
    await start('/person/1');
    const b = ventPaa(), detalje = udsat();
    mocks.fetchPersonDetail.mockReturnValueOnce(detalje.p);
    await klik('til Søn');
    const ufuldstaendig = () => detalje.loes({ ...DETALJE, bio: 'Ufuldstændig' });
    if (hvornaar === 'før') await ufuldstaendig();
    const MED_KOPI = raekker({ ...ALT, personer: [...ALT.personer, personRaekke({ id: '33', visning_navn: 'Søn (kopi)' })], samme_som: [{ alias: '33', canonical: '3' }] });
    await b.loes({ data: kredsSvar(MED_KOPI, '3'), error: null });
    if (hvornaar === 'efter') await ufuldstaendig();
    await ro();
    expect(detaljeKald()).toEqual([['1', '11'], ['3'], ['3', '33']]);
    expect(screen.getByText('Biografi 3')).toBeTruthy();
    expect(mocks.detaljer.filter((d) => d.includes('Ufuldstændig'))).toEqual([]);
  });

  test('logout, mens kredsen og detaljen er på vej: begge kasseres, og gæsten får sin egen', async () => {
    mocks.currentSession.mockResolvedValue(MEDLEM);
    await start('/person/1');
    ventPaa();
    const medlemmets = udsat();
    mocks.fetchPersonDetail.mockReturnValueOnce(medlemmets.p);
    await klik('til Søn');
    expect(detaljeKald()).toHaveLength(2);
    mocks.fetchPersonDetail.mockImplementation(async () => ({ ...DETALJE, bio: 'Gæstens' }));
    await haendelse('SIGNED_OUT', null);
    await medlemmets.loes({ ...DETALJE, bio: 'Medlemmets' });
    await ro();
    expect([navn(), detaljeKald().length]).toEqual(['Søn', 3]);
    expect(screen.getByText('Gæstens')).toBeTruthy();
    await klik('til Far');
    await klik('til Søn');
    expect(screen.getByText('Gæstens')).toBeTruthy();
    expect(mocks.detaljer.filter((d) => d.includes('Medlemmets'))).toEqual([]);
  });

  test('eget logout er i gang: hverken kreds eller detalje hentes for den næste', async () => {
    mocks.currentSession.mockResolvedValue(MEDLEM);
    await start('/person/1');
    mocks.signOut.mockReturnValue(new Promise(() => {}));
    fireEvent.click(screen.getByRole('button', { name: 'Log ud' }));
    await klik('til Søn');
    expect([kredsKald().length, detaljeKald().length]).toEqual([1, 1]);
  });

  test('hurtigt A → B → A: A straks igen, og B\'s sene svar rører den ikke', async () => {
    await start('/person/1');
    const b = ventPaa();
    await klik('til Søn');
    await act(async () => { navigate('/person/1'); });
    expect([navn(), screen.queryByText('familien hentes')]).toEqual(['Far', null]);
    await b.loes(svarFor('3'));
    await ro();
    expect([navn(), window.location.pathname, kredsKald()]).toEqual(['Far', '/person/1', ['1', '3']]);
    expect(screen.getByText('Biografi 1')).toBeTruthy();
    expect(document.title).toBe('Far · Danmarks Adels Aarbog');
  });

  test('Tilbage og adresselinjen: ingen tegning har en anden persons detalje', async () => {
    await start('/person/1');
    const b = ventPaa();
    await act(async () => { navigate('/person/3'); });
    expect(navn()).toBe('Søn');
    await b.loes(svarFor('3'));
    await ro();
    await act(async () => { navigate('/person/1'); });
    await ro();
    expect([...new Set(mocks.detaljer)]).toEqual(['1: Biografi 1', '3: Biografi 3']);
  });

  test('bogmærket på rammen er den nye persons, og et tryk gemmer hende', async () => {
    mocks.currentSession.mockResolvedValue(MEDLEM);
    mocks.bogmaerker = ['1'];
    await start('/person/1');
    expect(screen.getByRole('button', { name: 'Gemt' })).toBeTruthy();
    const b = ventPaa();
    await klik('til Søn');
    await klik('Gem');
    expect(mocks.bogmaerker).toEqual(['1', '3']);
    await b.loes(svarFor('3'));
    await ro();
    expect(screen.getByRole('button', { name: 'Gemt' })).toBeTruthy();
  });

  test('den næste kreds kan ikke bruges: »Henter …«, så den fulde model', async () => {
    const model = udsat();
    mocks.loadModel.mockReturnValue(model.p);
    await start('/person/1');
    const b = ventPaa();
    await klik('til Søn');
    await b.loes({ data: null, error: { message: 'net' } });
    expect(side()).toBeNull();
    expect(screen.getByText('Henter …')).toBeTruthy();
    await model.loes(fuldModel(ALT));
    await ro();
    expect([navn(), grundlag()]).toEqual(['Søn', 'fuld']);
  });

  test('logout, mens rammen står: den glemmes', async () => {
    mocks.currentSession.mockResolvedValue(MEDLEM);
    await start('/person/1');
    ventPaa();
    await klik('til Søn');
    ventPaa();
    await haendelse('SIGNED_OUT', null);
    expect(side()).toBeNull();
  });
});

describe('slægtskabslinjens plads (opgave 9)', () => {
  const plads = () => screen.queryByText('plads til slægtskab');

  test('uden »mig«: ingen plads', async () => {
    await start('/person/1');
    expect(plads()).toBeNull();
  });

  test('med »mig«: pladsen holdes fra første tegning, også på rammen, til modellen er landet', async () => {
    window.localStorage.setItem('daa_me_id', '3');
    const model = udsat(), detalje = udsat();
    mocks.loadModel.mockReturnValue(model.p);
    mocks.fetchPersonDetail.mockReturnValueOnce(detalje.p);
    await start('/person/1');
    expect(plads()).not.toBeNull();
    expect(mocks.loadModel).not.toHaveBeenCalled();
    await detalje.loes(DETALJE);
    await ro();
    expect(plads()).not.toBeNull();
    mocks.rpc.mockReturnValueOnce(new Promise(() => {}));
    await klik('til Mor');
    expect(plads()).not.toBeNull();
    await model.loes(fuldModel(ALT));
    await ro();
    expect([navn(), plads()]).toEqual(['Mor', null]);
  });

  test('baggrundshentningen fejler: kun pladsen forsvinder', async () => {
    window.localStorage.setItem('daa_me_id', '3');
    const model = udsat();
    mocks.loadModel.mockReturnValue(model.p);
    await start('/person/1');
    expect(plads()).not.toBeNull();
    await model.afvis(new Error('net'));
    expect([navn(), plads(), screen.queryByText(FEJLSIDE), screen.queryByText(LANGSOMT)]).toEqual(['Far', null, null, null]);
    expect(screen.getByText('Biografi 1')).toBeTruthy();
  });

  test('baggrundshentningen fejler hos to personer: pladsen står heller ikke tom, når læseren går tilbage', async () => {
    window.localStorage.setItem('daa_me_id', '3');
    mocks.loadModel.mockRejectedValue(new Error('net'));
    await start('/person/1');
    expect(plads()).toBeNull();
    await klik('til Mor');
    expect([navn(), plads(), mocks.loadModel.mock.calls.length]).toEqual(['Mor', null, 2]);
    await klik('til Far');
    expect([navn(), plads(), mocks.loadModel.mock.calls.length]).toEqual(['Far', null, 2]);
  });

  test('baggrundshentningen fejlede: hos den næste person holdes pladsen først, når der hentes igen, og så følger linjen', async () => {
    window.localStorage.setItem('daa_me_id', '3');
    const model = udsat(), detalje = udsat();
    mocks.loadModel.mockRejectedValueOnce(new Error('net')).mockReturnValueOnce(model.p);
    await start('/person/1');
    mocks.fetchPersonDetail.mockReturnValueOnce(detalje.p);
    await klik('til Mor');
    expect([navn(), plads(), mocks.loadModel.mock.calls.length]).toEqual(['Mor', null, 1]);
    await detalje.loes(DETALJE); // først nu hentes modellen
    await ro();
    expect([navn(), plads() !== null]).toEqual(['Mor', true]);
    await model.loes(fuldModel(ALT));
    expect([navn(), plads(), screen.queryByRole('link', { name: 'Din plads i slægten' }) !== null]).toEqual(['Mor', null, true]);
  });

  test('baggrundshentningen fejlede før logout: gæsten får pladsen fra første tegning', async () => {
    window.localStorage.setItem('daa_me_id', '3');
    mocks.currentSession.mockResolvedValue(MEDLEM);
    mocks.loadModel.mockRejectedValueOnce(new Error('net'));
    await start('/person/1');
    expect(plads()).toBeNull();
    mocks.fetchPersonDetail.mockReturnValue(new Promise(() => {})); // modellen bestilles først, når teksten er der
    await haendelse('SIGNED_OUT', null);
    await ro();
    expect([navn(), plads() !== null, mocks.loadModel.mock.calls.length]).toEqual(['Far', true, 1]);
  });
});

describe('startfilens tidlige svar (#622 trin 4, opgave 11): en gæsts svar kun til en gæst', () => {
  const TIDLIG = raekker({ personer: [personRaekke({ id: '1', visning_navn: 'Tidlig far' })] });
  // Som i browseren: startfilen spørger, før appen tegnes.
  const medTidligt = async () => {
    window.history.replaceState(null, '', '/person/1');
    const svar = udsat<Response>();
    vi.stubGlobal('fetch', vi.fn((url: string) => (url.endsWith('public_person_kreds') ? svar.p : Promise.resolve(new Response('2')))));
    begynd();
    return { land: () => svar.loes(new Response(JSON.stringify(kredsSvar(TIDLIG, '1')))) };
  };
  afterEach(() => { vi.unstubAllGlobals(); });

  test('gæst: siden vises af det, og appen spørger ikke selv', async () => {
    const t = await medTidligt();
    await t.land();
    await start('/person/1');
    expect([navn(), grundlag(), kredsKald()]).toEqual(['Tidlig far', 'kreds', []]);
    ingenTilbagefald();
  });

  test.each([['medlem', MEDLEM, 'kreds'], ['redaktør', REDAKTOER, 'fuld']] as const)('%s: det når aldrig siden', async (_n, session, ventet) => {
    mocks.currentSession.mockResolvedValue(session);
    const t = await medTidligt();
    await t.land();
    await start('/person/1');
    expect([navn(), grundlag()]).toEqual(['Far', ventet]);
    expect(kredsKald()).toEqual(ventet === 'kreds' ? ['1'] : []);
  });

  test('login, mens gæstens svar er på vej: det kasseres, og medlemmet får sit eget', async () => {
    const t = await medTidligt();
    await start('/person/1');
    expect(kredsKald()).toEqual([]);
    mocks.currentSession.mockResolvedValue(MEDLEM);
    await haendelse('SIGNED_IN', MEDLEM.userId);
    await t.land();
    await ro();
    expect([navn(), grundlag(), kredsKald()]).toEqual(['Far', 'kreds', ['1']]);
  });
});

describe('medlem: personen hentes, mens rollen slås op (#622)', () => {
  type VedLogin = (login: { userId: string; token: string } | null) => void;
  let opslag: { vedLogin: VedLogin; rolle: Udsat<typeof MEDLEM | null> }[];
  let medLogin: [string, string][]; // [person, loginet kaldet blev sendt med]
  beforeEach(() => {
    opslag = [];
    medLogin = [];
    mocks.currentSession.mockImplementation((vedLogin: VedLogin) => { const rolle = udsat<typeof MEDLEM | null>(); opslag.push({ vedLogin, rolle }); return rolle.p; });
    mocks.rpc.mockImplementation((fn: string, a: { p_person_id: string }) => {
      const p = Promise.resolve(fn === 'public_person_kreds' ? svarFor(a.p_person_id) : { data: [], error: null });
      return Object.assign(p, { setHeader: (_n: string, v: string) => { medLogin.push([a.p_person_id, v]); return p; } });
    });
  });
  const laes = (nr: number, userId: string | null) => act(async () => { opslag[nr].vedLogin(userId === null ? null : { userId, token: `opdigtet-${userId}` }); });

  test('svaret venter på rollen, vises så straks, og der er ét kald med loginet fra opslaget', async () => {
    await start('/person/1');
    expect(kredsKald()).toEqual([]);
    await laes(0, 'u1');
    await ro();
    expect([medLogin, navn()]).toEqual([[['1', 'Bearer opdigtet-u1']], null]);
    await opslag[0].rolle.loes(MEDLEM);
    await ro();
    expect([navn(), grundlag(), kredsKald()]).toEqual(['Far', 'kreds', ['1']]);
    ingenTilbagefald();
  });

  test('redaktør: svaret bruges aldrig; siden viser den fulde model fra første tegning', async () => {
    await start('/person/1');
    await laes(0, 'u2');
    await ro();
    expect(navn()).toBeNull();
    await opslag[0].rolle.loes(REDAKTOER);
    await ro();
    expect([navn(), grundlag(), kredsKald()]).toEqual(['Far', 'fuld', ['1']]);
  });

  test('rollen kan ikke slås op: den hentede person vises ikke', async () => {
    await start('/person/1');
    await laes(0, 'u1');
    await opslag[0].rolle.afvis(new Error('ROLLE_UDFALD'));
    await ro();
    expect(navn()).toBeNull();
  });

  test('et svar, siden ikke kan bruge: den fulde model hentes først, når rollen er kendt', async () => {
    mocks.rpc.mockImplementation(() => { const p = Promise.resolve({ data: { version: 99 }, error: null }); return Object.assign(p, { setHeader: () => p }); });
    await start('/person/1');
    await laes(0, 'u1');
    await ro();
    expect(mocks.loadModel).not.toHaveBeenCalled();
    await opslag[0].rolle.loes(MEDLEM);
    await ro();
    expect([navn(), grundlag()]).toEqual(['Far', 'fuld']);
  });

  test.each(['TOKEN_REFRESHED', 'SIGNED_IN'])('%s for samme bruger, før loginet er læst og mens rollen slås op: ét opslag og ét personkald', async (event) => {
    await start('/person/1');
    await haendelse(event, 'u1');
    await laes(0, 'u1');
    await haendelse(event, 'u1');
    await ro();
    await opslag[0].rolle.loes(MEDLEM);
    await ro();
    expect([opslag.length, navn(), kredsKald()]).toEqual([1, 'Far', ['1']]);
  });

  test('en anden bruger logger ind, mens det gamle login læses: opslaget begynder forfra, og kun den nyes person hentes', async () => {
    await start('/person/1');
    await haendelse('SIGNED_IN', 'u9');
    await laes(0, 'u1');
    expect([opslag.length, medLogin]).toEqual([2, []]);
    await opslag[0].rolle.loes(MEDLEM);
    expect(navn()).toBeNull();
    await laes(1, 'u9');
    await opslag[1].rolle.loes({ ...MEDLEM, userId: 'u9' });
    await ro();
    expect([navn(), medLogin]).toEqual(['Far', [['1', 'Bearer opdigtet-u9']]]);
  });

  test.each<[string, string, string | null]>([['en anden bruger logger ind', 'SIGNED_IN', 'u9'], ['logout i en anden fane', 'SIGNED_OUT', null]])(
    '%s, mens rollen slås op: det hentede bruges ikke', async (_navn, event, hvem) => {
      const ANDRE = raekker({ personer: [personRaekke({ id: '1', visning_navn: 'Kun for u1' })] });
      const almindelig = mocks.rpc.getMockImplementation()!;
      mocks.rpc.mockImplementationOnce(() => { const p = Promise.resolve({ data: kredsSvar(ANDRE, '1'), error: null }); return Object.assign(p, { setHeader: () => p }); });
      await start('/person/1');
      await laes(0, 'u1');
      mocks.rpc.mockImplementation(almindelig);
      await haendelse(event, hvem);
      await ro();
      await opslag[0].rolle.loes(MEDLEM);
      if (hvem) { await laes(1, hvem); await opslag[1].rolle.loes({ ...MEDLEM, userId: hvem }); }
      await ro();
      expect([navn(), kredsKald().length]).toEqual(['Far', 2]);
      expect(document.body.textContent).not.toContain('Kun for u1');
    });

  test('læseren går videre, før rollen er kendt: den nye person hentes for sig, og det første svar bruges ikke', async () => {
    await start('/person/1');
    await laes(0, 'u1');
    await act(async () => { navigate('/person/9'); });
    await opslag[0].rolle.loes(MEDLEM);
    await ro();
    expect([navn(), kredsKald()]).toEqual(['Fjern', ['1', '9']]);
  });

  test('USER_UPDATED på en vist side henter ikke personen igen', async () => {
    await start('/person/1');
    await laes(0, 'u1');
    await opslag[0].rolle.loes(MEDLEM);
    await ro();
    await haendelse('USER_UPDATED', 'u1');
    await ro();
    await laes(1, 'u1');
    await opslag[1].rolle.loes(MEDLEM);
    await ro();
    expect([navn(), kredsKald()]).toEqual(['Far', ['1']]);
  });

  test('loginet er først læst, efter hun loggede ud i en anden fane: intet hentes med det', async () => {
    await start('/person/1');
    await haendelse('SIGNED_OUT', null);
    await ro();
    await laes(0, 'u1');
    await ro();
    expect([medLogin, navn(), kredsKald()]).toEqual([[], 'Far', ['1']]);
  });
});
