// @vitest-environment jsdom
// #552 N5: medieupload i en persons materiale. Den valgte fil og indtastningen bliver stående i øvetilstand og ved fejl og
// ryddes først efter en gemt (LIVE) upload. Opdigtede data.
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(), fetchRedaktionPersoner: vi.fn(), fetchSources: vi.fn(), fetchPersonEvidence: vi.fn(),
  fetchHaendelserForPerson: vi.fn(), fetchStoriesForPerson: vi.fn(), fetchNarrativer: vi.fn(), fetchPersonFamilie: vi.fn(),
  fetchPersonRelationer: vi.fn(), fetchSammeSomLinks: vi.fn(), fetchRedPersonMedia: vi.fn(), fetchForaeldreUkendtMarkering: vi.fn(),
  fetchForaeldreSlot: vi.fn(), fetchBarnFamilie: vi.fn(), loadModel: vi.fn(), submitChange: vi.fn(), hentHistorik: vi.fn(), fetchMediaFakta: vi.fn(),
  fetchMediaBibliotek: vi.fn(), fetchExistingMediaBySha: vi.fn(),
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
  fetchBarnFamilie: mocks.fetchBarnFamilie, fetchMediaBibliotek: mocks.fetchMediaBibliotek,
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
  fetchExistingMediaBySha: mocks.fetchExistingMediaBySha,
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

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/-1559');
  URL.createObjectURL = vi.fn(() => 'blob:opdigtet');
  URL.revokeObjectURL = vi.fn();
  mocks.currentSession.mockResolvedValue(session);
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1559', 'Opdigtet Person')]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchPersonEvidence.mockResolvedValue({ felter: {}, koen: null });
  mocks.fetchHaendelserForPerson.mockResolvedValue([]);
  mocks.fetchStoriesForPerson.mockResolvedValue([]);
  mocks.fetchNarrativer.mockResolvedValue([]);
  mocks.fetchPersonFamilie.mockResolvedValue({ somPartner: [], somBarn: [] });
  mocks.fetchPersonRelationer.mockResolvedValue([]);
  mocks.fetchSammeSomLinks.mockResolvedValue([]);
  mocks.fetchRedPersonMedia.mockResolvedValue([]);
  mocks.fetchMediaBibliotek.mockResolvedValue([]);
  mocks.fetchExistingMediaBySha.mockResolvedValue(null);
  mocks.fetchForaeldreUkendtMarkering.mockResolvedValue(null);
  mocks.fetchForaeldreSlot.mockResolvedValue(null);
  mocks.fetchBarnFamilie.mockResolvedValue(null);
  mocks.loadModel.mockResolvedValue(null);
  mocks.hentHistorik.mockResolvedValue({ saet: [], naeste_foer_id: null });
});

async function vaelgFilOgGem(oevetilstand = false, knap = '+ Vælg billede', gemmer = true) {
  const { container } = render(<Redaktion />);
  await screen.findByText(knap);
  const input = container.querySelector('input[type="file"]') as HTMLInputElement;
  fireEvent.change(input, { target: { files: [new File(['x'], 'opdigtet.jpg', { type: 'image/jpeg' })] } });
  const titel = await screen.findByPlaceholderText('Titel');
  fireEvent.change(titel, { target: { value: 'Opdigtet titel' } });
  if (oevetilstand) await slaaOevetilstandTil();
  fireEvent.click(screen.getByText('Gem'));
  if (!gemmer) return titel as HTMLInputElement;
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'uploadMedia' });
  return titel as HTMLInputElement;
}

describe('Redaktion — medieupload lukker kun ved gemt upload', () => {
  test('øvetilstand: filen og titlen bliver stående', async () => {
    mocks.submitChange.mockResolvedValue({ dryRun: true, call: { fn: 'red_upload_media', args: {} }, direkte: true });
    const titel = await vaelgFilOgGem(true);
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ dryRun: true });
    await waitFor(() => expect(screen.getByRole('status').textContent).toMatch(/Øvetilstand: ville/));
    expect(screen.getByPlaceholderText('Titel')).toBe(titel);
    expect(titel.value).toBe('Opdigtet titel');
    expect(screen.queryByText('+ Vælg billede')).toBeNull();
  });

  test('fejl: filen og titlen bliver stående', async () => {
    mocks.submitChange.mockRejectedValue(new Error('LEVENDE_UAENDRET'));
    const titel = await vaelgFilOgGem();
    await screen.findByRole('dialog'); // fejlvinduet
    expect(screen.getByPlaceholderText('Titel')).toBe(titel);
    expect(titel.value).toBe('Opdigtet titel');
  });

  test('LIVE: formularen ryddes', async () => {
    mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'red_upload_media', args: {} }, direkte: true, result: 5 });
    await vaelgFilOgGem();
    await screen.findByText('+ Vælg billede');
    expect(screen.queryByPlaceholderText('Titel')).toBeNull();
  });
});

describe('Redaktion — »+ Upload billede« under Billeder', () => {
  const findes = (uploadStatus: string) => ({ id: '77', titel: 'Opdigtet titel', uploadStatus, storagePath: 'l.jpg', thumbUrl: null });
  beforeEach(() => { window.history.pushState(null, '', '/redaktion/media'); });

  test('LIVE: billedet gemmes uden tilknytning, og dets filside åbnes', async () => {
    mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'red_upload_media', args: {} }, direkte: true, result: 5 });
    await vaelgFilOgGem(false, '+ Upload billede');
    const { payload } = mocks.submitChange.mock.calls[0][0];
    expect(payload).not.toHaveProperty('afbildetPersonId');
    expect(payload).not.toHaveProperty('objektType');
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/media/5'));
    expect(screen.queryByPlaceholderText('Titel')).toBeNull();
  });

  test('går redaktøren et andet sted hen, mens billedet gemmes, vinder redaktørens valg', async () => {
    let svar!: (v: unknown) => void;
    mocks.submitChange.mockReturnValue(new Promise((r) => { svar = r; }));
    await vaelgFilOgGem(false, '+ Upload billede');
    fireEvent.click(screen.getByRole('link', { name: /Personer/ }));
    expect(window.location.pathname).toBe('/redaktion/media');
    svar({ dryRun: false, call: { fn: 'red_upload_media', args: {} }, direkte: true, result: 5 });
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/person'));
  });

  test('øvetilstand: filen og titlen bliver stående', async () => {
    mocks.submitChange.mockResolvedValue({ dryRun: true, call: { fn: 'red_upload_media', args: {} }, direkte: true });
    expect((await vaelgFilOgGem(true, '+ Upload billede')).value).toBe('Opdigtet titel');
    expect(window.location.pathname).toBe('/redaktion/media');
  });

  test('findes billedet allerede, gemmes intet, og filsiden kan åbnes', async () => {
    mocks.fetchExistingMediaBySha.mockResolvedValue(findes('klar'));
    await vaelgFilOgGem(false, '+ Upload billede', false);
    await screen.findByText('Billedet findes allerede');
    expect(screen.queryByText(/Tilknyt til/)).toBeNull();
    fireEvent.click(screen.getByText('Åbn filsiden'));
    fireEvent.click(await screen.findByText('Forlad uden at gemme')); // titlen er ikke gemt
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/media/77'));
    expect(mocks.submitChange).not.toHaveBeenCalled();
  });

  test('forslagsstilleren ser ikke knappen', async () => {
    mocks.currentSession.mockResolvedValue({ ...session, role: 'slaegtning' });
    render(<Redaktion />);
    await screen.findByLabelText('Søg i medier');
    expect(screen.queryByText('+ Upload billede')).toBeNull();
  });
});
