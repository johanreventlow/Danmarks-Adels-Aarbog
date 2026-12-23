// @vitest-environment jsdom
// Opgave 3 (redaktion etape 1): bogens embeder og godser kan ikke slettes med ét klik. En række, der er læst
// ud af bogen, viser »Fra bogen« og en forklaring i stedet for krydset; øvrige rækker får et kryds, der er en
// rigtig knap med navn (»Fjern <navn>«).
// Et ejerforhold, redaktionen selv har tilføjet, trækkes tilbage med »Træk tilbage«, der spørger først.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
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
  fetchEntityRecords: vi.fn(),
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
  fetchLineages: mocks.fetchLineages,
  fetchRedObjectMedia: mocks.fetchRedObjectMedia,
  fetchEntityRecords: mocks.fetchEntityRecords,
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
import { useUgemt } from '../data/ugemt';
import { navigate } from '../router';
import { buildRpcCall, type Change } from '../data/redaktionWrite';

const FORKLARING = 'Bogens udsagn slettes ikke. Er det læst forkert, rettes det.';
const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const person = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });
const relation = (over: Partial<{ relationId: number; art: 'hverv' | 'gods'; navn: string; rolle: string; periode: string; objektType: string; objektId: string; oprindelse: 'bog' | 'redaktion' | 'ingen' | 'ukendt'; kildeTekst: string | null }>) => ({
  relationId: -1, art: 'hverv' as const, objektType: 'organisation', objektId: '-11', navn: 'Eksempelembede', rolle: 'medlem', periode: '1700–1710',
  oprindelse: 'ingen' as const, kildeTekst: null, ...over,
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
  mocks.fetchEntityRecords.mockResolvedValue([{ id: '900011', label: 'Eksempelgård', sub: '', badge: '' }]);
  mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'x', args: {} }, direkte: true });
});

describe('Embeder & godser — bogens udsagn har intet kryds', () => {
  test('bogens embede har ingen Fjern-knap, men »Fra bogen« med forklaring', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ oprindelse: 'bog' })]);
    render(<Redaktion />);
    expect(await screen.findByText('Eksempelembede')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Fjern Eksempelembede · medlem · 1700–1710' })).toBeNull();
    expect(screen.getByText('Fra bogen')).toBeTruthy();
    // Forklaringen er synlig tekst, ikke kun en title (kan læses uden mus)
    expect(screen.getByText(FORKLARING)).toBeTruthy();
  });

  test('et embede uden påstand har Fjern-knap', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ oprindelse: 'ingen' })]);
    render(<Redaktion />);
    expect(await screen.findByText('Eksempelembede')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Fjern Eksempelembede · medlem · 1700–1710' })).toBeTruthy();
    expect(screen.queryByText('Fra bogen')).toBeNull();
    expect(screen.queryByText(FORKLARING)).toBeNull();
  });

  test('et gods fra bogen er beskyttet; et redaktør-gods kan fjernes', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([
      relation({ relationId: -2, art: 'gods', navn: 'Eksempelgård', oprindelse: 'bog' }),
      relation({ relationId: -3, art: 'gods', navn: 'Prøvegård', oprindelse: 'ingen' }),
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
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ oprindelse: 'ukendt' })]);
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

const EGET = {
  relationId: 900001, art: 'gods' as const, objektType: 'estate', objektId: '900011', navn: 'Eksempelgård', rolle: 'ejer',
  periode: '1720–1730', oprindelse: 'redaktion' as const, kildeTekst: 'Eksempeludgaven, s. 12',
};
const BOGENS_GODS = { ...EGET, relationId: 900002, oprindelse: 'bog' as const, kildeTekst: null };
const TRAEK = 'Træk tilbage Eksempelgård · ejer · 1720–1730';
const KOPI = 'Er det en fejlagtig kopi, kan oprettelsen fortrydes i godsets historik.';

describe('Redaktionens egne ejerforhold', () => {
  test('rækken viser »Tilføjet af redaktionen · <kilde, side>« og »Træk tilbage«, intet kryds', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation(EGET)]);
    render(<Redaktion />);
    expect(await screen.findByRole('button', { name: TRAEK })).toBeTruthy();
    expect(screen.getByText('Tilføjet af redaktionen · Eksempeludgaven, s. 12')).toBeTruthy();
    expect(screen.queryByRole('button', { name: /^Fjern/ })).toBeNull();
    expect(screen.queryByText('Fra bogen')).toBeNull();
  });

  test('uden kilde udelades »· kilde«, både på rækken og i dialogen', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ ...EGET, kildeTekst: null })]);
    render(<Redaktion />);
    fireEvent.click(await screen.findByRole('button', { name: TRAEK }));
    expect(screen.getByText('Tilføjet af redaktionen')).toBeTruthy();
    expect((await screen.findByRole('dialog')).textContent).not.toContain('Kilde');
  });

  test('traek_tilbage_spoerger: Annullér sender intet; bekræft sender red_slet_relation med id\'et', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation(EGET)]);
    render(<Redaktion />);
    fireEvent.click(await screen.findByRole('button', { name: TRAEK }));
    let d = await screen.findByRole('dialog');
    expect(within(d).getByRole('heading', { name: 'Træk ejerforholdet tilbage?' })).toBeTruthy();
    for (const t of ['Eksempelgård', 'ejer', '1720–1730', 'Eksempeludgaven, s. 12', 'Kan fortrydes under Historik.']) {
      expect(d.textContent).toContain(t);
    }
    fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: TRAEK }));
    d = await screen.findByRole('dialog');
    fireEvent.click(within(d).getByRole('button', { name: 'Træk tilbage' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(buildRpcCall(mocks.submitChange.mock.calls[0][0] as Change)).toEqual({ fn: 'red_slet_relation', args: { p_relation_id: 900001 } });
  });

  test('databasens RELATION_BOGENS_UDSAGN vises på dansk, og rækken bliver', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation(EGET)]);
    mocks.submitChange.mockRejectedValue(new Error('RELATION_BOGENS_UDSAGN: Bogens udsagn slettes ikke. Er det læst forkert, rettes det.'));
    render(<Redaktion />);
    fireEvent.click(await screen.findByRole('button', { name: TRAEK }));
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Træk tilbage' }));
    expect(await screen.findByText(FORKLARING)).toBeTruthy();
    expect(document.body.textContent).not.toContain('RELATION_BOGENS_UDSAGN');
    expect(screen.getByRole('button', { name: TRAEK })).toBeTruthy();
  });

  test('»redaktion« på et hverv (kan ikke forekomme i dag) giver intet kryds', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ oprindelse: 'redaktion' })]);
    render(<Redaktion />);
    expect(await screen.findByText('Tilføjet af redaktionen')).toBeTruthy();
    expect(screen.queryByRole('button', { name: /^(Fjern|Træk tilbage)/ })).toBeNull();
  });

  const afvis = () => mocks.submitChange.mockRejectedValue(new Error('RELATION_BOGENS_UDSAGN: Bogens udsagn slettes ikke. Er det læst forkert, rettes det.'));
  const traekTilbage = async () => {
    fireEvent.click(await screen.findByRole('button', { name: TRAEK }));
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Træk tilbage' }));
  };

  test('efter RELATION_BOGENS_UDSAGN hentes relationerne igen: knappen er væk, og beskeden står', async () => {
    mocks.fetchPersonRelationer.mockResolvedValueOnce([relation(EGET)]).mockResolvedValue([relation(BOGENS_GODS)]);
    afvis();
    render(<Redaktion />);
    await traekTilbage();
    expect(await screen.findByText('Fra bogen')).toBeTruthy();
    expect(screen.queryByRole('button', { name: TRAEK })).toBeNull();
    expect(screen.getByText('Træk ejerforholdet tilbage fejlede')).toBeTruthy();
    expect(screen.getByText(FORKLARING)).toBeTruthy();
    expect(mocks.fetchPersonRelationer).toHaveBeenLastCalledWith('-1', { redaktion: true });
  });

  test('kan relationerne ikke hentes igen efter afvisningen, siger intet, at ændringen er gemt (#552)', async () => {
    mocks.fetchPersonRelationer.mockResolvedValueOnce([relation(EGET)]).mockRejectedValue(new Error('opdigtet hentefejl'));
    afvis();
    render(<Redaktion />);
    await traekTilbage();
    expect(await screen.findByText(/Relationerne kunne ikke hentes igen/)).toBeTruthy();
    expect(document.body.textContent).not.toMatch(/Ændringen er gemt/);
    expect(screen.getByText('Træk ejerforholdet tilbage fejlede')).toBeTruthy();
  });

  test('et sent svar på genhentningen rammer ikke en anden person', async () => {
    let svar: (v: unknown) => void = () => {};
    mocks.fetchPersonRelationer.mockResolvedValueOnce([relation(EGET)])
      .mockImplementationOnce(() => new Promise((r) => { svar = r; }))
      .mockResolvedValue([relation({ navn: 'Bents Embede' })]);
    afvis();
    render(<Redaktion />);
    await traekTilbage();
    await waitFor(() => expect(mocks.fetchPersonRelationer).toHaveBeenCalledTimes(2));
    act(() => navigate('/redaktion/person/-2'));
    expect(await screen.findByText('Bents Embede')).toBeTruthy();
    await act(async () => { svar([relation(BOGENS_GODS)]); });
    expect(screen.getByText('Bents Embede')).toBeTruthy();
    expect(screen.queryByText('Eksempelgård')).toBeNull();
  });

  test('en anden fejl henter ikke relationerne igen', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation(EGET)]);
    mocks.submitChange.mockRejectedValue(new Error('timeout'));
    render(<Redaktion />);
    await traekTilbage();
    expect(await screen.findByText('Træk ejerforholdet tilbage fejlede')).toBeTruthy();
    expect(mocks.fetchPersonRelationer).toHaveBeenCalledTimes(1);
  });

  test('ukendt oprindelse giver hverken kryds, »Træk tilbage« eller historiklink', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ ...EGET, oprindelse: 'ukendt' })]);
    render(<Redaktion />);
    expect(await screen.findByText('Kilden kunne ikke kontrolleres')).toBeTruthy();
    expect(screen.queryByRole('button', { name: /^(Fjern|Træk tilbage)/ })).toBeNull();
    expect(screen.queryByRole('link', { name: 'Se historik på godset' })).toBeNull();
  });

  test('redaktionen beder om oprindelsen', async () => {
    render(<Redaktion />);
    await waitFor(() => expect(mocks.fetchPersonRelationer).toHaveBeenCalledWith('-1', { redaktion: true }));
    expect(mocks.fetchPersonRelationer).not.toHaveBeenCalledWith('-1', { redaktion: false });
  });
});

// En ugemt formular et vilkårligt sted på siden: vagten er ét fælles register.
function UgemtTekst() {
  useUgemt({ noegle: 'eksempel', navn: 'Eksempeltekst', aendret: true, nulstil: () => {} });
  return null;
}

describe('Bogens gods — »Se historik på godset«', () => {
  test('forklaringen nævner kopien, og linket åbner godsets historik med fokus', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation(BOGENS_GODS)]);
    render(<Redaktion />);
    const link = await screen.findByRole('link', { name: 'Se historik på godset' });
    expect(screen.getByText(`${FORKLARING} ${KOPI}`)).toBeTruthy();
    fireEvent.click(link);
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/estate/900011'));
    await waitFor(() => expect(document.activeElement?.id).toBe('historik'));
    expect(mocks.hentHistorik.mock.calls.some((c) => c[0] === 'estate' && c[1] === '900011')).toBe(true);
  });

  test('et embede fra bogen har hverken linket eller sætningen om kopien', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation({ oprindelse: 'bog' })]);
    render(<Redaktion />);
    expect(await screen.findByText(FORKLARING)).toBeTruthy();
    expect(screen.queryByRole('link', { name: 'Se historik på godset' })).toBeNull();
    expect(screen.queryByText(new RegExp(KOPI))).toBeNull();
  });

  test('med ugemt tekst spørges der først; »Bliv« forlader ikke siden', async () => {
    mocks.fetchPersonRelationer.mockResolvedValue([relation(BOGENS_GODS)]);
    render(<><Redaktion /><UgemtTekst /></>);
    fireEvent.click(await screen.findByRole('link', { name: 'Se historik på godset' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Bliv' }));
    expect(window.location.pathname).toBe('/redaktion/person/-1');
    expect(screen.getByRole('link', { name: 'Se historik på godset' })).toBeTruthy();
  });

  test('andre roller: ingen ny adfærd og ingen opslag af oprindelsen', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    mocks.fetchPersonRelationer.mockResolvedValue([relation(BOGENS_GODS)]);
    render(<Redaktion />);
    expect(await screen.findByText(FORKLARING)).toBeTruthy();
    expect(screen.queryByRole('link', { name: 'Se historik på godset' })).toBeNull();
    expect(mocks.fetchPersonRelationer).toHaveBeenCalledWith('-1', { redaktion: false });
    expect(mocks.fetchPersonRelationer).not.toHaveBeenCalledWith('-1', { redaktion: true });
  });
});
