// @vitest-environment jsdom
// »Fortryd« og »Se historik« i kvitteringen (#552). Skrivevejen er den rigtige (`submitChange`); kun `supabase.rpc` og
// læsningerne er mocket. Opdigtede data.
// Skrivevejen er den rigtige (`submitChange`); kun `supabase.rpc` og læsningerne er mocket. Opdigtede data.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { HistorikSaet } from '@daa/core';
import type { RedSession } from '../data/auth';
import { linje, post, saet } from '../test/historikFixtur';
import { rpcSvar } from '../test/rpcSvar';

const mocks = vi.hoisted(() => ({
  rpc: vi.fn(), currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchPersonNarrativeRecords: vi.fn(),
  fetchEntityRecords: vi.fn(), fetchLineages: vi.fn(), fetchVaabenEjere: vi.fn(), fetchMediaBibliotek: vi.fn(),
  fetchFamilieArk: vi.fn(), fetchMatchPersoner: vi.fn(), hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: vi.fn(), fetchHaendelserForPerson: vi.fn(),
  fetchNarrativer: vi.fn(), fetchRedObjectMedia: vi.fn(), hentStedRegister: vi.fn(),
  authCb: null as null | ((event: string, userId: string | null) => void), loggetUd: [] as string[],
}));

vi.mock('../supabase', () => {
  // Enhver tabellæsning, testene ikke selv mocker, er tom.
  const tom: unknown = new Proxy(function kaede() {}, {
    get: (_t, p) => (p === 'then' ? (r: (v: unknown) => unknown) => r({ data: [], error: null }) : () => tom),
  });
  return { supabase: { rpc: mocks.rpc, from: () => tom, storage: { from: () => tom }, auth: { onAuthStateChange: vi.fn() } } };
});
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: (cb: (event: string, userId: string | null) => void) => { mocks.authCb = cb; return () => undefined; }, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources,
  fetchPersonEvidence: vi.fn(async () => ({ felter: {}, koen: null })), fetchHaendelserForPerson: mocks.fetchHaendelserForPerson,
  fetchStoriesForPerson: vi.fn(async () => []), fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: vi.fn(async () => ({ somPartner: [], somBarn: [] })), fetchPersonRelationer: vi.fn(async () => []),
  fetchSammeSomLinks: vi.fn(async () => []), fetchRedPersonMedia: vi.fn(async () => []), fetchRedObjectMedia: mocks.fetchRedObjectMedia,
  fetchForaeldreUkendtMarkering: vi.fn(async () => null), fetchForaeldreSlot: vi.fn(async () => null),
  fetchBarnFamilie: vi.fn(async () => null), fetchForaeldreKonfliktAntal: vi.fn(async () => 0),
  fetchPersonNarrativeRecords: mocks.fetchPersonNarrativeRecords, fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchEntityRecords: mocks.fetchEntityRecords, fetchLineages: mocks.fetchLineages, fetchVaabenEjere: mocks.fetchVaabenEjere,
  fetchHoererUnder: vi.fn(async () => []), fetchMediaBibliotek: mocks.fetchMediaBibliotek,
  fetchMediaAnvendelse: vi.fn(async () => ({ afbildet: [], mentions: [] })), fetchSammeSomPar: vi.fn(async () => []),
  fetchMatchPersoner: mocks.fetchMatchPersoner, fetchIkkeSammeSomPar: vi.fn(async () => []),
  fetchFamilyGraph: vi.fn(async () => ({ unions: [], parentChild: [] })), fetchMatchAudit: vi.fn(async () => []),
}));
vi.mock('../data/familieArk', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/familieArk')>()), fetchFamilieArk: mocks.fetchFamilieArk,
}));
vi.mock('../data/media', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/media')>()), fetchMediaFakta: vi.fn(async () => new Map()),
}));
vi.mock('../data/kortredaktoer', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/kortredaktoer')>()),
  hentKortredaktoerListe: mocks.hentKortredaktoerListe, hentStedRegister: mocks.hentStedRegister, hentStedTyper: vi.fn(async () => []),
  hentStedBrug: vi.fn(async () => ({
    sted: { id: '-30', navn: null, type: null, parent_id: null, parent_navn: null },
    fakta: [], godser: [], boern: [], antal: { fakta: 0, godser: 0, boern: 0 }, afkortet: false,
  })),
  hentNavneformer: vi.fn(async () => []),
}));
vi.mock('../components/kortredaktoer/PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../data/model', () => ({ loadModel: vi.fn(async () => null) }));
// Arbejdsbordets egen afvisning efter et brugerskift kan ikke ses på skærmen (det lukkes): teksten opsamles her.
vi.mock('../data/handling', async (importOriginal) => {
  const ægte = await importOriginal<typeof import('../data/handling')>();
  return { ...ægte, LoggetUdFejl: class extends ægte.LoggetUdFejl {
    constructor(sendt = false) { super(sendt); mocks.loggetUd.push(this.message); }
  } };
});

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';
import { navigate } from '../router';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const pers = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });
const medie = {
  id: '-71', slags: 'foto', titel: 'Eksempelfoto', storagePath: 'x.jpg', kunstner: null, datering: null, rettighederStatus: 'ukendt',
  mimeType: 'application/pdf', byteSize: 100, bredde: 10, hoejde: 20, originalFilnavn: 'x.jpg', uploadStatus: 'klar',
  maaPubliceres: true, createdAt: null, primaer: false, sha256: 'sha', url: 'signed:large', thumbUrl: 'signed:thumb',
  antalAfbildet: 0, antalMentions: 0, koeer: [],
};

// Skriveren afviser negative change_set-id'er: fortrydelser bruger opdigtede, positive id'er.
const CS = 900001;
const privatSaet = (over: Partial<HistorikSaet> = {}) => saet({
  id: CS, handling: 'red_set_privat', poster: [post(-1, 'Anna Eksempel')], linjer: [linje({ felt: 'privat', foer: 'false', efter: 'true' })], ...over,
});
type Svar = { data: unknown; error: { message: string; code?: string } | null };
const ok = (data: unknown = null): Svar => ({ data, error: null });
const fundet = (...s: HistorikSaet[]) => ok({ saet: s, antal: s.length });

let historik: HistorikSaet[];
// Opslagets svar i rækkefølge; er køen tom, findes `privatSaet()`.
let opslag: Array<Svar | Promise<Svar>>;
let skriv: Record<string, () => Svar | Promise<Svar>>;

function udskudt<T>() {
  let loes!: (v: T) => void;
  const loefte = new Promise<T>((r) => { loes = r; });
  return { loefte, loes: async (v: T) => { await act(async () => { loes(v); await new Promise((r) => setTimeout(r, 30)); }); } };
}
const ro = () => act(async () => { await new Promise((r) => setTimeout(r, 50)); });
const kald = (navn: string) => mocks.rpc.mock.calls.filter((c) => c[0] === navn);
const svarAf = (navn: string) => mocks.rpc.mock.results.filter((_r, i) => mocks.rpc.mock.calls[i][0] === navn)
  .map((r) => r.value as ReturnType<typeof rpcSvar>);
const noegler = (navn: string) => svarAf(navn).map((s) => s.headere['x-daa-handling']);
const kvittering = () => within(screen.getByRole('status'));
const fortrydKnap = () => kvittering().queryByRole('button', { name: 'Fortryd' });
// Redaktøren starter uden øvetilstand (#552): vent på arbejdsbordet, før der klikkes.
const klar = async () => { await screen.findByRole('button', { name: 'Øvetilstand', pressed: false }); };
const skjul = async () => {
  fireEvent.click(await screen.findByRole('button', { name: /privat/i }));
  fireEvent.click(await screen.findByRole('button', { name: 'Skjul personen' }));
};
const gaaTil = async (navn: RegExp, sti: string) => {
  fireEvent.click(screen.getByRole('link', { name: navn }));
  await waitFor(() => expect(window.location.pathname).toBe(sti));
};
const gemLive = async () => {
  render(<Redaktion />);
  await klar();
  await skjul();
  await waitFor(() => expect(screen.getByRole('status').textContent).not.toBe(''));
};

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  mocks.loggetUd.length = 0;
  historik = [];
  opslag = [];
  skriv = {};
  mocks.rpc.mockImplementation((navn: string) => rpcSvar(
    navn === 'red_historik' ? ok({ saet: historik, naeste_foer_id: null })
      : navn === 'red_min_handling' ? (opslag.shift() ?? fundet(privatSaet()))
        : (skriv[navn]?.() ?? ok()),
  ));
  window.history.pushState(null, '', '/redaktion/person/-1');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel'), pers('-2', 'Bent Eksempel')]);
  mocks.fetchSources.mockResolvedValue([{ id: 7, titel: 'Opdigtet bog', udgave: 'Eksempeludgaven', slags: 'DAA-udgave', aar: 1901 }]);
  mocks.fetchPersonNarrativeRecords.mockResolvedValue({ records: [], legacyPublications: [] });
  mocks.fetchHaendelserForPerson.mockResolvedValue([]);
  mocks.fetchNarrativer.mockResolvedValue([]);
  mocks.fetchRedObjectMedia.mockResolvedValue([]);
  mocks.fetchEntityRecords.mockResolvedValue([]);
  mocks.fetchLineages.mockResolvedValue([]);
  mocks.fetchVaabenEjere.mockResolvedValue({ slaegter: [], linjer: [], koblinger: [] });
  mocks.fetchMediaBibliotek.mockResolvedValue([medie]);
  mocks.fetchFamilieArk.mockResolvedValue([]);
  mocks.fetchMatchPersoner.mockResolvedValue([]);
  mocks.hentKortredaktoerListe.mockResolvedValue({ godser: [], steder: [] });
  mocks.hentStedRegister.mockResolvedValue([]);
});

describe('»Fortryd« i kvitteringen', () => {
  test('fortryd_kommer_efter_opslag: kvitteringen står straks, knappen kommer med svaret og rammer netop sættet', async () => {
    const svar = udskudt<Svar>();
    opslag = [svar.loefte];
    await gemLive();
    expect(fortrydKnap()).toBeNull();
    expect(kvittering().getByRole('button', { name: 'Se historik' })).toBeTruthy();
    await svar.loes(fundet(privatSaet()));
    expect(kald('red_min_handling')[0][1]).toEqual({ p_noegle: noegler('red_set_privat')[0] });
    const knap = fortrydKnap()!;
    // Tastatur: rigtige knapper, der kan få fokus; ændringen står i den samme live-region.
    expect(knap.tagName).toBe('BUTTON');
    knap.focus();
    expect(document.activeElement).toBe(knap);
    const tekst = kvittering().getByTestId('kvittering-tekst').textContent!;
    fireEvent.click(knap);
    await waitFor(() => expect(kald('red_fortryd_change_set')[0]?.[1]).toEqual({ p_change_set_id: CS, p_force: false }));
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain(`Fortrudt: ${tekst}`));
    expect(fortrydKnap()).toBeNull();
  });

  test('allerede fortrudt på en post med historik: kvitteringen siger det, og det viste hentes igen', async () => {
    skriv.red_fortryd_change_set = () => ({ data: null, error: { message: `FEJL: change_set ${CS} er allerede fortrudt`, code: 'P0001' } });
    await gemLive();
    await waitFor(() => expect(fortrydKnap()).toBeTruthy());
    const tekst = kvittering().getByTestId('kvittering-tekst').textContent!;
    const hentet = mocks.fetchRedaktionPersoner.mock.calls.length;
    fireEvent.click(fortrydKnap()!);
    await waitFor(() => expect(kvittering().getByTestId('kvittering-tekst').textContent).toBe(`Ændringen er allerede fortrudt: ${tekst}`));
    expect(fortrydKnap()).toBeNull();
    expect(screen.queryByRole('dialog')).toBeNull();
    // Det, redaktøren bad om, er sket: det viste hentes igen som efter en fortrydelse.
    await waitFor(() => expect(mocks.fetchRedaktionPersoner.mock.calls.length).toBe(hentet + 1));
  });

  test('opslag_fejler_viser_se_historik (og ingen fejl)', async () => {
    opslag = [{ data: null, error: { message: 'opdigtet fejl', code: 'P0001' } }];
    await gemLive();
    await ro();
    expect(kald('red_min_handling')).toHaveLength(1);
    expect(kvittering().getByRole('button', { name: 'Se historik' })).toBeTruthy();
    expect(fortrydKnap()).toBeNull();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.queryByRole('alert')).toBeNull();
  });

  test('et opslag, der hænger, lader den gemte kvittering stå', async () => {
    opslag = [new Promise<Svar>(() => {})];
    await gemLive();
    await ro();
    expect(kvittering().getByRole('button', { name: 'Se historik' })).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test.each([
    ['to_saet_ingen_fortryd', () => fundet(privatSaet(), privatSaet({ id: CS + 1 }))],
    ['ingen_aendring_ingen_fortryd', () => fundet(privatSaet({ handling: null, antal_linjer: 0, linjer: [] }))],
  ])('%s', async (_n, svaret) => {
    opslag = [svaret()];
    await gemLive();
    await ro();
    expect(kald('red_min_handling')).toHaveLength(1);
    expect(kvittering().getByRole('button', { name: 'Se historik' })).toBeTruthy();
    expect(fortrydKnap()).toBeNull();
  });

  test('en udskiftet billedfil siger »Erstat filen igen« i stedet for en knap', async () => {
    opslag = [fundet(privatSaet({ handling: 'red_erstat_media_fil' }))];
    await gemLive();
    await ro();
    expect(screen.getByRole('status').textContent).toContain('Erstat filen igen');
    expect(fortrydKnap()).toBeNull();
  });

  test('kvittering_foelger_posten: gemt på A, gået til B: »Se historik« åbner A, og »Fortryd« rammer A', async () => {
    const gem = udskudt<Svar>();
    skriv.red_set_privat = () => gem.loefte;
    render(<Redaktion />);
    await klar();
    await skjul();
    await gaaTil(/Bent Eksempel/, '/redaktion/person/-2');
    await gem.loes(ok());
    await waitFor(() => expect(fortrydKnap()).toBeTruthy());

    fireEvent.click(kvittering().getByRole('button', { name: 'Se historik' }));
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/person/-1'));
    await waitFor(() => expect(document.activeElement?.id).toBe('historik'));
    expect(document.activeElement?.textContent).toBe('Ændringshistorik');

    await gaaTil(/Bent Eksempel/, '/redaktion/person/-2');
    fireEvent.click(fortrydKnap()!);
    await waitFor(() => expect(kald('red_fortryd_change_set')[0]?.[1]).toEqual({ p_change_set_id: CS, p_force: false }));
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('Fortrudt: '));
    expect(window.location.pathname).toBe('/redaktion/person/-2');
  });

  test('sent_opslag_kasseres: det første opslag lander efter den anden kvittering og sætter ingen knap', async () => {
    const foerste = udskudt<Svar>();
    opslag = [foerste.loefte, fundet(privatSaet({ id: CS + 1 }), privatSaet({ id: CS + 2 }))];
    await gemLive();
    await gaaTil(/Bent Eksempel/, '/redaktion/person/-2');
    await skjul();
    await waitFor(() => expect(kald('red_min_handling')).toHaveLength(2));
    await ro();
    await foerste.loes(fundet(privatSaet()));
    expect(screen.getByRole('status').textContent).not.toBe('');
    expect(fortrydKnap()).toBeNull();
  });

  test('»Luk« gør et opslag undervejs forældet', async () => {
    const svar = udskudt<Svar>();
    opslag = [svar.loefte];
    await gemLive();
    fireEvent.click(kvittering().getByRole('button', { name: 'Luk' }));
    await svar.loes(fundet(privatSaet()));
    expect(screen.getByRole('status').textContent).toBe('');
  });

  test('konflikt_henviser_til_historik: ingen tvang fra kvitteringen', async () => {
    skriv.red_fortryd_change_set = () => ({ data: null, error: { message: 'FEJL: nyere ændring — afvist (brug force)', code: 'P0001' } });
    await gemLive();
    await waitFor(() => expect(fortrydKnap()).toBeTruthy());
    fireEvent.click(fortrydKnap()!);
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('Noget nyere rører det samme. Se historik.'));
    await ro();
    expect(fortrydKnap()).toBeNull();
    expect(kvittering().queryByRole('button', { name: 'Fortryd alligevel' })).toBeNull();
    expect(kvittering().getByRole('button', { name: 'Se historik' })).toBeTruthy();
    expect(kald('red_fortryd_change_set').filter((c) => (c[1] as { p_force: boolean }).p_force)).toHaveLength(0);
  });

  test('oevetilstand_uden_opslag', async () => {
    render(<Redaktion />);
    await slaaOevetilstandTil();
    await skjul();
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('Øvetilstand'));
    await ro();
    expect(kald('red_set_privat')).toHaveLength(0);
    expect(kald('red_min_handling')).toHaveLength(0);
    expect(fortrydKnap()).toBeNull();
    expect(kvittering().queryByRole('button', { name: 'Se historik' })).toBeNull();
  });

  test('medlem_uden_opslag', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    render(<Redaktion />);
    // Et medlem starter i øvetilstand og slår den selv fra.
    fireEvent.click(await screen.findByRole('button', { name: 'Slå fra' }));
    fireEvent.click(await screen.findByRole('button', { name: /privat/i }));
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('Forslag sendt'));
    await ro();
    expect(kald('red_suggest')).toHaveLength(1);
    expect(kald('red_min_handling')).toHaveLength(0);
    expect(fortrydKnap()).toBeNull();
    expect(kvittering().queryByRole('button', { name: 'Se historik' })).toBeNull();
  });

  test('flere_poster_spoerger_ogsaa_her', async () => {
    opslag = [fundet(privatSaet({ antal_poster: 2, poster: [post(-1, 'Anna Eksempel'), post(-2, 'Bent Eksempel')] }))];
    await gemLive();
    await waitFor(() => expect(fortrydKnap()).toBeTruthy());
    fireEvent.click(fortrydKnap()!);
    const d = within(await screen.findByRole('dialog', { name: 'Fortryd ændringen?' }));
    expect(kald('red_fortryd_change_set')).toHaveLength(0);
    // Kvitteringen bliver stående, mens der spørges.
    expect(fortrydKnap()).toBeTruthy();
    fireEvent.click(d.getByRole('button', { name: 'Fortryd hele ændringen' }));
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
  });

  test('panelet_fortryder_kvitteringens_saet', async () => {
    historik = [privatSaet()];
    const svar = udskudt<Svar>();
    opslag = [svar.loefte];
    await gemLive();
    await svar.loes(fundet(privatSaet()));
    const tekst = kvittering().getByTestId('kvittering-tekst').textContent!;
    const panel = (await screen.findAllByTestId('historik-raekke'))[0];
    fireEvent.click(within(panel).getByRole('button', { name: 'Fortryd' }));
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain(`Fortrudt: ${tekst}`));
    await ro();
    expect(fortrydKnap()).toBeNull();
  });
});

test('panelet fortryder, før opslaget er svaret: det sene svar sætter ingen »Fortryd«', async () => {
  historik = [privatSaet()];
  const svar = udskudt<Svar>();
  opslag = [svar.loefte];
  await gemLive();
  const panel = (await screen.findAllByTestId('historik-raekke'))[0];
  fireEvent.click(within(panel).getByRole('button', { name: 'Fortryd' }));
  await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
  await ro();
  await svar.loes(fundet(privatSaet()));
  expect(screen.getByRole('status').textContent).not.toBe('');
  expect(fortrydKnap()).toBeNull();
});

test('»Se historik« efter en sammenlægning går til det gods, der er tilbage', async () => {
  const gods = (id: string, label: string) => ({ id, label, sub: 'gård', slags: 'gård' });
  mocks.fetchEntityRecords.mockImplementation(async (e: string) => (e === 'estate'
    ? [gods('900005', 'Eksempelgård'), gods('900006', 'Prøvegård')] : []));
  window.history.pushState(null, '', '/redaktion/estate/900005');
  opslag = [{ data: null, error: { message: 'opdigtet fejl', code: 'P0001' } }];
  render(<Redaktion />);
  await klar();
  fireEvent.change(await screen.findByLabelText(/Find det gods/), { target: { value: 'Prøve' } });
  const fieldset = screen.getByLabelText(/Find det gods/).closest('fieldset')!;
  fireEvent.click(within(fieldset).getByRole('button', { name: /Prøvegård/ }));
  fireEvent.click(screen.getByRole('button', { name: 'Læg sammen' }));
  await waitFor(() => expect(window.location.pathname).toBe('/redaktion/estate/900006'));
  fireEvent.click(kvittering().getByRole('button', { name: 'Se historik' }));
  await waitFor(() => expect(document.activeElement?.id).toBe('historik'));
  expect(window.location.pathname).toBe('/redaktion/estate/900006');
});

describe('handlinger med flere skrivekald', () => {
  test('historie_i_to_kald: samme nøgle, intet opslag, kun »Se historik«', async () => {
    mocks.fetchHaendelserForPerson.mockResolvedValue([{ id: -41, klausul: 'Opdigtet hændelse', kategori: 'ANDET',
      dato: { min: '1701-01-01', max: '1701-12-31', qualifier: null, raw: '1701' }, feedStatus: 'kandidat', narrativeId: null,
      spanStart: null, spanLaengde: null, factId: null, relationId: null, sourceId: 7, sourceTitel: 'Opdigtet bog', side: '5' }]);
    skriv.red_opret_story = () => ok(41);
    render(<Redaktion />);
    await klar();
    fireEvent.click(await screen.findByRole('button', { name: '+ Historie' }));
    fireEvent.change(screen.getByPlaceholderText(/Omskriv til en minihistorie/), { target: { value: 'Opdigtet tekst' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem historie' }));
    await waitFor(() => expect(kald('red_set_story_kilder')).toHaveLength(1));
    await ro();
    expect(noegler('red_opret_story')[0]).toBeTruthy();
    expect(noegler('red_set_story_kilder')).toEqual(noegler('red_opret_story'));
    expect(kald('red_min_handling')).toHaveLength(0);
    expect(fortrydKnap()).toBeNull();
    expect(kvittering().getByRole('button', { name: 'Se historik' })).toBeTruthy();
  });

  test('et brugerskift mellem de to kald lover ikke, at intet er gemt', async () => {
    mocks.fetchHaendelserForPerson.mockResolvedValue([{ id: -41, klausul: 'Opdigtet hændelse', kategori: 'ANDET',
      dato: { min: '1701-01-01', max: '1701-12-31', qualifier: null, raw: '1701' }, feedStatus: 'kandidat', narrativeId: null,
      spanStart: null, spanLaengde: null, factId: null, relationId: null, sourceId: 7, sourceTitel: 'Opdigtet bog', side: '5' }]);
    const gem = udskudt<Svar>();
    skriv.red_opret_story = () => gem.loefte;
    render(<Redaktion />);
    await klar();
    fireEvent.click(await screen.findByRole('button', { name: '+ Historie' }));
    fireEvent.change(screen.getByPlaceholderText(/Omskriv til en minihistorie/), { target: { value: 'Opdigtet tekst' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem historie' }));
    await waitFor(() => expect(kald('red_opret_story')).toHaveLength(1));
    await act(async () => { mocks.authCb!('SIGNED_OUT', null); });
    await gem.loes(ok(41));
    expect(kald('red_set_story_kilder')).toHaveLength(0);
    expect(mocks.loggetUd).toEqual(['Du er logget ud. Se efter, om ændringen er gemt.']);
  });

  test('billedoplysninger med to felter: samme nøgle og intet opslag', async () => {
    // Skriveren kræver et positivt billed-id: opdigtet, fra 900001.
    mocks.fetchMediaBibliotek.mockResolvedValue([{ ...medie, id: '900071' }]);
    window.history.pushState(null, '', '/redaktion/media/900071');
    render(<Redaktion />);
    await klar();
    await screen.findByRole('button', { name: 'Gem kilde & beskrivelse' });
    const felter = [...document.querySelectorAll<HTMLInputElement>('[id^="media-fakta-900071-"]')]
      .filter((f) => !f.id.endsWith('kilde_url') && !f.id.endsWith('datering')).slice(0, 2);
    expect(felter).toHaveLength(2);
    for (const f of felter) fireEvent.change(f, { target: { value: 'Opdigtet oplysning' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));
    await waitFor(() => expect(kald('red_upsert_fakta')).toHaveLength(2));
    await ro();
    expect(new Set(noegler('red_upsert_fakta')).size).toBe(1);
    expect(kald('red_min_handling')).toHaveLength(0);
    expect(fortrydKnap()).toBeNull();
  });
});

// »Fortryd« rører kun den viste post, når det fortrudte hører til den (#552).
describe('»Fortryd« på en post, mens en anden står fremme', () => {
  const udgave = (id: number, sourceId: number, navn: string, tekst: string) => ({ id, sourceId, udgave: navn, sourceTitel: null, tekst, privat: false, side: null });
  const gaa = async (sti: string) => { await act(async () => { navigate(sti); }); await ro(); };
  const tekstfelt = () => document.querySelector('textarea') as HTMLTextAreaElement;
  const fortrydFraKvitteringen = async () => {
    fireEvent.click(fortrydKnap()!);
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    await ro();
  };
  beforeEach(() => {
    mocks.fetchLineages.mockResolvedValue([{ id: -3, kode: 'I', navn: 'Eksempellinje' }]);
    mocks.fetchNarrativer.mockResolvedValue([udgave(1, 7, 'Udgave A', 'Første tekst'), udgave(2, 8, 'Udgave B', 'Anden tekst')]);
  });
  const aabnLinjensUdgaveB = async () => {
    await gaa('/redaktion/slaegt/-3');
    fireEvent.click(await screen.findByText('Udgave B'));
    expect(tekstfelt().value).toBe('Anden tekst');
  };

  test('linje_med_ugemt_tekst: intet spørgsmål, tekst og valgt udgave urørt', async () => {
    await gemLive();
    await ro();
    await aabnLinjensUdgaveB();
    fireEvent.change(tekstfelt(), { target: { value: 'Ugemt tekst' } });
    mocks.fetchNarrativer.mockClear();
    await fortrydFraKvitteringen();
    expect(screen.queryByRole('button', { name: 'Bliv' })).toBeNull();
    expect(tekstfelt().value).toBe('Ugemt tekst');
    expect(mocks.fetchNarrativer).not.toHaveBeenCalled();
  });

  test('linje_uden_ugemt_tekst: den valgte udgave bliver stående', async () => {
    await gemLive();
    await ro();
    await aabnLinjensUdgaveB();
    mocks.fetchNarrativer.mockClear();
    mocks.fetchRedObjectMedia.mockClear();
    await fortrydFraKvitteringen();
    expect(tekstfelt().value).toBe('Anden tekst');
    expect(mocks.fetchNarrativer).not.toHaveBeenCalled();
    // Galleriet hentes alligevel: det rører hverken tekst eller valg, og sættet siger ikke, om linjen er berørt.
    expect(mocks.fetchRedObjectMedia).toHaveBeenCalledWith('lineage', '-3');
  });

  test('linjens egen ændring fra kvitteringen genindlæser teksten', async () => {
    window.history.pushState(null, '', '/redaktion/slaegt/-3');
    render(<Redaktion />);
    await klar();
    await screen.findByText('Udgave B');
    fireEvent.change(tekstfelt(), { target: { value: 'Rettet tekst' } });
    fireEvent.click(screen.getByText('Gem narrativ'));
    await waitFor(() => expect(fortrydKnap()).not.toBeNull());
    await ro();
    mocks.fetchNarrativer.mockClear();
    await fortrydFraKvitteringen();
    expect(mocks.fetchNarrativer).toHaveBeenCalledWith('lineage', -3);
  });

  test('linjens egen ændring fra panelet genindlæser teksten', async () => {
    historik = [privatSaet({ poster: [], antal_poster: 0 })];
    window.history.pushState(null, '', '/redaktion/slaegt/-3');
    render(<Redaktion />);
    await klar();
    await screen.findByText('Udgave B');
    const raekke = (await screen.findAllByTestId('historik-raekke'))[0];
    mocks.fetchNarrativer.mockClear();
    fireEvent.click(within(raekke).getByRole('button', { name: 'Fortryd' }));
    await waitFor(() => expect(mocks.fetchNarrativer).toHaveBeenCalledWith('lineage', -3));
  });

  const vaaben = () => {
    mocks.fetchEntityRecords.mockImplementation(async (e: string) => (e === 'arms' ? [{ id: '900007', label: 'Eksempelvåben', sub: '' }] : []));
  };

  test('vaabenside: en persons ændring henter ikke våbnets ejere forfra', async () => {
    vaaben();
    await gemLive();
    await ro();
    await gaa('/redaktion/arms/900007');
    await waitFor(() => expect(mocks.fetchVaabenEjere).toHaveBeenCalledTimes(1));
    await ro();
    await fortrydFraKvitteringen();
    expect(mocks.fetchVaabenEjere).toHaveBeenCalledTimes(1);
  });

  test('vaabenets egen ændring henter ejerne igen', async () => {
    vaaben();
    historik = [privatSaet({ poster: [], antal_poster: 0 })];
    window.history.pushState(null, '', '/redaktion/arms/900007');
    render(<Redaktion />);
    await klar();
    await waitFor(() => expect(mocks.fetchVaabenEjere).toHaveBeenCalledTimes(1));
    const raekke = (await screen.findAllByTestId('historik-raekke'))[0];
    fireEvent.click(within(raekke).getByRole('button', { name: 'Fortryd' }));
    await waitFor(() => expect(mocks.fetchVaabenEjere).toHaveBeenCalledTimes(2));
  });

});

test('sen_kvittering_beholder_sin_post: A svarer efter en skrivning på B: »Se historik« åbner A', async () => {
  historik = [privatSaet()];
  const svar = udskudt<Svar>();
  skriv.red_fortryd_change_set = () => svar.loefte;
  render(<Redaktion />);
  await klar();
  const raekke = (await screen.findAllByTestId('historik-raekke'))[0];
  fireEvent.click(within(raekke).getByRole('button', { name: 'Fortryd' }));
  await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
  await gaaTil(/Bent Eksempel/, '/redaktion/person/-2');
  await skjul();
  await waitFor(() => expect(screen.getByRole('status').textContent).not.toBe(''));
  await svar.loes(ok());
  fireEvent.click(kvittering().getByRole('button', { name: 'Se historik' }));
  await waitFor(() => expect(window.location.pathname).toBe('/redaktion/person/-1'));
});

// Fortrydes »Ny udgave«, må den slettede udgave hverken stå som valgt fane, tilbydes eller sendes med et gem (#552).
describe('»Fortryd« efter »Ny udgave«', () => {
  const NY = 900050;
  const kilde = (id: number, udgave: string) => ({ id, titel: 'Opdigtet bog', udgave, slags: 'DAA-udgave', aar: 1901 });
  const faste = [kilde(7, 'Udgave A'), kilde(8, 'Udgave B'), kilde(9, 'Udgave C')];
  const udgave = (sourceId: number, navn: string, tekst: string) => ({ id: sourceId, sourceId, udgave: navn, sourceTitel: null, tekst, privat: false, side: null });
  let kilder = faste;
  const tekstfelt = () => document.querySelector('textarea') as HTMLTextAreaElement;
  const faneVaek = () => screen.queryByText('Nyudg · ny');
  const gemteKilder = () => kald('red_upsert_narrativ').map((c) => (c[1] as { p_source_id: number }).p_source_id);

  beforeEach(() => {
    kilder = faste;
    mocks.fetchSources.mockImplementation(async () => kilder);
    mocks.fetchLineages.mockResolvedValue([{ id: -3, kode: 'I', navn: 'Eksempellinje' }, { id: -4, kode: 'II', navn: 'Prøvelinje' }]);
    mocks.fetchNarrativer.mockResolvedValue([udgave(7, 'Udgave A', 'Første tekst'), udgave(8, 'Udgave B', 'Anden tekst')]);
    opslag = [fundet(privatSaet({ handling: 'red_opret_kilde', poster: [], antal_poster: 0 }))];
    skriv.red_opret_kilde = () => { kilder = [...faste, kilde(NY, 'Nyudg')]; return ok(NY); };
    skriv.red_fortryd_change_set = () => { kilder = faste; return ok(); };
  });

  const opretUdgaven = async (sti: string) => {
    window.history.pushState(null, '', sti);
    render(<Redaktion />);
    await klar();
    fireEvent.click(await screen.findByText('+ Ny udgave'));
    fireEvent.change(screen.getByPlaceholderText('Titel'), { target: { value: 'Opdigtet udgave' } });
    fireEvent.click(screen.getByText('Opret', { exact: true }));
    await screen.findByText('Nyudg · ny');
    await waitFor(() => expect(fortrydKnap()).not.toBeNull());
  };
  const fortryd = async () => {
    fireEvent.click(fortrydKnap()!);
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    await ro();
  };

  test.each([['linje', '/redaktion/slaegt/-3'], ['Generelt', '/redaktion/slaegt/generelt']])(
    'udgave_fortrudt (%s): fanen er væk, udgaven tilbydes ikke, og et gem sender ikke det slettede id', async (_n, sti) => {
      await opretUdgaven(sti);
      await fortryd();
      expect(faneVaek()).toBeNull();
      expect(screen.queryByRole('button', { name: 'Bliv' })).toBeNull();
      expect(tekstfelt().value).toBe('Første tekst');
      fireEvent.click(screen.getByText('+ Ny udgave'));
      expect(screen.getByText('Udgave C')).toBeTruthy(); // listen er åben: fraværet nedenfor siger noget
      expect(screen.queryByText('Nyudg')).toBeNull();
      fireEvent.change(tekstfelt(), { target: { value: 'Rettet tekst' } });
      fireEvent.click(screen.getByText('Gem narrativ'));
      await waitFor(() => expect(gemteKilder()).toHaveLength(1));
      expect(gemteKilder()).toEqual([7]);
    });

  test('udgave_fortrudt med ugemt tekst: der spørges; »Bliv« bevarer teksten, forklarer og gemmer ikke', async () => {
    await opretUdgaven('/redaktion/slaegt/-3');
    fireEvent.change(tekstfelt(), { target: { value: 'Ugemt tekst' } });
    await fortryd();
    fireEvent.click(await screen.findByRole('button', { name: 'Bliv' }));
    await ro();
    expect(tekstfelt().value).toBe('Ugemt tekst');
    expect(screen.getByRole('alert').textContent).toMatch(/Udgaven er fortrudt/);
    fireEvent.click(screen.getByText('Gem narrativ'));
    await ro();
    expect(gemteKilder()).toEqual([]);
  });

  test('udgave_fortrudt med ugemt tekst: »Forlad uden at gemme« fjerner fanen', async () => {
    await opretUdgaven('/redaktion/slaegt/-3');
    fireEvent.change(tekstfelt(), { target: { value: 'Ugemt tekst' } });
    await fortryd();
    fireEvent.click(await screen.findByRole('button', { name: 'Forlad uden at gemme' }));
    await ro();
    expect(faneVaek()).toBeNull();
    expect(tekstfelt().value).toBe('Første tekst');
    expect(screen.queryByText(/Udgaven er fortrudt/)).toBeNull();
  });

  test('udgave_fortrudt fra en anden linje: intet spørgsmål, tekst og valgt udgave urørt', async () => {
    await opretUdgaven('/redaktion/slaegt/-3');
    await act(async () => { navigate('/redaktion/slaegt/-4'); });
    await ro();
    fireEvent.click(await screen.findByText('Udgave B'));
    fireEvent.change(tekstfelt(), { target: { value: 'Ugemt på B' } });
    mocks.fetchNarrativer.mockClear();
    mocks.fetchSources.mockClear();
    await fortryd();
    await waitFor(() => expect(mocks.fetchSources).toHaveBeenCalled()); // udgave-listen er hentet, før fraværet prøves
    await ro();
    expect(screen.queryByRole('button', { name: 'Bliv' })).toBeNull();
    expect(tekstfelt().value).toBe('Ugemt på B');
    expect(mocks.fetchNarrativer).not.toHaveBeenCalled();
    fireEvent.click(screen.getByText('Gem narrativ'));
    await waitFor(() => expect(gemteKilder()).toEqual([8]));
  });
});

describe('»Fortryd« efter stedskift på en familie (2e, #552)', () => {
  test('kvitteringen peger på familien, og fortrydelsen henter arket igen', async () => {
    mocks.fetchFamilieArk.mockResolvedValue([{ familyId: '5', type: 'vielse', partnere: [], boern: [], sourceIds: [], begivenheder: [
      { factId: '90', faktatype: 'vielse', stedId: 101, sted: 'Eksempel Kirke', tilbagetrukket: false, paastande: [] }] },
      { familyId: '6', type: 'vielse', partnere: [], boern: [], sourceIds: [], begivenheder: [] }]);
    mocks.hentStedRegister.mockResolvedValue([
      { id: '900002', navn: 'Eksempel Kapel', type: 'kirke', parent_id: null, lat: null, lon: null, wikidata_qid: null }]);
    opslag = [fundet(saet({ id: CS, handling: 'sted_flyt_fakta', antal_poster: 2, poster: [post(900101, 'Eksempel Kirke', 'place'), post(900002, 'Eksempel Kapel', 'place')] }))];
    window.history.pushState(null, '', '/redaktion/family/5');
    render(<Redaktion />);
    await klar();
    fireEvent.click(await screen.findByRole('button', { name: 'Skift sted for vielse' }));
    const dialog = await screen.findByRole('dialog');
    fireEvent.change(await within(dialog).findByPlaceholderText('Søg på navn'), { target: { value: 'Eksempel' } });
    fireEvent.click(within(dialog).getByText(/Eksempel Kapel/, { selector: '[role="option"]' }));
    const knap = within(dialog).getByRole('button', { name: 'Skift sted' }) as HTMLButtonElement;
    await waitFor(() => expect(knap.disabled).toBe(false));
    fireEvent.click(knap);
    await waitFor(() => expect(kald('red_flyt_fakta_sted')).toHaveLength(1));
    await waitFor(() => expect(fortrydKnap()).toBeTruthy());
    await waitFor(() => expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(2));

    await act(async () => { navigate('/redaktion/family/6'); });
    fireEvent.click(kvittering().getByRole('button', { name: 'Se historik' }));
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/family/5'));
    await ro();
    const foer = mocks.fetchFamilieArk.mock.calls.length;
    fireEvent.click(fortrydKnap()!);
    // To poster i sættet: der spørges først.
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Fortryd hele ændringen' }));
    await waitFor(() => expect(kald('red_fortryd_change_set')[0]?.[1]).toEqual({ p_change_set_id: CS, p_force: false }));
    await waitFor(() => expect(mocks.fetchFamilieArk.mock.calls.length).toBe(foer + 1));
  });
});
