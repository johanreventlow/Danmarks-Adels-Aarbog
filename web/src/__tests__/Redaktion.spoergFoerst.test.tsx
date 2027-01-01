// @vitest-environment jsdom
// Opgave 4 (redaktion etape 1): redaktionen spørger, før noget slettes eller skifter synlighed. Hver handling i
// tabellen har samme form: klik → dialogen viser det, der skal ske, og intet er sendt; »Annullér« sender intet;
// bekræftelsen sender præcis ét kald for den post, der blev vist. Opdigtede data, negative id'er.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import { navigate } from '../router';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(), fetchStoriesForPerson: vi.fn(), fetchNarrativer: vi.fn(), fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(), fetchSammeSomLinks: vi.fn(), fetchRedPersonMedia: vi.fn(), fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(), fetchBarnFamilie: vi.fn(), fetchLineages: vi.fn(), fetchRedObjectMedia: vi.fn(),
  hentHistorik: vi.fn(), fetchMediaAnvendelse: vi.fn(), fetchMediaFakta: vi.fn(), loadModel: vi.fn(), submitChange: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner, fetchSources: mocks.fetchSources,
  fetchPersonEvidence: mocks.fetchPersonEvidence, fetchHaendelserForPerson: mocks.fetchHaendelserForPerson,
  fetchStoriesForPerson: mocks.fetchStoriesForPerson, fetchNarrativer: mocks.fetchNarrativer,
  fetchPersonFamilie: mocks.fetchPersonFamilie, fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchSammeSomLinks: mocks.fetchSammeSomLinks, fetchRedPersonMedia: mocks.fetchRedPersonMedia,
  fetchForaeldreUkendtMarkering: mocks.fetchForaeldreUkendtMarkering, fetchForaeldreSlot: mocks.fetchForaeldreSlot,
  fetchBarnFamilie: mocks.fetchBarnFamilie, fetchLineages: mocks.fetchLineages, fetchRedObjectMedia: mocks.fetchRedObjectMedia,
  fetchMediaAnvendelse: mocks.fetchMediaAnvendelse,
}));
vi.mock('../data/media', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/media')>()),
  fetchMediaFakta: mocks.fetchMediaFakta,
}));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()),
  hentHistorik: mocks.hentHistorik,
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';

const session: RedSession = { email: 'red@example.dk', role: 'redaktion', userId: 'u1' };
const pers = (id: string, navn: string, over: Partial<{ levende: boolean; privat: boolean }> = {}) =>
  ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false, ...over });
const svar = (dryRun = false) => ({ dryRun, call: { fn: 'x', args: {} }, direkte: true });

const medie = (id: string, relationId: string | undefined, titel: string) => ({
  id, relationId, slags: 'foto', titel, storagePath: 'x.jpg', kunstner: null, datering: null, rettighederStatus: 'ukendt',
  mimeType: 'application/pdf', byteSize: 100, bredde: 10, hoejde: 20, originalFilnavn: 'x.jpg', uploadStatus: 'klar',
  maaPubliceres: true, createdAt: null, primaer: false, sha256: `sha-${id}`, url: 'signed:large', thumbUrl: 'signed:thumb',
  antalAfbildet: 1, antalMentions: 0, koeer: [],
});
const anvendelse = {
  afbildet: [
    { type: 'person', id: '-1', navn: 'Anna Eksempel', relationId: 'r1', primaer: false, maerke: false },
    { type: 'estate', id: '-5', navn: 'Eksempelgård', relationId: 'r9', primaer: false, maerke: false },
  ],
  mentions: [{ kildeType: 'narrative', kildeId: '-60', subjektNavn: 'Bent Eksempel' }],
};
const oplysning = (over: Record<string, unknown> = {}) => ({
  assertionId: -31, vaerdi: '1702', erKonklusion: false, uforanderlig: false,
  kilder: [{ sourceId: -7, sourceUdgave: 'Eksempeludgaven', sideTrykt: '12' }], ...over,
});
const relation = (over: Record<string, unknown> = {}) => ({
  relationId: -1, art: 'hverv', objektType: 'organisation', objektId: '-11', navn: 'Eksempelembede', rolle: 'medlem',
  periode: '1700–1710', oprindelse: 'ingen', kildeTekst: null, ...over,
});
const FAMILIE = {
  somBarn: [],
  somPartner: [{
    familyId: '-10', type: 'vielse',
    // Som i mapFamilieRows: den viste person (-1, Anna) står ikke blandt partnerne, kun den anden part.
    partnere: [{ personId: '-3', navn: 'Clara Eksempel', aar: '', konfidens: null, ordinal: null }],
    boern: [
      { personId: '-4', navn: 'Dorte Eksempel', aar: '', rolle: 'barn', konfidens: null, ordinal: 1 },
      { personId: '-5', navn: 'Erik Eksempel', aar: '', rolle: 'barn', konfidens: null, ordinal: 2 },
    ],
  }],
};
const historie = (status: string) => ({
  id: -50, titel: 'Eksempelhistorie', tekst: 'Opdigtet tekst.', status, privat: false, publiceretDato: null,
  dato: { min: null, max: null, qualifier: null, raw: null }, haendelseId: null, factId: null, relationId: null,
  historicalEventId: null, kilder: [],
});

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/-1');
  mocks.currentSession.mockResolvedValue(session);
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel'), pers('-2', 'Bent Eksempel')]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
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
  mocks.fetchLineages.mockResolvedValue([]);
  mocks.fetchRedObjectMedia.mockResolvedValue([]);
  mocks.hentHistorik.mockResolvedValue({ saet: [], naeste_foer_id: null });
  mocks.fetchMediaAnvendelse.mockResolvedValue(anvendelse);
  mocks.fetchMediaFakta.mockResolvedValue(new Map([
    ['-42', { fotograf: { factId: '-77', vaerdi: 'Eksisterende Fotograf', dateMin: null, dateMax: null, dateQualifier: null, dateRaw: null } }]]));
  mocks.loadModel.mockResolvedValue(null);
  mocks.submitChange.mockResolvedValue(svar());
});

const klik = (hvad: string | RegExp | HTMLElement) =>
  fireEvent.click(hvad instanceof HTMLElement ? hvad : screen.getByRole('button', { name: hvad }));
const dialog = () => screen.findByRole('dialog');
const intetSendt = () => expect(mocks.submitChange).not.toHaveBeenCalled();
// Tekstindholdet (uden jest-dom): streng = indeholder; regex = matcher. Samlet blanktegn, så linjeskift ikke forstyrrer.
const harTekst = (el: HTMLElement, v: string | RegExp) => {
  const t = (el.textContent ?? '').replace(/\s+/g, ' ');
  if (typeof v === 'string') expect(t).toContain(v); else expect(t).toMatch(v);
};
const harIkkeTekst = (el: HTMLElement, v: string) => expect((el.textContent ?? '').replace(/\s+/g, ' ')).not.toContain(v);

// Åbner billedvinduet fra personens materiale, hvis det ikke allerede er åbent (rækkerne genåbner bekræftelsen flere gange).
const aabnBilledvindue = async () => {
  if (!screen.queryByText('Kilde og beskrivelse')) fireEvent.click(await screen.findByText('▤'));
  await screen.findByText('Kilde og beskrivelse');
};

// Samme form for alle rækker i tabellen (brief): klik spørger uden at sende; Annullér sender intet; bekræft sender ét kald.
type Raekke = {
  navn: string;
  opsaet: () => void;
  aabn: () => Promise<unknown> | unknown;
  titel: string; viser: (string | RegExp)[]; fortrydelse: string; knap: string;
  kald: Record<string, unknown>;
};
const RAEKKER: Raekke[] = [
  { navn: 'slet oplysning (sletOplysning)',
    opsaet: () => mocks.fetchPersonEvidence.mockResolvedValue({ koen: null, felter: { foedt: [{
      felt: 'foedt', faktatype: 'foedt', factId: -5, konklusionAssertionId: -31, uenig: false, stedId: null, stedNavn: null, oplysninger: [oplysning()] }] } }),
    aabn: async () => {
      const slet = () => screen.queryByRole('button', { name: /^Slet oplysningen 1702/ });
      if (!slet()) fireEvent.click(await screen.findByText('1 oplysning')); // folder feltet ud, hvis det ikke allerede er det
      klik(await screen.findByRole('button', { name: /^Slet oplysningen 1702/ }));
    },
    titel: 'Slet oplysningen?', viser: ['Født', '1702', /Eksempeludgaven, s\. 12/], fortrydelse: 'Kan fortrydes i kvitteringen og under Historik.',
    knap: 'Slet oplysning', kald: { art: 'sletOplysning', subjektType: 'person', subjektId: '-1', assertionId: '-31' } },
  { navn: 'fjern embede (sletRelation)',
    opsaet: () => mocks.fetchPersonRelationer.mockResolvedValue([relation()]),
    aabn: async () => klik(await screen.findByRole('button', { name: 'Fjern Eksempelembede · medlem · 1700–1710' })),
    titel: 'Fjern embedet?', viser: ['Eksempelembede', 'medlem', '1700–1710'], fortrydelse: 'Kan fortrydes under Historik.',
    knap: 'Fjern embedet', kald: { art: 'sletRelation', subjektType: 'person', subjektId: '-1', relationId: '-1', relationsart: 'embede' } },
  { navn: 'fjern gods (sletRelation)',
    opsaet: () => mocks.fetchPersonRelationer.mockResolvedValue([relation({ relationId: -2, art: 'gods', objektType: 'estate', navn: 'Eksempelgård', rolle: 'ejer', periode: '1720–1730' })]),
    aabn: async () => klik(await screen.findByRole('button', { name: 'Fjern Eksempelgård · ejer · 1720–1730' })),
    titel: 'Fjern godset?', viser: ['Eksempelgård', 'ejer', '1720–1730'], fortrydelse: 'Kan fortrydes under Historik.',
    knap: 'Fjern godset', kald: { art: 'sletRelation', subjektType: 'person', subjektId: '-1', relationId: '-2', relationsart: 'ejerforhold' } },
  { navn: 'fjern barn fra familien (sletFamilieLink)',
    opsaet: () => mocks.fetchPersonFamilie.mockResolvedValue(FAMILIE),
    aabn: async () => klik(await screen.findByRole('button', { name: 'Fjern Dorte Eksempel · barn' })),
    titel: 'Fjern barnet fra familien?', viser: ['Dorte Eksempel', 'Anna Eksempel', 'Clara Eksempel', 'Personen slettes ikke.'],
    fortrydelse: 'Kan fortrydes i historikken på barnets side.',
    knap: 'Fjern barnet', kald: { art: 'sletFamilieLink', subjektType: 'person', subjektId: '-1', familyId: '-10', personId: '-4', rolle: 'barn' } },
  { navn: 'fjern part fra forholdet (sletFamilieLink, partner)',
    opsaet: () => mocks.fetchPersonFamilie.mockResolvedValue(FAMILIE),
    aabn: async () => fireEvent.click((await screen.findAllByTitle('Fjern part fra forholdet'))[0]),
    titel: 'Fjern Clara Eksempel fra forholdet?', viser: ['2 barn/børn i dette forhold mister Clara Eksempel som forælder.', 'Personen slettes ikke'],
    fortrydelse: 'Kan fortrydes i historikken på partnerens side.',
    knap: 'Fjern parten', kald: { art: 'sletFamilieLink', subjektType: 'person', subjektId: '-1', familyId: '-10', personId: '-3', rolle: 'partner' } },
  { navn: 'fjern forholdet (sletFamilie)',
    opsaet: () => mocks.fetchPersonFamilie.mockResolvedValue({ somBarn: [], somPartner: [{ ...FAMILIE.somPartner[0], boern: [] }] }),
    aabn: async () => klik(await screen.findByRole('button', { name: 'Fjern forholdet' })),
    titel: 'Fjern forholdet?', viser: ['Anna Eksempel og Clara Eksempel', 'Personerne slettes ikke.', 'bogens forhold bliver stående'],
    fortrydelse: 'Kan fortrydes i kvitteringen og under Historik.',
    knap: 'Fjern forholdet', kald: { art: 'sletFamilie', subjektType: 'person', subjektId: '-1', familyId: '-10' } },
  { navn: 'samme person (fjernSammeSom)',
    opsaet: () => mocks.fetchSammeSomLinks.mockResolvedValue([{ relationId: '-20', retning: 'alias', modpartId: '-2' }]),
    aabn: async () => klik(await screen.findByRole('button', { name: /^Fjern Bent Eksempel/ })),
    titel: 'Er det ikke samme person?', viser: ['Anna Eksempel (id -1)', 'Bent Eksempel (id -2)'], fortrydelse: 'Kan fortrydes under Historik.',
    knap: 'Fjern linket', kald: { art: 'fjernSammeSom', subjektType: 'person', subjektId: '-1', relationId: '-20' } },
  { navn: 'fjern billede fra galleriet (sletRelation)',
    opsaet: () => mocks.fetchRedPersonMedia.mockResolvedValue([medie('-42', 'r1', 'Testfoto')]),
    aabn: async () => klik(await screen.findByRole('button', { name: 'Fjern billedet Testfoto' })),
    titel: 'Fjern billedet herfra?', viser: ['Testfoto', 'Andre anvendelser er ikke kontrolleret.'], fortrydelse: 'Kan fortrydes under Historik.',
    knap: 'Fjern billedet', kald: { art: 'sletRelation', subjektType: 'person', subjektId: '-1', relationId: 'r1' } },
  { navn: 'fjern billedoplysning (tilbagetraekFakta, billedvinduet)',
    opsaet: () => mocks.fetchRedPersonMedia.mockResolvedValue([medie('-42', 'r1', 'Testfoto')]),
    aabn: async () => { await aabnBilledvindue(); klik(await screen.findByRole('button', { name: 'Fjern Fotograf' })); },
    titel: 'Fjern oplysningen fra siden?', viser: ['Fotograf', 'Eksisterende Fotograf'], fortrydelse: 'Kan fortrydes i kvitteringen og under Historik.',
    knap: 'Fjern oplysningen', kald: { art: 'tilbagetraekFakta', subjektType: 'person', subjektId: '-1', mediaId: '-42', factId: '-77' } },
  { navn: 'fjern billedets tilknytning (sletRelation, billedvinduet)',
    opsaet: () => mocks.fetchRedPersonMedia.mockResolvedValue([medie('-42', 'r1', 'Testfoto')]),
    aabn: async () => { await aabnBilledvindue(); klik(await screen.findByRole('button', { name: 'Fjern tilknytning' })); },
    titel: 'Fjern billedet herfra?', viser: ['Testfoto', 'Billedet har også 1 anden tilknytning og 1 omtale.', 'Omtaler fjernes ikke.'], fortrydelse: 'Kan fortrydes under Historik.',
    knap: 'Fjern billedet', kald: { art: 'sletRelation', subjektType: 'person', subjektId: '-1', relationId: 'r1' } },
  { navn: 'fjern forældre-ukendt (tilbagetraekFakta)',
    opsaet: () => mocks.fetchForaeldreUkendtMarkering.mockResolvedValue({ factId: -9001, assertionId: -9002, grade: 'forælder ukendt', kilde: null }),
    aabn: async () => klik(await screen.findByRole('button', { name: 'Fjern markeringen af forældre ukendt' })),
    titel: 'Fjern oplysningen fra siden?', viser: ['Forælder findes, men er ukendt for os'], fortrydelse: 'Kan fortrydes i kvitteringen og under Historik.',
    knap: 'Fjern oplysningen', kald: { art: 'tilbagetraekFakta', subjektType: 'person', subjektId: '-1', factId: '-9001' } },
  { navn: 'privat til (setPrivat)',
    opsaet: () => {},
    aabn: async () => klik(await screen.findByRole('button', { name: 'Privat' })),
    titel: 'Skjul personen for læserne?', viser: ['Anna Eksempel'], fortrydelse: 'Kan fortrydes i historikken.',
    knap: 'Skjul personen', kald: { art: 'setPrivat', subjektType: 'person', subjektId: '-1', payload: { privat: true } } },
  { navn: 'privat fra (setPrivat)',
    opsaet: () => mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel', { privat: true }), pers('-2', 'Bent Eksempel')]),
    aabn: async () => klik(await screen.findByRole('button', { name: 'Privat' })),
    titel: 'Kan læserne se personen?', viser: [/Levende personer kan fortsat være skjult/], fortrydelse: 'Kan fortrydes i historikken.',
    knap: 'Vis personen', kald: { art: 'setPrivat', subjektType: 'person', subjektId: '-1', payload: { privat: false } } },
  { navn: 'historie til publiceret (setStoryStatus)',
    opsaet: () => mocks.fetchStoriesForPerson.mockResolvedValue([historie('klar')]),
    aabn: async () => klik(await screen.findByRole('button', { name: 'publiceret' })),
    titel: 'Vis historien for læserne?', viser: ['Eksempelhistorie'], fortrydelse: 'Kan fortrydes i personens historik.',
    knap: 'Vis historien', kald: { art: 'setStoryStatus', subjektType: 'person', subjektId: '-1', storyId: -50, storyStatus: 'publiceret' } },
  { navn: 'historie fra publiceret (setStoryStatus)',
    opsaet: () => mocks.fetchStoriesForPerson.mockResolvedValue([historie('publiceret')]),
    aabn: async () => klik(await screen.findByRole('button', { name: 'kladde' })),
    titel: 'Skjul historien for læserne?', viser: ['Eksempelhistorie'], fortrydelse: 'Kan fortrydes i personens historik.',
    knap: 'Skjul historien', kald: { art: 'setStoryStatus', subjektType: 'person', subjektId: '-1', storyId: -50, storyStatus: 'kladde' } },
];

describe.each(RAEKKER)('spørg først — $navn', (r) => {
  beforeEach(() => r.opsaet());

  test('klik spørger, og intet er sendt', async () => {
    render(<Redaktion />);
    await r.aabn();
    const d = await dialog();
    intetSendt();
    expect(within(d).getByRole('heading', { name: r.titel })).toBeTruthy();
    for (const v of r.viser) harTekst(d, v);
    harTekst(d, r.fortrydelse);
    expect(within(d).getByRole('button', { name: r.knap })).toBeTruthy();
    expect(document.activeElement).toBe(within(d).getByRole('button', { name: 'Annullér' }));
  });

  test('Annullér og Escape sender intet og lukker', async () => {
    render(<Redaktion />);
    await r.aabn();
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Annullér' }));
    expect(screen.queryByRole('dialog')).toBeNull();
    await r.aabn();
    await dialog();
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
    intetSendt();
  });

  test('bekræftelsen sender præcis ét kald for den viste post', async () => {
    render(<Redaktion />);
    await r.aabn();
    fireEvent.click(within(await dialog()).getByRole('button', { name: r.knap }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject(r.kald);
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
  });
});

describe('spørg først — øvrige krav', () => {
  test('skift af person med åben dialog: dialogen er væk, og intet er sendt', async () => {
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: 'Privat' }));
    await dialog();
    act(() => navigate('/redaktion/person/-2'));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    intetSendt();
  });

  test('dobbeltklik på bekræftelsen sender ikke to gange', async () => {
    let frigiv: (v: unknown) => void = () => {};
    mocks.submitChange.mockImplementation(() => new Promise((res) => { frigiv = res; }));
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: 'Privat' }));
    const knap = within(await dialog()).getByRole('button', { name: 'Skjul personen' });
    fireEvent.click(knap);
    fireEvent.click(knap);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(within(screen.getByRole('dialog')).getByRole('button', { name: 'Annullér' })).toHaveProperty('disabled', true);
    await act(async () => { frigiv(svar()); });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
  });

  test('en fejlet skrivning viser fejlen og lukker bekræftelsen (run melder selv)', async () => {
    mocks.submitChange.mockRejectedValue(new Error('LEVENDE_UAENDRET'));
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: 'Privat' }));
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Skjul personen' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await waitFor(() => expect(screen.getAllByRole('dialog')).toHaveLength(1));
    expect(screen.queryByRole('button', { name: 'Skjul personen' })).toBeNull();
  });

  test('»Gør til konklusion« spørger ikke', async () => {
    mocks.fetchPersonEvidence.mockResolvedValue({ koen: null, felter: { foedt: [{
      felt: 'foedt', faktatype: 'foedt', factId: -5, konklusionAssertionId: -31, uenig: false, stedId: null, stedNavn: null,
      oplysninger: [oplysning({ erKonklusion: true }), oplysning({ assertionId: -32, vaerdi: '1703' })] }] } });
    render(<Redaktion />);
    fireEvent.click(await screen.findByText('2 oplysninger')); // folder feltet ud
    fireEvent.click(await screen.findByText('Gør til konklusion'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'setKonklusion', assertionId: '-32' });
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('et forhold med børn kan ikke fjernes', async () => {
    mocks.fetchPersonFamilie.mockResolvedValue(FAMILIE);
    render(<Redaktion />);
    await screen.findByText('Dorte Eksempel');
    expect(screen.queryByRole('button', { name: 'Fjern forholdet' })).toBeNull();
  });

  test('forholdets art: en eksisterende familie kan sættes til uden for ægteskab', async () => {
    mocks.fetchPersonFamilie.mockResolvedValue(FAMILIE);
    render(<Redaktion />);
    const valg = await screen.findByLabelText('Forholdets art') as HTMLSelectElement;
    expect(valg.selectedOptions[0].textContent).toBe('gift');
    fireEvent.change(valg, { target: { value: 'ugift union' } });
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'setFamilieType', familyId: '-10', payload: { type: 'ugift union' } });
  });

  test('sikkerhed på et barn spørger ikke', async () => {
    mocks.fetchPersonFamilie.mockResolvedValue(FAMILIE);
    render(<Redaktion />);
    fireEvent.click((await screen.findAllByTitle('formodet'))[0]);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'setFamilieKonfidens', konfidens: 'formodet' });
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('andre statusskift på en historie spørger ikke', async () => {
    mocks.fetchStoriesForPerson.mockResolvedValue([historie('klar')]);
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: 'kladde' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'setStoryStatus', storyStatus: 'kladde' });
    expect(screen.queryByRole('dialog')).toBeNull();
  });
});

describe('spørg først — billedets anvendelser', () => {
  test('antallet kommer kun fra det billede, der er åbent, og tæller ikke den relation, der fjernes', async () => {
    mocks.fetchRedPersonMedia.mockResolvedValue([medie('-42', 'r1', 'Testfoto')]);
    render(<Redaktion />);
    fireEvent.click(await screen.findByText('▤'));
    await screen.findByText('Eksempelgård'); // anvendelserne er hentet
    klik('Fjern tilknytning');
    // uden den, der fjernes, findes der én anden tilknytning (estate r9) og én omtale; omtalen fjernes ikke
    harTekst(await dialog(), 'Billedet har også 1 anden tilknytning og 1 omtale. Omtaler fjernes ikke.');
  });

  test('et andet billede end det åbne får ikke det åbne billedes antal', async () => {
    mocks.fetchRedPersonMedia.mockResolvedValue([medie('-42', 'r1', 'Testfoto'), medie('-43', 'r2', 'Andet foto')]);
    render(<Redaktion />);
    fireEvent.click((await screen.findAllByText('▤'))[0]);
    await screen.findByText('Eksempelgård');
    klik('Fjern billedet Andet foto');
    const d = await dialog();
    harTekst(d, 'Andre anvendelser er ikke kontrolleret.');
    harIkkeTekst(d, 'Billedet har også');
    harIkkeTekst(d, 'Billedet bruges ikke andre steder');
  });

  test('forældet eller manglende kontrol: »ikke kontrolleret«', async () => {
    mocks.fetchMediaAnvendelse.mockRejectedValue(new Error('timeout'));
    mocks.fetchRedPersonMedia.mockResolvedValue([medie('-42', 'r1', 'Testfoto')]);
    render(<Redaktion />);
    fireEvent.click(await screen.findByText('▤'));
    await screen.findByText(/Kunne ikke kontrollere anvendelser/);
    klik('Fjern tilknytning');
    harTekst(await dialog(), 'Andre anvendelser er ikke kontrolleret.');
  });

  test('ingen andre anvendelser siges ligeud', async () => {
    mocks.fetchMediaAnvendelse.mockResolvedValue({ afbildet: [anvendelse.afbildet[0]], mentions: [] });
    mocks.fetchRedPersonMedia.mockResolvedValue([medie('-42', 'r1', 'Testfoto')]);
    render(<Redaktion />);
    fireEvent.click(await screen.findByText('▤'));
    await screen.findByRole('button', { name: 'Fjern' }); // anvendelserne er hentet
    klik('Fjern tilknytning');
    harTekst(await dialog(), 'Billedet bruges ikke andre steder.');
  });
});

describe('spørg først — privat fra for en levende person', () => {
  test('forklarer, at levende personer fortsat kan være skjult', async () => {
    mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel', { privat: true, levende: true })]);
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: 'Privat' }));
    harTekst(await dialog(), 'Personen er markeret som levende og kan fortsat være skjult for læserne');
  });
});

// Et medlem starter i øvetilstand, så skrivningen svarer som en øvelse (#552).
const medlemSvar = () => mocks.submitChange.mockImplementation(async (_c: unknown, o: { dryRun: boolean }) => svar(o.dryRun));

describe('spørg først — kun for redaktionen (R1)', () => {
  beforeEach(() => {
    mocks.currentSession.mockResolvedValue({ email: 'medlem@example.dk', role: 'medlem', userId: 'u2' });
    medlemSvar();
  });

  test('Privat sender straks ét kald uden dialog', async () => {
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: 'Privat' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'setPrivat', payload: { privat: true } });
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('slet oplysning sender straks ét kald uden dialog', async () => {
    mocks.fetchPersonEvidence.mockResolvedValue({ koen: null, felter: { foedt: [{
      felt: 'foedt', faktatype: 'foedt', factId: -5, konklusionAssertionId: -31, uenig: false, stedId: null, stedNavn: null, oplysninger: [oplysning()] }] } });
    render(<Redaktion />);
    fireEvent.click(await screen.findByText('1 oplysning'));
    klik(await screen.findByRole('button', { name: /^Slet oplysningen 1702/ }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'sletOplysning', assertionId: '-31' });
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('fjern part og historiens status spørger heller ikke', async () => {
    mocks.fetchPersonFamilie.mockResolvedValue(FAMILIE);
    mocks.fetchStoriesForPerson.mockResolvedValue([historie('klar')]);
    render(<Redaktion />);
    fireEvent.click((await screen.findAllByTitle('Fjern part fra forholdet'))[0]);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    klik(await screen.findByRole('button', { name: 'publiceret' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
    expect(screen.queryByRole('dialog')).toBeNull();
  });
});

describe('spørg først — Vis historien siger forbeholdet (R2)', () => {
  test('grundforbeholdet står altid', async () => {
    mocks.fetchStoriesForPerson.mockResolvedValue([historie('klar')]);
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: 'publiceret' }));
    harTekst(await dialog(), 'Er historien eller personen skjult (privat, levende eller ikke publiceret), forbliver historien skjult for læserne.');
  });

  test('privat historie og levende, privat person nævnes hver for sig', async () => {
    mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel', { privat: true, levende: true })]);
    mocks.fetchStoriesForPerson.mockResolvedValue([{ ...historie('klar'), privat: true }]);
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: 'publiceret' }));
    const d = await dialog();
    harTekst(d, 'Historien er markeret privat og forbliver skjult for læserne.');
    harTekst(d, 'Personen er markeret privat, så historien forbliver skjult for læserne.');
    harTekst(d, 'Personen er markeret som levende, så historien kan fortsat være skjult for læserne.');
  });
});

describe('spørg først — antal tilknytninger og omtaler skelnes (R3)', () => {
  test('kun tilknytninger: ingen omtale-sætning', async () => {
    mocks.fetchMediaAnvendelse.mockResolvedValue({ afbildet: anvendelse.afbildet, mentions: [] });
    mocks.fetchRedPersonMedia.mockResolvedValue([medie('-42', 'r1', 'Testfoto')]);
    render(<Redaktion />);
    await aabnBilledvindue();
    await screen.findByText('Eksempelgård');
    klik('Fjern tilknytning');
    const d = await dialog();
    harTekst(d, 'Billedet har også 1 anden tilknytning.');
    harIkkeTekst(d, 'omtale');
  });

  test('flere af hver', async () => {
    mocks.fetchMediaAnvendelse.mockResolvedValue({
      afbildet: [...anvendelse.afbildet, { ...anvendelse.afbildet[1], id: '-6', navn: 'Prøvegård', relationId: 'r10' }],
      mentions: [anvendelse.mentions[0], { ...anvendelse.mentions[0], kildeId: '-61' }],
    });
    mocks.fetchRedPersonMedia.mockResolvedValue([medie('-42', 'r1', 'Testfoto')]);
    render(<Redaktion />);
    await aabnBilledvindue();
    await screen.findByText('Prøvegård');
    klik('Fjern tilknytning');
    harTekst(await dialog(), 'Billedet har også 2 andre tilknytninger og 2 omtaler. Omtaler fjernes ikke.');
  });
});

describe('spørg først — samme person viser årstal eller id (R4)', () => {
  test('årstal når de findes, ellers id', async () => {
    mocks.fetchRedaktionPersoner.mockResolvedValue([
      { ...pers('-1', 'Anna Eksempel'), aar: '1702–1760' }, { ...pers('-2', 'Bent Eksempel'), aar: '' }]);
    mocks.fetchSammeSomLinks.mockResolvedValue([{ relationId: '-20', retning: 'alias', modpartId: '-2' }]);
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: /^Fjern Bent Eksempel/ }));
    const d = await dialog();
    harTekst(d, 'Anna Eksempel (1702–1760)');
    harTekst(d, 'Bent Eksempel (id -2)');
  });
});

describe('spørg først — fjern part uden børn (R5)', () => {
  test('teksten siger kun, at tilknytningen fjernes', async () => {
    mocks.fetchPersonFamilie.mockResolvedValue({ somBarn: [], somPartner: [{ ...FAMILIE.somPartner[0], boern: [] }] });
    render(<Redaktion />);
    fireEvent.click((await screen.findAllByTitle('Fjern part fra forholdet'))[0]);
    const d = await dialog();
    harTekst(d, 'Personen slettes ikke — kun tilknytningen til dette forhold.');
    harIkkeTekst(d, 'mister');
  });
});

describe('spørg først — fjern part i øvetilstand og ved fejl', () => {
  const aabnFjernPart = async (oevetilstand = false) => {
    mocks.fetchPersonFamilie.mockResolvedValue(FAMILIE);
    render(<Redaktion />);
    if (oevetilstand) await slaaOevetilstandTil();
    fireEvent.click((await screen.findAllByTitle('Fjern part fra forholdet'))[0]);
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Fjern parten' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  };

  test('øvetilstand: kvitteringen siger, at intet er gemt, og bekræftelsen lukker', async () => {
    mocks.submitChange.mockResolvedValue(svar(true));
    await aabnFjernPart(true);
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    await waitFor(() => expect(screen.getByRole('status').textContent).toMatch(/Øvetilstand: ville/));
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Fjern parten' })).toBeNull());
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('fejl: fejlvinduet vises, og bekræftelsen lukker', async () => {
    mocks.submitChange.mockRejectedValue(new Error('LEVENDE_UAENDRET'));
    await aabnFjernPart();
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Fjern parten' })).toBeNull());
    expect(screen.getAllByRole('dialog')).toHaveLength(1);
    harTekst(screen.getByRole('dialog'), 'Fjern part fejlede');
  });
});

describe('spørg først — et medlems handling kan ikke give en uhåndteret fejl (småfund 2)', () => {
  test('en handling, der kaster, vises som fejl i stedet for at forsvinde', async () => {
    mocks.currentSession.mockResolvedValue({ email: 'medlem@example.dk', role: 'medlem', userId: 'u2' });
    // En fejl, hvis tekst ikke kan læses, får selv run() til at kaste (det sker i dens catch, uden for try).
    mocks.submitChange.mockRejectedValue({ get message(): string { throw new Error('ulæselig fejl'); } });
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: 'Privat' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    const d = await dialog();
    harTekst(d, 'Skjul personen fejlede');
    harTekst(d, 'ulæselig fejl');
  });
});

describe('spørg først — billedvinduet (opgave 5)', () => {
  test('»Slet billede« spørger i Arbejdsbords dialog, og Escape lukker kun dialogen', async () => {
    mocks.fetchRedPersonMedia.mockResolvedValue([medie('-42', 'r1', 'Testfoto')]);
    render(<Redaktion />);
    await aabnBilledvindue();
    await screen.findByText('Eksempelgård'); // anvendelserne er hentet, så knappen er aktiv
    klik('Slet billede');
    const d = await dialog();
    expect(within(d).getByRole('heading', { name: 'Slet billedet?' })).toBeTruthy();
    harTekst(d, 'Bruges på 2 tilknytninger og i 1 narrativ — slet alligevel?');
    harTekst(d, 'Kan genoprettes med »Genopret«.');
    intetSendt();
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.getByText('Kilde og beskrivelse')).toBeTruthy(); // billedvinduet er stadig åbent
    intetSendt();
    klik('Slet billede');
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Slet billedet' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'fjernMedia', subjektType: 'person', subjektId: '-1', mediaId: '-42' });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
  });
});

// Rettelsesrunde 1 (S2): »Privat« på en publiceret minihistorie ændrer, hvad læserne ser, når der gemmes.
describe('spørg først — historiens »Privat« ved gem (S2)', () => {
  const aabnRedigering = async (status: string, privat: boolean) => {
    mocks.fetchStoriesForPerson.mockResolvedValue([{ ...historie(status), privat }]);
    render(<Redaktion />);
    klik(await screen.findByRole('button', { name: 'Redigér' }));
    return screen.findByRole('checkbox', { name: /Privat/ });
  };
  const gem = () => klik('Gem historie');

  test('publiceret + privat fjernes: spørger med samme ordlyd og forbehold som »Vis historien«', async () => {
    const privatBoks = await aabnRedigering('publiceret', true);
    fireEvent.click(privatBoks); // privat slås fra
    gem();
    const d = await dialog();
    expect(within(d).getByRole('heading', { name: 'Vis historien for læserne?' })).toBeTruthy();
    harTekst(d, 'Eksempelhistorie');
    harTekst(d, 'Er historien eller personen skjult (privat, levende eller ikke publiceret), forbliver historien skjult for læserne.');
    harTekst(d, 'Kan fortrydes i personens historik.');
    intetSendt();
  });

  test('publiceret + privat sættes: spørger »Skjul historien for læserne?«', async () => {
    const privatBoks = await aabnRedigering('publiceret', false);
    fireEvent.click(privatBoks);
    gem();
    const d = await dialog();
    expect(within(d).getByRole('heading', { name: 'Skjul historien for læserne?' })).toBeTruthy();
    harTekst(d, 'Historien er publiceret og skjules for læserne.');
    intetSendt();
  });

  test('Annullér lader formularen stå urørt og sender intet; bekræft gemmer én gang', async () => {
    const privatBoks = await aabnRedigering('publiceret', false);
    fireEvent.click(privatBoks);
    fireEvent.change(screen.getByDisplayValue('Opdigtet tekst.'), { target: { value: 'Ny opdigtet tekst.' } });
    gem();
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Annullér' }));
    expect(screen.queryByRole('dialog')).toBeNull();
    intetSendt();
    expect((screen.getByRole('checkbox', { name: /Privat/ }) as HTMLInputElement).checked).toBe(true);
    expect(screen.getByDisplayValue('Ny opdigtet tekst.')).toBeTruthy();
    gem();
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Skjul historien' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalled());
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'redigerStory', storyId: -50, payload: { privat: true, tekst: 'Ny opdigtet tekst.' } });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  });

  // Historien er gemt, men kilderne fejler: næste gem skal sammenligne med det, der faktisk står i basen.
  test('fejler kilderne, huskes den gemte synlighed, så næste gem spørger igen', async () => {
    mocks.submitChange.mockImplementation((c: { art: string }) => (c.art === 'setStoryKilder'
      ? Promise.reject(new Error('opdigtet kildefejl')) : Promise.resolve(svar())));
    const privatBoks = await aabnRedigering('publiceret', true);
    fireEvent.click(privatBoks); // privat slås fra
    mocks.fetchStoriesForPerson.mockResolvedValue([{ ...historie('publiceret'), privat: false }]); // det, der nu står i basen
    gem();
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Vis historien' }));
    await waitFor(() => expect(mocks.submitChange.mock.calls.map(([c]) => c.art)).toEqual(['redigerStory', 'setStoryKilder']));
    const fejl = await screen.findByRole('dialog', { name: /Gem historiekilder fejlede/ });
    fireEvent.click(within(fejl).getByRole('button', { name: 'Luk' }));
    await waitFor(() => expect(screen.getByRole('button', { name: 'Gem historie' })).toHaveProperty('disabled', false));
    const boks = screen.getByRole('checkbox', { name: /Privat/ }) as HTMLInputElement;
    expect(boks.checked).toBe(false); // formularen er stadig åben
    fireEvent.click(boks); // privat slås til igen
    gem();
    expect(within(await dialog()).getByRole('heading', { name: 'Skjul historien for læserne?' })).toBeTruthy();
    expect(mocks.submitChange).toHaveBeenCalledTimes(2);
  });

  test('dobbeltklik på »Gem historie« giver ét gem', async () => {
    const privatBoks = await aabnRedigering('publiceret', false);
    fireEvent.click(privatBoks);
    gem(); gem();
    const knap = within(await dialog()).getByRole('button', { name: 'Skjul historien' });
    fireEvent.click(knap); fireEvent.click(knap);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalled());
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(mocks.submitChange.mock.calls.filter(([c]) => c.art === 'redigerStory')).toHaveLength(1);
  });

  test('kun tekst ændret på en publiceret historie: intet spørgsmål', async () => {
    await aabnRedigering('publiceret', false);
    fireEvent.change(screen.getByDisplayValue('Opdigtet tekst.'), { target: { value: 'Rettet opdigtet tekst.' } });
    gem();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalled());
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'redigerStory' });
  });

  test('»Privat« ændres på en historie, der ikke er publiceret: intet spørgsmål', async () => {
    const privatBoks = await aabnRedigering('klar', false);
    fireEvent.click(privatBoks);
    gem();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalled());
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('et medlem gemmer straks, uden dialog', async () => {
    mocks.currentSession.mockResolvedValue({ email: 'medlem@example.dk', role: 'medlem', userId: 'u2' });
    medlemSvar();
    const privatBoks = await aabnRedigering('publiceret', false);
    fireEvent.click(privatBoks);
    gem();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalled());
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    expect(screen.queryByRole('dialog')).toBeNull();
  });
});
