// @vitest-environment jsdom
// Historikken i redaktionen (#552): panelet på alle poster, den fælles fortrydelse og det, der hentes igen bagefter.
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
  fetchFamilieArk: vi.fn(), fetchMatchPersoner: vi.fn(), hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: vi.fn(),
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
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources,
  fetchPersonEvidence: vi.fn(async () => ({ felter: {}, koen: null })), fetchHaendelserForPerson: vi.fn(async () => []),
  fetchStoriesForPerson: vi.fn(async () => []), fetchNarrativer: vi.fn(async () => []),
  fetchPersonFamilie: vi.fn(async () => ({ somPartner: [], somBarn: [] })), fetchPersonRelationer: vi.fn(async () => []),
  fetchSammeSomLinks: vi.fn(async () => []), fetchRedPersonMedia: vi.fn(async () => []), fetchRedObjectMedia: vi.fn(async () => []),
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
  hentKortredaktoerListe: mocks.hentKortredaktoerListe, hentStedRegister: vi.fn(async () => []), hentStedTyper: vi.fn(async () => []),
  hentStedBrug: vi.fn(async () => ({
    sted: { id: '-30', navn: null, type: null, parent_id: null, parent_navn: null },
    fakta: [], godser: [], boern: [], antal: { fakta: 0, godser: 0, boern: 0 }, afkortet: false,
  })),
  hentNavneformer: vi.fn(async () => []),
}));
vi.mock('../components/kortredaktoer/PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../data/model', () => ({ loadModel: vi.fn(async () => null) }));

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
let historik: HistorikSaet[];
// Svaret på skrivekald pr. RPC-navn; udeladt = lykkedes.
let fejl: Record<string, { message: string; code?: string }>;
const rpcNavne = () => mocks.rpc.mock.calls.map((c) => c[0] as string);
const historikKald = () => mocks.rpc.mock.calls.filter((c) => c[0] === 'red_historik').map((c) => `${c[1].p_type}:${c[1].p_id}`);

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  historik = [saet({ id: CS, poster: [post(-1, 'Anna Eksempel')] })];
  fejl = {};
  mocks.rpc.mockImplementation((navn: string) => rpcSvar(
    navn === 'red_historik' ? { data: { saet: historik, naeste_foer_id: null }, error: null }
      : { data: null, error: fejl[navn] ?? null },
  ));
  window.history.pushState(null, '', '/redaktion/person/-1');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel'), pers('-2', 'Bent Eksempel')]);
  mocks.fetchSources.mockResolvedValue([{ id: 7, titel: 'Opdigtet bog', udgave: 'Eksempeludgaven', slags: 'DAA-udgave', aar: 1901 }]);
  mocks.fetchPersonNarrativeRecords.mockResolvedValue({ records: [], legacyPublications: [] });
  mocks.fetchEntityRecords.mockImplementation(async (entity: string) => (entity === 'estate'
    ? [{ id: '-5', label: 'Eksempelgård', sub: 'gods', slags: 'gård' }]
    : entity === 'majorat' ? [{ id: '-7', label: 'Eksempelgrevskabet', sub: 'grevskab', slags: 'grevskab' }]
      : entity === 'arms' ? [{ id: '-6', label: 'Eksempelvåben', sub: '' }] : []));
  mocks.fetchLineages.mockResolvedValue([{ id: -3, kode: 'I', navn: 'Eksempellinje' }]);
  mocks.fetchVaabenEjere.mockResolvedValue({ slaegter: [], linjer: [], koblinger: [] });
  mocks.fetchMediaBibliotek.mockResolvedValue([medie]);
  mocks.fetchFamilieArk.mockResolvedValue([{ familyId: '5', type: 'vielse', partnere: [], boern: [], begivenheder: [], sourceIds: [7] }]);
  mocks.fetchMatchPersoner.mockResolvedValue([]);
  mocks.hentKortredaktoerListe.mockResolvedValue({ godser: [], steder: [{
    id: '-30', navn: 'Eksempelsted', type: 'by', parent_id: null, lat: null, lon: null, koord_kilde: null, koord_sikkerhed: null,
    wikidata_qid: null, fakta: 1, godser: 0, godssted_for: [], laast_7b: false,
  }] });
});

const fortryd = async () => fireEvent.click(await screen.findByRole('button', { name: 'Fortryd' }));
// Redaktøren starter uden øvetilstand (#552): vent på arbejdsbordet, før der klikkes.
const klar = async () => { await screen.findByRole('button', { name: 'Øvetilstand', pressed: false }); };
const fejlvinduet = () => screen.findByRole('dialog', { name: 'Fortryd fejlede' });

// Sted → (adresse, red_historik-nøgle, det der åbner panelet).
const STEDER: Array<[string, string, string, (() => Promise<void>)?]> = [
  ['person', '/redaktion/person/-1', 'person:-1'],
  ['gods', '/redaktion/estate/-5', 'estate:-5'],
  // Et majorat er et gods i databasen: historikken slås op som 'estate'.
  ['majorat', '/redaktion/majorat/-7', 'estate:-7'],
  ['sted', '/redaktion/steder', 'place:-30', async () => { fireEvent.click(await screen.findByText('Eksempelsted')); }],
  ['familie', '/redaktion/family/5', 'family:5'],
  ['linje', '/redaktion/slaegt/-3', 'lineage:-3'],
  ['»Generelt«', '/redaktion/slaegt/generelt', 'slaegt:1'],
  ['våben', '/redaktion/arms/-6', 'coat_of_arms:-6'],
  ['billede', '/redaktion/media/-71', 'media:-71'],
  ['kildens publiceringer', '/redaktion/sammenlign', 'source:7',
    async () => { fireEvent.click(await screen.findByRole('button', { name: /^Historik \(/ })); }],
];

// Det, et medlem ser på siden (familiesiden har intet ark for et medlem, kun forklaringen).
const MEDLEM_SER: Record<string, RegExp> = {
  person: /Anna Eksempel/, gods: /Eksempelgård/, majorat: /Eksempelgrevskabet/, sted: /Eksempelsted/, familie: /Familier redigeres indtil videre/,
  linje: /Eksempellinje/, '»Generelt«': /hele slægten/, 'våben': /Eksempelvåben/, billede: /Eksempelfoto/,
  'kildens publiceringer': /Trufne beslutninger/,
};

describe('panelet står på hver post', () => {
  for (const [navn, sti, noegle, aabn] of STEDER) {
    test(`${navn}: redaktionen henter ${noegle}`, async () => {
      window.history.pushState(null, '', sti);
      render(<Redaktion />);
      await aabn?.();
      await waitFor(() => expect(historikKald()).toContain(noegle), { timeout: 10_000 }); // filens første render er langsomt under belastning
      expect((await screen.findAllByText('Rettede køn: mand → kvinde')).length).toBeGreaterThan(0);
    });

    test(`${navn}: et medlem får intet panel og kalder ikke red_historik`, async () => {
      mocks.currentSession.mockResolvedValue(session('medlem'));
      window.history.pushState(null, '', sti);
      render(<Redaktion />);
      await aabn?.();
      // Siden skal være tegnet, før et fravær siger noget.
      expect((await screen.findAllByText(MEDLEM_SER[navn])).length).toBeGreaterThan(0);
      await act(async () => { await new Promise((r) => setTimeout(r, 50)); });
      expect(rpcNavne()).not.toContain('red_historik');
      expect(screen.queryByText('Rettede køn: mand → kvinde')).toBeNull();
    });
  }
});

describe('fortrydelse', () => {
  test('fk_fejl_paa_dansk: en 23503 fra databasen bliver til almindeligt dansk', async () => {
    fejl.red_fortryd_change_set = { message: 'update or delete violates foreign key constraint "x"', code: '23503' };
    render(<Redaktion />);
    await klar();
    await fortryd();
    const d = within(await fejlvinduet());
    expect(d.getByText('Ændringen kan ikke fortrydes herfra, fordi andet bygger på den.')).toBeTruthy();
    expect(mocks.rpc).toHaveBeenCalledWith('red_fortryd_change_set', { p_change_set_id: CS, p_force: false });
  });

  test('allerede_fortrudt_paa_dansk', async () => {
    fejl.red_fortryd_change_set = { message: 'FEJL: change_set 900001 er allerede fortrudt', code: 'P0001' };
    render(<Redaktion />);
    await klar();
    await fortryd();
    expect(within(await fejlvinduet()).getByText('Ændringen er allerede fortrudt.')).toBeTruthy();
  });

  test('en ukendt P0001 siger det på dansk og har den rå besked i linjerne', async () => {
    fejl.red_fortryd_change_set = { message: 'FEJL: ukendt opdigtet vagt', code: 'P0001' };
    render(<Redaktion />);
    await klar();
    await fortryd();
    const d = within(await fejlvinduet());
    expect(d.getByText('Ændringen kan ikke fortrydes herfra.')).toBeTruthy();
    expect(d.getByText('FEJL: ukendt opdigtet vagt')).toBeTruthy();
  });

  test('en konflikt giver valget i panelet, og »Fortryd alligevel« sender tvang', async () => {
    fejl.red_fortryd_change_set = { message: 'FEJL: nyere ændring — afvist (brug force)', code: 'P0001' };
    render(<Redaktion />);
    await klar();
    await fortryd();
    const tving = await screen.findByRole('button', { name: 'Fortryd alligevel' });
    fejl = {};
    fireEvent.click(tving);
    await waitFor(() => expect(mocks.rpc).toHaveBeenCalledWith('red_fortryd_change_set', { p_change_set_id: CS, p_force: true }));
  });

  test('konfliktvalget står, også når den afviste skrivnings genhentning er landet', async () => {
    fejl.red_fortryd_change_set = { message: 'FEJL: nyere ændring — afvist (brug force)', code: 'P0001' };
    render(<Redaktion />);
    await klar();
    await screen.findByRole('button', { name: 'Fortryd' });
    const foer = historikKald().length;
    let landet = false;
    const basis = mocks.rpc.getMockImplementation()!;
    mocks.rpc.mockImplementation((navn: string, args: unknown) => (navn !== 'red_historik' ? basis(navn, args)
      : rpcSvar(new Promise((r) => setTimeout(() => { landet = true; r({ data: { saet: historik, naeste_foer_id: null }, error: null }); }, 100)))));
    await fortryd();
    await screen.findByRole('button', { name: 'Fortryd alligevel' });
    await waitFor(() => expect(landet).toBe(true));
    await act(async () => { await new Promise((r) => setTimeout(r, 20)); });
    expect(historikKald().length).toBeGreaterThan(foer);
    fejl = {};
    fireEvent.click(screen.getByRole('button', { name: 'Fortryd alligevel' }));
    await waitFor(() => expect(mocks.rpc).toHaveBeenCalledWith('red_fortryd_change_set', { p_change_set_id: CS, p_force: true }));
  });

  test('fortrudt_oprettelse: listen vælges med en besked', async () => {
    historik = [saet({ id: CS, handling: 'red_opret_person', poster: [post(-1, 'Anna Eksempel')] })];
    render(<Redaktion />);
    await klar();
    await screen.findByRole('button', { name: 'Fortryd' });
    mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-2', 'Bent Eksempel')]);
    await fortryd();
    expect(await screen.findByText('Posten findes ikke længere: oprettelsen er fortrudt.')).toBeTruthy();
    expect(window.location.pathname).toBe('/redaktion/person');
  });

  test('fortrudt oprettelse af et gods: listen vælges med samme besked', async () => {
    window.history.pushState(null, '', '/redaktion/estate/-5');
    historik = [saet({ id: CS, handling: 'red_opret_estate', poster: [post(-5, 'Eksempelgård', 'estate')] })];
    render(<Redaktion />);
    await klar();
    await screen.findByRole('button', { name: 'Fortryd' });
    mocks.fetchEntityRecords.mockResolvedValue([]);
    await fortryd();
    expect(await screen.findByText('Posten findes ikke længere: oprettelsen er fortrudt.')).toBeTruthy();
    expect(window.location.pathname).toBe('/redaktion/estate');
  });

  test('fortrudt oprettelse af et våben: listen vælges med samme besked', async () => {
    window.history.pushState(null, '', '/redaktion/arms/5');
    mocks.fetchEntityRecords.mockResolvedValue([{ id: '5', label: 'En opdigtet stjerne', sub: '' }]);
    historik = [saet({ id: CS, handling: 'red_opret_vaaben', poster: [] })];
    render(<Redaktion />);
    await klar();
    await screen.findByRole('button', { name: 'Fortryd' });
    mocks.fetchEntityRecords.mockResolvedValue([]);
    await fortryd();
    fireEvent.click(within(await screen.findByRole('dialog', { name: 'Fortryd ændringen?' })).getByRole('button', { name: 'Fortryd' }));
    expect(await screen.findByText('Posten findes ikke længere: oprettelsen er fortrudt.')).toBeTruthy();
    expect(window.location.pathname).toBe('/redaktion/arms');
  });

  test('fortrudt oprettelse af et våben fra en anden side: våbenlisten hentes igen', async () => {
    window.history.pushState(null, '', '/redaktion/arms');
    historik = [saet({ id: CS, handling: 'red_opret_vaaben', poster: [] })];
    render(<Redaktion />);
    await klar();
    await screen.findByText('Eksempelvåben');
    act(() => { window.history.pushState(null, '', '/redaktion/person/-1'); window.dispatchEvent(new PopStateEvent('popstate')); });
    await screen.findByRole('button', { name: 'Fortryd' });
    const hentet = () => mocks.fetchEntityRecords.mock.calls.filter(([e]) => e === 'arms').length;
    const foer = hentet();
    await fortryd();
    fireEvent.click(within(await screen.findByRole('dialog', { name: 'Fortryd ændringen?' })).getByRole('button', { name: 'Fortryd' }));
    await waitFor(() => expect(hentet()).toBe(foer + 1));
  });

  test('fortrudt oprettelse af en familie: listen vælges med samme besked', async () => {
    window.history.pushState(null, '', '/redaktion/family/5');
    historik = [saet({ id: CS, handling: 'red_opret_union', poster: [post(-1, 'Anna Eksempel')] })];
    render(<Redaktion />);
    await klar();
    await screen.findByRole('button', { name: 'Fortryd' });
    mocks.fetchFamilieArk.mockResolvedValue([{ familyId: '6', type: 'vielse', partnere: [], boern: [], begivenheder: [], sourceIds: [7] }]);
    await fortryd();
    // Sættet rører mere, end familiens side viser: der spørges først.
    fireEvent.click(within(await screen.findByRole('dialog', { name: 'Fortryd ændringen?' })).getByRole('button', { name: 'Fortryd' }));
    expect(await screen.findByText('Posten findes ikke længere: oprettelsen er fortrudt.')).toBeTruthy();
    expect(window.location.pathname).toBe('/redaktion/family');
  });

  test('panel_genhentes_efter_gem: en direkte skrivning henter historikken igen uden at fjerne den', async () => {
    render(<Redaktion />);
    await klar();
    await screen.findByRole('button', { name: 'Fortryd' });
    const foer = historikKald().length;
    historik = [saet({ id: CS + 1, linjer: [linje({ felt: 'privat', foer: 'false', efter: 'true' })] }), ...historik];
    fireEvent.click(screen.getByRole('button', { name: /privat/i }));
    fireEvent.click(await screen.findByRole('button', { name: 'Skjul personen' }));
    expect(await screen.findByText('Rettede privat: nej → ja')).toBeTruthy();
    expect(historikKald().length).toBe(foer + 1);
  });

  test('publicering_fortrudt_opdaterer_sammenlign', async () => {
    window.history.pushState(null, '', '/redaktion/sammenlign');
    historik = [saet({ id: CS, handling: 'red_publicer_udgave', linjer: [], antal_linjer: 0, antal_poster: 2,
      poster: [post(-1, 'Anna Eksempel'), post(-2, 'Bent Eksempel')] })];
    render(<Redaktion />);
    await klar();
    fireEvent.click(await screen.findByRole('button', { name: /^Historik \(/ }));
    expect(await screen.findByText('Publicerede 2 personer')).toBeTruthy();
    const foer = mocks.fetchMatchPersoner.mock.calls.length;
    await fortryd();
    expect(screen.getByText('2 personer sættes tilbage til ikke-publiceret.')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Fortryd hele ændringen' }));
    await waitFor(() => expect(mocks.fetchMatchPersoner.mock.calls.length).toBe(foer + 1));
    expect(rpcNavne()).toContain('red_fortryd_change_set');
  });

  test('en fortrydelse fra »Sammenlign udgaver« holder Steder låst, til udfaldet er kendt', async () => {
    window.history.pushState(null, '', '/redaktion/sammenlign');
    historik = [saet({ id: CS, handling: 'red_publicer_udgave', linjer: [], antal_linjer: 0, antal_poster: 2,
      poster: [post(-1, 'Anna Eksempel'), post(-2, 'Bent Eksempel')] })];
    let loes!: (v: unknown) => void;
    const basis = mocks.rpc.getMockImplementation()!;
    mocks.rpc.mockImplementation((navn: string, args: unknown) => (navn === 'red_fortryd_change_set'
      ? rpcSvar(new Promise((r) => { loes = r; })) : basis(navn, args)));
    render(<Redaktion />);
    await klar();
    fireEvent.click(await screen.findByRole('button', { name: /^Historik \(/ }));
    await fortryd();
    fireEvent.click(screen.getByRole('button', { name: 'Fortryd hele ændringen' }));
    await waitFor(() => expect(rpcNavne()).toContain('red_fortryd_change_set'));
    fireEvent.click(screen.getByText('Steder'));
    await screen.findByText('Eksempelsted');
    const nytSted = () => screen.getByRole<HTMLButtonElement>('button', { name: '+ Nyt sted' });
    expect(nytSted().disabled).toBe(true);
    const hentet = mocks.hentKortredaktoerListe.mock.calls.length;
    await act(async () => { loes({ data: null, error: null }); });
    await waitFor(() => expect(nytSted().disabled).toBe(false));
    // Ruden har hentet igen, før den blev låst op.
    expect(mocks.hentKortredaktoerListe.mock.calls.length).toBeGreaterThan(hentet);
  });

  test('forladt_side_udfoerer_tekstfortrydelsen: kildeposten lander, efter at siden er lukket', async () => {
    mocks.fetchRedaktionPersoner.mockResolvedValue([pers('900001', 'Anna Eksempel')]);
    window.history.pushState(null, '', '/redaktion/person/900001');
    historik = [saet({ id: CS, handling: null, poster: [post(900001, 'Anna Eksempel')], tekstpublicering: [{ event_id: 'eksempel-haendelse',
      event_type: 'published', source_record_ref: 'ref-A', legacy_publication_ref: null, kan_fortrydes: true, blokering: null }] })];
    const { unmount } = render(<Redaktion />);
    await klar();
    await screen.findByRole('button', { name: 'Fortryd' });
    let loes!: (v: unknown) => void;
    mocks.fetchPersonNarrativeRecords.mockReturnValue(new Promise((r) => { loes = r; }));
    await fortryd();
    unmount();
    await act(async () => loes({ legacyPublications: [], records: [{ sourceRecordRef: 'ref-A', stateSha256: 'a'.repeat(64),
      sourceId: 7, recordKey: 'A' }] }));
    await waitFor(() => expect(mocks.rpc).toHaveBeenCalledWith('red_fortryd_person_narrative_publication_event',
      { p_event_id: 'eksempel-haendelse', p_expected_state_sha256: 'a'.repeat(64) }));
  });
});
