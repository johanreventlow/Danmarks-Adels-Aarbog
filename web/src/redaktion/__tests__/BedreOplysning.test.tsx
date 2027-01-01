// @vitest-environment jsdom
// »Jeg har en bedre oplysning« og »Tilføj« på den samlede side (#552). Arbejdsbordet og skrivevejen er de rigtige; kun
// `supabase.rpc` og læsningerne er mocket. Opdigtede data.
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import { LAESER_TEKST, type LaeserVirkning, type LivsRaekke, type PublicPersonFactRow } from '@daa/core';
import type { FeltEvidens } from '../../data/redaktionRead';
import { rpcSvar } from '../../test/rpcSvar';

const mocks = vi.hoisted(() => ({ rpc: vi.fn(), currentSession: vi.fn(), loadModel: vi.fn(), hentSamlet: vi.fn(), hentPersonStatus: vi.fn(), fetchPersonEvidence: vi.fn(),
  authCb: null as null | ((event: string, userId: string | null) => void) }));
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
  fetchRedaktionPersoner: vi.fn(async () => ['900001', '900002'].map((id) => ({ id, navn: 'Henrik Eksempel', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }))),
  fetchSources: vi.fn(async () => [
    { id: 8, slags: 'DAA-udgave', titel: null, udgave: 'DAA 2018-20', aar: 2018 }, { id: 7, slags: 'DAA-udgave', titel: null, udgave: 'DAA 1939', aar: 1939 },
    { id: 900011, slags: 'kirkebog', titel: 'Eksempel Kirkebog', udgave: null, aar: null }]),
  fetchPersonEvidence: mocks.fetchPersonEvidence,
  fetchPersonNarrativeRecords: vi.fn(async () => ({ records: [], legacyPublications: [] })),
}));
vi.mock('../../data/model', async (o) => ({ ...(await o<typeof import('../../data/model')>()), loadModel: mocks.loadModel }));
vi.mock('../samletData', async (o) => ({ ...(await o<typeof import('../samletData')>()), hentSamlet: mocks.hentSamlet, hentPersonStatus: mocks.hentPersonStatus }));

import Redaktion from '../../Redaktion';
import { feltForFaktatype } from '../samletData';
import { tilfoejbareFelter } from '../svar/Tilfoej';
import { laeserGrundlag, svarTekst } from '../laeserneSer';
import { slaaOevetilstandTil } from '../../test/oevetilstand';
import { GAMMEL, NY, U1939, U2018, model, raekke, redaktoerens, samlet, udskudt } from './fixtur';

const DRIFT = 'Oplysningen er ændret imens. Siden er hentet igen, så se på den, før du retter.';
type Valg = Partial<PublicPersonFactRow>;
/** Fødsel og død som importen gemmer dem: datoen i date_raw med grænser. */
const dato = (person: string, type: string, aar: string, fact: number, over: Valg = {}) =>
  raekke(person, type, null as never, { fact_id: fact, assertion_id: fact + 100, date_raw: aar, date_min: `${aar}-01-01`, date_max: `${aar}-12-31`, ...over });
const tekst = (person: string, type: string, v: string, fact: number, over: Valg = {}) => raekke(person, type, v, { fact_id: fact, assertion_id: fact + 100, ...over });
const liv = (over: Partial<LivsRaekke>[] = []): LivsRaekke[] => [NY, GAMMEL].map((id, i) => ({ id, foedt: null, doed: null, floruit: null, ...over[i] }));

/** Rækkerne som både læserens fakta og redaktionens evidens. Rækker uden kilde er redaktørens egne. */
function data(rows: PublicPersonFactRow[], livsraekker = liv()) {
  const evidens = new Map<string, FeltEvidens[]>([[NY, []], [GAMMEL, []]]);
  const egne = new Set<string>();
  for (const r of rows) {
    if (r.source_id === null) egne.add(String(r.assertion_id));
    const liste = evidens.get(String(r.person_id))!;
    let f = liste.find((x) => x.factId === r.fact_id);
    if (!f) liste.push(f = { felt: feltForFaktatype(r.faktatype)!, faktatype: r.faktatype, factId: Number(r.fact_id), konklusionAssertionId: null, oplysninger: [], uenig: false, stedId: null, stedNavn: null });
    if (r.chosen) f.konklusionAssertionId = Number(r.assertion_id);
    f.oplysninger.push({ assertionId: Number(r.assertion_id), vaerdi: r.vaerdi_tekst ?? r.date_raw ?? '', vaerdiTekst: r.vaerdi_tekst, dateRaw: r.date_raw,
      kilder: r.source_id === null ? [] : [{ sourceId: Number(r.source_id) }], erKonklusion: r.chosen, uforanderlig: r.source_id !== null });
  }
  return samlet(rows, { evidens, egne, livsraekker });
}

let faktaSvar: () => unknown;
let skriv: () => unknown;
let fundne: number; // sæt, databasen finder for en handling, hvis svar er tabt
const ok = { data: null, error: null };
/** Siden viser disse rækker, og genlæsningen før »Gem« ser de samme. */
function vis(rows: PublicPersonFactRow[], livsraekker?: LivsRaekke[]) {
  mocks.hentSamlet.mockImplementation(async () => data(rows, livsraekker));
  faktaSvar = () => ({ data: rows, error: null });
  mocks.fetchPersonEvidence.mockImplementation(async (id: string) => ({ felter: { alle: data(rows).evidens!.get(id)! }, koen: null }));
}

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  skriv = () => ok;
  fundne = 0;
  mocks.rpc.mockImplementation((navn: string) => rpcSvar((navn === 'red_historik' ? { data: { saet: [], naeste_foer_id: null }, error: null }
    : navn === 'red_min_handling' ? { data: { saet: [], antal: fundne }, error: null }
      : navn === 'red_person_grid_udsnit' ? { data: [], error: null }
        : navn === 'public_person_facts' ? faktaSvar() : skriv()) as never));
  mocks.currentSession.mockResolvedValue({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' });
  mocks.loadModel.mockImplementation(async (o?: { collapse?: boolean }) => (o?.collapse === false ? null : model()));
  mocks.hentPersonStatus.mockImplementation(async (ids: string[]) => ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false })));
  window.history.pushState(null, '', `/redaktion/person/${NY}/samlet`);
});
afterEach(() => vi.restoreAllMocks());

const kald = (navn: string) => mocks.rpc.mock.calls.filter((c) => c[0] === navn);
const skrivninger = () => mocks.rpc.mock.calls.map((c) => String(c[0])).filter((n) => /^red_(edit|opret|upsert|ret)_/.test(n));
const sektion = () => within(screen.getByRole('region', { name: 'Liv' }));
const panel = () => within(screen.getByRole('dialog', { name: /^(Ret:|Tilføj)/ }));
const lukket = () => screen.queryByRole('dialog', { name: /^(Ret:|Tilføj)/ }) === null;
const gem = () => panel().getByRole('button', { name: 'Gem' });
const kanGemme = () => gem().getAttribute('aria-disabled') === 'false';
const saet = (label: string, v: string) => fireEvent.change(panel().getByLabelText(label), { target: { value: v } });
const oplysning = () => panel().getByLabelText('Oplysning') as HTMLInputElement;
const laeserne = () => screen.getByTestId('laeserne-ser').textContent;
const venterLaeserne = (tekst: string) => waitFor(() => expect(laeserne()).toContain(tekst)); // regnes, når der har været stille lidt
const klikGem = () => act(async () => { fireEvent.click(gem()); });
const kvittering = () => screen.getByTestId('kvittering-tekst').closest<HTMLElement>('[data-kvittering]')!.textContent!;
const svar = (navn: string) => panel().getByRole('radio', { name: navn }) as HTMLInputElement;

async function aabn(linje: string) {
  render(<Redaktion />);
  await screen.findByRole('region', { name: 'Liv' });
  fireEvent.click(sektion().getByRole('button', { name: `Ret ${linje}` }));
}
async function bedre(linje: string) {
  await aabn(linje);
  await act(async () => { fireEvent.click(svar('Jeg har en bedre oplysning')); });
}
async function aabnTilfoej(felt?: string) {
  render(<Redaktion />);
  await screen.findByRole('region', { name: 'Liv' });
  fireEvent.click(sektion().getByRole('button', { name: 'Tilføj en oplysning' }));
  if (felt) fireEvent.change(panel().getByLabelText('Hvad vil du tilføje?'), { target: { value: felt } });
}
const note = (v = 'Eksempelbrev 1') => fireEvent.change(panel().getByLabelText(/^Note \(/), { target: { value: v } });

const DOED = dato(NY, 'død', '1747', 900201);
const DOED_GL = dato(GAMMEL, 'død', '1741', 900202);
const TITEL = tekst(NY, 'titel', 'lensgreve', 900203);

describe('hvad rettelsen rammer', () => {
  test('to_tekster_ved_kildefelt: noten ses aldrig, og en registreret kilde ses', async () => {
    vis([DOED, DOED_GL]);
    await bedre('Død');
    expect(panel().getByLabelText('Note (vises ikke på siden — skriv intet fortroligt)')).toBeTruthy();
    expect(panel().getByText('Læserne ser oplysningen. Noten vises ikke på siden.')).toBeTruthy();
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '900011' } });
    expect(panel().getByLabelText('Note (vises ikke på siden — skriv intet fortroligt)')).toBeTruthy();
    expect(panel().getByText('Læserne ser kilden, når oplysningen står som redaktionens')).toBeTruthy();
  });
  test('kalder_den_valgte: red_edit_oplysning på den valgte påstand, med datogrænser og kilde', async () => {
    vis([DOED, DOED_GL]);
    await bedre('Død');
    expect(oplysning().value).toBe('1747');
    saet('Oplysning', '1748');
    expect(panel().getByText('Forstået som år 1748')).toBeTruthy();
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '900011' } });
    saet('Trykt side', '12');
    await klikGem();
    await waitFor(() => expect(lukket()).toBe(true));
    expect(kald('red_edit_oplysning')[0][1]).toMatchObject({ p_assertion_id: 900301, p_vaerdi: '1748', p_date_raw: '1748', p_date_min: '1748-01-01', p_date_max: '1748-12-31',
      p_source_id: 900011, p_side_trykt: '12' });
    expect(skrivninger()).toEqual(['red_edit_oplysning']);
  });
  test('to_fakta_samme_raekke_vaelges_foerst: ens værdier kan skelnes, og svaret gælder den valgte', async () => {
    vis([TITEL, tekst(NY, 'titel', 'lensgreve', 900204)]);
    await bedre('Titel');
    expect(panel().queryByLabelText('Oplysning')).toBeNull();
    fireEvent.click(panel().getByRole('radio', { name: 'DAA 2018-20: lensgreve (nr. 2)' }));
    saet('Oplysning', 'greve');
    note();
    await klikGem();
    expect(kald('red_edit_oplysning')[0][1]).toMatchObject({ p_assertion_id: 900304, p_vaerdi: 'greve', p_kilde_fritekst: 'Eksempelbrev 1' });
  });
  test('det valgte faktum forsvinder: valget glemmes, og det skrevne bliver', async () => {
    const [b, c] = [tekst(NY, 'titel', 'lensgreve', 900204), tekst(NY, 'titel', 'lensgreve', 900205)];
    vis([TITEL, b, c]);
    await bedre('Titel');
    fireEvent.click(panel().getByRole('radio', { name: /nr\. 3/ }));
    saet('Oplysning', 'greve');
    note();
    vis([TITEL, b]);
    await klikGem();
    expect(skrivninger()).toEqual([]);
    expect(await panel().findByText('Det, du skrev: greve · Eksempelbrev 1')).toBeTruthy();
    expect(panel().getAllByRole('radio', { name: /lensgreve/ }).some((r) => (r as HTMLInputElement).checked)).toBe(false);
    fireEvent.click(panel().getByRole('radio', { name: /nr\. 1/ }));
    expect(oplysning().value).toBe('greve');
  });
  test('valg_aendret_imens: intet sendes, siden hentes igen, og teksten bliver', async () => {
    vis([DOED]);
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    const ny = [{ ...DOED, chosen: false }, dato(NY, 'død', '1749', 900201, { assertion_id: 900399 })];
    vis(ny);
    await klikGem();
    expect(await panel().findByText(DRIFT)).toBeTruthy();
    expect(skrivninger()).toEqual([]);
    expect(mocks.hentSamlet).toHaveBeenCalledTimes(2);
    expect(oplysning().value).toBe('1748');
    await klikGem();
    expect(kald('red_edit_oplysning')[0][1]).toMatchObject({ p_assertion_id: 900399 });
  });
  test('kun_i_aeldre_doed_opretter_paa_nyeste', async () => {
    vis([DOED_GL]);
    await bedre('Død');
    expect(oplysning().value).toBe('');
    saet('Oplysning', '1742');
    note();
    await klikGem();
    await waitFor(() => expect(lukket()).toBe(true));
    expect(kald('red_opret_fakta')[0][1]).toMatchObject({ p_subjekt_type: 'person', p_subjekt_id: Number(NY), p_faktatype: 'død', p_vaerdi: '1742', p_date_raw: '1742', p_date_min: '1742-01-01' });
    expect(skrivninger()).toEqual(['red_opret_fakta']);
  });
  test('opret fra »bedre oplysning«: har nyeste fået en død imens, sendes intet', async () => {
    vis([DOED_GL]);
    await bedre('Død');
    saet('Oplysning', '1742');
    note();
    vis([DOED_GL, DOED]);
    await klikGem();
    expect(await panel().findByText(DRIFT)).toBeTruthy();
    expect(skrivninger()).toEqual([]);
    expect(oplysning().value).toBe('1742');
  });
  test('kun_i_aeldre_begravelse_retter_den_aeldre; værdi og dato har hver sit felt', async () => {
    vis([DOED, tekst(GAMMEL, 'begravelse', 'Eksempel Kirke', 900206, { date_raw: '1741', date_min: '1741-01-01', date_max: '1741-12-31' })]);
    await bedre('Begravet');
    saet('Oplysning', 'Eksempel Klosterkirke');
    expect((panel().getByLabelText('Dato') as HTMLInputElement).value).toBe('1741');
    expect(panel().getByText(/Forstået som år 1741 \(uændret\)/)).toBeTruthy();
    note();
    await klikGem();
    expect(kald('red_edit_oplysning')[0][1]).toMatchObject({ p_assertion_id: 900306, p_vaerdi: 'Eksempel Klosterkirke', p_date_raw: '1741' });
  });
  // #883: bogens ord med læste grænser har ingen datotekst. Databasen giver nye ord uden dato ingen grænser.
  test.each([['begravelse', 'Begravet', 'begr. s.m. i Prøvelund'], ['dåb', 'Døbt', 'døbt s.m. i Prøvelund']])(
    'laeste_graenser_%s: datofeltet findes, og tomt felt siger, hvad der sker', async (type, linje, ord) => {
      vis([DOED, tekst(NY, type, ord, 900207, { date_min: '1747-05-03', date_max: '1747-05-09' })]);
      await bedre(linje);
      expect((panel().getByLabelText('Dato') as HTMLInputElement).value).toBe('');
      const besked = /Skriv datoen i datofeltet, hvis du ændrer ordene\. Ellers tæller oplysningen ikke med i »nævnt«-år\./;
      expect(panel().getByText(besked)).toBeTruthy();
      saet('Oplysning', 'begr. i Pilelund');
      note();
      await klikGem();
      expect(kald('red_edit_oplysning')[0][1]).toMatchObject({ p_assertion_id: 900307, p_vaerdi: 'begr. i Pilelund' });
      expect(kald('red_edit_oplysning')[0][1]).not.toHaveProperty('p_date_raw');
    });
  test('en_dekorations_graenser_er_ikke_laest_ud_af_ordene: ingen advarsel, for databasen beholder dem', async () => {
    vis([DOED, tekst(NY, 'dekoration', 'Ridder af den opdigtede Stjerne', 900207, { date_min: '1747-05-03', date_max: '1747-05-09' })]);
    await bedre('Dekoration');
    expect((panel().getByLabelText('Dato') as HTMLInputElement).value).toBe('');
    expect(panel().queryByText(/Skriv datoen i datofeltet, hvis du ændrer ordene/)).toBeNull();
  });
});

describe('kilden', () => {
  test('kilde_kraeves, og daa_uden_valg_om_bogens_ord_kan_ikke_gemmes', async () => {
    vis([DOED]);
    await bedre('Død');
    saet('Oplysning', '1748');
    expect(kanGemme()).toBe(false);
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '7' } });
    expect(kanGemme()).toBe(false);
    fireEvent.click(gem());
    fireEvent.click(panel().getByRole('radio', { name: 'Min vurdering, med henvisning til bogen' }));
    expect(kanGemme()).toBe(true);
    expect(skrivninger()).toEqual([]);
  });
  test('samme_udgave_bogens_ord_skifter: til læsefejl uden spørgsmål, med værdien', async () => {
    vis([TITEL]);
    await bedre('Titel');
    saet('Oplysning', 'lensbaron');
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '8' } });
    fireEvent.click(panel().getByRole('radio', { name: 'Bogen siger dette (rettet læsning)' }));
    expect(screen.queryByRole('button', { name: 'Forlad uden at gemme' })).toBeNull();
    expect(svar('Vi har læst bogen forkert').checked).toBe(true);
    expect(document.activeElement).toBe(svar('Vi har læst bogen forkert'));
    expect(panel().getByText('Her står bogens egne ord. Er de afskrevet forkert, rettes afskriften her. Det, du skrev, er taget med.')).toBeTruthy();
    await waitFor(() => expect((panel().getByLabelText('Sådan står det i bogen') as HTMLInputElement).value).toBe('lensbaron'));
    await klikGem();
    expect(kald('red_ret_ocr_paastand')[0][1]).toMatchObject({ p_assertion_id: 900303, p_ny: { vaerdi_tekst: 'lensbaron' } });
  });
  test.each([['anden bog, anden værdi', [DOED, DOED_GL], '1742'], ['den ældre bog alene, anden værdi', [DOED_GL], '1742']] as [string, PublicPersonFactRow[], string][])(
    'bogens ord, %s: læsefejl i DEN bog', async (_n, rows, vaerdi) => {
      vis(rows);
      await bedre('Død');
      saet('Oplysning', vaerdi);
      bogensOrd('7');
      expect(svar('Vi har læst bogen forkert').checked).toBe(true);
      await waitFor(() => expect(iBogen()).toBe(vaerdi));
      await klikGem();
      expect(kald('red_ret_ocr_paastand')[0][1]).toMatchObject({ p_assertion_id: 900302, p_ny: { date_raw: vaerdi } });
    });
  test.each([['anden bog', [DOED, DOED_GL], 'red_edit_oplysning'], ['opret', [DOED_GL], 'red_opret_fakta']] as [string, PublicPersonFactRow[], string][])(
    'bogens ord med bogens egen værdi, %s: gemmes og skifter ikke', async (_n, rows, rpc) => {
      vis(rows);
      await bedre('Død');
      saet('Oplysning', '1741');
      bogensOrd('7');
      expect(svar('Jeg har en bedre oplysning').checked).toBe(true);
      expect(kanGemme()).toBe(true);
      await klikGem();
      expect(skrivninger()).toEqual([rpc]);
      expect(kald(rpc)[0][1]).toMatchObject({ p_source_id: 7, p_bogens_ord: true });
    });
  test('vælges kilden først, skiftes der ikke: skrives bogens værdi derefter, kan der gemmes', async () => {
    vis([DOED, DOED_GL]);
    await bedre('Død');
    bogensOrd('7');
    expect(svar('Jeg har en bedre oplysning').checked).toBe(true);
    expect(kanGemme()).toBe(false);
    expect(panel().getByRole('button', { name: 'Ret læsefejlen' })).toBeTruthy();
    saet('Oplysning', '1741');
    expect(svar('Jeg har en bedre oplysning').checked).toBe(true);
    expect(screen.queryByRole('button', { name: 'Forlad uden at gemme' })).toBeNull();
    expect(kanGemme()).toBe(true);
    await klikGem();
    expect(kald('red_edit_oplysning')[0][1]).toMatchObject({ p_source_id: 7, p_bogens_ord: true });
  });
  test('er værdien urørt, tager »Ret læsefejlen« intet med: formularen åbner med den bogs egen værdi', async () => {
    vis([DOED, DOED_GL]);
    await bedre('Død');
    bogensOrd('7');
    fireEvent.click(panel().getByRole('button', { name: 'Ret læsefejlen' }));
    await waitFor(() => expect(iBogen()).toBe('1741'));
    expect(screen.queryByText(/Du skrev også/)).toBeNull();
    expect(kanGemme()).toBe(false);
  });
  test('er kun datoen rørt, følger den anden bogs urørte tekst ikke med', async () => {
    vis([tekst(NY, 'begravelse', 'Eksempel Kirke', 900206, { date_raw: '1747' }), tekst(GAMMEL, 'begravelse', 'Eksempel Kapel', 900207, { date_raw: '1741' })]);
    await bedre('Begravet');
    saet('Dato', '1742');
    bogensOrd('7');
    await waitFor(() => expect(iBogen()).toBe('1742'));
    expect(screen.queryByText(/Du skrev også/)).toBeNull();
  });
  test('har rækken en udgave, men ingen henvisning til den, er bogens egen værdi ingen læsefejl', async () => {
    vis([{ ...DOED, source_id: 900011, source_label: 'Eksempel Kirkebog' }]);
    await bedre('Død');
    bogensOrd('8');
    expect(svar('Jeg har en bedre oplysning').checked).toBe(true);
    expect(kanGemme()).toBe(true);
  });
  test('fra visningen DAA 1939 med DAA 2018-20 som bogens ord: spærret, med vej til linjen i Samlet', async () => {
    vis([DOED, DOED_GL]);
    render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    fireEvent.click(sektion().getByRole('button', { name: 'Ret Død' }));
    fireEvent.click(svar('Jeg har en bedre oplysning'));
    saet('Oplysning', '1749');
    bogensOrd('8');
    expect(kanGemme()).toBe(false);
    expect(panel().queryByText(/har sin egen linje/)).toBeNull();
    expect(panel().getByText(/DAA 2018-20 står allerede med 1747\. Er det læst forkert, så ret det dér\./)).toBeTruthy();
    fireEvent.click(panel().getByRole('button', { name: 'Ret linjen »Død«' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    expect(screen.getByRole('button', { name: 'Samlet' }).getAttribute('aria-pressed')).toBe('true');
    expect(svar('Vi har læst bogen forkert').disabled).toBe(false);
    // Knappen, der åbnede, forsvandt med skiftet: fokus går til linjens knap i Samlet, ikke til toppen af siden.
    fireEvent.keyDown(panel().getByRole('button', { name: 'Luk' }), { key: 'Escape' });
    await waitFor(() => expect(document.activeElement).toBe(sektion().getByRole('button', { name: 'Ret Død' })));
  });
  test('skrives værdien efter kilden, spærres »Gem«, og knappen tager det skrevne med til læsefejlen', async () => {
    vis([DOED_GL]);
    await bedre('Død');
    bogensOrd('7');
    saet('Oplysning', '1742');
    expect(kanGemme()).toBe(false);
    expect(panel().getByText(/^Her står bogens egne ord\. Er de afskrevet forkert, rettes afskriften her\./)).toBeTruthy();
    fireEvent.click(panel().getByRole('button', { name: 'Ret læsefejlen' }));
    await waitFor(() => expect(iBogen()).toBe('1742'));
  });
  const bogensOrd = (kilde: string) => {
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: kilde } });
    fireEvent.click(panel().getByRole('radio', { name: 'Bogen siger dette (rettet læsning)' }));
  };
  const iBogen = () => (panel().getByLabelText('Sådan står det i bogen') as HTMLInputElement).value;
  test('læsefejl i en dato: datoen følger med', async () => {
    vis([DOED]);
    await bedre('Død');
    saet('Oplysning', '1748');
    bogensOrd('8');
    await waitFor(() => expect(iBogen()).toBe('1748'));
  });
  test('læsefejl i den ældre bog, når oplysningen kun står dér: bogens egen påstand rettes, og intet oprettes', async () => {
    vis([DOED_GL]);
    await bedre('Død');
    saet('Oplysning', '1742');
    bogensOrd('7');
    await waitFor(() => expect(iBogen()).toBe('1742'));
    await klikGem();
    expect(kald('red_ret_ocr_paastand')[0][1]).toMatchObject({ p_assertion_id: 900302, p_ny: { date_raw: '1742' } });
    expect(skrivninger()).toEqual(['red_ret_ocr_paastand']);
  });
  test('læsefejl i både tekst og dato: én ad gangen, og resten kan læses', async () => {
    vis([tekst(NY, 'begravelse', 'Eksempel Kirke', 900206, { date_raw: '1741' })]);
    await bedre('Begravet');
    saet('Oplysning', 'Eksempel Klosterkirke');
    saet('Dato', '1742');
    bogensOrd('8');
    await waitFor(() => expect(iBogen()).toBe('1742'));
    expect(panel().getByText('Tekst og dato rettes én ad gangen. Du skrev også: Eksempel Klosterkirke')).toBeTruthy();
  });
  test('dækker kvalitetsarket en død med både tekst og dato, vises den ændrede tekst, selv om kun datoen kan rettes', async () => {
    vis([{ ...DOED, vaerdi_tekst: 'i Eksempelby' }]);
    const foer = mocks.rpc.getMockImplementation()!;
    mocks.rpc.mockImplementation((navn: string) => (navn === 'red_person_grid_udsnit' ? rpcSvar({ data: [{ person_id: Number(NY), import_key: 'imp', record_key: 'rec', qa_koder: [],
      kan_rettes: { navn: true, foedsel: true, doed: true, koen: true }, doed_raw: '1747', doed_assertion_id: 900301, input_fingerprint: { doed: 'fp' } }], error: null } as never) : foer(navn)));
    await bedre('Død');
    saet('Oplysning', 'i Eksempelstad');
    bogensOrd('8');
    await waitFor(() => expect(iBogen()).toBe('1747'));
    expect(panel().getByText(/Du skrev også: i Eksempelstad/)).toBeTruthy();
  });
  test('er læsefejlens vej lukket, står grunden med link, og intet kan gemmes', async () => {
    const d = data([TITEL]);
    d.evidens!.get(NY)![0].oplysninger[0].kilder = [{ sourceId: 7 }, { sourceId: 8 }];
    vis([TITEL]);
    mocks.hentSamlet.mockResolvedValue(d);
    await bedre('Titel');
    saet('Oplysning', 'lensbaron');
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '8' } });
    fireEvent.click(panel().getByRole('radio', { name: 'Bogen siger dette (rettet læsning)' }));
    expect(panel().getByText(/^Her står bogens egne ord\. Kan ikke rettes som læsefejl her, fordi oplysningen har flere kilder eller ingen bog som kilde\./)).toBeTruthy();
    expect(panel().getByRole('link', { name: 'Ret den i den gamle visning.' }).getAttribute('href')).toBe(`/redaktion/person/${NY}`);
    expect(kanGemme()).toBe(false);
    expect(oplysning().value).toBe('lensbaron');
  });
  test('kildefejl_ved_feltet: databasens afvisning står ved kilden, og teksten bliver', async () => {
    vis([DOED]);
    skriv = () => ({ data: null, error: { message: 'KILDE_SIDE_UKENDT: Siden findes ikke i bogen.' } });
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    await klikGem();
    const kildefelt = panel().getByLabelText('Kilde').closest('fieldset')!;
    expect(within(kildefelt).getByRole('alert').textContent).toBe('Siden findes ikke i bogen.');
    expect(panel().getAllByRole('alert')).toHaveLength(1); // og ikke også et andet sted
    expect(oplysning().value).toBe('1748');
  });
});

describe('redaktionens egen oplysning', () => {
  const EGEN = tekst(NY, 'titel', 'greve', 900203, redaktoerens); // påstand 900303
  const NYT = tekst(NY, 'titel', 'lensgreve', 900203, { ...redaktoerens, assertion_id: 900777 });
  const GAMLE = { ...EGEN, chosen: false };
  const STAAR_STADIG = 'Den tidligere oplysning står stadig, fordi den er en bogs egne ord.';
  const IKKE_VALGT = 'Oplysningen var ændret i mellemtiden. Din nye oplysning er gemt, men den er ikke valgt.';
  const hovedtekst = () => screen.getByTestId('kvittering-tekst').textContent;
  /** Evidensen, som et opslag efter »Gem« ser den. `bogens`: den gamle påstand er mærket som bogens egne ord. */
  const evidens = (rows: PublicPersonFactRow[], bogens = false) => {
    const d = data(rows);
    if (bogens) for (const o of d.evidens!.get(NY)!.flatMap((f) => f.oplysninger)) if (o.assertionId === 900303) o.kilder = [{ sourceId: 900011, kvalitet: 'primær' }];
    return d;
  };
  const opslag = (d: ReturnType<typeof data>) => mocks.fetchPersonEvidence.mockImplementation(async (id: string) => ({ felter: { alle: d.evidens!.get(id)! }, koen: null }));
  const gemt = (erstattet: boolean) => ({ data: { ny_assertion_id: 900777, citation_id: 1, erstattet }, error: null });
  /** Åbner, skriver og gemmer; `efter` er databasen, når skrivningen er sket. */
  async function gemEgen(svaret: unknown, efter: () => void) {
    vis([EGEN]);
    await bedre('Titel');
    saet('Oplysning', 'lensgreve');
    note();
    await venterLaeserne('Læserne ser');
    skriv = () => { efter(); return svaret; };
    await klikGem();
    await waitFor(() => expect(lukket()).toBe(true));
  }
  test('egen_rettes_med_erstat: kaldet beder om at afløse den gamle, og formularen siger det', async () => {
    await gemEgen(gemt(true), () => {});
    expect(kald('red_edit_oplysning').map((c) => c[1])).toEqual([expect.objectContaining({ p_assertion_id: 900303, p_vaerdi: 'lensgreve', p_erstat_egen: true })]);
    expect(kvittering()).toContain('Læserne ser');
    expect(kvittering()).not.toContain(STAAR_STADIG);
    expect(hovedtekst()).toBe('Titel/rang rettet');
  });
  test('formularen siger, at den gamle afløses; er den en bogs egne ord, at den bliver stående', async () => {
    vis([EGEN]);
    await bedre('Titel');
    expect(panel().getByText('Afløser redaktionens tidligere oplysning. Bogens ord bliver stående.')).toBeTruthy();
    expect(panel().queryByText(/^Tilføjer din oplysning/)).toBeNull();
    cleanup();
    vis([EGEN]);
    mocks.hentSamlet.mockResolvedValue(evidens([EGEN], true));
    await bedre('Titel');
    expect(panel().getByText('Tilføjer din oplysning med kilde. Den tidligere bliver stående, fordi redaktionen har skrevet den som en bogs egne ord.')).toBeTruthy();
  });
  test('mærket som bogens ord og rettet med samme bog: én tekst med vej til den gamle visning; en anden kilde kan stadig gemmes', async () => {
    const iBogen = { ...EGEN, source_id: 8, source_label: 'DAA 2018-20' };
    const d = data([iBogen]);
    const o = d.evidens!.get(NY)![0].oplysninger[0];
    o.uforanderlig = false;
    o.kilder = [{ sourceId: 8, kvalitet: 'primær' }];
    d.egne = new Set(['900303']);
    vis([iBogen]);
    mocks.hentSamlet.mockResolvedValue(d);
    await bedre('Titel');
    expect(panel().getByText('Redaktionen har selv skrevet den som bogens ord, så der er ingen afskrift at rette.')).toBeTruthy();
    expect(panel().queryByText(/ikke bogens/)).toBeNull();
    saet('Oplysning', 'lensgreve');
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '8' } });
    fireEvent.click(panel().getByRole('radio', { name: 'Bogen siger dette (rettet læsning)' }));
    expect(kanGemme()).toBe(false);
    const link = panel().getByRole('link', { name: 'Åbn den gamle visning.' });
    expect(link.getAttribute('href')).toBe(`/redaktion/person/${NY}`);
    expect(link.closest('[role="alert"]')!.textContent).toBe('Redaktionen har selv skrevet dette som bogens ord, så den kan ikke erstattes her. Tilføj den rigtige i den gamle visning, vælg »Gør til konklusion« ved den, og slet den forkerte samme sted. Har du en anden kilde, kan du gemme den nye her. Åbn den gamle visning.');
    expect(panel().queryByText(/^Tilføjer din oplysning med kilde/)!.textContent).toBe('Tilføjer din oplysning med kilde. Den tidligere bliver stående, fordi redaktionen har skrevet den som en bogs egne ord.');
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '' } });
    note();
    expect(panel().queryByText(/kan ikke erstattes her/)).toBeNull();
    await klikGem();
    expect(kald('red_edit_oplysning')[0][1]).toMatchObject({ p_assertion_id: 900303, p_vaerdi: 'lensgreve', p_erstat_egen: true });
  });
  test('bogens importerede og redaktionens egen, mærket som bogens ord, på samme faktum: samme råd', async () => {
    const importeret = tekst(NY, 'titel', 'baron', 900203, { assertion_id: 900302, chosen: false });
    const iBogen = { ...EGEN, source_id: 8, source_label: 'DAA 2018-20' };
    const d = data([importeret, iBogen]);
    const o = d.evidens!.get(NY)![0].oplysninger.find((x) => x.assertionId === 900303)!;
    o.uforanderlig = false;
    o.kilder = [{ sourceId: 8, kvalitet: 'primær' }];
    d.egne = new Set(['900303']);
    vis([importeret, iBogen]);
    mocks.hentSamlet.mockResolvedValue(d);
    await bedre('Titel');
    saet('Oplysning', 'lensgreve');
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '8' } });
    fireEvent.click(panel().getByRole('radio', { name: 'Bogen siger dette (rettet læsning)' }));
    expect(kanGemme()).toBe(false);
    expect(panel().getByText(/kan ikke erstattes her\. Tilføj den rigtige i den gamle visning/)).toBeTruthy();
    expect(panel().queryByText(/Her står bogens egne ord/)).toBeNull();
  });
  test('bogens_rettes_uden_erstat: parameteren sendes ikke', async () => {
    vis([TITEL]);
    await bedre('Titel');
    saet('Oplysning', 'lensbaron');
    note();
    await klikGem();
    expect(kald('red_edit_oplysning')).toHaveLength(1);
    expect(kald('red_edit_oplysning')[0][1]).not.toHaveProperty('p_erstat_egen');
  });
  test('erstattet_false_tekst: den gamle er en bogs egne ord, og den nye er valgt', async () => {
    await gemEgen(gemt(false), () => opslag(evidens([GAMLE, NYT], true)));
    await waitFor(() => expect(kvittering()).toContain(STAAR_STADIG));
    expect(hovedtekst()).toBe('Din oplysning er gemt, men den tidligere blev ikke erstattet.');
    expect(kvittering()).toContain('Læserne ser');
  });
  describe('var det sagt på forhånd, at den gamle bliver stående', () => {
    async function gemBogensOrd(efter: () => void) {
      vis([EGEN]);
      mocks.hentSamlet.mockResolvedValue(evidens([EGEN], true));
      await bedre('Titel');
      saet('Oplysning', 'lensgreve');
      note();
      await venterLaeserne('æserne');
      skriv = () => { efter(); return gemt(false); };
      await klikGem();
      await waitFor(() => expect(lukket()).toBe(true));
    }
    test('kvitteringen er den almindelige, med linjen under', async () => {
      await gemBogensOrd(() => opslag(evidens([GAMLE, NYT], true)));
      await waitFor(() => expect(kvittering()).toContain(STAAR_STADIG));
      expect(hovedtekst()).toBe('Titel/rang rettet');
      expect(kvittering()).not.toContain('blev ikke erstattet');
    });
    test('en nyere ændring siges stadig i hovedteksten', async () => {
      await gemBogensOrd(() => opslag(evidens([GAMLE, { ...NYT, chosen: false }, tekst(NY, 'titel', 'baron', 900203, { ...redaktoerens, assertion_id: 900555 })], true)));
      await waitFor(() => expect(hovedtekst()).toBe(IKKE_VALGT));
    });
    test('er den ikke længere mærket som bogens ord, er det uventet, at den står der', async () => {
      await gemBogensOrd(() => opslag(evidens([GAMLE, NYT])));
      await waitFor(() => expect(hovedtekst()).toBe('Din oplysning er gemt, men den tidligere blev ikke erstattet.'));
      expect(kvittering()).not.toContain(STAAR_STADIG);
    });
  });
  test('erstattet_false_tekst: ændret i mellemtiden, så den nye er gemt, men ikke valgt', async () => {
    await gemEgen(gemt(false), () => opslag(evidens([GAMLE, { ...NYT, chosen: false }, tekst(NY, 'titel', 'baron', 900203, { ...redaktoerens, assertion_id: 900555 })], true)));
    await waitFor(() => expect(hovedtekst()).toBe(IKKE_VALGT));
    expect(kvittering()).not.toMatch(/egne ord|[Ll]æserne ser|Leveårene/);
  });
  test('erstattet_false_tekst: kan grunden ikke slås op, gættes der ikke', async () => {
    await gemEgen(gemt(false), () => mocks.fetchPersonEvidence.mockRejectedValue(new Error('afbrudt')));
    await waitFor(() => expect(kvittering()).toContain('Det kunne ikke kontrolleres, hvad læserne ser nu.'));
    expect(hovedtekst()).toBe('Din oplysning er gemt, men den tidligere blev ikke erstattet.');
    expect(kvittering()).not.toMatch(/egne ord|Læserne ser|i mellemtiden|Leveårene/);
  });
  test('svaret er tabt, men gemt: det vides ikke, om den gamle er afløst, så det siges', async () => {
    fundne = 1;
    await gemEgen({ data: null, error: { message: 'TypeError: Failed to fetch' }, status: 0 }, () => {});
    expect(kvittering()).toContain('Det vides ikke, om den tidligere oplysning blev erstattet. Se på siden, hvad der gælder.');
    expect(kvittering()).not.toMatch(/egne ord|Læserne ser|Leveårene/);
  });
  test('øvetilstand: intet kald, og kvitteringen lover ikke noget', async () => {
    vis([EGEN]);
    await bedre('Titel');
    await slaaOevetilstandTil();
    saet('Oplysning', 'lensgreve');
    note();
    await klikGem();
    expect(skrivninger()).toEqual([]);
    expect(oplysning().value).toBe('lensgreve');
    expect(kvittering()).not.toMatch(/Læserne ser|erstattet/);
  });
  test('ændret imens: intet sendes', async () => {
    vis([EGEN]);
    await bedre('Titel');
    saet('Oplysning', 'lensgreve');
    note();
    faktaSvar = () => ({ data: [{ ...EGEN, vaerdi_tekst: 'baron' }], error: null });
    await klikGem();
    expect(await panel().findByText(DRIFT)).toBeTruthy();
    expect(skrivninger()).toEqual([]);
  });
});

describe('relativ_dato_afvises', () => {
  const HELE = 'Skriv hele datoen, fx 3. juni 1747.';
  test('i et rent datofelt: det siges, og intet kan gemmes, før hele datoen står der', async () => {
    vis([DOED]);
    await bedre('Død');
    note();
    expect(panel().queryByText(HELE)).toBeNull();
    saet('Oplysning', '3. juni s.å.');
    expect(panel().getByText(HELE).getAttribute('role')).toBe('alert');
    expect(kanGemme()).toBe(false);
    await klikGem();
    expect(skrivninger()).toEqual([]);
    saet('Oplysning', '3. juni 1747');
    expect(panel().queryByText(HELE)).toBeNull();
    expect(kanGemme()).toBe(true);
  });
  const BEGRAVET = dato(NY, 'begravelse', '29. s.m.', 900206, { vaerdi_tekst: 'Eksempel Kirke', date_min: null, date_max: null });
  const somBogensOrd = () => { // DAA 1939's egne ord; den står ikke selv med oplysningen
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '7' } });
    fireEvent.click(panel().getByRole('radio', { name: 'Bogen siger dette (rettet læsning)' }));
  };
  const somVurdering = () => {
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '7' } });
    fireEvent.click(panel().getByRole('radio', { name: 'Min vurdering, med henvisning til bogen' }));
  };
  // De fire kombinationer: kun en ny relativ dato, der ikke er bogens egne ord, afvises.
  test.each([
    ['bogens ord, urørt dato', somBogensOrd, null, true], ['bogens ord, ny relativ dato', somBogensOrd, '3. juni s.å.', true],
    ['ikke bogens ord, urørt dato', somVurdering, null, true], ['ikke bogens ord, ny relativ dato', somVurdering, '3. juni s.å.', false],
    ['note, urørt dato', note, null, true], ['note, ny relativ dato', note, '3. juni s.å.', false],
  ] as [string, () => void, string | null, boolean][])('i sit eget datofelt: %s', async (_n, kilde, nyDato, kan) => {
    vis([BEGRAVET]);
    await bedre('Begravet');
    saet('Oplysning', 'Eksempelkapellet');
    if (nyDato) saet('Dato', nyDato);
    kilde();
    expect(kanGemme()).toBe(kan);
    expect(panel().queryByText(HELE) === null).toBe(kan);
  });
  test('et tømt datofelt beholder den gamle dato, så den er urørt', async () => {
    vis([BEGRAVET]);
    await bedre('Begravet');
    saet('Oplysning', 'Eksempelkapellet');
    note();
    saet('Dato', '');
    expect(panel().queryByText(HELE)).toBeNull();
    expect(kanGemme()).toBe(true);
  });
  test('i et rent datofelt: bogens »s.å.« med ny kilde er urørt; skrevet som bogens ord kan den gemmes ordret', async () => {
    vis([dato(NY, 'død', '3. juni s.å.', 900201, { date_min: null, date_max: null })]);
    await bedre('Død');
    note();
    expect(panel().queryByText(HELE)).toBeNull();
    expect(kanGemme()).toBe(true);
    saet('Oplysning', '4. juni s.å.');
    expect(kanGemme()).toBe(false);
    somBogensOrd();
    expect(kanGemme()).toBe(true);
    await klikGem();
    expect(kald('red_edit_oplysning')[0][1]).toMatchObject({ p_date_raw: '4. juni s.å.' });
  });
  test('også i »Tilføj«; et tilnavn er ikke en dato', async () => {
    vis([DOED]);
    await aabnTilfoej('dekoration');
    saet('Oplysning', 'Eksempelordenen');
    saet('Dato', 's.å.');
    note();
    expect(panel().getByText(HELE)).toBeTruthy();
    expect(kanGemme()).toBe(false);
    fireEvent.change(panel().getByLabelText('Hvad vil du tilføje?'), { target: { value: 'tilnavn' } });
    saet('Oplysning', 's.a.');
    expect(panel().queryByText(HELE)).toBeNull();
    expect(kanGemme()).toBe(true);
  });
});

describe('når svaret er lukket', () => {
  test('findes-paa-nyeste: den nyeste har oplysningen, men den står på ingen linje', async () => {
    // Nyestes død har ingen værdi, så den har ingen linje og intet at rette her.
    vis([dato(NY, 'død', '1747', 900201, { date_raw: null, date_min: null, date_max: null }), DOED_GL]);
    await aabn('Død');
    expect(svar('Jeg har en bedre oplysning').disabled).toBe(true);
    const link = panel().getByRole('link', { name: 'Se den i den gamle visning.' });
    expect(link.parentElement!.textContent).toBe('Den nyeste udgave har allerede oplysningen. Se den i den gamle visning.');
    expect(link.getAttribute('href')).toBe(`/redaktion/person/${NY}`);
  });
  test('evidensen mangler efter en genhentning: intet kan skrives, og det skrevne kan læses', async () => {
    vis([DOED]);
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
    mocks.hentSamlet.mockResolvedValue({ ...data([DOED]), evidens: null });
    await klikGem();
    expect(await panel().findByText('Det, du skrev: 1748 · Eksempelbrev 1')).toBeTruthy();
    expect(kanGemme()).toBe(false);
  });
});

describe('hvad der rettes', () => {
  test('fra visningen DAA 1939: det siges, at det er oplysningen i DAA 2018-20', async () => {
    vis([DOED, DOED_GL]);
    render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' }));
    fireEvent.click(sektion().getByRole('button', { name: 'Ret Død' }));
    fireEvent.click(svar('Jeg har en bedre oplysning'));
    expect(panel().getByText('Retter oplysningen i DAA 2018-20 (1747).')).toBeTruthy();
  });
  test('er målet det, linjen viser, siges intet', async () => {
    vis([DOED, DOED_GL]);
    await bedre('Død');
    expect(panel().queryByText(/^Retter oplysningen i/)).toBeNull();
  });
  test('kan målet ikke skrives, står en grund med link i stedet for en død formular', async () => {
    vis([tekst(NY, 'eksempeltype', 'noget', 900220)]);
    const d = data([tekst(NY, 'eksempeltype', 'noget', 900220)]);
    d.evidens!.get(NY)![0].faktatype = 'titel';
    mocks.hentSamlet.mockResolvedValue(d);
    render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    fireEvent.click(sektion().getByRole('button', { name: /^Ret / }));
    expect(svar('Jeg har en bedre oplysning').disabled).toBe(true);
    expect(panel().getByRole('link', { name: 'Ret den i den gamle visning.' }).parentElement!.textContent).toBe('Oplysningen kan ikke rettes her. Ret den i den gamle visning.');
  });
});

describe('gentjek af den valgte', () => {
  test.each([['omstridt', { conclusion_status: 'omstridt' }], ['anden dato', { date_raw: '1746' }], ['anden tekst', { vaerdi_tekst: 'i Eksempelby' }]] as [string, Valg][])(
    'samme påstand, men %s: intet sendes', async (_n, over) => {
      vis([DOED]);
      await bedre('Død');
      saet('Oplysning', '1748');
      note();
      faktaSvar = () => ({ data: [{ ...DOED, ...over }], error: null });
      await klikGem();
      expect(await panel().findByText(DRIFT)).toBeTruthy();
      expect(skrivninger()).toEqual([]);
    });
  test('trukket tilbage: intet sendes', async () => {
    vis([DOED]);
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    faktaSvar = () => ({ data: [], error: null });
    await klikGem();
    expect(await panel().findByText(DRIFT)).toBeTruthy();
    expect(skrivninger()).toEqual([]);
  });
  // public_person_facts giver én række pr. kildehenvisning.
  const TO_KILDER = [DOED, { ...DOED, source_id: 900011, source_label: 'Eksempel Kirkebog' }];
  test('to kildehenvisninger, uændret: »Gem« sender', async () => {
    vis(TO_KILDER);
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    await klikGem();
    expect(skrivninger()).toEqual(['red_edit_oplysning']);
  });
  test('to kildehenvisninger, ændret: intet sendes', async () => {
    vis(TO_KILDER);
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    faktaSvar = () => ({ data: TO_KILDER.map((x) => ({ ...x, date_raw: '1746' })), error: null });
    await klikGem();
    expect(await panel().findByText(DRIFT)).toBeTruthy();
    expect(skrivninger()).toEqual([]);
  });
  test('et andet faktum af samme slags er ændret: det stopper ikke', async () => {
    const anden = tekst(NY, 'titel', 'kammerherre', 900204);
    vis([TITEL, anden]);
    await bedre('Titel: lensgreve');
    if (panel().queryByRole('radio', { name: /DAA 2018-20: lensgreve/ })) fireEvent.click(panel().getByRole('radio', { name: /DAA 2018-20: lensgreve/ }));
    saet('Oplysning', 'greve');
    note();
    faktaSvar = () => ({ data: [TITEL, { ...anden, vaerdi_tekst: 'kammerjunker' }], error: null });
    await klikGem();
    expect(skrivninger()).toEqual(['red_edit_oplysning']);
  });
});

describe('hvad læserne ser', () => {
  const g = (rows: PublicPersonFactRow[], raekker = liv(), status = [NY, GAMMEL].map((id) => ({ id, navn: null, levende: false as boolean | null, privat: false, upubliceret: false })), over = {}) => {
    const d = data(rows, raekker);
    return laeserGrundlag({ input: { ...d.detail.faktaInput!, ...over }, bioVersions: [], raekker, status, udgaver: [U2018, U1939], egne: d.egne });
  };
  const navn = (id: string) => (id === NY ? 'DAA 2018-20' : 'DAA 1939');
  const ny = (type: string, over: Partial<Parameters<typeof svarTekst>[0]> = {}): Parameters<typeof svarTekst>[0] => ({ slags: 'opret', personId: NY, factId: null, faktatype: type, vaerdiTekst: 'greve', dato: null,
    kilde: { sourceId: null, sideTrykt: '', bogensOrd: null, note: 'Eksempelbrev' }, erstatEgen: false, ...over });
  const d1748 = { raw: '1748', min: '1748-01-01', max: '1748-12-31' };
  const VURDERING = { sourceId: 8, sideTrykt: '', bogensOrd: false, note: '' };
  const BOG1939 = { sourceId: 7, sideTrykt: '4', bogensOrd: true, note: '' }; // en anden bogs egne ord på 2018-rækken
  const doed48 = { slags: 'ret', factId: '900201', vaerdiTekst: '1748', dato: d1748 } as const;
  const tilfaelde: [LaeserVirkning, PublicPersonFactRow[], LivsRaekke[], Parameters<typeof svarTekst>[0]][] = [
    ['navn', [tekst(NY, 'navn', 'Henrik', 900210)], liv(), ny('navn', { slags: 'ret', factId: '900210', vaerdiTekst: 'Hans' })],
    ['side-og-titel', [], liv(), ny('titel')],
    ['titel', [tekst(NY, 'titel', 'baron', 900213)], liv(), ny('titel', { slags: 'ret', factId: '900213', kilde: BOG1939 })],
    ['side-og-leveaar', [DOED], liv([{ doed: '1747' }]), ny('død', doed48)],
    ['side-og-leveaar', [DOED], liv([{ doed: '1747' }]), ny('død', { ...doed48, kilde: VURDERING })],
    ['leveaar', [DOED], liv([{ doed: '1747' }]), ny('død', { ...doed48, kilde: BOG1939 })],
    ['leveaar-maaske', [dato(NY, 'begravelse', '1747', 900211)], liv([{ floruit: '1747' }]), ny('begravelse', { ...doed48, factId: '900211', kilde: BOG1939 })],
    ['side-leveaar-maaske', [dato(NY, 'begravelse', '1747', 900211)], liv([{ floruit: '1747' }]), ny('begravelse', { slags: 'ret', factId: '900211', vaerdiTekst: '1748', dato: d1748, kilde: VURDERING })],
    ['side', [DOED], liv([{ doed: '1747' }]), ny('tilnavn')],
    ['side-og-leveaar', [], liv(), ny('død', { vaerdiTekst: '1748', dato: d1748 })],
    ['ikke', [tekst(NY, 'tilnavn', 'den lange', 900212)], liv(), ny('tilnavn', { slags: 'ret', factId: '900212', kilde: VURDERING })],
  ];
  test.each(tilfaelde)('tekst_passer: %s', (virkning, rows, raekker, p) => {
    expect(svarTekst(p, g(rows, raekker), navn)).toMatchObject({ kanSes: true, tekst: LAESER_TEKST[virkning] });
  });
  const SAMME = 'Læserne ser den samme oplysning som før.';
  test.each([
    ['død i leveårene og på siden', [DOED], liv([{ doed: '1747' }]), ny('død', { slags: 'ret', factId: '900201', vaerdiTekst: '1747', dato: { raw: '1747', min: '1747-01-01', max: '1747-12-31' } }), SAMME],
    ['tekst på siden', [tekst(NY, 'tilnavn', 'den lange', 900212)], liv(), ny('tilnavn', { slags: 'ret', factId: '900212', vaerdiTekst: 'den lange' }), SAMME],
    ['navnet', [tekst(NY, 'navn', 'Henrik', 900210)], liv(), ny('navn', { slags: 'ret', factId: '900210', vaerdiTekst: 'Henrik' }), SAMME],
    ['valgt, men læserne ser bogens ord', [tekst(NY, 'tilnavn', 'den lange', 900212, { chosen: false }), tekst(NY, 'tilnavn', 'den korte', 900212, { assertion_id: 900399, ...redaktoerens })],
      liv(), ny('tilnavn', { slags: 'ret', factId: '900212', vaerdiTekst: 'den korte', erstatEgen: true }), LAESER_TEKST.ikke],
    // Redaktørens gamle bærer DAA 1939's egne ord, og dem sletter databasen aldrig: den bliver til et »andet udsagn«, så nu ser læserne værdien.
    ['valgt, men læserne så bogens ord, og den gamle bliver stående', [tekst(NY, 'tilnavn', 'den lange', 900212, { chosen: false }), tekst(NY, 'tilnavn', 'den korte', 900212, { assertion_id: 900399, source_id: 7, source_label: 'DAA 1939' })],
      liv(), ny('tilnavn', { slags: 'ret', factId: '900212', vaerdiTekst: 'den korte' }), LAESER_TEKST.side],
  ] as [string, PublicPersonFactRow[], LivsRaekke[], Parameters<typeof svarTekst>[0], string][])('uændret værdi, %s', (_n, rows, raekker, p, forventet) => {
    expect(svarTekst(p, g(rows, raekker), navn)).toEqual({ kanSes: true, tekst: forventet, mistet: [] });
  });
  const ALLEREDE = 'Læserne ser den allerede på siden';
  test.each([
    ['bogens ord fra samme bog', {}, { sourceId: 8, sideTrykt: '', bogensOrd: true, note: '' }],
    ['redaktionens oplysning med samme kilde', { source_id: 900011, source_label: 'Eksempel Kirkebog', udgavens_ord: false }, { sourceId: 900011, sideTrykt: '', bogensOrd: null, note: '' }],
  ])('en ny oplysning, der allerede står på siden med samme kilde, er »allerede«: %s', (_n, over, kilde) => {
    // det nye faktum får sit eget id på linjen; det er ikke en ændring for læserne
    const foer = [tekst(NY, 'tilnavn', 'den lange', 900250, over)];
    expect(svarTekst(ny('tilnavn', { vaerdiTekst: 'den lange', kilde }), g(foer), navn).tekst).toBe(ALLEREDE);
  });
  test('værdien står på siden i forvejen, og siden ændres ikke: »allerede«', () => {
    // Redaktionens skjulte tilnavn på den ældre række byttes ud med det, den nyeste bog selv står med.
    const foer = [tekst(NY, 'tilnavn', 'den lange', 900240), tekst(GAMMEL, 'tilnavn', 'den korte', 900241, { chosen: false }),
      tekst(GAMMEL, 'tilnavn', 'den røde', 900241, { assertion_id: 900399, ...redaktoerens })];
    const p = ny('tilnavn', { slags: 'ret', personId: GAMMEL, factId: '900241', vaerdiTekst: 'den lange', erstatEgen: true, kilde: { sourceId: 900011, sideTrykt: '3', bogensOrd: null, note: '' } });
    expect(svarTekst(p, g(foer), navn).tekst).toBe(ALLEREDE);
    expect(svarTekst({ ...p, vaerdiTekst: 'den sorte' }, g(foer), navn).tekst).not.toBe(ALLEREDE);
    // sætter svaret den selv på siden, er »allerede« forkert
    expect(svarTekst(ny('dekoration', { vaerdiTekst: 'Prøveordenen' }), g(foer), navn).tekst).toBe(LAESER_TEKST.side);
  });
  // Gennem formularen: værdien stod på siden i forvejen, men siden ændres, for redaktionens tidligere er væk.
  const PAA_SIDEN_GAMMEL_VAEK = `${LAESER_TEKST.side}. De ser ikke længere den tidligere blandt oplysningerne på siden`;
  test('et tilnavn, bogen selv har, afløser redaktionens: ikke »allerede«', async () => {
    const rows = [tekst(NY, 'tilnavn', 'lensgreve', 900212, { chosen: false }), tekst(NY, 'tilnavn', 'greve', 900212, { assertion_id: 900399, ...redaktoerens })];
    vis(rows);
    mocks.hentSamlet.mockImplementation(async () => {
      const d = data(rows);
      return { ...d, detail: { ...d.detail, faktaInput: { ...d.detail.faktaInput!, fritekstKilde: { 900399: ['DAA 2018-20 s. 4'] } } } };
    });
    await bedre('Tilnavn');
    saet('Oplysning', 'lensgreve');
    note();
    await venterLaeserne('Læserne');
    expect(laeserne()).toBe(PAA_SIDEN_GAMMEL_VAEK);
  });
  test('en dekoration, bogen selv har, skrevet som en anden bogs ord: ikke »allerede«, og redaktionens er væk', async () => {
    vis([tekst(NY, 'dekoration', 'baron', 900240, { chosen: false }), tekst(NY, 'dekoration', 'lensgreve', 900240, { assertion_id: 900399, ...redaktoerens })]);
    await bedre('Dekoration');
    saet('Oplysning', 'baron');
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: '7' } });
    fireEvent.click(panel().getByRole('radio', { name: 'Bogen siger dette (rettet læsning)' }));
    await venterLaeserne('Læserne');
    expect(laeserne()).toBe(PAA_SIDEN_GAMMEL_VAEK);
  });
  test('en vist kilde forsvinder: »ingen forskel« er forkert, også når værdierne er de samme', () => {
    // Redaktionens tilnavn siger det samme som bogens og står med sin note; det nye er skjult, og noten er væk.
    const foer = [tekst(NY, 'tilnavn', 'den lange', 900212, { chosen: false }), tekst(NY, 'tilnavn', 'den lange', 900212, { assertion_id: 900399, ...redaktoerens })];
    const p = ny('tilnavn', { slags: 'ret', factId: '900212', vaerdiTekst: 'den korte', erstatEgen: true });
    expect(svarTekst(p, g(foer, liv(), undefined, { fritekstKilde: { 900399: ['DAA 2018-20 s. 4'] } }), navn).tekst).toMatch(/^Læserne ser den ikke/);
  });
  test('uændret værdi, som læserne kun ser i en ældre udgave: samme sætning', () => {
    // Skrevet som den nyeste bogs egne ord på 1939-rækken: den er ikke redaktionens og ses kun, når DAA 1939 vælges.
    const rows = [DOED, dato(GAMMEL, 'død', '1741', 900202, { source_id: 8, source_label: 'DAA 2018-20' })];
    const p = (raw: string) => ny('død', { slags: 'ret', personId: GAMMEL, factId: '900202', vaerdiTekst: raw, dato: { raw, min: `${raw}-01-01`, max: `${raw}-12-31` },
      kilde: { sourceId: 8, sideTrykt: '4', bogensOrd: true, note: '' } });
    const paa = g(rows, liv([{ doed: '1747' }]));
    expect(svarTekst(p('1742'), paa, navn).tekst).toBe('Læserne ser den kun, når de vælger DAA 1939');
    expect(svarTekst(p('1741'), paa, navn).tekst).toBe(SAMME);
  });
  // Bogen står med 1741 (eller baron), redaktørens egen valgte med 1743 (eller greve): læserne ser den under bogens.
  describe('ny kilde til redaktørens egen oplysning', () => {
    const SOM_UDGAVEN = { note: 'DAA 2018-20 s. 4' };
    const NOTE = { note: 'Eksempelbrev' };
    const KIRKEBOG = { sourceId: 900011, sideTrykt: '3' };
    const rk = (v: string) => ({ raw: v, min: `${v}-01-01`, max: `${v}-12-31` });
    type Kilde = Partial<Parameters<typeof svarTekst>[0]['kilde']>;
    function sig(type: 'begravelse' | 'død' | 'titel', gammel: Kilde, nyKilde: Kilde, vaerdi: string, raekker = liv([{ foedt: '1700', doed: '1741' }]), over: Partial<Parameters<typeof svarTekst>[0]> = {}, bogens = type === 'titel' ? 'baron' : '1741') {
      const lav = type === 'titel' ? tekst : dato;
      const egen = lav(NY, type, type === 'titel' ? 'greve' : '1743', 900230, { assertion_id: 900399, source_id: gammel.sourceId ?? null, source_label: gammel.sourceId ? 'Eksempel Kirkebog' : null, udgavens_ord: !gammel.sourceId });
      const rows = [lav(NY, type, bogens, 900230, { chosen: false }), egen, tekst(GAMMEL, 'navn', 'Henrik Eksempel', 900231)];
      return svarTekst(ny(type, { slags: 'ret', factId: '900230', vaerdiTekst: vaerdi, dato: type === 'titel' ? null : rk(vaerdi), erstatEgen: true, ...over,
        kilde: { sourceId: null, sideTrykt: '', bogensOrd: null, note: '', ...nyKilde } }), g(rows, raekker, undefined, { fritekstKilde: gammel.note ? { 900399: [gammel.note] } : {} }), navn).tekst;
    }
    // En note, der nævner udgaven, gør ikke oplysningen til bogens ord; alle disse kilder er redaktionens.
    const KILDER: [string, Kilde][] = [['note om udgaven', SOM_UDGAVEN], ['anden note', NOTE], ['kirkebog', KIRKEBOG], ['vurdering', VURDERING]];
    test.each(KILDER.flatMap(([fra, a]) => KILDER.map(([til, b]) => [fra, til, a, b] as const)).filter(([, , a]) => a !== VURDERING))(
      'samme værdi, fra %s til %s: den samme oplysning, ikke »på siden«', (_fra, _til, gammel, nyKilde) => {
        expect(sig('begravelse', gammel, nyKilde, '1743')).toBe(SAMME);
        expect(sig('titel', gammel, nyKilde, 'greve')).toBe(SAMME);
        expect(sig('død', gammel, nyKilde, '1743', liv([{ doed: '1743' }]))).toBe(SAMME);
      });
    test('ændret_note_ingen_forskel: den nye note står intet sted i det, læserne ser', () => {
      for (const erstatEgen of [true, false]) {
        for (const type of ['begravelse', 'titel'] as const) {
          expect(sig(type, NOTE, { note: 'En helt anden note' }, type === 'titel' ? 'greve' : '1743', undefined, { erstatEgen })).toBe(SAMME);
        }
      }
    });
    test.each(KILDER)('en ny tekst, %s: ses under bogens ord, og intet forsvinder', (_n, k) => {
      expect(sig('begravelse', SOM_UDGAVEN, k, '1747')).toBe(LAESER_TEKST.side);
      expect(sig('titel', SOM_UDGAVEN, k, 'lensgreve')).toBe(LAESER_TEKST['side-og-titel']);
      expect(sig('død', SOM_UDGAVEN, k, '1748', liv([{ doed: '1743' }]))).toBe(LAESER_TEKST['side-og-leveaar']);
    });
    test('en anden bogs egne ord afløser redaktionens: den forsvinder fra siden, og det siges', () => {
      expect(sig('begravelse', KIRKEBOG, BOG1939, '1743')).toBe('Læserne ser den ikke længere på siden');
      expect(sig('begravelse', KIRKEBOG, BOG1939, '1747')).toBe('Læserne ser den ikke. De ser ikke længere den tidligere blandt oplysningerne på siden');
    });
    test('en anden bogs egne ord, og den gamle bliver et andet udsagn: »ingen forskel« er forkert', () => {
      expect(sig('begravelse', KIRKEBOG, BOG1939, '1747', undefined, { erstatEgen: false }))
        .toBe('Læserne ser den ikke. De ser ikke længere den tidligere blandt oplysningerne, når de vælger DAA 1939');
    });
    test('bliver den gamle stående som et andet udsagn, ses den nye stadig', () => {
      expect(sig('begravelse', SOM_UDGAVEN, KIRKEBOG, '1743', undefined, { erstatEgen: false })).toBe(SAMME);
      expect(sig('begravelse', SOM_UDGAVEN, KIRKEBOG, '1747', undefined, { erstatEgen: false })).toBe(LAESER_TEKST.side);
    });
    test('bogen står med det samme i en anden skrivemåde: den tidligere er ikke væk', () => {
      expect(sig('titel', SOM_UDGAVEN, KIRKEBOG, 'lensgreve', undefined, {}, 'Greve')).toBe(LAESER_TEKST['side-og-titel']);
    });
    test('redaktionens værdi bliver bogens egne ord: den står nu som linjen selv', () => {
      const SOM_BOGEN = { sourceId: 8, sideTrykt: '4', bogensOrd: true };
      expect(sig('begravelse', KIRKEBOG, SOM_BOGEN, '1743')).toBe(LAESER_TEKST.side);
      expect(sig('titel', KIRKEBOG, SOM_BOGEN, 'greve')).toBe(LAESER_TEKST['side-og-titel']);
      expect(sig('død', KIRKEBOG, SOM_BOGEN, '1743', liv([{ doed: '1743' }]))).toBe(LAESER_TEKST['side-og-leveaar']);
    });
    test('på den ældre udgaves række ses den under den nyeste bogs ord', () => {
      const rows = [dato(NY, 'begravelse', '1747', 900229), dato(GAMMEL, 'begravelse', '1741', 900230, { chosen: false, source_id: 7, source_label: 'DAA 1939' }),
        dato(GAMMEL, 'begravelse', '1743', 900230, { ...redaktoerens, assertion_id: 900399 })];
      const p = (v: string) => ny('begravelse', { slags: 'ret', personId: GAMMEL, factId: '900230', vaerdiTekst: v, dato: rk(v), erstatEgen: true, kilde: { sourceId: 900011, sideTrykt: '3', bogensOrd: null, note: '' } });
      const paa = g(rows, liv([{ foedt: '1700', doed: '1741' }]), undefined, { fritekstKilde: { 900399: ['DAA 1939 s. 4'] } });
      expect(svarTekst(p('1743'), paa, navn).tekst).toBe(SAMME);
      expect(svarTekst(p('1748'), paa, navn).tekst).toBe(LAESER_TEKST.side);
    });
  });
  test('siden åbner på den ældre udgave: rettelsen på den nyeste række ses også dér', () => {
    const paa = { ...g([DOED, DOED_GL], liv([{ doed: '1747' }]))!, standard: '7' };
    expect(svarTekst(ny('død', doed48), paa, navn).tekst).toBe(LAESER_TEKST['side-og-leveaar']);
  });
  test('kunne kilderne ikke hentes: afhænger svaret af dem, loves intet; ellers siges det som før', () => {
    // Den valgte er kildeløs. Er den redaktionens, er en ny kilde »det samme«; er den importens med en note om bogen, er den bogens ord.
    const rows = [dato(NY, 'begravelse', '1741', 900230, { chosen: false }), dato(NY, 'begravelse', '1743', 900230, { ...redaktoerens, assertion_id: 900399 }), DOED];
    const p = ny('begravelse', { slags: 'ret', factId: '900230', vaerdiTekst: '1743', dato: { raw: '1743', min: '1743-01-01', max: '1743-12-31' }, kilde: { sourceId: 900011, sideTrykt: '3', bogensOrd: null, note: '' } });
    const med = (over: object, q = p) => svarTekst(q, g(rows, liv([{ foedt: '1700', doed: '1747' }]), undefined, over), navn).tekst;
    const redaktionens = med({ egneUdenKilde: new Set(['900399']) });
    const bogens = med({ egneUdenKilde: new Set(), fritekstKilde: { 900399: ['DAA 2018-20 s. 4'] } });
    expect([redaktionens, bogens]).toEqual([SAMME, LAESER_TEKST.side]);
    const fejlet = { egneUdenKilde: new Set(), kildeopslagFejlet: true };
    expect(med(fejlet)).toBe('Det kan ikke ses her, hvad læserne ser');
    expect(med(fejlet, ny('død', doed48))).toBe(LAESER_TEKST['side-og-leveaar']);
  });
  test('uændret værdi på en skjult række: den samme oplysning loves ikke', () => {
    const status = [NY, GAMMEL].map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: id === GAMMEL }));
    expect(svarTekst(ny('død', { slags: 'ret', personId: GAMMEL, factId: '900202', vaerdiTekst: '1741' }), g([DOED, DOED_GL], liv(), status), navn))
      .toEqual({ kanSes: false, tekst: 'Gæster ser den ikke, for personens post i DAA 1939 er ikke publiceret', mistet: [] });
  });
  test('uændret værdi med ny kilde: samme sætning før »Gem« og på kvitteringen', async () => {
    vis([DOED], liv([{ doed: '1747' }]));
    await bedre('Død');
    note();
    await venterLaeserne(SAMME);
    await klikGem();
    await waitFor(() => expect(kvittering()).toContain(SAMME));
    expect(kvittering()).not.toContain(LAESER_TEKST.ikke);
  });
  test('kilde_skifter_teksten', async () => {
    vis([DOED], liv([{ doed: '1747' }]));
    await bedre('Død');
    saet('Oplysning', '1748');
    const vaelgKilde = (id: string) => fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: id } });
    vaelgKilde('900011');
    await venterLaeserne(LAESER_TEKST['side-og-leveaar']);
    vaelgKilde('7');
    fireEvent.click(panel().getByRole('radio', { name: 'Bogen siger dette (rettet læsning)' }));
    await venterLaeserne(LAESER_TEKST.leveaar);
    fireEvent.click(panel().getByRole('radio', { name: 'Min vurdering, med henvisning til bogen' }));
    await venterLaeserne(LAESER_TEKST['side-og-leveaar']);
  });
  test('teksten er stille, mens der skrives', async () => {
    vis([DOED], liv([{ doed: '1747' }]));
    await bedre('Død');
    note();
    await venterLaeserne(SAMME);
    for (const v of ['174', '17', '175', '1750']) { saet('Oplysning', v); expect(laeserne()).toContain(SAMME); }
    await venterLaeserne('i leveårene');
  });
  test('en skjult person eller række: ingen »læserne ser«-sætning', () => {
    const status = (over: Record<string, object>) => [NY, GAMMEL].map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false, ...over[id] }));
    expect(svarTekst(ny('død'), g([DOED_GL], liv(), status({ [NY]: { levende: true } })), navn)).toEqual({ kanSes: false, tekst: 'Gæster ser ikke siden', mistet: [] });
    expect(svarTekst(ny('død'), g([DOED_GL], liv(), status({ [NY]: { upubliceret: true } })), navn))
      .toEqual({ kanSes: false, tekst: 'Gæster ser den ikke, for personens post i DAA 2018-20 er ikke publiceret', mistet: [] });
    expect(svarTekst(ny('død', { slags: 'ret', factId: '900999' }), g([DOED]), navn)).toEqual({ kanSes: false, tekst: 'Det kan ikke ses her, om gæster ser den', mistet: [] }); // ukendt faktum kaster ikke, og posten er publiceret
  });
  test('fødenavnet vises aldrig for en person født i slægten', () => {
    expect(svarTekst(ny('fødenavn'), g([DOED]), navn).tekst).toBe(LAESER_TEKST.side);
    expect(svarTekst(ny('fødenavn'), g([DOED], liv(), undefined, { foedtISlaegten: true }), navn).tekst).toBe(LAESER_TEKST.ikke);
  });
  test('teksten følger det skrevne, før der gemmes, også om en dato uden årstal', async () => {
    vis([DOED], liv([{ doed: '1747' }]));
    await bedre('Død');
    expect(laeserne()).toContain('Når oplysning og kilde er udfyldt');
    saet('Oplysning', '1748');
    note();
    await venterLaeserne('i leveårene');
    saet('Oplysning', '1747');
    await waitFor(() => expect(laeserne()).not.toContain('i leveårene'));
    saet('Oplysning', 'ung');
    expect(panel().getByText(/Kan ikke læses som dato/)).toBeTruthy();
    await venterLaeserne('i leveårene'); // »† ung« står ved navnet, selv om det ikke er et årstal
  });
  test('advarsel_mistet_aar: den ældres dødsår forsvinder, når den nyeste får sin første dato', async () => {
    vis([DOED_GL], liv([{}, { doed: '1741' }]));
    await aabnTilfoej('foedt');
    saet('Oplysning', '1702');
    note();
    await venterLaeserne('Den ældre bogs dødsår står ikke længere i leveårene. De tages fra én udgave ad gangen.');
  });
  test('advarsel_ved_begravelse: også en dateret begravelse tager den ældres år; floruit afløses', async () => {
    vis([DOED_GL], liv([{}, { doed: '1741' }]));
    await aabnTilfoej('begravelse');
    saet('Oplysning', '1748');
    note();
    await venterLaeserne('Den ældre bogs dødsår står ikke længere i leveårene.');
    expect(svarTekst(ny('død', { vaerdiTekst: '1748', dato: d1748 }), g([], liv([{ floruit: '1730' }])), navn).mistet).toEqual(['Leveårene skifter til den nye dato.']);
  });
  test('gæster ser ikke siden: det står der, og kvitteringen taler ikke om leveår', async () => {
    mocks.hentPersonStatus.mockImplementation(async (ids: string[]) => ids.map((id) => ({ id, navn: null, levende: true, privat: false, upubliceret: false })));
    vis([DOED], liv([{ doed: '1747' }]));
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    await waitFor(() => expect(laeserne()).toBe('Gæster ser ikke siden'));
    await klikGem();
    await waitFor(() => expect(kvittering()).toContain('Gæster ser ikke siden'));
    expect(kvittering()).not.toContain('Leveårene');
  });
});

describe('efter »Gem«', () => {
  async function gemDoed(efter: LivsRaekke[]) {
    vis([DOED], liv([{ doed: '1747' }]));
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    mocks.hentSamlet.mockImplementation(async () => data([DOED], efter));
    await klikGem();
    await waitFor(() => expect(lukket()).toBe(true));
  }
  test('kvittering_leveaar: målt på de genhentede rækker', async () => {
    await gemDoed(liv([{ doed: '1748' }]));
    await waitFor(() => expect(kvittering()).toContain('Leveårene ændrede sig fra † 1747 til † 1748'));
    expect(kvittering()).toContain('i leveårene');
    expect(document.activeElement).toBe(sektion().getByRole('button', { name: 'Ret Død' }));
  });
  test('kvittering_leveaar: uændrede', async () => {
    await gemDoed(liv([{ doed: '1747' }]));
    await waitFor(() => expect(kvittering()).toContain('Leveårene er uændrede'));
  });
  test('kan personen ikke hentes igen, siges intet om leveårene', async () => {
    vis([DOED], liv([{ doed: '1747' }]));
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    mocks.hentSamlet.mockRejectedValue(new Error('afbrudt'));
    await klikGem();
    expect(await screen.findByText(/Personen kunne ikke hentes igen/)).toBeTruthy();
    expect(kvittering()).not.toContain('Leveårene');
  });
  test('øvetilstand: intet sendes, intet påstås gemt, og teksten bliver', async () => {
    vis([DOED], liv([{ doed: '1747' }]));
    render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    await slaaOevetilstandTil();
    fireEvent.click(sektion().getByRole('button', { name: 'Ret Død' }));
    fireEvent.click(svar('Jeg har en bedre oplysning'));
    saet('Oplysning', '1748');
    note();
    await klikGem();
    expect(skrivninger()).toEqual([]);
    expect(oplysning().value).toBe('1748');
    expect(kvittering()).not.toMatch(/Læserne ser|Leveårene/);
  });
  test('genlaesning_fejler: intet sendes, og grunden står i formularen', async () => {
    vis([DOED_GL]);
    faktaSvar = () => ({ data: null, error: { message: 'afbrudt' } });
    await bedre('Død');
    saet('Oplysning', '1742');
    note();
    await klikGem();
    expect(panel().getByText(/så intet er sendt/)).toBeTruthy();
    expect(skrivninger()).toEqual([]);
    expect(oplysning().value).toBe('1742');
  });
  test('forladt, mens valget kontrolleres: intet sendes', async () => {
    vis([DOED]);
    const venter = udskudt<unknown>();
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    mocks.fetchPersonEvidence.mockReturnValue(venter.loefte);
    fireEvent.click(gem());
    fireEvent.click(panel().getByRole('button', { name: 'Annullér' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    await act(async () => { venter.loes({ felter: { alle: data([DOED]).evidens!.get(NY)! }, koen: null }); });
    expect(lukket()).toBe(true);
    expect(skrivninger()).toEqual([]);
  });
  const FORMULARER: [string, string, () => Promise<void>][] = [
    ['bedre oplysning', 'red_edit_oplysning', async () => { vis([DOED]); await bedre('Død'); }],
    ['tilføj', 'red_opret_fakta', async () => { vis([DOED_GL]); await aabnTilfoej('doed'); }],
  ];
  const tabt = { data: null, error: { message: 'TypeError: Failed to fetch' }, status: 0 };
  test.each(FORMULARER)('dobbeltklik giver ét kald, %s', async (_n, rpc, aabnDen) => {
    await aabnDen();
    saet('Oplysning', '1748');
    note();
    const venter = udskudt<unknown>();
    skriv = () => venter.loefte;
    fireEvent.click(gem());
    fireEvent.click(gem());
    await waitFor(() => expect(kald(rpc)).toHaveLength(1));
    fireEvent.click(gem());
    await act(async () => { venter.loes(ok); });
    expect(lukket()).toBe(true);
    expect(kald(rpc)).toHaveLength(1);
  });
  test.each(FORMULARER)('svaret er tabt, men gemt, %s: panelet lukker, så det ikke gemmes igen', async (_n, rpc, aabnDen) => {
    await aabnDen();
    saet('Oplysning', '1748');
    note();
    skriv = () => tabt;
    fundne = 1;
    await klikGem();
    await waitFor(() => expect(lukket()).toBe(true));
    expect(kald(rpc)).toHaveLength(1);
  });
  test.each(FORMULARER)('svaret er tabt, og intet er fundet, %s: teksten bliver, og intet påstås gemt', async (_n, _rpc, aabnDen) => {
    await aabnDen();
    saet('Oplysning', '1748');
    note();
    skriv = () => tabt;
    await klikGem();
    expect(await screen.findByText('Vi ved ikke, om ændringen er gemt')).toBeTruthy();
    expect(oplysning().value).toBe('1748');
    expect(screen.queryByTestId('kvittering-tekst')).toBeNull();
  });
  test.each(FORMULARER)('brugerskift, mens der kontrolleres, %s: intet sendes', async (_n, _rpc, aabnDen) => {
    await aabnDen();
    saet('Oplysning', '1748');
    note();
    const venter = udskudt<void>();
    const [evidens, fakta] = [mocks.fetchPersonEvidence.getMockImplementation()!, faktaSvar];
    mocks.fetchPersonEvidence.mockImplementation(async (id: string) => { await venter.loefte; return evidens(id); });
    faktaSvar = () => venter.loefte.then(fakta);
    fireEvent.click(gem());
    mocks.currentSession.mockResolvedValue({ email: 'to@example.dk', role: 'redaktion', userId: 'u2' });
    await act(async () => { mocks.authCb!('SIGNED_IN', 'u2'); });
    await act(async () => { venter.loes(); });
    expect(skrivninger()).toEqual([]);
    expect(screen.queryByTestId('kvittering-tekst')).toBeNull();
  });
  test('et spørgsmål om ugemt tekst, mens der gemmes: gemmet svarer, og den anden linjes panel bliver', async () => {
    vis([DOED, TITEL]);
    await bedre('Død');
    saet('Oplysning', '1748');
    note();
    const venter = udskudt<unknown>();
    skriv = () => venter.loefte;
    await klikGem();
    fireEvent.click(sektion().getByRole('button', { name: 'Ret Titel' }));
    await screen.findByRole('button', { name: 'Forlad uden at gemme' });
    await act(async () => { venter.loes(ok); });
    expect(screen.queryByRole('button', { name: 'Forlad uden at gemme' })).toBeNull();
    expect(screen.getByRole('dialog', { name: 'Ret: Titel' })).toBeTruthy();
  });
});

describe('»Tilføj«', () => {
  test('et eget slægtsnavn tilbydes kun for født i slægten', () => {
    const felter = (foedt: boolean) => tilfoejbareFelter({ linjer: [], rows: [] }, NY, null, foedt).filter((f) => f.startsWith('slaegtsnavn'));
    expect(felter(true)).toEqual(['slaegtsnavn', 'slaegtsnavn_personligt']);
    expect(felter(false)).toEqual([]);
  });
  test('tages årene fra en nyere bog end den forreste, lægges en død på dens række (R39-20)', async () => {
    vis([dato(NY, 'fødsel', '1701', 900210), dato(GAMMEL, 'fødsel', '1701', 900211)], liv([{ foedt: '1701', udgaveAar: 1948 }, { foedt: '1701', udgaveAar: 2018 }]));
    await aabnTilfoej('doed');
    saet('Oplysning', '1750');
    note();
    await klikGem();
    await waitFor(() => expect(lukket()).toBe(true));
    expect(kald('red_opret_fakta')[0][1]).toMatchObject({ p_subjekt_id: Number(GAMMEL), p_faktatype: 'død', p_date_raw: '1750' });
  });
  test('tilfoej_kalder_opret_fakta på den nyeste, aldrig red_upsert_fakta', async () => {
    vis([DOED_GL]);
    await aabnTilfoej('dekoration');
    saet('Oplysning', 'Eksempelordenen');
    saet('Dato', '1730');
    note();
    await klikGem();
    await waitFor(() => expect(lukket()).toBe(true));
    expect(kald('red_opret_fakta')[0][1]).toMatchObject({ p_subjekt_id: Number(NY), p_faktatype: 'dekoration', p_vaerdi: 'Eksempelordenen', p_date_raw: '1730', p_date_min: '1730-01-01' });
    expect(skrivninger()).toEqual(['red_opret_fakta']);
    expect(document.activeElement).toBe(sektion().getByRole('button', { name: 'Tilføj en oplysning' }));
  });
  const muligheder = () => [...(panel().getByLabelText('Hvad vil du tilføje?') as HTMLSelectElement).options].map((o) => o.value);
  test('listen: ikke det, den nyeste har, eller det, en skjult linje har; ikke navn og køn', async () => {
    // Redaktørens tilnavn på den ældre række er skjult for læserne, men står på siden; hans titel dér ser de, og den rettes fra linjen.
    vis([DOED, tekst(GAMMEL, 'begravelse', 'Eksempel Kirke', 900206), tekst(GAMMEL, 'titel', 'amtmand', 900208, redaktoerens), tekst(GAMMEL, 'tilnavn', 'den lange', 900207, redaktoerens)]);
    await aabnTilfoej();
    expect(muligheder()).toEqual(expect.arrayContaining(['foedt', 'begravelse', 'dekoration']));
    for (const v of ['doed', 'tilnavn', 'titel', 'navn', 'koen']) expect(muligheder()).not.toContain(v);
  });
  const kilde = (id: string) => {
    fireEvent.change(panel().getByLabelText('Kilde'), { target: { value: id } });
    fireEvent.click(panel().getByRole('radio', { name: 'Bogen siger dette (rettet læsning)' }));
  };
  test('bogens ord mod det, bogen allerede står med: spærret, med vej til »Ret« på linjen', async () => {
    vis([TITEL, DOED_GL]);
    await aabnTilfoej('doed');
    saet('Oplysning', '1742');
    kilde('7');
    expect(kanGemme()).toBe(false);
    expect(panel().getByText(/DAA 1939 står allerede med 1741/)).toBeTruthy();
    saet('Oplysning', '1741'); // bogens egen værdi: den må lægges på den nyeste
    expect(kanGemme()).toBe(true);
    saet('Oplysning', '1742');
    fireEvent.click(panel().getByRole('button', { name: 'Ret linjen »Død«' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    expect(screen.getByRole('dialog', { name: 'Ret: Død' })).toBeTruthy();
    expect(skrivninger()).toEqual([]);
  });
  test('vejen til »Ret« virker også, når kun DAA 2018-20 vises', async () => {
    vis([TITEL, DOED_GL]);
    render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    fireEvent.click(screen.getByRole('button', { name: 'DAA 2018-20' }));
    fireEvent.click(sektion().getByRole('button', { name: 'Tilføj en oplysning' }));
    fireEvent.change(panel().getByLabelText('Hvad vil du tilføje?'), { target: { value: 'doed' } });
    saet('Oplysning', '1742');
    kilde('7');
    fireEvent.click(panel().getByRole('button', { name: 'Ret linjen »Død«' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    expect(screen.getByRole('dialog', { name: 'Ret: Død' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Samlet' }).getAttribute('aria-pressed')).toBe('true');
  });
  test.each([['titel', 'titel'], ['dekoration', 'dekoration']])('en bog kan nævne flere: %s spærres ikke', async (felt, type) => {
    vis([DOED, tekst(GAMMEL, type, 'den ene', 900230)]);
    await aabnTilfoej(felt);
    saet('Oplysning', 'den anden');
    kilde('7');
    expect(kanGemme()).toBe(true);
  });
  const ORDEN = 'Endnu en orden tilføjes i den gamle visning.';
  test('har den nyeste en orden, vises vejen til endnu en', async () => {
    vis([tekst(NY, 'dekoration', 'Eksempelordenen', 900231)]);
    await aabnTilfoej();
    const link = panel().getByRole('link', { name: 'den gamle visning' });
    expect(link.parentElement!.textContent).toBe(ORDEN);
    expect(link.getAttribute('href')).toBe(`/redaktion/person/${NY}`);
  });
  const NY_TITEL = 'Endnu en titel kan ikke tilføjes endnu.';
  test('har den nyeste en titel, står der, hvorfor »titel« mangler på listen', async () => {
    vis([TITEL]);
    await aabnTilfoej();
    expect(muligheder()).not.toContain('titel');
    expect(panel().getByText(NY_TITEL)).toBeTruthy();
  });
  test('har kun den ældre en titel, kan den tilføjes, og linjen står der ikke', async () => {
    vis([DOED, tekst(GAMMEL, 'titel', 'lensgreve', 900232)]);
    await aabnTilfoej();
    expect(muligheder()).toContain('titel');
    expect(panel().queryByText(NY_TITEL)).toBeNull();
  });
  test('uden orden står linjen ikke', async () => {
    vis([DOED]);
    await aabnTilfoej();
    expect(panel().queryByRole('link', { name: 'den gamle visning' })).toBeNull();
  });
  test('tilbagetrukket_type_kan_tilfoejes: evidensen har den, læserens fakta har ikke', async () => {
    const d = data([DOED]);
    d.detail.faktaInput!.rows = [];
    vis([]);
    mocks.hentSamlet.mockResolvedValue(d);
    await aabnTilfoej('doed');
    saet('Oplysning', '1748');
    note();
    await klikGem();
    expect(skrivninger()).toEqual(['red_opret_fakta']);
  });
  test('tilfoej_type_findes_nu: intet sendes, siden hentes igen, og teksten kan stadig læses', async () => {
    vis([]);
    await aabnTilfoej('doed');
    saet('Oplysning', '1748');
    note();
    vis([DOED]);
    await klikGem();
    expect(await panel().findByText(DRIFT)).toBeTruthy();
    expect(skrivninger()).toEqual([]);
    expect(panel().getByText('Det, du skrev: 1748 · Eksempelbrev 1')).toBeTruthy();
    expect(kanGemme()).toBe(false);
  });
  test('skiftes typen, følger det skrevne med; »Annullér« og »Ret« spørger først', async () => {
    vis([TITEL]);
    await aabnTilfoej('foedt');
    saet('Oplysning', '1702');
    fireEvent.change(panel().getByLabelText('Hvad vil du tilføje?'), { target: { value: 'doed' } });
    expect(oplysning().value).toBe('1702');
    expect(panel().queryByText(DRIFT)).toBeNull();
    fireEvent.click(sektion().getByRole('button', { name: 'Ret Titel' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Bliv' }));
    expect(oplysning().value).toBe('1702');
    fireEvent.click(panel().getByRole('button', { name: 'Annullér' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    expect(lukket()).toBe(true);
  });
  test('kan fakta ikke hentes igen, forsvinder det skrevne ikke', async () => {
    vis([]);
    await aabnTilfoej('doed');
    saet('Oplysning', '1748');
    note();
    faktaSvar = () => ({ data: [DOED], error: null });
    const d = data([]);
    mocks.hentSamlet.mockResolvedValue({ ...d, detail: { ...d.detail, faktaInput: null } });
    await klikGem();
    expect(await panel().findByText('Det, du skrev: 1748 · Eksempelbrev 1')).toBeTruthy();
    expect(kanGemme()).toBe(false);
    expect(skrivninger()).toEqual([]);
  });
  test('uden evidens kan intet tilføjes', async () => {
    vis([DOED]);
    mocks.hentSamlet.mockResolvedValue({ ...data([DOED]), evidens: null });
    render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    expect(sektion().queryByRole('button')).toBeNull();
  });
});
