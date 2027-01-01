// @vitest-environment jsdom
// Task 9 (halvdel B): integration af personers OCR-kvalitetsark (grid + kildepanel) i
// Redaktion.tsx — se docs/superpowers/plans/2026-07-26-person-ocr-kvalitetsark.md "Task 9".
// PersonKvalitetsark.tsx og OcrKildepanel.tsx er begge færdige, testede byggeklodser
// (Task 8 / Task 9a); disse tests dækker KUN wiring'en: rolle-/entitets-gate for
// Liste/Kvalitetsark-skifteren, dovent-hentet grid (cachet for sessionen), dovent-hentet
// pr.-celle-historik, "gemning erstatter kun den returnerede række", at et exit til den
// almindelige liste ikke mister den valgte person, og at prøvekørsel-tilstanden reelt er den
// globale `dryRun`-værdi (ikke en hardkodet konstant) — begge polariteter, i ét flip.
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { PersonKvalitetsarkRow } from '@daa/core';
import type { RedSession } from '../data/auth';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(),
  signIn: vi.fn(),
  signOut: vi.fn(),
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
  fetchPersonKvalitetsark: vi.fn(),
  fetchPersonKvalitetsarkRaekke: vi.fn(),
  fetchOcrHistorik: vi.fn(),
  retOcrFelt: vi.fn(),
  hentMinHandling: vi.fn(),
}));

// Udbakken hentes ved mount for redaktion; uden mock rammer den et rigtigt netværkskald (ustabil under belastning).
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({
  currentSession: mocks.currentSession, onAuthChange: () => () => undefined,
  signIn: mocks.signIn,
  signOut: mocks.signOut,
}));

// Kun de fetchere `loadPerson`/mount-effekterne rent faktisk kalder overstyres — resten
// (buildTidslinje, storyPrefillFraPost, formatMedieAlder m.fl.) forbliver de
// ægte, rene funktioner via importOriginal (samme mønster som MatchOversigt.test.tsx).
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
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

// Opslaget efter en skrivning (#552): uden mock rammer det et rigtigt netværkskald.
vi.mock('../data/handling', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/handling')>()), hentMinHandling: mocks.hentMinHandling,
}));
vi.mock('../data/model', () => ({
  loadModel: mocks.loadModel,
}));

// oversaetOcrFejl er en ren funktion og forbliver ægte (importOriginal) — kun de fire RPC-
// vendte adaptere overstyres. Havde den været blanket-mocket til undefined, ville
// `setKvError(oversaetOcrFejl(e))` kaste inde i en .catch og fremstå som en uhåndteret
// rejection frem for en ren test-fejl.
vi.mock('../data/personKvalitetsark', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personKvalitetsark')>()),
  fetchPersonKvalitetsark: mocks.fetchPersonKvalitetsark,
  fetchPersonKvalitetsarkRaekke: mocks.fetchPersonKvalitetsarkRaekke,
  fetchOcrHistorik: mocks.fetchOcrHistorik,
  retOcrFelt: mocks.retOcrFelt,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import { GemtUdenSvarFejl } from '../data/handling';
import { vaelgUnderMere } from '../test/menu';
import Redaktion from '../Redaktion';

function session(role: string): RedSession {
  return { email: 'red@example.dk', role, userId: 'u1' };
}

function kvRow(overrides: Partial<PersonKvalitetsarkRow> = {}): PersonKvalitetsarkRow {
  return {
    personId: '1',
    importKey: 'daa-2018-reventlow',
    recordKey: 'p-001',
    sourceId: '7',
    sourceTitel: 'Danmarks Adels Aarbog 2018-20',
    sourceUdgave: '2018-20',
    linje: 'III',
    nr: 12,
    slaegtled: 5,
    personStatus: 'ok',
    navn: 'Christian Ditlev Reventlow',
    navnAssertionId: '501',
    foedselRaw: '12. juli 1748',
    foedselMin: '1748-07-12',
    foedselMax: '1748-07-12',
    foedselQualifier: 'exact',
    foedselAssertionId: '502',
    doedRaw: '1827',
    doedMin: '1827-01-01',
    doedMax: '1827-12-31',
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
    ocrContext: { navn: 'Chr: Ditlev Reüentlow (OCR-tekst)', foedsel: '12. juli 1748', doed: '1827' },
    kildeSide: { navn: '42', foedsel: '42', doed: '43' },
    importeret: {
      navn: { value: 'Christian Ditlev Reventlow' },
      foedsel: { raw: '12. juli 1748', min: '1748-07-12', max: '1748-07-12', qualifier: 'exact', calendar: 'gregoriansk', certainty: null },
      doed: { raw: '1827', min: '1827-01-01', max: '1827-12-31', qualifier: null, calendar: 'gregoriansk', certainty: null },
      koen: { value: 'mand' },
    },
    korrigeret: {},
    inputFingerprint: { navn: 'fp-navn', foedsel: 'fp-foedsel', doed: 'fp-doed', koen: 'fp-koen' },
    ...overrides,
  };
}

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person');

  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([]);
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
  mocks.loadModel.mockResolvedValue(null);
  mocks.fetchPersonKvalitetsark.mockResolvedValue([kvRow()]);
  mocks.fetchOcrHistorik.mockResolvedValue([]);
  mocks.retOcrFelt.mockResolvedValue(kvRow());
  mocks.hentMinHandling.mockResolvedValue({ saet: [], antal: 0 });
});

// Åbner kvalitetsark-tilstanden og venter på at griddet er hentet — delt opstart for de tests
// der arbejder inde i tilstanden.
async function aabnKvalitetsark() {
  render(<Redaktion />);
  const knap = await screen.findByRole('button', { name: 'Kvalitetsark' });
  fireEvent.click(knap);
  await screen.findByText('Christian Ditlev Reventlow');
}

describe('Redaktion — Liste/Kvalitetsark-skifter (rolle- og entitetsgate)', () => {
  test('redaktør ser skifteren på person-entiteten', async () => {
    render(<Redaktion />);
    expect(await screen.findByRole('group', { name: 'Personvisning' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Liste' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Kvalitetsark' })).toBeTruthy();
  });

  test('medlem ser IKKE skifteren', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    render(<Redaktion />);
    // Vent på at sessionen er indlæst (personlisten er altid til stede for entity=person).
    await screen.findByPlaceholderText('Søg…');
    expect(screen.queryByRole('group', { name: 'Personvisning' })).toBeNull();
  });

  test('anonym (ikke logget ind) ser login, ikke arbejdsbordet', async () => {
    mocks.currentSession.mockResolvedValue(null);
    render(<Redaktion />);
    expect(await screen.findByLabelText('Adgangskode')).toBeTruthy();
    expect(screen.getByLabelText('E-mail')).toBeTruthy();
    expect(screen.queryByPlaceholderText('Søg…')).toBeNull();
    expect(screen.queryByRole('group', { name: 'Personvisning' })).toBeNull();
    // Arbejdsbordets data hentes ikke anonymt.
    expect(mocks.fetchRedaktionPersoner).not.toHaveBeenCalled();
  });

  test('login fra login-skærmen viser arbejdsbordet og henter data som brugeren', async () => {
    mocks.currentSession.mockResolvedValue(null);
    mocks.signIn.mockResolvedValue(session('redaktion'));
    render(<Redaktion />);
    fireEvent.change(await screen.findByLabelText('E-mail'), { target: { value: 'red@example.test' } });
    fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'hemmeligt' } });
    fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
    await screen.findByPlaceholderText('Søg…');
    expect(mocks.signIn).toHaveBeenCalledWith('red@example.test', 'hemmeligt');
    expect(mocks.fetchRedaktionPersoner).toHaveBeenCalled();
  });
});

describe('Redaktion — regression: kvalitetsarket monteres kun for entity=person', () => {
  test('media-, slægts- og en generisk entitet monterer ikke kvalitetsark-griddet', async () => {
    render(<Redaktion />);
    await screen.findByRole('button', { name: 'Kvalitetsark' });
    fireEvent.click(screen.getByRole('button', { name: 'Kvalitetsark' }));
    await screen.findByText('Christian Ditlev Reventlow');
    expect(screen.getByText('Personers OCR-kvalitetsark')).toBeTruthy();

    // Skift til en anden entitet (media) — griddet skal forsvinde, uden at rive et separat
    // "person + ikke-redaktion"-tilfælde ned med det.
    fireEvent.click(screen.getByText('Billeder'));
    await waitFor(() => expect(screen.queryByText('Personers OCR-kvalitetsark')).toBeNull());
    expect(screen.queryByRole('group', { name: 'Filtrér efter status' })).toBeNull(); // PersonKvalitetsark's egen preset-bjælke

    // Slægten (generisk editor via renderSlaegtEditor, ikke person-griddet).
    vaelgUnderMere('Slægten');
    await waitFor(() => expect(screen.queryByText('Personers OCR-kvalitetsark')).toBeNull());

    // En vilkårlig generisk entitet (renderGenericEditor-sporet).
    fireEvent.click(screen.getByText('Godser'));
    await waitFor(() => expect(screen.queryByText('Personers OCR-kvalitetsark')).toBeNull());
  });
});

describe('Redaktion — dovent griddet, cachet for sessionen', () => {
  test('indgang i kvalitetsark henter ÉN gang, og "Alle personer" er valgt fra start', async () => {
    render(<Redaktion />);
    await screen.findByPlaceholderText('Søg…');
    expect(mocks.fetchPersonKvalitetsark).not.toHaveBeenCalled();

    fireEvent.click(screen.getByRole('button', { name: 'Kvalitetsark' }));
    await screen.findByText('Christian Ditlev Reventlow');
    expect(mocks.fetchPersonKvalitetsark).toHaveBeenCalledTimes(1);
    expect(screen.getByRole('button', { name: 'Alle personer' }).getAttribute('aria-pressed')).toBe('true');

    // Vælg et andet preset — dokumenterer bevidst V1-adfærden nedenfor (ikke en tilfældighed):
    // griddets EGET filter-/sorteringsstate lever i PersonKvalitetsark-instansen, som af-/re-
    // monteres når man forlader/genbesøger kvalitetsark-tilstanden. De HENTEDE rækker er
    // cachet (fetchPersonKvalitetsark kaldes stadig kun én gang) — kun det lokale UI-filter
    // nulstilles. Ændres dette i en fremtidig opgave (fx via en løftet filter-state), skal
    // denne assertion opdateres bevidst, ikke brydes stiltiende.
    fireEvent.click(screen.getByRole('button', { name: 'Åbne OCR-fejl' }));
    expect(screen.getByRole('button', { name: 'Åbne OCR-fejl' }).getAttribute('aria-pressed')).toBe('true');

    // Gen-besøg (liste → kvalitetsark igen) genhenter IKKE griddet — kun "Genindlæs" gør.
    fireEvent.click(screen.getByRole('button', { name: 'Liste' }));
    fireEvent.click(screen.getByRole('button', { name: 'Kvalitetsark' }));
    await screen.findByText('Christian Ditlev Reventlow');
    expect(mocks.fetchPersonKvalitetsark).toHaveBeenCalledTimes(1);
    expect(screen.getByRole('button', { name: 'Alle personer' }).getAttribute('aria-pressed')).toBe('true');

    fireEvent.click(screen.getByRole('button', { name: 'Genindlæs' }));
    await waitFor(() => expect(mocks.fetchPersonKvalitetsark).toHaveBeenCalledTimes(2));
  });

  test('ugyldig gemt personVisning i localStorage falder tilbage til liste', async () => {
    window.localStorage.setItem('redaktion.personVisning', 'noget-vrøvl');
    render(<Redaktion />);
    await screen.findByPlaceholderText('Søg…');
    expect(screen.queryByText('Personers OCR-kvalitetsark')).toBeNull();
    expect(screen.getByRole('button', { name: 'Liste' }).getAttribute('aria-pressed')).toBe('true');
  });
});

describe('Redaktion — historik hentes dovent pr. valgt celle', () => {
  test('historik hentes først når en celle vælges, ikke ved grid-indlæsning', async () => {
    await aabnKvalitetsark();
    expect(mocks.fetchOcrHistorik).not.toHaveBeenCalled();

    fireEvent.click(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' }));
    await waitFor(() => expect(mocks.fetchOcrHistorik).toHaveBeenCalledTimes(1));
    expect(mocks.fetchOcrHistorik).toHaveBeenCalledWith('daa-2018-reventlow', 'p-001', 'navn');
  });
});

describe('Redaktion — gemning erstatter kun den returnerede række', () => {
  test('en vellykket gemning opdaterer kun den gemte person, filtre/valg bevares', async () => {
    mocks.fetchPersonKvalitetsark.mockResolvedValue([
      kvRow({ personId: '1', navn: 'Christian Ditlev Reventlow' }),
      kvRow({ personId: '2', navn: 'Anna Sofie Reventlow', importKey: 'daa-2018-reventlow', recordKey: 'p-002', inputFingerprint: { navn: 'fp-navn-2', foedsel: 'fp-foedsel-2', doed: 'fp-doed-2', koen: 'fp-koen-2' } }),
    ]);
    const opdateret = kvRow({ personId: '1', navn: 'Christian Ditlev Reventlow (rettet)' });
    mocks.retOcrFelt.mockResolvedValue(opdateret);

    await aabnKvalitetsark();
    expect(screen.getByText('Anna Sofie Reventlow')).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' }));
    const nyVaerdi = await screen.findByLabelText('Ny værdi');
    fireEvent.change(nyVaerdi, { target: { value: 'Christian Ditlev Reventlow (rettet)' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem OCR-rettelse' }));

    await waitFor(() => expect(mocks.retOcrFelt).toHaveBeenCalledTimes(1));
    // Grid-cellen er navne-knappen (panelets egen undertitel viser SAMME navn — matches derfor
    // specifikt via role, ellers er teksten tvetydig mellem de to steder).
    await screen.findByRole('button', { name: 'Christian Ditlev Reventlow (rettet)' });
    // Den urørte anden person's række er uændret — griddet blev IKKE genhentet i sin helhed.
    expect(screen.getByText('Anna Sofie Reventlow')).toBeTruthy();
    expect(mocks.fetchPersonKvalitetsark).toHaveBeenCalledTimes(1);
  });

  // #860 R39-10: rettelsen går uden om `run`, men navnet i listen og overskriften skal stadig følge med.
  test.each([['svaret kom', false], ['svaret gik tabt', true]])('efter en OCR-rettelse hentes personens linje igen (%s)', async (_navn, tabt) => {
    mocks.fetchPersonKvalitetsarkRaekke.mockRejectedValue(new Error('opdigtet hentefejl')); // også når arkets række ikke kan hentes
    if (tabt) mocks.retOcrFelt.mockRejectedValue(new GemtUdenSvarFejl('Ændringen er gemt, men svaret gik tabt.'));
    await aabnKvalitetsark();
    fireEvent.click(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' }));
    fireEvent.change(await screen.findByLabelText('Ny værdi'), { target: { value: 'Christian Ditlev Reventlow (rettet)' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem OCR-rettelse' }));
    await waitFor(() => expect(mocks.fetchRedaktionPersoner).toHaveBeenLastCalledWith(mocks.retOcrFelt.mock.calls[0][0].personId));
  });

  // #552 N4: OCR-gem giver kvittering som alle andre gem, og en gammel kvittering ryddes før skrivningen.
  test('en vellykket OCR-gem giver en dansk kvittering', async () => {
    mocks.retOcrFelt.mockResolvedValue(kvRow({ personId: '1', navn: 'Christian Ditlev Reventlow (rettet)' }));
    await aabnKvalitetsark();
    fireEvent.click(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' }));
    fireEvent.change(await screen.findByLabelText('Ny værdi'), { target: { value: 'Christian Ditlev Reventlow (rettet)' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem OCR-rettelse' }));
    await waitFor(() => expect(screen.getByRole('status').textContent).toMatch(/OCR-læsningen er rettet/));
    expect(screen.getByRole('status').textContent).not.toMatch(/red_|\{/);
    // Samme nøgle til skrivningen og til opslaget af, hvad den gemte (#552).
    const noegle = mocks.retOcrFelt.mock.calls[0][1];
    expect(noegle).toMatch(/^[0-9a-f-]{36}$/);
    expect(mocks.hentMinHandling).toHaveBeenCalledWith(noegle);
  });

  test('en gammel kvittering ryddes, før OCR-gem sendes, og en afvist gem efterlader ingen kvittering', async () => {
    mocks.retOcrFelt.mockResolvedValueOnce(kvRow({ personId: '1', navn: 'Christian Ditlev Reventlow' }))
      .mockRejectedValueOnce(new Error('OCR_VALUE_INVALID'));
    await aabnKvalitetsark();
    fireEvent.click(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' }));
    fireEvent.change(await screen.findByLabelText('Ny værdi'), { target: { value: 'Første' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem OCR-rettelse' }));
    await waitFor(() => expect(screen.getByRole('status').textContent).toMatch(/OCR-læsningen er rettet/));
    fireEvent.change(screen.getByLabelText('Ny værdi'), { target: { value: 'Anden' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem OCR-rettelse' }));
    await waitFor(() => expect(mocks.retOcrFelt).toHaveBeenCalledTimes(2));
    await waitFor(() => expect(screen.getByRole('status').textContent).toBe(''));
  });

  // #552: går svaret tabt, må arket ikke modsige databasen.
  const gemRettelsen = async () => {
    await aabnKvalitetsark();
    fireEvent.click(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' }));
    fireEvent.change(await screen.findByLabelText('Ny værdi'), { target: { value: 'Christian Ditlev Reventlow (rettet)' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem OCR-rettelse' }));
    await waitFor(() => expect(mocks.retOcrFelt).toHaveBeenCalledTimes(1));
  };
  test('gemt uden svar: rækken hentes, og det kaldes gemt', async () => {
    mocks.retOcrFelt.mockRejectedValue(new GemtUdenSvarFejl('Ændringen er gemt, men svaret gik tabt.'));
    mocks.fetchPersonKvalitetsarkRaekke.mockResolvedValue(kvRow({ personId: '1', navn: 'Christian Ditlev Reventlow (rettet)' }));
    await gemRettelsen();
    await waitFor(() => expect(screen.getByRole('status').textContent).toMatch(/OCR-læsningen er rettet.*ændringen er gemt/));
    expect(screen.getByRole('button', { name: 'Christian Ditlev Reventlow (rettet)' })).toBeTruthy();
    expect(screen.queryByRole('alert')).toBeNull();
  });
  test('gemt uden svar, og rækken kan ikke hentes: stadig gemt, aldrig en fejl', async () => {
    mocks.retOcrFelt.mockRejectedValue(new GemtUdenSvarFejl('Ændringen er gemt, men svaret gik tabt.'));
    mocks.fetchPersonKvalitetsarkRaekke.mockRejectedValue(new Error('opdigtet hentefejl'));
    await gemRettelsen();
    expect((await screen.findByRole('dialog', { name: 'Ændringen er gemt' })).textContent).toMatch(/rækken kunne ikke hentes igen/);
  });

  test('en afvist gemning lader lokale data stå uændret', async () => {
    mocks.retOcrFelt.mockRejectedValue(new Error('OCR_VALUE_INVALID'));
    await aabnKvalitetsark();
    fireEvent.click(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' }));
    const nyVaerdi = await screen.findByLabelText('Ny værdi');
    fireEvent.change(nyVaerdi, { target: { value: 'Noget andet' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem OCR-rettelse' }));

    await waitFor(() => expect(mocks.retOcrFelt).toHaveBeenCalledTimes(1));
    // Rækken i griddet er stadig den oprindelige — kun input-feltets udkast er ændret lokalt.
    expect(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' })).toBeTruthy();
  });

  test('"Genindlæs kilderække" henter kun den ene persons række (review 37 Y1)', async () => {
    mocks.fetchPersonKvalitetsark.mockResolvedValue([
      kvRow({ personId: '1', navn: 'Christian Ditlev Reventlow' }),
      kvRow({ personId: '2', navn: 'Anna Sofie Reventlow', recordKey: 'p-002' }),
    ]);
    mocks.retOcrFelt.mockRejectedValue(new Error('OCR_FINGERPRINT_STALE'));
    mocks.fetchPersonKvalitetsarkRaekke.mockResolvedValue(
      kvRow({ personId: '1', navn: 'Christian Ditlev Reventlow (frisk)' }));
    await aabnKvalitetsark();
    fireEvent.click(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' }));
    const nyVaerdi = await screen.findByLabelText('Ny værdi');
    fireEvent.change(nyVaerdi, { target: { value: 'Noget andet' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem OCR-rettelse' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Genindlæs kilderække' }));

    await waitFor(() => expect(mocks.fetchPersonKvalitetsarkRaekke).toHaveBeenCalledWith('1'));
    await screen.findByRole('button', { name: 'Christian Ditlev Reventlow (frisk)' });
    expect(screen.getByText('Anna Sofie Reventlow')).toBeTruthy();
    // Hele arket blev IKKE genhentet.
    expect(mocks.fetchPersonKvalitetsark).toHaveBeenCalledTimes(1);
  });
});

describe('Redaktion — exit bevarer den valgte person', () => {
  test('"Åbn person" fra griddet skifter selv til liste og viser den åbnede person', async () => {
    await aabnKvalitetsark();
    // Tælle-kolonnen kalder altid onOpenPerson, uafhængigt af kanRettes — "Åbn person" skal
    // reelt VISE editoren, ikke kun opdatere URL'en mens griddet forbliver på skærmen.
    fireEvent.click(screen.getByRole('link', { name: '2 titler' }));
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/person/1'));
    expect(screen.queryByText('Personers OCR-kvalitetsark')).toBeNull();
    expect(screen.getByRole('button', { name: 'Liste' }).getAttribute('aria-pressed')).toBe('true');
  });

  test('exit til liste (uden at åbne en person) mister ikke en allerede-åben person', async () => {
    await aabnKvalitetsark();
    fireEvent.click(screen.getByRole('link', { name: '2 titler' }));
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/person/1'));

    // Tilbage i kvalitetsark og ud igen uden at åbne noget nyt — den tidligere åbnede person
    // (URL'en) er stadig den samme.
    fireEvent.click(screen.getByRole('button', { name: 'Kvalitetsark' }));
    await screen.findByText('Personers OCR-kvalitetsark');
    fireEvent.click(screen.getByRole('button', { name: 'Liste' }));
    expect(window.location.pathname).toBe('/redaktion/person/1');
  });
});

describe('Redaktion — prøvekørsel er den globale dryRun-værdi (regression, begge polariteter)', () => {
  test('flipper topbjælkens dry-run og ser panelet følge med i begge retninger', async () => {
    await aabnKvalitetsark();
    await slaaOevetilstandTil();
    fireEvent.click(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' }));

    // Øvetilstand slået til → panelet nægter at gemme og viser prøvekørsels-banneret.
    await screen.findByRole('note');
    expect((screen.getByRole('button', { name: 'Gem OCR-rettelse' }) as HTMLButtonElement).disabled).toBe(true);

    // Flip 1: slå prøvekørsel fra via den EKSISTERENDE topbjælke-kontrol (ikke en ny, testkun
    // kontrol) — panelet skal nu tillade gemning (navn-feltet er allerede udfyldt fra row.navn).
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true }));
    expect(screen.queryByRole('note')).toBeNull();
    expect((screen.getByRole('button', { name: 'Gem OCR-rettelse' }) as HTMLButtonElement).disabled).toBe(false);

    // Flip 2: slå den til igen — banneret og blokeringen skal komme tilbage. En hardkodet
    // proevekoersel={true} eller ={false} kan ikke overleve begge flips i samme test.
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: false }));
    expect(await screen.findByRole('note')).toBeTruthy();
    expect((screen.getByRole('button', { name: 'Gem OCR-rettelse' }) as HTMLButtonElement).disabled).toBe(true);
  });
});

// »Se historik« i kvitteringen må ikke lukke kildepanelet med en ugemt rettelse uden at spørge (#552).
describe('Redaktion — »Se historik« og en ugemt OCR-rettelse', () => {
  const gemOgSeHistorik = async (sti: string, ugemt?: string) => {
    window.history.pushState(null, '', sti);
    await aabnKvalitetsark();
    fireEvent.click(screen.getByRole('button', { name: 'Christian Ditlev Reventlow' }));
    fireEvent.change(await screen.findByLabelText('Ny værdi'), { target: { value: 'Første' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem OCR-rettelse' }));
    await waitFor(() => expect(screen.getByRole('status').textContent).toMatch(/OCR-læsningen er rettet/));
    if (ugemt) fireEvent.change(screen.getByLabelText('Ny værdi'), { target: { value: ugemt } });
    fireEvent.click(screen.getByRole('button', { name: 'Se historik' }));
  };

  test.each([
    ['kvitteringens person er valgt', '/redaktion/person/1'],
    ['en anden person er valgt', '/redaktion/person/2'],
  ])('%s: der spørges, og »Bliv« bevarer teksten', async (_n, sti) => {
    await gemOgSeHistorik(sti, 'Ugemt rettelse');
    fireEvent.click(await screen.findByRole('button', { name: 'Bliv' }));
    expect((screen.getByLabelText('Ny værdi') as HTMLInputElement).value).toBe('Ugemt rettelse');
  });

  test('intet ugemt: intet spørgsmål, og listen åbnes', async () => {
    await gemOgSeHistorik('/redaktion/person/1');
    expect(screen.queryByRole('button', { name: 'Bliv' })).toBeNull();
    await waitFor(() => expect(screen.queryByLabelText('Ny værdi')).toBeNull());
  });
});
