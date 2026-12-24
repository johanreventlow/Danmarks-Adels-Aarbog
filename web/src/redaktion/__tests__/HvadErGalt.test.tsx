// @vitest-environment jsdom
// »Ret« på den samlede side (#552): »Hvad er galt?« og »Vi har læst bogen forkert«. Arbejdsbordet og skrivevejen er de rigtige;
// kun `supabase.rpc` og læsningerne er mocket. Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { PublicPersonFactRow } from '@daa/core';
import type { FeltEvidens, Oplysning } from '../../data/redaktionRead';
import { rpcSvar } from '../../test/rpcSvar';

const mocks = vi.hoisted(() => ({ rpc: vi.fn(), currentSession: vi.fn(), loadModel: vi.fn(), hentSamlet: vi.fn(), hentPersonStatus: vi.fn(), fetchPersonEvidence: vi.fn() }));
vi.mock('../../supabase', () => {
  const tom: unknown = new Proxy(function kaede() {}, {
    get: (_t, p) => (p === 'then' ? (r: (v: unknown) => unknown) => r({ data: [], error: null }) : () => tom),
  });
  return { supabase: { rpc: mocks.rpc, from: () => tom, storage: { from: () => tom }, auth: { onAuthStateChange: vi.fn() } } };
});
vi.mock('../../data/personPurge', async (o) => ({ ...(await o<typeof import('../../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]) }));
vi.mock('../../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../../data/redaktionRead', async (o) => ({
  ...(await o<typeof import('../../data/redaktionRead')>()),
  fetchRedaktionPersoner: vi.fn(async () => ['900001', '900002'].map((id) => ({ id, navn: 'Henrik Eksempel', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }))),
  fetchSources: vi.fn(async () => []), fetchPersonEvidence: mocks.fetchPersonEvidence,
  fetchPersonNarrativeRecords: vi.fn(async () => ({ records: [], legacyPublications: [{ legacyPublicationRef: 'eksempel-overgang', stateSha256: 'sha' }] })),
}));
vi.mock('../../data/model', async (o) => ({ ...(await o<typeof import('../../data/model')>()), loadModel: mocks.loadModel }));
vi.mock('../samletData', async (o) => ({
  ...(await o<typeof import('../samletData')>()), hentSamlet: mocks.hentSamlet, hentPersonStatus: mocks.hentPersonStatus,
}));

import Redaktion from '../../Redaktion';
import { gentjekValg } from '../samletData';
import { slaaOevetilstandTil } from '../../test/oevetilstand';
import { post, saet } from '../../test/historikFixtur';
import { GAMMEL, NY, model, raekke, redaktoerens, relation, samlet, udskudt } from './fixtur';

const DRIFT = 'Oplysningen er ændret imens. Siden er hentet igen, så se på den, før du retter.';
const EGEN = 'Det er redaktionens egen oplysning, ikke bogens.';
const KILDE = 'Kan ikke rettes som læsefejl her, fordi oplysningen har flere kilder eller ingen bog som kilde.';
const FELT: Record<string, string> = { navn: 'navn', 'fødenavn': 'foedenavn', 'fødsel': 'foedt', 'død': 'doed', titel: 'titel', begravelse: 'begravelse' };
const DATO = new Set(['fødsel', 'død']);

type Paastand = { id: number; fact: number; type?: string; vaerdi: string; person?: string; egen?: boolean; valgt?: boolean; over?: Partial<Oplysning>; raekke?: Partial<PublicPersonFactRow> };
/** Påstandene som både læserens rækker og redaktionens evidens. */
function data(paastande: Paastand[], relationer = [] as ReturnType<typeof relation>[], doed: string | null = null) {
  const rows: PublicPersonFactRow[] = [];
  const evidens = new Map<string, FeltEvidens[]>([[NY, []], [GAMMEL, []]]);
  const egne = new Set<string>();
  for (const p of paastande) {
    const person = p.person ?? NY, type = p.type ?? 'fødsel', valgt = p.valgt ?? true;
    const raa = { vaerdiTekst: DATO.has(type) ? null : p.vaerdi, dateRaw: DATO.has(type) ? p.vaerdi : null, ...p.over };
    rows.push(raekke(person, type, p.vaerdi, { fact_id: p.fact, assertion_id: p.id, chosen: valgt, vaerdi_tekst: raa.vaerdiTekst, date_raw: raa.dateRaw,
      ...(p.egen ? redaktoerens : {}), ...p.raekke }));
    if (p.egen) egne.add(String(p.id));
    const liste = evidens.get(person)!;
    let f = liste.find((x) => x.factId === p.fact);
    if (!f) liste.push(f = { felt: FELT[type], faktatype: type, factId: p.fact, konklusionAssertionId: null, oplysninger: [], uenig: false, stedId: null, stedNavn: null });
    if (valgt) f.konklusionAssertionId = p.id;
    f.oplysninger.push({ assertionId: p.id, vaerdi: p.vaerdi, vaerdiTekst: DATO.has(type) ? null : p.vaerdi, dateRaw: DATO.has(type) ? p.vaerdi : null,
      kilder: p.egen ? [] : [{ sourceId: person === GAMMEL ? 7 : 8 }], erKonklusion: valgt, uforanderlig: !p.egen, ...p.over });
  }
  return samlet(rows, { evidens, egne, relationer, livsraekker: [NY, GAMMEL].map((id) => ({ id, foedt: null, doed: id === NY ? doed : null, floruit: null })) });
}
const FOEDT: Paastand = { id: 900301, fact: 900201, vaerdi: '1702' };
const TITEL: Paastand = { id: 900302, fact: 900202, type: 'titel', vaerdi: 'lensgreve' };

const gitter = (over: Record<string, unknown> = {}) => ({ person_id: Number(NY), import_key: 'imp', record_key: 'rec', qa_koder: [],
  kan_rettes: { navn: true, foedsel: true, doed: true, koen: true }, foedsel_raw: '1702', foedsel_assertion_id: 900301, input_fingerprint: { foedsel: 'fp1' }, ...over });
let ark: Record<string, unknown>;
let skriv: (navn: string) => unknown;
let historik: ReturnType<typeof saet>[];
const ok = { data: null, error: null };
const fejl = (message: string) => ({ data: null, error: { message } });

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  ark = gitter();
  historik = [];
  skriv = (navn) => (navn === 'red_ret_ocr_felt' ? { data: ark, error: null } : ok);
  mocks.rpc.mockImplementation((navn: string) => rpcSvar((navn === 'red_historik' ? { data: { saet: historik, naeste_foer_id: null }, error: null }
    : navn === 'red_min_handling' ? { data: { saet: historik, antal: historik.length }, error: null }
      : navn === 'red_person_grid_udsnit' ? { data: [ark], error: null } : skriv(navn)) as never));
  mocks.currentSession.mockResolvedValue({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' });
  mocks.loadModel.mockImplementation(async (o?: { collapse?: boolean }) => (o?.collapse === false ? null : model()));
  mocks.hentSamlet.mockResolvedValue(data([FOEDT]));
  mocks.hentPersonStatus.mockImplementation(async (ids: string[]) => ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false })));
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
  window.history.pushState(null, '', `/redaktion/person/${NY}/samlet`);
});
afterEach(() => vi.restoreAllMocks());

const kald = (navn: string) => mocks.rpc.mock.calls.filter((c) => c[0] === navn);
const skrivninger = () => mocks.rpc.mock.calls.filter((c) => String(c[0]).startsWith('red_ret_'));
const liv = () => within(screen.getByRole('region', { name: 'Liv' }));
const panel = () => within(screen.getByRole('dialog', { name: /^Ret:/ }));
const lukket = () => screen.queryByRole('dialog', { name: /^Ret:/ }) === null;
const felt = () => panel().getByRole('textbox') as HTMLInputElement;
const gem = () => panel().getByRole('button', { name: 'Gem' });
const skrivFelt = (v: string) => fireEvent.change(felt(), { target: { value: v } });
/** Siden åbnet, og »Ret« trykket på linjen. */
async function ret(linje = 'Født') {
  render(<Redaktion />);
  await screen.findByRole('region', { name: 'Liv' });
  fireEvent.click(liv().getByRole('button', { name: `Ret ${linje}` }));
}
async function laestForkert(linje = 'Født', vaerdi?: string) {
  await ret(linje);
  // act: kvalitetsarket kan svare, før testen når at vente på det.
  await act(async () => { fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' })); });
  if (vaerdi !== undefined) await waitFor(() => expect(felt().value).toBe(vaerdi));
}

describe('»Ret« på linjen', () => {
  test('uden_evidens_ingen_ret: med evidens står »Ret« i Liv; uden står den ikke', async () => {
    const embede = relation(900401, NY, { art: 'hverv', objektType: 'organisation', navn: 'Eksempelamt', rolle: 'amtmand', valgtAssertionId: '900901' });
    mocks.hentSamlet.mockResolvedValue(data([FOEDT], [embede, relation(900402, NY)]));
    const a = render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    expect(liv().getByRole('button', { name: 'Ret Født' })).toBeTruthy();
    // Bogens embede kan rettes, men ikke fjernes; ejerforholdet kan rettes.
    expect(within(screen.getByRole('region', { name: 'Embeder' })).getByText(/Eksempelamt/)).toBeTruthy();
    expect(within(screen.getByRole('region', { name: 'Embeder' })).getAllByRole('button').map((b) => b.textContent)).toEqual(['Ret', 'Tilføj et embede']);
    expect(within(screen.getByRole('region', { name: 'Godser' })).getByText('Eksempelgård')).toBeTruthy();
    expect(within(screen.getByRole('region', { name: 'Godser' })).getAllByRole('button').map((b) => b.textContent)).toEqual(['Ret']);
    a.unmount();
    mocks.hentSamlet.mockResolvedValue({ ...data([FOEDT], [embede, relation(900402, NY)]), evidens: null });
    render(<Redaktion />);
    await screen.findByText(/Redaktionens egne oplysninger kunne ikke hentes/);
    expect(screen.queryByRole('button', { name: /^Ret/ })).toBeNull();
    expect(within(screen.getByRole('region', { name: 'Embeder' })).queryByRole('button')).toBeNull();
    expect(within(screen.getByRole('region', { name: 'Godser' })).getByText('Eksempelgård')).toBeTruthy();
    expect(within(screen.getByRole('region', { name: 'Godser' })).queryByRole('button')).toBeNull();
  });
  test('panelet lister alle svar; »læst forkert« og »bedre oplysning« kan vælges, og bøgernes ord står stadig', async () => {
    await ret();
    expect(panel().getByText('Hvad er galt?')).toBeTruthy();
    expect(Object.fromEntries(panel().getAllByRole('radio').map((r) => [r.closest('label')!.textContent, !(r as HTMLInputElement).disabled])))
      .toEqual({ 'Vi har læst bogen forkert': true, 'Jeg har en bedre oplysning': true, 'Stedet er forkert': false, 'Udgaverne er uenige': false });
    expect(panel().getByText('Der er intet sted på linjen.')).toBeTruthy();
    expect(panel().getByText('Kommer senere.')).toBeTruthy();
    // Alle svar er bygget: ingen liste over det, der rettes i den gamle visning, men linket bliver.
    expect(panel().queryByRole('list')).toBeNull();
    expect(panel().queryByText(/Rettes indtil videre/)).toBeNull();
    expect(panel().getByRole('link', { name: 'Åbn den gamle visning' })).toBeTruthy();
    expect(screen.getByRole('region', { name: 'Bøgernes egne ord' })).toBeTruthy();
    expect(kald('red_person_grid_udsnit')).toHaveLength(0); // arket hentes først, når »læst forkert« åbnes
  });
  test('Escape lukker, og fokus går tilbage til »Ret«; ugemt tekst spørges der om', async () => {
    mocks.hentSamlet.mockResolvedValue(data([TITEL]));
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
    fireEvent.keyDown(document, { key: 'Escape' });
    fireEvent.click(await screen.findByRole('button', { name: 'Bliv' }));
    expect(felt().value).toBe('lensbaron');
    fireEvent.click(panel().getByRole('button', { name: 'Annullér' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    expect(lukket()).toBe(true);
    await waitFor(() => expect(document.activeElement).toBe(liv().getByRole('button', { name: 'Ret Titel' })));
  });
  test('på en navnelinje hedder panelet det samme som linjens »Ret«', async () => {
    const d = data([{ id: 900306, fact: 900206, type: 'navn', vaerdi: 'Henrik Eksempel' }]);
    mocks.hentSamlet.mockResolvedValue({ ...d, detail: { ...d.detail, faktaInput: { ...d.detail.faktaInput!, foedtISlaegten: true } } });
    render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    const knap = liv().getByRole('button', { name: /^Ret / });
    const navn = knap.getAttribute('aria-label')!.slice(4);
    fireEvent.click(knap);
    expect(screen.getByRole('dialog', { name: `Ret: ${navn}` })).toBeTruthy();
  });
  test('skift_linje_ugemt: en anden linjes »Ret« spørger først', async () => {
    mocks.hentSamlet.mockResolvedValue(data([FOEDT, TITEL]));
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
    fireEvent.click(liv().getByRole('button', { name: 'Ret Født' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Bliv' }));
    expect(felt().value).toBe('lensbaron');
    fireEvent.click(liv().getByRole('button', { name: 'Ret Født' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    expect(screen.getByRole('dialog', { name: 'Ret: Født' })).toBeTruthy();
    expect(panel().queryByRole('textbox')).toBeNull();
  });
  test('skift_udgave_ugemt: udgaveskiftet spørger først', async () => {
    mocks.hentSamlet.mockResolvedValue(data([TITEL, { id: 900303, fact: 900203, type: 'titel', vaerdi: 'lensgreve', person: GAMMEL }]));
    await ret('Titel');
    fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' }));
    fireEvent.click(panel().getByRole('radio', { name: 'DAA 2018-20' }));
    await waitFor(() => expect(felt().value).toBe('lensgreve'));
    skrivFelt('lensbaron');
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Bliv' }));
    expect(felt().value).toBe('lensbaron');
    expect(screen.getByRole('button', { name: 'Samlet' }).getAttribute('aria-pressed')).toBe('true');
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    expect(lukket()).toBe(true);
  });
});

describe('læsefejlen', () => {
  test('ark_vej: red_ret_ocr_felt med rækkens fingeraftryk, og panelet lukker', async () => {
    await laestForkert('Født', '1702');
    skrivFelt('1703');
    expect(panel().getByText(/Forstået som/)).toBeTruthy();
    fireEvent.click(gem());
    await waitFor(() => expect(lukket()).toBe(true));
    expect(kald('red_ret_ocr_felt')[0][1]).toMatchObject({ p_person_id: Number(NY), p_felt: 'foedsel', p_input_fingerprint: 'fp1', p_import_key: 'imp',
      p_record_key: 'rec', p_status: 'rettet', p_korrigeret: { raw: '1703', min: '1703-01-01', max: '1703-12-31' } });
    expect(kald('red_ret_ocr_paastand')).toHaveLength(0);
    expect(screen.getByTestId('kvittering-tekst').textContent).toContain('Læsefejl i');
  });
  test('en dato, der ikke kan fortolkes, skal bekræftes', async () => {
    await laestForkert('Født', '1702');
    skrivFelt('ukendt tid');
    expect(gem().getAttribute('aria-disabled')).toBe('true');
    expect(panel().getByText('Kan ikke læses som dato.')).toBeTruthy();
    fireEvent.click(panel().getByRole('checkbox', { name: 'Gem alligevel uden fortolket dato' }));
    expect(gem().getAttribute('aria-disabled')).toBe('false');
  });
  test('paastand_vej: red_ret_ocr_paastand med den viste påstand, også når redaktørens er valgt', async () => {
    mocks.hentSamlet.mockResolvedValue(data([{ ...TITEL, valgt: false }, { id: 900309, fact: 900202, type: 'titel', vaerdi: 'greve', egen: true }]));
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
    fireEvent.click(gem());
    await waitFor(() => expect(lukket()).toBe(true));
    expect(kald('red_ret_ocr_paastand')[0][1]).toEqual({ p_assertion_id: 900302, p_ny: { vaerdi_tekst: 'lensbaron' },
      p_forventet: { fact_id: 900202, faktatype: 'titel', vaerdi_tekst: 'lensgreve', date_raw: null, valgt_assertion_id: 900309, citation_sources: [8] } });
    expect(kald('red_person_grid_udsnit')).toHaveLength(0);
  });
  test.each([
    ['redaktionens egen', { ...TITEL, egen: true }, EGEN],
    ['hverken tekst eller dato', { ...TITEL, over: { vaerdiTekst: null, dateRaw: null }, raekke: { vaerdi_tekst: 'lensgreve' } }, 'Kan ikke rettes som læsefejl her, fordi oplysningen hverken har tekst eller dato.'],
    ['to bøger som kilde', { ...TITEL, over: { kilder: [{ sourceId: 7 }, { sourceId: 8 }] } }, KILDE],
  ] as [string, Paastand, string][])('lukket_grund, %s: svaret er gråt med grunden', async (_navn, p, grund) => {
    mocks.hentSamlet.mockResolvedValue(data([p]));
    await ret('Titel');
    expect((panel().getByRole('radio', { name: 'Vi har læst bogen forkert' }) as HTMLInputElement).disabled).toBe(true);
    expect(panel().getByText(grund)).toBeTruthy();
    expect(panel().getByRole('link', { name: 'Åbn den gamle visning' })).toBeTruthy();
  });
  test('ark_daekker_ikke_paastanden: arket peger på en anden påstand, så påstandsvejen bruges', async () => {
    ark = gitter({ foedsel_assertion_id: 900399 });
    await laestForkert('Født', '1702');
    skrivFelt('1703');
    fireEvent.click(gem());
    await waitFor(() => expect(kald('red_ret_ocr_paastand')).toHaveLength(1));
    expect(kald('red_ret_ocr_paastand')[0][1]).toMatchObject({ p_assertion_id: 900301, p_ny: { date_raw: '1703', date_min: '1703-01-01' } });
    expect(kald('red_ret_ocr_felt')).toHaveLength(0);
  });
  test('arket kan ikke hentes: ingen vej vælges, før det er hentet', async () => {
    let fejler = true;
    const foer = mocks.rpc.getMockImplementation()!;
    mocks.rpc.mockImplementation((navn: string) => (navn === 'red_person_grid_udsnit' && fejler ? rpcSvar(fejl('afbrudt') as never) : foer(navn)));
    await laestForkert();
    await panel().findByText(/Bogens afskrift kunne ikke hentes\./);
    expect(panel().queryByRole('textbox')).toBeNull();
    fejler = false;
    fireEvent.click(panel().getByRole('button', { name: 'Prøv igen' }));
    await waitFor(() => expect(felt().value).toBe('1702'));
  });
  test('både tekst og dato: redaktøren vælger, hvilken der rettes', async () => {
    mocks.hentSamlet.mockResolvedValue(data([{ id: 900304, fact: 900204, type: 'begravelse', vaerdi: 'Eksempel Kirke', over: { dateRaw: '1747' } }]));
    await laestForkert('Begravet', '1747'); // feltets egen form (datoen) står valgt
    fireEvent.click(panel().getByRole('radio', { name: 'Teksten' }));
    await waitFor(() => expect(felt().value).toBe('Eksempel Kirke'));
    skrivFelt('Eksempel Klosterkirke');
    fireEvent.click(gem());
    await waitFor(() => expect(kald('red_ret_ocr_paastand')).toHaveLength(1));
    expect(kald('red_ret_ocr_paastand')[0][1]).toMatchObject({ p_forventet: { vaerdi_tekst: 'Eksempel Kirke', date_raw: '1747' } });
    expect((kald('red_ret_ocr_paastand')[0][1] as { p_ny: unknown }).p_ny).toEqual({ vaerdi_tekst: 'Eksempel Klosterkirke' });
  });
  test('arkets andre fejl står på dansk i formularen, og teksten bliver', async () => {
    skriv = () => fejl('OCR_ASSERTION_AMBIGUOUS');
    await laestForkert('Født', '1702');
    skrivFelt('1703');
    await act(async () => { fireEvent.click(gem()); });
    expect(await panel().findByText(/Feltet peger på mere end én/)).toBeTruthy();
    expect(felt().value).toBe('1703');
    expect(panel().queryByText(DRIFT)).toBeNull();
  });
  test('to_fakta_samme_udgave: bogen og værdien vælges', async () => {
    mocks.hentSamlet.mockResolvedValue(data([TITEL, { id: 900305, fact: 900205, type: 'titel', vaerdi: 'lensgreve' }]));
    await ret('Titel');
    fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' }));
    expect(panel().queryByRole('textbox')).toBeNull();
    expect(panel().getByRole('radio', { name: 'DAA 2018-20: lensgreve (nr. 1)' })).toBeTruthy();
    fireEvent.click(panel().getByRole('radio', { name: 'DAA 2018-20: lensgreve (nr. 2)' }));
    await waitFor(() => expect(felt().value).toBe('lensgreve'));
    skrivFelt('lensbaron');
    fireEvent.click(gem());
    await waitFor(() => expect(kald('red_ret_ocr_paastand')).toHaveLength(1));
    expect(kald('red_ret_ocr_paastand')[0][1]).toMatchObject({ p_assertion_id: 900305 });
  });
  test('intet_kald_uden_gem: åbne, skrive og annullere sender intet; uændret tekst kan ikke gemmes', async () => {
    mocks.hentSamlet.mockResolvedValue(data([TITEL]));
    await laestForkert('Titel', 'lensgreve');
    fireEvent.click(gem());
    skrivFelt('lensbaron');
    fireEvent.click(panel().getByRole('button', { name: 'Annullér' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    expect(skrivninger()).toHaveLength(0);
  });
  test.each([['arket', FOEDT, 'Født', '1702', '1703'], ['påstanden', TITEL, 'Titel', 'lensgreve', 'lensbaron']] as [string, Paastand, string, string, string][])(
    'oevetilstand_intet_kald, %s: intet sendes, og teksten bliver stående', async (_vej, p, linje, foer, efter) => {
      mocks.hentSamlet.mockResolvedValue(data([p]));
      render(<Redaktion />);
      await screen.findByRole('region', { name: 'Liv' });
      await slaaOevetilstandTil();
      fireEvent.click(liv().getByRole('button', { name: `Ret ${linje}` }));
      fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' }));
      await waitFor(() => expect(felt().value).toBe(foer));
      skrivFelt(efter);
      await act(async () => { fireEvent.click(gem()); });
      expect(screen.getByTestId('kvittering-tekst').textContent).toContain('rette');
      expect(skrivninger()).toHaveLength(0);
      expect(felt().value).toBe(efter);
    });
  test.each([['arket', FOEDT, 'Født', '1702', 'red_ret_ocr_felt'], ['påstanden', TITEL, 'Titel', 'lensgreve', 'red_ret_ocr_paastand']] as [string, Paastand, string, string, string][])(
    'dobbeltklik_et_kald, %s', async (_vej, p, linje, foer, rpc) => {
      mocks.hentSamlet.mockResolvedValue(data([p]));
      const svar = udskudt<unknown>();
      skriv = () => svar.loefte;
      await laestForkert(linje, foer);
      skrivFelt('1703');
      fireEvent.click(gem());
      fireEvent.click(gem());
      await act(async () => { svar.loes(rpc === 'red_ret_ocr_felt' ? { data: ark, error: null } : ok); });
      expect(kald(rpc)).toHaveLength(1);
    });
  test('et sent svar fra en forladt formular lukker ikke det panel, der er åbnet imens', async () => {
    mocks.hentSamlet.mockResolvedValue(data([FOEDT, TITEL]));
    const svar = udskudt<unknown>();
    skriv = () => svar.loefte;
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
    fireEvent.click(gem());
    fireEvent.click(liv().getByRole('button', { name: 'Ret Født' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    await act(async () => { svar.loes(ok); });
    expect(screen.getByRole('dialog', { name: 'Ret: Født' })).toBeTruthy();
  });
  test('binding_brydes: databasens fejl på dansk, og formularen bliver stående', async () => {
    mocks.hentSamlet.mockResolvedValue(data([TITEL]));
    skriv = () => fejl('PAASTAND_BINDING_BRYDES');
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
    await act(async () => { fireEvent.click(gem()); });
    expect(await screen.findByText('Rettelsen ville bryde en bekræftet binding til bogen.')).toBeTruthy();
    await waitFor(() => expect(mocks.hentSamlet).toHaveBeenCalledTimes(2));
    expect(felt().value).toBe('lensbaron');
    expect(panel().queryByText(DRIFT)).toBeNull();
  });
  test('aendret_imens, påstanden: siden hentes igen, teksten bliver, og næste gem bygger på det hentede', async () => {
    mocks.hentSamlet.mockResolvedValueOnce(data([TITEL])).mockResolvedValue(data([{ ...TITEL, vaerdi: 'greve' }]));
    skriv = () => fejl('PAASTAND_DRIFT');
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
    await act(async () => { fireEvent.click(gem()); });
    expect(await panel().findByText(DRIFT)).toBeTruthy();
    expect(felt().value).toBe('lensbaron');
    skriv = () => ok;
    fireEvent.click(gem());
    await waitFor(() => expect(kald('red_ret_ocr_paastand')).toHaveLength(2));
    expect(kald('red_ret_ocr_paastand')[1][1]).toMatchObject({ p_forventet: { vaerdi_tekst: 'greve' } });
  });
  test('aendret_imens, arket: rækken hentes igen, og formularen siger det', async () => {
    skriv = () => fejl('OCR_FINGERPRINT_STALE');
    mocks.hentSamlet.mockImplementation(async () => data([FOEDT])); // som den rigtige: hver hentning er et nyt svar
    await laestForkert('Født', '1702');
    skrivFelt('1703');
    ark = gitter({ input_fingerprint: { foedsel: 'fp2' } });
    await act(async () => { fireEvent.click(gem()); });
    expect(await panel().findByText(DRIFT)).toBeTruthy();
    expect(screen.queryByText(/Genindlæs kvalitetsarket/)).toBeNull();
    await waitFor(() => expect(kald('red_person_grid_udsnit').length).toBeGreaterThan(1));
    skriv = () => ({ data: ark, error: null });
    await act(async () => { fireEvent.click(gem()); });
    expect(kald('red_ret_ocr_felt')[1][1]).toMatchObject({ p_input_fingerprint: 'fp2' });
  });
  test('faktummet er væk efter genhentningen: panelet lukker uden at fejle', async () => {
    mocks.hentSamlet.mockResolvedValueOnce(data([TITEL])).mockResolvedValue(data([FOEDT]));
    skriv = () => fejl('PAASTAND_DRIFT');
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
    await act(async () => { fireEvent.click(gem()); });
    await waitFor(() => expect(lukket()).toBe(true));
    const besked = await screen.findByRole('alert', { name: 'Formularen er lukket' });
    expect(besked.textContent).toContain('»Ret: Titel« blev lukket, fordi oplysningen er ændret og ikke længere står på siden.');
    expect(besked.textContent).toContain('lensbaron');
    fireEvent.click(within(besked).getByRole('button', { name: 'Luk besked' }));
    expect(screen.queryByRole('alert', { name: 'Formularen er lukket' })).toBeNull();
  });
});

describe('læsefejlen og læserne', () => {
  const SER = 'Læserne ser rettelsen';
  const DOED: Paastand = { id: 900310, fact: 900210, type: 'død', vaerdi: '1747' };
  const status = (over: Record<string, object>) => mocks.hentPersonStatus.mockImplementation(async (ids: string[]) =>
    ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false, ...over[id] })));
  const omLaeserne = () => panel().queryByText(/Læserne ser|Gæster/)?.textContent ?? null;
  test('ser læserne bogens tekst, siges det', async () => {
    mocks.hentSamlet.mockResolvedValue(data([TITEL]));
    await laestForkert('Titel', 'lensgreve');
    expect(panel().getByText('Retter vores afskrift, så den svarer til den trykte bog. Den gamle afskrift gemmes.')).toBeTruthy();
    expect(omLaeserne()).toBe(SER);
  });
  test('ses bogens ord kun i den udgave, læserne selv skal vælge, siges det', async () => {
    // 1939-posten har fødslen fra den anden bog: siden, læserne åbner på, viser den ikke.
    const fra2018 = { over: { kilder: [{ sourceId: 8, sourceUdgave: 'DAA 2018-20' }] }, raekke: { source_id: 8, source_label: 'DAA 2018-20' } };
    mocks.hentSamlet.mockResolvedValue(data([TITEL, { ...FOEDT, person: GAMMEL, ...fra2018 }]));
    render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    fireEvent.click(liv().getByRole('button', { name: 'Ret Født' }));
    await act(async () => { fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' })); });
    await waitFor(() => expect(felt().value).toBe('1702'));
    expect(omLaeserne()).toBe('Læserne ser rettelsen, når de vælger DAA 1939');
  });
  test.each([
    ['personens post er ikke publiceret', { [NY]: { upubliceret: true } }, 'Gæster ser den ikke, for personens post i DAA 2018-20 er ikke publiceret'],
    ['personen er måske levende', { [GAMMEL]: { levende: null } }, 'Gæster ser ikke siden'],
    ['personen er privat', { [NY]: { privat: true } }, 'Gæster ser ikke siden'],
  ] as [string, Record<string, object>, string][])('skjult for gæster, %s: det siges, og kvitteringen taler ikke om leveår', async (_n, over, tekst) => {
    status(over);
    mocks.hentSamlet.mockResolvedValue(data([TITEL]));
    await laestForkert('Titel', 'lensgreve');
    expect(omLaeserne()).toBe(tekst);
    skrivFelt('lensbaron');
    await act(async () => { fireEvent.click(gem()); });
    await waitFor(() => expect(lukket()).toBe(true));
    expect(screen.getByTestId('kvittering-tekst').closest('[data-kvittering]')!.textContent).not.toContain('Leveårene');
  });
  const egen = (raekke?: Partial<PublicPersonFactRow>): Paastand[] => [{ ...TITEL, valgt: false }, { id: 900309, fact: 900202, type: 'titel', vaerdi: 'greve', egen: true, raekke }];
  test('redaktionens oplysning er valgt, men læserne ser stadig bogens ord', async () => {
    mocks.hentSamlet.mockResolvedValue(data(egen()));
    await laestForkert('Titel', 'lensgreve');
    expect(omLaeserne()).toBe(SER);
  });
  test('står redaktionens oplysning i stedet for bogens, kan bogens ikke rettes herfra, og intet siges', async () => {
    mocks.hentSamlet.mockResolvedValue(data(egen({ source_id: 8, source_label: 'DAA 2018-20', udgavens_ord: true })));
    await ret('Titel');
    expect((panel().getByRole('radio', { name: 'Vi har læst bogen forkert' }) as HTMLInputElement).disabled).toBe(true);
    expect(omLaeserne()).toBeNull();
  });
  test('både teksten og datoen står på siden: det siges for begge', async () => {
    mocks.hentSamlet.mockResolvedValue(data([{ id: 900304, fact: 900204, type: 'begravelse', vaerdi: 'Eksempel Kirke', over: { dateRaw: '1747' } }]));
    await laestForkert('Begravet', '1747');
    expect(omLaeserne()).toBe(SER);
    fireEvent.click(panel().getByRole('radio', { name: 'Teksten' }));
    await waitFor(() => expect(felt().value).toBe('Eksempel Kirke'));
    expect(omLaeserne()).toBe(SER);
  });
  test('viser siden ikke bogens påstand for læserne, siges intet: fødenavnet for en person født i slægten', async () => {
    const d = data([{ id: 900312, fact: 900212, type: 'fødenavn', vaerdi: 'Henrik Prøve' }]);
    mocks.hentSamlet.mockResolvedValue({ ...d, detail: { ...d.detail, faktaInput: { ...d.detail.faktaInput!, foedtISlaegten: true } } });
    mocks.loadModel.mockImplementation(async (o?: { collapse?: boolean }) => (o?.collapse === false ? null : model({ lineage: { byPerson: { [NY]: ['eksempel'] } } as never })));
    await laestForkert('Fødenavn', 'Henrik Prøve');
    expect(omLaeserne()).toBeNull();
  });
  test.each([['arket', gitter({ doed_raw: '1747', doed_assertion_id: 900310, input_fingerprint: { doed: 'fp3' } }), 'red_ret_ocr_felt'],
    ['påstanden', gitter({ doed_raw: null, doed_assertion_id: null }), 'red_ret_ocr_paastand']] as [string, Record<string, unknown>, string][])(
    'kvitteringen siger, at leveårene ændrede sig, %s', async (_vej, raekken, rpc) => {
      ark = raekken;
      mocks.hentSamlet.mockResolvedValue(data([DOED], [], '1747'));
      await laestForkert('Død', '1747');
      expect(omLaeserne()).toBe(SER);
      skrivFelt('1748');
      mocks.hentSamlet.mockResolvedValue(data([{ ...DOED, vaerdi: '1748' }], [], '1748'));
      await act(async () => { fireEvent.click(gem()); });
      await waitFor(() => expect(lukket()).toBe(true));
      expect(kald(rpc)).toHaveLength(1);
      await waitFor(() => expect(screen.getByTestId('kvittering-tekst').closest('[data-kvittering]')!.textContent).toContain('Leveårene ændrede sig fra † 1747 til † 1748'));
    });
  test('øvetilstand: kvitteringen siger intet om leveårene', async () => {
    mocks.hentSamlet.mockResolvedValue(data([DOED], [], '1747'));
    render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    await slaaOevetilstandTil();
    fireEvent.click(liv().getByRole('button', { name: 'Ret Død' }));
    await act(async () => { fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' })); });
    await waitFor(() => expect(felt().value).toBe('1747'));
    skrivFelt('1748');
    await act(async () => { fireEvent.click(gem()); });
    expect(screen.getByTestId('kvittering-tekst').closest('[data-kvittering]')!.textContent).not.toContain('Leveårene');
  });
  test('»Hvilken bog?« siger den bog, teksten er fra, ikke rækkens egen udgave', async () => {
    const fra1939 = { over: { kilder: [{ sourceId: 7, sourceUdgave: 'DAA 1939' }] }, raekke: { source_id: 7, source_label: 'DAA 1939' } };
    mocks.hentSamlet.mockResolvedValue(data([TITEL, { id: 900305, fact: 900205, type: 'titel', vaerdi: 'lensgreve', ...fra1939 }]));
    await ret('Titel');
    await act(async () => { fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' })); });
    const valg = within(panel().getByRole('group', { name: 'Hvilken bog?' })).getAllByRole('radio');
    expect(valg.map((r) => r.closest('label')!.textContent)).toEqual(['DAA 2018-20', 'DAA 1939']);
  });
});

test('kan fakta ikke hentes igen, siger beskeden det, og ikke at oplysningen er ændret', async () => {
  const uden = data([TITEL]);
  mocks.hentSamlet.mockResolvedValueOnce(data([TITEL])).mockResolvedValue({ ...uden, detail: { ...uden.detail, faktaInput: null } });
  skriv = () => fejl('PAASTAND_DRIFT');
  await laestForkert('Titel', 'lensgreve');
  skrivFelt('lensbaron');
  await act(async () => { fireEvent.click(gem()); });
  const besked = await screen.findByRole('alert', { name: 'Formularen er lukket' });
  expect(besked.textContent).toContain('»Ret: Titel« blev lukket, fordi personens oplysninger ikke kunne hentes.');
  expect(besked.textContent).toContain('lensbaron');
});

describe('fortrydelse, mens der er skrevet noget', () => {
  // En handling, der ændrer slægtsmodellen: siden hentes forfra, og formularen forsvinder med den.
  const barn = () => saet({ id: 900801, handling: 'red_tilfoej_barn', operation: 'red_tilfoej_barn', poster: [post(Number(NY), 'Henrik Eksempel')] });
  const fortrudt = () => kald('red_fortryd_change_set');
  async function spoergsmaalet(klik: () => void) {
    klik();
    const ja = screen.queryByRole('button', { name: /^Fortryd hele/ });
    if (ja) fireEvent.click(ja);
    await screen.findByRole('button', { name: 'Forlad uden at gemme' });
  }
  async function medSkrevetTekst() {
    historik = [barn()];
    mocks.hentSamlet.mockResolvedValue(data([TITEL]));
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
  }
  async function blivSaaForlad(klik: () => void) {
    await spoergsmaalet(klik);
    fireEvent.click(screen.getByRole('button', { name: 'Bliv' }));
    expect(felt().value).toBe('lensbaron');
    expect(fortrudt()).toHaveLength(0);
    await spoergsmaalet(klik);
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Forlad uden at gemme' })); });
    await waitFor(() => expect(fortrudt()).toHaveLength(1));
  }
  test('fra Historik: der spørges først, og »Bliv« beholder teksten', async () => {
    await medSkrevetTekst();
    const knapper = await screen.findAllByRole('button', { name: 'Fortryd' });
    await blivSaaForlad(() => fireEvent.click(knapper[0]));
  });
  test('fra kvitteringen: der spørges først, og »Bliv« beholder teksten', async () => {
    historik = [barn()];
    mocks.hentSamlet.mockResolvedValue(data([TITEL]));
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
    await act(async () => { fireEvent.click(gem()); });
    await waitFor(() => expect(lukket()).toBe(true));
    fireEvent.click(liv().getByRole('button', { name: 'Ret Titel' }));
    await act(async () => { fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' })); });
    await waitFor(() => expect(felt().value).toBe('lensgreve'));
    skrivFelt('lensbaron');
    const boks = () => within(screen.getByTestId('kvittering-tekst').closest<HTMLElement>('[data-kvittering]')!);
    await blivSaaForlad(() => fireEvent.click(boks().getByRole('button', { name: 'Fortryd' })));
  });
});

describe('en udskudt fortrydelse', () => {
  const sag = (over: Parameters<typeof saet>[0]) => saet({ id: 900801, poster: [post(Number(NY), 'Henrik Eksempel')], ...over });
  const tekstsag = () => sag({ handling: 'red_publicer_record', operation: 'red_publicer_record', tekstpublicering: [{
    event_id: 'h-1', event_type: 'publish', kan_fortrydes: true, blokering: null, source_record_ref: null,
    legacy_publication_ref: 'eksempel-overgang' } as never] });
  const skrevetMedKvittering = async () => {
    mocks.hentSamlet.mockResolvedValue(data([TITEL]));
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
    await act(async () => { fireEvent.click(gem()); });
    await waitFor(() => expect(lukket()).toBe(true));
    fireEvent.click(liv().getByRole('button', { name: 'Ret Titel' }));
    await act(async () => { fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' })); });
    await waitFor(() => expect(felt().value).toBe('lensgreve'));
    skrivFelt('lensbaron');
    // Kvitteringen har ingen »Fortryd« for en tekstpublicering; den fortrydes i historikken, mens kvitteringen står.
    const knap = (await screen.findAllByRole('button', { name: 'Fortryd' }))[0];
    return async () => { await act(async () => { fireEvent.click(knap.isConnected ? knap : screen.getAllByRole('button', { name: 'Fortryd' })[0]); }); };
  };

  test('konflikt efter »Forlad uden at gemme«: redaktøren får det at vide', async () => {
    historik = [sag({ handling: 'red_tilfoej_barn', operation: 'red_tilfoej_barn' })];
    mocks.hentSamlet.mockResolvedValue(data([TITEL]));
    skriv = (navn) => (navn === 'red_fortryd_change_set' ? fejl('Fortrydelsen er afvist (brug force)') : ok);
    await laestForkert('Titel', 'lensgreve');
    skrivFelt('lensbaron');
    fireEvent.click((await screen.findAllByRole('button', { name: 'Fortryd' }))[0]);
    await act(async () => { fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' })); });
    expect(await screen.findByText('Noget nyere rører det samme. Tryk »Fortryd« i historikken igen for at vælge.')).toBeTruthy();
    expect(kald('red_fortryd_change_set')).toHaveLength(1);
  });
  test('tekstpublicering, mens kvitteringen står: »Bliv« beholder kvitteringen, »Forlad« fortryder', async () => {
    historik = [tekstsag()];
    const fortryd = await skrevetMedKvittering();
    const tekst = screen.getByTestId('kvittering-tekst').textContent;
    await fortryd();
    fireEvent.click(await screen.findByRole('button', { name: 'Bliv' }));
    expect(screen.getByTestId('kvittering-tekst').textContent).toBe(tekst);
    expect(felt().value).toBe('lensbaron');
    expect(kald('red_fortryd_person_narrative_publication_event')).toHaveLength(0);
    await fortryd();
    await act(async () => { fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' })); });
    await waitFor(() => expect(kald('red_fortryd_person_narrative_publication_event')).toHaveLength(1));
  });
});

describe('arkets vej og bogens tekst', () => {
  const MED_TEKST = { id: 900301, fact: 900201, vaerdi: '1702' };
  test('kun tekst, ingen dato: lukket med grunden, og intet kan gemmes', async () => {
    mocks.hentSamlet.mockResolvedValue(data([{ ...MED_TEKST, vaerdi: 'i Eksempelby', over: { vaerdiTekst: 'i Eksempelby', dateRaw: null } }]));
    ark = gitter({ foedsel_raw: null });
    await laestForkert();
    expect(await panel().findByText(/Bogen har ingen dato her, og teksten kan ikke rettes for fødsel og død/)).toBeTruthy();
    expect(panel().queryByRole('textbox')).toBeNull();
  });
  test('både tekst og dato: det siges, at kun datoen kan rettes her', async () => {
    mocks.hentSamlet.mockResolvedValue(data([{ ...MED_TEKST, vaerdi: 'i Eksempelby', over: { vaerdiTekst: 'i Eksempelby', dateRaw: '1702' } }]));
    await laestForkert('Født', '1702');
    expect(panel().getByText('Kun datoen kan rettes her, ikke teksten.')).toBeTruthy();
  });
  test('arket må ikke rette den rigtige påstand: påstandsvejen', async () => {
    ark = gitter({ kan_rettes: { navn: true, foedsel: false, doed: true, koen: true } });
    await laestForkert('Født', '1702');
    skrivFelt('1703');
    fireEvent.click(gem());
    await waitFor(() => expect(kald('red_ret_ocr_paastand')).toHaveLength(1));
    expect(kald('red_ret_ocr_felt')).toHaveLength(0);
  });
  test('en fødsel med to bøger som kilde, arket dækker ikke: grunden står i formularen', async () => {
    mocks.hentSamlet.mockResolvedValue(data([{ ...MED_TEKST, over: { kilder: [{ sourceId: 7 }, { sourceId: 8 }] } }]));
    ark = gitter({ foedsel_assertion_id: 900399 });
    await laestForkert();
    expect(await panel().findByText(KILDE)).toBeTruthy();
    expect(panel().queryByRole('textbox')).toBeNull();
  });
});

describe('et svar, mens et spørgsmål står åbent', () => {
  async function gemOgSpoerg(skift: () => void) {
    const svar = udskudt<unknown>();
    skriv = () => svar.loefte;
    skrivFelt('lensbaron');
    fireEvent.click(gem());
    skift();
    await screen.findByRole('button', { name: 'Forlad uden at gemme' });
    await act(async () => { svar.loes(ok); });
    expect(screen.queryByRole('button', { name: 'Forlad uden at gemme' })).toBeNull();
  }
  test('en anden linje: dens panel åbner og bliver stående', async () => {
    mocks.hentSamlet.mockResolvedValue(data([FOEDT, TITEL]));
    await laestForkert('Titel', 'lensgreve');
    await gemOgSpoerg(() => fireEvent.click(liv().getByRole('button', { name: 'Ret Født' })));
    expect(screen.getByRole('dialog', { name: 'Ret: Født' })).toBeTruthy();
  });
  test('en anden bog i samme panel: den vælges, og panelet bliver', async () => {
    mocks.hentSamlet.mockResolvedValue(data([TITEL, { id: 900303, fact: 900203, type: 'titel', vaerdi: 'lensgreve', person: GAMMEL }]));
    await ret('Titel');
    fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' }));
    fireEvent.click(panel().getByRole('radio', { name: 'DAA 2018-20' }));
    await waitFor(() => expect(felt().value).toBe('lensgreve'));
    await gemOgSpoerg(() => fireEvent.click(panel().getByRole('radio', { name: 'DAA 1939' })));
    expect((panel().getByRole('radio', { name: 'DAA 1939' }) as HTMLInputElement).checked).toBe(true);
    await waitFor(() => expect(felt().value).toBe('lensgreve'));
  });
});

describe('når oplysningen ændrer sig under formularen', () => {
  const skrivOgGem = async () => {
    skrivFelt('lensbaron');
    await act(async () => { fireEvent.click(gem()); });
  };
  test('påstandsvejen viser kun formularens sætning, ikke også arbejdsbordets fejl', async () => {
    mocks.hentSamlet.mockResolvedValueOnce(data([TITEL])).mockResolvedValue(data([{ ...TITEL, vaerdi: 'greve' }]));
    skriv = () => fejl('PAASTAND_DRIFT');
    await laestForkert('Titel', 'lensgreve');
    await skrivOgGem();
    expect(await panel().findByText(DRIFT)).toBeTruthy();
    expect(screen.queryByText(/Påstanden er ændret siden indlæsning/)).toBeNull();
  });
  test('kan siden ikke hentes igen, loves det ikke', async () => {
    mocks.hentSamlet.mockResolvedValueOnce(data([TITEL])).mockRejectedValue(new Error('afbrudt'));
    skriv = () => fejl('PAASTAND_DRIFT');
    await laestForkert('Titel', 'lensgreve');
    await skrivOgGem();
    expect(await panel().findByText('Oplysningen er ændret imens, men siden kunne ikke hentes igen. Tryk på »Prøv igen«, før du retter.')).toBeTruthy();
    expect(panel().queryByText(DRIFT)).toBeNull();
    expect(felt().value).toBe('lensbaron');
    // Mens der hentes, hedder knappen »Henter…«, så der henvises ikke til den.
    const igen = udskudt<ReturnType<typeof data>>();
    mocks.hentSamlet.mockReturnValue(igen.loefte);
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(panel().queryByText(/»Prøv igen«/)).toBeNull();
    expect(panel().getByText('Oplysningen er ændret imens. Siden hentes igen…')).toBeTruthy();
    await act(async () => { igen.loes(data([{ ...TITEL, vaerdi: 'greve' }])); });
    expect(panel().getByText(DRIFT)).toBeTruthy();
  });
  test('linjen er blevet omstridt: den rigtige grund, og det skrevne kan stadig læses', async () => {
    const efter = data([TITEL]);
    efter.detail.faktaInput!.rows.forEach((r) => { r.conclusion_status = 'omstridt'; });
    mocks.hentSamlet.mockResolvedValueOnce(data([TITEL])).mockResolvedValue(efter);
    skriv = () => fejl('PAASTAND_DRIFT');
    await laestForkert('Titel', 'lensgreve');
    await skrivOgGem();
    expect(await panel().findByText(/er nu omstridt/)).toBeTruthy();
    expect(panel().queryByText(/før redaktionens oplysninger er hentet/)).toBeNull();
    expect(panel().getByText(/lensbaron/)).toBeTruthy();
  });
  test('den valgte bogs oplysning forsvinder, og én er tilbage: teksten skjules ikke, og bogen kan vælges', async () => {
    const gl = { id: 900303, fact: 900203, type: 'titel', vaerdi: 'lensgreve', person: GAMMEL };
    mocks.hentSamlet.mockResolvedValueOnce(data([TITEL, gl])).mockResolvedValue(data([gl]));
    skriv = () => fejl('PAASTAND_DRIFT');
    await ret('Titel');
    fireEvent.click(panel().getByRole('radio', { name: 'Vi har læst bogen forkert' }));
    fireEvent.click(panel().getByRole('radio', { name: 'DAA 2018-20' }));
    await waitFor(() => expect(felt().value).toBe('lensgreve'));
    await skrivOgGem();
    await waitFor(() => expect(panel().getByText(/lensbaron/)).toBeTruthy());
    expect(panel().getByRole('radio', { name: 'DAA 1939' })).toBeTruthy();
  });
});

describe('tilgængelighed', () => {
  const TO = [TITEL, { id: 900307, fact: 900207, type: 'titel', vaerdi: 'kammerherre' }];
  test('flere linjer med samme navn skelnes på værdien', async () => {
    mocks.hentSamlet.mockResolvedValue(data(TO));
    await ret('Titel: kammerherre');
    expect(liv().getByRole('button', { name: 'Ret Titel: lensgreve' })).toBeTruthy();
    expect(screen.getByRole('dialog', { name: 'Ret: Titel: kammerherre' })).toBeTruthy();
  });
  const bredde = (px: number) => vi.stubGlobal('matchMedia', (q: string) => ({ matches: px <= Number(/max-width: (\d+)px/.exec(q)![1]), addEventListener() {}, removeEventListener() {} }));
  test.each([['bred', 1100, false], ['smal', 500, true]] as [string, number, boolean][])('%s skærm: Tab holdes kun inde i arket', async (_n, px, holdes) => {
    bredde(px);
    await ret();
    const d = screen.getByRole('dialog', { name: 'Ret: Født' });
    expect(d.getAttribute('aria-modal')).toBe(holdes ? 'true' : null);
    expect(d.contains(document.activeElement)).toBe(true);
    screen.getByRole('button', { name: 'Samlet' }).focus(); // uden for panelet
    const tab = new KeyboardEvent('keydown', { key: 'Tab', bubbles: true, cancelable: true });
    act(() => { document.dispatchEvent(tab); });
    expect(tab.defaultPrevented).toBe(holdes);
    vi.unstubAllGlobals();
  });
});

describe('gentjekValg', () => {
  const maal = { personId: NY, factId: '900202', valgtAssertionId: '900302' };
  const svar = (valgt: number | null) => ({ koen: null, felter: { titel: [{ factId: 900202, konklusionAssertionId: valgt, oplysninger: [] }] } });
  test('uaendret, når påstanden stadig er den valgte; ellers aendret', async () => {
    mocks.fetchPersonEvidence.mockResolvedValue(svar(900302));
    expect(await gentjekValg(maal)).toBe('uaendret');
    mocks.fetchPersonEvidence.mockResolvedValue(svar(900399));
    expect(await gentjekValg(maal)).toBe('aendret');
    mocks.fetchPersonEvidence.mockResolvedValue({ koen: null, felter: {} });
    expect(await gentjekValg(maal)).toBe('aendret');
    expect(mocks.fetchPersonEvidence).toHaveBeenLastCalledWith(NY);
  });
});
