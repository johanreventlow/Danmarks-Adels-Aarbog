// @vitest-environment jsdom
// »Ret« fra læsersiden (#552, etape 2d): adressen åbner arbejdsbordet på linjen. Arbejdsbordet, login og vagten over ugemt tekst
// er de rigtige; kun `supabase.rpc` og læsningerne er mocket. Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { PublicPersonFactRow } from '@daa/core';
import type { FeltEvidens, PersonRelation } from '../../data/redaktionRead';
import { rpcSvar } from '../../test/rpcSvar';

const mocks = vi.hoisted(() => ({ rpc: vi.fn(), currentSession: vi.fn(), signIn: vi.fn(), loadModel: vi.fn(), hentSamlet: vi.fn(), fetchPersonEvidence: vi.fn() }));
vi.mock('../../supabase', () => {
  const tom: unknown = new Proxy(function kaede() {}, {
    get: (_t, p) => (p === 'then' ? (r: (v: unknown) => unknown) => r({ data: [], error: null }) : () => tom),
  });
  return { supabase: { rpc: mocks.rpc, from: () => tom, storage: { from: () => tom }, auth: { onAuthStateChange: vi.fn() } } };
});
vi.mock('../../data/personPurge', async (o) => ({ ...(await o<typeof import('../../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]) }));
vi.mock('../../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: mocks.signIn, signOut: vi.fn() }));
vi.mock('../../data/redaktionRead', async (o) => ({
  ...(await o<typeof import('../../data/redaktionRead')>()),
  fetchRedaktionPersoner: vi.fn(async () => ['900001', '900002'].map((id) => ({ id, navn: 'Henrik Eksempel', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }))),
  fetchSources: vi.fn(async () => []), fetchPersonEvidence: mocks.fetchPersonEvidence,
  fetchPersonNarrativeRecords: vi.fn(async () => ({ records: [], legacyPublications: [] })), fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
}));
vi.mock('../../data/model', async (o) => ({ ...(await o<typeof import('../../data/model')>()), loadModel: mocks.loadModel }));
vi.mock('../samletData', async (o) => ({
  ...(await o<typeof import('../samletData')>()), hentSamlet: mocks.hentSamlet,
  hentPersonStatus: vi.fn(async (ids: string[]) => ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false }))),
}));

import Redaktion from '../../Redaktion';
import { navigate } from '../../router';
import { feltForFaktatype } from '../samletData';
import { GAMMEL, NY, model, raekke, redaktoerens, relation, samlet } from './fixtur';

const AENDRET = 'Linjen er ændret, siden du åbnede den. Find den her på siden.';
const tekst = (person: string, type: string, v: string, fact: number, over: Partial<PublicPersonFactRow> = {}) =>
  raekke(person, type, v, { fact_id: fact, assertion_id: fact + 100, ...over });

// Født er ens i begge udgaver, døden uenig, begravelsen kun i 1939.
const FOEDT = [tekst(NY, 'fødsel', '1702', 900501), tekst(GAMMEL, 'fødsel', '1702', 900502)];
const DOED = [tekst(NY, 'død', '1747', 900503), tekst(GAMMEL, 'død', '1741', 900504)];
const BEGRAVET = tekst(GAMMEL, 'begravelse', 'Eksempelkirken', 900505);
const ROWS = [...FOEDT, ...DOED, BEGRAVET];
const HVERV = relation(900021, NY, { art: 'hverv', objektType: 'organisation', objektId: '900060', navn: 'Eksempelamt', rolle: 'amtmand', periode: '1730–47', valgtAssertionId: '900901' });

/** Rækkerne som både læserens fakta og redaktionens evidens. */
function data(rows: PublicPersonFactRow[], relationer: PersonRelation[] = []) {
  const evidens = new Map<string, FeltEvidens[]>([[NY, []], [GAMMEL, []]]);
  const egne = new Set<string>();
  for (const r of rows) {
    if (r.source_id === null) egne.add(String(r.assertion_id));
    const liste = evidens.get(String(r.person_id))!;
    let f = liste.find((x) => x.factId === r.fact_id);
    if (!f) liste.push(f = { felt: feltForFaktatype(r.faktatype)!, faktatype: r.faktatype, factId: Number(r.fact_id), konklusionAssertionId: null, oplysninger: [], uenig: false, stedId: null, stedNavn: null });
    if (r.chosen) f.konklusionAssertionId = Number(r.assertion_id);
    f.oplysninger.push({ assertionId: Number(r.assertion_id), vaerdi: r.vaerdi_tekst ?? '', vaerdiTekst: r.vaerdi_tekst, dateRaw: r.date_raw,
      kilder: r.source_id === null ? [] : [{ sourceId: Number(r.source_id) }], erKonklusion: r.chosen, uforanderlig: r.source_id !== null });
  }
  return samlet(rows, { evidens, egne, relationer });
}
const viser = (rows: PublicPersonFactRow[] = ROWS, relationer: PersonRelation[] = []) => {
  mocks.hentSamlet.mockImplementation(async () => data(rows, relationer));
  mocks.fetchPersonEvidence.mockImplementation(async (id: string) => ({ felter: { alle: data(rows).evidens!.get(id)! }, koen: null }));
};

const rullet = vi.fn();
const adresse = () => window.location.pathname + window.location.search;
const gaaTil = (soeg: string, id = NY) => window.history.pushState(null, '', `/redaktion/person/${id}/samlet${soeg}`);
const dialog = () => screen.queryByRole('dialog', { name: /^Ret:/ });
const aabnet = (navn: RegExp | string) => screen.findByRole('dialog', { name: typeof navn === 'string' ? `Ret: ${navn}` : navn });
const valgtUdgave = () => within(screen.getByRole('group', { name: 'Udgave' })).getByRole('button', { pressed: true }).textContent;
const paaSiden = () => screen.findByRole('region', { name: 'Liv' });
const tilbageLinks = () => screen.queryAllByRole('link', { name: 'Tilbage til siden' });
const luk = () => fireEvent.click(within(dialog()!).getByRole('button', { name: /^Luk/ }));
const ro = () => act(async () => { await new Promise((r) => setTimeout(r, 20)); });
/** Skriver en bedre oplysning i den åbne formular uden at gemme. */
async function skriv() {
  await act(async () => { fireEvent.click(within(dialog()!).getByRole('radio', { name: 'Jeg har en bedre oplysning' })); });
  fireEvent.change(within(dialog()!).getByLabelText('Oplysning'), { target: { value: '1703' } });
}
const vis = async () => { const r = render(<Redaktion />); await paaSiden(); return r; };

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  Element.prototype.scrollIntoView = rullet;
  mocks.rpc.mockImplementation((navn: string) => rpcSvar((navn === 'red_historik' ? { data: { saet: [], naeste_foer_id: null }, error: null }
    : navn === 'red_min_handling' ? { data: { saet: [], antal: 0 }, error: null }
      : navn === 'public_person_facts' ? { data: ROWS, error: null } : { data: null, error: null }) as never));
  mocks.currentSession.mockResolvedValue({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' });
  mocks.loadModel.mockImplementation(async (o?: { collapse?: boolean }) => (o?.collapse === false ? null : model()));
  viser();
});
afterEach(async () => { await ro(); delete (Element.prototype as { scrollIntoView?: unknown }).scrollIntoView; });

describe('landingen', () => {
  test('aabner_formularen: linjen rulles i syne og får formularen', async () => {
    gaaTil('?udgave=8&fakta=900503');
    await vis();
    expect(await aabnet('Død')).toBeTruthy();
    expect(valgtUdgave()).toBe('DAA 2018-20');
    await waitFor(() => expect(rullet).toHaveBeenCalled());
    expect((rullet.mock.contexts[0] as HTMLElement).textContent).toContain('Død');
    expect(screen.queryByText(AENDRET)).toBeNull();
  });
  test('når formularen lukkes, fjernes id’erne uden et nyt trin, og fokus går til linjens knap', async () => {
    gaaTil('?udgave=8&fakta=900503');
    const trin = window.history.length;
    await vis();
    await aabnet('Død');
    luk();
    await waitFor(() => expect(dialog()).toBeNull());
    expect(adresse()).toBe(`/redaktion/person/${NY}/samlet?udgave=8`);
    expect(window.history.length).toBe(trin);
    expect(document.activeElement?.getAttribute('aria-label')).toBe('Ret Død');
  });
  test('embede_aabner_formularen', async () => {
    viser(ROWS, [HVERV]);
    gaaTil('?relation=900021');
    await vis();
    expect(await aabnet(/^Ret: .*amtmand/i)).toBeTruthy();
  });
  test('et ejerforhold åbnes på sit eget id, også når det ikke er det første på godset', async () => {
    const forhold = (id: number, periode: string) => relation(id, NY, { periode, periodeRaa: periode, valgtAssertionId: '900902' });
    viser(ROWS, [forhold(900022, '1710–20'), forhold(900023, '1730–40')]);
    gaaTil('?relation=900023');
    await vis();
    expect(await aabnet('Eksempelgård')).toBeTruthy();
    await waitFor(() => expect(rullet).toHaveBeenCalled());
  });
  test('to_ider_vaelg: to id’er på samme linje åbner den, og 2a’s valg af udgave gælder', async () => {
    viser([FOEDT[0], tekst(NY, 'fødsel', '1702', 900507)]); // to fakta på den nyeste række: så spørger 2a
    gaaTil('?fakta=900501,900507');
    await vis();
    const d = await aabnet('Født');
    await act(async () => { fireEvent.click(within(d).getByRole('radio', { name: 'Jeg har en bedre oplysning' })); });
    const valg = within(d).getByRole('group', { name: 'Hvilken oplysning gælder det?' });
    expect(within(valg).getAllByRole('radio').length).toBe(2);
    expect(screen.queryByRole('group', { name: 'Vælg linjen' })).toBeNull();
  });
  test('id_i_flere_linjer_spoerger: id’er fra to linjer giver et valg mellem dem', async () => {
    gaaTil('?fakta=900501,900503');
    await vis();
    const valg = await screen.findByRole('group', { name: 'Vælg linjen' });
    expect(dialog()).toBeNull();
    const knapper = within(valg).getAllByRole('button').map((b) => b.textContent);
    expect(knapper).toEqual(['Født: 1702', 'Død: 1747', 'Luk']);
    fireEvent.click(within(valg).getByRole('button', { name: 'Død: 1747' }));
    expect(await aabnet('Død')).toBeTruthy();
    expect(screen.queryByRole('group', { name: 'Vælg linjen' })).toBeNull();
  });
  test('id_findes_ikke: beskeden står øverst, og ingen formular åbnes', async () => {
    gaaTil('?udgave=7&fakta=900999');
    await vis();
    expect((await screen.findByText(AENDRET)).closest('[role="alert"]')).toBeTruthy();
    expect(valgtUdgave()).toBe('DAA 1939');
    expect(dialog()).toBeNull();
    expect(document.activeElement).toBe(screen.getByText(AENDRET).closest('[role="alert"]'));
    expect(rullet).toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: 'Luk besked' }));
    expect(screen.queryByText(AENDRET)).toBeNull();
    expect(document.activeElement?.tagName).toBe('H1');
  });
  const forklaring = async () => within((await screen.findByRole('button', { name: 'Luk besked' })).closest<HTMLElement>('[role="alert"]')!);
  test.each<[string, string, () => void, string, boolean]>([
    ['omstridt', '?fakta=900503', () => viser([tekst(NY, 'død', '1747', 900503, { conclusion_status: 'omstridt' })]), 'Oplysningen er omstridt.', true],
    ['uafgjort', '?fakta=900503', () => viser([tekst(NY, 'død', '1747', 900503, { chosen: false })]), 'Der er ikke valgt en oplysning.', true],
    ['historisk begivenhed', '?relation=900024', () => viser(ROWS, [relation(900024, NY, { art: 'event', objektType: 'event', navn: 'Slaget', rolle: 'deltager' })]), 'Linjen kan ikke rettes her endnu.', true],
    ['ikke et gods', '?relation=900025', () => viser(ROWS, [relation(900025, NY, { ikkeGods: true })]), 'Det er ikke et gods, så ejerforholdet kan ikke rettes.', false],
  ])('kan_ikke_rettes, %s: linjen rulles i syne og får en forklaring', async (_navn, soeg, saet, grund, gammel) => {
    saet();
    gaaTil(soeg);
    await vis();
    const besked = await forklaring();
    expect(besked.getByText(grund)).toBeTruthy();
    expect(besked.queryByRole('link', { name: 'Åbn den gamle visning' })?.getAttribute('href') ?? null).toBe(gammel ? `/redaktion/person/${NY}` : null);
    expect(rullet).toHaveBeenCalled();
    expect(dialog()).toBeNull();
    expect(screen.queryByText(AENDRET)).toBeNull();
    expect(document.activeElement).toBe(screen.getByText(grund).closest('[role="alert"]'));
    fireEvent.click(besked.getByRole('button', { name: 'Luk besked' }));
    expect(screen.queryByText(grund)).toBeNull();
    expect(document.activeElement).not.toBe(document.body); // linjen, eller sidens overskrift
    expect(adresse()).toBe(`/redaktion/person/${NY}/samlet`);
  });
  const laast = [tekst(NY, 'fødsel', '1702', 900501), tekst(NY, 'død', '1747', 900503, { conclusion_status: 'omstridt' })];
  test('valglisten har fokus, låste linjer er med, og deres forklaring vises ved valget', async () => {
    viser(laast);
    gaaTil('?fakta=900501,900503');
    await vis();
    const valg = await screen.findByRole('group', { name: 'Vælg linjen' });
    expect(document.activeElement).toBe(valg);
    expect(within(valg).getAllByRole('button').map((b) => b.textContent!.split(':')[0])).toEqual(['Født', 'Død', 'Luk']);
    fireEvent.click(within(valg).getByRole('button', { name: /^Død/ }));
    expect((await forklaring()).getByText('Oplysningen er omstridt.')).toBeTruthy();
    expect(screen.queryByRole('group', { name: 'Vælg linjen' })).toBeNull();
  });
  test('»Luk« i valglisten fjerner id’erne fra adressen', async () => {
    gaaTil('?udgave=8&fakta=900501,900503');
    await vis();
    fireEvent.click(within(await screen.findByRole('group', { name: 'Vælg linjen' })).getByRole('button', { name: 'Luk' }));
    expect(screen.queryByRole('group', { name: 'Vælg linjen' })).toBeNull();
    expect(document.activeElement?.tagName).toBe('H1');
    expect(adresse()).toBe(`/redaktion/person/${NY}/samlet?udgave=8`);
  });
  test('»Luk besked« ved en ændret linje fjerner id’erne', async () => {
    gaaTil('?udgave=8&fakta=900999');
    await vis();
    await screen.findByText(AENDRET);
    fireEvent.click(screen.getByRole('button', { name: 'Luk besked' }));
    expect(adresse()).toBe(`/redaktion/person/${NY}/samlet?udgave=8`);
  });
  test.each([
    ['valglisten', '?fakta=900501,900503', () => screen.queryByRole('group', { name: 'Vælg linjen' })],
    ['beskeden', '?fakta=900999', () => screen.queryByText(AENDRET)],
  ])('%s ryddes, når redaktøren selv åbner en formular', async (_navn, soeg, vist) => {
    gaaTil(soeg);
    await vis();
    await waitFor(() => expect(vist()).toBeTruthy());
    fireEvent.click(screen.getByRole('button', { name: 'Ret Født' }));
    await aabnet('Født');
    expect(vist()).toBeNull();
  });
  test('valglisten ryddes ved skift af udgave', async () => {
    gaaTil('?fakta=900501,900503');
    await vis();
    await screen.findByRole('group', { name: 'Vælg linjen' });
    fireEvent.click(within(screen.getByRole('group', { name: 'Udgave' })).getByRole('button', { name: 'DAA 1939' }));
    expect(screen.queryByRole('group', { name: 'Vælg linjen' })).toBeNull();
  });
  test('ukendt_udgave_viser_samlet', async () => {
    gaaTil('?udgave=900077&fakta=900503');
    await vis();
    expect(await aabnet('Død')).toBeTruthy();
    expect(valgtUdgave()).toBe('Samlet');
  });
  test('kun_i_fra_valgt_udgave: en »Kun i«-linje fra den anden udgave åbnes i Samlet', async () => {
    gaaTil('?udgave=8&fakta=900505');
    await vis();
    expect(await aabnet('Begravet')).toBeTruthy();
    expect(valgtUdgave()).toBe('Samlet');
    expect(screen.queryByText(AENDRET)).toBeNull();
  });
  test('redaktionens_fra_anden_udgave: redaktionens oplysning på den anden udgaves række åbnes i Samlet', async () => {
    viser([...FOEDT, DOED[0], tekst(GAMMEL, 'død', '1748', 900506, redaktoerens)]);
    gaaTil('?udgave=8&fakta=900506');
    await vis();
    expect(await aabnet(/^Ret: Død/)).toBeTruthy();
    expect(valgtUdgave()).toBe('Samlet');
  });
  test('genhentning_paa_samme_side: hentes modellen på ny, åbnes formularen ikke igen', async () => {
    mocks.loadModel.mockImplementation(async (o?: { collapse?: boolean }) => (o?.collapse === false ? null : model({ ufuldstaendig: true })));
    gaaTil('?udgave=8&fakta=900503');
    await vis();
    await aabnet('Død');
    const foer = mocks.loadModel.mock.calls.length;
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' })); });
    await paaSiden();
    await ro();
    expect(mocks.loadModel.mock.calls.length).toBeGreaterThan(foer);
    expect(dialog()).toBeNull();
    expect(adresse()).toContain('fakta=900503'); // adressen har stadig id'et, men det er brugt
  });
  test('person_frem_og_tilbage: adressen bruges én gang, også når siden hentes forfra', async () => {
    gaaTil('?udgave=8&fakta=900503');
    await vis();
    await aabnet('Død');
    // Et skift af person og tilbage i samme arbejdsbord henter siden forfra; adressen har stadig id'et.
    await act(async () => { navigate(`/redaktion/person/900003/samlet`); });
    await paaSiden();
    await act(async () => { navigate(`/redaktion/person/${NY}/samlet?udgave=8&fakta=900503`); });
    await paaSiden();
    await ro();
    expect(dialog()).toBeNull();
  });
  test('login_bevarer_adressen', async () => {
    mocks.currentSession.mockResolvedValue(null);
    mocks.signIn.mockResolvedValue({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' });
    gaaTil('?udgave=8&fakta=900503');
    render(<Redaktion />);
    fireEvent.change(await screen.findByLabelText('E-mail'), { target: { value: 'red@example.dk' } });
    fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'x' } });
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Log ind' })); });
    expect(await aabnet('Død')).toBeTruthy();
    expect(adresse()).toBe(`/redaktion/person/${NY}/samlet?udgave=8&fakta=900503`);
  });
  test('gammel_standard_uaendret: uden »samlet« vises den gamle skærm', async () => {
    window.history.pushState(null, '', `/redaktion/person/${NY}`);
    render(<Redaktion />);
    await screen.findByText(/Kerne-fakta/);
    expect(dialog()).toBeNull();
    expect(tilbageLinks()).toEqual([]);
  });
  test('uden id virker siden som i dag', async () => {
    gaaTil('?udgave=8');
    await vis();
    await ro();
    expect(valgtUdgave()).toBe('Samlet');
    expect(dialog()).toBeNull();
    expect(tilbageLinks()).toEqual([]);
    expect(adresse()).toBe(`/redaktion/person/${NY}/samlet?udgave=8`);
  });
});

describe('vejen tilbage', () => {
  test('tilbage_bruger_oprindelig_udgave: også når linjen måtte vises i Samlet', async () => {
    gaaTil('?udgave=8&fakta=900505');
    await vis();
    await aabnet('Begravet');
    expect(tilbageLinks().map((l) => l.getAttribute('href'))).toEqual([`/person/${NY}?udgave=8`]);
  });
  test('tilbage_til_siden_med_udgave: kvitteringen har også linket, efter at formularen er lukket', async () => {
    gaaTil('?udgave=8&fakta=900503');
    await vis();
    await aabnet('Død');
    await skriv();
    fireEvent.change(within(dialog()!).getByLabelText(/^Note \(/), { target: { value: 'Eksempelbrev 1' } });
    const gem = within(dialog()!).getByRole('button', { name: 'Gem' });
    await waitFor(() => expect(gem.getAttribute('aria-disabled')).toBe('false'));
    await act(async () => { fireEvent.click(gem); });
    await screen.findByTestId('kvittering-tekst');
    const kvittering = screen.getByTestId('kvittering-tekst').closest<HTMLElement>('[data-kvittering]')!;
    expect(within(kvittering).getByRole('link', { name: 'Tilbage til siden' }).getAttribute('href')).toBe(`/person/${NY}?udgave=8`);
    expect(tilbageLinks()).toHaveLength(2);
    expect(adresse()).toBe(`/redaktion/person/${NY}/samlet?udgave=8`);
  });
  test('tilbage_ugemt: med ugemt tekst spørges der først', async () => {
    gaaTil('?udgave=8&fakta=900503');
    await vis();
    await aabnet('Død');
    await skriv();
    fireEvent.click(tilbageLinks()[0]);
    const spoerg = await screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
    expect(window.location.pathname).toBe(`/redaktion/person/${NY}/samlet`);
    fireEvent.click(within(spoerg).getByRole('button', { name: 'Bliv' }));
    expect(window.location.pathname).toBe(`/redaktion/person/${NY}/samlet`);
  });
  test('en anden person har ikke linket', async () => {
    gaaTil('?udgave=8&fakta=900503');
    await vis();
    await aabnet('Død');
    luk();
    await act(async () => { navigate(`/redaktion/person/900003/samlet`); });
    await paaSiden();
    expect(tilbageLinks()).toEqual([]);
  });
});
