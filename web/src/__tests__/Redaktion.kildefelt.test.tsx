// @vitest-environment jsdom
// #389: Redaktions fire kildefelter (tilføj oplysning, ny oplysning, ret oplysning, »forældre ukendt«) bruger KildeFelt —
// bog, trykt side, »bogens ord / min vurdering« og note. Formularerne venter på run(), og en KILDE_-fejl fra databasen
// står ved feltet, mens indtastningen bevares. Eksempeldata er opdigtede (negative id'er).
import { saet } from '../test/historikFixtur';
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import { GemtUdenSvarFejl } from '../data/handling';
import type { RedSession } from '../data/auth';
import { navigate } from '../router';
import type { FeltEvidens, Oplysning, SourceRow } from '../data/redaktionRead';
import { buildRpcCall, planCall, type Change } from '../data/redaktionWrite';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(),
  fetchRedaktionPersoner: vi.fn(),
  fetchSources: vi.fn(),
  fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(),
  fetchStoriesForPerson: vi.fn(),
  fetchNarrativer: vi.fn(),
  fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(),
  fetchSammeSomLinks: vi.fn(),
  fetchRedPersonMedia: vi.fn(),
  fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(),
  fetchBarnFamilie: vi.fn(),
  loadModel: vi.fn(),
  submitChange: vi.fn(),
  hentHistorik: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({
  currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn(),
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner,
  fetchSources: mocks.fetchSources,
  fetchPersonEvidence: mocks.fetchPersonEvidence,
  fetchHaendelserForPerson: mocks.fetchHaendelserForPerson,
  fetchStoriesForPerson: mocks.fetchStoriesForPerson,
  fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: mocks.fetchPersonFamilie,
  fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchSammeSomLinks: mocks.fetchSammeSomLinks,
  fetchRedPersonMedia: mocks.fetchRedPersonMedia,
  fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering,
  fetchForaeldreSlot: mocks.fetchForaeldreSlot,
  fetchBarnFamilie: mocks.fetchBarnFamilie,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()),
  hentHistorik: mocks.hentHistorik,
}));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';

const BOG = -38901;
const SOURCES: SourceRow[] = [
  { id: BOG, titel: 'Danmarks Adels Aarbog', udgave: 'DAA 1939', slags: 'DAA-udgave', aar: 1939 },
  { id: -38902, titel: 'Opdigtet kirkebog', udgave: null, slags: 'kirkebog', aar: null },
];
const PROEVE = 'Siden er ikke kontrolleret i øvetilstand';
const ADVARSEL = 'Den gemte side (PDF 544) kunne ikke omregnes. Skriv den trykte side.';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });

function oplysning(over: Partial<Oplysning> = {}): Oplysning {
  return {
    assertionId: -501, vaerdi: '3 Maj 1801', vaerdiTekst: null, dateRaw: '3 Maj 1801',
    kilder: [{ sourceId: BOG, sourceUdgave: 'DAA 1939', sideTrykt: '55', side: '612' }],
    erKonklusion: true, uforanderlig: true, ...over,
  };
}
const foedt = (o: Oplysning): FeltEvidens => ({
  felt: 'foedt', faktatype: 'fødsel', factId: 90311, // positiv: factId <= 0 er Redaktions pladsholder for »intet fakta endnu«
  konklusionAssertionId: o.assertionId, oplysninger: [o], uenig: false, stedId: null, stedNavn: null,
});
const medFoedt = (o: Oplysning) => mocks.fetchPersonEvidence.mockResolvedValue({ felter: { foedt: [foedt(o)] }, koen: null, kanSes: true });

// Standardsvaret følger det sendte, som den rigtige skriver gør (#552).
const somSendt = async (_c: unknown, o: { dryRun: boolean }) => ({ dryRun: o.dryRun, call: { fn: 'red_x', args: {} }, direkte: true, result: null });
// Et vellykket svar fra en LIVE-skrivning (dryRun: false). Formularer lukker kun på dette; i øvetilstand bliver de åbne.
const okLive = (fn = 'red_x') => ({ dryRun: false, call: { fn, args: {} }, direkte: true, result: null });
function udskudt() {
  let resolve!: (v: unknown) => void;
  let reject!: (e: unknown) => void;
  const promise = new Promise((res, rej) => { resolve = res; reject = rej; });
  return { promise, resolve, reject };
}

const gruppe = (navn: string) => screen.getByRole('group', { name: navn });
const sendt = (i = 0) => mocks.submitChange.mock.calls[i][0] as Change;

type Form = { navn: string; aabn: () => Promise<void>; gem: string; art: string };
// De tre oplysningsformularer: tilføj oplysning (fakta findes), ny oplysning (feltet har intet fakta endnu), ret oplysning.
const FORMULARER: Form[] = [
  { navn: 'Ny oplysning', gem: 'Registrér oplysning', art: 'tilfoejOplysning', aabn: async () => {
    fireEvent.click(await screen.findByText('1 oplysning'));
    fireEvent.click(screen.getByText('+ Tilføj oplysning'));
  } },
  { navn: 'Ny oplysning', gem: 'Registrér oplysning', art: 'fakta', aabn: async () => {
    // Første kort i FELT_DEFS er »Navn«, som her ikke har noget fakta (placeholder med factId -1).
    fireEvent.click((await screen.findAllByText('0 oplysninger'))[0]);
    fireEvent.click(screen.getByText('+ Tilføj oplysning'));
  } },
  { navn: 'Redigér oplysning', gem: 'Gem ændring', art: 'redigerOplysning', aabn: async () => {
    fireEvent.click(await screen.findByText('1 oplysning'));
    fireEvent.click(await screen.findByTitle('Redigér'));
  } },
];
// »Navn« får intet mærke hos læserne.
const laeserneSer = (i: number, slut = '.') => (FORMULARER[i].art === 'fakta' ? 'Noten vises ikke på siden' : 'Læserne ser oplysningen. Noten vises ikke på siden') + slut;

async function aabn(form: Form) {
  render(<Redaktion />);
  await form.aabn();
  return gruppe(form.navn);
}
const vaelgBog = (g: HTMLElement, id = BOG) => fireEvent.change(within(g).getByLabelText('Kilde'), { target: { value: String(id) } });
const bogensOrd = (g: HTMLElement) => fireEvent.click(within(g).getByLabelText('Bogen siger dette (rettet læsning)'));
const side = (g: HTMLElement) => within(g).getByLabelText('Trykt side') as HTMLInputElement;
const note = (g: HTMLElement) => within(g).getByLabelText(/^Note \(/) as HTMLInputElement;
const bog = (g: HTMLElement) => within(g).getByLabelText('Kilde') as HTMLSelectElement;

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/-1559');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([
    { id: '-1559', navn: 'Opdigtet Person', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false },
  ]);
  mocks.fetchSources.mockResolvedValue(SOURCES);
  medFoedt(oplysning());
  mocks.fetchHaendelserForPerson.mockResolvedValue([]);
  mocks.fetchStoriesForPerson.mockResolvedValue([]);
  mocks.fetchNarrativer.mockResolvedValue([]);
  mocks.fetchPersonFamilie.mockResolvedValue({ somPartner: [], somBarn: [] });
  mocks.fetchPersonRelationer.mockResolvedValue([]);
  mocks.fetchSammeSomLinks.mockResolvedValue([]);
  mocks.fetchRedPersonMedia.mockResolvedValue([]);
  mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(null);
  mocks.fetchForaeldreSlot.mockResolvedValue(null);
  mocks.fetchBarnFamilie.mockResolvedValue(null);
  mocks.loadModel.mockResolvedValue(null);
  mocks.hentHistorik.mockResolvedValue({ saet: [], naeste_foer_id: null });
  mocks.submitChange.mockImplementation(somSendt);
});

describe.each(FORMULARER)('Redaktion — kildefelt i $art', (form) => {
  test('Gem er spærret, mens en DAA-udgave mangler valget bogens ord / min vurdering', async () => {
    const g = await aabn(form);
    vaelgBog(g);
    const gem = within(g).getByText(form.gem);
    expect(gem.getAttribute('aria-disabled')).toBe('true');
    fireEvent.click(gem);
    expect(mocks.submitChange).not.toHaveBeenCalled();
    bogensOrd(g);
    expect(gem.getAttribute('aria-disabled')).toBe('false');
    fireEvent.click(gem);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(sendt()).toMatchObject({ art: form.art, kildeSourceId: BOG, kildeBogensOrd: true });
  });

  test('venter på run(): formularen står, til skrivningen lykkes, og lukker så', async () => {
    const d = udskudt();
    mocks.submitChange.mockReturnValue(d.promise);
    const g = await aabn(form);
    vaelgBog(g); bogensOrd(g);
    fireEvent.change(side(g), { target: { value: '56' } });
    fireEvent.click(within(g).getByText(form.gem));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    // Et dobbeltklik under skrivningen sender ikke igen.
    fireEvent.click(within(g).getByText(form.gem));
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
    expect(screen.getByRole('group', { name: form.navn })).toBeTruthy();
    d.resolve(okLive());
    await waitFor(() => expect(screen.queryByRole('group', { name: form.navn })).toBeNull());
  });

  test('en KILDE_-fejl står ved feltet uden kode, formularen bliver stående, og indtastningen bevares', async () => {
    mocks.submitChange.mockRejectedValueOnce(Object.assign(
      new Error('KILDE_SIDE_UDEN_FOR_SIDEKORT: Side 999 findes ikke i sidekortet for DAA 1939.'), { code: '22023' }));
    const g = await aabn(form);
    vaelgBog(g); bogensOrd(g);
    fireEvent.change(side(g), { target: { value: '999' } });
    fireEvent.change(note(g), { target: { value: 'nr. 5' } });
    fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '4 Maj 1801' } });
    fireEvent.click(within(g).getByText(form.gem));
    const fejl = await within(g).findByRole('alert');
    expect(fejl.textContent).toBe('Side 999 findes ikke i sidekortet for DAA 1939.');
    expect(screen.getByRole('group', { name: form.navn })).toBe(g);
    expect(bog(g).value).toBe(String(BOG));
    expect(side(g).value).toBe('999');
    expect(note(g).value).toBe('nr. 5');
    expect((within(g).getByPlaceholderText('Værdi') as HTMLInputElement).value).toBe('4 Maj 1801');
    // Næste forsøg lykkes (LIVE) og lukker formularen.
    mocks.submitChange.mockResolvedValueOnce(okLive());
    fireEvent.change(side(g), { target: { value: '56' } });
    fireEvent.click(within(g).getByText(form.gem));
    await waitFor(() => expect(screen.queryByRole('group', { name: form.navn })).toBeNull());
    expect(sendt(1)).toMatchObject({ kildeSourceId: BOG, kildeSideTrykt: '56', kildeBogensOrd: true, kildeFritekst: 'nr. 5' });
  });

  test('uden bog sendes kun fritekst som i dag', async () => {
    const g = await aabn(form);
    // »Ret« forudfylder bogen; redaktøren fravælger den.
    if (form.art === 'redigerOplysning') fireEvent.change(bog(g), { target: { value: '' } });
    fireEvent.change(note(g), { target: { value: 'Opdigtet kirkebog, opslag 12' } });
    fireEvent.click(within(g).getByText(form.gem));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    const c = sendt();
    expect(c.kildeFritekst).toBe('Opdigtet kirkebog, opslag 12');
    expect(c.kildeSourceId).toBeUndefined();
    expect(c.kildeSideTrykt).toBeUndefined();
    expect(c.kildeBogensOrd).toBeUndefined();
  });

  test('i øvetilstand bliver formularen og det indtastede stående efter Gem, og kvitteringen siger, at intet er gemt', async () => {
    const g = await aabn(form);
    await slaaOevetilstandTil();
    vaelgBog(g); bogensOrd(g);
    fireEvent.change(side(g), { target: { value: '56' } });
    fireEvent.change(note(g), { target: { value: 'nr. 5' } });
    fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '4 Maj 1801' } });
    fireEvent.click(within(g).getByText(form.gem));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    const kvittering = await screen.findByRole('status');
    expect(kvittering.textContent).toMatch(/^Øvetilstand: ville .*Intet er gemt\./);
    // Den synlige sætning er almindeligt dansk; RPC-navn og JSON står kun under »Teknisk«.
    const saetning = within(kvittering).getByText(/^Øvetilstand: ville /);
    expect(saetning.textContent).not.toMatch(/red_|\{/);
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.getByRole('group', { name: form.navn })).toBe(g);
    expect(bog(g).value).toBe(String(BOG));
    expect(side(g).value).toBe('56');
    expect(note(g).value).toBe('nr. 5');
    expect((within(g).getByPlaceholderText('Værdi') as HTMLInputElement).value).toBe('4 Maj 1801');
    // Det tekniske kald er stadig til at finde, foldet sammen under »Teknisk«.
    expect(sendt()).toMatchObject({ art: form.art });
    expect(within(kvittering).getByText('Teknisk').closest('details')!.open).toBe(false);
    expect(kvittering.textContent).toContain('rpc red_x');
  });

  test('gemt lukker formularen og viser en dansk kvittering uden dialog', async () => {
    mocks.submitChange.mockResolvedValue(okLive());
    const g = await aabn(form);
    vaelgBog(g); bogensOrd(g);
    fireEvent.click(within(g).getByText(form.gem));
    await waitFor(() => expect(screen.queryByRole('group', { name: form.navn })).toBeNull());
    const kvittering = screen.getByRole('status');
    expect(kvittering.textContent).toMatch(/rettet|tilføjet|registreret/);
    expect(kvittering.textContent).not.toMatch(/Øvetilstand/);
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('en fejl viser en dialog med den oversatte fejl, formularen bliver, og en tidligere kvittering forsvinder', async () => {
    const g = await aabn(form);
    await slaaOevetilstandTil();
    vaelgBog(g); bogensOrd(g);
    fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '4 Maj 1801' } });
    // Første skrivning (øvetilstand) giver en kvittering og lader formularen stå.
    fireEvent.click(within(g).getByText(form.gem));
    await screen.findByRole('status');
    // Anden skrivning fejler: kvitteringen for den første må ikke blive stående.
    fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '5 Maj 1801' } });
    mocks.submitChange.mockRejectedValueOnce({ message: 'LEVENDE_UAENDRET', code: 'P0001' });
    fireEvent.click(within(g).getByText(form.gem));
    const dialog = await screen.findByRole('dialog');
    expect(dialog.textContent).toContain('Personen har allerede den markering');
    expect(dialog.textContent).not.toContain('LEVENDE_UAENDRET');
    expect(screen.getByRole('status').textContent).toBe('');
    expect(gruppe(form.navn)).toBe(g);
    expect((within(g).getByPlaceholderText('Værdi') as HTMLInputElement).value).toBe('5 Maj 1801');
    fireEvent.click(within(dialog).getByRole('button', { name: 'Luk' }));
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(gruppe(form.navn)).toBe(g);
  });

  test('øvetilstand vises og forsvinder i LIVE (dryRun trådes igennem)', async () => {
    const g = await aabn(form);
    await slaaOevetilstandTil();
    expect(within(g).getByText(PROEVE)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true }));
    await waitFor(() => expect(within(gruppe(form.navn)).queryByText(PROEVE)).toBeNull());
  });

  // Andre afvisninger end kildefejl: fejlen står i det fælles panel, og formularen og indtastningen bliver stående.
  test.each([
    ['en anden fejl', 'permission denied for function red_opdigtet'],
    ['en KILDE_-besked uden »: «', 'KILDE_UKENDT kilden findes ikke'],
  ])('%s går til panelet; formularen og indtastningen bliver stående', async (_navn, besked) => {
    mocks.submitChange.mockRejectedValueOnce(new Error(besked));
    const g = await aabn(form);
    vaelgBog(g); bogensOrd(g);
    fireEvent.change(side(g), { target: { value: '56' } });
    fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '4 Maj 1801' } });
    fireEvent.click(within(g).getByText(form.gem));
    expect(await screen.findByText(besked)).toBeTruthy();
    expect(screen.getByRole('group', { name: form.navn })).toBe(g);
    expect(within(g).queryByRole('alert')).toBeNull();
    expect(side(g).value).toBe('56');
    expect((within(g).getByPlaceholderText('Værdi') as HTMLInputElement).value).toBe('4 Maj 1801');
  });
});

describe('Redaktion — øvetilstand: bånd og kontakt', () => {
  test('båndet vises i øvetilstand, og »Slå fra« fjerner det; kontakten følger samme tilstand', async () => {
    render(<Redaktion />);
    const kontakt = await screen.findByRole('button', { name: 'Øvetilstand' });
    // Kontakten hedder det samme i begge tilstande; tilstanden står i aria-pressed og i prikken (ikke kun i farven).
    const prik = () => kontakt.querySelector<HTMLElement>('[aria-hidden]')!.style.background;
    const erFra = () => {
      expect(screen.getByRole('button', { name: 'Øvetilstand', pressed: false })).toBe(kontakt);
      expect(kontakt.textContent).toBe('Øvetilstand');
      expect(kontakt.style.background).toBe('transparent');
      expect(prik()).toBe('transparent');
      expect(screen.queryByText('Øvetilstand: intet bliver gemt')).toBeNull();
    };
    const erTil = () => {
      expect(screen.getByRole('button', { name: 'Øvetilstand', pressed: true })).toBe(kontakt);
      expect(kontakt.textContent).toBe('Øvetilstand');
      expect(kontakt.style.background).toBe('rgb(246, 230, 189)');
      expect(prik()).not.toBe('transparent');
      expect(screen.getByText('Øvetilstand: intet bliver gemt')).toBeTruthy();
    };
    erFra();
    fireEvent.click(kontakt);
    erTil();
    fireEvent.click(screen.getByRole('button', { name: 'Slå fra' }));
    erFra();
    // Kontakten i topbaren slår den til igen, og båndet kommer tilbage.
    fireEvent.click(kontakt);
    erTil();
    expect(screen.queryByText(/Dry-run/)).toBeNull();
  });
});

describe('Redaktion — fortryd fra historikken giver kvittering', () => {
  // Sættet nævner ingen post: så fortrydes der uden dialog.
  const SAET = saet({ id: 900001, poster: [], antal_poster: 0 });
  const fortryd = async () => {
    mocks.hentHistorik.mockResolvedValue({ saet: [SAET], naeste_foer_id: null });
    render(<Redaktion />);
    return screen.findByRole('button', { name: 'Fortryd' });
  };

  test('i øvetilstand: kvittering uden dialog, og intet er fortrudt', async () => {
    const knap = await fortryd();
    await slaaOevetilstandTil();
    fireEvent.click(knap);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    expect(sendt()).toMatchObject({ art: 'fortryd', payload: { changeSetId: '900001', force: false } });
    expect((await screen.findByRole('status')).textContent).toContain('Øvetilstand: ville fortryde en ændring. Intet er gemt.');
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('LIVE: »Ændring fortrudt«', async () => {
    mocks.submitChange.mockResolvedValue(okLive());
    const knap = await fortryd();
    fireEvent.click(knap);
    expect((await screen.findByRole('status')).textContent).toContain('Ændring fortrudt');
  });

  test('en fejl sluges ikke: dialog med den oversatte fejl, og ingen gammel kvittering bliver stående', async () => {
    const knap = await fortryd();
    fireEvent.click(knap);
    await screen.findByRole('status');
    mocks.submitChange.mockRejectedValueOnce({ message: 'FORTRYD_AF_FORTRYDELSE' });
    fireEvent.click(await screen.findByRole('button', { name: 'Fortryd' }));
    const dialog = await screen.findByRole('dialog');
    expect(dialog.textContent).toContain('En fortrydelse kan ikke selv fortrydes');
    expect(screen.getByRole('status').textContent).toBe('');
  });
});

describe('Redaktion — medlemmer (forslag til staging) beholder fritekst-kilden', () => {
  beforeEach(() => { mocks.currentSession.mockResolvedValue(session('medlem')); });

  test('»Ret« på en bundet citation viser fritekst forudfyldt med kildeAf og sender den som p_kilde_fritekst', async () => {
    const g = await aabn(FORMULARER[2]);
    expect(within(g).queryByLabelText('Kilde')).toBeNull();
    const felt = within(g).getByPlaceholderText('Kildeangivelse') as HTMLInputElement;
    expect(felt.value).toBe('DAA 1939, s. 55');
    const gem = within(g).getByText('Gem ændring');
    expect(gem.getAttribute('aria-disabled')).toBe('false');
    fireEvent.click(gem);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(sendt().kildeSourceId).toBeUndefined();
    const call = planCall(sendt(), 'medlem');
    expect(call.fn).toBe('red_suggest');
    expect(call.args.p_kilde_fritekst).toBe('DAA 1939, s. 55');
    expect(call.args).not.toHaveProperty('p_source_id');
  });

  test.each(FORMULARER.map((f, i) => [f.art, i] as const))('to_tekster_ved_kildefelt: fritekstfeltet (%s)', async (_art, i) => {
    const g = await aabn(FORMULARER[i]);
    expect(within(g).getByText(laeserneSer(i, ' — skriv intet fortroligt.')).id).toBe(within(g).getByLabelText('Kildeangivelse').getAttribute('aria-describedby'));
  });

  test('tilføj oplysning viser fritekstfeltet som før', async () => {
    const g = await aabn(FORMULARER[0]);
    expect(within(g).queryByLabelText('Kilde')).toBeNull();
    fireEvent.change(within(g).getByPlaceholderText('Kildeangivelse — kilde, side/linje/nr'), { target: { value: 'Opdigtet kirkebog' } });
    fireEvent.click(within(g).getByText('Registrér oplysning'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(sendt()).toMatchObject({ art: 'tilfoejOplysning', kildeFritekst: 'Opdigtet kirkebog' });
  });

  test('et forslag kaldes ikke gemt i kvitteringen', async () => {
    mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'red_suggest', args: {} }, direkte: false });
    const g = await aabn(FORMULARER[0]);
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true }));
    fireEvent.change(within(g).getByPlaceholderText('Kildeangivelse — kilde, side/linje/nr'), { target: { value: 'Opdigtet kirkebog' } });
    fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '4 Maj 1801' } });
    fireEvent.click(within(g).getByText('Registrér oplysning'));
    const kvittering = await screen.findByRole('status');
    expect(within(kvittering).getByText(/^Forslag sendt om at tilføje en oplysning om født/)).toBeTruthy();
    expect(kvittering.textContent).not.toMatch(/gemt|Øvetilstand/);
  });

  test('»forældre ukendt« viser fritekstfeltet forudfyldt med markeringens tekst', async () => {
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue({ factId: -77, assertionId: -78, grade: 'forælder ukendt',
      kilde: 'Opdigtet kirkebog s. 3', kildeSourceId: null, kildeSideTrykt: null, kildeKvalitet: null });
    render(<Redaktion />);
    await screen.findByText('Opdatér');
    const g = gruppe('Forældre ukendt');
    expect(within(g).queryByLabelText('Kilde')).toBeNull();
    expect((within(g).getByPlaceholderText('Kilde (fx DAA 1939 s.97)') as HTMLInputElement).value).toBe('Opdigtet kirkebog s. 3');
  });
});

describe('Redaktion — »Ret« forudfylder kilden', () => {
  const ret = FORMULARER[2];

  test('bog og trykt side forudfyldes, men ikke bogens ord / min vurdering', async () => {
    const g = await aabn(ret);
    expect(bog(g).value).toBe(String(BOG));
    expect(side(g).value).toBe('55');
    expect((within(g).getByLabelText('Bogen siger dette (rettet læsning)') as HTMLInputElement).checked).toBe(false);
    expect((within(g).getByLabelText('Min vurdering, med henvisning til bogen') as HTMLInputElement).checked).toBe(false);
    expect(within(g).getByText('Gem ændring').getAttribute('aria-disabled')).toBe('true');
    expect(within(g).queryByText(ADVARSEL)).toBeNull();
  });

  test('en side, der ikke kan omregnes, giver tom side og en advarsel; Gem uden side sender p_source_id uden p_side_trykt', async () => {
    medFoedt(oplysning({ kilder: [{ sourceId: BOG, sourceUdgave: 'DAA 1939', side: '544' }] }));
    const g = await aabn(ret);
    expect(bog(g).value).toBe(String(BOG));
    expect(side(g).value).toBe('');
    expect(within(g).getByText(ADVARSEL)).toBeTruthy();
    bogensOrd(g);
    fireEvent.click(within(g).getByText('Gem ændring'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    const call = buildRpcCall(sendt());
    expect(call?.fn).toBe('red_edit_oplysning');
    expect(call?.args).toMatchObject({ p_source_id: BOG, p_bogens_ord: true });
    expect(call?.args).not.toHaveProperty('p_side_trykt');
  });

  test('gammel_skaerm_uden_parameter: også redaktionens egen oplysning rettes uden at afløse den gamle (#552)', async () => {
    medFoedt(oplysning({ uforanderlig: false, kilder: [{ sourceId: BOG, sideTrykt: '57' }] }));
    const g = await aabn(ret);
    bogensOrd(g);
    fireEvent.click(within(g).getByText('Gem ændring'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    const call = buildRpcCall(sendt());
    expect(call?.fn).toBe('red_edit_oplysning');
    expect(call?.args).not.toHaveProperty('p_erstat_egen');
  });

  test('advarslen forsvinder, når redaktøren skriver den trykte side', async () => {
    medFoedt(oplysning({ kilder: [{ sourceId: BOG, side: '544' }] }));
    const g = await aabn(ret);
    fireEvent.change(side(g), { target: { value: '57' } });
    expect(within(g).queryByText(ADVARSEL)).toBeNull();
  });

  test('noten forudfyldes fra en fritekst-kilde', async () => {
    medFoedt(oplysning({ uforanderlig: false, kilder: [{ sourceId: null, citatTekst: 'Opdigtet kirkebog, opslag 12' }] }));
    const g = await aabn(ret);
    expect(bog(g).value).toBe('');
    expect(note(g).value).toBe('Opdigtet kirkebog, opslag 12');
  });

  test('noten forudfyldes ikke fra en importeret bundet citation (dens citat_tekst er bogens ordlyd)', async () => {
    medFoedt(oplysning({ uforanderlig: true,
      kilder: [{ sourceId: BOG, sourceUdgave: 'DAA 1939', sideTrykt: '55', citatTekst: 'Opdigtet ordlyd fra bogen', kvalitet: 'primær' }] }));
    const g = await aabn(ret);
    expect(bog(g).value).toBe(String(BOG));
    expect(note(g).value).toBe('');
  });

  test('noten forudfyldes fra redaktørens egen bundne citation', async () => {
    medFoedt(oplysning({ uforanderlig: false,
      kilder: [{ sourceId: BOG, sourceUdgave: 'DAA 1939', sideTrykt: '55', citatTekst: 'nr. 5', kvalitet: 'primær' }] }));
    const g = await aabn(ret);
    expect(bog(g).value).toBe(String(BOG));
    expect(side(g).value).toBe('55');
    expect(note(g).value).toBe('nr. 5');
    expect((within(g).getByLabelText('Bogen siger dette (rettet læsning)') as HTMLInputElement).checked).toBe(false);
  });

  // #388's 22 scriptbundne rettelser i prod: redaktørens egen påstand, bundet til DAA 1939, kvalitet NULL (læselaget gør
  // NULL til undefined) og en citat_tekst, der gentager hele kildeangivelsen. »Ret« forudfylder bog og side, men noten
  // forbliver tom (valg A 1/12) — ellers blev den lange kildestreng gemt igen som note.
  test('#388-formen: kvalitet NULL og gentaget kildeangivelse giver tom note', async () => {
    medFoedt(oplysning({ uforanderlig: false, kilder: [{ sourceId: BOG, sourceUdgave: 'DAA 1939', sideTrykt: '53',
      citatTekst: 'Dansk Adels Aarbog – DAA 1939, s. 53, nr. 2', kvalitet: undefined }] }));
    const g = await aabn(ret);
    expect(bog(g).value).toBe(String(BOG));
    expect(side(g).value).toBe('53');
    expect(note(g).value).toBe('');
  });

  test('kildelisten kunne ikke hentes: den forudfyldte bog vises som »Kilde #id«, og feltet siger det', async () => {
    mocks.fetchSources.mockRejectedValue(new Error('net'));
    const g = await aabn(ret);
    expect(bog(g).value).toBe(String(BOG));
    expect(bog(g).options[bog(g).selectedIndex].text).toBe(`Kilde #${BOG}`);
    expect(within(g).getByText('Kildelisten kunne ikke hentes.')).toBeTruthy();
  });

  test('bogen tages fra den første citation med source_id', async () => {
    medFoedt(oplysning({ kilder: [{ sourceId: null, citatTekst: 'fritekst først' }, { sourceId: BOG, sideTrykt: '58' }] }));
    const g = await aabn(ret);
    expect(bog(g).value).toBe(String(BOG));
    expect(side(g).value).toBe('58');
    expect(note(g).value).toBe('');
  });
});

describe('Redaktion — »forældre ukendt« med kildefelt', () => {
  const markering = (over: Record<string, unknown> = {}) => ({
    factId: -77, assertionId: -78, grade: 'forælder ukendt', kilde: null,
    kildeSourceId: BOG, kildeSideTrykt: '97', kildeKvalitet: 'primær', ...over,
  });
  const fu = async () => {
    render(<Redaktion />);
    await screen.findByText('Opdatér');
    return gruppe('Forældre ukendt');
  };

  test('en bundet markering forudfylder bog, side og noten, men ikke bogens ord (markeringen er redaktørens egen citation)', async () => {
    // fetchForaeldreUkendtMarkering oversætter citationens source_id/side_trykt/citat_tekst til disse felter.
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(markering({ kildeSideTrykt: '55', kilde: 'nr. 5' }));
    const g = await fu();
    expect(bog(g).value).toBe(String(BOG));
    expect(side(g).value).toBe('55');
    expect(note(g).value).toBe('nr. 5');
    expect((within(g).getByLabelText('Bogen siger dette (rettet læsning)') as HTMLInputElement).checked).toBe(false);
    expect((within(g).getByLabelText('Min vurdering, med henvisning til bogen') as HTMLInputElement).checked).toBe(false);
  });

  test('genmarkering forudfylder bog og side fra markeringen, men ikke bogens ord', async () => {
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(markering({ kilde: 'nr. 5' }));
    const g = await fu();
    expect(bog(g).value).toBe(String(BOG));
    expect(side(g).value).toBe('97');
    expect(note(g).value).toBe('nr. 5');
    expect((within(g).getByLabelText('Bogen siger dette (rettet læsning)') as HTMLInputElement).checked).toBe(false);
    expect(within(g).getByText('Opdatér').getAttribute('aria-disabled')).toBe('true');
    bogensOrd(g);
    fireEvent.click(within(g).getByText('Opdatér'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(sendt()).toMatchObject({ art: 'markerForaeldreUkendt', kildeSourceId: BOG, kildeSideTrykt: '97', kildeBogensOrd: true, kildeFritekst: 'nr. 5' });
  });

  test('to_tekster_ved_kildefelt: noten vises ikke på siden', async () => {
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(markering({ kilde: null, kildeSourceId: null, kildeSideTrykt: null, kildeKvalitet: null }));
    const g = await fu();
    expect(within(g).getByLabelText('Note (vises ikke på siden — skriv intet fortroligt)')).toBeTruthy();
    expect(within(g).getByText('Læserne ser oplysningen. Noten vises ikke på siden.')).toBeTruthy();
    vaelgBog(g);
    expect(within(g).getByLabelText('Note (vises ikke på siden — skriv intet fortroligt)')).toBeTruthy();
    expect(within(g).queryByText('Læserne ser oplysningen. Noten vises ikke på siden.')).toBeNull();
  });

  test('en fritekst-markering forudfylder noten', async () => {
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(markering({ kilde: 'Opdigtet kirkebog s. 3', kildeSourceId: null, kildeSideTrykt: null, kildeKvalitet: null }));
    const g = await fu();
    expect(bog(g).value).toBe('');
    expect(note(g).value).toBe('Opdigtet kirkebog s. 3');
  });

  test('en KILDE_-fejl står ved feltet, og markeringen genindlæses ikke over indtastningen', async () => {
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(markering());
    mocks.submitChange.mockRejectedValueOnce(new Error('KILDE_SIDE_UGYLDIG: Siden »x« i DAA 1939 er ikke en trykt side.'));
    const g = await fu();
    bogensOrd(g);
    fireEvent.change(side(g), { target: { value: 'x' } });
    fireEvent.click(within(g).getByText('Opdatér'));
    expect((await within(g).findByRole('alert')).textContent).toBe('Siden »x« i DAA 1939 er ikke en trykt side.');
    expect(side(g).value).toBe('x');
    expect(mocks.fetchForaeldreUkendtMarkering).toHaveBeenCalledTimes(1);
  });

  test('i øvetilstand genindlæses markeringen ikke, så valgene bliver stående; kvitteringen siger, at intet er gemt', async () => {
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(markering());
    const g = await fu();
    await slaaOevetilstandTil();
    bogensOrd(g);
    fireEvent.change(side(g), { target: { value: '98' } });
    fireEvent.click(within(g).getByText('Opdatér'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    expect((await screen.findByRole('status')).textContent).toMatch(/^Øvetilstand: ville markere forældrene som ukendte\. Intet er gemt\./);
    expect(mocks.fetchForaeldreUkendtMarkering).toHaveBeenCalledTimes(1);
    expect(side(g).value).toBe('98');
  });

  test('et personskift tager ikke bog og bogens ord med til en umarkeret person', async () => {
    mocks.fetchRedaktionPersoner.mockResolvedValue([
      { id: '-1559', navn: 'Opdigtet Person', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false },
      { id: '-1560', navn: 'Anden Opdigtet', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false },
    ]);
    render(<Redaktion />);
    await screen.findByText('Markér');
    const g = gruppe('Forældre ukendt');
    vaelgBog(g); bogensOrd(g);
    fireEvent.change(side(g), { target: { value: '97' } });
    act(() => navigate('/redaktion/person/-1560'));
    // Valget er ikke gemt, så der spørges først (#552, opgave 7A).
    fireEvent.click(within(await screen.findByRole('dialog', { name: 'Du har ugemte ændringer' })).getByRole('button', { name: 'Forlad uden at gemme' }));
    await waitFor(() => expect(mocks.fetchForaeldreUkendtMarkering).toHaveBeenCalledWith('-1560'));
    await screen.findByText('Markér');
    const h = gruppe('Forældre ukendt');
    expect(bog(h).value).toBe('');
    expect(side(h).value).toBe('');
    expect(within(h).queryByLabelText('Bogen siger dette (rettet læsning)')).toBeNull();
  });

  // R40-03: markeringen modsiger registrerede forældre, så der spørges først.
  test.each([['har forældre', ['Anna Eksempel', 'Bent Eksempel'], true], ['er uden forældre', [], false]])(
    'står under Familie; når personen %s, spørges der: %#', async (_navn, navne, spoerger) => {
      mocks.fetchPersonFamilie.mockResolvedValue({ somPartner: [], somBarn: [
        { familyId: '-20', rolle: 'barn', konfidens: null, foraeldre: navne.map((navn, i) => ({ personId: String(-30 - i), navn })) }] });
      render(<Redaktion />);
      const g = (await screen.findByText('Markér'), gruppe('Forældre ukendt'));
      expect(screen.getByText('Familie', { selector: 'div' }).compareDocumentPosition(g) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
      vaelgBog(g); bogensOrd(g);
      fireEvent.change(side(g), { target: { value: '97' } });
      fireEvent.click(within(g).getByText('Markér'));
      if (spoerger) {
        const d = await screen.findByRole('dialog', { name: 'Personen har allerede forældre. Markér alligevel?' });
        expect(d.textContent).toContain('Anna Eksempel og Bent Eksempel');
        expect(mocks.submitChange).not.toHaveBeenCalled();
        fireEvent.click(within(d).getByRole('button', { name: 'Markér alligevel' }));
      }
      await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
      expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'markerForaeldreUkendt', subjektId: '-1559' });
    });

  test('øvetilstand vises og forsvinder i LIVE (dryRun trådes igennem)', async () => {
    mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(markering());
    const g = await fu();
    await slaaOevetilstandTil();
    expect(within(g).getByText(PROEVE)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true }));
    await waitFor(() => expect(within(gruppe('Forældre ukendt')).queryByText(PROEVE)).toBeNull());
  });
});

// #564: en dato, hvis viste værdi er mere end datoen (sted, »Altenhof«), får sit eget datofelt ved redigering, så værdien
// ikke bliver til datoteksten — heller ikke når kun kilden bindes. Opdigtede data.
describe('Redaktion — »Ret« på en dato med sted', () => {
  const ret = FORMULARER[2];

  test('værdi med sted: eget datofelt forudfyldt med datoen; gem sender datoen, ikke værdien, som p_date_raw', async () => {
    medFoedt(oplysning({ vaerdi: '3 Maj 1801 på Opdigtetgaard', vaerdiTekst: '3 Maj 1801 på Opdigtetgaard', dateRaw: '3 Maj 1801' }));
    const g = await aabn(ret);
    expect((within(g).getByLabelText('Dato') as HTMLInputElement).value).toBe('3 Maj 1801');
    bogensOrd(g);
    fireEvent.click(within(g).getByText('Gem ændring'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    const call = buildRpcCall(sendt());
    expect(call?.fn).toBe('red_edit_oplysning');
    expect(call?.args).toMatchObject({ p_vaerdi: '3 Maj 1801 på Opdigtetgaard', p_date_raw: '3 Maj 1801' });
  });

  test('kun et stednavn som værdi: datoteksten bevares', async () => {
    medFoedt(oplysning({ vaerdi: 'Opdigtetgaard', vaerdiTekst: 'Opdigtetgaard', dateRaw: '3 Maj 1801' }));
    const g = await aabn(ret);
    bogensOrd(g);
    fireEvent.click(within(g).getByText('Gem ændring'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(buildRpcCall(sendt())?.args).toMatchObject({ p_vaerdi: 'Opdigtetgaard', p_date_raw: '3 Maj 1801' });
  });

  test('værdi = dato: intet ekstra datofelt, værdien er datoteksten som før', async () => {
    const g = await aabn(ret);
    expect(within(g).queryByLabelText('Dato')).toBeNull();
    fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '4 Maj 1801' } });
    bogensOrd(g);
    fireEvent.click(within(g).getByText('Gem ændring'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(buildRpcCall(sendt())?.args).toMatchObject({ p_vaerdi: '4 Maj 1801', p_date_raw: '4 Maj 1801' });
  });
});

// »Forstået som …« (#564-opfølgning): viser de grænser, der faktisk gemmes. Datoerne er opdigtede.
describe('Redaktion — »Forstået som …« under datoen', () => {
  test('tilføj: en læsbar dato viser grænserne', async () => {
    const g = await aabn(FORMULARER[0]);
    fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '1801' } });
    expect(within(g).getByText('Forstået som år 1801')).toBeTruthy();
  });

  test('tilføj: en ulæselig dato advarer om, at den gemmes uden grænser', async () => {
    const g = await aabn(FORMULARER[0]);
    fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '3. maj s.å.' } });
    expect(within(g).getByText(/Kan ikke læses som dato/)).toBeTruthy();
  });

  test('redigér med uændret tekst: viser de gemte grænser, også når læseren ikke selv forstår teksten', async () => {
    medFoedt(oplysning({ vaerdi: '3. maj s.å.', dateRaw: '3. maj s.å.',
      dato: { min: '1801-05-03', max: '1801-05-03', qualifier: null, raw: '3. maj s.å.' } }));
    const g = await aabn(FORMULARER[2]);
    expect(within(g).getByText('Forstået som 3.5.1801 (uændret)')).toBeTruthy();
    fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '1802' } });
    expect(within(g).getByText('Forstået som år 1802')).toBeTruthy();
  });

  test('redigér med eget datofelt: et tomt datofelt beholder den gamle dato', async () => {
    medFoedt(oplysning({ vaerdi: 'Opdigtetgaard', vaerdiTekst: 'Opdigtetgaard', dateRaw: '3 Maj 1801' }));
    const g = await aabn(FORMULARER[2]);
    fireEvent.change(within(g).getByLabelText('Dato'), { target: { value: '' } });
    expect(within(g).getByText('Tomt datofelt: den gamle dato (3 Maj 1801) beholdes.')).toBeTruthy();
  });
});

describe('Redaktion — to_tekster_ved_kildefelt (#552)', () => {
  test.each(FORMULARER.map((f, i) => [f.art, i] as const))('kildefeltet (%s): noten vises ikke på siden', async (_art, i) => {
    const g = await aabn(FORMULARER[i]);
    vaelgBog(g, 0);
    expect(within(g).getByLabelText('Note (vises ikke på siden — skriv intet fortroligt)')).toBeTruthy();
    expect(within(g).getByText(laeserneSer(i))).toBeTruthy();
    vaelgBog(g);
    expect(within(g).getByLabelText('Note (vises ikke på siden — skriv intet fortroligt)')).toBeTruthy();
    expect(within(g).queryByText('Læserne ser oplysningen. Noten vises ikke på siden.')).toBeNull();
  });

  // Feltet og det, det henviser til: navnet og beskrivelsen, som skærmlæseren læser dem.
  const advarer = (felt: HTMLElement) => {
    const under = document.getElementById(felt.getAttribute('aria-describedby') ?? '')?.textContent ?? '';
    const etiket = felt.getAttribute('aria-label') ?? (felt as HTMLInputElement).labels?.[0]?.textContent ?? '';
    expect(`${etiket} ${under}`.match(/skriv intet fortroligt/g)).toHaveLength(1);
    expect(under).not.toMatch(/ser ikke noten|men ikke noten/);
    return under;
  };
  test.each((['redaktion', 'medlem'] as const).flatMap((rolle) => FORMULARER.map((f, i) => [rolle, f.art, i] as const)))(
    'alle notefelter siger »skriv intet fortroligt« én gang: %s, %s', async (rolle, _art, i) => {
      mocks.currentSession.mockResolvedValue(session(rolle));
      const g = await aabn(FORMULARER[i]);
      if (rolle === 'redaktion') { advarer(note(g)); vaelgBog(g); advarer(note(g)); } else advarer(within(g).getByLabelText('Kildeangivelse'));
    });
  test.each(['redaktion', 'medlem'] as const)('også ved »forældre ukendt«: %s', async (rolle) => {
    mocks.currentSession.mockResolvedValue(session(rolle));
    render(<Redaktion />);
    const g = await waitFor(() => gruppe('Forældre ukendt'));
    advarer(rolle === 'redaktion' ? note(g) : within(g).getByLabelText('Kildeangivelse'));
  });
  test.each([['levende', { levende: true }, true], ['privat', { privat: true }, true], ['skjult af andre grunde (ikke publiceret, ukendt levende-status)', {}, false],
    ['uden kendt synlighed', {}, undefined]] as const)('en person, der er %s: det loves ikke, at læserne ser oplysningen', async (_navn, over, kanSes) => {
    mocks.fetchPersonEvidence.mockImplementation(((hent) => async (...a: unknown[]) => ({ ...(await hent(...a)), kanSes }))(mocks.fetchPersonEvidence.getMockImplementation()!));
    mocks.fetchRedaktionPersoner.mockResolvedValue([{ id: '-1559', navn: 'Opdigtet Person', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false, ...over }]);
    const g = await aabn(FORMULARER[0]);
    expect(advarer(note(g))).toBe('Noten vises ikke på siden.');
    vaelgBog(g, 0);
    expect(advarer(note(g))).toBe('Noten vises ikke på siden.');
    expect(advarer(note(gruppe('Forældre ukendt')))).toBe('Noten vises ikke på siden.');
  });
});

// R40-05
test('»+ Ny kilde«: kilden oprettes, vælges i den åbne formular, og oplysningen gemmes med den', async () => {
  const ny: SourceRow = { id: 900077, titel: 'Opdigtet skifte', udgave: null, slags: 'skifte', aar: null };
  mocks.submitChange.mockImplementation(async (c: Change) => ({ ...okLive(), result: c.art === 'opretKilde' ? ny.id : null }));
  const g = await aabn(FORMULARER[0]);
  fireEvent.change(within(g).getByPlaceholderText('Værdi'), { target: { value: '4 Maj 1801' } });
  mocks.fetchSources.mockResolvedValue([...SOURCES, ny]);
  fireEvent.click(within(g).getByRole('button', { name: '+ Ny kilde' }));
  fireEvent.change(within(g).getByLabelText('Titel, som læserne skal se den'), { target: { value: 'Opdigtet skifte' } });
  fireEvent.change(within(g).getByLabelText('Slags'), { target: { value: 'skifte' } });
  fireEvent.click(within(g).getByRole('button', { name: 'Opret kilden' }));
  await waitFor(() => expect(bog(g).value).toBe(String(ny.id)));
  expect(sendt()).toMatchObject({ art: 'opretKilde', payload: { titel: 'Opdigtet skifte', slags: 'skifte', aar: null } });
  expect((await screen.findByRole('status')).textContent).toContain('Ny kilde oprettet');
  expect((within(g).getByPlaceholderText('Værdi') as HTMLInputElement).value).toBe('4 Maj 1801');
  fireEvent.click(within(g).getByText('Registrér oplysning'));
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
  expect(sendt(1)).toMatchObject({ art: 'tilfoejOplysning', vaerdi: '4 Maj 1801', kildeSourceId: ny.id });
});

test('»+ Ny kilde« med tabt svar: kilden hentes på listen, og formularen til den lukkes', async () => {
  const ny: SourceRow = { id: 900077, titel: 'Opdigtet skifte', udgave: null, slags: 'skifte', aar: null };
  mocks.submitChange.mockRejectedValue(new GemtUdenSvarFejl('Svaret gik tabt.'));
  const g = await aabn(FORMULARER[0]);
  mocks.fetchSources.mockResolvedValue([...SOURCES, ny]);
  fireEvent.click(within(g).getByRole('button', { name: '+ Ny kilde' }));
  fireEvent.change(within(g).getByLabelText('Titel, som læserne skal se den'), { target: { value: 'Opdigtet skifte' } });
  fireEvent.click(within(g).getByRole('button', { name: 'Opret kilden' }));
  expect(await screen.findByText(/Vælg den på listen »Kilde«/)).toBeTruthy();
  await waitFor(() => expect(within(g).queryByLabelText('Slags')).toBeNull());
  expect(within(g).getByRole('option', { name: 'Opdigtet skifte' })).toBeTruthy();
  expect(bog(g).value).toBe('');
});
