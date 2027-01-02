// @vitest-environment jsdom
// Stamtræet begynder med slægtens udsnit og får hele registret bagefter (#622 punkt 1b, trin 2). Data er databasens egne svar på opdigtede personer
// (tests/fixtures/udsnit-622.json); familierne er beskrevet i tests/sql/fixtures/udsnit-622-data.sql. 1 er gift med 2, hvis far 3 er af en anden slægt.
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeAll, beforeEach, describe, expect, test, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  rpc: vi.fn(), currentSession: vi.fn(), loadModel: vi.fn(), slaegter: vi.fn(), detalje: vi.fn(), bogmaerker: [] as string[], tabeller: {} as Record<string, unknown[]>,
  glemSlaegter: [] as ((event: string, s: null) => void)[], // slægtslisten huskes i modulet, til læseren logger ud
  auth: null as null | ((event: string, userId: string | null) => void),
}));
vi.mock('../supabase', () => ({ supabase: {
  auth: { onAuthStateChange: (f: (event: string, s: null) => void) => { mocks.glemSlaegter.push(f); return { data: { subscription: { unsubscribe: () => {} } } }; } },
  rpc: mocks.rpc,
  from: (t: string) => {
    const q: Record<string, unknown> = {};
    const svar = async () => ({ data: t === 'bookmark' ? mocks.bogmaerker.map((person_id) => ({ person_id })) : mocks.tabeller[t] ?? [], error: null });
    for (const m of ['select', 'order', 'in', 'is', 'not', 'limit', 'or', 'eq', 'delete']) q[m] = () => q;
    q.range = svar;
    q.then = (ja: never, nej: never) => svar().then(ja, nej);
    return q;
  },
} }));
vi.mock('../useSmalSkaerm', () => ({ useSmalSkaerm: () => false }));
vi.mock('../data/useKreds', async (original) => ({ ...await original<typeof import('../data/useKreds')>(), LANGSOMT_MS: 400 }));
vi.mock('../data/model', async (original) => ({ ...await original<typeof import('../data/model')>(), loadModel: mocks.loadModel }));
vi.mock('../data/slaegtRaekker', () => ({ hentSlaegtRaekker: mocks.slaegter, glemSlaegtRaekker: () => {} }));
vi.mock('../data/public', async (original) => ({ ...await original<typeof import('../data/public')>(), fetchPersonDetail: mocks.detalje, fetchEstates: () => new Promise(() => {}), fetchAbout: () => new Promise(() => {}) }));
vi.mock('../data/auth', () => ({
  LOGIN_UDFALD: 'LOGIN_UDFALD', currentSession: mocks.currentSession, signIn: vi.fn(), signOut: vi.fn(), loginFejlTekst: () => '',
  onAuthChange: (f: (event: string, userId: string | null) => void) => { mocks.auth = f; return () => {}; },
}));
vi.mock('../components/AboutView', () => ({ AboutView: () => <section>Slægtens side</section> }));

import Folgesvend from '../Folgesvend';
import { EMPTY_GEO, coordinateRowToExtId, evidensRaekker } from '@daa/core';
import { bygModel } from '../data/bygModel';
import { hentAlleSider } from '../test/hentSider';
import { navigate } from '../router';
import { gemSenestSet, laesSenestSet } from '../data/traeFokusLager';

type Fil = { slaegter: { id: number; slug: string }[]; fuld: Record<string, never>; opslag: Record<string, number | null>; svar: Record<string, unknown>[] };
const laes = (navn: string) => JSON.parse(readFileSync(resolve(import.meta.dirname, '../../../tests/fixtures', navn), 'utf8')) as Fil;
const GAEST = laes('udsnit-622.json'), RED = laes('udsnit-622-redaktoer.json');
const hent = (p: Record<string, unknown>, kilde: Record<string, unknown>): Record<string, unknown> => Object.fromEntries(Object.entries(p).map(([k, v]) =>
  [k, Array.isArray(v) ? v.map((i) => (kilde[k] as unknown[])[i]) : hent(v as never, kilde[k] as never)]));
const udsnitSvar = (fil: Fil, id: string) => {
  const nr = fil.opslag[`slægt ${id}`];
  if (nr == null) return { data: null, error: null };
  const { slaegter, kant, ...p } = fil.svar[nr];
  return { data: { version: 1, slaegter, kant, ...hent(p, fil.fuld) }, error: null };
};
const helModel = (fil: Fil) => {
  const r = fil.fuld as never as Record<string, never> & { koordinater: never[]; foraeldre_ukendt: Record<string, never> }, u = r.foraeldre_ukendt;
  return { ...bygModel({
    persons: r.personer, members: r.familiemedlemmer, extIds: r.koordinater.map(coordinateRowToExtId), lineageRows: r.linjer, schemes: r.skemaer, schemeEntries: r.skemaindgange,
    schemeMappings: r.skemalinjer, sources: r.kilder, ...evidensRaekker(r as never), udenLinje: r.slaegter_uden_linje,
    foraeldreUkendt: { facts: u.fakta, conclusions: u.konklusioner, assertions: u.paastande, citations: u.henvisninger },
  }, { collapse: true }).model, geo: EMPTY_GEO, loadGeo: () => new Promise(() => {}) };
};
const LISTE = (fil: Fil) => fil.slaegter.map((s) => ({ ...s, sorteringsnavn: s.slug, slug: s.id === 1 ? 'reventlow' : s.slug }));
const REDAKTOER = { email: 'r@example.test', role: 'redaktion', userId: 'u2' }, MEDLEM = { email: 'm@example.test', role: 'medlem', userId: 'u1' };

const ro = (ms = 15) => act(async () => { await new Promise((r) => setTimeout(r, ms)); });
const udskudt = () => { let loes!: (v: unknown) => void, afvis!: (e: unknown) => void; const p = new Promise((r, n) => { loes = r; afvis = n; });
  return { p, loes: async (v: unknown) => { await act(async () => { loes(v); }); await ro(); }, afvis: async () => { await act(async () => { afvis(new Error('opdigtet')); }); await ro(); } }; };
let resten: ReturnType<typeof udskudt>, fil: Fil;
const landResten = () => resten.loes(helModel(fil));
const start = async (sti: string) => { window.history.replaceState(null, '', sti); render(<Folgesvend />); await ro(); await ro(); };
const A = '/slaegt/aftensol/stamtrae', N = (n: number) => String(920000 + n);
const adresse = () => window.location.pathname + window.location.search;
const traeet = () => screen.getByRole('group', { name: /^Stamtræet\./ });
const harTrae = () => screen.queryByRole('group', { name: /^Stamtræet\./ }) !== null;
const kortene = () => [...traeet().querySelectorAll<HTMLElement>('[data-noegle]')].map((k) => k.dataset.noegle!);
const kort = (noegle: string) => traeet().querySelector<HTMLElement>(`[data-noegle="${noegle}"]`)!;
const tryk = async (noegle: string) => { fireEvent.click(within(kort(noegle)).getByRole('link')); await ro(); };
const valgt = () => navn(Number(traeet().querySelector('.st-k.valgt a[href^="/person/"]')!.getAttribute('href')!.split('/')[2]) - 920000); // kortets link går til personens side
const navn = (n: number) => { const p = (fil.fuld.personer as unknown as { id: number; visning_navn: string; visning_fuldt_navn: string }[]).find((x) => x.id === 920000 + n)!; return p.visning_fuldt_navn || p.visning_navn; };
const udsnitKald = () => mocks.rpc.mock.calls.filter(([f]) => f === 'public_slaegt_udsnit').length;
const klik = async (n: string | RegExp) => { fireEvent.click(screen.getByRole('button', { name: n })); await ro(); };

beforeAll(async () => { await hentAlleSider(); await import('../data/udsnit'); });
beforeEach(() => {
  vi.resetAllMocks();
  mocks.glemSlaegter.forEach((f) => f('SIGNED_OUT', null));
  window.localStorage.clear();
  mocks.bogmaerker = [];
  brug(GAEST);
  mocks.currentSession.mockResolvedValue(null);
  mocks.detalje.mockImplementation(async () => ({ bio: '', facts: [], offices: [], estates: [], media: [], sources: [] }));
  resten = udskudt();
  mocks.loadModel.mockImplementation(() => resten.p);
  vi.spyOn(console, 'warn').mockImplementation(() => {});
});
afterEach(cleanup);
function brug(f: Fil) {
  fil = f;
  const r = f.fuld as Record<string, unknown[]>;
  mocks.tabeller = { lineage: r.linjer, lineage_scheme: r.skemaer, lineage_scheme_entry: r.skemaindgange, lineage_scheme_entry_lineage: r.skemalinjer, source: r.kilder };
  mocks.slaegter.mockResolvedValue(LISTE(f));
  mocks.rpc.mockImplementation(async (fn: string, a: Record<string, string>) => (fn === 'public_slaegt_udsnit' ? udsnitSvar(f, String(a.p_slaegt_id)) : { data: [], error: null }));
}

describe('træet vises af slægtens udsnit, og resten hentes bagefter', () => {
  test.each([['gæst', null, GAEST, 'aftensol'], ['medlem', MEDLEM, GAEST, 'aftensol'], ['redaktør', REDAKTOER, RED, 'aftensol'], ['redaktør, slægt der ikke er udgivet', REDAKTOER, RED, 'cikorie']] as const)('%s', async (_, session, f, slug) => {
    brug(f);
    mocks.currentSession.mockResolvedValue(session);
    const biografi = udskudt();
    mocks.detalje.mockImplementation(() => biografi.p);
    await start(`/slaegt/${slug}/stamtrae`);
    await waitFor(() => expect(harTrae()).toBe(true));
    expect([udsnitKald(), mocks.loadModel.mock.calls.length]).toEqual([1, 0]); // panelets biografi først
    await biografi.loes({ bio: '', facts: [], offices: [], estates: [], media: [], sources: [] });
    await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(1));
    const foer = kortene(), hvem = valgt();
    await landResten();
    expect(kortene()).toEqual(expect.arrayContaining(foer));
    expect([valgt(), udsnitKald(), mocks.loadModel.mock.calls.length]).toEqual([hvem, 1, 1]);
    expect(mocks.rpc.mock.calls.some(([fn]) => fn === 'public_besiddelse_slaegter')).toBe(false);
  });
  test('et antal, der ikke kendes endnu, kommer frem bagefter', async () => {
    await start(`${A}?fokus=${N(2)}`);
    await waitFor(() => expect(harTrae()).toBe(true));
    const far = `0^${N(3)}^${N(8)}`;
    expect(within(kort(far)).queryByRole('button', { name: /søskende/ })).toBeNull();
    await landResten();
    expect(within(kort(far)).getByRole('button', { name: /1 søskende/ })).toBeTruthy();
  });
  test('skiftet flytter intet: udfoldning, udsnit, valg, Tilbage og panel bliver', async () => {
    await start(`${A}?fokus=${N(1)}`);
    await waitFor(() => expect(harTrae()).toBe(true));
    await klik('Slægt');
    await tryk('0+0'); // konen er af slægten gennem ægteskabet
    await klik('Sæt i midten');
    fireEvent.click(within(traeet()).getAllByRole('button', { name: /børn|barn|søskende/i })[0]); await ro();
    await klik('Zoom ind');
    const pladser = () => Object.fromEntries([...traeet().querySelectorAll<HTMLElement>('[data-noegle]')].map((k) => [k.dataset.noegle!, `${k.style.left} ${k.style.top}`]));
    const stod = pladser();
    const foer = { kort: kortene(), hvem: valgt(), sti: adresse(), flade: traeet().querySelector<HTMLElement>('.st-lag')!.style.transform }, detaljer = mocks.detalje.mock.calls.length;
    await landResten();
    expect(kortene()).toEqual(expect.arrayContaining(foer.kort));
    expect(pladser()).toMatchObject(stod);
    expect({ hvem: valgt(), sti: adresse(), flade: traeet().querySelector<HTMLElement>('.st-lag')!.style.transform }).toEqual({ hvem: foer.hvem, sti: foer.sti, flade: foer.flade });
    expect(mocks.detalje.mock.calls.length).toBe(detaljer);
    for (let n = 0; n < 3; n++) await klik('‹ Tilbage');
    expect([valgt(), screen.queryByRole('button', { name: '‹ Tilbage' })]).toEqual([navn(1), null]);
  });
  test('redaktøren: panelet hentes ikke igen, selv om der er gået længe', async () => {
    brug(RED);
    mocks.currentSession.mockResolvedValue(REDAKTOER);
    await start(`${A}?fokus=${N(1)}`);
    await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(1));
    const foer = mocks.detalje.mock.calls.length, nu = Date.now();
    const ur = vi.spyOn(Date, 'now').mockReturnValue(nu + 20_000);
    await landResten();
    ur.mockRestore();
    expect(mocks.detalje.mock.calls.length).toBe(foer);
  });
  test('uden person i adressen: samme startperson før og efter, også når læseren selv er af en anden slægt', async () => {
    const her = new Set((udsnitSvar(GAEST, '920101').data as unknown as { personer: { id: number }[] }).personer.map((p) => p.id));
    window.localStorage.setItem('daa_me_id', String((GAEST.fuld.personer as unknown as { id: number }[]).find((p) => p.id > 920000 && !her.has(p.id))!.id));
    await start(A);
    await waitFor(() => expect(harTrae()).toBe(true));
    const foer = valgt();
    await landResten();
    expect([valgt(), adresse()]).toEqual([foer, A]);
  });
  test('er læseren nær familie fra en anden slægt, begynder træet hos hende, når resten er der', async () => {
    window.localStorage.setItem('daa_me_id', N(24)); // far til en i slægten
    await start(A);
    expect([harTrae(), mocks.loadModel.mock.calls.length]).toEqual([false, 1]);
    await landResten();
    await waitFor(() => expect(valgt()).toBe(navn(24)));
  });
  test('træets søgning og linjer giver de samme fund før og efter', async () => {
    await start(A);
    await waitFor(() => expect(harTrae()).toBe(true));
    await klik(/^Viser/);
    await klik('Gennemse hele slægten');
    const fund = () => [...document.querySelectorAll('main a[href*="/person/"], main a[href*="fokus="]')].map((a) => `${a.getAttribute('href')} ${a.textContent}`);
    const knapper = () => within(screen.getByRole('group', { name: 'Vis' })).getAllByRole('button').map((b) => b.textContent);
    const foer = [fund(), knapper()];
    expect([foer[0].length, foer[1].length].every((n) => n > 1)).toBe(true);
    await landResten();
    expect([fund(), knapper()]).toEqual(foer);
  });
  test('»Senest set« fra en anden slægt kommer frem, når resten er der, og det gemte røres ikke', async () => {
    const her = new Set((udsnitSvar(GAEST, '920101').data as unknown as { personer: { id: number }[] }).personer.map((p) => p.id));
    const fremmed = (GAEST.fuld.personer as unknown as { id: number; visning_navn: string; visning_fuldt_navn: string }[]).find((p) => p.id > 920000 && !her.has(p.id))!;
    gemSenestSet([N(1), String(fremmed.id)]);
    await start(A);
    await waitFor(() => expect(harTrae()).toBe(true));
    const vist = () => within(screen.getByRole('dialog', { name: 'Start fra' })).queryByRole('button', { name: fremmed.visning_fuldt_navn || fremmed.visning_navn }) !== null;
    await klik(/^Viser/);
    expect([vist(), laesSenestSet().includes(String(fremmed.id))]).toEqual([false, true]);
    await landResten();
    expect(vist()).toBe(true);
  });
  test('kan databasen ikke give et udsnit, hentes hele registret én gang', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: { code: 'PGRST202', message: 'x' } });
    await start(A);
    await landResten();
    await waitFor(() => expect(harTrae()).toBe(true));
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
  });
  test('bogmærkerne i træets søgning bliver stående', async () => {
    mocks.currentSession.mockResolvedValue(MEDLEM);
    mocks.bogmaerker = [N(1)];
    await start(A);
    await waitFor(() => expect(harTrae()).toBe(true));
    await klik(/^Viser/);
    await klik('Gennemse hele slægten');
    await klik(/^Bogmærker$/);
    const fund = () => screen.queryAllByRole('link', { name: new RegExp(navn(1)) }).length;
    expect(fund()).toBeGreaterThan(0);
    const tomt: number[] = [], vagt = new MutationObserver(() => { if (!fund()) tomt.push(1); });
    vagt.observe(document.body, { childList: true, subtree: true });
    await landResten();
    vagt.disconnect();
    expect([fund() > 0, tomt.length]).toEqual([true, 0]);
  });
});

describe('det, der venter på resten', () => {
  const HENTER = 'Henter resten af stamtræet …';
  const aabn = async (n = 2) => { await start(`${A}?fokus=${N(n)}`); await waitFor(() => expect(harTrae()).toBe(true)); };
  test('en person fra en anden slægt vælges først, når resten er der', async () => {
    await aabn();
    const sti = adresse(), set = window.localStorage.length;
    await tryk(`0^${N(3)}`);
    expect([valgt(), adresse(), window.localStorage.length]).toEqual([navn(2), sti, set]);
    expect(screen.getByText(HENTER)).toBeTruthy();
    await landResten();
    expect([valgt(), screen.queryByText(HENTER)]).toEqual([navn(3), null]);
    expect(adresse()).toContain(`fokus=${N(3)}`);
    expect(kort('0').textContent).toContain(navn(2)); // kun valgt; midten står
  });
  test('Fortryd, et nyt valg og en ny side glemmer det', async () => {
    await aabn();
    await tryk(`0^${N(3)}`);
    await klik('Fortryd');
    expect(screen.queryByText(HENTER)).toBeNull();
    await tryk(`0^${N(3)}`);
    await tryk('0+0');
    expect([valgt(), screen.queryByText(HENTER)]).toEqual([navn(1), null]);
    await tryk(`0^${N(3)}`);
    act(() => navigate('/slaegt/aftensol')); await ro();
    act(() => navigate(`${A}?fokus=${N(2)}`)); await ro();
    await landResten();
    expect(valgt()).toBe(navn(2));
  });
  test('login glemmer det, og den tidligere læsers svar bruges ikke', async () => {
    await aabn();
    await tryk(`0^${N(3)}`);
    const gammel = resten;
    resten = udskudt();
    mocks.currentSession.mockResolvedValue(MEDLEM);
    await act(async () => { mocks.auth!('SIGNED_IN', 'u1'); });
    await ro(); await ro();
    const falsk = structuredClone(GAEST), gift = (falsk.fuld.personer as unknown as { id: number; visning_navn: string; visning_fuldt_navn: string }[]).find((p) => p.id === 920001)!;
    gift.visning_navn = gift.visning_fuldt_navn = 'Den forrige læsers';
    await gammel.loes(helModel(falsk));
    await waitFor(() => expect(harTrae()).toBe(true));
    expect([valgt(), udsnitKald(), document.body.textContent!.includes('Den forrige læsers')]).toEqual([navn(2), 2, false]);
    await landResten();
    expect(valgt()).toBe(navn(2));
  });
  test('»I familie?« svarer først af hele registret', async () => {
    await aabn();
    await klik('I familie?');
    await tryk('0+0');
    expect([screen.getByText(HENTER) !== null, screen.queryByText(/ingen kendt|ikke i familie|ingen forbindelse/i)]).toEqual([true, null]);
    await landResten();
    expect(screen.getByRole('link', { name: 'Se hele svaret' })).toBeTruthy();
  });
  test('»I familie?« med læseren selv, der er af en anden slægt', async () => {
    window.localStorage.setItem('daa_me_id', N(12)); // 3's søster
    await aabn();
    await klik('I familie?');
    expect(screen.getByText(HENTER)).toBeTruthy();
    await landResten();
    expect(screen.getByRole('link', { name: 'Se hele svaret' }).getAttribute('href')).toContain(N(12));
  });
  test('Aarbogens kolonner venter og er derefter som ellers', async () => {
    await aabn();
    await klik('Aarbogen');
    expect(screen.getAllByText('Henter…').length).toBeGreaterThan(0);
    await landResten();
    expect(screen.queryByText('Henter…')).toBeNull();
    expect(screen.getAllByText(navn(2)).length).toBeGreaterThan(0);
    // Hun er gift ind i slægten: faderen står i hendes egen slægts træ (#792).
    expect(screen.queryByText(navn(3))).toBeNull();
    fireEvent.click(screen.getByRole('link', { name: 'Hendes slægt: Birkeskov ›' }));
    await waitFor(() => expect(adresse()).toBe(`/slaegt/birkeskov/stamtrae?fokus=${N(2)}`));
    expect((await screen.findAllByText(navn(3))).length).toBeGreaterThan(0);
  });
  test('en adresse til en på kanten: adressen røres ikke, og træet kommer af hele registret', async () => {
    await start(`${A}?fokus=${N(8)}`);
    expect([harTrae(), adresse(), mocks.loadModel.mock.calls.length]).toEqual([false, `${A}?fokus=${N(8)}`, 1]);
    await landResten();
    await waitFor(() => expect(valgt()).toBe(navn(8)));
  });
  test('en adresse til en, ingen kender: først når hele registret siger det, bruges startpersonen', async () => {
    await start(`${A}?fokus=999`);
    expect(adresse()).toBe(`${A}?fokus=999`);
    await landResten();
    await waitFor(() => expect([harTrae(), adresse()]).toEqual([true, A]));
  });
  test('kan resten ikke hentes, siges intet, før læseren beder om den; »Prøv igen« gør det færdigt', async () => {
    await aabn();
    await resten.afvis();
    expect([harTrae(), screen.queryByRole('button', { name: 'Prøv igen' }), mocks.loadModel.mock.calls.length]).toEqual([true, null, 1]);
    await tryk('0+0'); // et almindeligt valg henter ikke igen
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
    resten = udskudt();
    await tryk(`0^${N(3)}`);
    expect(mocks.loadModel).toHaveBeenCalledTimes(2);
    await resten.afvis();
    resten = udskudt();
    await klik('Prøv igen');
    await landResten();
    expect(valgt()).toBe(navn(3));
  });
  test('»Skift« til en, udsnittet ikke kender helt: midten skifter, når resten er der', async () => {
    window.localStorage.setItem('daa_me_id', N(24)); // nær familie fra en anden slægt
    await aabn();
    await klik('Til dig');
    expect([valgt(), screen.queryByText(HENTER) !== null]).toEqual([navn(2), true]);
    await landResten();
    await waitFor(() => expect(kort('0').textContent).toContain(navn(24)));
  });
  test('browserens Tilbage glemmer det', async () => {
    await aabn(1);
    act(() => navigate(`${A}?fokus=${N(2)}`)); await ro();
    await tryk(`0^${N(3)}`);
    await act(async () => { window.history.back(); await new Promise((r) => setTimeout(r, 60)); });
    expect([valgt(), screen.queryByText(HENTER)]).toEqual([navn(1), null]);
    await landResten();
    expect([valgt(), adresse()]).toEqual([navn(1), `${A}?fokus=${N(1)}`]);
  });
  test('træets »‹ Tilbage« glemmer det', async () => {
    await aabn(1);
    await tryk('0+0');
    await klik('Sæt i midten');
    await tryk(`0^${N(3)}`);
    await klik('‹ Tilbage');
    const hvem = valgt();
    await landResten();
    expect(valgt()).toBe(hvem);
  });
  test('»Fortryd valget« glemmer også svaret på »I familie?«', async () => {
    await aabn();
    await klik('I familie?');
    await tryk('0+0');
    await klik('Fortryd valget');
    expect(screen.queryByText(HENTER)).toBeNull();
    await landResten();
    expect([valgt(), screen.queryByRole('link', { name: 'Se hele svaret' })]).toEqual([navn(2), null]);
  });
  test('Aarbogen henter resten, også når biografien hænger', async () => {
    mocks.detalje.mockImplementation(() => new Promise(() => {}));
    await aabn();
    expect(mocks.loadModel).not.toHaveBeenCalled();
    await klik('Aarbogen');
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
  });
  test.each([['Aarbogen', () => klik('Aarbogen')], ['et valg', () => tryk(`0^${N(3)}`)]] as const)('hænger hentningen, mens %s venter, kan der prøves igen', async (_, goer) => {
    await aabn();
    await goer();
    expect(screen.queryByRole('button', { name: 'Prøv igen' })).toBeNull();
    await ro(500);
    const haengt = resten; resten = udskudt();
    await klik('Prøv igen');
    expect(mocks.loadModel).toHaveBeenCalledTimes(2);
    await landResten();
    expect(screen.queryByText(/^Henter/)).toBeNull();
    await haengt.loes(helModel(fil));
  });
  test('slægten er ikke læserens: samme besked som på slægtens side', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: null });
    await start(A);
    await waitFor(() => expect(screen.getByText('Slægten findes ikke her')).toBeTruthy());
    expect(mocks.loadModel).not.toHaveBeenCalled();
  });
  test('fejler hentningen af adressens person, bliver det viste træ stående', async () => {
    await aabn(1);
    await resten.afvis();
    resten = udskudt();
    act(() => navigate(`${A}?fokus=${N(8)}`)); await ro();
    await klik('Prøv igen');
    await resten.afvis();
    expect([harTrae(), screen.getByText('Resten af stamtræet kunne ikke hentes') !== null]).toEqual([true, true]);
    resten = udskudt();
    await klik('Prøv igen');
    await landResten();
    expect(valgt()).toBe(navn(8));
  });
  test('en forælder fra en anden slægt i personpanelets liste: træet bygges først om hende, når resten er der', async () => {
    await start(`${A}?fokus=${N(2)}`);
    await waitFor(() => expect(harTrae()).toBe(true));
    await klik('Slægt');
    await tryk('0+0');
    await tryk('0');
    const foer = kortene(), far = within(screen.getByRole('region', { name: 'Forældre' })).getByRole('link', { name: navn(3) });
    fireEvent.click(far); await ro();
    expect([kortene(), valgt(), screen.queryByText(HENTER) !== null]).toEqual([foer, navn(2), true]);
    await landResten();
    expect(valgt()).toBe(navn(3));
  });
});
