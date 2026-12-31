// @vitest-environment jsdom
// Opgave 7A (#552): alle redaktionens egne formularer melder ugemte ændringer, en skrivning nulstiller aldrig en anden formular, og
// skift uden navigation spørger. Opdigtede data, negative id'er.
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
  fetchLineages: vi.fn(), fetchPersonNarrativeRecords: vi.fn(), fetchOverviewMarks: vi.fn(), fetchPersonKvalitetsark: vi.fn(),
  retOcrFelt: vi.fn(), fetchMediaBibliotek: vi.fn(), fetchMediaAnvendelse: vi.fn(), fetchEntityRecords: vi.fn(), fetchExistingMediaBySha: vi.fn(), signOut: vi.fn(), fetchFamilieArk: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: mocks.signOut }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources,
  fetchPersonEvidence: mocks.fetchPersonEvidence, fetchHaendelserForPerson: mocks.fetchHaendelserForPerson,
  fetchStoriesForPerson: mocks.fetchStoriesForPerson, fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: mocks.fetchPersonFamilie, fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchSammeSomLinks: mocks.fetchSammeSomLinks, fetchRedPersonMedia: mocks.fetchRedPersonMedia,
  fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering, fetchForaeldreSlot: mocks.fetchForaeldreSlot,
  fetchBarnFamilie: mocks.fetchBarnFamilie, fetchMediaBibliotek: mocks.fetchMediaBibliotek,
  fetchMediaAnvendelse: mocks.fetchMediaAnvendelse, fetchEntityRecords: mocks.fetchEntityRecords, fetchLineages: mocks.fetchLineages,
  fetchPersonNarrativeRecords: mocks.fetchPersonNarrativeRecords, fetchOverviewMarks: mocks.fetchOverviewMarks,
  fetchSammeSomPar: vi.fn().mockResolvedValue([]), fetchEmbedeRoller: vi.fn().mockResolvedValue([]),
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
vi.mock('../data/personKvalitetsark', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personKvalitetsark')>()),
  fetchPersonKvalitetsark: mocks.fetchPersonKvalitetsark, fetchPersonKvalitetsarkRaekke: vi.fn(),
  fetchOcrHistorik: vi.fn().mockResolvedValue([]), retOcrFelt: mocks.retOcrFelt,
}));
vi.mock('../data/familieArk', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/familieArk')>()),
  fetchFamilieArk: mocks.fetchFamilieArk,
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
import { post as post_, saet } from '../test/historikFixtur';

const session: RedSession = { email: 'red@example.dk', role: 'redaktion', userId: 'u1' };
const pers = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });
const svar = (dryRun: boolean, result?: unknown) => ({ dryRun, call: { fn: 'x', args: {} }, direkte: true, result });

// Ingen skrivning er ventet, medmindre prøven selv siger, hvad den svarer: `live()` (gemt) eller `oeve()` (øvesvar).
// Siden fanger selv en afvist skrivning, så navnet huskes og kræves tomt efter hver prøve. Kravet stilles i
// onTestFinished: et kast i afterEach ville springe oprydningen over og fælde de næste prøver med.
const uventede: string[] = [];
const uventet = async (c: { art: string }) => { uventede.push(c.art); throw new Error(`Uventet skrivning: ${c.art}`); };
const oeve = () => { mocks.submitChange.mockResolvedValue(svar(true)); };
beforeEach(() => { onTestFinished(() => { expect(uventede.splice(0)).toEqual([]); }); });
const oplysning = (assertionId: number, dato: string, over: Record<string, unknown> = {}) => ({
  assertionId, vaerdi: dato, vaerdiTekst: null, dateRaw: dato, erKonklusion: assertionId === -31, uforanderlig: false,
  kilder: [{ sourceId: null, citatTekst: 'Opdigtet kilde' }], ...over,
});
// factId er positivt: -1 betyder »intet faktum endnu« i redaktionen.
const evidens = (...oplysninger: ReturnType<typeof oplysning>[]) => ({ koen: null, felter: { foedt: [{
  felt: 'foedt', faktatype: 'foedt', factId: 5, konklusionAssertionId: -31, uenig: false, stedId: null, stedNavn: null, oplysninger }] } });
const HELE = () => evidens(oplysning(-31, '1702'), oplysning(-32, '1704', { uforanderlig: true, kilder: [{ sourceId: -61, citatTekst: null }] }));
const historie = (id: number, titel: string, tekst: string) => ({
  id, titel, tekst, dato: { min: null, max: null, qualifier: null, raw: null }, status: 'kladde', publiceretDato: null, privat: false,
  haendelseId: null, factId: null, relationId: null, historicalEventId: null, kilder: [],
});
const medie = (id: string, titel: string, over: Record<string, unknown> = {}) => ({
  id, relationId: undefined, slags: 'foto', titel, storagePath: 'x.jpg', kunstner: null, datering: null, rettighederStatus: 'ukendt',
  mimeType: 'application/pdf', byteSize: 100, bredde: 10, hoejde: 20, originalFilnavn: 'x.jpg', uploadStatus: 'klar',
  maaPubliceres: true, createdAt: null, primaer: false, sha256: `sha${id}`, url: null, thumbUrl: null,
  antalAfbildet: 0, antalMentions: 0, koeer: [], ...over,
});
const post = (key: string, text: string, over: Record<string, unknown> = {}) => ({
  sourceId: -61, sourceYear: 1901, sourceLabel: 'DAA 1901', recordKey: key, sourceRecordRef: `ref-${key}`, status: 'draft',
  stateSha256: 'a'.repeat(64), text, recordLabel: `Post ${key}`, citationLabel: 'DAA 1901, s. 1',
  allowedActions: ['save_draft', 'publish'], blockingReason: null, ...over,
});
const poster = (...records: ReturnType<typeof post>[]) => ({ records, legacyPublications: [] });
const nySha = 'c'.repeat(64);
const kvRaekke = (personId: string, navn: string) => ({
  personId,
  importKey: null,
  recordKey: null,
  sourceId: '7',
  sourceTitel: 'Opdigtet bog',
  sourceUdgave: '2018-20',
  linje: 'III',
  nr: 12,
  slaegtled: 5,
  personStatus: 'ok',
  navn,
  navnAssertionId: '501',
  foedselRaw: '1702',
  foedselMin: '1702-01-01',
  foedselMax: '1702-01-01',
  foedselQualifier: 'exact',
  foedselAssertionId: '502',
  doedRaw: '1760',
  doedMin: '1760-01-01',
  doedMax: '1760-12-31',
  doedQualifier: null,
  doedAssertionId: '503',
  koen: 'mand',
  levende: false,
  privat: false,
  staged: false,
  kanoniskPersonId: null,
  sammeSomStatus: null,
  antalTitler: 2,
  antalFamilier: 1,
  antalRelationer: 4,
  antalKildeAssertions: 3,
  qaKoder: [],
  qaAlvor: null,
  reviewStatus: {},
  kanRettes: { navn: true, foedsel: true, doed: true, koen: true },
  blokarsager: {},
  ocrContext: { navn: 'Opdigtet OCR-tekst', foedsel: '1702', doed: '1760' },
  kildeSide: { navn: '42', foedsel: '42', doed: '43' },
  importeret: {
    navn: { value: navn },
    foedsel: { raw: '1702', min: '1702-01-01', max: '1702-01-01', qualifier: 'exact', calendar: 'gregoriansk', certainty: null },
    doed: { raw: '1760', min: '1760-01-01', max: '1760-12-31', qualifier: null, calendar: 'gregoriansk', certainty: null },
    koen: { value: 'mand' },
  },
  korrigeret: {},
  inputFingerprint: { navn: 'fp-navn', foedsel: 'fp-foedsel', doed: 'fp-doed', koen: 'fp-koen' },
});

function App() {
  return usePath().startsWith('/redaktion') ? <Redaktion /> : <div>Websiden</div>;
}
const iRo = () => act(async () => { await new Promise((r) => setTimeout(r, 40)); });

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  navigate('/redaktion/person/-2');
  navigate('/redaktion/person/-1');
  Element.prototype.scrollIntoView = vi.fn();
  URL.createObjectURL = vi.fn(() => 'blob:opdigtet');
  URL.revokeObjectURL = vi.fn();
  mocks.currentSession.mockResolvedValue(session);
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel'), pers('-2', 'Bent Eksempel')]);
  mocks.fetchSources.mockResolvedValue([{ id: -61, titel: 'Opdigtet bog', udgave: 'DAA 1901', aar: 1901, slags: 'bog' }]);
  mocks.fetchPersonEvidence.mockImplementation(async (id: string) => (id === '-1' ? HELE() : { felter: {}, koen: null }));
  mocks.fetchHaendelserForPerson.mockResolvedValue([]);
  mocks.fetchStoriesForPerson.mockReset().mockImplementation(async (id: string) => (id === '-1'
    ? [historie(-81, 'Opdigtet historie', 'Gammel historietekst'), historie(-82, 'Anden historie', 'Anden tekst')] : []));
  mocks.fetchNarrativer.mockResolvedValue([
    { id: -91, sourceId: -61, udgave: 'DAA 1901', sourceTitel: null, tekst: 'Linjens tekst', privat: false, side: '' },
    { id: -92, sourceId: -62, udgave: 'DAA 1902', sourceTitel: null, tekst: 'Linjens anden tekst', privat: false, side: '' }]);
  mocks.fetchLineages.mockResolvedValue([{ id: -7, kode: 'X', navn: 'Eksempellinjen' }]);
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
  mocks.fetchFamilieArk.mockResolvedValue([{ familyId: '-8', type: 'vielse', partnere: [], boern: [], sourceIds: [], begivenheder: [{
    factId: '-80', faktatype: 'vielse', stedId: null, sted: null, tilbagetrukket: false, paastande: [
      { assertionId: '-81', dateRaw: '1702', dateMin: '1702-01-01', dateMax: '1702-12-31', valgt: true, sourceIds: [], sideTrykt: null, uforanderlig: false }] }] }]);
  mocks.loadModel.mockResolvedValue(null);
  mocks.hentHistorik.mockResolvedValue({ saet: [], naeste_foer_id: null });
  mocks.fetchPersonNarrativeRecords.mockReset().mockImplementation(async (id: number) => (id === -1 ? poster(post('A', 'A gammel'), post('B', 'B gammel')) : poster()));
  mocks.fetchOverviewMarks.mockResolvedValue({ bySource: new Map(), byNarrative: new Map() });
  mocks.fetchPersonKvalitetsark.mockResolvedValue([kvRaekke('-1', 'Anna Eksempel'), kvRaekke('-2', 'Bent Eksempel')]);
  mocks.submitChange.mockReset().mockImplementation(uventet);
});
afterEach(iRo);

const noegler = () => ugemteFormularer().map((f) => f.noegle);
const klik = (navn: string) => fireEvent.click(screen.getByRole('button', { name: navn }));
const ugemtDialog = () => screen.queryByRole('dialog', { name: 'Du har ugemte ændringer' });
const findUgemtDialog = () => screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
const sti = () => window.location.pathname;
// Herfra svarer skrivningen, at den er gemt. Redaktøren starter uden øvetilstand (#552); et medlem skal selv slå den fra.
const live = () => { mocks.submitChange.mockResolvedValue(svar(false)); };
const skriv = (el: HTMLElement, v: string) => fireEvent.change(el, { target: { value: v } });
const val = (el: HTMLElement) => (el as HTMLInputElement).value;
function udsat<T>() {
  let loes!: (v: T) => void; let afvis!: (e: Error) => void;
  const loefte = new Promise<T>((a, b) => { loes = a; afvis = b; });
  return { loefte, loes, afvis };
}

const foldUd = async () => { const t = await screen.findByText('2 oplysninger'); if (!screen.queryAllByTitle('Redigér').length) fireEvent.click(t); };
const aabnRet = async (nr = 0) => { await foldUd(); fireEvent.click(screen.getAllByTitle('Redigér')[nr]); return screen.findByPlaceholderText('Værdi'); };
const aabnTilfoej = async () => { await foldUd(); fireEvent.click(screen.getByText('+ Tilføj oplysning')); return screen.findByPlaceholderText('Værdi'); };
const aabnNy = async () => { await foldUd(); fireEvent.click(screen.getByText('2 oplysninger')); klik('Orden/dekoration'); return screen.findByPlaceholderText('Værdi'); };
const aabnLaesefejl = async () => { await foldUd(); fireEvent.click(screen.getByTitle('Ret læsefejl')); return screen.findByPlaceholderText('Teksten som den står i bogen'); };
const historieFelt = () => screen.getByPlaceholderText(/Omskriv til en minihistorie/);
const aabnHistorie = async (nr = 0) => { await screen.findByText('Gammel historietekst'); fireEvent.click(screen.getAllByRole('button', { name: 'Redigér' })[nr]); return historieFelt(); };
const foraeldre = () => within(screen.getByRole('group', { name: 'Forældre ukendt' }));
const kildepost = (key: string) => screen.getByLabelText(`Tekst for Post ${key}`);
const postKnap = (key: string, navn: string) => within(kildepost(key).closest('article') as HTMLElement).getByRole('button', { name: navn });
const aabnSlaegt = async () => {
  await screen.findByText('Gem narrativ');
  await waitFor(() => expect(val(document.querySelector('textarea')!)).toBe('Linjens tekst'));
  return document.querySelector('textarea')!;
};

// »+ Tilføj hverv« (#552): formularen med kilde. Resten udfyldes først ved »Gem«, så prøven selv styrer det ene felt.
const embedeForm = () => within(screen.getByRole('dialog', { name: 'Tilføj et embede' }));
const aabnEmbede = async () => {
  mocks.fetchEntityRecords.mockResolvedValue([{ id: '-60', label: 'Eksempelamt', sub: 'amt', badge: '◈' }]);
  fireEvent.click(await screen.findByText('+ Tilføj hverv'));
  await iRo();
  return embedeForm().getByLabelText('Rolle');
};
const gemEmbede = () => {
  const f = embedeForm();
  if (val(f.getByLabelText('Organisation')) === '') {
    skriv(f.getByLabelText('Organisation'), 'eksempel');
    fireEvent.click(f.getByRole('button', { name: /Eksempelamt/ }));
    skriv(f.getByLabelText('Kilde'), '-61');
    skriv(f.getByLabelText('Bogens ordlyd'), 'Opdigtet ordlyd');
  }
  fireEvent.click(f.getByRole('button', { name: 'Gem' }));
};

type Raekke = { form: string; sted?: string; noegle: string; navn: string; aabn: () => Promise<HTMLElement>; ny: string; gem: () => void; svar?: unknown; laast?: (el: HTMLElement) => boolean };
const FORMULARER: Raekke[] = [
  { form: 'ret oplysning', noegle: 'oplysning:-31', navn: 'Oplysning: Født', aabn: () => aabnRet(), ny: '1703', gem: () => fireEvent.click(screen.getByText('Gem ændring')) },
  { form: 'tilføj oplysning', noegle: 'oplysning:tilfoej:5', navn: 'Ny oplysning: Født', aabn: aabnTilfoej, ny: '1705', gem: () => fireEvent.click(screen.getByText('Registrér oplysning')) },
  { form: 'ny oplysning', noegle: 'oplysning:ny:-1:dekoration', navn: 'Ny oplysning: Orden/dekoration', aabn: aabnNy, ny: 'Opdigtet orden', gem: () => fireEvent.click(screen.getByText('Registrér oplysning')) },
  { form: 'ret læsefejl', noegle: 'oplysning:laesefejl:-32', navn: 'Læsefejl: Født', aabn: aabnLaesefejl, ny: '1764', gem: () => fireEvent.click(screen.getByText('Gem rettelse')) },
  { form: 'minihistorie', noegle: 'historie:-81', navn: 'Minihistorie: Opdigtet historie', aabn: () => aabnHistorie(), ny: 'Ny historietekst', gem: () => klik('Gem historie') },
  { form: 'forældre ukendt', noegle: 'foraeldre-ukendt:-1', navn: 'Forældre ukendt', ny: 'Opdigtet note', gem: () => fireEvent.click(foraeldre().getByText('Markér')),
    aabn: async () => { await waitFor(() => foraeldre().getByText('Markér')); return foraeldre().getByPlaceholderText('fx »nr. 5«'); } },
  { form: 'kildepost', noegle: 'kildepost:-61:A', navn: 'Biografi: Post A (DAA 1901)', aabn: async () => { await screen.findByLabelText('Tekst for Post A'); return kildepost('A'); },
    ny: 'A ny', gem: () => fireEvent.click(postKnap('A', 'Gem kladde')), laast: (el) => (el as HTMLTextAreaElement).readOnly },
  { form: 'nyt embede', noegle: 'embede:nyt:-1', navn: 'Nyt embede', aabn: aabnEmbede, ny: 'Opdigtet amtmand', gem: gemEmbede, svar: -64 },
  { form: 'slægtens tekst', sted: '/redaktion/slaegt/-7', noegle: 'narrativ:tekst:lineage:-7:-61', navn: 'Slægtstekst: Eksempellinjen', aabn: aabnSlaegt, ny: 'Linjens nye tekst',
    gem: () => fireEvent.click(screen.getByText('Gem narrativ')) },
  { form: 'ny udgave', sted: '/redaktion/slaegt/-7', noegle: 'narrativ:ny-udgave', navn: 'Ny udgave', ny: 'Opdigtet udgave', gem: () => fireEvent.click(screen.getByText('Opret')), svar: -63,
    aabn: async () => { await aabnSlaegt(); fireEvent.click(screen.getByText('+ Ny udgave')); return screen.findByPlaceholderText('Titel'); } },
  { form: 'billedfelt', sted: '/redaktion/media/-71', noegle: 'billede:-71:fotograf', navn: 'Billede »Opdigtet foto«: Fotograf', aabn: () => screen.findByLabelText('Fotograf'),
    ny: 'Opdigtet fotograf', gem: () => klik('Gem kilde & beskrivelse') },
];

describe.each(FORMULARER)('formular — $form', ({ sted, noegle, navn, aabn, ny, gem, svar: resultat, laast }) => {
  test('åbn → ingen; skriv → navnet; sæt tilbage → ingen; øvelse og fejl → stadig; gemt → ingen, og felterne er låst imens', async () => {
    if (sted) navigate(sted);
    render(<App />);
    const felt = await aabn();
    await slaaOevetilstandTil();
    oeve();
    const foer = val(felt);
    expect(ugemteFormularer()).toEqual([]);
    skriv(felt, ny);
    expect(ugemteFormularer()).toEqual([{ noegle, navn }]);
    skriv(felt, foer);
    expect(ugemteFormularer()).toEqual([]);
    skriv(felt, ny);
    gem(); // øvetilstand
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await iRo();
    expect(noegler()).toEqual([noegle]);
    expect(val(felt)).toBe(ny);
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true }));
    mocks.submitChange.mockRejectedValueOnce(new Error('opdigtet fejl'));
    gem();
    const fejl = await screen.findByRole('dialog', { name: /fejlede/ });
    expect(noegler()).toEqual([noegle]);
    fireEvent.click(within(fejl).getByRole('button', { name: 'Luk' }));
    await iRo();
    const svaret = udsat<unknown>();
    mocks.submitChange.mockResolvedValue(svar(false)).mockReturnValueOnce(svaret.loefte);
    gem();
    await waitFor(() => expect(laast ? laast(felt) : felt.matches(':disabled')).toBe(true));
    expect(noegler()).toEqual([noegle]);
    await act(async () => { svaret.loes(svar(false, resultat)); });
    await waitFor(() => expect(ugemteFormularer()).toEqual([]));
    await iRo();
    expect(ugemteFormularer()).toEqual([]);
    expect(ugemtDialog()).toBeNull();
  });
});

describe('en skrivning nulstiller aldrig en anden ændret formular (punkt a)', () => {
  test('gem af én oplysning lader en påbegyndt minihistorie stå', async () => {
    render(<App />);
    skriv(await aabnHistorie(), 'Påbegyndt historie');
    skriv(await aabnRet(), '1703');
    live();
    mocks.fetchPersonEvidence.mockResolvedValue(evidens(oplysning(-31, '1703')));
    fireEvent.click(screen.getByText('Gem ændring'));
    await screen.findByText('1 oplysning');
    await iRo();
    expect(screen.queryByText('Gem ændring')).toBeNull(); // den gemte lukker og viser den nye værdi
    expect(screen.getAllByText('1703').length).toBeGreaterThan(0);
    expect(val(historieFelt())).toBe('Påbegyndt historie');
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    expect((await findUgemtDialog()).textContent).toContain('Minihistorie');
  });

  test('en anden skrivning rydder ikke et valgt billede, og navigation bagefter spørger stadig', async () => {
    const { container } = render(<App />);
    await screen.findByText('+ Vælg billede');
    fireEvent.change(container.querySelector('input[type="file"]') as HTMLInputElement, { target: { files: [new File(['x'], 'opdigtet.jpg', { type: 'image/jpeg' })] } });
    skriv(await screen.findByPlaceholderText('Titel'), 'Min titel');
    live();
    fireEvent.click(screen.getAllByRole('button', { name: 'klar' })[0]); // historiens status: en skrivning på samme person
    await waitFor(() => expect(mocks.fetchPersonEvidence).toHaveBeenCalledTimes(2));
    await iRo();
    expect(val(screen.getByPlaceholderText('Titel'))).toBe('Min titel');
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    expect(sti()).toBe('/redaktion/person/-2');
  });

  test('en gemt fil nulstiller uploadfelterne, så den næste fil ikke arver dem', async () => {
    const { container } = render(<App />);
    const vaelg = async (navn: string) => {
      await screen.findByText('+ Vælg billede');
      fireEvent.change(container.querySelector('input[type="file"]') as HTMLInputElement, { target: { files: [new File(['x'], navn, { type: 'image/jpeg' })] } });
      return screen.findByPlaceholderText('Titel');
    };
    skriv(await vaelg('opdigtet-1.jpg'), 'Første titel');
    live();
    fireEvent.click(screen.getByText('Gem'));
    await screen.findByText('+ Vælg billede');
    expect(val(await vaelg('opdigtet-2.jpg'))).toBe('opdigtet-2');
  });

  test('fejler genindlæsningen, bliver visningen og formularerne stående', async () => {
    render(<App />);
    skriv(await aabnHistorie(), 'Påbegyndt historie');
    live();
    for (const m of [mocks.fetchPersonEvidence, mocks.fetchStoriesForPerson, mocks.fetchPersonFamilie]) m.mockRejectedValue(new Error('opdigtet fejl'));
    fireEvent.click(screen.getAllByRole('button', { name: 'klar' })[0]);
    await waitFor(() => expect(mocks.fetchPersonEvidence).toHaveBeenCalledTimes(2));
    await iRo();
    expect(val(historieFelt())).toBe('Påbegyndt historie');
    expect(screen.getByText('Gammel historietekst')).toBeTruthy();
  });

  test('personskift nulstiller alt: tilføj-formularen er lukket og tom, når man kommer tilbage', async () => {
    render(<App />);
    skriv(await aabnTilfoej(), '1705');
    skriv(within(screen.getByRole('group', { name: 'Ny oplysning' })).getByPlaceholderText('fx »nr. 5«'), 'Opdigtet note');
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    fireEvent.click(await screen.findByRole('link', { name: /Anna Eksempel/ }));
    await foldUd();
    expect(screen.queryByPlaceholderText('Værdi')).toBeNull();
    expect(val(await aabnTilfoej())).toBe('');
    expect(noegler()).toEqual([]);
  });
});

describe('en formular, hvis genstand er væk efter genindlæsningen', () => {
  const andenSkrivning = async () => {
    live();
    fireEvent.click(screen.getAllByRole('button', { name: 'klar' })[0]);
    await waitFor(() => expect(mocks.fetchPersonEvidence).toHaveBeenCalledTimes(2));
    await iRo();
  };
  test('rettelse af en slettet oplysning lukkes, og den ændrede tekst nævnes', async () => {
    render(<App />);
    skriv(await aabnRet(), '1703');
    mocks.fetchPersonEvidence.mockResolvedValue(evidens(oplysning(-32, '1704')));
    await andenSkrivning();
    expect(screen.queryByText('Gem ændring')).toBeNull();
    expect((await screen.findByRole('dialog')).textContent).toContain('1703');
    expect(noegler()).toEqual([]);
  });
  test('en urørt rettelse af en slettet oplysning lukkes uden besked', async () => {
    render(<App />);
    await aabnRet();
    mocks.fetchPersonEvidence.mockResolvedValue(evidens(oplysning(-32, '1704')));
    await andenSkrivning();
    expect(screen.queryByText('Gem ændring')).toBeNull();
    expect(screen.queryByRole('dialog')).toBeNull();
  });
  test('en historie, der er væk, lukkes, og teksten nævnes', async () => {
    render(<App />);
    skriv(await aabnHistorie(1), 'Påbegyndt tekst');
    mocks.fetchStoriesForPerson.mockResolvedValue([historie(-81, 'Opdigtet historie', 'Gammel historietekst')]);
    await andenSkrivning();
    expect((await screen.findByRole('dialog')).textContent).toContain('Påbegyndt tekst');
    expect(noegler()).toEqual([]);
  });
});

describe('et medlem får ingen besked om lukkede formularer (M5)', () => {
  test.each([
    ['oplysning', async () => { skriv(await aabnRet(), '1703'); mocks.fetchPersonEvidence.mockResolvedValue(evidens(oplysning(-32, '1704'))); }, 'Gem ændring'],
    ['historie', async () => { skriv(await aabnHistorie(1), 'Påbegyndt tekst'); mocks.fetchStoriesForPerson.mockResolvedValue([historie(-81, 'Opdigtet historie', 'Gammel historietekst')]); }, 'Gem historie'],
  ] as const)('%s', async (_navn, forbered, gemKnap) => {
    mocks.currentSession.mockResolvedValue({ ...session, role: 'medlem' });
    render(<App />);
    await forbered();
    expect(screen.getByText(gemKnap)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Slå fra' })); // et medlem starter i øvetilstand (#552)
    // Mocken følger det sendte, så en anden skrivning i øvetilstand ikke kan ligne en gemt.
    mocks.submitChange.mockImplementation(async (_c: unknown, o: { dryRun: boolean }) => svar(o.dryRun));
    fireEvent.click(screen.getAllByRole('button', { name: 'klar' })[0]);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: false });
    await waitFor(() => expect(mocks.fetchPersonEvidence).toHaveBeenCalledTimes(2));
    await iRo();
    expect(screen.queryByText(gemKnap)).toBeNull();
    expect(screen.queryByRole('dialog')).toBeNull();
  });
});

describe('et sent svar for A rører ikke B', () => {
  test('A gemmes, mens redaktøren er på B med en påbegyndt formular', async () => {
    mocks.fetchPersonEvidence.mockImplementation(async () => HELE());
    render(<App />);
    skriv(await aabnRet(), '1703');
    const svaret = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svaret.loefte);
    fireEvent.click(screen.getByText('Gem ændring'));
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    await screen.findByText('id -2');
    await iRo(); // B's formularer nulstilles lidt efter, at B er tegnet
    skriv(await aabnTilfoej(), '1799');
    const hentet = mocks.fetchPersonEvidence.mock.calls.length;
    await act(async () => { svaret.loes(svar(false)); });
    await iRo();
    expect(sti()).toBe('/redaktion/person/-2');
    expect(val(screen.getByPlaceholderText('Værdi'))).toBe('1799');
    expect(noegler()).toEqual(['oplysning:tilfoej:5']);
    expect(mocks.fetchPersonEvidence.mock.calls.length).toBe(hentet);
  });
});

describe('historielisten er aldrig ældre end det sidst gemte (I2)', () => {
  const privat = () => screen.getByRole('checkbox', { name: /Privat/ }) as HTMLInputElement;
  const historier = (over: Record<string, unknown> = {}) => [{ ...historie(-81, 'Opdigtet historie', 'Gammel historietekst'), ...over }, historie(-82, 'Anden historie', 'Anden tekst')];
  const ventSendt = (antal: number) => waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(antal));
  const FORAELDET = /Ændringen er gemt, men .* kan være forældet/;

  test('»Redigér« før hentningen svarer åbner den gemte tekst', async () => {
    render(<App />);
    skriv(await aabnHistorie(), 'Ny historietekst');
    live();
    mocks.fetchStoriesForPerson.mockReturnValue(new Promise(() => {}));
    klik('Gem historie');
    await waitFor(() => expect(screen.queryByPlaceholderText(/Omskriv til en minihistorie/)).toBeNull());
    expect(screen.getByText('Ny historietekst')).toBeTruthy();
    fireEvent.click(screen.getAllByRole('button', { name: 'Redigér' })[0]);
    expect(val(historieFelt())).toBe('Ny historietekst');
  });

  test('privat gemt og hentningen fejler: det siges, »Privat« er slået til, og at slå det fra spørger', async () => {
    mocks.fetchStoriesForPerson.mockResolvedValueOnce(historier({ status: 'publiceret' })).mockRejectedValue(new Error('opdigtet hentefejl'));
    render(<App />);
    await aabnHistorie();
    fireEvent.click(privat());
    live();
    klik('Gem historie');
    klik('Skjul historien');
    expect((await screen.findByText(FORAELDET)).textContent).toContain('opdigtet hentefejl');
    await waitFor(() => expect(screen.queryByPlaceholderText(/Omskriv til en minihistorie/)).toBeNull());
    fireEvent.click(screen.getAllByRole('button', { name: 'Redigér' })[0]);
    expect(privat().checked).toBe(true);
    fireEvent.click(privat());
    const foer = mocks.submitChange.mock.calls.length;
    klik('Gem historie');
    expect(await screen.findByRole('dialog', { name: 'Vis historien for læserne?' })).toBeTruthy();
    expect(mocks.submitChange).toHaveBeenCalledTimes(foer);
  });

  test('publicér med åben editor og fejlet hentning: skift af »Privat« spørger', async () => {
    mocks.fetchStoriesForPerson.mockResolvedValueOnce(historier()).mockRejectedValue(new Error('opdigtet hentefejl'));
    render(<App />);
    await aabnHistorie();
    live();
    fireEvent.click(screen.getAllByRole('button', { name: 'publiceret' })[0]);
    klik('Vis historien');
    await ventSendt(1);
    await screen.findByText(FORAELDET);
    fireEvent.click(privat());
    klik('Gem historie');
    expect(await screen.findByRole('dialog', { name: 'Skjul historien for læserne?' })).toBeTruthy();
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
  });

  test('statusskift i øvetilstand ændrer ikke listen', async () => {
    render(<App />);
    await aabnHistorie();
    await slaaOevetilstandTil();
    oeve();
    fireEvent.click(screen.getAllByRole('button', { name: 'publiceret' })[0]);
    klik('Vis historien');
    await ventSendt(1);
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    await iRo();
    fireEvent.click(privat());
    klik('Gem historie');
    await ventSendt(2); // stadig en kladde: intet spørgsmål
  });

  // Runde 2: historien gemmes, men kilderne fejler. Så er kilderne ikke gemt, heller ikke når redaktøren ikke har rørt dem.
  const kildefejl = async () => {
    mocks.submitChange.mockImplementation(async (c: { art: string }) => {
      if (c.art === 'setStoryKilder') throw new Error('opdigtet kildefejl');
      return svar(false, c.art === 'opretStory' ? -83 : undefined);
    });
    klik('Gem historie');
    fireEvent.click(within(await screen.findByRole('dialog', { name: /Gem historiekilder fejlede/ })).getByRole('button', { name: 'Luk' }));
    await iRo();
  };
  const kilde = () => (screen.queryByPlaceholderText('Side') as HTMLInputElement | null)?.value;
  const naesteGemSenderKilden = async (storyId: number) => {
    mocks.submitChange.mockClear().mockResolvedValue(svar(false));
    klik('Gem historie');
    await waitFor(() => expect(noegler()).toEqual([]));
    expect(mocks.submitChange.mock.calls.map(([c]) => c.art)).toEqual(['redigerStory', 'setStoryKilder']);
    expect(mocks.submitChange.mock.calls[1][0]).toMatchObject({ storyId, kilder: [{ sourceId: -61, side: '5' }] });
  };
  const aabnForudfyldt = async () => {
    mocks.fetchHaendelserForPerson.mockResolvedValue([{ id: -41, klausul: 'Opdigtet hændelse', kategori: 'ANDET', dato: { min: '1701-01-01', max: '1701-12-31', qualifier: null, raw: '1701' },
      feedStatus: 'kandidat', narrativeId: null, spanStart: null, spanLaengde: null, factId: null, relationId: null, sourceId: -61, sourceTitel: 'Opdigtet bog', side: '5' }]);
    render(<App />);
    fireEvent.click(await screen.findByRole('button', { name: '+ Historie' }));
    expect(kilde()).toBe('5');
    live();
  };
  // Historien er gemt: stod formularen åben, ville næste »Gem« oprette den igen. Kilden, der mangler, nævnes i vinduet.
  test('ny historie uden gyldigt id fra basen: den kaldes gemt, editoren lukker, og kilden, der ikke blev gemt, nævnes', async () => {
    await aabnForudfyldt();
    mocks.submitChange.mockResolvedValue(svar(false));
    klik('Gem historie');
    const vindue = await screen.findByRole('dialog', { name: 'Ændringen er gemt' });
    expect(vindue.textContent).toMatch(/kilderne er ikke gemt.*s\. 5/);
    expect(noegler()).toEqual([]);
    expect(screen.queryByRole('button', { name: 'Gem historie' })).toBeNull();
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
  });
  test('ny historie med forudfyldt kilde, kun kilderne fejler: kilden står og er ugemt, og næste gem sender den (N1)', async () => {
    await aabnForudfyldt();
    mocks.fetchStoriesForPerson.mockResolvedValue([...historier(), historie(-83, '', 'Opdigtet hændelse')]); // gemt uden kilder
    await kildefejl();
    expect(kilde()).toBe('5');
    expect(noegler()).toEqual(['historie:-83']);
    await naesteGemSenderKilden(-83);
  });
  test('eksisterende historie med urørt kilde, kun kilderne fejler: kilden er ugemt, også når serveren svarer med en anden (N1)', async () => {
    mocks.fetchStoriesForPerson.mockResolvedValue(historier({ kilder: [{ sourceId: -61, side: '5' }] }));
    render(<App />);
    skriv(await aabnHistorie(), 'Ny historietekst');
    live();
    mocks.fetchStoriesForPerson.mockResolvedValue(historier({ tekst: 'Ny historietekst', kilder: [{ sourceId: -61, side: '9' }] }));
    await kildefejl();
    expect(kilde()).toBe('5');
    expect(noegler()).toEqual(['historie:-81']);
    await naesteGemSenderKilden(-81);
  });
  test.each([['alt er gemt', false], ['kun kilderne fejler', true]])('gem på A, til B og tilbage, før listen er hentet (%s): historien gøres ikke til en kladde, og hele listen kommer (N3)', async (_navn, fejler) => {
    mocks.fetchStoriesForPerson.mockResolvedValue(historier({ status: 'publiceret' }));
    render(<App />);
    skriv(await aabnHistorie(), 'Ny historietekst');
    live();
    const svaret = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svaret.loefte);
    if (fejler) mocks.submitChange.mockRejectedValueOnce(new Error('opdigtet kildefejl'));
    klik('Gem historie');
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    await screen.findByText('id -2');
    const ny = udsat<unknown>();
    mocks.fetchStoriesForPerson.mockReset().mockReturnValueOnce(new Promise(() => {})).mockReturnValueOnce(ny.loefte);
    fireEvent.click(screen.getByRole('link', { name: /Anna Eksempel/ }));
    await waitFor(() => expect(mocks.fetchStoriesForPerson).toHaveBeenCalledTimes(1));
    await act(async () => { svaret.loes(svar(false)); });
    await iRo();
    expect(screen.queryByText('Ny historietekst')).toBeNull(); // dens status kendes ikke endnu
    expect(mocks.fetchStoriesForPerson).toHaveBeenCalledTimes(2);
    await act(async () => { ny.loes(historier({ status: 'publiceret', tekst: 'Ny historietekst' })); });
    expect(screen.getByText('Anden tekst')).toBeTruthy();
    if (fejler) fireEvent.click(within(screen.getByRole('dialog', { name: /fejlede/ })).getByRole('button', { name: 'Luk' }));
    fireEvent.click(screen.getAllByRole('button', { name: 'Redigér' })[0]);
    fireEvent.click(privat());
    klik('Gem historie');
    expect(await screen.findByRole('dialog', { name: 'Skjul historien for læserne?' })).toBeTruthy();
  });

  const fortryd = async () => {
    live();
    fireEvent.click(await screen.findByRole('button', { name: 'Fortryd' }));
    await ventSendt(1);
    await iRo();
  };
  const HISTORIK = { saet: [saet({ id: 900001, poster: [post_(-1)] })], naeste_foer_id: null };
  test('»Fortryd« med en urørt, åben historie viser den genskabte tekst, og den er ikke ugemt', async () => {
    mocks.hentHistorik.mockResolvedValue(HISTORIK);
    render(<App />);
    await aabnHistorie();
    mocks.fetchStoriesForPerson.mockResolvedValue(historier({ tekst: 'Genskabt tekst' }));
    await fortryd();
    expect(val(historieFelt())).toBe('Genskabt tekst');
    expect(noegler()).toEqual([]);
  });
  test('»Fortryd« med en ændret historie: teksten står, og de urørte felter følger serveren', async () => {
    mocks.hentHistorik.mockResolvedValue(HISTORIK);
    render(<App />);
    skriv(await aabnHistorie(), 'Påbegyndt');
    mocks.fetchStoriesForPerson.mockResolvedValue(historier({ tekst: 'Genskabt tekst', privat: true }));
    await fortryd();
    expect(val(historieFelt())).toBe('Påbegyndt');
    expect(privat().checked).toBe(true);
    expect(noegler()).toEqual(['historie:-81']);
  });

  test('Kvalitetsark med »Forlad« under et gem: tilbage på listen står den gemte tekst', async () => {
    render(<App />);
    skriv(await aabnHistorie(), 'Ny historietekst');
    live();
    const svaret = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svaret.loefte);
    const hentet = mocks.fetchStoriesForPerson.mock.calls.length;
    klik('Gem historie');
    klik('Kvalitetsark');
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    await screen.findByText('Personers OCR-kvalitetsark');
    mocks.fetchStoriesForPerson.mockResolvedValue(historier({ tekst: 'Ny historietekst' }));
    await act(async () => { svaret.loes(svar(false)); });
    klik('Liste'); // personen åbnes igen og hentes forfra
    await waitFor(() => expect(mocks.fetchStoriesForPerson.mock.calls.length).toBe(hentet + 1));
    expect(await screen.findByText('Ny historietekst')).toBeTruthy();
    expect(screen.queryByText('Gammel historietekst')).toBeNull();
  });

  test('et sent gem for A rører ikke B\'s liste', async () => {
    render(<App />);
    skriv(await aabnHistorie(), 'Ny historietekst');
    live();
    const svaret = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svaret.loefte);
    klik('Gem historie');
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    await screen.findByText('id -2');
    const hentet = mocks.fetchStoriesForPerson.mock.calls.length;
    await act(async () => { svaret.loes(svar(false)); });
    await iRo();
    expect(mocks.fetchStoriesForPerson.mock.calls.length).toBe(hentet);
    expect(screen.queryByText('Ny historietekst')).toBeNull();
  });

  test('en oplysning er gemt, men hentningen fejler: det siges, og »Hent igen« fjerner beskeden', async () => {
    render(<App />);
    skriv(await aabnRet(), '1703');
    live();
    mocks.fetchPersonEvidence.mockRejectedValueOnce(new Error('opdigtet hentefejl')).mockResolvedValue(evidens(oplysning(-31, '1703')));
    fireEvent.click(screen.getByText('Gem ændring'));
    await screen.findByText(FORAELDET);
    klik('Hent igen');
    await screen.findByText('1 oplysning');
    expect(screen.queryByText(FORAELDET)).toBeNull();
  });
});

describe('skift uden navigation spørger', () => {
  const VEJE: Record<string, { forbered: () => Promise<unknown>; gaa: () => void; tekst: () => string; ny: string; efter: () => Promise<unknown> | unknown }> = {
    'Liste/Kvalitetsark': { forbered: async () => skriv(await aabnHistorie(), 'Ugemt'), gaa: () => klik('Kvalitetsark'), tekst: () => val(historieFelt()), ny: 'Ugemt',
      efter: () => screen.findByText('Personers OCR-kvalitetsark') },
    udgavefane: { forbered: async () => { act(() => navigate('/redaktion/slaegt/-7')); skriv(await aabnSlaegt(), 'Ugemt'); }, gaa: () => fireEvent.click(screen.getByText('DAA 1902')),
      tekst: () => val(document.querySelector('textarea')!), ny: 'Ugemt', efter: () => waitFor(() => expect(val(document.querySelector('textarea')!)).toBe('Linjens anden tekst')) },
    'celle i kvalitetsark': { forbered: async () => { klik('Kvalitetsark'); fireEvent.click(await screen.findByRole('button', { name: 'Anna Eksempel' })); skriv(await screen.findByLabelText('Ny værdi'), 'Ugemt'); },
      gaa: () => fireEvent.click(screen.getByRole('button', { name: 'Bent Eksempel' })), tekst: () => val(screen.getByLabelText('Ny værdi')), ny: 'Ugemt',
      efter: () => waitFor(() => expect(val(screen.getByLabelText('Ny værdi'))).toBe('Bent Eksempel')) },
    'anden oplysning': { forbered: async () => skriv(await aabnRet(), '1703'), gaa: () => fireEvent.click(screen.getByTitle('Ret læsefejl')), tekst: () => val(screen.getByPlaceholderText('Værdi')), ny: '1703',
      efter: () => { expect(screen.queryByText('Gem ændring')).toBeNull(); expect(screen.getByText('Gem rettelse')).toBeTruthy(); } },
    'anden historie': { forbered: async () => skriv(await aabnHistorie(), 'Ugemt'), gaa: () => fireEvent.click(screen.getAllByRole('button', { name: 'Redigér' })[1]), tekst: () => val(historieFelt()), ny: 'Ugemt',
      efter: () => expect(val(historieFelt())).toBe('Anden tekst') },
    'anden familieformular': { forbered: async () => { act(() => navigate('/redaktion/family/-8')); fireEvent.click(await screen.findByRole('button', { name: 'Ret vielse 1702' })); skriv(screen.getByLabelText('Dato'), '1703'); },
      gaa: () => klik('+ Tilføj skilsmisse'), tekst: () => val(screen.getByLabelText('Dato')), ny: '1703',
      efter: () => { expect(screen.queryByRole('group', { name: 'Ret vielse' })).toBeNull(); expect(screen.getByRole('group', { name: 'Ny skilsmisse' })).toBeTruthy(); expect(val(screen.getByLabelText('Dato'))).toBe(''); } },
  };
  test.each(['Liste/Kvalitetsark', 'udgavefane', 'celle i kvalitetsark', 'anden oplysning', 'anden historie', 'anden familieformular'])('%s spørger ved ugemt tekst', async (navn) => {
    const { forbered, gaa, tekst, ny, efter } = VEJE[navn];
    render(<App />);
    await screen.findByText('id -1');
    await forbered();
    gaa();
    await findUgemtDialog();
    klik('Bliv');
    expect(tekst()).toBe(ny);
    expect(noegler()).toHaveLength(1);
    gaa();
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    await efter();
    expect(noegler()).toEqual([]);
  });

  test('åbning af en anden oplysning spørger ikke om en ugemt historie', async () => {
    render(<App />);
    skriv(await aabnHistorie(), 'Ugemt');
    await aabnRet();
    expect(ugemtDialog()).toBeNull();
    expect(val(historieFelt())).toBe('Ugemt');
  });

  test('den gemte tekst står der, når man går til en anden fane og tilbage, før fanerne er hentet igen', async () => {
    navigate('/redaktion/slaegt/-7');
    render(<App />);
    skriv(await aabnSlaegt(), 'Linjens nye tekst');
    live();
    mocks.fetchNarrativer.mockReturnValue(new Promise(() => {}));
    fireEvent.click(screen.getByText('Gem narrativ'));
    await waitFor(() => expect(noegler()).toEqual([]));
    await iRo();
    fireEvent.click(screen.getByText('DAA 1902'));
    fireEvent.click(screen.getByText('DAA 1901'));
    expect(val(document.querySelector('textarea')!)).toBe('Linjens nye tekst');
  });

  test('»+ Ny udgave« igen rydder ikke en påbegyndt ny udgave', async () => {
    navigate('/redaktion/slaegt/-7');
    render(<App />);
    await aabnSlaegt();
    fireEvent.click(screen.getByText('+ Ny udgave'));
    skriv(screen.getByPlaceholderText('Titel'), 'Opdigtet udgave');
    fireEvent.click(screen.getByText('+ Ny udgave'));
    expect(val(screen.getByPlaceholderText('Titel'))).toBe('Opdigtet udgave');
  });

  test('en oprettet udgave skifter først fane, når en ugemt tekst er forladt', async () => {
    navigate('/redaktion/slaegt/-7');
    render(<App />);
    skriv(await aabnSlaegt(), 'Ugemt');
    fireEvent.click(screen.getByText('+ Ny udgave'));
    skriv(screen.getByPlaceholderText('Titel'), 'Opdigtet udgave');
    live();
    mocks.submitChange.mockResolvedValue(svar(false, -63));
    fireEvent.click(screen.getByText('Opret'));
    await findUgemtDialog();
    klik('Bliv');
    expect(val(document.querySelector('textarea')!)).toBe('Ugemt');
    expect(noegler()).toEqual(['narrativ:tekst:lineage:-7:-61']);
    expect(screen.queryByPlaceholderText('Titel')).toBeNull();
  });

  test('linjelisten ankommer sent: teksten om »Generelt« hentes ikke igen oven i en kladde', async () => {
    const linjer = udsat<unknown>();
    mocks.fetchLineages.mockReturnValue(linjer.loefte);
    navigate('/redaktion/slaegt/generelt');
    render(<App />);
    skriv(await aabnSlaegt(), 'Ugemt');
    await act(async () => { linjer.loes([{ id: -7, kode: 'X', navn: 'Eksempellinjen' }]); });
    await iRo();
    expect(val(document.querySelector('textarea')!)).toBe('Ugemt');
  });
});

describe('kvalitetsark', () => {
  const iPanelet = async () => {
    render(<App />);
    await screen.findByText('id -1');
    klik('Kvalitetsark');
    fireEvent.click(await screen.findByRole('button', { name: 'Anna Eksempel' }));
    return screen.findByLabelText('Ny værdi');
  };
  test('»Åbn person« for samme person spørger om panelets tekst, før arket lukkes (punkt f)', async () => {
    skriv(await iPanelet(), 'Ugemt');
    const aabn = () => fireEvent.click(screen.getAllByRole('link', { name: /\d+ (titler|familie|relationer)/ })[0]);
    aabn();
    await findUgemtDialog();
    klik('Bliv');
    expect(val(screen.getByLabelText('Ny værdi'))).toBe('Ugemt');
    aabn();
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    await screen.findByText('id -1');
    expect(screen.queryByText('Personers OCR-kvalitetsark')).toBeNull();
  });
  test('»Genindlæs« uden den valgte person: panelet lukker, og den ugemte rettelse nævnes', async () => {
    skriv(await iPanelet(), 'Ugemt');
    mocks.fetchPersonKvalitetsark.mockResolvedValue([kvRaekke('-2', 'Bent Eksempel')]);
    klik('Genindlæs');
    expect((await screen.findByRole('dialog')).textContent).toContain('OCR-rettelse: Navn (Anna Eksempel): Ugemt');
    expect(noegler()).toEqual([]);
  });
  test('en sen fejl fra den forrige celle vises ikke ved den nye', async () => {
    skriv(await iPanelet(), 'Ugemt');
    const svaret = udsat<unknown>();
    mocks.retOcrFelt.mockReturnValueOnce(svaret.loefte);
    klik('Gem OCR-rettelse');
    fireEvent.click(screen.getByRole('button', { name: 'Bent Eksempel' }));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    await act(async () => { svaret.afvis(new Error('opdigtet fejl')); });
    const panel = screen.getByLabelText('Ny værdi').closest('aside') ?? screen.getByLabelText('Ny værdi').closest('section')!;
    expect(within(panel as HTMLElement).queryByRole('alert')).toBeNull();
    expect(await screen.findByRole('dialog')).toBeTruthy(); // fejlen siges i et vindue
  });
});

test('filter_bevarer_formular: et filter i listen spørger ikke, og den ugemte tekst står', async () => {
  render(<App />);
  skriv(await aabnRet(), '1703');
  fireEvent.change(screen.getByRole('combobox', { name: 'Filter' }), { target: { value: 'privat' } });
  expect(window.location.search).toBe('?filter=privat');
  expect(ugemtDialog()).toBeNull();
  expect(val(screen.getByPlaceholderText('Værdi'))).toBe('1703');
});

test('ugemt_spoerger_ved_naeste', async () => {
  navigate('/redaktion/person', { replace: true });
  render(<App />);
  fireEvent.click(await screen.findByRole('link', { name: /Anna Eksempel/ }));
  skriv(await aabnRet(), '1703');
  klik('Næste');
  await findUgemtDialog();
  expect(sti()).toBe('/redaktion/person/-1');
  klik('Forlad uden at gemme');
  await screen.findByText('id -2');
});

describe('fortrudt publicering', () => {
  const historik = (ref: string) => ({ saet: [saet({ id: 900001, handling: null, poster: [post_(-1)], tekstpublicering: [{ event_id: `opdigtet-${ref}`,
    event_type: 'published', source_record_ref: `ref-${ref}`, legacy_publication_ref: null, kan_fortrydes: true, blokering: null }] })], naeste_foer_id: null });
  const efter = (key: string) => mocks.fetchPersonNarrativeRecords.mockResolvedValue(poster(
    post('A', 'A gammel', key === 'A' ? { stateSha256: nySha } : {}), post('B', key === 'B' ? 'B fortrudt' : 'B gammel', key === 'B' ? { stateSha256: nySha } : {})));

  test('fortrudt publicering af kildepost B bevarer kladden i kildepost A', async () => {
    mocks.hentHistorik.mockResolvedValue(historik('B'));
    render(<App />);
    await screen.findByLabelText('Tekst for Post A');
    skriv(kildepost('A'), 'A ugemt');
    live();
    mocks.submitChange.mockImplementation(async () => { efter('B'); return svar(false); });
    fireEvent.click(await screen.findByRole('button', { name: 'Fortryd' }));
    await waitFor(() => expect(val(kildepost('B'))).toBe('B fortrudt'));
    expect(val(kildepost('A'))).toBe('A ugemt');
    expect(ugemtDialog()).toBeNull();
    expect(noegler()).toEqual(['kildepost:-61:A']);
  });

  test('fortrudt publicering af kildepost A med kladde i A spørger først', async () => {
    mocks.hentHistorik.mockResolvedValue(historik('A'));
    render(<App />);
    await screen.findByLabelText('Tekst for Post A');
    skriv(kildepost('A'), 'A ugemt');
    live();
    mocks.submitChange.mockImplementation(async () => { efter('A'); return svar(false); });
    const fortryd = async () => {
      await waitFor(() => expect((screen.getByRole('button', { name: 'Fortryd' }) as HTMLButtonElement).disabled).toBe(false));
      klik('Fortryd');
      await findUgemtDialog();
    };
    await fortryd();
    klik('Bliv');
    expect(mocks.submitChange).not.toHaveBeenCalled();
    expect(val(kildepost('A'))).toBe('A ugemt');
    await fortryd();
    const hentet = mocks.hentHistorik.mock.calls.length;
    klik('Forlad uden at gemme');
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await waitFor(() => expect(val(kildepost('A'))).toBe('A gammel'));
    await waitFor(() => expect(mocks.hentHistorik.mock.calls.length).toBeGreaterThan(hentet)); // historikken hentes igen
    expect(noegler()).toEqual([]);
  });
});

describe('billedvinduet på en person', () => {
  const aabnBillede = async () => {
    mocks.fetchRedPersonMedia.mockResolvedValue([medie('-71', 'Opdigtet foto', { relationId: '-701' })]);
    mocks.fetchMediaFakta.mockResolvedValue(new Map([['-71', { fotograf: { factId: '-11', vaerdi: 'Opdigtet fotograf', dateMin: null, dateMax: null, dateQualifier: null, dateRaw: null } }]]));
    render(<App />);
    fireEvent.click(await screen.findByText('▤'));
    await screen.findByLabelText('Teknik');
  };
  test('fjern ét billedfelt lader ugemt tekst i de andre stå', async () => {
    await aabnBillede();
    skriv(screen.getByLabelText('Teknik'), 'Ugemt teknik');
    live();
    mocks.fetchMediaFakta.mockResolvedValue(new Map());
    klik('Fjern Fotograf');
    klik('Fjern oplysningen');
    await waitFor(() => expect(val(screen.getByLabelText('Fotograf'))).toBe(''));
    expect(val(screen.getByLabelText('Teknik'))).toBe('Ugemt teknik');
    expect(noegler()).toEqual(['billede:-71:teknik']);
  });
  test('gem af metadata lader vinduet og teksten i de andre sektioner stå', async () => {
    await aabnBillede();
    skriv(screen.getByLabelText('Teknik'), 'Ugemt teknik');
    skriv(screen.getByDisplayValue('Opdigtet foto'), 'Ny titel');
    live();
    mocks.fetchRedPersonMedia.mockResolvedValue([medie('-71', 'Ny titel', { relationId: '-701' })]);
    klik('Gem metadata');
    await waitFor(() => expect(noegler()).toEqual(['billede:-71:teknik']));
    await iRo();
    expect(val(screen.getByLabelText('Teknik'))).toBe('Ugemt teknik');
  });
  test('første felt gemt, næste fejler: et nyt Gem sender kun det, der mangler (punkt d)', async () => {
    await aabnBillede();
    skriv(screen.getByLabelText('Kilde-institution'), 'Opdigtet arkiv');
    skriv(screen.getByLabelText('Teknik'), 'Opdigtet teknik');
    live();
    mocks.submitChange.mockResolvedValueOnce(svar(false)).mockRejectedValueOnce(new Error('opdigtet fejl'));
    klik('Gem kilde & beskrivelse');
    await screen.findByRole('dialog', { name: /fejlede/ });
    await waitFor(() => expect(noegler()).toEqual(['billede:-71:teknik']));
    klik('Gem kilde & beskrivelse');
    await waitFor(() => expect(noegler()).toEqual([]));
    expect(mocks.submitChange.mock.calls.map(([c]) => c.payload.faktatype)).toEqual(['kilde_institution', 'teknik', 'teknik']);
  });
  test('luk spørger, når vinduet har ugemt tekst', async () => {
    await aabnBillede();
    skriv(screen.getByLabelText('Teknik'), 'Ugemt teknik');
    klik('×');
    await findUgemtDialog();
    klik('Bliv');
    expect(val(screen.getByLabelText('Teknik'))).toBe('Ugemt teknik');
    klik('×');
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    expect(screen.queryByLabelText('Teknik')).toBeNull();
  });
  test('»Fjern tilknytning« stiller ét spørgsmål, som nævner den ugemte tekst; den går først tabt, når billedet er fjernet (M4)', async () => {
    await aabnBillede();
    skriv(screen.getByLabelText('Teknik'), 'Ugemt teknik');
    const spoerg = async () => {
      klik('Fjern tilknytning');
      expect(ugemtDialog()).toBeNull();
      const d = await screen.findByRole('dialog', { name: 'Fjern billedet herfra?' });
      expect(d.textContent).toContain('Ugemt teknik');
      return d;
    };
    const staar = () => { expect(val(screen.getByLabelText('Teknik'))).toBe('Ugemt teknik'); expect(noegler()).toEqual(['billede:-71:teknik']); };
    fireEvent.click(within(await spoerg()).getByRole('button', { name: 'Annullér' }));
    staar();
    await slaaOevetilstandTil();
    oeve();
    await spoerg();
    klik('Fjern billedet'); // øvetilstand
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await iRo();
    staar();
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true })); // fra igen
    live();
    mocks.submitChange.mockRejectedValueOnce(new Error('opdigtet fejl'));
    await spoerg();
    klik('Fjern billedet');
    fireEvent.click(within(await screen.findByRole('dialog', { name: /fejlede/ })).getByRole('button', { name: 'Luk' }));
    staar();
    mocks.fetchRedPersonMedia.mockResolvedValue([]);
    await spoerg();
    klik('Fjern billedet');
    await waitFor(() => expect(screen.queryByLabelText('Teknik')).toBeNull());
    await iRo();
    expect(screen.queryByRole('dialog')).toBeNull(); // tabet er allerede godkendt
    expect(noegler()).toEqual([]);
  });
  test('er billedet væk efter genindlæsningen, lukkes vinduet, og de ugemte felter nævnes', async () => {
    await aabnBillede();
    skriv(screen.getByLabelText('Teknik'), 'Ugemt teknik');
    skriv(screen.getByDisplayValue('Opdigtet foto'), 'Ny titel');
    live();
    mocks.fetchRedPersonMedia.mockResolvedValue([]);
    klik('Gem metadata');
    await waitFor(() => expect(screen.queryByLabelText('Teknik')).toBeNull());
    const besked = (await screen.findByRole('dialog')).textContent;
    expect(besked).toContain('Teknik');
    expect(besked).toContain('Ugemt teknik'); // også teksten, så den kan skrives igen (M2)
    expect(noegler()).toEqual([]);
  });
});

describe('billedvinduet i mediebiblioteket', () => {
  const fakta = (vaerdi: string) => ({ licens: { factId: '-12', vaerdi, dateMin: null, dateMax: null, dateQualifier: null, dateRaw: null } });
  test('et andet billede starter ikke med det forriges felter', async () => {
    mocks.fetchMediaBibliotek.mockResolvedValue([medie('-71', 'Opdigtet foto'), medie('-72', 'Andet foto')]);
    mocks.fetchMediaFakta.mockResolvedValueOnce(new Map([['-71', fakta('Første licens')]])).mockReturnValue(new Promise(() => {}));
    navigate('/redaktion/media/-71');
    render(<App />);
    await screen.findByDisplayValue('Første licens');
    act(() => navigate('/redaktion/media/-72'));
    await screen.findByDisplayValue('Andet foto');
    expect(screen.queryByDisplayValue('Første licens')).toBeNull();
  });
  test('er billedet væk, når biblioteket hentes igen, nævnes de ugemte felter', async () => {
    navigate('/redaktion/media/-71');
    render(<App />);
    skriv(await screen.findByLabelText('Teknik'), 'Ugemt teknik');
    skriv(screen.getByDisplayValue('Opdigtet foto'), 'Ny titel');
    live();
    mocks.fetchMediaBibliotek.mockResolvedValue([]);
    klik('Gem metadata');
    const besked = (await screen.findByRole('dialog')).textContent;
    expect(besked).toContain('Teknik');
    expect(besked).toContain('Ugemt teknik'); // også teksten, så den kan skrives igen (M2)
    expect(noegler()).toEqual([]);
  });
});

describe('et medlem får ingen spørgsmål', () => {
  test('skriv i historie og kildepost, og gå videre', async () => {
    mocks.currentSession.mockResolvedValue({ ...session, role: 'medlem' });
    render(<App />);
    skriv(await aabnHistorie(), 'Påbegyndt');
    await screen.findByLabelText('Tekst for Post A');
    skriv(kildepost('A'), 'Påbegyndt');
    expect(noegler()).toEqual([]);
    fireEvent.click(screen.getByRole('link', { name: /Bent Eksempel/ }));
    expect(ugemtDialog()).toBeNull();
    expect(sti()).toBe('/redaktion/person/-2');
  });
});
