// @vitest-environment jsdom
// Ret et ejerforhold på den samlede side (#552). Arbejdsbordet og skrivevejen er de rigtige; kun `supabase.rpc` og læsningerne
// er mocket. Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { PersonRelation } from '../../../data/redaktionRead';
import { rpcSvar } from '../../../test/rpcSvar';

const mocks = vi.hoisted(() => ({ rpc: vi.fn(), currentSession: vi.fn(), loadModel: vi.fn(), hentSamlet: vi.fn(), hentPersonStatus: vi.fn(), fetchPersonRelationer: vi.fn() }));
vi.mock('../../../supabase', () => {
  const tom: unknown = new Proxy(function kaede() {}, {
    get: (_t, p) => (p === 'then' ? (r: (v: unknown) => unknown) => r({ data: [], error: null }) : () => tom),
  });
  return { supabase: { rpc: mocks.rpc, from: () => tom, storage: { from: () => tom }, auth: { onAuthStateChange: vi.fn() } } };
});
vi.mock('../../../data/personPurge', async (o) => ({ ...(await o<typeof import('../../../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]) }));
vi.mock('../../../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
// samletData er den rigtige bortset fra de to hentninger: genlæsningen før »Gem« går gennem fetchPersonRelationer.
vi.mock('../../../data/redaktionRead', async (o) => ({
  ...(await o<typeof import('../../../data/redaktionRead')>()),
  fetchRedaktionPersoner: vi.fn(async () => ['900001', '900002'].map((id) => ({ id, navn: 'Henrik Eksempel', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }))),
  fetchSources: vi.fn(async () => []), fetchPersonEvidence: vi.fn(async () => ({ felter: {}, koen: null })), fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchPersonNarrativeRecords: vi.fn(async () => ({ records: [], legacyPublications: [] })),
}));
vi.mock('../../../data/model', async (o) => ({ ...(await o<typeof import('../../../data/model')>()), loadModel: mocks.loadModel }));
vi.mock('../../samletData', async (o) => ({ ...(await o<typeof import('../../samletData')>()), hentSamlet: mocks.hentSamlet, hentPersonStatus: mocks.hentPersonStatus }));

import Redaktion from '../../../Redaktion';
import { slaaOevetilstandTil } from '../../../test/oevetilstand';
import { GAMMEL, NY, model, raekke, relation, samlet, udskudt } from '../../__tests__/fixtur';

const ejer = (id: number, personId: string, over: Partial<PersonRelation> = {}) => relation(id, personId, { periode: '1730–47', periodeRaa: '1730–47', ...over });
const forpagter = { rolle: 'forpagter', rolleRaa: 'forpagter' };
const data = (...relationer: PersonRelation[]) => samlet([raekke(NY, 'fødsel', '1702'), raekke(GAMMEL, 'fødsel', '1702')], { relationer });
/** Siden viser rækkerne, og genlæsningen før »Gem« ser de samme. */
function vis(...relationer: PersonRelation[]) {
  mocks.hentSamlet.mockResolvedValue(data(...relationer));
  nu(...relationer);
}
const nu = (...relationer: PersonRelation[]) => mocks.fetchPersonRelationer.mockImplementation(async (id: string) => relationer.filter((r) => r.personId === id));

let skriv: () => unknown;
beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  skriv = () => ({ data: 900499, error: null });
  mocks.rpc.mockImplementation((navn: string) => rpcSvar((navn === 'red_historik' ? { data: { saet: [], naeste_foer_id: null }, error: null }
    : navn === 'red_min_handling' ? { data: { saet: [], antal: 1 }, error: null } : navn === 'red_ret_ejerforhold' ? skriv() : { data: null, error: null }) as never));
  mocks.currentSession.mockResolvedValue({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' });
  mocks.loadModel.mockImplementation(async (o?: { collapse?: boolean }) => (o?.collapse === false ? null : model()));
  mocks.hentPersonStatus.mockImplementation(async (ids: string[]) => ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false })));
  vis(ejer(900401, NY));
  window.history.pushState(null, '', `/redaktion/person/${NY}/samlet`);
});
afterEach(() => vi.restoreAllMocks());

const skrevne = () => mocks.rpc.mock.calls.filter((c) => c[0] === 'red_ret_ejerforhold').map((c) => c[1]);
const sektion = () => within(screen.getByRole('region', { name: 'Godser' }));
const panel = () => within(screen.getByRole('dialog', { name: /^Ret:/ }));
const lukket = () => screen.queryByRole('dialog', { name: /^Ret:/ }) === null;
const rolle = () => panel().getByLabelText('Rolle') as HTMLSelectElement;
const periode = () => panel().getByLabelText(/^Periode/) as HTMLInputElement;
const saet = (el: HTMLElement, v: string) => fireEvent.change(el, { target: { value: v } });
const gem = () => panel().getByRole('button', { name: 'Gem' });
const klar = () => gem().getAttribute('aria-disabled') === 'false';
const gemNu = () => act(async () => { fireEvent.click(gem()); });
const kvittering = () => document.querySelector('[data-kvittering]')?.textContent ?? '';
async function side() {
  render(<Redaktion />);
  await screen.findByRole('region', { name: 'Godser' });
}
async function aabn(navn: string | RegExp = 'Ret Eksempelgård') {
  await side();
  await act(async () => { fireEvent.click(sektion().getByRole('button', { name: navn })); });
}

describe('ret et ejerforhold', () => {
  test('rolle og periode sendes trimmet, siden hentes igen, og kvitteringen siger, hvad læserne ser', async () => {
    await aabn();
    expect([...rolle().options].map((o) => o.textContent)).toEqual(['Ejer', 'Medejer', 'Panthaver', 'Forpagter', 'Lejer']);
    expect(klar()).toBe(false);
    saet(periode(), '1730–47\u00a0'); // kun blanktegn til forskel
    expect(klar()).toBe(false);
    saet(rolle(), 'medejer');
    saet(periode(), '\u00a01731–47 ');
    expect(panel().getByText('Læserne ser: Eksempelgård, 1731–47')).toBeTruthy();
    await gemNu();
    expect(skrevne()).toEqual([{ p_relation_id: 900401, p_rolle: 'medejer', p_periode_raw: '1731–47' }]);
    await waitFor(() => expect(lukket()).toBe(true));
    expect(mocks.hentSamlet).toHaveBeenCalledTimes(2);
    expect(kvittering()).toContain('Ejerforhold rettet');
    expect(kvittering()).toContain('Læserne ser: Eksempelgård, 1731–47');
    await waitFor(() => expect(document.activeElement).toBe(sektion().getByRole('button', { name: 'Ret Eksempelgård' })));
  });
  test('en tom periode sendes som ingen', async () => {
    await aabn();
    saet(periode(), ' \u00a0');
    await gemNu();
    expect(skrevne()).toEqual([{ p_relation_id: 900401, p_rolle: 'ejer', p_periode_raw: null }]);
  });
  test('flere_forhold_vaelg: er der flere forhold til godset, vælges der først', async () => {
    vis(ejer(900401, NY), ejer(900402, NY, { ...forpagter, periode: '', periodeRaa: null }), ejer(900403, GAMMEL));
    await aabn();
    expect(panel().getByText('Hvilket ejerforhold?')).toBeTruthy();
    expect(panel().queryByLabelText('Rolle')).toBeNull();
    expect(klar()).toBe(false);
    expect(panel().getAllByRole('radio').map((r) => r.closest('label')!.textContent)).toEqual(
      ['ejer, 1730–47 (DAA 2018-20)', 'forpagter (DAA 2018-20)', 'ejer, 1730–47 (DAA 1939)', 'Vi har læst bogen forkert']);
    fireEvent.click(panel().getByRole('radio', { name: 'ejer, 1730–47 (DAA 1939)' }));
    saet(periode(), '1731–47');
    expect(panel().getByText('Læserne ser det på personens side, når de vælger DAA 1939')).toBeTruthy();
    // Et andet valg forlader det skrevne: der spørges først.
    fireEvent.click(panel().getByRole('radio', { name: 'forpagter (DAA 2018-20)' }));
    fireEvent.click(within(await screen.findByRole('dialog', { name: 'Du har ugemte ændringer' })).getByRole('button', { name: 'Bliv' }));
    expect(periode().value).toBe('1731–47');
    await gemNu();
    expect(skrevne()).toEqual([{ p_relation_id: 900403, p_rolle: 'ejer', p_periode_raw: '1731–47' }]);
    expect(mocks.fetchPersonRelationer.mock.calls.at(-1)![0]).toBe(GAMMEL); // genlæst på forholdets egen række
  });
  test('forpagter_advarsel: »Vises ikke for læserne« står før »Gem« og på kvitteringen', async () => {
    await aabn();
    for (const r of ['forpagter', 'lejer']) {
      saet(rolle(), r);
      expect(panel().getByText('Vises ikke for læserne'), r).toBeTruthy();
      expect(panel().queryByText(/Læserne ser/)).toBeNull();
    }
    await gemNu();
    expect(skrevne()).toEqual([expect.objectContaining({ p_rolle: 'lejer' })]);
    await waitFor(() => expect(kvittering()).toContain('Vises ikke for læserne'));
  });
  test('forpagter_advarsel: står godset der på grund af et andet forhold, siges det', async () => {
    vis(ejer(900401, NY), ejer(900402, NY, { periode: '1750', periodeRaa: '1750' }));
    await aabn();
    fireEvent.click(panel().getByRole('radio', { name: /^ejer, 1750/ }));
    saet(periode(), '1751');
    expect(panel().getByText('Læserne ser: Eksempelgård, 1730–47, 1751')).toBeTruthy(); // i rækkernes orden
    saet(rolle(), 'forpagter');
    expect(panel().getByText('Vises ikke for læserne. De ser stadig godset på grund af et andet ejerforhold')).toBeTruthy();
  });
  test('gæster kan ikke se personen: det siges', async () => {
    mocks.hentPersonStatus.mockImplementation(async (ids: string[]) => ids.map((id) => ({ id, navn: null, levende: true, privat: false, upubliceret: false })));
    await aabn();
    saet(periode(), '1731–47');
    expect(panel().getByText('Gæster ser ikke siden')).toBeTruthy();
  });
});

describe('ændret imens', () => {
  test.each([['rollen', { rolle: 'medejer', rolleRaa: 'medejer' }], ['perioden', { periode: '1729–47', periodeRaa: '1729–47' }]] as [string, Partial<PersonRelation>][])(
    'forhold_aendret_imens, %s: intet sendes, siden hentes igen, det skrevne bliver, og næste »Gem« går igennem', async (_n, over) => {
      await aabn();
      saet(periode(), '1731–47');
      const venter = udskudt<ReturnType<typeof data>>();
      nu(ejer(900401, NY, over));
      mocks.hentSamlet.mockReturnValue(venter.loefte);
      await gemNu();
      expect(skrevne()).toEqual([]);
      expect(panel().getByText('Ejerforholdet er ændret imens. Siden hentes igen…')).toBeTruthy();
      expect(periode().value).toBe('1731–47');
      await act(async () => { venter.loes(data(ejer(900401, NY, over))); });
      expect(panel().getByText('Ejerforholdet er ændret imens. Siden er hentet igen, så se på den, før du retter.')).toBeTruthy();
      expect(panel().getByText(`Nu står der: ${over.rolle ?? 'ejer'}, ${over.periode ?? '1730–47'}`)).toBeTruthy();
      expect(periode().value).toBe('1731–47');
      expect(rolle().value).toBe(over.rolle ?? 'ejer'); // urørt: følger med
      await gemNu();
      expect(skrevne()).toEqual([{ p_relation_id: 900401, p_rolle: over.rolle ?? 'ejer', p_periode_raw: '1731–47' }]);
    });
  test('kan forholdet ikke læses igen, er det ikke »uændret«: intet sendes, og det skrevne bliver', async () => {
    await aabn();
    saet(periode(), '1731–47');
    mocks.fetchPersonRelationer.mockRejectedValue(new Error('afbrudt'));
    await gemNu();
    expect(skrevne()).toEqual([]);
    expect(panel().getByText(/^Det kunne ikke kontrolleres, om ejerforholdet er ændret imens, så intet er sendt\./)).toBeTruthy();
    expect(periode().value).toBe('1731–47');
  });
  test('er forholdet slettet imens, lukker formularen og viser det skrevne', async () => {
    await aabn();
    saet(periode(), '1731–47');
    vis();
    await gemNu();
    const besked = await screen.findByRole('alert', { name: 'Formularen er lukket' });
    expect(besked.textContent).toContain('1731–47');
    expect(besked.textContent).toContain('ejerforholdet ikke længere står på siden');
    expect(skrevne()).toEqual([]);
  });
  test('forladt, mens forholdet læses igen: intet sendes', async () => {
    await aabn();
    saet(periode(), '1731–47');
    const venter = udskudt<PersonRelation[]>();
    mocks.fetchPersonRelationer.mockReturnValue(venter.loefte);
    fireEvent.click(gem());
    fireEvent.click(panel().getByRole('button', { name: 'Annullér' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    await act(async () => { venter.loes([ejer(900401, NY)]); });
    expect(skrevne()).toEqual([]);
  });
});

describe('hvad der ikke kan rettes, og vejen til at tilføje', () => {
  test('ikke_gods_intet_ret: hverken »Ret« eller »Tilføj«', async () => {
    vis(ejer(900401, NY), ejer(900402, NY, { objektId: '900051', navn: 'Eksempellen', ikkeGods: true }));
    await side();
    expect(sektion().getAllByRole('button').map((b) => b.getAttribute('aria-label'))).toEqual(['Ret Eksempelgård']);
    expect(sektion().queryByRole('link', { name: /Eksempellen/ })).toBeNull();
  });
  test('uden kilde eller med en ukendt rolle: grunden står i stedet for »Ret«', async () => {
    vis(ejer(900401, NY, { oprindelse: 'ingen' }), ejer(900402, NY, { objektId: '900051', navn: 'Eksempelhus', rolle: 'fæster', rolleRaa: 'fæster' }));
    await side();
    expect(sektion().queryByRole('button')).toBeNull();
    expect(sektion().getByText('Ejerforholdet har ingen kilde og kan ikke rettes her.')).toBeTruthy();
    expect(sektion().getByText('Rollen kan ikke rettes her.')).toBeTruthy();
  });
  test('»Tilføj« går til godsets side i redaktionen', async () => {
    await side();
    expect(sektion().getByRole('link', { name: 'Tilføj et ejerforhold på siden for Eksempelgård' }).getAttribute('href')).toBe('/redaktion/estate/900050');
  });
  test('»Tilføj« spørger først, når der er ugemt tekst', async () => {
    await aabn();
    saet(periode(), '1731–47');
    fireEvent.click(sektion().getByRole('link', { name: /^Tilføj et ejerforhold/ }));
    fireEvent.click(within(await screen.findByRole('dialog', { name: 'Du har ugemte ændringer' })).getByRole('button', { name: 'Bliv' }));
    expect(periode().value).toBe('1731–47');
    expect(window.location.pathname).toBe(`/redaktion/person/${NY}/samlet`);
  });
});

test('øvetilstand: intet kald, og formularen bliver stående', async () => {
  await aabn();
  await slaaOevetilstandTil();
  saet(periode(), '1731–47');
  await gemNu();
  expect(skrevne()).toEqual([]);
  expect(periode().value).toBe('1731–47');
  expect(kvittering()).toContain('Øvetilstand: ville rette et ejerforhold. Intet er gemt.');
  expect(kvittering()).not.toContain('Læserne ser');
});
test('databasens afvisning: teksten er på dansk uden id, og det skrevne bliver', async () => {
  skriv = () => ({ data: null, error: { message: 'EJERFORHOLD_KILDE_UKLAR: den valgte påstand for ejerforhold 900401 har 2 citationer; præcis én kræves', code: '23514' } });
  await aabn();
  saet(periode(), '1731–47');
  await gemNu();
  expect(await screen.findByText(/^Det er ikke afklaret, hvilken kilde ejerforholdet bygger på/)).toBeTruthy();
  expect(periode().value).toBe('1731–47');
});
