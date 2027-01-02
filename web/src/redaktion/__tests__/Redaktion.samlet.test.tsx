// @vitest-environment jsdom
// Vejen til den samlede side (#552): adressen, linket, kontrakten med arbejdsbordet og kvitteringens »Se historik«.
// Skrivevejen er den rigtige; kun `supabase.rpc` og læsningerne er mocket. Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../../data/auth';
import type { SamletKontrakt } from '../SamletPerson';
import { rpcSvar } from '../../test/rpcSvar';
import { linje, post, saet } from '../../test/historikFixtur';

const mocks = vi.hoisted(() => ({
  rpc: vi.fn(), currentSession: vi.fn(), loadModel: vi.fn(), hentSamlet: vi.fn(), fetchPersonEvidence: vi.fn(),
  authCb: null as null | ((event: string, userId: string | null) => void),
  kontrakt: null as null | SamletKontrakt, sammenlign: null as null | { send: (c: unknown, o: unknown) => Promise<unknown> },
}));
vi.mock('../../supabase', () => {
  const tom: unknown = new Proxy(function kaede() {}, {
    get: (_t, p) => (p === 'then' ? (r: (v: unknown) => unknown) => r({ data: [], error: null }) : () => tom),
  });
  return { supabase: { rpc: mocks.rpc, from: () => tom, storage: { from: () => tom }, auth: { onAuthStateChange: vi.fn() } } };
});
vi.mock('../../data/personPurge', async (o) => ({ ...(await o<typeof import('../../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]) }));
vi.mock('../../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: (cb: (event: string, userId: string | null) => void) => { mocks.authCb = cb; return () => undefined; }, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../../data/redaktionRead', async (o) => ({
  ...(await o<typeof import('../../data/redaktionRead')>()),
  fetchRedaktionPersoner: vi.fn(async () => ['900001', '900002', '900003'].map((id) => ({ id, navn: 'Henrik Eksempel', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }))),
  fetchSources: vi.fn(async () => []), fetchPersonEvidence: mocks.fetchPersonEvidence, fetchHaendelserForPerson: vi.fn(async () => []),
  fetchStoriesForPerson: vi.fn(async () => []), fetchNarrativer: vi.fn(async () => []),
  fetchPersonFamilie: vi.fn(async () => ({ somPartner: [], somBarn: [] })), fetchPersonRelationer: vi.fn(async () => []),
  fetchSammeSomLinks: vi.fn(async () => []), fetchRedPersonMedia: vi.fn(async () => []),
  fetchForaeldreUkendtMarkering: vi.fn(async () => null), fetchForaeldreSlot: vi.fn(async () => null),
  fetchBarnFamilie: vi.fn(async () => null), fetchForaeldreKonfliktAntal: vi.fn(async () => 0),
  fetchPersonNarrativeRecords: vi.fn(async () => ({ records: [], legacyPublications: [] })), fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
}));
vi.mock('../../data/model', async (o) => ({ ...(await o<typeof import('../../data/model')>()), loadModel: mocks.loadModel }));
vi.mock('../../components/SammenlignUdgaver', () => ({
  SammenlignUdgaver: (p: { send: (c: unknown, o: unknown) => Promise<unknown> }) => { mocks.sammenlign = p; return null; }, rydSammenlignCache: vi.fn(),
}));
vi.mock('../samletData', async (o) => ({
  ...(await o<typeof import('../samletData')>()), hentSamlet: mocks.hentSamlet,
  hentPersonStatus: vi.fn(async (ids: string[]) => ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false }))),
}));
// Den rigtige side; kontrakten fanges, så arbejdsbordets del kan prøves, før formularerne findes.
vi.mock('../SamletPerson', async (o) => {
  const aegte = await o<typeof import('../SamletPerson')>();
  return { ...aegte, SamletPerson: (p: Parameters<typeof aegte.SamletPerson>[0]) => { mocks.kontrakt = p.kontrakt; return aegte.SamletPerson(p); } };
});

import { fetchRedaktionPersoner } from '../../data/redaktionRead';
import Redaktion from '../../Redaktion';
import type { Gemt } from '../SamletPerson';
import { navigate } from '../../router';
import { slaaOevetilstandTil } from '../../test/oevetilstand';
import { GAMMEL, NY, model, raekke, samlet, udskudt } from './fixtur';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const kald = (navn: string) => mocks.rpc.mock.calls.filter((c) => c[0] === navn);
const foldede = () => mocks.loadModel.mock.calls.filter((c) => c[0]?.collapse !== false).length;
const paaSiden = () => screen.findByRole('region', { name: 'Liv' });
const kvittering = () => screen.getByTestId('kvittering-tekst').textContent;
const ocr = { personId: NY, importKey: 'e', recordKey: 'e', felt: 'navn' as const, inputFingerprint: 'f', korrigeret: { vaerdi: 'x' }, status: 'rettet' as const };
const tekst = { udfoert: 'Læsningen er rettet', villeGoere: 'rette læsningen' };
// Kvalitetsarkets række, som red_ret_ocr_felt svarer med (kun de felter, adapteren kræver).
const raekkeSvar = { person_id: Number(NY), qa_koder: [], kan_rettes: { navn: true, foedsel: true, doed: true, koen: true } };
let ocrSvar: () => unknown;

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  mocks.kontrakt = null;
  ocrSvar = () => ({ data: null, error: { message: 'uventet' } });
  mocks.rpc.mockImplementation((navn: string) => rpcSvar((navn === 'red_historik' ? { data: { saet: [], naeste_foer_id: null }, error: null }
    : navn === 'red_min_handling' ? { data: { saet: [saet({ id: 900801, poster: [post(Number(NY))], linjer: [linje()] })], antal: 1 }, error: null }
      : navn === 'red_ret_ocr_felt' ? ocrSvar() : { data: null, error: null }) as never));
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.loadModel.mockImplementation(async (o?: { collapse?: boolean }) => (o?.collapse === false ? null : model()));
  mocks.hentSamlet.mockResolvedValue(samlet([raekke(NY, 'fødsel', '1702')]));
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
  window.history.pushState(null, '', `/redaktion/person/${NY}/samlet`);
});

// Opslag, der stadig er undervejs (fx kvitteringens), lander før siden lukkes.
afterEach(() => act(async () => { await new Promise((r) => setTimeout(r, 20)); }));

describe('vejen dertil', () => {
  test('gammel_er_standard: personens adresse viser den gamle skærm med »Åbn samlet«, og siden har vejen tilbage', async () => {
    window.history.pushState(null, '', `/redaktion/person/${NY}`);
    render(<Redaktion />);
    const link = await screen.findByRole('link', { name: 'Åbn samlet' });
    expect(screen.getByText(/Kerne-fakta/)).toBeTruthy();
    expect(foldede()).toBe(0);
    fireEvent.click(link);
    await paaSiden();
    expect(window.location.pathname).toBe(`/redaktion/person/${NY}/samlet`);
    expect(screen.queryByText(/Kerne-fakta/)).toBeNull();
    mocks.fetchPersonEvidence.mockClear();
    fireEvent.click(screen.getByRole('link', { name: 'Åbn den gamle visning' }));
    await screen.findByText(/Kerne-fakta/);
    expect(window.location.pathname).toBe(`/redaktion/person/${NY}`);
    await waitFor(() => expect(mocks.fetchPersonEvidence).toHaveBeenCalledTimes(1));
  });
  test('den samlede side henter ikke den gamle skærms data, og adressen bliver stående', async () => {
    render(<Redaktion />);
    await paaSiden();
    await act(async () => { await new Promise((r) => setTimeout(r, 30)); });
    expect(mocks.fetchPersonEvidence).not.toHaveBeenCalled();
    expect([window.location.pathname, foldede()]).toEqual([`/redaktion/person/${NY}/samlet`, 1]);
  });
  test('alias_id_samme_side: et id fra 1939 viser samme side', async () => {
    window.history.pushState(null, '', `/redaktion/person/${GAMMEL}/samlet`);
    render(<Redaktion />);
    await paaSiden();
    expect(mocks.hentSamlet.mock.calls[0][1].ids).toEqual([NY, GAMMEL]);
  });
  test('»Åbn den gamle visning« viser personen, også når kvalitetsarket er valgt på listen', async () => {
    window.localStorage.setItem('redaktion.personVisning', 'kvalitetsark');
    render(<Redaktion />);
    await paaSiden();
    fireEvent.click(screen.getByRole('link', { name: 'Åbn den gamle visning' }));
    expect(await screen.findByText(/Kerne-fakta/)).toBeTruthy();
  });
  test('ikke_redaktion_faar_gammel: et medlem får den gamle skærm uden linket', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    render(<Redaktion />);
    await screen.findByText(/Kerne-fakta/);
    expect(screen.queryByRole('link', { name: 'Åbn samlet' })).toBeNull();
    expect([foldede(), mocks.hentSamlet.mock.calls.length]).toEqual([0, 0]);
  });
  test('et ukendt tredje led ser arbejdsbordet bort fra', async () => {
    window.history.pushState(null, '', `/redaktion/person/${NY}/noget`);
    render(<Redaktion />);
    expect(await screen.findByText(/Kerne-fakta/)).toBeTruthy();
  });
});

describe('kontrakten', () => {
  const aaben = async () => { render(<Redaktion />); await paaSiden(); };
  const slet = { art: 'sletOplysning' as const, subjektType: 'person', subjektId: GAMMEL, assertionId: '900301' };

  test('gem skriver, og kun siden henter igen; suppler lægger en linje på netop den kvittering', async () => {
    await aaben();
    let svar: Gemt | undefined;
    await act(async () => { svar = await mocks.kontrakt!.gem(slet, 'Slet oplysning'); });
    expect(svar!.dryRun).toBe(false);
    await waitFor(() => expect(mocks.hentSamlet).toHaveBeenCalledTimes(2));
    expect(mocks.fetchPersonEvidence).not.toHaveBeenCalled();
    expect(foldede()).toBe(1);
    act(() => svar!.suppler('Læserne ser den i leveårene'));
    expect(screen.getByRole('status').textContent).toContain('Læserne ser den i leveårene');
  });
  test('suppler rører ikke en nyere kvittering: den første skrivning supplerer sent', async () => {
    await aaben();
    ocrSvar = () => ({ data: raekkeSvar, error: null });
    let foerste: Gemt | undefined; let anden: Gemt | undefined;
    await act(async () => { foerste = await mocks.kontrakt!.gem(slet, 'Slet oplysning'); });
    await act(async () => { anden = await mocks.kontrakt!.gemOcrFelt(ocr, tekst); });
    act(() => foerste!.suppler('Hører til den første'));
    expect(screen.queryByText(/Hører til den første/)).toBeNull();
    act(() => anden!.suppler('Hører til den anden'));
    expect(screen.getByRole('status').textContent).toContain('Hører til den anden');
  });
  test('suppler gør intet, når kvitteringen er lukket', async () => {
    await aaben();
    let svar: Gemt | undefined;
    await act(async () => { svar = await mocks.kontrakt!.gem(slet, 'Slet oplysning'); });
    fireEvent.click(screen.getByRole('button', { name: 'Luk' }));
    act(() => svar!.suppler('Ekstra'));
    expect(screen.queryByText(/Ekstra/)).toBeNull();
  });
  test('gem_ocr_oevetilstand: intet sendes, og kvitteringen siger det', async () => {
    await aaben();
    await slaaOevetilstandTil();
    let svar: Gemt | undefined;
    await act(async () => { svar = await mocks.kontrakt!.gemOcrFelt(ocr, tekst); });
    expect([svar!.dryRun, kald('red_ret_ocr_felt').length]).toEqual([true, 0]);
    expect(kvittering()).toContain('Øvetilstand: ville rette læsningen');
  });
  test('gemOcrFelt gemmer på en nøgle, så »Fortryd« findes, og siden henter igen', async () => {
    await aaben();
    ocrSvar = () => ({ data: raekkeSvar, error: null });
    let svar: Gemt | undefined;
    await act(async () => { svar = await mocks.kontrakt!.gemOcrFelt(ocr, tekst); });
    expect([svar!.dryRun, kvittering()]).toEqual([false, 'Læsningen er rettet']);
    const noegle = (mocks.rpc.mock.results[mocks.rpc.mock.calls.findIndex((c) => c[0] === 'red_ret_ocr_felt')].value as ReturnType<typeof rpcSvar>).headere['x-daa-handling'];
    await waitFor(() => expect(kald('red_min_handling')[0][1]).toEqual({ p_noegle: noegle }));
    expect(await within(screen.getByRole('status')).findByRole('button', { name: 'Fortryd' })).toBeTruthy();
    await waitFor(() => expect(mocks.hentSamlet).toHaveBeenCalledTimes(2));
  });
  // #860 R39-10: fejlen skal kunne ses og prøves igen her på siden, ikke kun på den gamle personside.
  test('efter en OCR-rettelse hentes personens linje igen, og en fejl siges på den samlede side', async () => {
    await aaben();
    ocrSvar = () => ({ data: raekkeSvar, error: null });
    vi.mocked(fetchRedaktionPersoner).mockRejectedValueOnce(new Error('eksempelfejl'));
    await act(async () => { await mocks.kontrakt!.gemOcrFelt(ocr, tekst); });
    expect(vi.mocked(fetchRedaktionPersoner).mock.lastCall).toEqual([ocr.personId]);
    fireEvent.click(await screen.findByRole('button', { name: 'Hent linjen igen' }));
    await waitFor(() => expect(screen.queryByText(/kunne ikke hentes igen for/)).toBeNull());
  });
  test('R40-02: en rettet læsning med et umuligt årstal spørger først, og »Annullér« sender intet', async () => {
    vi.mocked(fetchRedaktionPersoner).mockResolvedValueOnce([{ id: NY, navn: 'Henrik Eksempel', aar: '', born: null, doed: 1699, levende: false, privat: false, efternavnAfledt: false, staged: false }]);
    await aaben();
    let svar: Promise<Gemt | undefined>;
    act(() => { svar = mocks.kontrakt!.gemOcrFelt({ ...ocr, felt: 'foedsel', korrigeret: { raw: '1700' } }, tekst); });
    expect((await screen.findByRole('dialog', { name: 'Kan årstallene passe?' })).textContent).toContain('Henrik Eksempel er født 1700 og død 1699.');
    fireEvent.click(screen.getByRole('button', { name: 'Annullér' }));
    await act(async () => { expect(await svar).toBeUndefined(); });
    expect(kald('red_ret_ocr_felt')).toEqual([]);
  });
  test('en fejl fra gemOcrFelt går til formularen uden kvittering', async () => {
    await aaben();
    ocrSvar = () => ({ data: null, error: { message: 'OCR_FINGERPRINT_STALE', code: 'P0001' } });
    await act(async () => { await expect(mocks.kontrakt!.gemOcrFelt(ocr, tekst)).rejects.toMatchObject({ message: 'OCR_FINGERPRINT_STALE' }); });
    expect(screen.queryByTestId('kvittering-tekst')).toBeNull();
  });
  test('gem_ocr_brugerskift: efter et brugerskift sendes intet, og et svar undervejs giver ingen kvittering til den nye bruger', async () => {
    await aaben();
    const svar = udskudt();
    ocrSvar = () => svar.loefte;
    const k = mocks.kontrakt!;
    let undervejs!: Promise<string>;
    await act(async () => { undervejs = k.gemOcrFelt(ocr, tekst).then(() => 'gemt', () => 'afvist'); });
    await waitFor(() => expect(kald('red_ret_ocr_felt')).toHaveLength(1));
    mocks.currentSession.mockResolvedValue({ ...session('redaktion'), userId: 'u2' });
    await act(async () => { mocks.authCb!('SIGNED_IN', 'u2'); });
    await act(async () => { svar.loes({ data: raekkeSvar, error: null }); });
    expect(await undervejs).toBe('afvist');
    expect(screen.queryByTestId('kvittering-tekst')).toBeNull();
    await act(async () => { await expect(k.gemOcrFelt(ocr, tekst)).rejects.toThrow('logget ud'); });
    expect(kald('red_ret_ocr_felt')).toHaveLength(1);
  });
});

describe('modellen og historikken', () => {
  test('kvalitetsarkets rækker hentes igen, når siden har rettet et af arkets felter', async () => {
    window.localStorage.setItem('redaktion.personVisning', 'kvalitetsark');
    window.history.pushState(null, '', '/redaktion/person');
    render(<Redaktion />);
    await waitFor(() => expect(kald('red_person_grid_udsnit')).toHaveLength(1));
    act(() => navigate(`/redaktion/person/${NY}/samlet`));
    await paaSiden();
    ocrSvar = () => ({ data: raekkeSvar, error: null });
    await act(async () => { await mocks.kontrakt!.gemOcrFelt(ocr, tekst); });
    act(() => navigate('/redaktion/person'));
    await waitFor(() => expect(kald('red_person_grid_udsnit')).toHaveLength(2));
  });
  test('et nyt køn henter den foldede model igen', async () => {
    render(<Redaktion />);
    await paaSiden();
    await act(async () => { await mocks.kontrakt!.gem({ art: 'fakta', subjektType: 'person', subjektId: NY, felt: 'koen', vaerdi: 'kvinde' }, 'Køn'); });
    await waitFor(() => expect(foldede()).toBe(2));
  });
  test('historikankeret er en overskrift, også når personen kun står i én udgave', async () => {
    const ene = '900003';
    window.history.pushState(null, '', `/redaktion/person/${ene}/samlet`);
    render(<Redaktion />);
    await paaSiden();
    await act(async () => { await mocks.kontrakt!.gem({ art: 'sletOplysning', subjektType: 'person', subjektId: ene, assertionId: '900301' }, 'Slet oplysning'); });
    fireEvent.click(within(screen.getByRole('status')).getByRole('button', { name: 'Se historik' }));
    await waitFor(() => expect(document.activeElement?.tagName).toBe('H2'));
    expect(document.activeElement!.textContent).toBe('Historik');
  });
  test('model_kasseres_efter_samme_som: gruppen hentes på ny, når to personer er koblet andetsteds', async () => {
    render(<Redaktion />);
    await paaSiden();
    act(() => navigate('/redaktion/sammenlign'));
    await waitFor(() => expect(mocks.sammenlign).not.toBeNull());
    const send = (art: string, dryRun: boolean) => act(async () => {
      await mocks.sammenlign!.send({ art, subjektType: 'person', subjektId: GAMMEL, payload: { aliasId: GAMMEL, objektId: NY } }, { dryRun, role: 'redaktion' });
    });
    await send('sammeSom', true); // øvetilstand ændrer ingen gruppe
    act(() => navigate(`/redaktion/person/${NY}/samlet`));
    await paaSiden();
    expect(foldede()).toBe(1);
    act(() => navigate('/redaktion/sammenlign'));
    await send('sammeSom', false);
    act(() => navigate(`/redaktion/person/${NY}/samlet`));
    await paaSiden();
    expect(foldede()).toBe(2);
  });
  test('se_historik_paa_nyeste_fra_alias_adresse: kvitteringen går til den række, der blev skrevet til, på samme side', async () => {
    window.history.pushState(null, '', `/redaktion/person/${GAMMEL}/samlet`);
    render(<Redaktion />);
    await paaSiden();
    await act(async () => { await mocks.kontrakt!.gem({ art: 'sletOplysning', subjektType: 'person', subjektId: NY, assertionId: '900301' }, 'Slet oplysning'); });
    fireEvent.click(within(screen.getByRole('status')).getByRole('button', { name: 'Se historik' }));
    await waitFor(() => expect(document.activeElement?.textContent).toBe('DAA 2018-20'));
    expect(window.location.pathname).toBe(`/redaktion/person/${GAMMEL}/samlet`);
    expect(document.querySelectorAll('#historik').length).toBeLessThanOrEqual(1);
  });
});
