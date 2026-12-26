// @vitest-environment jsdom
// »Stedet er forkert« på den samlede side (#552). Arbejdsbordet og skrivevejen er de rigtige; kun `supabase.rpc` og
// læsningerne er mocket. Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { StedForFakta } from '@daa/core';
import type { FeltEvidens } from '../../data/redaktionRead';
import { rpcSvar } from '../../test/rpcSvar';

const mocks = vi.hoisted(() => ({ rpc: vi.fn(), currentSession: vi.fn(), loadModel: vi.fn(), hentSamlet: vi.fn(),
  hentStedRegister: vi.fn(), hentFaktaDetaljer: vi.fn(), hentNavneformer: vi.fn(), fetchPersonEvidence: vi.fn() }));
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
vi.mock('../../data/kortredaktoer', async (o) => ({
  ...(await o<typeof import('../../data/kortredaktoer')>()),
  hentStedRegister: mocks.hentStedRegister, hentFaktaDetaljer: mocks.hentFaktaDetaljer, hentNavneformer: mocks.hentNavneformer,
}));
vi.mock('../../data/model', async (o) => ({ ...(await o<typeof import('../../data/model')>()), loadModel: mocks.loadModel }));
vi.mock('../samletData', async (o) => ({
  ...(await o<typeof import('../samletData')>()), hentSamlet: mocks.hentSamlet,
  hentPersonStatus: vi.fn(async (ids: string[]) => ids.map((id) => ({ id, navn: null, levende: false, privat: false, upubliceret: false }))),
}));

import Redaktion from '../../Redaktion';
import { slaaOevetilstandTil } from '../../test/oevetilstand';
import { GAMMEL, NY, detalje, model, raekke, samlet, udskudt } from './fixtur';

const KIRKE = '900701', KAPEL = '900702', ANDEN = '900703';
const NAVN: Record<string, string> = { [KIRKE]: 'Eksempelby Kirke', [KAPEL]: 'Eksempelkapel', [ANDEN]: 'Eksempelkloster' };
const NY_FAKTUM = 900201, GL_FAKTUM = 900203, EKSTRA_FAKTUM = 900205;

type Sted = { sted?: string; detalje?: string | null };
/** Fødslen i begge udgaver, hver med sit sted (null = intet sted). `ekstra`: et faktum mere i den nyeste udgave. */
function data(ny: Sted | null = {}, gammel: Sted | null = {}, stederUkendt = false, ekstra?: Sted) {
  const par: [string, number, number, Sted | null][] = [[NY, NY_FAKTUM, 900301, ny], [GAMMEL, GL_FAKTUM, 900303, gammel]];
  if (ekstra) par.push([NY, EKSTRA_FAKTUM, 900305, ekstra]);
  const rows = par.map(([person, fact, assertion]) => raekke(person, 'fødsel', '1702', { fact_id: fact, assertion_id: assertion }));
  const stedForFakta: StedForFakta = {};
  for (const [, fact, , s] of par) {
    if (s) stedForFakta[String(fact)] = { stedId: Number(s.sted ?? KIRKE), navn: NAVN[s.sted ?? KIRKE], detalje: s.detalje ?? null, faktatype: 'fødsel' };
  }
  const evidens = new Map<string, FeltEvidens[]>([[NY, []], [GAMMEL, []]]);
  for (const [person, fact, assertion, s] of par) {
    const sted = stedForFakta[String(fact)]?.stedId ?? (s ? Number(s.sted ?? KIRKE) : null);
    evidens.get(person)!.push({ felt: 'foedt', faktatype: 'fødsel', factId: fact, konklusionAssertionId: assertion, uenig: false, stedId: sted, stedNavn: null,
      oplysninger: [{ assertionId: assertion, vaerdi: '1702', vaerdiTekst: null, dateRaw: '1702', kilder: [{ sourceId: 8 }], erKonklusion: true, uforanderlig: true }] });
  }
  const basis = detalje(rows);
  return samlet(rows, { evidens, detail: { ...basis, stederUkendt, faktaInput: { ...basis.faktaInput!, stedForFakta } } });
}

let skriv: (args: unknown) => unknown;
let db: ReturnType<typeof data>; // det, kontrollen lige før »Gem« læser
let fundne: number; // sæt, databasen finder for en handling, hvis svar er tabt
beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  skriv = () => ({ data: null, error: null });
  mocks.rpc.mockImplementation((navn: string, args: unknown) => rpcSvar((navn === 'red_historik' ? { data: { saet: [], naeste_foer_id: null }, error: null }
    : navn === 'red_min_handling' ? { data: { saet: [], antal: fundne }, error: null }
      : navn === 'red_flyt_fakta_sted' ? skriv(args) : { data: null, error: null }) as never));
  mocks.currentSession.mockResolvedValue({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' });
  mocks.loadModel.mockImplementation(async (o?: { collapse?: boolean }) => (o?.collapse === false ? null : model()));
  mocks.hentSamlet.mockResolvedValue(data());
  db = data();
  fundne = 0;
  mocks.fetchPersonEvidence.mockImplementation(async (id: string) => ({ felter: { alle: db.evidens!.get(id) ?? [] }, koen: null }));
  mocks.hentStedRegister.mockResolvedValue([KIRKE, KAPEL, ANDEN].map((id) => ({ id, navn: NAVN[id], type: 'kirke', parent_id: null, lat: null, lon: null, wikidata_qid: null })));
  mocks.hentFaktaDetaljer.mockResolvedValue(new Map());
  mocks.hentNavneformer.mockResolvedValue([]);
  window.history.pushState(null, '', `/redaktion/person/${NY}/samlet`);
});
afterEach(() => vi.restoreAllMocks());

const flytninger = () => mocks.rpc.mock.calls.filter((c) => c[0] === 'red_flyt_fakta_sted').map((c) => c[1]);
const panel = () => within(screen.getByRole('dialog', { name: /^Ret:/ }));
const lukket = () => screen.queryByRole('dialog', { name: /^Ret:/ }) === null;
const svar = () => panel().getByRole('radio', { name: 'Stedet er forkert' }) as HTMLInputElement;
const gem = () => panel().getByRole('button', { name: 'Gem' });
const klar = () => waitFor(() => expect(gem().getAttribute('aria-disabled')).toBe('false'));
const flueben = () => panel().getAllByRole('checkbox') as HTMLInputElement[];
const navne = () => flueben().map((c) => c.closest('label')!.textContent);
const boks = (udgave: string) => panel().getByRole('checkbox', { name: new RegExp(`^${udgave}`) }) as HTMLInputElement;

async function ret(udgave?: string) {
  render(<Redaktion />);
  await screen.findByRole('region', { name: 'Liv' });
  if (udgave) fireEvent.click(screen.getByRole('button', { name: udgave }));
  fireEvent.click(within(screen.getByRole('region', { name: 'Liv' })).getByRole('button', { name: 'Ret Født' }));
}
async function forkertSted(udgave?: string) {
  await ret(udgave);
  await act(async () => { fireEvent.click(svar()); });
}
async function vaelg(sted = KAPEL) {
  fireEvent.change(await panel().findByRole('combobox'), { target: { value: NAVN[sted] } });
  await act(async () => { fireEvent.click(panel().getByRole('option', { name: new RegExp(NAVN[sted]) })); });
}
const hold = (udgave: string) => act(async () => { fireEvent.click(boks(udgave)); });
const gemNu = async () => { await klar(); await act(async () => { fireEvent.click(gem()); }); };

describe('»Stedet er forkert«', () => {
  test('begge_udgaver_forvalgt: ét kald med begge fakta', async () => {
    await forkertSted();
    expect(navne()).toEqual(['DAA 2018-20: 1702, Eksempelby Kirke', 'DAA 1939: 1702, Eksempelby Kirke']);
    expect(flueben().map((c) => c.checked)).toEqual([true, true]);
    await vaelg();
    await gemNu();
    expect(flytninger()).toEqual([{ p_fact_ids: [NY_FAKTUM, GL_FAKTUM], p_til: Number(KAPEL), p_navneform: null, p_detalje: null }]);
    await waitFor(() => expect(lukket()).toBe(true));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Ret Født' })));
    expect(mocks.hentSamlet).toHaveBeenCalledTimes(2);
  });

  const FLYTTES = 'Stedet flyttes for alle bøger, og det gamle vises ikke mere.';
  test('sted_forklares: før »Gem« siges det, at stedet flyttes for alle bøger; holdes en ude, er det ikke sandt', async () => {
    await forkertSted();
    expect(panel().getByText(FLYTTES)).toBeTruthy();
    await hold('DAA 1939');
    expect(panel().queryByText(FLYTTES)).toBeNull();
    await hold('DAA 1939');
    expect(panel().getByText(FLYTTES)).toBeTruthy();
  });

  test('navneformen er tom fra start, for det forkerte steds navn hører ikke til det rigtige; det skrevne sendes', async () => {
    await forkertSted();
    const form = () => panel().getByLabelText(/Navneform/) as HTMLInputElement;
    expect(form().value).toBe('');
    const TOM = 'Lader du feltet stå tomt, følger bogens stavemåde af stedet ikke med.';
    expect(panel().getByText(TOM)).toBeTruthy();
    await vaelg();
    fireEvent.change(form(), { target: { value: 'Kapellet' } });
    await gemNu();
    expect(flytninger()).toEqual([expect.objectContaining({ p_til: Number(KAPEL), p_navneform: 'Kapellet' })]);
  });

  test('kaster skrivningen en fejl, står den i formularen, og valget bliver', async () => {
    skriv = () => ({ data: null, error: { message: 'KILDE_SIDE_UKENDT: Siden findes ikke i bogen.' } });
    await forkertSted();
    await hold('DAA 1939');
    await vaelg();
    await gemNu();
    expect((await panel().findByText(/Siden findes ikke i bogen/)).getAttribute('role')).toBe('alert');
    expect(boks('DAA 1939').checked).toBe(false);
    expect(panel().getByText(/Eksempelkapel/, { selector: 'span' })).toBeTruthy();
    expect(gem().getAttribute('aria-disabled')).toBe('false');
  });

  test('»Se historik« bliver på den samlede side', async () => {
    await forkertSted();
    await vaelg();
    await gemNu();
    await act(async () => { fireEvent.click(await screen.findByRole('button', { name: 'Se historik' })); });
    expect(window.location.pathname).toBe(`/redaktion/person/${NY}/samlet`);
  });

  test('en_udgave_holdt_ude: kun den valgte sendes, og præciseringen tjekkes igen', async () => {
    await forkertSted();
    await hold('DAA 1939');
    await vaelg();
    await gemNu();
    expect(flytninger()).toEqual([expect.objectContaining({ p_fact_ids: [NY_FAKTUM] })]);
    expect(mocks.hentFaktaDetaljer.mock.calls.map((c) => c[0])).toEqual([[String(NY_FAKTUM), String(GL_FAKTUM)], [String(NY_FAKTUM)], [String(NY_FAKTUM)]]); // valg, nyt valg, lige før »Gem«
  });

  test('andet_sted_ikke_med: kun mål med det forkerte sted vises, og det andet nævnes', async () => {
    mocks.hentSamlet.mockResolvedValue(data({}, { sted: ANDEN }));
    await forkertSted();
    expect(navne()).toEqual(['DAA 2018-20: 1702, Eksempelby Kirke']);
    expect(panel().getByText('DAA 1939 (Eksempelkloster) flyttes ikke herfra. Vælg udgaven øverst på siden for at rette den.')).toBeTruthy();
    expect(panel().queryByText(FLYTTES)).toBeNull();
    await vaelg();
    await gemNu();
    expect(flytninger()).toEqual([expect.objectContaining({ p_fact_ids: [NY_FAKTUM] })]);
  });

  test('i én udgaves visning er det mærket, at et mål uden for udgaven kommer med', async () => {
    await forkertSted('DAA 2018-20');
    expect(navne()).toEqual(['DAA 2018-20: 1702, Eksempelby Kirke', 'DAA 1939: 1702, Eksempelby Kirke, uden for den viste udgave']);
    expect(boks('DAA 1939').checked).toBe(true);
  });

  test('praecisering_linker: præciseringen på blot ét valgt faktum giver link til Steder og intet »Gem«', async () => {
    mocks.hentFaktaDetaljer.mockImplementation(async (ids: string[]) => new Map(ids.includes(String(GL_FAKTUM)) ? [[String(GL_FAKTUM), 'i koret']] : []));
    await forkertSted();
    expect(await panel().findByText(/Denne oplysning har præciseringen ›i koret‹/)).toBeTruthy();
    expect(panel().getByRole('link', { name: 'Åbn Steder-redaktionen' }).getAttribute('href')).toBe('/redaktion/steder');
    expect(panel().queryByRole('button', { name: 'Gem' })).toBeNull();
    expect(panel().queryByRole('combobox')).toBeNull();
    // Holdes den ude, kan resten flyttes.
    await hold('DAA 1939');
    expect(panel().queryByRole('link', { name: 'Åbn Steder-redaktionen' })).toBeNull();
    await vaelg();
    await gemNu();
    expect(flytninger()).toEqual([expect.objectContaining({ p_fact_ids: [NY_FAKTUM] })]);
  });

  test('en præcisering, sidens egne data kender, spærrer også', async () => {
    mocks.hentSamlet.mockResolvedValue(data({}, { detalje: 'i koret' }));
    await forkertSted();
    expect(await panel().findByRole('link', { name: 'Åbn Steder-redaktionen' })).toBeTruthy();
    expect(panel().queryByRole('button', { name: 'Gem' })).toBeNull();
    expect(navne()[1]).toBe('DAA 1939: 1702, Eksempelby Kirke, har en præcisering');
  });

  test('mens præciseringen hentes, kan der ikke gemmes; et sent svar for et ældre valg ignoreres', async () => {
    const foerste = udskudt<Map<string, string>>(), andet = udskudt<Map<string, string>>();
    mocks.hentFaktaDetaljer.mockReturnValueOnce(foerste.loefte).mockReturnValueOnce(andet.loefte);
    await forkertSted();
    await vaelg();
    expect(panel().getByText('Henter præciseringen…')).toBeTruthy();
    expect(gem().getAttribute('aria-disabled')).toBe('true');
    await act(async () => { fireEvent.click(gem()); });
    await hold('DAA 1939');
    await act(async () => { foerste.loes(new Map()); }); // svaret for de to
    expect(gem().getAttribute('aria-disabled')).toBe('true');
    expect(panel().getByText('Henter præciseringen…')).toBeTruthy();
    await act(async () => { andet.loes(new Map()); });
    expect(flytninger()).toEqual([]);
    await gemNu();
    expect(flytninger()).toEqual([expect.objectContaining({ p_fact_ids: [NY_FAKTUM] })]);
  });

  test('kan præciseringen ikke læses, står grunden, og der kan ikke gemmes', async () => {
    mocks.hentFaktaDetaljer.mockRejectedValue(new Error('netværk'));
    await forkertSted();
    await vaelg();
    expect(panel().getByText(/Præciseringen kunne ikke læses/)).toBeTruthy();
    expect(gem().getAttribute('aria-disabled')).toBe('true');
    await act(async () => { fireEvent.click(gem()); });
    expect(flytninger()).toEqual([]);
  });

  test('intet_sted_intet_svar: svaret kan ikke vælges, og grunden står der', async () => {
    mocks.hentSamlet.mockResolvedValue(data(null, null));
    await ret();
    expect(svar().disabled).toBe(true);
    expect(panel().getByText('Der er intet sted på linjen.')).toBeTruthy();
    expect(mocks.hentStedRegister).not.toHaveBeenCalled();
  });

  test('kunne stederne ikke hentes, siges det i stedet', async () => {
    mocks.hentSamlet.mockResolvedValue(data(null, null, true));
    await ret();
    expect(svar().disabled).toBe(true);
    expect(panel().getByText('Stederne kunne ikke hentes.')).toBeTruthy();
  });

  test('ingen_valgt_kan_ikke_gemmes', async () => {
    await forkertSted();
    await vaelg();
    await hold('DAA 1939');
    await hold('DAA 2018-20');
    expect(panel().getByText('Vælg mindst én oplysning.')).toBeTruthy();
    expect(gem().getAttribute('aria-disabled')).toBe('true');
    await act(async () => { fireEvent.click(gem()); });
    expect(flytninger()).toEqual([]);
  });

  test('øvetilstand: intet sendes, og formularen bliver stående med valgene', async () => {
    render(<Redaktion />);
    await screen.findByRole('region', { name: 'Liv' });
    await slaaOevetilstandTil();
    fireEvent.click(within(screen.getByRole('region', { name: 'Liv' })).getByRole('button', { name: 'Ret Født' }));
    await act(async () => { fireEvent.click(svar()); });
    await vaelg();
    await gemNu();
    await waitFor(() => expect(screen.getByText(/Øvetilstand: ville/)).toBeTruthy());
    expect(flytninger()).toEqual([]);
    expect(lukket()).toBe(false);
    expect(panel().getByText(/Eksempelkapel/, { selector: 'span' })).toBeTruthy();
    expect(mocks.hentSamlet).toHaveBeenCalledTimes(1);
  });

  test('dobbeltklik sender ét kald', async () => {
    const svaret = udskudt();
    skriv = () => svaret.loefte;
    await forkertSted();
    await vaelg();
    await klar();
    await act(async () => { fireEvent.click(gem()); fireEvent.click(gem()); });
    await act(async () => { svaret.loes({ data: null, error: null }); });
    expect(flytninger()).toHaveLength(1);
  });

  test('et sent svar fra en forladt formular lukker ikke det panel, der er åbnet imens', async () => {
    const svaret = udskudt();
    skriv = () => svaret.loefte;
    await forkertSted();
    await vaelg();
    await gemNu();
    await act(async () => { fireEvent.click(panel().getByRole('button', { name: 'Annullér' })); });
    await act(async () => { fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' })); });
    await act(async () => { fireEvent.click(within(screen.getByRole('region', { name: 'Liv' })).getByRole('button', { name: 'Ret Født' })); });
    await act(async () => { svaret.loes({ data: null, error: null }); });
    expect(lukket()).toBe(false);
  });

  test('spurgt, mens der gemmes: det gemte svarer spørgsmålet, og redaktøren kommer videre', async () => {
    const svaret = udskudt();
    skriv = () => svaret.loefte;
    await forkertSted();
    await vaelg();
    await gemNu();
    const udgave = () => screen.getByRole('button', { name: 'DAA 1939' });
    await act(async () => { fireEvent.click(udgave()); });
    expect(screen.getByRole('button', { name: 'Forlad uden at gemme' })).toBeTruthy();
    await act(async () => { svaret.loes({ data: null, error: null }); });
    await waitFor(() => expect(udgave().getAttribute('aria-pressed')).toBe('true'));
    expect(screen.queryByRole('button', { name: 'Forlad uden at gemme' })).toBeNull();
    expect(lukket()).toBe(true);
  });

  test('en fejl lader formularen stå med valgene', async () => {
    skriv = () => ({ data: null, error: { message: 'PLACE_7B_LAAST: eksempel' } });
    await forkertSted();
    await hold('DAA 1939');
    await vaelg();
    await gemNu();
    expect(await screen.findByText(/skrevet af en import, der stadig kan fortrydes/)).toBeTruthy();
    expect(lukket()).toBe(false);
    expect(boks('DAA 1939').checked).toBe(false);
  });

  test('et valgt sted er ugemt: et andet svar spørger først', async () => {
    await forkertSted();
    await vaelg();
    await act(async () => { fireEvent.click(panel().getByRole('radio', { name: 'Jeg har en bedre oplysning' })); });
    expect(await screen.findByText(/Sted for født/)).toBeTruthy();
    expect(svar().checked).toBe(true);
  });

  // Hvert skriveforsøg henter siden igen, også et, der fejler.
  test('er stedet imens et andet på hele linjen, kan intet sendes, og det valgte står', async () => {
    mocks.hentSamlet.mockResolvedValueOnce(data()).mockResolvedValue(data({ sted: ANDEN }, { sted: ANDEN }));
    skriv = () => ({ data: null, error: { message: 'PLACE_7B_LAAST: eksempel' } });
    await forkertSted();
    await vaelg();
    await gemNu();
    expect(await panel().findByText('Ingen oplysning på linjen står længere med Eksempelby Kirke.')).toBeTruthy();
    expect(panel().getByText('Det, du valgte: Eksempelkapel')).toBeTruthy();
    expect(panel().queryByRole('button', { name: 'Gem' })).toBeNull();
  });

  test('er ét af målene flyttet imens, siges det, og kun resten sendes', async () => {
    mocks.hentSamlet.mockResolvedValueOnce(data()).mockResolvedValue(data({}, { sted: ANDEN }));
    skriv = () => ({ data: null, error: { message: 'PLACE_7B_LAAST: eksempel' } });
    await forkertSted();
    await vaelg();
    await gemNu();
    expect(await panel().findByText(/Oplysningen er ændret imens/)).toBeTruthy();
    expect(navne()).toEqual(['DAA 2018-20: 1702, Eksempelby Kirke']);
    skriv = () => ({ data: null, error: null });
    await gemNu();
    expect(flytninger()[1]).toEqual(expect.objectContaining({ p_fact_ids: [NY_FAKTUM] }));
  });
  test('kan stederne ikke hentes igen, siges det, valget bliver, og »Prøv igen« virker', async () => {
    mocks.hentSamlet.mockResolvedValueOnce(data()).mockResolvedValueOnce(data(null, null, true)).mockResolvedValue(data());
    skriv = () => ({ data: null, error: { message: 'PLACE_7B_LAAST: eksempel' } });
    await forkertSted();
    await hold('DAA 1939');
    await vaelg();
    await gemNu();
    expect(await panel().findByText('Stederne kunne ikke hentes.')).toBeTruthy();
    expect(panel().queryByText(/står længere med/)).toBeNull();
    expect(boks('DAA 1939').checked).toBe(false);
    expect(panel().getByText(/Eksempelkapel/, { selector: 'span' })).toBeTruthy();
    expect(gem().getAttribute('aria-disabled')).toBe('true');
    await act(async () => { fireEvent.click(panel().getByRole('button', { name: 'Prøv igen' })); });
    await waitFor(() => expect(panel().queryByText('Stederne kunne ikke hentes.')).toBeNull());
    expect(boks('DAA 1939').checked).toBe(false);
    skriv = () => ({ data: null, error: null });
    await gemNu();
    expect(flytninger()[1]).toEqual(expect.objectContaining({ p_fact_ids: [NY_FAKTUM], p_til: Number(KAPEL) }));
  });

  test('mens stederne hentes igen, siger knappen det, og et klik mere henter ikke', async () => {
    const svaret = udskudt<ReturnType<typeof data>>();
    mocks.hentSamlet.mockResolvedValueOnce(data()).mockResolvedValueOnce(data(null, null, true)).mockReturnValue(svaret.loefte);
    skriv = () => ({ data: null, error: { message: 'PLACE_7B_LAAST: eksempel' } });
    await forkertSted();
    await vaelg();
    await gemNu();
    await act(async () => { fireEvent.click(await panel().findByRole('button', { name: 'Prøv igen' })); });
    const knap = panel().getByRole('button', { name: 'Henter…' });
    expect(knap.getAttribute('aria-disabled')).toBe('true');
    await act(async () => { fireEvent.click(knap); });
    expect(mocks.hentSamlet).toHaveBeenCalledTimes(3);
    await act(async () => { svaret.loes(data()); });
    expect(panel().queryByRole('button', { name: 'Henter…' })).toBeNull();
  });

  test.each([
    ['stedet er flyttet', () => { db = data({ sted: ANDEN }); }],
    ['der er kommet en præcisering', () => { mocks.hentFaktaDetaljer.mockResolvedValue(new Map([[String(GL_FAKTUM), 'i koret']])); }],
  ])('tjek lige før »Gem«: %s, så intet sendes', async (_n, aendr) => {
    await forkertSted();
    await vaelg();
    await klar();
    aendr();
    await act(async () => { fireEvent.click(gem()); });
    expect(flytninger()).toEqual([]);
    expect(await panel().findByText(/Oplysningen er ændret imens/)).toBeTruthy();
    expect(mocks.hentSamlet).toHaveBeenCalledTimes(2);
  });

  test('tjek lige før »Gem«: kan det ikke læses, sendes intet, og det siges', async () => {
    await forkertSted();
    await vaelg();
    mocks.fetchPersonEvidence.mockRejectedValue(new Error('netværk'));
    await gemNu();
    expect(panel().getByText(/kunne ikke kontrolleres, om oplysningen er ændret imens, så intet er sendt/)).toBeTruthy();
    expect(flytninger()).toEqual([]);
    expect(flueben().map((c) => c.checked)).toEqual([true, true]);
  });

  test('»Se historik« går til den række, der blev flyttet', async () => {
    await forkertSted();
    await hold('DAA 2018-20');
    await vaelg();
    await gemNu();
    await act(async () => { fireEvent.click(await screen.findByRole('button', { name: 'Se historik' })); });
    // Rækkens overskrift får fokus (ankeret fjernes igen, når den har fået det).
    await waitFor(() => expect(document.activeElement?.tagName).toBe('H3'));
    expect(document.activeElement?.textContent).toBe('DAA 1939');
  });

  test('kender kun opslaget præciseringen, siges det, hvilken oplysning det er, og at den kan holdes ude', async () => {
    mocks.hentFaktaDetaljer.mockImplementation(async (ids: string[]) => new Map(ids.includes(String(GL_FAKTUM)) ? [[String(GL_FAKTUM), 'i koret']] : []));
    await forkertSted();
    expect(navne()).toEqual(['DAA 2018-20: 1702, Eksempelby Kirke', 'DAA 1939: 1702, Eksempelby Kirke, har en præcisering']);
    expect(panel().getByText(/Denne oplysning har præciseringen/).getAttribute('role')).toBe('status');
    expect(panel().getByText('Én af dem har en præcisering og kan ikke flyttes her. Fjern fluebenet ved den, så kan resten flyttes.')).toBeTruthy();
    await hold('DAA 1939');
    expect(panel().queryByText(/Fjern fluebenet/)).toBeNull();
    expect(navne()[1]).toBe('DAA 1939: 1702, Eksempelby Kirke, har en præcisering'); // huskes, så den kan kendes igen
  });

  test('har flere en præcisering, står sætningen i flertal', async () => {
    mocks.hentSamlet.mockResolvedValue(data({ detalje: 'i tårnet' }, { detalje: 'i koret' }, false, {}));
    await forkertSted();
    expect(await panel().findByText('Flere af dem har en præcisering og kan ikke flyttes her. Fjern fluebenet ved dem, så kan resten flyttes.')).toBeTruthy();
  });

  test('har linjens egne fakta to steder, vælger redaktøren det forkerte', async () => {
    mocks.hentSamlet.mockResolvedValue(data({}, {}, false, { sted: ANDEN }));
    db = data({}, {}, false, { sted: ANDEN });
    await forkertSted();
    expect(panel().queryByText(/Linjen står med Eksempel/)).toBeNull();
    const valg = within(panel().getByRole('group', { name: 'Hvilket sted er forkert?' }));
    expect(valg.getAllByRole('radio').map((r) => [r.closest('label')!.textContent, (r as HTMLInputElement).checked]))
      .toEqual([['Eksempelby Kirke', false], ['Eksempelkloster', false]]);
    expect(panel().queryByRole('button', { name: 'Gem' })).toBeNull();
    await act(async () => { fireEvent.click(valg.getByRole('radio', { name: 'Eksempelkloster' })); });
    expect(navne()).toEqual(['DAA 2018-20: 1702, Eksempelkloster']);
    await vaelg();
    await gemNu();
    expect(flytninger()).toEqual([expect.objectContaining({ p_fact_ids: [EKSTRA_FAKTUM] })]);
  });

  test('et andet sted i en anden udgave kan rettes ved at vælge den udgave øverst', async () => {
    mocks.hentSamlet.mockResolvedValue(data({}, { sted: ANDEN }));
    await forkertSted();
    expect(panel().getByText(/Vælg udgaven øverst på siden for at rette den\./)).toBeTruthy();
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'DAA 1939' })); });
    fireEvent.click(within(screen.getByRole('region', { name: 'Liv' })).getByRole('button', { name: 'Ret Født' }));
    await act(async () => { fireEvent.click(svar()); });
    expect(panel().getByText(/Linjen står med Eksempelkloster/)).toBeTruthy();
    expect(navne()).toEqual(['DAA 1939: 1702, Eksempelkloster']);
  });

  test('»Vælg mindst én oplysning« meldes til skærmlæseren', async () => {
    await forkertSted();
    await hold('DAA 1939');
    await hold('DAA 2018-20');
    expect(panel().getByText('Vælg mindst én oplysning.').getAttribute('role')).toBe('status');
  });

  test('svaret er tabt, men gemt: panelet lukker, så det ikke gemmes igen', async () => {
    skriv = () => ({ data: null, error: { message: 'TypeError: Failed to fetch' }, status: 0 });
    fundne = 1;
    await forkertSted();
    await vaelg();
    await gemNu();
    await waitFor(() => expect(lukket()).toBe(true));
    expect(flytninger()).toHaveLength(1);
  });

  test('svaret er tabt, og intet er fundet: valget bliver, og intet påstås gemt', async () => {
    skriv = () => ({ data: null, error: { message: 'TypeError: Failed to fetch' }, status: 0 });
    await forkertSted();
    await hold('DAA 1939');
    await vaelg();
    await gemNu();
    expect(await screen.findByText('Vi ved ikke, om ændringen er gemt')).toBeTruthy();
    expect(lukket()).toBe(false);
    expect(boks('DAA 1939').checked).toBe(false);
    expect(screen.queryByTestId('kvittering-tekst')).toBeNull();
  });

});
