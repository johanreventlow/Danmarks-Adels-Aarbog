// @vitest-environment jsdom
// Opgave 3 (redaktion etape 1): bogens embeder og godser kan ikke slettes med ét klik. En række, der er læst
// ud af bogen, viser »Fra bogen« og en forklaring i stedet for krydset; øvrige rækker får et kryds, der er en
// rigtig knap med navn (»Fjern <navn>«).
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';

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
  fetchLineages: vi.fn(),
  fetchRedObjectMedia: vi.fn(),
  hentHistorik: vi.fn(),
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
  fetchLineages: mocks.fetchLineages,
  fetchRedObjectMedia: mocks.fetchRedObjectMedia,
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

import Redaktion from '../Redaktion';

const FORKLARING = 'Bogens udsagn slettes ikke. Er det læst forkert, rettes det.';
const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const person = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });
const relation = (over: Partial<{ relationId: number; art: 'hverv' | 'gods'; navn: string; rolle: string; periode: string; fraBogen: boolean; kildeUkendt: boolean }>) => ({
  relationId: -1, art: 'hverv' as const, objektType: 'organisation', objektId: '-11', navn: 'Eksempelembede', rolle: 'medlem', periode: '1700–1710',
  fraBogen: false, ...over,
});

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/-1');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([person('-1', 'Anna Eksempel'), person('-2', 'Bent Eksempel')]);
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
  mocks.hentHistorik.mockResolvedValue({ saet: [], naeste_foer_id: null });
  mocks.fetchRedObjectMedia.mockResolvedValue([]);
  mocks.loadModel.mockResolvedValue(null);
  mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'x', args: {} }, direkte: true });
});

describe('Embeder & godser — bogens udsagn har intet kryds', () => {
  test('bogens embede har ingen Fjern-knap, men »Fra bogen« med forklaring', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ fraBogen: true })]);
    render(<Redaktion />);
    expect(await screen.findByText('Eksempelembede')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Fjern Eksempelembede · medlem · 1700–1710' })).toBeNull();
    expect(screen.getByText('Fra bogen')).toBeTruthy();
    // Forklaringen er synlig tekst, ikke kun en title (kan læses uden mus)
    expect(screen.getByText(FORKLARING)).toBeTruthy();
  });

  test('et embede uden påstand har Fjern-knap', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ fraBogen: false })]);
    render(<Redaktion />);
    expect(await screen.findByText('Eksempelembede')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Fjern Eksempelembede · medlem · 1700–1710' })).toBeTruthy();
    expect(screen.queryByText('Fra bogen')).toBeNull();
    expect(screen.queryByText(FORKLARING)).toBeNull();
  });

  test('et gods fra bogen er beskyttet; et redaktør-gods kan fjernes', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([
      relation({ relationId: -2, art: 'gods', navn: 'Eksempelgård', fraBogen: true }),
      relation({ relationId: -3, art: 'gods', navn: 'Prøvegård', fraBogen: false }),
    ]);
    render(<Redaktion />);
    expect(await screen.findByText('Eksempelgård')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Fjern Eksempelgård · medlem · 1700–1710' })).toBeNull();
    expect(screen.getAllByText('Fra bogen')).toHaveLength(1);
    fireEvent.click(screen.getByRole('button', { name: 'Fjern Prøvegård · medlem · 1700–1710' }));
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Fjern godset' })); // spørger først (#552)
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalled());
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'sletRelation', relationId: '-3' });
  });

  test('fjern-knappen er et rigtigt tastaturmål, ikke et klikbart tegn', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({})]);
    render(<Redaktion />);
    const knap = await screen.findByRole('button', { name: 'Fjern Eksempelembede · medlem · 1700–1710' });
    expect(knap.tagName).toBe('BUTTON');
    expect(knap.getAttribute('type')).toBe('button');
  });
});

describe('Embeder & godser — kilden kunne ikke kontrolleres', () => {
  test('en række med ukendt kilde påstår ikke »Fra bogen« og har ingen Fjern-knap', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ fraBogen: true, kildeUkendt: true })]);
    render(<Redaktion />);
    expect(await screen.findByText('Eksempelembede')).toBeTruthy();
    expect(screen.getByText('Kilden kunne ikke kontrolleres')).toBeTruthy();
    expect(screen.getByText('Rækken kan ikke fjernes, før kilden er kontrolleret.')).toBeTruthy();
    expect(screen.queryByText('Fra bogen')).toBeNull();
    expect(screen.queryByText(FORKLARING)).toBeNull();
    expect(screen.queryByRole('button', { name: /^Fjern/ })).toBeNull();
  });
});

describe('Embeder & godser — to rækker med samme navn kan skelnes', () => {
  test('knapnavnet har rolle og periode, når der er en meta', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([
      relation({ relationId: -1, rolle: 'medlem', periode: '1722–1730' }),
      relation({ relationId: -2, rolle: 'formand', periode: '1740–1745' }),
    ]);
    render(<Redaktion />);
    expect(await screen.findByRole('button', { name: 'Fjern Eksempelembede · medlem · 1722–1730' })).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Fjern Eksempelembede · formand · 1740–1745' })).toBeTruthy();
  });

  test('uden meta er knapnavnet uændret', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ rolle: '', periode: '' })]);
    render(<Redaktion />);
    expect(await screen.findByRole('button', { name: 'Fjern Eksempelembede' })).toBeTruthy();
  });
});

describe('linkRow til børn og samme person beholder fjern-handlingen som navngiven knap', () => {
  test('barn og samme-person-link har »Fjern <navn>«', async () => {
    mocks.fetchPersonFamilie.mockResolvedValue({
      somBarn: [],
      somPartner: [{
        familyId: '-10', type: 'vielse',
        partnere: [{ personId: '-3', navn: 'Clara Eksempel', aar: '', konfidens: null, ordinal: null }],
        boern: [{ personId: '-4', navn: 'Dorte Eksempel', aar: '', rolle: 'barn', konfidens: null, ordinal: 1 }],
      }],
    });
    mocks.fetchSammeSomLinks.mockResolvedValue([{ relationId: '-20', retning: 'alias', modpartId: '-2' }]);
    render(<Redaktion />);
    expect(await screen.findByRole('button', { name: 'Fjern Dorte Eksempel · barn' })).toBeTruthy();
    expect(await screen.findByRole('button', { name: /^Fjern Bent Eksempel/ })).toBeTruthy();
    expect(screen.queryByText('Fra bogen')).toBeNull();
  });
});
