// @vitest-environment jsdom
// OCR-rettelse af kildepåstand (decisions 2026-11-20): »Ret læsefejl« i personeditoren retter en importeret
// kildepåstand på stedet (red_ret_ocr_paastand) i stedet for at lægge en ny påstand ved siden af.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import type { FeltEvidens, Oplysning } from '../data/redaktionRead';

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
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';
import { navigate } from '../router';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });

function kildepaastand(over: Partial<Oplysning> = {}): Oplysning {
  return {
    assertionId: 13833, vaerdi: '25 Marts 157', vaerdiTekst: null, dateRaw: '25 Marts 157',
    kilder: [{ sourceId: 3, sourceTitel: 'Danmarks Adels Aarbog' }], erKonklusion: true, uforanderlig: true, ...over,
  };
}

function foedt(o: Oplysning): FeltEvidens {
  return { felt: 'foedt', faktatype: 'fødsel', factId: 11315, konklusionAssertionId: o.assertionId,
    oplysninger: [o], uenig: false, stedId: null, stedNavn: null };
}

async function aabnFoedt() {
  render(<Redaktion />);
  // Fødselskortets hoved (»Født« findes også som sorteringsknap i personlisten).
  fireEvent.click(await screen.findByText('1 oplysning'));
}

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/1559');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([
    { id: '1559', navn: 'Sophie von Sperling', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false },
  ]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: { foedt: [foedt(kildepaastand())] }, koen: null });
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
  mocks.submitChange.mockImplementation(async (_c: unknown, o: { dryRun: boolean }) => ({ dryRun: o.dryRun, call: { fn: 'red_ret_ocr_paastand', args: {} }, direkte: true, result: null }));
});

describe('Redaktion — Ret læsefejl', () => {
  test('kildepåstand har knappen', async () => {
    await aabnFoedt();
    expect(await screen.findByTitle('Ret læsefejl')).toBeTruthy();
  });

  test('redaktørens egen oplysning viser ikke knappen', async () => {
    mocks.fetchPersonEvidence.mockResolvedValue({
      felter: { foedt: [foedt(kildepaastand({ uforanderlig: false, kilder: [{ sourceId: null }] }))] }, koen: null,
    });
    await aabnFoedt();
    await screen.findByTitle('Redigér');
    expect(screen.queryByTitle('Ret læsefejl')).toBeNull();
  });

  test('ikke-redaktør ser ikke knappen', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    await aabnFoedt();
    await screen.findByTitle('Redigér');
    expect(screen.queryByTitle('Ret læsefejl')).toBeNull();
  });

  test('titel med både tekst og dato åbner med teksten, og Gem kræver en ændring', async () => {
    const o = kildepaastand({ assertionId: 501, vaerdi: 'Kammerjunker', vaerdiTekst: 'Kammerjunker', dateRaw: '1750' });
    mocks.fetchPersonEvidence.mockResolvedValue({
      felter: { titel: [{ felt: 'titel', faktatype: 'titel', factId: 77, konklusionAssertionId: 501, oplysninger: [o], uenig: false, stedId: null, stedNavn: null }] },
      koen: null,
    });
    render(<Redaktion />);
    fireEvent.click(await screen.findByText('1 oplysning'));
    fireEvent.click(await screen.findByTitle('Ret læsefejl'));
    expect(screen.getByDisplayValue('Kammerjunker')).toBeTruthy();
    fireEvent.click(screen.getByText('Gem rettelse'));
    expect(mocks.submitChange).not.toHaveBeenCalled();
  });

  test('formularen forudfyldes, fortolker datoen og sender retLaesefejl', async () => {
    await aabnFoedt();
    await slaaOevetilstandTil();
    fireEvent.click(await screen.findByTitle('Ret læsefejl'));
    expect(screen.getByText(/Retter bogens tekst, som den står trykt/)).toBeTruthy();
    const felt = screen.getByDisplayValue('25 Marts 157');
    const gem = () => screen.getByText('Gem rettelse');
    // Uændret værdi kan ikke gemmes.
    fireEvent.click(gem());
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.change(felt, { target: { value: '25 Marts 1578' } });
    expect(screen.getByText(/Forstået som/)).toBeTruthy();
    fireEvent.click(gem());
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    const [change, opts] = mocks.submitChange.mock.calls[0];
    expect(change).toMatchObject({
      art: 'retLaesefejl', subjektType: 'person', subjektId: '1559', assertionId: '13833',
      payload: {
        forventet: { fact_id: 11315, faktatype: 'fødsel', date_raw: '25 Marts 157', vaerdi_tekst: null,
          valgt_assertion_id: 13833, citation_sources: [3] },
        ny: { date_raw: '25 Marts 1578', date_min: '1578-03-25', date_max: '1578-03-25' },
      },
    });
    // Øvetilstand slået til: kaldet planlægges, men sendes ikke.
    expect(opts).toMatchObject({ dryRun: true });
  });

  test('ufortolkelig dato kræver bekræftelse', async () => {
    await aabnFoedt();
    fireEvent.click(await screen.findByTitle('Ret læsefejl'));
    fireEvent.change(screen.getByDisplayValue('25 Marts 157'), { target: { value: '25 Marts 15' } });
    expect(screen.getByText(/Kan ikke fortolkes/)).toBeTruthy();
    fireEvent.click(screen.getByText('Gem rettelse'));
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.click(screen.getByLabelText('Gem alligevel uden fortolket dato'));
    fireEvent.click(screen.getByText('Gem rettelse'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0].payload.ny).toEqual({
      date_raw: '25 Marts 15', date_min: null, date_max: null, date_qualifier: null, date_certainty: null,
    });
  });

  // #397 (»Fra #409«): formen lukker først, når kaldet er lykkedes.
  async function aabnOgRet(ny: string) {
    await aabnFoedt();
    fireEvent.click(await screen.findByTitle('Ret læsefejl'));
    fireEvent.change(screen.getByDisplayValue('25 Marts 157'), { target: { value: ny } });
  }

  test('afvist kald: formen bliver åben, teksten bevaret og fejlen vises', async () => {
    mocks.submitChange.mockRejectedValue(new Error('boom-afvist'));
    await aabnOgRet('25 Marts 1578');
    fireEvent.click(screen.getByText('Gem rettelse'));
    expect(await screen.findByText('Ret læsefejl fejlede')).toBeTruthy();
    expect(screen.getByText(/boom-afvist/)).toBeTruthy();
    expect(screen.getByDisplayValue('25 Marts 1578')).toBeTruthy();
    expect(screen.getByText('Gem rettelse')).toBeTruthy();
  });

  // Øvetilstand (#552): intet er gemt, så formen og teksten bliver stående; kun en LIVE-skrivning lukker den.
  test('vellykket kald i øvetilstand lukker ikke formen og bevarer teksten', async () => {
    await aabnOgRet('25 Marts 1578');
    await slaaOevetilstandTil();
    fireEvent.click(screen.getByText('Gem rettelse'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    expect((await screen.findByRole('status')).textContent).toContain('Øvetilstand: ville rette læsefejlen i født. Intet er gemt.');
    expect(screen.getByText('Gem rettelse')).toBeTruthy();
    expect(screen.getByDisplayValue('25 Marts 1578')).toBeTruthy();
  });

  test('vellykket LIVE-kald lukker formen', async () => {
    mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'red_ret_ocr_paastand', args: {} }, direkte: true, result: null });
    await aabnOgRet('25 Marts 1578');
    fireEvent.click(screen.getByText('Gem rettelse'));
    await waitFor(() => expect(screen.queryByText('Gem rettelse')).toBeNull());
    expect(screen.queryByDisplayValue('25 Marts 1578')).toBeNull();
    expect((await screen.findByRole('status')).textContent).toContain('Læsefejl i født rettet');
  });

  test('kaldet hænger: formen er åben, og andet klik giver ikke kald nr. 2', async () => {
    let afslut!: (v: unknown) => void;
    mocks.submitChange.mockReturnValue(new Promise((r) => { afslut = r; }));
    await aabnOgRet('25 Marts 1578');
    fireEvent.click(screen.getByText('Gem rettelse'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(screen.getByText('Gem rettelse')).toBeTruthy();
    fireEvent.click(screen.getByText('Gem rettelse'));
    await act(async () => { await Promise.resolve(); });
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
    await act(async () => { afslut({ dryRun: false, call: { fn: 'x', args: {} }, direkte: true, result: null }); });
    await waitFor(() => expect(screen.queryByText('Gem rettelse')).toBeNull());
  });

  test('personskift og tilbage: formen er lukket', async () => {
    mocks.fetchRedaktionPersoner.mockResolvedValue([
      { id: '1559', navn: 'Sophie von Sperling', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false },
      { id: '1560', navn: 'Bent Bjerregaard', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false },
    ]);
    await aabnFoedt();
    fireEvent.click(await screen.findByTitle('Ret læsefejl'));
    expect(screen.getByText('Gem rettelse')).toBeTruthy();
    act(() => navigate('/redaktion/person/1560'));
    await waitFor(() => expect(mocks.fetchPersonEvidence).toHaveBeenCalledWith('1560'));
    act(() => navigate('/redaktion/person/1559'));
    await waitFor(() => expect(mocks.fetchPersonEvidence.mock.calls.filter((c) => c[0] === '1559').length).toBeGreaterThanOrEqual(2));
    await screen.findByText('1 oplysning');
    expect(screen.queryByText('Gem rettelse')).toBeNull();
  });

  test('tekstændring fjerner bekræftelsen, så en ny ulæselig tekst ikke kan gemmes uden ny bekræftelse', async () => {
    await aabnOgRet('25 Marts 15');
    fireEvent.click(screen.getByLabelText('Gem alligevel uden fortolket dato'));
    fireEvent.change(screen.getByDisplayValue('25 Marts 15'), { target: { value: '25 Marts 16' } });
    expect((screen.getByLabelText('Gem alligevel uden fortolket dato') as HTMLInputElement).checked).toBe(false);
    fireEvent.click(screen.getByText('Gem rettelse'));
    await act(async () => { await Promise.resolve(); });
    expect(mocks.submitChange).not.toHaveBeenCalled();
  });
});
