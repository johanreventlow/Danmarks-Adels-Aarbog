// @vitest-environment jsdom
// Skærmen må ikke modsige databasen (#552, slutreviewet): tabt svar, fejlet genhentning, fortrydelse og øvetilstand.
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
  fetchNarrativer: vi.fn(), fetchRedObjectMedia: vi.fn(), fetchRedPersonMedia: vi.fn(), fetchForaeldreUkendtMarkering: vi.fn(), fetchForaeldreSlot: vi.fn(), fetchBarnFamilie: vi.fn(), fetchSammeSomLinks: vi.fn(),
  fetchStoriesForPerson: vi.fn(), fetchExistingMediaBySha: vi.fn(), fetchMediaLinked: vi.fn(), performUpload: vi.fn(),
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
  fetchStoriesForPerson: mocks.fetchStoriesForPerson, fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: vi.fn(async () => ({ somPartner: [], somBarn: [] })), fetchPersonRelationer: vi.fn(async () => []),
  fetchSammeSomLinks: mocks.fetchSammeSomLinks, fetchRedPersonMedia: mocks.fetchRedPersonMedia, fetchRedObjectMedia: mocks.fetchRedObjectMedia,
  fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering, fetchForaeldreSlot: mocks.fetchForaeldreSlot,
  fetchBarnFamilie: mocks.fetchBarnFamilie, fetchForaeldreKonfliktAntal: vi.fn(async () => 0),
  fetchPersonNarrativeRecords: mocks.fetchPersonNarrativeRecords, fetchOverviewMarks: vi.fn(async () => ({ bySource: new Map(), byNarrative: new Map() })),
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
  hentKortredaktoerListe: mocks.hentKortredaktoerListe, hentStedRegister: vi.fn(async () => []), hentStedTyper: vi.fn(async () => []),
  hentStedBrug: vi.fn(async () => ({
    sted: { id: '-30', navn: null, type: null, parent_id: null, parent_navn: null },
    fakta: [], godser: [], boern: [], antal: { fakta: 0, godser: 0, boern: 0 }, afkortet: false,
  })),
  hentNavneformer: vi.fn(async () => []),
}));
vi.mock('../components/kortredaktoer/PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../data/mediaUpload', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/mediaUpload')>()), performUpload: mocks.performUpload,
  buildVariants: vi.fn(async (file: File) => {
    const v = (tier: string) => ({ tier, file, storagePath: `${tier}.jpg`, mimeType: 'image/jpeg', byteSize: 1, bredde: 1, hoejde: 1 });
    return { sha256: 'f'.repeat(64), thumb: v('thumb'), medium: v('medium'), large: v('large') };
  }),
}));
vi.mock('../data/mediaDedup', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/mediaDedup')>()),
  fetchExistingMediaBySha: mocks.fetchExistingMediaBySha, fetchMediaLinked: mocks.fetchMediaLinked,
}));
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
type Svar = { data: unknown; error: { message: string; code?: string } | null; status?: number };
const ok = (data: unknown = null): Svar => ({ data, error: null });
const fundet = (...s: HistorikSaet[]) => ok({ saet: s, antal: s.length });

const TABT: Svar = { data: null, error: { message: 'TypeError: Failed to fetch', code: '' }, status: 0 };
const afvist: Svar = { data: null, error: { message: 'LEVENDE_UAENDRET: opdigtet afvisning', code: 'P0001' } };

let historik: HistorikSaet[];
// Opslagets svar i rækkefølge; er køen tom, findes `privatSaet()`.
let opslag: Array<Svar | Promise<Svar>>;
let skriv: Record<string, () => Svar | Promise<Svar>>;

function udskudt<T>() {
  let loes!: (v: T) => void;
  const loefte = new Promise<T>((r) => { loes = r; });
  return { loefte, loes: async (v: T) => { await act(async () => { loes(v); await new Promise((r) => setTimeout(r, 30)); }); } };
}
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
  mocks.fetchRedPersonMedia.mockResolvedValue([]);
  mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(null);
  mocks.fetchForaeldreSlot.mockResolvedValue(null); mocks.fetchBarnFamilie.mockResolvedValue(null); mocks.fetchSammeSomLinks.mockResolvedValue([]);
  mocks.fetchStoriesForPerson.mockResolvedValue([]);
  mocks.fetchExistingMediaBySha.mockResolvedValue(null);
  mocks.fetchMediaLinked.mockResolvedValue(false);
  mocks.performUpload.mockResolvedValue(undefined);
  URL.createObjectURL = vi.fn(() => 'blob:opdigtet');
  URL.revokeObjectURL = vi.fn();
  mocks.fetchEntityRecords.mockResolvedValue([]);
  mocks.fetchLineages.mockResolvedValue([]);
  mocks.fetchVaabenEjere.mockResolvedValue({ slaegter: [], linjer: [], koblinger: [] });
  mocks.fetchMediaBibliotek.mockResolvedValue([medie]);
  mocks.fetchFamilieArk.mockResolvedValue([]);
  mocks.fetchMatchPersoner.mockResolvedValue([]);
  mocks.hentKortredaktoerListe.mockResolvedValue({ godser: [], steder: [] });
});

const GEMT = 'Ændringen er gemt';
const UKENDT = 'Vi ved ikke, om ændringen er gemt';
const vindue = (titel: string) => screen.findByRole('dialog', { name: titel });
const ingenFejlede = () => expect(document.body.textContent).not.toMatch(/fejlede/);
const vis = async (sti?: string) => {
  if (sti) window.history.pushState(null, '', sti);
  const r = render(<Redaktion />);
  await klar();
  return r;
};

describe('A1: svaret gik tabt', () => {
  const opretFraListen = async () => {
    await vis();
    fireEvent.change(screen.getByPlaceholderText('Søg…'), { target: { value: 'Ny Prøveperson' } });
    fireEvent.click(screen.getByRole('button', { name: '+ Opret person »Ny Prøveperson«' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Opret person' }));
  };

  test('opret person, gemt: dialogen lukker, personlisten hentes, og titlen siger gemt', async () => {
    skriv.red_opret_person = () => TABT;
    await opretFraListen();
    await vindue(GEMT);
    ingenFejlede();
    await waitFor(() => expect(screen.queryByRole('dialog', { name: 'Opret person' })).toBeNull());
    await waitFor(() => expect(mocks.fetchRedaktionPersoner).toHaveBeenCalledTimes(2));
    expect((screen.getByPlaceholderText('Søg…') as HTMLInputElement).value).toBe('');
    expect(kald('red_opret_person')).toHaveLength(1);
  });

  test('opret person, uafklaret: dialogen og navnet bliver stående, og titlen siger, at vi ikke ved det', async () => {
    skriv.red_opret_person = () => TABT;
    opslag = [fundet()];
    await opretFraListen();
    expect((await vindue(UKENDT)).textContent).toMatch(/se efter, før du prøver igen/);
    ingenFejlede();
    expect((screen.getByLabelText('Navn') as HTMLInputElement).value).toBe('Ny Prøveperson');
  });

  test('opret gods, gemt: søgefeltet tømmes, så samme klik ikke opretter igen', async () => {
    skriv.red_opret_estate = () => TABT;
    await vis('/redaktion/estate');
    fireEvent.change(screen.getByPlaceholderText('Søg…'), { target: { value: 'Prøvegård' } });
    fireEvent.click(screen.getByRole('button', { name: '+ Opret gods »Prøvegård«' }));
    await vindue(GEMT);
    ingenFejlede();
    await waitFor(() => expect(screen.queryByRole('button', { name: '+ Opret gods »Prøvegård«' })).toBeNull());
  });

  test('opret våben: den nye post åbnes fra en nyhentet liste', async () => {
    skriv.red_opret_vaaben = () => ok(88);
    mocks.fetchEntityRecords.mockImplementation(async (e: string) =>
      (e === 'arms' && kald('red_opret_vaaben').length ? [{ id: '88', label: 'En opdigtet stjerne', sub: '' }] : []));
    await vis('/redaktion/arms');
    expect((screen.getByRole('button', { name: '+ Nyt våben (skriv beskrivelsen i søgefeltet)' }) as HTMLButtonElement).disabled).toBe(true);
    fireEvent.change(screen.getByPlaceholderText('Søg…'), { target: { value: 'En opdigtet stjerne' } });
    fireEvent.click(screen.getByRole('button', { name: '+ Opret våben »En opdigtet stjerne«' }));
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/arms/88'));
    expect((await screen.findAllByText('En opdigtet stjerne')).length).toBeGreaterThan(0);
    expect(kald('red_opret_vaaben')).toEqual([['red_opret_vaaben', { p_blasonering: 'En opdigtet stjerne' }]]);
  });

  test('opret gods: to hurtige klik opretter kun ét gods (#820)', async () => {
    let svar!: (s: Svar) => void;
    skriv.red_opret_estate = () => new Promise<Svar>((r) => { svar = r; });
    await vis('/redaktion/estate');
    fireEvent.change(screen.getByPlaceholderText('Søg…'), { target: { value: 'Prøvegård' } });
    // Begge klik i samme act: knappen når ikke at blive tegnet om imellem dem.
    act(() => {
      const knap = screen.getByRole('button', { name: '+ Opret gods »Prøvegård«' });
      knap.click(); knap.click();
    });
    const venter = await screen.findByRole('button', { name: 'Opretter gods…' });
    expect((venter as HTMLButtonElement).disabled).toBe(true);
    await waitFor(() => expect(kald('red_opret_estate')).toHaveLength(1));
    await act(async () => { svar(afvist); });
    // En afvist oprettelse kan prøves igen med det samme navn.
    fireEvent.click(await screen.findByRole('button', { name: '+ Opret gods »Prøvegård«' }));
    await waitFor(() => expect(kald('red_opret_estate')).toHaveLength(2));
  });

  const haendelse = { id: -41, klausul: 'Opdigtet hændelse', kategori: 'ANDET', dato: { min: '1701-01-01', max: '1701-12-31', qualifier: null, raw: '1701' },
    feedStatus: 'kandidat', narrativeId: null, spanStart: null, spanLaengde: null, factId: null, relationId: null, sourceId: 7, sourceTitel: 'Opdigtet bog', side: '5' };
  const opretHistorie = async () => {
    mocks.fetchHaendelserForPerson.mockResolvedValue([haendelse]);
    skriv.red_opret_story = () => TABT;
    await vis();
    fireEvent.click(await screen.findByRole('button', { name: '+ Historie' }));
    fireEvent.change(screen.getByPlaceholderText(/Omskriv til en minihistorie/), { target: { value: 'Opdigtet tekst' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem historie' }));
  };

  test('ny historie, gemt: editoren lukker, og kilden, der ikke blev gemt, nævnes', async () => {
    await opretHistorie();
    const v = await vindue(GEMT);
    ingenFejlede();
    expect(v.textContent).toMatch(/kilderne er ikke gemt/);
    expect(v.textContent).toMatch(/s\. 5/);
    await waitFor(() => expect(screen.queryByPlaceholderText(/Omskriv til en minihistorie/)).toBeNull());
    expect(kald('red_set_story_kilder')).toHaveLength(0);
    await waitFor(() => expect(mocks.fetchStoriesForPerson).toHaveBeenCalledTimes(2));
  });

  test('ny historie, uafklaret: teksten bliver stående', async () => {
    opslag = [fundet()];
    await opretHistorie();
    await vindue(UKENDT);
    ingenFejlede();
    expect((screen.getByPlaceholderText(/Omskriv til en minihistorie/) as HTMLTextAreaElement).value).toBe('Opdigtet tekst');
  });

  test('biografi, uafklaret: titlen siger, at vi ikke ved det, og teksten bliver stående', async () => {
    window.history.pushState(null, '', '/redaktion/person/900001');
    mocks.fetchRedaktionPersoner.mockResolvedValue([pers('900001', 'Anna Eksempel')]);
    mocks.fetchPersonNarrativeRecords.mockResolvedValue({ legacyPublications: [], records: [{
      sourceId: 7, recordKey: 'post-a', sourceRecordRef: 'r', sourceLabel: 'Eksempeludgaven', sourceYear: 1901, recordLabel: 'Post A', citationLabel: 'Eksempel, s. 1',
      status: 'draft', text: 'Gammel tekst', stateSha256: 'a'.repeat(64), allowedActions: ['save_draft'], blockingReason: null }] });
    mocks.rpc.mockImplementation((navn: string) => rpcSvar(navn === 'red_historik' ? ok({ saet: [], naeste_foer_id: null }) : TABT));
    render(<Redaktion />);
    await klar();
    const felt = await screen.findByLabelText('Tekst for Post A') as HTMLTextAreaElement;
    fireEvent.change(felt, { target: { value: 'Ny tekst' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem kladde' }));
    await vindue(UKENDT);
    ingenFejlede();
    expect((screen.getByLabelText('Tekst for Post A') as HTMLTextAreaElement).value).toBe('Ny tekst');
  });
});

describe('»Ny udgave«', () => {
  const opret = async (svar = fundet(privatSaet({ handling: 'red_opret_kilde', poster: [], antal_poster: 0 }))) => {
    mocks.fetchLineages.mockResolvedValue([{ id: -3, kode: 'I', navn: 'Eksempellinje' }]);
    opslag = [svar];
    await vis('/redaktion/slaegt/-3');
    fireEvent.click(await screen.findByText('+ Ny udgave'));
    fireEvent.change(screen.getByPlaceholderText('Titel'), { target: { value: 'Opdigtet udgave' } });
    fireEvent.change(screen.getByPlaceholderText(/^Udgave/), { target: { value: 'Eksempel 1901' } });
    fireEvent.click(screen.getByText('Opret', { exact: true }));
  };
  const formular = () => screen.queryByPlaceholderText('Titel');

  test('A1, gemt uden svar: formularen lukker, og kildelisten hentes', async () => {
    skriv.red_opret_kilde = () => TABT;
    await opret();
    await vindue(GEMT);
    ingenFejlede();
    await waitFor(() => expect(formular()).toBeNull());
    expect(mocks.fetchSources).toHaveBeenCalledTimes(2);
  });

  test('A1, uafklaret: formularen bliver stående', async () => {
    skriv.red_opret_kilde = () => TABT;
    await opret(fundet());
    await vindue(UKENDT);
    ingenFejlede();
    expect((formular() as HTMLInputElement).value).toBe('Opdigtet udgave');
  });

  test('A6: kildelisten kan ikke hentes: gemt, formularen lukket, »Fortryd« står, og hentefejlen siges for sig', async () => {
    skriv.red_opret_kilde = () => ok(900050);
    mocks.fetchSources.mockResolvedValueOnce([]).mockRejectedValue(new Error('opdigtet hentefejl'));
    await opret();
    await waitFor(() => expect(fortrydKnap()).toBeTruthy());
    expect(formular()).toBeNull();
    ingenFejlede();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(document.body.textContent).toMatch(/Udgaven er gemt, men kildelisten kunne ikke hentes igen/);
    expect(screen.getByText('Eksempel 1901 · ny')).toBeTruthy();
  });
});

describe('dedup-dialogen', () => {
  const vaelgFil = async (uploadStatus: string) => {
    window.history.pushState(null, '', '/redaktion/person/900001');
    mocks.fetchRedaktionPersoner.mockResolvedValue([pers('900001', 'Anna Eksempel')]);
    mocks.fetchExistingMediaBySha.mockResolvedValue({ id: '900071', titel: 'Eksempelfoto', uploadStatus, storagePath: 'x.jpg', thumbUrl: null });
    const { container } = render(<Redaktion />);
    await klar();
    await screen.findByText('+ Vælg billede');
    fireEvent.change(container.querySelector('input[type="file"]')!, { target: { files: [new File(['x'], 'opdigtet.jpg', { type: 'image/jpeg' })] } });
    fireEvent.change(await screen.findByPlaceholderText('Titel'), { target: { value: 'Opdigtet titel' } });
    fireEvent.click(screen.getByText('Gem'));
  };
  const lukket = () => waitFor(() => { expect(screen.queryByText('Tilbage')).toBeNull(); expect(screen.queryByPlaceholderText('Titel')).toBeNull(); });

  test.each([['klar', /^Tilknyt til/, 'tilknyttet'], ['kladde', 'Færdiggør afbrudt upload', 'gjort færdig']] as const)(
    'A6 (%s): materialet kan ikke hentes igen: kvitteringen og lukningen står, og hentefejlen siges for sig', async (status, knap, tekst) => {
      await vaelgFil(status);
      const k = await screen.findByText(knap);
      mocks.fetchRedPersonMedia.mockRejectedValue(new Error('opdigtet hentefejl'));
      fireEvent.click(k);
      await lukket();
      expect(screen.getByRole('status').textContent).toContain(tekst);
      ingenFejlede();
      expect(document.body.textContent).toMatch(/Billedet er tilknyttet, men materialet kunne ikke hentes igen/);
    });

  test('A1 (Tilknyt, gemt uden svar): dialogen lukker, og intet kalder det en fejl', async () => {
    skriv.red_relation = () => TABT;
    await vaelgFil('klar');
    fireEvent.click(await screen.findByText(/^Tilknyt til/));
    await lukket();
    ingenFejlede();
    expect(kald('red_relation')).toHaveLength(1);
  });

  test('A1 (Færdiggør, uafklaret): titlen siger, at vi ikke ved det, og filen bliver stående', async () => {
    skriv.red_bekraeft_media_upload = () => TABT;
    await vaelgFil('kladde');
    fireEvent.click(await screen.findByText('Færdiggør afbrudt upload'));
    await vindue(UKENDT);
    ingenFejlede();
    expect((screen.getByPlaceholderText('Titel') as HTMLInputElement).value).toBe('Opdigtet titel');
  });

  test('A7: et brugerskift under »Færdiggør« standser: intet mere lægges op eller skrives', async () => {
    const op = udskudt<undefined>();
    mocks.performUpload.mockReturnValueOnce(op.loefte);
    await vaelgFil('kladde');
    fireEvent.click(await screen.findByText('Færdiggør afbrudt upload'));
    await waitFor(() => expect(mocks.performUpload).toHaveBeenCalledTimes(1));
    await act(async () => { mocks.authCb!('SIGNED_IN', 'u2'); });
    await op.loes(undefined);
    expect(mocks.performUpload).toHaveBeenCalledTimes(1);
    expect(kald('red_registrer_media_variant')).toHaveLength(0);
    expect(kald('red_bekraeft_media_upload')).toHaveLength(0);
    expect(kald('red_relation')).toHaveLength(0);
  });

  test('A7: alle skrivekald i »Færdiggør« deler nøgle', async () => {
    await vaelgFil('kladde');
    fireEvent.click(await screen.findByText('Færdiggør afbrudt upload'));
    await lukket();
    const alle = [...noegler('red_registrer_media_variant'), ...noegler('red_bekraeft_media_upload'), ...noegler('red_relation')];
    expect(alle).toHaveLength(4);
    expect(alle[0]).toMatch(/^[0-9a-f-]{36}$/);
    expect(new Set(alle).size).toBe(1);
  });

  test('B3: øvekontakten er låst, mens billedet lægges op', async () => {
    const op = udskudt<undefined>();
    mocks.performUpload.mockReturnValueOnce(op.loefte);
    await vaelgFil('kladde');
    fireEvent.click(await screen.findByText('Færdiggør afbrudt upload'));
    await waitFor(() => expect(mocks.performUpload).toHaveBeenCalledTimes(1));
    const kontakt = screen.getByRole('button', { name: 'Øvetilstand' }) as HTMLButtonElement;
    expect(kontakt.disabled).toBe(true);
    await op.loes(undefined);
    await lukket();
    expect(kontakt.disabled).toBe(false);
  });
});

// Handlinger i flere trin har flere ændringssæt: ét opslag ville kun dække det ene, så kvitteringen tilbyder ikke »Fortryd«.
describe('en gemt handling i flere trin slås ikke op', () => {
  const udenOpslag = async (tekst: string) => {
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain(tekst));
    // Opslaget ville være sendt, i samme øjeblik kvitteringen vises.
    expect(kald('red_min_handling')).toEqual([]);
    expect(fortrydKnap()).toBeNull();
  };
  const vaelgFil = async () => {
    window.history.pushState(null, '', '/redaktion/person/900001');
    mocks.fetchRedaktionPersoner.mockResolvedValue([pers('900001', 'Anna Eksempel')]);
    const { container } = render(<Redaktion />);
    await klar();
    await screen.findByText('+ Vælg billede');
    fireEvent.change(container.querySelector('input[type="file"]')!, { target: { files: [new File(['x'], 'opdigtet.jpg', { type: 'image/jpeg' })] } });
    fireEvent.change(await screen.findByPlaceholderText('Titel'), { target: { value: 'Opdigtet titel' } });
    fireEvent.click(screen.getByText('Gem'));
  };

  test('upload af et nyt billede', async () => {
    skriv.red_upload_media = () => ok(900071);
    await vaelgFil();
    await waitFor(() => expect(kald('red_bekraeft_media_upload')).toHaveLength(1));
    await udenOpslag('Billede lagt op');
  });

  test('genoptagelse af en afbrudt upload', async () => {
    mocks.fetchExistingMediaBySha.mockResolvedValue({ id: '900071', titel: 'Eksempelfoto', uploadStatus: 'kladde', storagePath: 'x.jpg', thumbUrl: null });
    await vaelgFil();
    fireEvent.click(await screen.findByText('Færdiggør afbrudt upload'));
    await udenOpslag('Den afbrudte upload er gjort færdig');
    expect(kald('red_bekraeft_media_upload')).toHaveLength(1);
  });

  test('fletning af to ens billeder', async () => {
    mocks.fetchMediaBibliotek.mockResolvedValue([{ ...medie, id: '900071' }, { ...medie, id: '900072', titel: 'Eksempeloriginal' }]);
    await vis('/redaktion/media/900071');
    fireEvent.click(await screen.findByRole('button', { name: 'Flet ind i…' }));
    fireEvent.change(screen.getByRole('combobox', { name: /original/i }), { target: { value: '900072' } });
    fireEvent.click(screen.getByRole('button', { name: 'Kør blød flet' }));
    await udenOpslag('Kopien er lagt sammen med originalen');
    expect(kald('red_fjern_media')).toHaveLength(1);
  });
});

describe('A5: »Forældre ukendt« efter »Fortryd«', () => {
  const markering = { factId: 900301, assertionId: 900302, grade: 'foraelder_ukendt', kilde: null, kildeSourceId: 7, kildeSideTrykt: '97' };
  const felt = () => screen.getByRole('group', { name: 'Forældre ukendt' });
  const fjernKnap = () => within(felt()).queryByRole('button', { name: 'Fjern markeringen af forældre ukendt' });
  const fortrydFraKvitteringen = async () => {
    await waitFor(() => expect(fortrydKnap()).toBeTruthy());
    fireEvent.click(fortrydKnap()!);
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
  };

  test('en fortrudt markering forsvinder fra feltet, og ugemt tekst bliver stående', async () => {
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(markering);
    await gemLive();
    await waitFor(() => expect(fjernKnap()).toBeTruthy());
    fireEvent.change(within(felt()).getByLabelText(/Trykt side/), { target: { value: '98' } });
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(null);
    await fortrydFraKvitteringen();
    await waitFor(() => expect(within(felt()).getByText('Markér')).toBeTruthy());
    expect(fjernKnap()).toBeNull();
    expect((within(felt()).getByLabelText(/Trykt side/) as HTMLInputElement).value).toBe('98');
  });

  test('en fortrudt »Fjern« kommer tilbage i feltet', async () => {
    await gemLive();
    await waitFor(() => expect(within(felt()).getByText('Markér')).toBeTruthy());
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(markering);
    await fortrydFraKvitteringen();
    await waitFor(() => expect(fjernKnap()).toBeTruthy());
    expect(felt().textContent).toMatch(/s\. 97/);
  });
});

describe('R39-12: hentefejl i »Forældre«-felterne', () => {
  const felt = () => screen.getByRole('group', { name: 'Forældre ukendt' });

  test('»Forældre ukendt«: ingen felter eller gem-knap, før den gemte markering er hentet', async () => {
    mocks.fetchForaeldreUkendtMarkering.mockRejectedValue(new Error('eksempelfejl'));
    await vis();
    const fejl = await within(await screen.findByRole('group', { name: 'Forældre ukendt' })).findByRole('alert');
    expect(fejl.textContent).toMatch(/Kunne ikke hente, om personen er markeret/);
    expect(within(felt()).queryByText(/^(Markér|Opdatér)$/)).toBeNull();
    expect(within(felt()).queryByRole('combobox')).toBeNull();
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue({ factId: 900301, assertionId: 900302, grade: 'ingen forbindelse angivet', kilde: 'Opdigtet note' });
    fireEvent.click(within(felt()).getByRole('button', { name: 'Prøv igen' }));
    await waitFor(() => expect(within(felt()).getByText('Opdatér')).toBeTruthy());
    expect(felt().textContent).toMatch(/Bogen forbinder ikke personen opad.*Opdigtet note/);
    expect((within(felt()).getAllByRole('combobox')[0] as HTMLSelectElement).value).toBe('ingen forbindelse angivet');
  });

  test('ugemt tekst består gennem en fejl', async () => {
    const markering = { factId: 900301, assertionId: 900302, grade: 'ingen forbindelse angivet', kilde: null, kildeSourceId: 7, kildeSideTrykt: '97' };
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(markering);
    await gemLive();
    await waitFor(() => expect(within(felt()).getByText('Opdatér')).toBeTruthy());
    fireEvent.change(within(felt()).getByLabelText(/Trykt side/), { target: { value: '98' } });
    mocks.fetchForaeldreUkendtMarkering.mockRejectedValueOnce(new Error('eksempelfejl'));
    await waitFor(() => expect(fortrydKnap()).toBeTruthy());
    fireEvent.click(fortrydKnap()!); // en fortrydelse henter markeringen igen
    fireEvent.click(await within(felt()).findByRole('button', { name: 'Prøv igen' }));
    expect((await within(felt()).findByLabelText(/Trykt side/) as HTMLInputElement).value).toBe('98');
  });

  test('fejler samme-person-koblingerne, siges det i begge felter, og Prøv igen henter dem', async () => {
    mocks.fetchSammeSomLinks.mockRejectedValueOnce(new Error('eksempelfejl'));
    await vis();
    const fejl = (await screen.findByText(/om kilderne er uenige om forældrene/)).closest('[role=alert]') as HTMLElement;
    expect(await screen.findByText(/Kunne ikke hente koblingerne til samme person/)).toBeTruthy();
    fireEvent.click(within(fejl).getByRole('button', { name: 'Prøv igen' }));
    await waitFor(() => expect(screen.queryByText(/Kunne ikke hente/)).toBeNull());
    expect(mocks.fetchSammeSomLinks).toHaveBeenCalledTimes(2);
  });

  test('fejler koblingerne efter et gem, siger felterne det; banneret øverst kommer ikke og kan derfor ikke blive stående', async () => {
    await gemLive();
    await waitFor(() => expect(fortrydKnap()).toBeTruthy());
    mocks.fetchSammeSomLinks.mockRejectedValueOnce(new Error('eksempelfejl'));
    fireEvent.click(fortrydKnap()!); // en fortrydelse henter personen igen
    const fejl = (await screen.findByText(/om kilderne er uenige om forældrene/)).closest('[role=alert]') as HTMLElement;
    expect(screen.queryByText(/siden kunne ikke hentes igen/)).toBeNull();
    fireEvent.click(within(fejl).getByRole('button', { name: 'Prøv igen' }));
    await waitFor(() => expect(screen.queryByText(/[Kk]unne ikke hente/)).toBeNull());
  });

  test.each(['fetchForaeldreSlot', 'fetchBarnFamilie'] as const)('uenige forældre: fejler %s, siges det, og Prøv igen henter feltet', async (opslag) => {
    mocks.fetchForaeldreSlot.mockResolvedValue({ factId: 900311, status: 'omstridt', paastande: [
      { assertionId: 900312, familyId: 900313, foraeldre: [{ personId: 900314, navn: 'Prøvefar' }], udgave: 'Bog A', side: null, sideTrykt: null, citat: null, valgt: false }] });
    mocks[opslag].mockRejectedValueOnce(new Error('eksempelfejl'));
    await vis();
    const fejl = (await screen.findByText(/om kilderne er uenige om forældrene/)).closest('[role=alert]') as HTMLElement;
    expect(screen.queryByText('Vælg denne')).toBeNull();
    fireEvent.click(within(fejl).getByRole('button', { name: 'Prøv igen' }));
    expect(await screen.findByText('Vælg denne')).toBeTruthy();
    expect(screen.queryByText(/om kilderne er uenige om forældrene/)).toBeNull();
  });
});

test('B3: skift af øvetilstand lukker et åbent spørgsmål', async () => {
  await vis();
  fireEvent.click(await screen.findByRole('button', { name: /privat/i }));
  await screen.findByRole('button', { name: 'Skjul personen' });
  await slaaOevetilstandTil();
  await waitFor(() => expect(screen.queryByRole('button', { name: 'Skjul personen' })).toBeNull());
  expect(kald('red_set_privat')).toHaveLength(0);
});

describe('B5: personen er oprettet, men koblingen fejler', () => {
  const opretOgKobl = async () => {
    skriv.red_opret_person = () => ok(900077);
    await vis();
    fireEvent.click(await screen.findByText('+ Opret et nyt forhold'));
    fireEvent.change(screen.getAllByPlaceholderText('Søg…').at(-1)!, { target: { value: 'Prøvepartner' } });
    fireEvent.click(screen.getByRole('button', { name: '+ Findes ikke? Opret »Prøvepartner«' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Opret person' }));
  };
  test('afvist: titlen siger, hvad der er sket, og teksten, hvordan personen findes', async () => {
    skriv.red_opret_union = () => afvist;
    await opretOgKobl();
    const v = await vindue('Personen er oprettet, men ikke koblet');
    ingenFejlede();
    expect(v.textContent).toMatch(/»Prøvepartner«.*under Personer/);
  });
  test('uafklaret kobling: påstår ikke, at den mangler', async () => {
    skriv.red_opret_union = () => TABT;
    opslag = [ok({ saet: [], antal: 1 })]; // kun oprettelsen er fundet
    await opretOgKobl();
    const v = await vindue(UKENDT);
    expect(v.textContent).toMatch(/»Prøvepartner« er oprettet/);
  });
  test('oprettet uden svar: siger, at personen ikke er koblet', async () => {
    await vis();
    skriv.red_opret_person = () => TABT;
    fireEvent.click(await screen.findByText('+ Opret et nyt forhold'));
    fireEvent.change(screen.getAllByPlaceholderText('Søg…').at(-1)!, { target: { value: 'Prøvepartner' } });
    fireEvent.click(screen.getByRole('button', { name: '+ Findes ikke? Opret »Prøvepartner«' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Opret person' }));
    expect((await vindue('Personen er oprettet, men ikke koblet')).textContent).toMatch(/»Prøvepartner«/);
    expect(kald('red_opret_union')).toHaveLength(0);
  });
});

test('A4: et gods uden navn: feltet starter tomt, og arten alene kan ikke gemme pladsholderen som navn', async () => {
  mocks.fetchEntityRecords.mockImplementation(async (e: string) => (e === 'estate'
    ? [{ id: '900005', label: '(uden navn)', navn: null, sub: 'gods', badge: '⌂', slags: null }] : []));
  await vis('/redaktion/estate/900005');
  const navn = await screen.findByLabelText('Navn') as HTMLInputElement;
  expect(navn.value).toBe('');
  fireEvent.change(screen.getByLabelText('Art'), { target: { value: 'gård' } });
  fireEvent.click(screen.getByRole('button', { name: 'Gem navn og art' }));
  expect(kald('red_saet_estate')).toHaveLength(0);
  fireEvent.change(navn, { target: { value: 'Eksempelgård' } });
  fireEvent.click(screen.getByRole('button', { name: 'Gem navn og art' }));
  await waitFor(() => expect(kald('red_saet_estate')).toHaveLength(1));
  expect(kald('red_saet_estate')[0][1]).toEqual({ p_estate_id: 900005, p_navn: 'Eksempelgård', p_slags: 'gård' });
});

test('kan listen ikke hentes efter en fortrydelse, siges det, og »Hent linjen igen« henter personen (R39-10)', async () => {
  const log = vi.spyOn(console, 'warn').mockImplementation(() => undefined);
  await gemLive();
  await waitFor(() => expect(fortrydKnap()).toBeTruthy());
  mocks.fetchRedaktionPersoner.mockRejectedValueOnce(new Error('eksempelfejl')).mockRejectedValueOnce(new Error('eksempelfejl')); // listen, så linjen
  fireEvent.click(fortrydKnap()!);
  fireEvent.click(await screen.findByRole('button', { name: 'Hent linjen igen' }));
  await waitFor(() => expect(screen.queryByText(/kunne ikke hentes igen for/)).toBeNull());
  log.mockRestore();
});
