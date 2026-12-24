// @vitest-environment jsdom
// Tilføj, ret og fjern embeder (#552). Arbejdsbordet og skrivevejen er de rigtige; kun `supabase.rpc` og læsningerne er mocket.
// Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { PersonRelation } from '../../data/redaktionRead';
import { rpcSvar } from '../../test/rpcSvar';

const mocks = vi.hoisted(() => ({ rpc: vi.fn(), currentSession: vi.fn(), loadModel: vi.fn(), hentSamlet: vi.fn(), hentPersonStatus: vi.fn(),
  fetchEntityRecords: vi.fn(), fetchEmbedeRoller: vi.fn(), fetchPersonRelationer: vi.fn() }));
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
  fetchSources: vi.fn(async () => [{ id: 8, titel: 'Opdigtet bog', udgave: 'DAA 2018-20', aar: 2018, slags: 'DAA-udgave' }]),
  fetchPersonEvidence: vi.fn(async () => ({ felter: {}, koen: null })), fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchPersonNarrativeRecords: vi.fn(async () => ({ records: [], legacyPublications: [] })),
  fetchEntityRecords: mocks.fetchEntityRecords, fetchEmbedeRoller: mocks.fetchEmbedeRoller,
}));
vi.mock('../../data/model', async (o) => ({ ...(await o<typeof import('../../data/model')>()), loadModel: mocks.loadModel }));
vi.mock('../samletData', async (o) => ({ ...(await o<typeof import('../samletData')>()), hentSamlet: mocks.hentSamlet, hentPersonStatus: mocks.hentPersonStatus }));

import Redaktion from '../../Redaktion';
import { slaaOevetilstandTil } from '../../test/oevetilstand';
import { GAMMEL, NY, model, raekke, relation, samlet, udskudt } from './fixtur';

const ORG = '900060';
const embede = (id: number, personId: string, over: Partial<PersonRelation> = {}) => relation(id, personId, {
  art: 'hverv', objektType: 'organisation', objektId: ORG, navn: 'Eksempelamt', rolle: 'amtmand', rolleRaa: 'amtmand',
  periode: '1730–47', periodeRaa: '1730–47', valgtAssertionId: String(id + 500), ...over });
const data = (...relationer: PersonRelation[]) => samlet([raekke(NY, 'fødsel', '1702')], { relationer });
const status = (over: Record<string, object> = {}) => async (ids: string[]) =>
  ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false, ...over[id] }));
const FORVENTET = { rolle: 'amtmand', periode_raw: '1730–47', period_type: null, valgt_assertion_id: '900901' };

const SKRIV = ['red_tilfoej_embede', 'red_ret_embede', 'red_slet_relation'];
let skriv: (navn: string, args: unknown) => unknown;
let opslag: () => unknown; // hvad databasen siger, at handlingen har ændret
beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  skriv = () => ({ data: 900499, error: null });
  opslag = () => ({ data: { saet: [], antal: 1 }, error: null });
  mocks.rpc.mockImplementation((navn: string, args: unknown) => rpcSvar((navn === 'red_historik' ? { data: { saet: [], naeste_foer_id: null }, error: null }
    : navn === 'red_min_handling' ? opslag() : SKRIV.includes(navn) ? skriv(navn, args) : { data: null, error: null }) as never));
  mocks.currentSession.mockResolvedValue({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' });
  mocks.loadModel.mockImplementation(async (o?: { collapse?: boolean }) => (o?.collapse === false ? null : model()));
  mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY)));
  mocks.hentPersonStatus.mockImplementation(status());
  mocks.fetchEntityRecords.mockResolvedValue([{ id: ORG, label: 'Eksempelamt', sub: 'amt', badge: '◈' }, { id: '900061', label: 'Eksempelorden', sub: 'orden', badge: '◈' }]);
  mocks.fetchEmbedeRoller.mockResolvedValue(['amtmand', 'ridder']);
  mocks.fetchPersonRelationer.mockResolvedValue([]);
  window.history.pushState(null, '', `/redaktion/person/${NY}/samlet`);
});
afterEach(() => vi.restoreAllMocks());

const kald = (navn: string) => mocks.rpc.mock.calls.filter((c) => c[0] === navn).map((c) => c[1]);
const skrevne = () => SKRIV.flatMap(kald);
const sektion = () => within(screen.getByRole('region', { name: 'Embeder' }));
const panel = () => within(screen.getByRole('dialog', { name: /^(Ret:|Tilføj et embede)/ }));
const lukket = () => screen.queryByRole('dialog', { name: /^(Ret:|Tilføj et embede)/ }) === null;
const felt = (navn: string | RegExp) => panel().getByLabelText(navn) as HTMLInputElement;
const saet = (navn: string | RegExp, v: string) => fireEvent.change(felt(navn), { target: { value: v } });
const gem = () => panel().getByRole('button', { name: 'Gem' });
const klar = () => gem().getAttribute('aria-disabled') === 'false';
const gemNu = () => act(async () => { fireEvent.click(gem()); });
const kvittering = () => document.querySelector('[data-kvittering]')?.textContent ?? '';
// Hovedteksten i den region, skærmlæseren læser op.
const hovedtekst = () => within(document.querySelector<HTMLElement>('[data-kvittering][role=status]')!).getByTestId('kvittering-tekst').textContent;
const I_FORVEJEN = 'Embedet stod der i forvejen med samme kilde. Intet er ændret.';

async function side() {
  render(<Redaktion />);
  await screen.findByRole('region', { name: 'Embeder' });
}
async function aabnTilfoej() {
  await side();
  await act(async () => { fireEvent.click(sektion().getByRole('button', { name: 'Tilføj et embede' })); });
}
async function udfyld(over: { rolle?: string; periode?: string; citat?: string } = {}) {
  saet('Organisation', 'orden');
  fireEvent.click(panel().getByRole('button', { name: /Eksempelorden/ }));
  saet('Rolle', over.rolle ?? 'ridder');
  saet(/^Periode/, over.periode ?? '1745');
  saet('Kilde', '8');
  saet('Trykt side', '55');
  saet('Bogens ordlyd', over.citat ?? 'Ridder 1745');
}
async function aabnRet(navn: string | RegExp = /^Ret amtmand/) {
  await side();
  await act(async () => { fireEvent.click(sektion().getByRole('button', { name: navn })); });
}

describe('tilføj et embede', () => {
  test('tilfoej_sender_alt: alle felter sendes trimmet, embedet lægges på den nyeste række, og siden hentes igen', async () => {
    await aabnTilfoej();
    await udfyld({ rolle: '\u00a0ridder\n', periode: ' 1745\u00a0', citat: '\n Ridder 1745 \u00a0' });
    expect(panel().getByText('Læserne ser: ridder · Eksempelorden, 1745')).toBeTruthy();
    expect(panel().getByText('Embedet lægges på personens post i DAA 2018-20.')).toBeTruthy();
    await gemNu();
    expect(kald('red_tilfoej_embede')).toEqual([{ p_person_id: Number(NY), p_organisation_id: 900061, p_rolle: 'ridder', p_periode_raw: '1745',
      p_naevnt_som: false, p_source_id: 8, p_side_trykt: '55', p_citat: 'Ridder 1745' }]);
    await waitFor(() => expect(lukket()).toBe(true));
    expect(mocks.hentSamlet).toHaveBeenCalledTimes(2);
    expect(kvittering()).toContain('Embede tilføjet');
    expect(kvittering()).toContain('Læserne ser: ridder · Eksempelorden, 1745');
    await waitFor(() => expect(document.activeElement).toBe(sektion().getByRole('button', { name: 'Tilføj et embede' })));
  });
  test('kilde_og_citat_kraeves: »Gem« er slået fra, til organisation, rolle, kilde og bogens ordlyd er der; kun blanktegn tæller ikke', async () => {
    await aabnTilfoej();
    await udfyld();
    expect(klar()).toBe(true);
    for (const [navn, fuld, blank] of [['Rolle', 'ridder', '\u00a0\n '], ['Bogens ordlyd', 'Ridder', '\n\u00a0'], ['Kilde', '8', '']]) {
      saet(navn, blank);
      expect(klar(), navn).toBe(false);
      await gemNu();
      saet(navn, fuld);
      expect(klar(), navn).toBe(true);
    }
    saet('Organisation', 'Eks');
    expect(klar()).toBe(false);
    expect(skrevne()).toEqual([]);
    // Kilden er bogen selv: hverken »Hvis ord er det?« eller en note, som databasen ikke kunne gemme.
    expect(panel().queryByText('Hvis ord er det?')).toBeNull();
    expect(panel().queryByLabelText(/^Note/)).toBeNull();
  });
  test('saa_afvises_i_tilfoej_men_ikke_i_ret', async () => {
    await aabnTilfoej();
    await udfyld({ periode: 's.å.' });
    expect(klar()).toBe(false);
    expect(panel().getByText('Perioden mangler et årstal. Skriv et årstal, eller lad feltet stå tomt.')).toBeTruthy();
    saet(/^Periode/, '');
    expect(klar()).toBe(true);
    fireEvent.click(panel().getByRole('button', { name: 'Annullér' }));
    await act(async () => { fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' })); });
    await act(async () => { fireEvent.click(sektion().getByRole('button', { name: /^Ret amtmand/ })); });
    saet(/^Periode/, 's.å.');
    expect(klar()).toBe(true);
    await gemNu();
    expect(kald('red_ret_embede')).toEqual([expect.objectContaining({ p_periode_raw: 's.å.' })]);
  });
  test('rolleforslag er de roller, der findes i forvejen', async () => {
    await aabnTilfoej();
    const liste = document.getElementById(felt('Rolle').getAttribute('list')!)!;
    await waitFor(() => expect([...liste.querySelectorAll('option')].map((o) => o.value)).toEqual(['amtmand', 'ridder']));
  });
  test('kunne organisationerne ikke hentes, siger formularen det og kan prøve igen', async () => {
    mocks.fetchEntityRecords.mockRejectedValueOnce(new Error('opdigtet fejl'));
    await aabnTilfoej();
    expect(panel().getByText(/Organisationerne kunne ikke hentes/)).toBeTruthy();
    await act(async () => { fireEvent.click(panel().getByRole('button', { name: 'Prøv igen' })); });
    saet('Organisation', 'orden');
    expect(panel().getByRole('button', { name: /Eksempelorden/ })).toBeTruthy();
  });
  test('en ukendt kilde: kernens danske sætning står ved kildefeltet, og det skrevne bliver', async () => {
    skriv = () => ({ data: null, error: { message: 'KILDE_UKENDT: kilden 8 findes ikke (side »55«)', code: '22023' } });
    await aabnTilfoej();
    await udfyld();
    await gemNu();
    expect((await panel().findByText('Der mangler en gyldig kilde. Vælg en kilde, og gem igen.')).getAttribute('role')).toBe('alert');
    expect(felt('Rolle').value).toBe('ridder');
    expect(screen.queryByRole('dialog', { name: /fejlede/ })).toBeNull();
  });
  test('ses ikke af læserne: panelet og kvitteringen siger det', async () => {
    mocks.hentPersonStatus.mockImplementation(status({ [NY]: { upubliceret: true } }));
    await aabnTilfoej();
    await udfyld();
    const tekst = 'Gæster ser det ikke, for personens post i DAA 2018-20 er ikke publiceret';
    expect(panel().getByText(tekst)).toBeTruthy();
    expect(panel().queryByText(/Læserne ser/)).toBeNull();
    await gemNu();
    expect(kvittering()).toContain(tekst);
    expect(kvittering()).not.toContain('Læserne ser');
  });
  test('en person, gæster ikke kan se: »Gæster ser ikke siden«', async () => {
    mocks.hentPersonStatus.mockImplementation(status({ [NY]: { levende: true } }));
    await aabnTilfoej();
    await udfyld();
    expect(panel().getByText('Gæster ser ikke siden')).toBeTruthy();
  });
  test('findes embedet i forvejen, siger panelet det, og er svaret den samme række, siger kvitteringen, at intet er ændret', async () => {
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY, { objektId: '900061', navn: 'Eksempelorden', rolle: 'ridder', rolleRaa: 'ridder', periode: '1745', periodeRaa: '1745' })));
    skriv = () => ({ data: 900401, error: null });
    await aabnTilfoej();
    await udfyld();
    expect(panel().getByText(/Embedet står allerede på personen/)).toBeTruthy();
    await gemNu();
    expect(hovedtekst()).toBe(I_FORVEJEN);
    expect(kvittering()).not.toContain('Embede tilføjet');
    expect(kvittering()).not.toContain('Læserne ser');
  });
  test('to faner: embedet er tilføjet i en anden fane, så listen her kender det ikke; databasens nul ændringer afgør det', async () => {
    opslag = () => ({ data: { saet: [], antal: 0 }, error: null });
    await aabnTilfoej();
    await udfyld();
    expect(panel().queryByText(/Embedet står allerede på personen/)).toBeNull();
    await gemNu();
    await waitFor(() => expect(hovedtekst()).toBe(I_FORVEJEN));
    expect(kvittering()).not.toContain('Embede tilføjet');
    expect(kald('red_min_handling')).toHaveLength(1); // det opslag, kvitteringen laver i forvejen
  });
  test('fejler opslaget, påstås det ikke, at intet er ændret', async () => {
    opslag = () => ({ data: null, error: { message: 'opdigtet fejl' } });
    await aabnTilfoej();
    await udfyld();
    await gemNu();
    await waitFor(() => expect(kald('red_min_handling').length).toBeGreaterThan(0));
    await act(async () => { await new Promise((r) => setTimeout(r, 20)); });
    expect(hovedtekst()).toBe('Embede tilføjet');
  });
  test('et sent svar fra opslaget rører ikke næste skrivnings kvittering', async () => {
    const sent = udskudt();
    const svarene = [sent.loefte, { data: { saet: [], antal: 1 }, error: null }];
    opslag = () => svarene.shift();
    await aabnTilfoej();
    await udfyld();
    await gemNu();
    await waitFor(() => expect(lukket()).toBe(true));
    await act(async () => { fireEvent.click(sektion().getByRole('button', { name: /^Ret amtmand/ })); });
    saet('Rolle', 'stiftamtmand');
    await gemNu();
    await act(async () => { sent.loes({ data: { saet: [], antal: 0 }, error: null }); });
    expect(hovedtekst()).toBe('Embede rettet');
  });
});

describe('en organisation, der mangler', () => {
  test('»Tilføj« siger, at nye ikke kan oprettes, og sender ingen andre steder hen', async () => {
    await aabnTilfoej();
    saet('Organisation', 'findes ikke');
    expect(panel().getByText('Ingen organisation med det navn. Nye organisationer kan ikke oprettes endnu.')).toBeTruthy();
  });
  test('»Ret« på redaktionens eget embede nævner vejen, der findes', async () => {
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY, { oprindelse: 'redaktion' })));
    await aabnRet();
    expect(panel().getByText('Er det en forkert organisation? Fjern embedet, og tilføj det igen med den rigtige.')).toBeTruthy();
  });
});

describe('ret et embede', () => {
  test('ret_sender_forventet: kaldet bærer den tilstand, formularen blev åbnet med', async () => {
    await aabnRet();
    expect((panel().getByRole('radio', { name: 'Vi har læst bogen forkert' }) as HTMLInputElement).checked).toBe(true);
    expect(panel().getByText('Har du en bedre kilde? Det kan først rettes senere.')).toBeTruthy();
    expect(panel().getByText('Er det en forkert organisation? Den kan ikke rettes endnu.')).toBeTruthy();
    expect(panel().queryByRole('link')).toBeNull(); // den gamle visning kan det heller ikke
    expect(klar()).toBe(false); // intet ændret
    saet('Rolle', ' stiftamtmand\u00a0');
    expect(panel().getByText('Læserne ser: stiftamtmand · Eksempelamt, 1730–47')).toBeTruthy();
    await gemNu();
    expect(kald('red_ret_embede')).toEqual([{ p_relation_id: 900401, p_rolle: 'stiftamtmand', p_periode_raw: '1730–47', p_naevnt_som: false, p_forventet: FORVENTET }]);
    await waitFor(() => expect(lukket()).toBe(true));
    expect(kvittering()).toContain('Embede rettet');
    expect(kvittering()).toContain('Læserne ser: stiftamtmand · Eksempelamt, 1730–47');
    await waitFor(() => expect(document.activeElement).toBe(sektion().getByRole('button', { name: /^Ret amtmand/ })));
  });
  test('en rolle af kun blanktegn kan ikke gemmes', async () => {
    await aabnRet();
    saet('Rolle', '\u00a0\n');
    expect(klar()).toBe(false);
  });
  test('naevnt_som_saettes_og_fjernes', async () => {
    await aabnRet();
    fireEvent.click(felt(/^Nævnt som/));
    expect(panel().getByText('Læserne ser: nævnt som amtmand · Eksempelamt, 1730–47')).toBeTruthy();
    await gemNu();
    expect(kald('red_ret_embede')).toEqual([expect.objectContaining({ p_naevnt_som: true, p_forventet: FORVENTET })]);
  });
  test('»nævnt som« kan fjernes igen', async () => {
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY, { periodType: 'floruit' })));
    await aabnRet(/^Ret nævnt som amtmand/);
    expect(felt(/^Nævnt som/).checked).toBe(true);
    fireEvent.click(felt(/^Nævnt som/));
    await gemNu();
    expect(kald('red_ret_embede')).toEqual([expect.objectContaining({ p_naevnt_som: false, p_forventet: { ...FORVENTET, period_type: 'floruit' } })]);
  });
  test('uden_periode_kan_rettes: ingen periode er null, også i det forventede', async () => {
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY, { periode: '', periodeRaa: null })));
    await aabnRet();
    saet('Rolle', 'stiftamtmand');
    await gemNu();
    expect(kald('red_ret_embede')).toEqual([expect.objectContaining({ p_periode_raw: null, p_forventet: { ...FORVENTET, periode_raw: null } })]);
  });
  test('uden_paastand_forklares: intet »Ret«, men forklaringen og »Fjern«', async () => {
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY, { oprindelse: 'ingen', valgtAssertionId: null })));
    await side();
    expect(sektion().getByText('Embedet har ingen kilde og kan ikke rettes. Fjern det, og tilføj det igen med kilde.')).toBeTruthy();
    expect(sektion().queryByRole('button', { name: /^Ret/ })).toBeNull();
    expect(sektion().getByRole('button', { name: /^Fjern amtmand/ })).toBeTruthy();
  });
  test('ingen afklaret kilde, eller kunne den ikke hentes: grunden står i stedet for »Ret«', async () => {
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY, { valgtAssertionId: null }), embede(900402, NY, { rolle: 'ridder', rolleRaa: 'ridder', valgtAssertionId: undefined })));
    await side();
    expect(sektion().getByText(/^Det er ikke afklaret, hvilken kilde embedet bygger på/)).toBeTruthy();
    expect(sektion().getByText('Embedets kilde kunne ikke hentes, så det kan ikke rettes lige nu. Hent siden igen.')).toBeTruthy();
    expect(sektion().queryByRole('button', { name: /^Ret/ })).toBeNull();
  });
  test('aendret_imens_genhenter: linjen hentes igen, det skrevne bliver, og næste »Gem« bygger på det nye', async () => {
    let foerste = true;
    skriv = () => (foerste ? (foerste = false, { data: null, error: { message: 'EMBEDE_AENDRET_IMENS: embedet er ændret af en anden, siden du åbnede det', code: 'PT409' } }) : { data: 900401, error: null });
    await aabnRet();
    saet('Rolle', 'stiftamtmand');
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY, { periode: '1731–47', periodeRaa: '1731–47', valgtAssertionId: '900999' })));
    await gemNu();
    await waitFor(() => expect(mocks.hentSamlet).toHaveBeenCalledTimes(2));
    expect((await panel().findByText(/Embedet er ændret imens\. Siden er hentet igen/)).getAttribute('role')).toBe('alert');
    expect(panel().getByText('Nu står der: amtmand · Eksempelamt, 1731–47')).toBeTruthy();
    expect(screen.queryByRole('dialog', { name: /fejlede/ })).toBeNull();
    expect(felt('Rolle').value).toBe('stiftamtmand');
    expect(felt(/^Periode/).value).toBe('1731–47'); // urørt: følger med
    await gemNu();
    expect(kald('red_ret_embede')[1]).toEqual({ p_relation_id: 900401, p_rolle: 'stiftamtmand', p_periode_raw: '1731–47', p_naevnt_som: false,
      p_forventet: { rolle: 'amtmand', periode_raw: '1731–47', period_type: null, valgt_assertion_id: '900999' } });
  });
  test('er embedet fjernet imens, lukker formularen og viser det skrevne', async () => {
    skriv = () => ({ data: null, error: { message: 'RELATION_FINDES_IKKE: relation 900401 findes ikke', code: 'P0002' } });
    await aabnRet();
    saet('Rolle', 'stiftamtmand');
    mocks.hentSamlet.mockResolvedValue(data());
    await gemNu();
    const besked = await screen.findByRole('alert', { name: 'Formularen er lukket' });
    expect(besked.textContent).toContain('stiftamtmand');
    expect(lukket()).toBe(true);
  });
  test('samlet_linje_vaelg_udgave: står linjen i flere udgaver, vælges udgaven først', async () => {
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY), embede(900402, GAMMEL)));
    await aabnRet();
    expect(panel().queryByLabelText('Rolle')).toBeNull();
    expect(klar()).toBe(false);
    expect(panel().getAllByRole('radio').map((r) => r.closest('label')!.textContent)).toEqual(['DAA 2018-20', 'DAA 1939', 'Vi har læst bogen forkert']);
    fireEvent.click(panel().getByRole('radio', { name: 'DAA 1939' }));
    saet('Rolle', 'stiftamtmand');
    expect(panel().getByText('Læserne ser: stiftamtmand · Eksempelamt, 1730–47. De ser stadig også embedet, som det står i DAA 2018-20')).toBeTruthy();
    // Et andet valg forlader det skrevne: der spørges først.
    fireEvent.click(panel().getByRole('radio', { name: 'DAA 2018-20' }));
    fireEvent.click(within(await screen.findByRole('dialog', { name: 'Du har ugemte ændringer' })).getByRole('button', { name: 'Bliv' }));
    expect(felt('Rolle').value).toBe('stiftamtmand');
    await gemNu();
    expect(kald('red_ret_embede')).toEqual([expect.objectContaining({ p_relation_id: 900402, p_forventet: { ...FORVENTET, valgt_assertion_id: '900902' } })]);
  });
});

describe('et rettet embede', () => {
  // Bogens påstand er 900801; den valgte (900901) er redaktionens rettelse.
  const BOGENS = { assertionId: '900801', rolle: 'amtmand', periode: '1703–47', naevnt: false };
  const rettet = (over: Partial<PersonRelation> = {}) => embede(900401, NY, { oprindelige: [BOGENS], ...over });
  const vis = (...r: PersonRelation[]) => mocks.hentSamlet.mockResolvedValue(data(...r));
  test('»Ret« viser, hvad der stod før rettelsen, uden at gætte på organisationen', async () => {
    vis(rettet());
    await aabnRet();
    expect(panel().getByText('Før rettelsen stod der: amtmand, 1703–47')).toBeTruthy();
  });
  test('»nævnt som« og en manglende periode siges, som påstanden har dem', async () => {
    vis(rettet({ oprindelige: [{ ...BOGENS, periode: null, naevnt: true }] }));
    await aabnRet();
    expect(panel().getByText('Før rettelsen stod der: nævnt som amtmand, uden periode')).toBeTruthy();
  });
  test('er bogens påstand den valgte, står der ikke noget ekstra', async () => {
    vis(rettet({ oprindelige: [{ ...BOGENS, assertionId: '900901' }] }));
    await aabnRet();
    expect(panel().queryByText(/^Før rettelsen|^Bogens ord/)).toBeNull();
    expect(sektion().queryByText('Rettet af redaktionen')).toBeNull();
  });
  test.each([['fejlede opslaget', undefined], ['gav opslaget ingen påstand', []]])('%s, siges det, og intet mærke påstår noget', async (_n, oprindelige) => {
    vis(rettet({ oprindelige }));
    await aabnRet();
    expect(panel().getByText('Det kunne ikke hentes, hvad der stod før rettelsen. Hent siden igen for at se det.')).toBeTruthy();
    expect(sektion().queryByText('Rettet af redaktionen')).toBeNull();
  });
  test('redaktionens eget, siden rettet: det første kaldes ikke bogens', async () => {
    vis(rettet({ oprindelse: 'redaktion' }));
    await aabnRet();
    expect(panel().getByText('Før rettelsen stod der: amtmand, 1703–47')).toBeTruthy();
    expect(panel().queryByText(/^Bogen står med/)).toBeNull();
  });
  test('mærkerne: redaktionens eget, bogens rettede og bogens urørte', async () => {
    vis(rettet(), embede(900402, NY, { rolle: 'ridder', rolleRaa: 'ridder', oprindelse: 'redaktion' }),
      embede(900403, NY, { rolle: 'herold', rolleRaa: 'herold', oprindelige: [{ ...BOGENS, assertionId: '900903' }] }));
    await side();
    const linje = (rolle: RegExp) => within(sektion().getByText(rolle).closest('li')!);
    expect(linje(/^amtmand/).getByText('Rettet af redaktionen')).toBeTruthy();
    expect(linje(/^ridder/).getByText('Redaktionens oplysning')).toBeTruthy();
    expect(linje(/^herold/).queryByText(/redaktionen/i)).toBeNull();
  });
  test('står linjen i flere udgaver, siger mærket, hvilken der er rettet', async () => {
    vis(rettet(), embede(900402, GAMMEL, { oprindelige: [{ ...BOGENS, assertionId: '900902' }] }));
    await side();
    expect(sektion().getByText('Rettet af redaktionen (DAA 2018-20)')).toBeTruthy();
  });
});

describe('fjern et embede', () => {
  test('fjern_kun_egne: »Fjern« kun ved redaktionens egne og dem uden kilde, og der spørges først', async () => {
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY), embede(900402, NY, { rolle: 'ridder', rolleRaa: 'ridder', oprindelse: 'redaktion' }),
      embede(900403, NY, { rolle: 'herold', rolleRaa: 'herold', oprindelse: 'ukendt' })));
    await side();
    expect(sektion().getAllByRole('button', { name: /^Fjern/ }).map((b) => b.getAttribute('aria-label'))).toEqual(['Fjern ridder · Eksempelamt, 1730–47']);
    fireEvent.click(sektion().getByRole('button', { name: /^Fjern ridder/ }));
    const d = within(await screen.findByRole('dialog', { name: 'Fjern embedet?' }));
    expect(d.getByText('ridder · Eksempelamt, 1730–47')).toBeTruthy();
    expect(d.getByText('Læserne ser det ikke længere.')).toBeTruthy();
    expect(skrevne()).toEqual([]);
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY)));
    await act(async () => { fireEvent.click(d.getByRole('button', { name: 'Fjern embedet' })); });
    expect(kald('red_slet_relation')).toEqual([{ p_relation_id: 900402 }]);
    expect(hovedtekst()).toBe('Embede fjernet');
    await waitFor(() => expect(sektion().queryByText(/ridder/)).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(sektion().getByRole('button', { name: 'Tilføj et embede' })));
  });
  test('kun den ene udgaves embede fjernes: knappen og spørgsmålet nævner udgaven', async () => {
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY, { oprindelse: 'redaktion' }), embede(900402, GAMMEL)));
    await side();
    fireEvent.click(sektion().getByRole('button', { name: 'Fjern amtmand · Eksempelamt, 1730–47 (DAA 2018-20)' }));
    const d = within(await screen.findByRole('dialog', { name: 'Fjern embedet?' }));
    expect(d.getByText('Læserne ser det stadig, som det står i DAA 1939.')).toBeTruthy();
  });
});

describe('øvetilstand, ugemt tekst og den gamle skærm', () => {
  test('oevetilstand_intet_kald: formularen bliver stående, og kvitteringen lover ikke noget om læserne', async () => {
    await aabnTilfoej();
    await udfyld();
    await slaaOevetilstandTil();
    await gemNu();
    expect(skrevne()).toEqual([]);
    expect(lukket()).toBe(false);
    expect(felt('Rolle').value).toBe('ridder');
    expect(kvittering()).not.toContain('Læserne ser');
  });
  test('øvetilstand, »Ret«: intet kald, og formularen bliver stående', async () => {
    await aabnRet();
    await slaaOevetilstandTil();
    saet('Rolle', 'stiftamtmand');
    await gemNu();
    expect(hovedtekst()).toBe('Øvetilstand: ville rette et embede. Intet er gemt.');
    expect(skrevne()).toEqual([]);
    expect(felt('Rolle').value).toBe('stiftamtmand');
    expect(kvittering()).not.toContain('Læserne ser');
  });
  test('øvetilstand, »Fjern«: intet kald, og embedet står der stadig', async () => {
    mocks.hentSamlet.mockResolvedValue(data(embede(900401, NY, { oprindelse: 'redaktion' })));
    await side();
    await slaaOevetilstandTil();
    fireEvent.click(sektion().getByRole('button', { name: /^Fjern amtmand/ }));
    const d = within(await screen.findByRole('dialog', { name: 'Fjern embedet?' }));
    await act(async () => { fireEvent.click(d.getByRole('button', { name: 'Fjern embedet' })); });
    expect(hovedtekst()).toMatch(/^Øvetilstand: .*Intet er gemt\.$/);
    expect(skrevne()).toEqual([]);
    expect(sektion().getByText('amtmand · Eksempelamt')).toBeTruthy();
  });
  test('ugemt_advarsel: at lukke eller skifte linje spørger først', async () => {
    await aabnRet();
    saet('Rolle', 'stiftamtmand');
    fireEvent.click(panel().getByRole('button', { name: 'Annullér' }));
    const d = await screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
    fireEvent.click(within(d).getByRole('button', { name: 'Bliv' }));
    expect(felt('Rolle').value).toBe('stiftamtmand');
    fireEvent.click(sektion().getByRole('button', { name: 'Tilføj et embede' }));
    await act(async () => { fireEvent.click(within(await screen.findByRole('dialog', { name: 'Du har ugemte ændringer' })).getByRole('button', { name: 'Forlad uden at gemme' })); });
    expect(screen.getByRole('dialog', { name: 'Tilføj et embede' })).toBeTruthy();
  });
  test('gammel_knap_bruger_ny_form: »+ Tilføj hverv« åbner formularen og skriver på den åbne række', async () => {
    window.history.pushState(null, '', `/redaktion/person/${GAMMEL}`);
    render(<Redaktion />);
    const knap = await screen.findByText('+ Tilføj hverv');
    await act(async () => { fireEvent.click(knap); });
    await udfyld();
    expect(panel().queryByText(/Læserne ser/)).toBeNull(); // skærmen ved ikke, hvad læserne ser
    await gemNu();
    expect(kald('red_tilfoej_embede')).toEqual([expect.objectContaining({ p_person_id: Number(GAMMEL), p_organisation_id: 900061, p_citat: 'Ridder 1745' })]);
    expect(kald('red_tilfoej_relation')).toEqual([]);
    await waitFor(() => expect(lukket()).toBe(true));
  });
  test('den gamle skærm: står embedet der i forvejen, siger kvitteringens hovedtekst det', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([embede(900401, GAMMEL)]);
    skriv = () => ({ data: 900401, error: null });
    window.history.pushState(null, '', `/redaktion/person/${GAMMEL}`);
    render(<Redaktion />);
    const knap = await screen.findByText('+ Tilføj hverv');
    await act(async () => { fireEvent.click(knap); });
    await udfyld();
    await gemNu();
    expect(hovedtekst()).toBe(I_FORVEJEN);
    expect(kvittering()).not.toContain('Embede tilføjet');
  });
  test('et medlem får ikke »+ Tilføj hverv«: der er intet kildeløst forslag at sende', async () => {
    mocks.currentSession.mockResolvedValue({ email: 'medlem@example.dk', role: 'medlem', userId: 'u2' });
    window.history.pushState(null, '', `/redaktion/person/${GAMMEL}`);
    render(<Redaktion />);
    await screen.findByText('Embeder, rang & hverv');
    expect(screen.queryByText('+ Tilføj hverv')).toBeNull();
  });
});
