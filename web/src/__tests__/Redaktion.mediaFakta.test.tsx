// @vitest-environment jsdom
// Task 5 (medie-metadata): wiring af "Kilde og beskrivelse"-sektionen (Task 4's overlay) i
// Redaktion.tsx. Dækker KUN wiring'en — feltgruppernes egen logik (diff/whitelist/præudfyld) er
// allerede testet i MediaDetaljeOverlay.test.tsx. Denne fil dokumenterer/regressionstester:
//  1. En 'mediaFakta'-change sendes med { dryRun: <den globale dryRun-state> } — IKKE en hardkodet
//     false (PR #72-fælden, MM-10, brief-step 3), i begge polariteter.
//  2. 'onFjernFakta' sender 'tilbagetraekFakta' og — fordi den art IKKE er i MEDIA_ARTER — genhenter
//     medie-fakta eksplicit efter en LIVE fjernelse, men aldrig ved dry-run (MM-08).
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import type { MediaBibliotekPost } from '../data/redaktionRead';
import type { MediaFakta } from '../data/media';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(),
  fetchRedaktionPersoner: vi.fn(),
  fetchSources: vi.fn(),
  fetchMediaBibliotek: vi.fn(),
  fetchMediaAnvendelse: vi.fn(),
  fetchUdrensPreview: vi.fn(),
  loadModel: vi.fn(),
  fetchMediaFakta: vi.fn(),
  submitChange: vi.fn(),
}));

// Udbakken hentes ved mount for redaktion; uden mock rammer den et rigtigt netværkskald (ustabil under belastning).
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({
  currentSession: mocks.currentSession, onAuthChange: () => () => undefined,
  signIn: vi.fn(),
  signOut: vi.fn(),
}));

vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner,
  fetchSources: mocks.fetchSources,
  fetchMediaBibliotek: mocks.fetchMediaBibliotek,
  fetchMediaAnvendelse: mocks.fetchMediaAnvendelse,
  fetchUdrensPreview: mocks.fetchUdrensPreview,
}));

vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));

vi.mock('../data/media', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/media')>()),
  fetchMediaFakta: mocks.fetchMediaFakta,
}));

vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()),
  submitChange: mocks.submitChange,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';

// Fjern en billedoplysning spørger først (#552 opgave 4): bekræftelsen er det, der sender kaldet.
const bekraeftFjernOplysning = async () => {
  fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Fjern oplysningen' }));
};

function session(role: string): RedSession {
  return { email: 'red@example.dk', role, userId: 'u1' };
}

function mediaRow(overrides: Partial<MediaBibliotekPost> = {}): MediaBibliotekPost {
  return {
    id: '42', slags: 'foto', titel: 'Testfoto', storagePath: 'x.jpg',
    kunstner: null, datering: null, rettighederStatus: 'ukendt',
    mimeType: 'image/jpeg', byteSize: 100, bredde: 10, hoejde: 20,
    originalFilnavn: 'x.jpg', uploadStatus: 'klar', maaPubliceres: true,
    createdAt: null, primaer: false, sha256: 'abc123', url: 'signed:large', thumbUrl: 'signed:thumb',
    antalAfbildet: 0, antalMentions: 0, koeer: [],
    ...overrides,
  };
}

beforeEach(() => {
  vi.clearAllMocks();
  window.history.pushState(null, '', '/redaktion/media');

  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.loadModel.mockResolvedValue(null);
  mocks.fetchMediaBibliotek.mockResolvedValue([mediaRow()]);
  mocks.fetchMediaAnvendelse.mockResolvedValue({ afbildet: [], mentions: [] });
  mocks.fetchUdrensPreview.mockResolvedValue(undefined);
  // Realistisk svar: dryRun følger det, kalderen bad om (submitChange gør det samme).
  mocks.submitChange.mockImplementation(async (_c: unknown, o: { dryRun: boolean }) =>
    ({ dryRun: o.dryRun, call: { fn: 'red_upsert_fakta', args: {} }, direkte: true }));
});

// Åbner filsiden for det ene testmedie og venter på at "Kilde og beskrivelse"-sektionen er
// færdig-hentet (ikke i sin henter-tilstand).
async function aabnMediaDetalje() {
  render(<Redaktion />);
  const kort = await screen.findByText('Testfoto');
  // Kortet står i DOM'en, før Redaktions effekt på [entity, recordId, mediaBibliotek] har kørt. Klikkes der imens, lukker
  // effekten vinduet igen (recordId var null), og det åbner forfra med endnu en hentning af medie-fakta. Så passer
  // testenes svar pr. kald ikke længere. Et tomt act() kører de ventende effekter færdig først.
  await act(async () => {});
  fireEvent.click(kort);
  await screen.findByText('Kilde og beskrivelse');
  await waitFor(() => expect(screen.queryByText('Henter kildefelter…')).toBeNull());
}

describe('Redaktion — medie-fakta wiring: dryRun følger den globale state (MM-10)', () => {
  test('Gem kilde & beskrivelse sender dryRun=true i øvetilstand og dryRun=false efter flip', async () => {
    // Andet kald simulerer en realistisk backend: efter det LIVE gem er værdien reelt persisteret,
    // så refetch'et (brief-step 2) rent faktisk finder den — en evigt-tom mock ville stille nulstille
    // faktaForm til '' via Task 4's præudfyld-effekt og gøre resten af testen meningsløs.
    mocks.fetchMediaFakta
      .mockResolvedValueOnce(new Map<string, MediaFakta>())
      .mockResolvedValueOnce(new Map<string, MediaFakta>([
        ['42', { fotograf: { factId: '1', vaerdi: 'Sönke Ehlert', dateMin: null, dateMax: null, dateQualifier: null, dateRaw: null } }],
      ]));
    await aabnMediaDetalje();
    await slaaOevetilstandTil();

    fireEvent.change(screen.getByLabelText('Fotograf'), { target: { value: 'Sönke Ehlert' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));

    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    const [change1, opts1] = mocks.submitChange.mock.calls[0];
    expect(change1.art).toBe('mediaFakta');
    expect(change1.payload.faktatype).toBe('fotograf');
    expect(opts1).toEqual({ dryRun: true, role: 'redaktion', erAktuel: expect.any(Function) });
    // dry-run: ingen refetch af fakta (kun det ene indledende kald fra åbningen af overlayet).
    expect(mocks.fetchMediaFakta).toHaveBeenCalledTimes(1);

    // Flip 1: slå prøvekørsel fra via den EKSISTERENDE topbjælke-kontrol.
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true }));
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));

    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
    const [change2, opts2] = mocks.submitChange.mock.calls[1];
    expect(change2.art).toBe('mediaFakta');
    expect(opts2).toEqual({ dryRun: false, role: 'redaktion', erAktuel: expect.any(Function) });
    // LIVE-gem: overlayet skal vise de netop gemte værdier → eksplicit refetch (brief-step 2).
    await waitFor(() => expect(mocks.fetchMediaFakta).toHaveBeenCalledTimes(2));
    await waitFor(() => expect((screen.getByLabelText('Fotograf') as HTMLInputElement).value).toBe('Sönke Ehlert'));

    // Flip 2 (regression, begge polariteter — en hardkodet dryRun={true} eller ={false} kan ikke
    // overleve begge flips i samme test). En ny ændring, da feltet efter refetch'et matcher den
    // gemte værdi og "Gem"-knappen ellers er disabled uden en reel diff.
    fireEvent.change(screen.getByLabelText('Fotograf'), { target: { value: 'Ny fotograf' } });
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: false }));
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(3));
    expect(mocks.submitChange.mock.calls[2][1]).toEqual({ dryRun: true, role: 'redaktion', erAktuel: expect.any(Function) });
    expect(mocks.fetchMediaFakta).toHaveBeenCalledTimes(2); // stadig ingen refetch ved dry-run
  });
});

describe('Redaktion — medie-fakta wiring: sekventielt awaited gem-loop (MM-08)', () => {
  test('to ændrede felter sendes ét ad gangen — IKKE parallelt (Promise.all ville afsløre sig her)', async () => {
    mocks.fetchMediaFakta.mockResolvedValue(new Map<string, MediaFakta>());
    let resolveFoerste!: () => void;
    const foerstePending = new Promise<void>((resolve) => { resolveFoerste = resolve; });
    mocks.submitChange.mockImplementation(async () => {
      // Kun DET FØRSTE kald hænger — et 2. kald der ankommer før vi løser det første ville
      // bevise en parallel implementering (Promise.all over changes.map(...) kalder submitChange
      // for begge felter SYNKRONT, før nogen af dem er awaited).
      if (mocks.submitChange.mock.calls.length === 1) await foerstePending;
      return { dryRun: false, call: { fn: 'red_upsert_fakta', args: {} }, direkte: true };
    });
    await aabnMediaDetalje();

    fireEvent.change(screen.getByLabelText('Fotograf'), { target: { value: 'Sönke Ehlert' } });
    fireEvent.change(screen.getByLabelText('Kilde-institution'), { target: { value: 'Det Kgl. Bibliotek' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));

    // Umiddelbart efter klikket (synkront — INGEN await/waitFor endnu): en sekventiel
    // for-await-loop har kun nået at kalde submitChange ÉN gang, fordi den første await hænger.
    // Rækkefølgen følger MEDIA_FAKTATYPER (data/media.ts): kilde_institution (gruppen "Kilde")
    // kommer før fotograf (gruppen "Ophav") — det væsentlige her er ikke hvilket felt der er
    // først, men at det ANDET kald først sker EFTER det første er afsluttet.
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
    expect(mocks.submitChange.mock.calls[0][0].payload.faktatype).toBe('kilde_institution');

    resolveFoerste();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
    expect(mocks.submitChange.mock.calls[1][0].payload.faktatype).toBe('fotograf');
  });
});

describe('Redaktion — medie-fakta wiring: Fjern → tilbagetraekFakta + refetch kun ved LIVE (MM-08)', () => {
  test('Fjern-knappen tilbagetrækker fakta og refetcher medie-fakta først efter et LIVE kald', async () => {
    mocks.fetchMediaFakta.mockResolvedValue(new Map<string, MediaFakta>([
      ['42', { fotograf: { factId: '77', vaerdi: 'Eksisterende', dateMin: null, dateMax: null, dateQualifier: null, dateRaw: null } }],
    ]));
    await aabnMediaDetalje();
    await slaaOevetilstandTil();

    // Dry-run: Fjern sender changen, men genhenter IKKE (tilbagetraekFakta er en generisk art,
    // uden for MEDIA_ARTER — run()'s automatiske medie-refetch fyrer derfor ikke; wiring'en i
    // Redaktion.tsx skal selv styre refetch, og skal respektere dryRun ligesom Gem-knappen).
    fireEvent.click(screen.getByRole('button', { name: 'Fjern Fotograf' }));
    await bekraeftFjernOplysning();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    const [change1, opts1] = mocks.submitChange.mock.calls[0];
    expect(change1.art).toBe('tilbagetraekFakta');
    expect(change1.factId).toBe('77');
    expect(opts1).toEqual({ dryRun: true, role: 'redaktion', erAktuel: expect.any(Function) });
    expect(mocks.fetchMediaFakta).toHaveBeenCalledTimes(1); // kun det indledende hent-kald

    // LIVE: samme knap, nu skal en refetch følge.
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true }));
    fireEvent.click(screen.getByRole('button', { name: 'Fjern Fotograf' }));
    await bekraeftFjernOplysning();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
    expect(mocks.submitChange.mock.calls[1][1]).toEqual({ dryRun: false, role: 'redaktion', erAktuel: expect.any(Function) });
    await waitFor(() => expect(mocks.fetchMediaFakta).toHaveBeenCalledTimes(2));
  });
});

describe('Redaktion — medie-fakta: en fejlet LIVE-skrivning bevarer det indtastede (#552 I2)', () => {
  test('ingen genhentning efter fejl i Gem; feltet beholder sin tekst', async () => {
    mocks.fetchMediaFakta.mockResolvedValue(new Map<string, MediaFakta>());
    await aabnMediaDetalje();
    mocks.submitChange.mockRejectedValueOnce(new Error('LEVENDE_UAENDRET'));
    fireEvent.change(screen.getByLabelText('Fotograf'), { target: { value: 'Min fotograf' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem kilde & beskrivelse' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await screen.findAllByRole('dialog'); // fejlvinduet
    expect(mocks.fetchMediaFakta).toHaveBeenCalledTimes(1); // kun det indledende hent
    expect((screen.getByLabelText('Fotograf') as HTMLInputElement).value).toBe('Min fotograf');
  });

  test('ingen genhentning efter fejl i Fjern', async () => {
    mocks.fetchMediaFakta.mockResolvedValue(new Map<string, MediaFakta>([
      ['42', { fotograf: { factId: '77', vaerdi: 'Eksisterende', dateMin: null, dateMax: null, dateQualifier: null, dateRaw: null } }],
    ]));
    await aabnMediaDetalje();
    mocks.submitChange.mockRejectedValueOnce(new Error('LEVENDE_UAENDRET'));
    fireEvent.click(screen.getByRole('button', { name: 'Fjern Fotograf' }));
    await bekraeftFjernOplysning();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await screen.findAllByRole('dialog');
    expect(mocks.fetchMediaFakta).toHaveBeenCalledTimes(1);
  });
});

describe('Redaktion — permanent sletning af billede: Storage-advarslen står i selve kvitteringen (#552 I6)', () => {
  test('advarslen vises i teksten, ikke kun under »Teknisk«', async () => {
    mocks.fetchMediaBibliotek.mockResolvedValue([mediaRow({ uploadStatus: 'fjernet' })]);
    mocks.fetchMediaFakta.mockResolvedValue(new Map<string, MediaFakta>());
    mocks.fetchUdrensPreview.mockResolvedValue({
      uploadStatus: 'fjernet', kanUdrenses: true, blokeringer: [], antalTilknytninger: 0, antalMentions: 0,
      antalFakta: 0, antalStories: 0, antalNarrativer: 0, stier: [{ bucket: 'media', sti: 'x.jpg' }],
    });
    // Et LIVE-svar med en sti, som Storage (uden netværk i testen) ikke kan fjerne → advarsel.
    mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'red_udrens_media', args: {} }, direkte: true,
      result: { stier: [{ bucket: 'media', sti: 'x.jpg' }] } });
    await aabnMediaDetalje();
    const knap = await screen.findByRole('button', { name: 'Slet permanent…' });
    await waitFor(() => expect((knap as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(knap);
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Slet permanent' })); // spørger først (#552)
    const status = screen.getByRole('status');
    await waitFor(() => expect(status.textContent).toMatch(/Billedet er slettet permanent\. Rækken er slettet, men 1 Storage-kald fejlede/));
    // Advarslen står i sætningen, ikke inde i »Teknisk«.
    const saetning = Array.from(status.querySelectorAll('div')).find((d) => d.textContent?.startsWith('Billedet er slettet permanent'));
    expect(saetning?.closest('details')).toBeNull();
  });
});

// #552 N5: »Tilknyt til…« fra billedvinduet lukker kun vælgeren, når tilknytningen er gemt.
describe.each([
  ['øvetilstand', () => mocks.submitChange.mockResolvedValue({ dryRun: true, call: { fn: 'red_relation', args: {} }, direkte: true }), true],
  ['fejl', () => mocks.submitChange.mockRejectedValue(new Error('LEVENDE_UAENDRET')), true],
  ['LIVE', () => mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'red_relation', args: {} }, direkte: true }), false],
] as const)('Redaktion — »Tilknyt til…«: %s', (_navn, saet, staarAaben) => {
  test(staarAaben ? 'vælgeren bliver åben' : 'vælgeren lukker', async () => {
    mocks.fetchRedaktionPersoner.mockResolvedValue([
      { id: '-7', navn: 'Opdigtet Person', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }]);
    mocks.fetchMediaFakta.mockResolvedValue(new Map<string, MediaFakta>());
    saet();
    await aabnMediaDetalje();
    if (_navn === 'øvetilstand') await slaaOevetilstandTil();
    const knap = await screen.findByRole('button', { name: 'Tilknyt til…' });
    await waitFor(() => expect((knap as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(knap);
    await screen.findByText('Tilknyt medie');
    fireEvent.click(await screen.findByText('Opdigtet Person'));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: _navn === 'øvetilstand' });
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'tilknytMedia', payload: { maalType: 'person', maalId: '-7' } });
    if (staarAaben) {
      await waitFor(() => expect(screen.getByRole('status').textContent || screen.queryAllByRole('dialog').length).toBeTruthy());
      expect(screen.getByText('Tilknyt medie')).toBeTruthy();
    } else {
      await waitFor(() => expect(screen.queryByText('Tilknyt medie')).toBeNull());
    }
  });
});
