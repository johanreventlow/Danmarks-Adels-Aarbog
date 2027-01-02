// @vitest-environment jsdom
// #552 etape 3: den fælles liste med søgning og filter i adressen. Navne og numre er opdigtede.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchEntityRecords: vi.fn(), fetchLineages: vi.fn(),
  fetchForaeldreKonfliktAntal: vi.fn(), loadModel: vi.fn(), fetchPersonEvidence: vi.fn(), submitChange: vi.fn(), hentHistorik: vi.fn(),
  fetchPersonKvalitetsark: vi.fn(), hentKolonner: vi.fn(), fetchForaeldreKonflikter: vi.fn(), fetchMediaBibliotek: vi.fn(),
  queue: vi.fn(), steder: vi.fn(),
}));
const tom = vi.hoisted(() => () => Promise.resolve([]));
vi.mock('../data/personPurge', async (i) => ({ ...(await i<typeof import('../data/personPurge')>()), fetchPurgeUdbakke: tom }));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/redaktionRead', async (i) => ({
  ...(await i<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources, fetchEntityRecords: mocks.fetchEntityRecords,
  fetchLineages: mocks.fetchLineages, fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal, fetchPersonEvidence: mocks.fetchPersonEvidence,
  fetchForaeldreKonflikter: mocks.fetchForaeldreKonflikter, fetchMediaBibliotek: mocks.fetchMediaBibliotek,
  fetchHaendelserForPerson: tom, fetchStoriesForPerson: tom, fetchNarrativer: tom, fetchPersonRelationer: tom, fetchSammeSomLinks: tom,
  fetchSammeSomPar: tom, fetchRedPersonMedia: tom, fetchRedObjectMedia: tom, fetchPersonFamilie: () => Promise.resolve({ somPartner: [], somBarn: [] }),
  fetchForaeldreUkendtMarkering: () => Promise.resolve(null), fetchForaeldreSlot: () => Promise.resolve(null), fetchBarnFamilie: () => Promise.resolve(null),
}));
vi.mock('../data/sourcePersona', async (i) => ({ ...(await i<typeof import('../data/sourcePersona')>()), fetchSourcePersonaQueue: mocks.queue }));
vi.mock('../data/kortredaktoer', async (i) => ({ ...(await i<typeof import('../data/kortredaktoer')>()), hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: mocks.steder,
  hentStedBrug: () => new Promise(() => {}), hentStedRegister: tom, hentStedTyper: tom }));
vi.mock('../components/kortredaktoer/PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../data/historik', async (i) => ({ ...(await i<typeof import('../data/historik')>()), hentHistorik: mocks.hentHistorik }));
vi.mock('../data/redaktionLister', async (i) => ({ ...(await i<typeof import('../data/redaktionLister')>()), hentKolonner: mocks.hentKolonner }));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/personKvalitetsark', async (i) => ({ ...(await i<typeof import('../data/personKvalitetsark')>()), fetchPersonKvalitetsark: mocks.fetchPersonKvalitetsark }));
vi.mock('../data/redaktionWrite', async (i) => ({ ...(await i<typeof import('../data/redaktionWrite')>()), submitChange: mocks.submitChange }));

import Redaktion from '../Redaktion';
import { navigate } from '../router';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const pers = (id: string, navn: string, ret = {}) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false, ...ret });
const PERSONER = [pers('-1', 'Anna Reventlow', { aar: '1701–1760' }), pers('-2', 'Bent Eksempel', { privat: true }), pers('-3', 'Carl Eksempel', { aar: '1701–1790', privat: true })];
const GODSER = [{ id: '-11', label: 'Eksempelgaard', sub: 'gods', sted: 'Prøvesogn', udenSted: false }, { id: '-12', label: 'Prøveborg', sub: 'gods', sted: null, udenSted: true }];
const konflikt = (personId: number, ret = {}) => ({ personId, factId: personId, antalFamilier: 2, antalPaastande: 2, status: 'omstridt', navn: `Person nr. ${-personId}`, ukendt: false, ...ret });
const sted = (id: string, navn: string, lat: number | null = null) => ({ id, navn, type: 'by', parent_id: null, lat, lon: lat, koord_kilde: null, koord_sikkerhed: null,
  wikidata_qid: null, fakta: 0, godser: 0, godssted_for: [], laast_7b: false });
const sti = () => window.location.pathname + window.location.search;
const raekker = () => screen.queryAllByRole('link').map((a) => a.getAttribute('href') ?? '').filter((h) => /^\/redaktion\/(person|estate)\/-/.test(h)).map((h) => h.split('/')[3].split('?')[0]);
const aabn = async (adresse: string, overskrift: RegExp | string) => {
  window.history.pushState(null, '', adresse);
  render(<Redaktion />);
  await screen.findByRole('heading', { name: overskrift });
};
const soeg = (q: string) => fireEvent.change(screen.getByPlaceholderText('Søg…'), { target: { value: q } });

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.sessionStorage.clear();
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue(PERSONER);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchLineages.mockResolvedValue([]);
  mocks.fetchEntityRecords.mockImplementation((slags: string) => Promise.resolve(slags === 'estate' ? GODSER : []));
  mocks.fetchForaeldreKonfliktAntal.mockResolvedValue(0);
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
  mocks.loadModel.mockResolvedValue(null);
  mocks.hentHistorik.mockResolvedValue({ saet: [], naeste_foer_id: null });
  mocks.fetchPersonKvalitetsark.mockResolvedValue([]);
  mocks.fetchForaeldreKonflikter.mockResolvedValue([konflikt(-1), konflikt(-2, { status: 'afklaret' }), konflikt(-3, { ukendt: true })]);
  mocks.fetchMediaBibliotek.mockResolvedValue([]);
  mocks.queue.mockResolvedValue([]);
  mocks.steder.mockResolvedValue({ steder: [sted('5', 'Prøveby', 55), sted('6', 'Eksempelby')], godser: [] });
  mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'x', args: {} }, direkte: true });
  mocks.hentKolonner.mockResolvedValue(new Map([['-11', '2 ejere']]));
});

describe('henter, tom og fejl', () => {
  test('henter_tom_og_fejl_er_forskellige', async () => {
    let afvis!: (e: Error) => void;
    mocks.fetchEntityRecords.mockReturnValueOnce(new Promise((_, r) => { afvis = r; }));
    await aabn('/redaktion/org', 'Organisationer');
    expect(screen.getByText('Henter…')).toBeTruthy();
    // Afvises svaret, før siden har bedt om listen, er der endnu ingen til at tage imod fejlen.
    await waitFor(() => expect(mocks.fetchEntityRecords).toHaveBeenCalled());
    await act(async () => { afvis(new Error('opdigtet')); });
    expect(await screen.findByText(/Kunne ikke hentes\./)).toBeTruthy();
    expect(screen.queryByText(/Ingen organisationer/)).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(await screen.findByText('Ingen organisationer endnu')).toBeTruthy();
    soeg('findes ikke');
    expect(screen.getByText('Ingen træffere')).toBeTruthy();
  });

  test('proev_igen_henter_kun_den_slags', async () => {
    mocks.fetchEntityRecords.mockRejectedValueOnce(new Error('opdigtet'));
    await aabn('/redaktion/estate', 'Godser');
    fireEvent.click(await screen.findByRole('button', { name: 'Prøv igen' }));
    await screen.findByRole('heading', { name: 'Godser · 2' });
    expect(mocks.fetchEntityRecords.mock.calls.map((c) => c[0])).toEqual(['estate', 'estate']);
    expect(mocks.fetchRedaktionPersoner).toHaveBeenCalledTimes(1);
  });
});

test('slægtsnavn og fødenavn vises, og bogstavet er slægtsnavnets', async () => {
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna', { fuldtNavn: 'Anna Eksempel' }), pers('-2', 'Anna', { fuldtNavn: 'Anna Testholm' })]);
  mocks.loadModel.mockResolvedValue({ foedenavne: { '-1': 'Prøve' } });
  await aabn('/redaktion/person', 'Personer · 2');
  expect(await screen.findByText('f. Prøve')).toBeTruthy();
  expect(screen.getByText('Anna Eksempel')).toBeTruthy();
  expect(screen.queryAllByText('P')).toEqual([]);
  expect(screen.getAllByText('E').length).toBeGreaterThan(0);
});

describe('samme person i to udgaver (review 40)', () => {
  const nr = (sourceId: string, n: number) => [{ sourceId, linje: 'V', nr: n, nrLabel: null }];
  const vaelger = async () => {
    fireEvent.click(await screen.findByText('+ Opret et nyt forhold'));
    const felt = screen.getAllByPlaceholderText('Søg…').at(-1)!;
    return (q: string) => fireEvent.change(felt, { target: { value: q } });
  };
  beforeEach(() => {
    mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel'), pers('-2', 'Bent Reventlow', { aar: '1701–1760' }), pers('-3', 'Bent Reventlow', { aar: '1701–1760' })]);
    mocks.fetchSources.mockResolvedValue([{ id: 7, titel: 'Eksempelbog', udgave: '1901' }, { id: 8, titel: 'Eksempelbog', udgave: '1951' }]);
    mocks.loadModel.mockResolvedValue({ bogNrBy: { '-2': nr('7', 12), '-3': nr('8', 14) } });
  });

  test('den smalle personliste viser udgave og nummer', async () => {
    await aabn('/redaktion/person/-1', 'Personer · 3');
    expect(await screen.findByText(/1901 · V · nr\. 12/)).toBeTruthy();
    expect(screen.getByText(/1951 · V · nr\. 14/)).toBeTruthy();
  });

  test('vælgeren finder på årstal og stavemåde og viser udgaven', async () => {
    await aabn('/redaktion/person/-1', 'Personer · 3');
    const skriv = await vaelger();
    for (const q of ['bent 1701', 'Reventlov']) {
      skriv(q);
      // Én linje i listen og én i vælgeren for hver udgave.
      await waitFor(() => expect(screen.getAllByText(/1901 · V · nr\. 12/)).toHaveLength(2));
      expect(screen.getAllByText(/1951 · V · nr\. 14/)).toHaveLength(2);
    }
    expect(screen.queryByText('Ingen træffere.')).toBeNull();
    skriv('bent 1702');
    expect(screen.getByText('Ingen træffere.')).toBeTruthy();
  });

  test('vælgeren siger til, når der er flere end 40', async () => {
    mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel'), ...Array.from({ length: 41 }, (_, i) => pers(`-${i + 10}`, `Bent Prøve ${i}`))]);
    await aabn('/redaktion/person/-1', 'Personer · 42');
    const skriv = await vaelger();
    expect(screen.getByText('Viser 40 af 41. Skriv mere for at finde resten.')).toBeTruthy();
    skriv('bent prøve 40');
    expect(screen.queryByText(/^Viser 40 af/)).toBeNull();
  });
});

describe('adressen', () => {
  test('filter_staar_i_adressen, og antal_med_filter', async () => {
    await aabn('/redaktion/person', 'Personer · 3');
    fireEvent.click(screen.getByRole('button', { name: 'Privat' }));
    expect(sti()).toBe('/redaktion/person?filter=privat');
    expect(screen.getByRole('heading', { name: 'Personer · 2 af 3' })).toBeTruthy();
    expect(raekker()).toEqual(['-2', '-3']);
  });

  test('filter_i_adressen_gælder_fra_start', async () => {
    await aabn('/redaktion/person?q=carl&filter=privat', 'Personer · 1 af 3');
    expect(raekker()).toEqual(['-3']);
  });

  test('filter_udskifter_trin', async () => {
    await aabn('/redaktion/person', 'Personer · 3');
    const antal = window.history.length;
    fireEvent.click(screen.getByRole('button', { name: 'Privat' }));
    soeg('bent');
    await waitFor(() => expect(sti()).toBe('/redaktion/person?q=bent&filter=privat'));
    expect(window.history.length).toBe(antal);
  });

  test('raekkeklik_beholder_filter', async () => {
    await aabn('/redaktion/person?filter=privat', 'Personer · 2 af 3');
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    expect(sti()).toBe('/redaktion/person/-2?filter=privat');
    await screen.findByText('id -2');
    expect(raekker()).toEqual(expect.arrayContaining(['-2', '-3']));
    expect(raekker()).not.toContain('-1');
    expect((screen.getByRole('combobox', { name: 'Filter' }) as HTMLSelectElement).value).toBe('privat');
  });

  test('ingen_post_aabnes_af_sig_selv', async () => {
    await aabn('/redaktion/person', 'Personer · 3');
    expect(screen.queryByText(/^id -/)).toBeNull();
    expect(mocks.fetchPersonEvidence).not.toHaveBeenCalled();
  });

  test('adresse_med_id_som_foer', async () => {
    window.history.pushState(null, '', '/redaktion/person/-2');
    render(<Redaktion />);
    expect(await screen.findByText('id -2')).toBeTruthy();
    expect(sti()).toBe('/redaktion/person/-2');
  });

  test('linje_og_bogstav_bevaret', async () => {
    await aabn('/redaktion/person', 'Personer · 3');
    fireEvent.click(screen.getAllByText('R')[0]); // hoppet over listen; bogstavet står også som overskrift
    expect(sti()).toBe('/redaktion/person?bogstav=R');
    expect(raekker()).toEqual(['-1']);
  });
});

describe('søgning', () => {
  test('reventlov_finder_reventlow', async () => {
    await aabn('/redaktion/person', 'Personer · 3');
    soeg('reventlov');
    expect(raekker()).toEqual(['-1']);
  });
  test('navn_og_aarstal', async () => {
    await aabn('/redaktion/person', 'Personer · 3');
    soeg('eksempel 1701');
    expect(raekker()).toEqual(['-3']);
  });
  test('opret_bruger_soegefeltet', async () => {
    await aabn('/redaktion/estate', 'Godser · 2');
    soeg('Nyborg Eksempel');
    expect(screen.getByRole('button', { name: '+ Opret gods »Nyborg Eksempel«' })).toBeTruthy();
  });
});

describe('kolonner og mærker', () => {
  test('sted og ejere står i samme kolonne', async () => {
    await aabn('/redaktion/estate', 'Godser · 2');
    expect(await screen.findByText('Prøvesogn · 2 ejere')).toBeTruthy();
    expect(screen.getAllByText('Uden sted')).toHaveLength(2); // filteret og mærket på Prøveborg
  });
  test('et medlem får ingen opslag efter kolonnerne', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    await aabn('/redaktion/estate', 'Godser · 2');
    expect(mocks.hentKolonner).not.toHaveBeenCalled();
  });
  test('smal_liste_med_filter_efter_genindlaesning', async () => {
    window.history.pushState(null, '', '/redaktion/estate/-12?filter=uden-sted');
    render(<Redaktion />);
    await screen.findByRole('heading', { name: 'Godser · 1 af 2' });
    expect(raekker()).toEqual(['-12']);
    expect(mocks.hentKolonner).not.toHaveBeenCalled();
  });
  test('bifejl_viser_listen', async () => {
    mocks.hentKolonner.mockRejectedValue(new Error('opdigtet'));
    await aabn('/redaktion/estate', 'Godser · 2');
    expect(await screen.findByText(/en kolonne eller et mærke mangler/)).toBeTruthy();
    expect(raekker()).toEqual(['-11', '-12']);
  });
  test('et gods kan have fået sted på en anden side: listen hentes igen, når den åbnes efter en skrivning', async () => {
    window.history.pushState(null, '', '/redaktion/estate');
    render(<Redaktion />);
    await screen.findByRole('heading', { name: 'Godser · 2' });
    act(() => navigate('/redaktion/person/-1'));
    fireEvent.click(await screen.findByText('Markér'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalled());
    act(() => navigate('/redaktion/estate'));
    await waitFor(() => expect(mocks.fetchEntityRecords.mock.calls.filter((c) => c[0] === 'estate')).toHaveLength(2));
  });
});

describe('fra post til post', () => {
  const FILTER = '/redaktion/person?filter=privat';
  const linje = () => screen.queryByRole('navigation', { name: 'Listen' });
  const aabnFoerste = async () => {
    await aabn(FILTER, 'Personer · 2 af 3');
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await screen.findByText('id -2');
  };
  const naeste = () => fireEvent.click(screen.getByRole('button', { name: 'Næste' }));

  test('naeste_beholder_filter, og første og sidste kan ikke gå længere', async () => {
    await aabnFoerste();
    expect(linje()!.textContent).toContain('1 af 2');
    expect((screen.getByRole('button', { name: 'Forrige' }) as HTMLButtonElement).disabled).toBe(true);
    naeste();
    expect(sti()).toBe('/redaktion/person/-3?filter=privat');
    await screen.findByText('id -3');
    expect(linje()!.textContent).toContain('2 af 2');
    expect((screen.getByRole('button', { name: 'Næste' }) as HTMLButtonElement).disabled).toBe(true);
  });
  test('tilbageknap_foerer_til_listen, også efter »Næste«', async () => {
    await aabnFoerste();
    const antal = window.history.length;
    naeste();
    await screen.findByText('id -3');
    expect(window.history.length).toBe(antal);
    act(() => window.history.back());
    await waitFor(() => expect(sti()).toBe(FILTER));
    expect(linje()).toBeNull();
  });
  test('tilbage_giver_samme_filter_og_plads', async () => {
    await aabn(FILTER, 'Personer · 2 af 3');
    const boks = () => screen.getByRole('heading', { name: 'Personer · 2 af 3' }).closest('[data-scroll]')!;
    boks().scrollTop = 140;
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await screen.findByText('id -2');
    fireEvent.click(screen.getByRole('link', { name: 'Tilbage til listen' }));
    expect(sti()).toBe(FILTER);
    expect(boks().scrollTop).toBe(140);
  });
  test('direkte_link_uden_linje', async () => {
    window.history.pushState(null, '', '/redaktion/person/-2');
    render(<Redaktion />);
    await screen.findByText('id -2');
    expect(linje()).toBeNull();
  });
  test('uden_sessionstorage åbnes posten som før, blot uden linjen', async () => {
    const skriv = vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => { throw new Error('opdigtet'); });
    try { await aabnFoerste(); expect(linje()).toBeNull(); } finally { skriv.mockRestore(); }
  });
  test('samlet_bliver_samlet', async () => {
    await aabnFoerste();
    act(() => navigate('/redaktion/person/-2/samlet'));
    naeste();
    expect(sti()).toBe('/redaktion/person/-3/samlet?filter=privat');
  });
});

describe('arbejdskøerne', () => {
  const vis = (adresse: string) => { window.history.pushState(null, '', adresse); render(<Redaktion />); };

  test('mangler_og_alle: konflikter, der mangler afgørelse, er standard', async () => {
    vis('/redaktion/foraeldre-konflikter');
    expect(await screen.findByText('Person nr. 1')).toBeTruthy();
    expect(screen.queryByText('Person nr. 2')).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Alle (3)' }));
    expect(sti()).toBe('/redaktion/foraeldre-konflikter?filter=alle');
    expect(screen.getByText('Person nr. 2')).toBeTruthy();
  });
  test('maerke_foraeldre_ikke_afgjort', async () => {
    await aabn('/redaktion/person?filter=foraeldre-ikke-afgjort', 'Personer · 1 af 3');
    expect(raekker()).toEqual(['-1']);
  });
  test('bifejl_filter_ikke_tomt', async () => {
    mocks.fetchForaeldreKonflikter.mockRejectedValueOnce(new Error('opdigtet'));
    window.history.pushState(null, '', '/redaktion/person?filter=foraeldre-ikke-afgjort');
    render(<Redaktion />);
    expect(await screen.findByText(/Kunne ikke hentes\./)).toBeTruthy();
    expect(screen.queryByText('Ingen træffere')).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(await screen.findByRole('heading', { name: 'Personer · 1 af 3' })).toBeTruthy();
  });
  test('tal_falder_efter_afgoerelse: Overblik henter tallet igen', async () => {
    mocks.fetchForaeldreKonfliktAntal.mockResolvedValueOnce(7).mockResolvedValue(6);
    vis('/redaktion');
    const tal = async () => (await screen.findByRole('link', { name: 'Forældre, der ikke er afgjort' })).closest('li')!;
    await waitFor(async () => expect((await tal()).textContent).toContain('7'));
    act(() => navigate('/redaktion/person/-1'));
    fireEvent.click(await screen.findByText('Markér'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalled());
    act(() => navigate('/redaktion/overblik'));
    await waitFor(async () => expect((await tal()).textContent).toContain('6'));
  });
  test('media_filter_fra_adressen', async () => {
    vis('/redaktion/media?filter=papirkurv');
    fireEvent.click(await screen.findByRole('button', { name: /^Løse/ }));
    expect(sti()).toBe('/redaktion/media?filter=loese');
    fireEvent.click(screen.getByRole('button', { name: /^Alle/ }));
    expect(sti()).toBe('/redaktion/media');
  });
  test('kildepersona_filter_fra_adressen', async () => {
    vis('/redaktion/kildepersonaer?filter=unresolved');
    await waitFor(() => expect(mocks.queue).toHaveBeenLastCalledWith('unresolved', null, null, null));
    fireEvent.change(screen.getByLabelText('Status'), { target: { value: 'accepted' } });
    expect(sti()).toBe('/redaktion/kildepersonaer?filter=accepted');
    await waitFor(() => expect(mocks.queue).toHaveBeenLastCalledWith('accepted', null, null, null));
  });
  test('sted_fra_adressen', async () => {
    vis('/redaktion/steder/5');
    expect((await screen.findAllByText('Prøveby')).length).toBeGreaterThan(1); // rækken og stedets eget panel
  });
  test('ukendt_sted_siges', async () => {
    vis('/redaktion/steder/900999');
    expect(await screen.findByText('Stedet står ikke i arbejdslisten.')).toBeTruthy();
  });
  test('sted_soegning_viser_alle: også et sted, der har et punkt', async () => {
    vis('/redaktion/steder?q=Prøveby');
    expect(await screen.findByText('Prøveby')).toBeTruthy();
    expect(screen.queryByText('Eksempelby')).toBeNull();
  });
});

describe('kvalitetsarket', () => {
  test('kvalitetsark_gemt_men_person_aabnes', async () => {
    window.localStorage.setItem('redaktion.personVisning', 'kvalitetsark');
    window.history.pushState(null, '', '/redaktion/person/-2');
    render(<Redaktion />);
    expect(await screen.findByText('id -2')).toBeTruthy();
    expect(screen.queryByText('Personers OCR-kvalitetsark')).toBeNull();
  });
  test('kvalitetsark_valg_huskes', async () => {
    await aabn('/redaktion/person', 'Personer · 3');
    fireEvent.click(screen.getByRole('button', { name: 'Kvalitetsark' }));
    expect(await screen.findByText('Personers OCR-kvalitetsark')).toBeTruthy();
    expect(sti()).toBe('/redaktion/person?visning=kvalitetsark');
    act(() => navigate('/redaktion/person'));
    expect(screen.getByText('Personers OCR-kvalitetsark')).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Liste' }));
    expect(await screen.findByRole('heading', { name: 'Personer · 3' })).toBeTruthy();
  });
});

test('et medlem får listen, men ikke »+ Opret person«', async () => {
  mocks.currentSession.mockResolvedValue(session('medlem'));
  await aabn('/redaktion/person', 'Personer · 3');
  expect(screen.queryByRole('button', { name: '+ Opret person' })).toBeNull();
});

test('et medlem har ikke filteret »Forældre ikke afgjort«, og et link med det viser hele listen', async () => {
  mocks.currentSession.mockResolvedValue(session('medlem'));
  await aabn('/redaktion/person?filter=foraeldre-ikke-afgjort', 'Personer · 3');
  expect(screen.queryByRole('button', { name: 'Forældre ikke afgjort' })).toBeNull();
  expect(mocks.fetchForaeldreKonflikter).not.toHaveBeenCalled();
});
