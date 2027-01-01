// @vitest-environment jsdom
// Opgave 6 (#552): ugemt tekst i redaktionen. Hver vej væk fra en ændret formular spørger først; »Bliv« lader alt stå, og
// »Forlad uden at gemme« gennemfører præcis den navigation, der blev bedt om. Opdigtede data, negative id'er.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, onTestFinished, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import { navigate, usePath } from '../router';
import { ugemteFormularer } from '../data/ugemt';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(), fetchStoriesForPerson: vi.fn(), fetchNarrativer: vi.fn(), fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(), fetchSammeSomLinks: vi.fn(), fetchRedPersonMedia: vi.fn(), fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(), fetchBarnFamilie: vi.fn(), loadModel: vi.fn(), submitChange: vi.fn(), hentHistorik: vi.fn(), fetchMediaFakta: vi.fn(),
  fetchMediaBibliotek: vi.fn(), fetchMediaAnvendelse: vi.fn(), fetchEntityRecords: vi.fn(), fetchExistingMediaBySha: vi.fn(), signOut: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: mocks.signOut }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources,
  fetchPersonEvidence: mocks.fetchPersonEvidence, fetchHaendelserForPerson: mocks.fetchHaendelserForPerson,
  fetchStoriesForPerson: mocks.fetchStoriesForPerson, fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: mocks.fetchPersonFamilie, fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchSammeSomLinks: mocks.fetchSammeSomLinks, fetchRedPersonMedia: mocks.fetchRedPersonMedia,
  fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering, fetchForaeldreSlot: mocks.fetchForaeldreSlot,
  fetchBarnFamilie: mocks.fetchBarnFamilie, fetchMediaBibliotek: mocks.fetchMediaBibliotek,
  fetchMediaAnvendelse: mocks.fetchMediaAnvendelse, fetchEntityRecords: mocks.fetchEntityRecords,
}));
vi.mock('../data/media', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/media')>()),
  fetchMediaFakta: mocks.fetchMediaFakta,
}));
vi.mock('../data/mediaUpload', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/mediaUpload')>()),
  buildVariants: vi.fn(async (file: File) => ({
    sha256: 'f'.repeat(64),
    thumb: { file, storagePath: 't.jpg', mimeType: 'image/jpeg', byteSize: 1, bredde: 1, hoejde: 1 },
    medium: { file, storagePath: 'm.jpg', mimeType: 'image/jpeg', byteSize: 1, bredde: 1, hoejde: 1 },
    large: { file, storagePath: 'l.jpg', mimeType: 'image/jpeg', byteSize: 1, bredde: 1, hoejde: 1 },
  })),
}));
vi.mock('../data/mediaDedup', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/mediaDedup')>()),
  fetchExistingMediaBySha: mocks.fetchExistingMediaBySha, fetchMediaLinked: vi.fn().mockResolvedValue(false),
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

const session: RedSession = { email: 'red@example.dk', role: 'redaktion', userId: 'u1' };
const pers = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });
const svar = (dryRun: boolean) => ({ dryRun, call: { fn: 'x', args: {} }, direkte: true });

// Ingen skrivning er ventet, medmindre prøven selv siger, hvad den svarer: `live()` (gemt) eller `oeve()` (øvesvar).
// Siden fanger selv en afvist skrivning, så navnet huskes og kræves tomt efter hver prøve. Kravet stilles i
// onTestFinished: et kast i afterEach ville springe oprydningen over og fælde de næste prøver med.
const uventede: string[] = [];
const uventet = async (c: { art: string }) => { uventede.push(c.art); throw new Error(`Uventet skrivning: ${c.art}`); };
const oeve = () => { mocks.submitChange.mockResolvedValue(svar(true)); };
beforeEach(() => { onTestFinished(() => { expect(uventede.splice(0)).toEqual([]); }); });
const oplysning = {
  assertionId: -31, vaerdi: '1702 i Eksempelby', vaerdiTekst: null, dateRaw: '1702', erKonklusion: true, uforanderlig: false,
  kilder: [{ sourceId: null, citatTekst: 'Opdigtet kilde' }],
};
const medie = (id: string, titel: string) => ({
  id, relationId: undefined, slags: 'foto', titel, storagePath: 'x.jpg', kunstner: null, datering: null, rettighederStatus: 'ukendt',
  mimeType: 'application/pdf', byteSize: 100, bredde: 10, hoejde: 20, originalFilnavn: 'x.jpg', uploadStatus: 'klar',
  maaPubliceres: true, createdAt: null, primaer: false, sha256: `sha${id}`, url: null, thumbUrl: null,
  antalAfbildet: 0, antalMentions: 0, koeer: [],
});

// Som app.tsx: under /redaktion vises arbejdsbordet, ellers websiden.
function App() {
  return usePath().startsWith('/redaktion') ? <Redaktion /> : <div>Websiden</div>;
}
const iRo = () => act(async () => { await new Promise((r) => setTimeout(r, 40)); });

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  // Gennem routeren, så begge indgange har et indeks: -2 ligger før -1 i historikken.
  navigate('/redaktion/person/-2');
  navigate('/redaktion/person/-1');
  URL.createObjectURL = vi.fn(() => 'blob:opdigtet');
  URL.revokeObjectURL = vi.fn();
  mocks.currentSession.mockResolvedValue(session);
  mocks.signOut.mockResolvedValue(undefined);
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel'), pers('-2', 'Bent Eksempel')]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockImplementation(async (id: string) => (id !== '-1' ? { felter: {}, koen: null } : { koen: null, felter: { foedt: [{
    felt: 'foedt', faktatype: 'foedt', factId: -5, konklusionAssertionId: -31, uenig: false, stedId: null, stedNavn: null, oplysninger: [oplysning] }] } }));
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
  mocks.fetchEntityRecords.mockResolvedValue([]);
  mocks.fetchMediaBibliotek.mockResolvedValue([medie('-71', 'Opdigtet foto')]);
  mocks.fetchMediaAnvendelse.mockResolvedValue({ afbildet: [], mentions: [] });
  mocks.fetchMediaFakta.mockResolvedValue(new Map());
  mocks.fetchExistingMediaBySha.mockResolvedValue(null);
  mocks.loadModel.mockResolvedValue(null);
  mocks.hentHistorik.mockResolvedValue({ saet: [], naeste_foer_id: null });
  mocks.submitChange.mockReset().mockImplementation(uventet);
});
afterEach(iRo);

const klik = (navn: string) => fireEvent.click(screen.getByRole('button', { name: navn }));
const ugemtDialog = () => screen.queryByRole('dialog', { name: 'Du har ugemte ændringer' });
const findUgemtDialog = () => screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
const vaerdi = () => (screen.getByPlaceholderText('Værdi') as HTMLInputElement).value;
const sti = () => window.location.pathname;

async function aabnRet() {
  const antal = await screen.findByText('1 oplysning');
  if (!screen.queryByTitle('Redigér')) fireEvent.click(antal); // kortet kan allerede være foldet ud
  fireEvent.click(await screen.findByTitle('Redigér'));
  return screen.findByPlaceholderText('Værdi');
}
async function aabnOgSkriv() {
  render(<App />);
  fireEvent.change(await aabnRet(), { target: { value: '1703' } });
}
async function vaelgBillede() {
  const { container } = render(<App />);
  await screen.findByText('+ Vælg billede');
  fireEvent.change(container.querySelector('input[type="file"]') as HTMLInputElement,
    { target: { files: [new File(['x'], 'opdigtet.jpg', { type: 'image/jpeg' })] } });
  await screen.findByPlaceholderText('Titel');
}

const VEJE: { navn: string; gaa: () => void; efter: () => Promise<unknown> | unknown }[] = [
  { navn: 'anden person', gaa: () => fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ })),
    efter: () => { expect(sti()).toBe('/redaktion/person/-2'); expect(screen.getByText('id -2')).toBeTruthy(); } },
  { navn: 'andet menupunkt', gaa: () => fireEvent.click(screen.getByText('Godser')),
    efter: () => { expect(sti()).toBe('/redaktion/estate'); expect(screen.queryByText('id -1')).toBeNull(); } },
  { navn: 'søgefeltet i toppen', gaa: () => { fireEvent.change(screen.getByLabelText('Søg på tværs'), { target: { value: 'prøve' } }); fireEvent.submit(screen.getByRole('search')); },
    efter: () => { expect(sti()).toBe('/redaktion/soeg'); expect(screen.getByLabelText<HTMLInputElement>('Søg i redaktionen').value).toBe('prøve'); } },
  { navn: '»Vis på websiden«', gaa: () => fireEvent.click(screen.getByText('Vis på websiden ↗')),
    efter: () => { expect(sti()).toBe('/person/-1'); expect(screen.getByText('Websiden')).toBeTruthy(); } },
  { navn: 'log ud', gaa: () => fireEvent.click(screen.getByText('Log ud')),
    efter: () => { expect(mocks.signOut).toHaveBeenCalledTimes(1); expect(screen.queryByText('id -1')).toBeNull(); } },
  { navn: 'browserens tilbage', gaa: () => window.history.back(),
    efter: async () => { await waitFor(() => expect(sti()).toBe('/redaktion/person/-2')); await screen.findByText('id -2'); } },
];

describe.each(VEJE)('ugemt oplysning — $navn', ({ gaa, efter }) => {
  test('»Bliv«: samme person, teksten står der, og intet er sket', async () => {
    await aabnOgSkriv();
    gaa();
    const d = await findUgemtDialog();
    expect(d.textContent).toContain('Født');
    await iRo();
    await waitFor(() => expect(sti()).toBe('/redaktion/person/-1'));
    klik('Bliv');
    expect(ugemtDialog()).toBeNull();
    expect(screen.getByText('id -1')).toBeTruthy();
    expect(vaerdi()).toBe('1703');
    expect(sti()).toBe('/redaktion/person/-1');
    expect(mocks.signOut).not.toHaveBeenCalled();
    // Der spørges igen ved næste forsøg.
    gaa();
    await findUgemtDialog();
    klik('Bliv');
  });

  test('»Forlad uden at gemme«: navigationen sker, og intet er gemt', async () => {
    await aabnOgSkriv();
    gaa();
    await findUgemtDialog();
    await iRo();
    klik('Forlad uden at gemme');
    await efter();
    expect(ugemtDialog()).toBeNull();
    expect(ugemteFormularer()).toEqual([]);
    expect(mocks.submitChange).not.toHaveBeenCalled();
  });

  test('en åben, urørt formular spørger ikke', async () => {
    render(<App />);
    await aabnRet();
    gaa();
    await efter();
    expect(ugemtDialog()).toBeNull();
  });
});

describe('ugemt oplysning — hvornår er den ændret', () => {
  test('efter »Forlad« spørger næste navigation ikke igen, og formularen starter forfra med bogens værdi og dato', async () => {
    await aabnOgSkriv();
    fireEvent.change(screen.getByLabelText('Dato'), { target: { value: '1703' } });
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    fireEvent.click(screen.getByRole('link', { name: /Anna Eksempel/ }));
    expect(ugemtDialog()).toBeNull();
    expect(sti()).toBe('/redaktion/person/-1');
    await aabnRet();
    expect(vaerdi()).toBe('1702 i Eksempelby');
    expect((screen.getByLabelText('Dato') as HTMLInputElement).value).toBe('1702');
    expect(ugemteFormularer()).toEqual([]);
  });

  test('værdi, dato og kilde tæller hver for sig; sat tilbage er den ikke ændret', async () => {
    render(<App />);
    const felt = await aabnRet();
    const prov = (el: HTMLElement, ny: string) => {
      const foer = (el as HTMLInputElement).value;
      fireEvent.change(el, { target: { value: ny } });
      expect(ugemteFormularer().map((f) => f.noegle)).toEqual(['oplysning:-31']);
      fireEvent.change(el, { target: { value: foer } });
      expect(ugemteFormularer()).toEqual([]);
    };
    prov(felt, '1703');
    prov(screen.getByLabelText('Dato'), '1703');
    prov(screen.getByDisplayValue('Opdigtet kilde'), 'En anden opdigtet kilde');
    fireEvent.change(felt, { target: { value: '1703' } });
    fireEvent.change(screen.getByLabelText('Dato'), { target: { value: '1703' } });
    fireEvent.click(within(screen.getByRole('group', { name: 'Redigér oplysning' })).getByText('Annullér'));
    expect(ugemteFormularer()).toEqual([]);
    await aabnRet(); // en kasseret dato må ikke hænge ved og få en urørt formular til at ligne en ændret
    expect((screen.getByLabelText('Dato') as HTMLInputElement).value).toBe('1702');
    expect(ugemteFormularer()).toEqual([]);
  });

  test('øvetilstand og fejl: stadig ugemt; gemt: ikke ugemt', async () => {
    await aabnOgSkriv();
    await slaaOevetilstandTil();
    oeve();
    const gem = () => fireEvent.click(screen.getByText('Gem ændring'));
    gem();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    await iRo();
    expect(ugemteFormularer()).toHaveLength(1);
    mocks.submitChange.mockRejectedValue(new Error('opdigtet fejl'));
    gem();
    fireEvent.click(await screen.findByRole('button', { name: 'Luk' }));
    expect(ugemteFormularer()).toHaveLength(1);
    mocks.submitChange.mockResolvedValue(svar(false));
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true })); // LIVE
    gem();
    await waitFor(() => expect(ugemteFormularer()).toEqual([]));
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    expect(ugemtDialog()).toBeNull();
    expect(sti()).toBe('/redaktion/person/-2');
  });

  test('et medlem får ingen vagt (uændret adfærd)', async () => {
    mocks.currentSession.mockResolvedValue({ email: 'medlem@example.dk', role: 'medlem', userId: 'u2' });
    await aabnOgSkriv();
    expect(ugemteFormularer()).toEqual([]);
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    expect(ugemtDialog()).toBeNull();
    expect(sti()).toBe('/redaktion/person/-2');
  });
});

describe('ugemt — dialogen og vagten', () => {
  test('et nyt forsøg med åben dialog: én dialog, og det seneste mål vinder', async () => {
    await aabnOgSkriv();
    fireEvent.click(screen.getByText('Godser'));
    await findUgemtDialog();
    act(() => window.history.back());
    await iRo();
    expect(screen.getAllByRole('dialog')).toHaveLength(1);
    klik('Forlad uden at gemme');
    await waitFor(() => expect(sti()).toBe('/redaktion/person/-2'));
    await screen.findByText('id -2');
  });

  test('søgeteksten i listen står, når man bliver, og ryddes først ved skift af menupunkt', async () => {
    await aabnOgSkriv();
    const soeg = () => screen.getByPlaceholderText('Søg…') as HTMLInputElement;
    fireEvent.change(soeg(), { target: { value: 'Eksempel' } });
    fireEvent.click(screen.getByText('Godser'));
    await findUgemtDialog();
    klik('Bliv');
    expect(soeg().value).toBe('Eksempel');
    fireEvent.click(screen.getByText('Godser'));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    expect(soeg().value).toBe('');
  });

  test('beforeunload forhindres kun, når noget er ugemt', async () => {
    const lukFane = () => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; };
    render(<App />);
    const felt = await aabnRet();
    expect(lukFane()).toBe(false);
    fireEvent.change(felt, { target: { value: '1703' } });
    expect(lukFane()).toBe(true);
    fireEvent.change(felt, { target: { value: '1702 i Eksempelby' } });
    expect(lukFane()).toBe(false);
  });

  // Logout og brugerskift udefra prøves i Redaktion.logoutUgemt; her fjernes arbejdsbordet helt.
  test('forsvinder arbejdsbordet, er vagt, register og dialog væk', async () => {
    const { unmount } = render(<App />);
    fireEvent.change(await aabnRet(), { target: { value: '1703' } });
    fireEvent.click(screen.getByText('Godser'));
    await findUgemtDialog();
    unmount();
    expect(ugemteFormularer()).toEqual([]);
    navigate('/redaktion/person/-2');
    expect(sti()).toBe('/redaktion/person/-2');
    render(<App />);
    await screen.findByText('id -2');
    expect(ugemtDialog()).toBeNull();
  });
});

// »Annullér« under et gem ville lukke formularen, mens svaret er på vej: den ser annulleret ud, men bliver gemt, og svaret kan
// lukke en formular, der er åbnet imens.
describe('»Annullér« er låst, mens oplysningen gemmes', () => {
  const laesbar = { ...oplysning, uforanderlig: true, kilder: [{ sourceId: -3, citatTekst: 'Opdigtet kilde' }] };
  const felt = (navn: string) => screen.getByRole('group', { name: navn });
  const aabninger: [string, () => Promise<HTMLElement>, string, string][] = [
    ['Redigér oplysning', async () => { await aabnRet(); return felt('Redigér oplysning'); }, 'Værdi', 'Gem ændring'],
    ['Tilføj oplysning', async () => {
      fireEvent.click(await screen.findByText('1 oplysning'));
      fireEvent.click(await screen.findByText('+ Tilføj oplysning'));
      return felt('Ny oplysning');
    }, 'Værdi', 'Registrér oplysning'],
    ['første oplysning', async () => {
      fireEvent.click((await screen.findAllByText('0 oplysninger'))[0]);
      fireEvent.click(await screen.findByText('+ Tilføj oplysning'));
      return felt('Ny oplysning');
    }, 'Værdi', 'Registrér oplysning'],
    ['Ret læsefejl', async () => {
      fireEvent.click(await screen.findByText('1 oplysning'));
      fireEvent.click(await screen.findByTitle('Ret læsefejl'));
      return (await screen.findByText('Ret læsefejl')).parentElement!;
    }, 'Teksten som den står i bogen', 'Gem rettelse'],
  ];
  test.each(aabninger)('%s', async (navn, aabn, pladsholder, gem) => {
    if (navn === 'Ret læsefejl') mocks.fetchPersonEvidence.mockResolvedValue({ koen: null, felter: { foedt: [{
      felt: 'foedt', faktatype: 'foedt', factId: -5, konklusionAssertionId: -31, uenig: false, stedId: null, stedNavn: null, oplysninger: [laesbar] }] } });
    render(<App />);
    await screen.findByText('1 oplysning');
    const formular = await aabn();
    fireEvent.change(within(formular).getByPlaceholderText(pladsholder), { target: { value: '1703' } });
    let afvis!: (e: Error) => void;
    mocks.submitChange.mockImplementation(() => new Promise((_, rej) => { afvis = rej; }));
    const annuller = () => within(formular).getByText('Annullér');
    fireEvent.click(within(formular).getByText(gem));
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
    expect(annuller().getAttribute('aria-disabled')).toBe('true');
    fireEvent.click(annuller());
    expect((within(formular).getByPlaceholderText(pladsholder) as HTMLInputElement).value).toBe('1703');
    // Fejler gemmet, kan der igen annulleres.
    await act(async () => { afvis(new Error('Opdigtet fejl')); });
    expect(annuller().getAttribute('aria-disabled')).toBe('false');
    fireEvent.click(annuller());
    expect(screen.queryByPlaceholderText(pladsholder)).toBeNull();
  });

  test('et billede, der er ved at blive gemt', async () => {
    mocks.fetchExistingMediaBySha.mockResolvedValue(null);
    await vaelgBillede();
    let loes!: (v: unknown) => void;
    mocks.submitChange.mockImplementation(() => new Promise((r) => { loes = r; }));
    fireEvent.click(screen.getByText('Gem'));
    expect(screen.getByText('Annullér').getAttribute('aria-disabled')).toBe('true');
    fireEvent.click(screen.getByText('Annullér'));
    expect((screen.getByPlaceholderText('Titel') as HTMLInputElement).value).toBe('opdigtet');
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await act(async () => { loes(svar(false)); });
    await waitFor(() => expect(screen.queryByPlaceholderText('Titel')).toBeNull());
  });
});

describe('ugemt billede til upload', () => {
  test('et valgt billede spørger; »Annullér« i formularen gør den ren', async () => {
    await vaelgBillede();
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    expect((await findUgemtDialog()).textContent).toContain('opdigtet.jpg');
    klik('Bliv');
    expect(screen.getByPlaceholderText('Titel')).toBeTruthy();
    fireEvent.click(screen.getByText('Annullér'));
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    expect(ugemtDialog()).toBeNull();
    expect(sti()).toBe('/redaktion/person/-2');
  });

  test('»Åbn filsiden« + »Bliv« bevarer det valgte billede; »Forlad« åbner filsiden', async () => {
    mocks.fetchExistingMediaBySha.mockResolvedValue({ id: '-71', titel: 'Opdigtet foto', uploadStatus: 'fjernet', storagePath: null, thumbUrl: null });
    await vaelgBillede();
    fireEvent.click(screen.getByText('Gem'));
    fireEvent.click(await screen.findByText('Åbn filsiden'));
    await findUgemtDialog();
    klik('Bliv');
    expect(screen.getByText('Åbn filsiden')).toBeTruthy();
    expect((screen.getByPlaceholderText('Titel') as HTMLInputElement).value).toBe('opdigtet');
    expect(sti()).toBe('/redaktion/person/-1');
    fireEvent.click(screen.getByText('Åbn filsiden'));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    expect(sti()).toBe('/redaktion/media/-71');
    expect(screen.queryByText('Åbn filsiden')).toBeNull();
    expect(ugemteFormularer()).toEqual([]);
  });

  test('billedvinduet kan lukkes uden spørgsmål, når det ugemte ligger et andet sted', async () => {
    mocks.fetchRedPersonMedia.mockResolvedValue([{ ...medie('-71', 'Opdigtet foto'), relationId: 'r1' }]);
    await vaelgBillede();
    fireEvent.click(screen.getByText('▤'));
    await screen.findByText('Kilde og beskrivelse');
    klik('×');
    expect(ugemtDialog()).toBeNull();
    expect(screen.queryByText('Kilde og beskrivelse')).toBeNull();
    expect(ugemteFormularer()).toHaveLength(1);
  });
});

// Rettelsesrunde 1: et gem er sendt, og redaktøren går videre, før svaret er kommet.
function udsat<T>() {
  let resolve!: (v: T) => void;
  let reject!: (e: unknown) => void;
  const promise = new Promise<T>((a, b) => { resolve = a; reject = b; });
  return { promise, resolve, reject };
}
const last = (el: HTMLElement) => el.closest('fieldset')?.disabled === true;

describe('gem undervejs, mens dialogen spørger', () => {
  // Skriver i formularen og trykker »Gem ændring«; svaret kommer først, når testen giver det.
  async function gemUndervejs(live = true) {
    const gem = udsat<unknown>();
    mocks.submitChange.mockReturnValue(gem.promise);
    await aabnOgSkriv();
    if (!live) await slaaOevetilstandTil();
    fireEvent.click(screen.getByText('Gem ændring'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    return gem;
  }

  test.each(VEJE)('lykkes gemmet, lukkes dialogen, og navigationen gennemføres — $navn', async ({ gaa, efter }) => {
    const gem = await gemUndervejs();
    gaa();
    await findUgemtDialog();
    await iRo();
    await act(async () => { gem.resolve(svar(false)); });
    await waitFor(() => expect(ugemtDialog()).toBeNull());
    await efter();
    expect(ugemteFormularer()).toEqual([]);
  });

  test('der navigeres præcis én gang', async () => {
    const gem = await gemUndervejs();
    const indeks = () => (window.history.state as { navIndeks: number }).navIndeks;
    const foer = indeks();
    fireEvent.click(screen.getByText('Godser'));
    await findUgemtDialog();
    await act(async () => { gem.resolve(svar(false)); });
    await waitFor(() => expect(sti()).toBe('/redaktion/estate'));
    await iRo();
    expect(indeks()).toBe(foer + 1);
  });

  test.each([
    ['fejl', true, (g: ReturnType<typeof udsat<unknown>>) => g.reject(new Error('opdigtet fejl'))],
    ['øvetilstand', false, (g: ReturnType<typeof udsat<unknown>>) => g.resolve(svar(true))],
  ] as const)('%s: dialogen bliver, og teksten står', async (_navn, live, afslut) => {
    const gem = await gemUndervejs(live);
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: !live });
    fireEvent.click(screen.getByText('Godser'));
    await findUgemtDialog();
    await act(async () => { afslut(gem); });
    await iRo();
    expect(ugemtDialog()).toBeTruthy();
    expect(sti()).toBe('/redaktion/person/-1');
    expect(vaerdi()).toBe('1703');
    expect(last(screen.getByPlaceholderText('Værdi'))).toBe(false); // kan rettes og gemmes igen
  });

  test('»Bliv«, før gemmet lykkes, navigerer ikke', async () => {
    const gem = await gemUndervejs();
    fireEvent.click(screen.getByText('Godser'));
    await findUgemtDialog();
    klik('Bliv');
    await act(async () => { gem.resolve(svar(false)); });
    await iRo();
    expect(sti()).toBe('/redaktion/person/-1');
    expect(ugemtDialog()).toBeNull();
  });

  test('et andet gem på samme person navigerer ikke', async () => {
    const gem = udsat<unknown>();
    mocks.submitChange.mockReturnValue(gem.promise);
    await aabnOgSkriv();
    klik('Privat');
    klik('Skjul personen');
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    act(() => window.history.back());
    await findUgemtDialog();
    await iRo();
    await act(async () => { gem.resolve(svar(false)); });
    await iRo();
    expect(ugemtDialog()).toBeTruthy();
    expect(sti()).toBe('/redaktion/person/-1');
    klik('Bliv');
  });

  test('to ugemte, én gemt: dialogen bliver med det andet navn', async () => {
    const gem = udsat<unknown>();
    mocks.submitChange.mockReturnValue(gem.promise);
    await vaelgBillede();
    fireEvent.change(await aabnRet(), { target: { value: '1703' } });
    fireEvent.click(screen.getByText('Gem ændring'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    fireEvent.click(screen.getByText('Godser'));
    const d = await findUgemtDialog();
    expect(within(d).getAllByRole('listitem')).toHaveLength(2);
    await act(async () => { gem.resolve(svar(false)); });
    await waitFor(() => expect(within(ugemtDialog()!).getAllByRole('listitem').map((l) => l.textContent)).toEqual(['Valgt billede: opdigtet.jpg']));
    expect(sti()).toBe('/redaktion/person/-1');
  });

  test('felterne er låst, mens der gemmes', async () => {
    const gem = await gemUndervejs();
    expect(last(screen.getByPlaceholderText('Værdi'))).toBe(true);
    expect(last(screen.getByLabelText('Dato'))).toBe(true);
    expect(last(screen.getByDisplayValue('Opdigtet kilde'))).toBe(true);
    await act(async () => { gem.resolve(svar(false)); });
  });
});

describe('upload undervejs', () => {
  const EKSISTERENDE = { id: '-71', titel: 'Opdigtet foto', uploadStatus: 'klar', storagePath: null, thumbUrl: null };
  const vaelgFil = (navn: string) => fireEvent.change(document.querySelector('input[type="file"]') as HTMLInputElement,
    { target: { files: [new File(['x'], navn, { type: 'image/jpeg' })] } });

  test('felterne er låst, og lykkes uploaden, gennemføres navigationen', async () => {
    const gem = udsat<unknown>();
    mocks.submitChange.mockReturnValue(gem.promise);
    await vaelgBillede();
    fireEvent.click(screen.getByText('Gem'));
    expect(last(screen.getByPlaceholderText('Titel'))).toBe(true);
    const slags = screen.getByText('public_domain');
    const foer = slags.style.background;
    fireEvent.click(slags);
    expect(slags.style.background).toBe(foer);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    await act(async () => { gem.resolve(svar(false)); });
    await waitFor(() => expect(sti()).toBe('/redaktion/person/-2'));
    expect(ugemtDialog()).toBeNull();
  });

  test('tilknytning af et eksisterende billede, der lykkes, gennemfører også navigationen', async () => {
    mocks.fetchExistingMediaBySha.mockResolvedValue(EKSISTERENDE);
    const gem = udsat<unknown>();
    mocks.submitChange.mockReturnValue(gem.promise);
    await vaelgBillede();
    fireEvent.click(screen.getByText('Gem'));
    fireEvent.click(await screen.findByText('Tilknyt til Anna Eksempel i stedet'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    act(() => window.history.back());
    await findUgemtDialog();
    await iRo();
    await act(async () => { gem.resolve(svar(false)); });
    await waitFor(() => expect(sti()).toBe('/redaktion/person/-2'));
    expect(ugemtDialog()).toBeNull();
  });

  // Formularerne nulstilles i en effekt, der først kører lidt efter, at B er tegnet. Vælges filen før den, ryger filen med, og
  // testen fejler på en travl maskine (R38-35).
  const paaB = async () => { await screen.findByText('id -2'); await iRo(); };

  // Upload på A, »Forlad« til B og en ny fil dér: A's sene svar hører ikke til B.
  async function skiftTilB() {
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    await paaB();
    vaelgFil('anden.jpg');
    expect((await screen.findByPlaceholderText('Titel') as HTMLInputElement).value).toBe('anden');
  }

  test('A\'s upload fjerner ikke B\'s fil og låser ikke B\'s felter', async () => {
    const gem = udsat<unknown>();
    mocks.submitChange.mockReturnValue(gem.promise);
    await vaelgBillede();
    fireEvent.click(screen.getByText('Gem'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await skiftTilB();
    expect(last(screen.getByPlaceholderText('Titel'))).toBe(false);
    // Også et åbent spørgsmål om B's fil er upåvirket af A's svar.
    fireEvent.click(screen.getByText('Godser'));
    await findUgemtDialog();
    await act(async () => { gem.resolve(svar(false)); });
    await iRo();
    expect(ugemtDialog()).toBeTruthy();
    expect((screen.getByPlaceholderText('Titel') as HTMLInputElement).value).toBe('anden');
    expect(ugemteFormularer().map((f) => f.navn)).toEqual(['Valgt billede: anden.jpg']);
  });

  test('A\'s dubletdialog åbner ikke på B', async () => {
    const opslag = udsat<unknown>();
    mocks.fetchExistingMediaBySha.mockReturnValue(opslag.promise);
    await vaelgBillede();
    fireEvent.click(screen.getByText('Gem'));
    await waitFor(() => expect(mocks.fetchExistingMediaBySha).toHaveBeenCalledTimes(1));
    await skiftTilB();
    await act(async () => { opslag.resolve(EKSISTERENDE); });
    await iRo();
    expect(screen.queryByText('Billedet findes allerede')).toBeNull();
    expect((screen.getByPlaceholderText('Titel') as HTMLInputElement).value).toBe('anden');
  });

  test('A\'s sene tilknytning rører hverken B\'s fil eller B\'s billedliste', async () => {
    mocks.fetchExistingMediaBySha.mockResolvedValue(EKSISTERENDE);
    const gem = udsat<unknown>();
    mocks.submitChange.mockReturnValue(gem.promise);
    await vaelgBillede();
    fireEvent.click(screen.getByText('Gem'));
    fireEvent.click(await screen.findByText('Tilknyt til Anna Eksempel i stedet'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    act(() => window.history.back());
    await findUgemtDialog();
    await iRo();
    klik('Forlad uden at gemme');
    await paaB();
    vaelgFil('anden.jpg');
    mocks.fetchRedPersonMedia.mockResolvedValue([{ ...medie('-72', 'Annas foto'), relationId: 'r1' }]);
    await act(async () => { gem.resolve(svar(false)); });
    await iRo();
    expect(screen.queryByRole('button', { name: 'Fjern billedet Annas foto' })).toBeNull();
    expect((screen.getByPlaceholderText('Titel') as HTMLInputElement).value).toBe('anden');
  });
});

describe('klik på den person, der allerede er åben', () => {
  test('gør intet: intet spørgsmål, intet tab og ingen ny indgang i historikken', async () => {
    await aabnOgSkriv();
    const foer = window.history.state;
    fireEvent.click(screen.getByRole('link', { name: /Anna Eksempel/ }));
    await iRo();
    expect(ugemtDialog()).toBeNull();
    expect(vaerdi()).toBe('1703');
    expect(window.history.state).toEqual(foer);
  });
});

describe('navigation uden ugemt tekst er som før', () => {
  test('»Personer« lukker den åbne person og viser listen', async () => {
    navigate('/redaktion/person/-1', { replace: true });
    render(<App />);
    await screen.findByText('id -1');
    fireEvent.click(within(screen.getByRole('navigation', { name: 'Redaktionen' })).getByText('Personer'));
    expect(screen.queryByText('id -1')).toBeNull();
    expect(sti()).toBe('/redaktion/person');
    expect(screen.getByRole('heading', { name: /^Personer · / })).toBeTruthy();
  });

  test('medielisten åbner billedet, og luk går tilbage til listen', async () => {
    navigate('/redaktion/media', { replace: true });
    render(<App />);
    fireEvent.click(await screen.findByText('Opdigtet foto'));
    expect(sti()).toBe('/redaktion/media/-71');
    await screen.findByText('Kilde og beskrivelse');
    klik('×');
    expect(sti()).toBe('/redaktion/media');
    expect(screen.queryByText('Kilde og beskrivelse')).toBeNull();
  });
});
