// @vitest-environment jsdom
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeAll, beforeEach, describe, expect, test, vi } from 'vitest';
import { buildModel } from '@daa/core';
import { glemBrugeren } from '../test/kredsSvar';

const mocks = vi.hoisted(() => ({
  loadModel: vi.fn(),
  fetchPersonDetail: vi.fn(),
  fetchEstates: vi.fn(),
  fetchVaabenGrundlag: vi.fn(),
  fetchVaabenGalleri: vi.fn(),
  fetchAbout: vi.fn(),
  fetchEstateInfo: vi.fn(),
  fetchEstateOwners: vi.fn(),
  treeSearch: null as null | { linjeList: { linje: string; navn: string | null }[] },
  detailProps: null as null | { onVisPraesens?: () => void },
  signIn: vi.fn(),
  rpc: vi.fn(),
  onMidte: undefined as undefined | ((id: string) => void),
}));

const smal = vi.hoisted(() => ({ v: false }));
vi.mock('../useSmalSkaerm', () => ({ useSmalSkaerm: () => smal.v }));
vi.mock('../router', () => ({
  navigate: vi.fn(),
  usePath: () => window.location.pathname,
  // Stabilt objekt for samme adresse, som den rigtige router (ellers kører [loc]-effekter ved hver render).
  useLocation: () => {
    const c = locCache;
    if (c.v && c.v.path === window.location.pathname && c.v.search === window.location.search) return c.v;
    c.v = { path: window.location.pathname, search: window.location.search };
    return c.v;
  },
}));
const locCache = vi.hoisted(() => ({ v: null as { path: string; search: string } | null }));
const tabelfejl = vi.hoisted(() => ({ navn: null as string | null }));
vi.mock('../supabase', async () => ({ supabase: (await import('../test/kredsSvar')).klientMed(mocks.rpc, (t) => t === tabelfejl.navn) }));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/public', async (importOriginal) => ({
  ...await importOriginal<typeof import('../data/public')>(),
  fetchPersonDetail: mocks.fetchPersonDetail,
  fetchEstates: mocks.fetchEstates,
  fetchVaabenGrundlag: mocks.fetchVaabenGrundlag,
  fetchVaabenGalleri: mocks.fetchVaabenGalleri,
  fetchAbout: mocks.fetchAbout,
  fetchEstateInfo: mocks.fetchEstateInfo,
  fetchEstateOwners: mocks.fetchEstateOwners,
}));
vi.mock('../data/auth', () => ({
  currentSession: () => Promise.resolve(null),
  signIn: mocks.signIn, onAuthChange: () => () => {},
  loginFejlTekst: () => 'Login lykkedes ikke.',
  signOut: vi.fn(),
}));
vi.mock('../data/bookmarks', () => ({
  useBookmarks: () => ({
    canSave: false,
    ready: true,
    hydrationVersion: 1,
    ids: new Set<string>(), viste: new Set<string>(),
    has: () => false,
    toggle: vi.fn(),
  }),
}));
vi.mock('../components/TreeView', () => ({
  TreeView: ({ search, focusId, onMidte }: { search: { linjeList: { linje: string; navn: string | null }[] }; focusId: string | null; onMidte?: (id: string) => void }) => {
    mocks.treeSearch = search;
    mocks.onMidte = onMidte;
    return <div data-fokus={focusId ?? ''}>Stamtræ</div>;
  },
}));
vi.mock('../components/PersonSide', () => ({
  PersonSide: (props: { focusId: string; detail: { bio: string } | null }) => <main>Personside {props.focusId}: {props.detail ? props.detail.bio : 'henter'}</main>,
}));
vi.mock('../components/DetailPanel', () => ({
  DetailPanel: (props: { detail: { bio: string } | null; onVisPraesens?: () => void }) => {
    mocks.detailProps = props;
    return <aside>{props.detail ? `Biografi: ${props.detail.bio}` : 'Henter biografi'}</aside>;
  },
}));

import Folgesvend from '../Folgesvend';
import { hentAlleSider } from '../test/hentSider';
import { navigate } from '../router';
import { kredsRpc, personRaekke, raekker } from '../test/kredsSvar';
import { vogtTilbagefald } from '../test/ingenTilbagefald';

beforeAll(hentAlleSider);
vogtTilbagefald();
beforeEach(() => {
  vi.clearAllMocks();
  // Gæstens personside bruger personens kreds (#622 trin 4), beregnet af de samme personer som modellen.
  mocks.rpc.mockImplementation(kredsRpc(raekker({ personer: [personRaekke({ id: '1', visning_navn: 'Testperson', visning_doed: '1900' })] })));
  // Panelet i stamtræet (personsiden har egne tests nedenfor).
  window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=1');
  const base = buildModel({
    persons: [{ id: '1', name: 'Testperson', born: null, died: 1900, years: '', title: '', bio: '', privat: false }],
    unions: [],
    parentChild: [],
  });
  mocks.loadModel.mockResolvedValue({ ...base, loadGeo: () => new Promise(() => {}) });
  mocks.fetchEstates.mockResolvedValue({ estates: [], sammenlagt: new Map(), hoererUnder: [], ikkeGods: [] });
  mocks.fetchVaabenGrundlag.mockResolvedValue({ vaaben: [], koblinger: [], medierPrVaaben: {}, linjer: [], slaegtIdBySlug: {} });
  mocks.fetchVaabenGalleri.mockResolvedValue([]);
  mocks.fetchAbout.mockResolvedValue({ rows: [], lineageRows: [] });
  mocks.fetchEstateInfo.mockResolvedValue({ narrativ: '', sted: '', media: [] });
  mocks.fetchEstateOwners.mockResolvedValue([]);
});

test('Om slægten: kendes slægtens id hverken fra listen eller modellen, vises en fejl og ingen andre slægters tekst', async () => {
  window.history.replaceState({}, '', '/slaegt/reventlow');
  mocks.fetchAbout.mockResolvedValue({
    rows: [{ id: 1, subjekt_type: 'slaegt', subjekt_id: 2, source_id: null, tekst: 'Opdigtet indledning for en anden slægt.', source: null }], lineageRows: [],
  });
  tabelfejl.navn = 'slaegt';
  try {
    glemBrugeren();
    render(<Folgesvend />);
    expect(await screen.findByRole('button', { name: 'Prøv igen' })).toBeTruthy();
    expect(document.body.textContent).not.toContain('Opdigtet indledning');
  } finally { tabelfejl.navn = null; glemBrugeren(); }
});

test('Våben kan åbnes direkte, mens fællesgrundlaget stadig hentes', async () => {
  window.history.replaceState({}, '', '/slaegt/reventlow/vaaben');
  const tomt = { vaaben: [], koblinger: [], medierPrVaaben: {}, linjer: [], slaegtIdBySlug: {} };
  let aflever!: (data: typeof tomt) => void;
  mocks.fetchVaabenGrundlag.mockImplementationOnce(() => new Promise((resolve) => { aflever = resolve; }));

  render(<Folgesvend />);
  expect(screen.getByText('Henter…', { exact: true })).toBeTruthy();
  expect(mocks.fetchVaabenGalleri).not.toHaveBeenCalled();
  await act(async () => aflever(tomt));

  expect(await screen.findByText('våbenskjold')).toBeTruthy();
  expect(mocks.fetchVaabenGrundlag).toHaveBeenCalledTimes(1);
  expect(mocks.fetchVaabenGalleri).toHaveBeenCalledTimes(1);
});

test('viser personens biografi-fejl eksplicit i stedet for en gyldig tom detalje', async () => {
  mocks.fetchPersonDetail.mockRejectedValue(new Error('PUBLIC_BIO_SOURCE_V2_UNAVAILABLE'));

  render(<Folgesvend />);

  // Forspringet fra før modellen kan nå at fejle først; så prøver siden selv én gang til.
  const alert = await screen.findByRole('alert');
  expect(mocks.fetchPersonDetail.mock.calls.length).toBeLessThanOrEqual(2);
  expect(alert.textContent).toContain('Kunne ikke hente personens biografi');
  // Fejlkoden er til udvikleren (konsollen), ikke til læseren.
  expect(alert.textContent).not.toContain('PUBLIC_BIO_SOURCE_V2_UNAVAILABLE');
  expect(screen.queryByText('Biografi: ')).toBeNull();

  // »Prøv igen« henter detaljen på ny.
  const kald = mocks.fetchPersonDetail.mock.calls.length;
  mocks.fetchPersonDetail.mockResolvedValue({ bio: 'Hentet', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
  await screen.findByText('Biografi: Hentet');
  expect(mocks.fetchPersonDetail.mock.calls.length).toBeGreaterThan(kald);
});

test('søgefladens linjechips får aldrig tekniske linjenøgler (legacy-source:)', async () => {
  mocks.fetchPersonDetail.mockResolvedValue({ bio: '', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  const base = buildModel({
    persons: [{ id: '1', name: 'Testperson', born: null, died: 1900, years: '', title: '', bio: '', privat: false }],
    unions: [],
    parentChild: [],
  });
  mocks.loadModel.mockResolvedValue({
    ...base,
    lineage: {
      byPerson: { '1': ['legacy-source:3:II', 'slaegt:1:lineage:5:scheme:canonical'] },
      navn: { 'slaegt:1:lineage:5:scheme:canonical': 'V. Linje' },
      list: [
        { linje: 'legacy-source:3:II', count: 1, headId: '1', navn: null },
        { linje: 'slaegt:1:lineage:5:scheme:canonical', count: 1, headId: '1', navn: 'V. Linje' },
      ],
    },
    loadGeo: () => new Promise(() => {}),
  });

  render(<Folgesvend />);

  await waitFor(() => expect(mocks.treeSearch?.linjeList.length).toBeGreaterThan(0));
  expect(mocks.treeSearch!.linjeList.map((l) => l.linje)).toEqual(['slaegt:1:lineage:5:scheme:canonical']);
});

test('søgesidens linjeknapper viser kun navngivne linjer, aldrig tekniske nøgler', async () => {
  window.history.replaceState({}, '', '/soeg?q=Test');
  const base = buildModel({ persons: [{ id: '1', name: 'Testperson', born: null, died: 1900, years: '', title: '', bio: '', privat: false }], unions: [], parentChild: [] });
  mocks.loadModel.mockResolvedValue({
    ...base,
    lineage: {
      byPerson: { '1': ['legacy-source:3:II', 'slaegt:1:lineage:5:scheme:canonical'] },
      navn: { 'slaegt:1:lineage:5:scheme:canonical': 'V. Linje' },
      list: [
        { linje: 'legacy-source:3:II', count: 1, headId: '1', navn: null },
        { linje: 'slaegt:1:lineage:5:scheme:canonical', count: 1, headId: '1', navn: 'V. Linje' },
      ],
    },
    loadGeo: () => new Promise(() => {}),
  });
  render(<Folgesvend />);
  const gruppe = (await screen.findByText('Slægt og linje')).closest('fieldset')!;
  const knapper = [...gruppe.querySelectorAll('button')].map((b) => b.textContent);
  expect(knapper).toEqual(['Hele slægten', 'V. Linje']);
  expect(gruppe.textContent).not.toContain('legacy-source');
});

test('anonym læser får ingen indgang til præsenslisten fra personpanelet', async () => {
  mocks.fetchPersonDetail.mockResolvedValue({ bio: '', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  render(<Folgesvend />);
  await screen.findByText(/^Biografi:/);
  expect(mocks.detailProps?.onVisPraesens).toBeUndefined();
});

test('modellen hentes igen efter login, så RLS-beskyttede personer kommer med', async () => {
  mocks.fetchPersonDetail.mockResolvedValue({ bio: '', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  mocks.signIn.mockResolvedValue({ email: 'red@example.test', role: 'redaktion', userId: 'u1' });
  render(<Folgesvend />);
  await screen.findByText(/^Biografi:/);
  expect(mocks.loadModel).toHaveBeenCalledTimes(1);
  fireEvent.click(screen.getByRole('button', { name: 'Log ind' })); // sidehovedets knap
  fireEvent.change(screen.getByLabelText('E-mail'), { target: { value: 'red@example.test' } });
  fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'hemmeligt' } });
  fireEvent.submit(screen.getByRole('dialog'));
  await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(2));
});

test('gammel sti (/arms) erstattes med den nye, og history.state bevares', async () => {
  window.history.replaceState({ prevFocusId: '9' }, '', '/arms');
  mocks.fetchPersonDetail.mockResolvedValue({ bio: '', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  render(<Folgesvend />);
  await waitFor(() => expect(navigate).toHaveBeenCalledWith('/slaegt/reventlow/vaaben', { replace: true, state: expect.objectContaining({ prevFocusId: '9' }) }));
});

test('/slaegtskab?a=<alias> erstattes med det kanoniske id; et ukendt id bliver stående', async () => {
  window.history.replaceState({}, '', '/slaegtskab?a=7&b=999');
  const base = buildModel({ persons: [{ id: '1', name: 'Testperson', born: null, died: 1900, years: '', title: '', bio: '', privat: false }], unions: [], parentChild: [] });
  mocks.loadModel.mockResolvedValue({ ...base, canonicalIdById: { '7': '1' }, loadGeo: () => new Promise(() => {}) });
  render(<Folgesvend />);
  await waitFor(() => expect(navigate).toHaveBeenCalledWith('/slaegtskab?a=1&b=999', expect.objectContaining({ replace: true })));
});

test('/besiddelse/<id>: en fejlet ejer-hentning er en fejl med »Prøv igen«; et ukendt id bliver stående og siges', async () => {
  mocks.fetchEstates.mockResolvedValue({ estates: [{ id: '1', navn: 'Wittenberg', slags: 'gods', ownerCount: 1 }], sammenlagt: new Map(), hoererUnder: [], ikkeGods: [] });
  mocks.fetchEstateOwners.mockRejectedValue(new Error('netværk'));
  window.history.replaceState({}, '', '/besiddelse/1');
  const { unmount } = render(<Folgesvend />);
  expect((await screen.findByRole('alert')).textContent).toContain('Ejerrækken kunne ikke hentes');
  mocks.fetchEstateOwners.mockResolvedValue([{ personId: '1', periode: '(1606-†)' }]);
  fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
  expect((await screen.findByRole('link', { name: 'Testperson' })).getAttribute('href')).toBe('/person/1');
  expect(screen.getByText('1606-†')).toBeTruthy();
  unmount();
  vi.mocked(navigate).mockClear();
  window.history.replaceState({}, '', '/besiddelse/99999');
  render(<Folgesvend />);
  expect(await screen.findByRole('heading', { name: 'Besiddelsen findes ikke her' })).toBeTruthy();
  expect(navigate).not.toHaveBeenCalledWith('/slaegt/reventlow/besiddelser', expect.anything());
});

test('stamtræet med ?fokus=<id> åbner personpanelet', async () => {
  window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=1');
  mocks.fetchPersonDetail.mockResolvedValue({ bio: 'Fra fokus', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  render(<Folgesvend />);
  await screen.findByText('Biografi: Fra fokus');
  expect(mocks.fetchPersonDetail.mock.calls[0][0]).toBe('1');
});

test('slægtsbjælken vises under /slaegt/<slug>, ikke på /person/<id>', async () => {
  mocks.fetchPersonDetail.mockResolvedValue({ bio: 'x', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=1');
  const { unmount } = render(<Folgesvend />);
  expect(await screen.findByRole('navigation', { name: 'Slægten Reventlow' })).toBeTruthy();
  unmount();
  window.history.replaceState({}, '', '/person/1');
  render(<Folgesvend />);
  await screen.findByText('Personside 1: x');
  expect(screen.queryByRole('navigation', { name: 'Slægten Reventlow' })).toBeNull();
});

test('/soeg?q= viser resultater, og søgeordet skrives i adressen med replace', async () => {
  window.history.replaceState({}, '', '/soeg?q=Test');
  render(<Folgesvend />);
  // Søgeordet er fremhævet i navnet (<mark>), så navnet findes som linkets navn.
  expect((await screen.findByRole('link', { name: /Testperson/ })).getAttribute('href')).toBe('/person/1');
  const felt = screen.getByLabelText('Søgeord') as HTMLInputElement;
  expect(felt.value).toBe('Test');
  fireEvent.change(felt, { target: { value: 'Testp' } });
  expect(navigate).toHaveBeenCalledWith('/soeg?q=Testp', expect.objectContaining({ replace: true }));
  expect(screen.queryByRole('navigation', { name: 'Slægten Reventlow' })).toBeNull(); // over slægterne
});

test('/person/<id> er personsiden, ikke træet', async () => {
  window.history.replaceState({}, '', '/person/1');
  mocks.fetchPersonDetail.mockResolvedValue({ bio: 'Om testpersonen', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  render(<Folgesvend />);
  expect(await screen.findByText('Personside 1: Om testpersonen')).toBeTruthy();
  expect(screen.queryByText('Stamtræ', { selector: 'main *' })).toBeNull(); // TreeView-mocken vises ikke
});

test('ukendt person siger det neutralt, ikke træet', async () => {
  window.history.replaceState({}, '', '/person/999');
  render(<Folgesvend />);
  expect(await screen.findByText('Personen kan ikke vises')).toBeTruthy();
  expect(screen.getByText(/vises kun for indloggede/)).toBeTruthy();
});

test('kan slægtslisten ikke hentes, kan »Skift slægt« stadig åbnes, prøves igen og lukkes med Esc', async () => {
  tabelfejl.navn = 'slaegt';
  glemBrugeren();
  try {
    window.history.replaceState({}, '', '/slaegt/reventlow');
    render(<Folgesvend />);
    const knap = await screen.findByRole('button', { name: 'Skift slægt' });
    fireEvent.click(knap);
    const panel = document.getElementById('slaegter-menu')!;
    expect(within(panel).getAllByRole('link', { name: 'Reventlow' }).length).toBeGreaterThan(0);
    expect(await within(panel).findByText('De øvrige slægter kunne ikke hentes.')).toBeTruthy();
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(document.activeElement).toBe(knap);
    fireEvent.click(knap);
    tabelfejl.navn = null;
    const igen = document.getElementById('slaegter-menu')!; // panelet tegnes forfra, når det åbnes
    fireEvent.click(await within(igen).findByRole('button', { name: /Prøv igen/ }));
    await waitFor(() => expect(screen.queryByText('De øvrige slægter kunne ikke hentes.')).toBeNull());
  } finally { tabelfejl.navn = null; }
});

test('Esc giver fokus til noget, der stadig findes: »Skift slægt« på telefonen, skift til bred skærm, Esc → siden', async () => {
  smal.v = true;
  try {
    window.history.replaceState({}, '', '/slaegt/reventlow');
    const { rerender } = render(<Folgesvend />);
    fireEvent.click(await screen.findByRole('button', { name: 'Skift slægt' }));
    expect(screen.getByLabelText('Find slægt')).toBeTruthy();
    smal.v = false;
    rerender(<Folgesvend />);
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByLabelText('Find slægt')).toBeNull();
    expect(document.activeElement).toBe(screen.getByRole('main'));
  } finally { smal.v = false; }
});

test('»Skift slægt« i slægtsbjælken får fokus tilbage, når vælgeren lukkes med Esc', async () => {
  window.history.replaceState({}, '', '/slaegt/reventlow');
  render(<Folgesvend />);
  const skift = await screen.findByRole('button', { name: 'Skift slægt' });
  fireEvent.click(skift);
  expect(screen.getByLabelText('Find slægt')).toBeTruthy();
  fireEvent.keyDown(document, { key: 'Escape' });
  expect(document.activeElement).toBe(skift);
});

test('fanens titel bærer personens navn på personsiden', async () => {
  mocks.fetchPersonDetail.mockResolvedValue({ bio: '', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  window.history.replaceState({}, '', '/person/1');
  render(<Folgesvend />);
  await waitFor(() => expect(document.title).toBe('Testperson · Danmarks Adels Aarbog'));
});

test('forlades læsersiden (fx til /redaktion, som ikke sætter titel), viser fanen kun værkets navn (#356)', async () => {
  mocks.fetchPersonDetail.mockResolvedValue({ bio: '', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  window.history.replaceState({}, '', '/person/1');
  const { unmount } = render(<Folgesvend />);
  await waitFor(() => expect(document.title).toBe('Testperson · Danmarks Adels Aarbog'));
  unmount();
  expect(document.title).toBe('Danmarks Adels Aarbog');
});

test('fejler en ny hentning (fx efter login/logout), viser fanen kun værkets navn — ikke navnet fra den gamle model', async () => {
  // Den gamle model beholdes ved fejl (Folgesvend loadData), så titlen må ikke bygges af den, mens fejlskærmen vises.
  mocks.fetchPersonDetail.mockResolvedValue({ bio: '', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
  mocks.signIn.mockResolvedValue({ email: 'red@example.test', role: 'redaktion', userId: 'u1' });
  window.history.replaceState({}, '', '/person/1');
  render(<Folgesvend />);
  await waitFor(() => expect(document.title).toBe('Testperson · Danmarks Adels Aarbog'));
  mocks.loadModel.mockRejectedValue(new Error('netværk'));
  fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
  fireEvent.change(screen.getByLabelText('E-mail'), { target: { value: 'red@example.test' } });
  fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'hemmeligt' } });
  fireEvent.submit(screen.getByRole('dialog'));
  await waitFor(() => expect(mocks.loadModel).toHaveBeenCalledTimes(1)); // gæstens personside hentede ikke modellen
  await waitFor(() => expect(document.title).toBe('Danmarks Adels Aarbog'));
});

// ── Stamtræets fokus (plan 2026-11-29-stamtrae-fokus, Task 4) ──────────────────────────────────────────────────────
describe('stamtræets fokus', () => {
  // 1 → 2 → 3, 2 → 4: det gamle gæt (»flest børn med forælder«) var 2; slægtens stamfader er 1.
  const P = (id: string) => ({ id, name: `Person ${id}`, born: null, died: 1900, years: '', title: '', bio: '', privat: false });
  const fire = (canon: Record<string, string> = {}) => ({
    ...buildModel({
      persons: ['1', '2', '3', '4'].map(P),
      unions: [{ id: 'u1', p1: '1', p2: null, p2_name: null, year: null }, { id: 'u2', p1: '2', p2: null, p2_name: null, year: null }],
      parentChild: [{ child: '2', parent: '1', union: 'u1' }, { child: '3', parent: '2', union: 'u2' }, { child: '4', parent: '2', union: 'u2' }],
    }),
    canonicalIdById: canon,
    loadGeo: () => new Promise(() => {}),
  });
  const traeFokus = (c: HTMLElement) => c.querySelector('[data-fokus]')?.getAttribute('data-fokus');
  beforeEach(() => {
    window.localStorage.clear();
    mocks.fetchPersonDetail.mockResolvedValue({ bio: 'B', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput: null });
    mocks.loadModel.mockResolvedValue(fire());
    mocks.rpc.mockImplementation(kredsRpc(raekker({
      personer: ['1', '2', '3', '4'].map((id) => personRaekke({ id, visning_doed: '1900' })),
      familiemedlemmer: [['1', '1', 'partner'], ['1', '2', 'barn'], ['2', '2', 'partner'], ['2', '3', 'barn'], ['2', '4', 'barn']]
        .map(([family_id, person_id, rolle]) => ({ family_id, person_id, rolle, ordinal: 1, konfidens: 'sikker' })),
    })));
  });

  test('menuens stamtræ uden valgt person spørger, hvem man vil begynde med, og går ikke til stamfaderen', async () => {
    window.history.replaceState({}, '', '/stamtrae');
    const { container } = render(<Folgesvend />);
    expect(await screen.findByRole('heading', { name: 'Hvem vil du begynde med?' })).toBeTruthy();
    expect(traeFokus(container)).toBeUndefined();
    const menu = screen.getByRole('navigation', { name: 'Hovedmenu' });
    expect(within(menu).getByRole('link', { name: 'Stamtræ' }).getAttribute('aria-current')).toBe('page');
    expect(screen.queryByRole('navigation', { name: 'Slægten Reventlow' })).toBeNull();
  });

  test('menuens stamtræ begynder med »mig« og bliver på tværs af slægterne, når detaljen lukkes', async () => {
    window.localStorage.setItem('daa_me_id', '4');
    window.history.replaceState({}, '', '/stamtrae');
    const { container } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('4'));
    expect(screen.queryByRole('heading', { name: 'Hvem vil du begynde med?' })).toBeNull();
  });

  test('personsiden flytter ikke stamtræets fokus', async () => {
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=3');
    const { container, rerender } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('3'));
    window.history.replaceState({}, '', '/person/4');
    rerender(<Folgesvend />);
    await screen.findByText(/Personside 4/);
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae');
    rerender(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('3'));
  });

  test('kold start uden noget gemt: mig, ellers slægtens stamfader', async () => {
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae');
    const r1 = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(r1.container)).toBe('1'));
    r1.unmount();
    window.localStorage.clear();
    window.localStorage.setItem('daa_me_id', '4');
    const r2 = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(r2.container)).toBe('4'));
  });

  test('startkædens nødløsning overskriver ikke det gemte fokus (#532)', async () => {
    // Fx en levende person, der er skjult efter log-ud: træet starter på stamfaderen, men personen huskes til næste login.
    window.localStorage.setItem('daa_trae_fokus', 'skjult');
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae');
    const { container } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('1'));
    expect(window.localStorage.getItem('daa_trae_fokus')).toBe('skjult');
  });

  test('ukendt id i adressen overskriver heller ikke det gemte fokus (#532)', async () => {
    window.localStorage.setItem('daa_trae_fokus', 'skjult');
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=999');
    const { container } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('1'));
    expect(window.localStorage.getItem('daa_trae_fokus')).toBe('skjult');
  });

  test('fokus i adressen vinder over det gemte', async () => {
    window.localStorage.setItem('daa_trae_fokus', '4');
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=3');
    const { container } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('3'));
  });

  test('ukendt id i adressen: startkæden (ikke det gamle gæt) og adressen uden fokus', async () => {
    window.localStorage.setItem('daa_trae_fokus', '4');
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=999');
    const { container } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('4'));
    expect(navigate).toHaveBeenCalledWith('/slaegt/reventlow/stamtrae', { replace: true });
  });

  test('gemt alias-id giver kanonisk fokus', async () => {
    mocks.loadModel.mockResolvedValue(fire({ a4: '4' }));
    window.localStorage.setItem('daa_trae_fokus', 'a4');
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae');
    const { container } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('4'));
  });

  test('»Skift« til en anden person bliver i stamtræet (push til træet), åbner ikke personsiden', async () => {
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=3');
    const { container } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('3'));
    vi.mocked(navigate).mockClear();
    mocks.onMidte!('4');
    expect(navigate).toHaveBeenCalledWith('/slaegt/reventlow/stamtrae?fokus=4', expect.anything());
    expect(navigate).not.toHaveBeenCalledWith('/person/4', expect.anything());
  });

  test('»Skift«/»Centrér« til personen, der allerede er i fokus, giver ingen ny historikpost, men noteres (#532)', async () => {
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=3');
    const { container } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('3'));
    vi.mocked(navigate).mockClear();
    act(() => { mocks.onMidte!('3'); });
    // Kun replace (ingen ny historikpost); »Tilbage til …« (prevFocusId) bevares i tilstanden.
    expect(navigate).toHaveBeenCalledTimes(1);
    expect(navigate).toHaveBeenCalledWith('/slaegt/reventlow/stamtrae?fokus=3', expect.objectContaining({ replace: true }));
    expect(traeFokus(container)).toBe('3');
    expect(JSON.parse(window.localStorage.getItem('daa_senest_set') ?? '[]')).toContain('3');
  });

  test('kold start uden ?fokus=: »Skift« til startpersonen giver adressen fokus uden ny historikpost (#532)', async () => {
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae');
    const { container } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('1'));
    vi.mocked(navigate).mockClear();
    act(() => { mocks.onMidte!('1'); });
    expect(navigate).toHaveBeenCalledTimes(1);
    expect(navigate).toHaveBeenCalledWith('/slaegt/reventlow/stamtrae?fokus=1', expect.objectContaining({ replace: true }));
  });

  test('fokus i adressen alene (fx søskendepilene) noteres ikke i »Senest set«', async () => {
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=3');
    const { container, rerender } = render(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('3'));
    window.history.replaceState({}, '', '/slaegt/reventlow/stamtrae?fokus=4');
    rerender(<Folgesvend />);
    await waitFor(() => expect(traeFokus(container)).toBe('4'));
    expect(JSON.parse(window.localStorage.getItem('daa_senest_set') ?? '[]')).toEqual([]);
  });

  test('en vist personside noteres i »Senest set«', async () => {
    window.history.replaceState({}, '', '/person/4');
    render(<Folgesvend />);
    await screen.findByText(/Personside 4/);
    await waitFor(() => expect(JSON.parse(window.localStorage.getItem('daa_senest_set') ?? '[]')).toContain('4'));
  });
});

test('/besiddelse/<sammenlagt id> omdirigeres med replace til det gods, det blev lagt ind i (#471)', async () => {
  mocks.fetchEstates.mockResolvedValue({
    estates: [{ id: '5', navn: 'Christianssæde', slags: 'grevskab', ownerCount: 0 }],
    sammenlagt: new Map([['405', '5']]), hoererUnder: [], ikkeGods: [],
  });
  window.history.replaceState({}, '', '/besiddelse/405');
  render(<Folgesvend />);
  await waitFor(() => expect(navigate).toHaveBeenCalledWith('/besiddelse/5', expect.objectContaining({ replace: true })));
});

test('cyklus i sammenlagt (a→b, b→a) giver ingen omdirigerings-pingpong (#471)', async () => {
  mocks.fetchEstates.mockResolvedValue({ estates: [], sammenlagt: new Map([['1', '2'], ['2', '1']]), hoererUnder: [], ikkeGods: [] });
  window.history.replaceState({}, '', '/besiddelse/1');
  render(<Folgesvend />);
  await waitFor(() => expect(mocks.fetchEstates).toHaveBeenCalled());
  await new Promise((r) => setTimeout(r, 100));
  expect(navigate).not.toHaveBeenCalledWith(expect.stringMatching(/^\/besiddelse\/\d+$/), expect.objectContaining({ replace: true }));
});

test('/besiddelse/<id> på en række markeret »ikke et gods« vises med artsetiketten, ikke som »findes ikke« (#471)', async () => {
  mocks.fetchEstates.mockResolvedValue({
    estates: [{ id: '5', navn: 'Christianssæde', slags: 'grevskab', ownerCount: 0 }],
    sammenlagt: new Map(), hoererUnder: [],
    ikkeGods: [{ id: '9', navn: 'Forlening af Preetz Kloster (1399)', slags: 'ikke_gods', ownerCount: 0 }],
  });
  window.history.replaceState({}, '', '/besiddelse/9');
  render(<Folgesvend />);
  expect(await screen.findByRole('heading', { name: 'Forlening af Preetz Kloster (1399)' })).toBeTruthy();
  expect(screen.getByText('Ikke et gods')).toBeTruthy();
  expect(screen.queryByRole('heading', { name: 'Besiddelsen findes ikke her' })).toBeNull();
});

describe('ukendt adresse henter ingen data (#462)', () => {
  const hentere = () => [mocks.loadModel, mocks.fetchPersonDetail, mocks.fetchEstates, mocks.fetchVaabenGrundlag,
    mocks.fetchVaabenGalleri, mocks.fetchAbout, mocks.fetchEstateInfo, mocks.fetchEstateOwners];
  const vent = () => act(async () => { await new Promise((r) => setTimeout(r, 20)); });
  // Som browserens tilbage/frem: adressen skifter uden et klik i appen.
  const gaaTil = async (rerender: (ui: JSX.Element) => void, sti: string) => {
    window.history.replaceState({}, '', sti);
    rerender(<Folgesvend />);
    await vent();
  };

  test('»findes ikke« uden kald; derefter hentes modellen præcis én gang og genbruges', async () => {
    window.history.replaceState({}, '', '/x/y/z');
    const { rerender } = render(<Folgesvend />);
    await vent();
    expect(screen.getByRole('heading', { name: 'Siden findes ikke' })).toBeTruthy();
    expect(screen.getByText('Linket peger på en side, der ikke findes her.')).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Til forsiden' }).getAttribute('href')).toBe('/');
    expect(document.title).toBe('Siden findes ikke · Danmarks Adels Aarbog');
    for (const h of hentere()) expect(h).not.toHaveBeenCalled();

    await gaaTil(rerender, '/');
    expect(screen.queryByRole('heading', { name: 'Siden findes ikke' })).toBeNull();
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);

    await gaaTil(rerender, '/findes-ikke');
    expect(screen.getByRole('heading', { name: 'Siden findes ikke' })).toBeTruthy();
    await gaaTil(rerender, '/');
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
  });

  test('ekstra led efter en person: »findes ikke« uden kald', async () => {
    window.history.replaceState({}, '', '/person/1/x');
    render(<Folgesvend />);
    await vent();
    expect(screen.getByRole('heading', { name: 'Siden findes ikke' })).toBeTruthy();
    for (const h of hentere()) expect(h).not.toHaveBeenCalled();
  });

  test.each(['/person/abc', '/besiddelse/abc'])('id, der ikke er et tal (%s): »findes ikke« uden kald', async (sti) => {
    window.history.replaceState({}, '', sti);
    render(<Folgesvend />);
    await vent();
    expect(screen.getByRole('heading', { name: 'Siden findes ikke' })).toBeTruthy();
    for (const h of hentere()) expect(h).not.toHaveBeenCalled();
  });

  test('ukendt slægt beholder sin tekst og henter heller intet', async () => {
    window.history.replaceState({}, '', '/slaegt/findes-ikke');
    render(<Folgesvend />);
    await vent();
    expect(screen.getByRole('heading', { name: 'Slægten findes ikke her' })).toBeTruthy();
    for (const h of hentere()) expect(h).not.toHaveBeenCalled();
  });

  test('»Til forsiden« henter modellen', async () => {
    window.history.replaceState({}, '', '/findes-ikke');
    vi.mocked(navigate).mockImplementationOnce((sti) => window.history.replaceState({}, '', sti));
    const { rerender } = render(<Folgesvend />);
    await vent();
    fireEvent.click(screen.getByRole('link', { name: 'Til forsiden' }));
    rerender(<Folgesvend />);
    await vent();
    expect(mocks.loadModel).toHaveBeenCalledTimes(1);
    expect(screen.queryByRole('heading', { name: 'Siden findes ikke' })).toBeNull();
  });

  test('fra ukendt adresse til en besiddelse: besiddelsen, ikke listen, mens modellen hentes', async () => {
    mocks.loadModel.mockReturnValue(new Promise(() => {}));
    window.history.replaceState({}, '', '/findes-ikke');
    const { rerender } = render(<Folgesvend />);
    await vent();
    await gaaTil(rerender, '/besiddelse/7');
    expect(mocks.fetchEstateInfo).toHaveBeenCalledWith('7');
  });
});
