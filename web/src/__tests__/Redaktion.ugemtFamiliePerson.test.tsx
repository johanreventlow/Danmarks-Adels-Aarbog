// @vitest-environment jsdom
// Opgave 7B (#552): familiearkets formularer og »Opret person« melder ugemte ændringer, og en gemt værdi kan ikke genåbnes i sin
// gamle form, mens listen hentes igen. Opdigtede data, negative id'er.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, onTestFinished, test, vi } from 'vitest';
import type { FamilieArk, FamiliePaastand } from '../data/familieArk';
import { navigate, usePath } from '../router';
import { ugemteFormularer } from '../data/ugemt';

const mocks = vi.hoisted(() => ({
  fetchRedaktionPersoner: vi.fn(), fetchFamilieArk: vi.fn(), submitChange: vi.fn(),
}));
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({
  currentSession: vi.fn(async () => ({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' })), onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn(),
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner,
  fetchSources: vi.fn(async () => [{ id: -61, titel: 'Opdigtet bog', udgave: 'Eksempeludgave', aar: 1901, slags: 'bog' }]),
  fetchSammeSomPar: vi.fn(async () => []), fetchForaeldreKonfliktAntal: vi.fn(async () => 0),
  fetchPersonEvidence: vi.fn(async () => ({ felter: {}, koen: null })), fetchHaendelserForPerson: vi.fn(async () => []),
  fetchStoriesForPerson: vi.fn(async () => []), fetchNarrativer: vi.fn(async () => []),
  fetchPersonFamilie: vi.fn(async () => ({ somPartner: [], somBarn: [] })), fetchPersonRelationer: vi.fn(async () => []),
  fetchSammeSomLinks: vi.fn(async () => []), fetchRedPersonMedia: vi.fn(async () => []),
  fetchForaeldreUkendtMarkering: vi.fn(async () => null), fetchForaeldreSlot: vi.fn(async () => null), fetchBarnFamilie: vi.fn(async () => null),
}));
vi.mock('../data/familieArk', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/familieArk')>()), fetchFamilieArk: mocks.fetchFamilieArk,
}));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()), hentHistorik: vi.fn(async () => ({ saet: [], naeste_foer_id: null })),
}));
vi.mock('../data/model', () => ({ loadModel: vi.fn(async () => null) }));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()), submitChange: mocks.submitChange,
}));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';

const pers = (id: string, navn: string) => ({ id, navn, aar: '', born: null, levende: false, privat: false, efternavnAfledt: false });
const svar = (dryRun: boolean, result?: unknown) => ({ dryRun, call: { fn: 'x', args: {} }, direkte: true, result });

// Ingen skrivning er ventet, medmindre prøven selv siger, hvad den svarer: `live()` (gemt) eller `oeve()` (øvesvar).
// Siden fanger selv en afvist skrivning, så navnet huskes og kræves tomt efter hver prøve. Kravet stilles i
// onTestFinished: et kast i afterEach ville springe oprydningen over og fælde de næste prøver med.
const uventede: string[] = [];
const uventet = async (c: { art: string }) => { uventede.push(c.art); throw new Error(`Uventet skrivning: ${c.art}`); };
const oeve = () => { mocks.submitChange.mockResolvedValue(svar(true)); };
beforeEach(() => { onTestFinished(() => { expect(uventede.splice(0)).toEqual([]); }); });
const paastand = (assertionId: string, dateRaw: string, over: Partial<FamiliePaastand> = {}): FamiliePaastand => ({
  assertionId, dateRaw, dateMin: `${dateRaw}-01-01`, dateMax: `${dateRaw}-12-31`, valgt: assertionId === '-81', sourceIds: [], sideTrykt: null, uforanderlig: false, ...over,
});
const medlem = (personId: string, rolle: string, ordinal: number | null = null) => ({ personId, rolle, ordinal, konfidens: null });
const familie = (familyId: string, paastande: FamiliePaastand[], over: Partial<FamilieArk> = {}): FamilieArk => ({
  familyId, type: 'vielse', partnere: [medlem('-1', 'partner')], boern: [medlem('-3', 'barn', 10), medlem('-4', 'barn', 20)], sourceIds: [],
  begivenheder: paastande.length ? [{ factId: `-9${familyId.slice(1)}`, faktatype: 'vielse', stedId: null, sted: null, tilbagetrukket: false, paastande }] : [], ...over,
});
const ALLE = () => [familie('-5', [paastand('-81', '1702'), paastand('-82', '1704')]), familie('-6', [paastand('-83', '1750')])];

function App() {
  return usePath().startsWith('/redaktion') ? <Redaktion /> : <div>Websiden</div>;
}
const iRo = () => act(async () => { await new Promise((r) => setTimeout(r, 40)); });
const klik = (navn: string) => fireEvent.click(screen.getByRole('button', { name: navn }));
// En skrivning på familien uden for formularen: tilliden til et barn.
const andenAendring = () => skriv(screen.getByLabelText('Tillid til Carl Eksempel som barn'), 'formodet');
const knap = (navn: string) => screen.getByRole<HTMLButtonElement>('button', { name: navn });
const skriv = (el: HTMLElement, v: string) => fireEvent.change(el, { target: { value: v } });
const dato = () => screen.getByLabelText<HTMLInputElement>('Dato');
const noegler = () => ugemteFormularer().map((f) => f.noegle);
// Redaktøren starter uden øvetilstand (#552); herfra svarer skrivningen, at den er gemt.
const live = () => { mocks.submitChange.mockResolvedValue(svar(false)); };
const ugemtDialog = () => screen.queryByRole('dialog', { name: 'Du har ugemte ændringer' });
const findUgemtDialog = () => screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
const sti = () => window.location.pathname;
function udsat<T>() {
  let loes!: (v: T) => void; let afvis!: (e: Error) => void;
  const loefte = new Promise<T>((a, b) => { loes = a; afvis = b; });
  return { loefte, loes, afvis };
}

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  navigate('/redaktion/family/-5');
  mocks.fetchRedaktionPersoner.mockResolvedValue([pers('-1', 'Anna Eksempel'), pers('-2', 'Bent Eksempel'), pers('-3', 'Carl Eksempel'), pers('-4', 'Dora Eksempel')]);
  mocks.fetchFamilieArk.mockReset().mockImplementation(async () => ALLE());
  mocks.submitChange.mockReset().mockImplementation(uventet);
});
afterEach(iRo);

const aabnRet = async (aar = '1702') => { fireEvent.click(await screen.findByRole('button', { name: `Ret vielse ${aar}` })); return dato(); };

describe('familiens formularer', () => {
  test.each([
    { form: 'ret', noegle: 'familie:-5:ret:-81', navn: 'Ret vielse', aabn: () => aabnRet(), gem: 'Gem ændring' },
    { form: 'tilføj påstand', noegle: 'familie:-5:tilfoej:-95', navn: 'Ny påstand om vielse', gem: 'Registrér',
      aabn: async () => { fireEvent.click(await screen.findByRole('button', { name: '+ Tilføj påstand' })); return dato(); } },
    { form: 'ny begivenhed', noegle: 'familie:-5:opret:skilsmisse', navn: 'Ny skilsmisse', gem: 'Registrér',
      aabn: async () => { fireEvent.click(await screen.findByRole('button', { name: '+ Tilføj skilsmisse' })); return dato(); } },
  ])('$form: åbn → ingen; skriv → navnet; tilbage → ingen; øvelse og fejl → stadig; låst under gem; gemt → ingen', async ({ noegle, navn, aabn, gem }) => {
    render(<App />);
    const felt = await aabn();
    await slaaOevetilstandTil();
    oeve();
    const foer = felt.value;
    expect(noegler()).toEqual([]);
    skriv(felt, '1703');
    expect(ugemteFormularer()).toEqual([{ noegle, navn }]);
    skriv(felt, foer);
    expect(noegler()).toEqual([]);
    skriv(felt, '1703');
    klik(gem);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await iRo();
    expect(noegler()).toEqual([noegle]);
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true })); // fra igen
    live();
    mocks.submitChange.mockRejectedValueOnce(new Error('opdigtet fejl'));
    klik(gem);
    fireEvent.click(within(await screen.findByRole('dialog', { name: /fejlede/ })).getByRole('button', { name: 'Luk' }));
    await iRo();
    expect(noegler()).toEqual([noegle]);
    const svaret = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svaret.loefte);
    klik(gem);
    await waitFor(() => expect(felt.matches(':disabled')).toBe(true));
    const annuller = within(screen.getByRole('group', { name: navn })).getByRole('button', { name: 'Annullér' });
    expect(annuller.matches(':disabled')).toBe(true);
    fireEvent.click(annuller);
    expect(dato().value).toBe('1703');
    await act(async () => { svaret.loes(svar(false)); });
    await waitFor(() => expect(noegler()).toEqual([]));
    expect(screen.queryByRole('group', { name: navn })).toBeNull();
    expect(ugemtDialog()).toBeNull();
  });

  test('kun kilden er ændret: også ugemt', async () => {
    render(<App />);
    await aabnRet();
    skriv(screen.getByLabelText(/^Note/), 'Opdigtet note');
    expect(noegler()).toEqual(['familie:-5:ret:-81']);
  });

  test('Annullér kasserer uden at spørge, og formularen åbner med den gemte værdi', async () => {
    render(<App />);
    skriv(await aabnRet(), '1703');
    klik('Annullér');
    expect(ugemtDialog()).toBeNull();
    expect(noegler()).toEqual([]);
    expect((await aabnRet()).value).toBe('1702');
  });

  test('skift til en anden familie spørger; efter »Forlad« følger formularen ikke med', async () => {
    render(<App />);
    skriv(await aabnRet(), '1703');
    const anden = screen.getAllByRole('link').find((a) => a.getAttribute('href') === '/redaktion/family/-6')!;
    fireEvent.click(anden);
    await findUgemtDialog();
    klik('Bliv');
    expect(sti()).toBe('/redaktion/family/-5');
    expect(dato().value).toBe('1703');
    fireEvent.click(anden);
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    await screen.findByRole('button', { name: 'Ret vielse 1750' });
    expect(screen.queryByLabelText('Dato')).toBeNull();
    expect(noegler()).toEqual([]);
  });

  test('en åben »+ Tilføj skilsmisse« uden tekst følger heller ikke med til den næste familie', async () => {
    render(<App />);
    fireEvent.click(await screen.findByRole('button', { name: '+ Tilføj skilsmisse' }));
    act(() => navigate('/redaktion/family/-6'));
    await screen.findByRole('button', { name: 'Ret vielse 1750' });
    expect(screen.queryByRole('group', { name: 'Ny skilsmisse' })).toBeNull();
  });

  test('et sent svar for én familie lukker ikke den andens formular', async () => {
    render(<App />);
    fireEvent.click(await screen.findByRole('button', { name: '+ Tilføj skilsmisse' }));
    live();
    const svaret = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svaret.loefte);
    skriv(dato(), '1710');
    klik('Registrér');
    act(() => navigate('/redaktion/family/-6'));
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    fireEvent.click(await screen.findByRole('button', { name: '+ Tilføj skilsmisse' }));
    skriv(dato(), '1755');
    await act(async () => { svaret.loes(svar(false)); });
    await iRo();
    expect(dato().value).toBe('1755');
    expect(noegler()).toEqual(['familie:-6:opret:skilsmisse']);
  });

  test('en gemt vielse kan ikke genåbnes med den gamle dato, mens listen hentes, eller når hentningen fejler', async () => {
    render(<App />);
    const felt = await aabnRet();
    live();
    skriv(felt, '1703');
    const hentning = udsat<FamilieArk[]>();
    mocks.fetchFamilieArk.mockReturnValueOnce(hentning.loefte);
    klik('Gem ændring');
    await waitFor(() => expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(2));
    expect(screen.queryByLabelText('Dato')).toBeNull();
    expect(knap('Ret vielse 1702').disabled).toBe(true);
    expect(knap('+ Tilføj påstand').disabled).toBe(true);
    fireEvent.click(knap('Ret vielse 1702'));
    expect(screen.queryByLabelText('Dato')).toBeNull();
    await act(async () => { hentning.afvis(new Error('opdigtet hentefejl')); });
    // Siden bliver stående og siger, at den kan være forældet.
    expect(await screen.findByText(/kunne ikke hentes igen.*kan være forældet/)).toBeTruthy();
    expect(knap('Ret vielse 1702').disabled).toBe(true);
    mocks.fetchFamilieArk.mockResolvedValue([familie('-5', [paastand('-81', '1703')])]);
    klik('Hent igen');
    expect((await aabnRet('1703')).value).toBe('1703');
    expect(screen.queryByText(/kan være forældet/)).toBeNull();
  });

  test('en anden ændring på familien lader en ugemt formular stå, også når genhentningen fejler', async () => {
    render(<App />);
    skriv(await aabnRet(), '1703');
    live();
    mocks.fetchFamilieArk.mockRejectedValueOnce(new Error('opdigtet hentefejl'));
    andenAendring();
    await screen.findByText(/kan være forældet/);
    expect(dato().value).toBe('1703');
    expect(noegler()).toEqual(['familie:-5:ret:-81']);
    klik('Hent igen');
    await waitFor(() => expect(screen.queryByText(/kan være forældet/)).toBeNull());
    expect(dato().value).toBe('1703');
  });

  test('en urørt formular overtager den nye dato; en ændret beholder teksten', async () => {
    render(<App />);
    await aabnRet();
    live();
    mocks.fetchFamilieArk.mockResolvedValue([familie('-5', [paastand('-81', '1707')])]);
    andenAendring();
    await waitFor(() => expect(dato().value).toBe('1707'));
    expect(noegler()).toEqual([]);
    skriv(dato(), '1708');
    mocks.fetchFamilieArk.mockResolvedValue([familie('-5', [paastand('-81', '1709')])]);
    andenAendring();
    await screen.findByRole('link', { name: /Anna Eksempel ⚭.*1709|1709/ });
    expect(dato().value).toBe('1708');
  });

  test.each([
    ['påstanden', () => [familie('-5', [paastand('-82', '1704')])]],
    ['familien', () => [familie('-6', [paastand('-83', '1750')])]],
  ])('forsvinder %s ved en genhentning, vises den ugemte tekst', async (_navn, nye) => {
    render(<App />);
    skriv(await aabnRet(), '1703, opdigtet');
    live();
    mocks.fetchFamilieArk.mockResolvedValue(nye());
    andenAendring();
    const d = await screen.findByRole('dialog', { name: /lukket/ });
    expect(d.textContent).toContain('1703, opdigtet');
    expect(noegler()).toEqual([]);
  });

  test('»Slet påstand« nævner påstandens ugemte tekst og spørger kun én gang', async () => {
    render(<App />);
    skriv(await aabnRet('1704'), '1705, opdigtet');
    live();
    klik('Slet vielse 1704');
    const d = await screen.findByRole('dialog', { name: 'Slet oplysningen?' });
    expect(d.textContent).toContain('1705, opdigtet');
    mocks.fetchFamilieArk.mockResolvedValue([familie('-5', [paastand('-81', '1702')])]);
    fireEvent.click(within(d).getByRole('button', { name: 'Slet oplysning' }));
    await waitFor(() => expect(mocks.fetchFamilieArk).toHaveBeenCalledTimes(2));
    await iRo();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(noegler()).toEqual([]);
  });

  test('»Slet påstand« lader formularen for en anden påstand stå', async () => {
    render(<App />);
    skriv(await aabnRet('1702'), '1703');
    live();
    klik('Slet vielse 1704');
    const d = await screen.findByRole('dialog', { name: 'Slet oplysningen?' });
    expect(d.textContent).not.toContain('1703');
    mocks.fetchFamilieArk.mockResolvedValue([familie('-5', [paastand('-81', '1702')])]);
    fireEvent.click(within(d).getByRole('button', { name: 'Slet oplysning' }));
    await waitFor(() => expect(screen.queryByRole('button', { name: 'Ret vielse 1704' })).toBeNull());
    expect(dato().value).toBe('1703');
  });

  test('gemmes der, mens der spørges om en anden formular, åbnes den uden flere spørgsmål', async () => {
    render(<App />);
    const felt = await aabnRet();
    live();
    skriv(felt, '1703');
    const svaret = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svaret.loefte);
    klik('Gem ændring');
    klik('+ Tilføj skilsmisse');
    await findUgemtDialog();
    await act(async () => { svaret.loes(svar(false)); });
    await waitFor(() => expect(ugemtDialog()).toBeNull());
    expect(screen.queryByRole('group', { name: 'Ret vielse' })).toBeNull();
    expect(screen.getByRole('group', { name: 'Ny skilsmisse' })).toBeTruthy();
  });
});

describe('Opret person', () => {
  const opret = () => screen.queryByRole('dialog', { name: 'Opret person' });
  const navnFelt = () => screen.getByLabelText<HTMLInputElement>('Navn');
  const aabn = async (navn = 'Egon Eksempel') => {
    navigate('/redaktion/person/-1');
    render(<App />);
    await screen.findByText('id -1');
    skriv(screen.getByPlaceholderText('Søg…'), navn);
    klik(`+ Opret person »${navn}«`);
  };

  test('åbn med forudfyldt navn → ingen; skriv → ugemt; tilbage → ingen; øvelse og fejl → stadig', async () => {
    await aabn();
    await slaaOevetilstandTil();
    oeve();
    expect(noegler()).toEqual([]);
    for (const [felt, v, foer] of [['Navn', 'Egon B. Eksempel', 'Egon Eksempel'], ['Titel/rang', 'Opdigtet titel', ''], ['Født (som kilden skriver det)', '1801', '']] as const) {
      skriv(screen.getByLabelText(felt), v);
      expect(ugemteFormularer()).toEqual([{ noegle: 'person:ny', navn: 'Opret person' }]);
      skriv(screen.getByLabelText(felt), foer);
      expect(noegler()).toEqual([]);
    }
    skriv(navnFelt(), 'Egon B. Eksempel');
    klik('Opret person');
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    await iRo();
    expect(noegler()).toEqual(['person:ny']);
    fireEvent.click(screen.getByRole('button', { name: 'Øvetilstand', pressed: true })); // fra igen
    live();
    mocks.submitChange.mockRejectedValueOnce(new Error('opdigtet fejl'));
    klik('Opret person');
    await screen.findByRole('dialog', { name: /fejlede/ });
    expect(noegler()).toEqual(['person:ny']);
    expect(navnFelt().value).toBe('Egon B. Eksempel');
  });

  test.each([
    ['Escape', () => fireEvent.keyDown(document, { key: 'Escape' })],
    ['klik udenfor', () => fireEvent.click(opret()!.parentElement!)],
  ])('%s spørger ved ændret indhold, men lukker en urørt dialog', async (_navn, luk) => {
    await aabn();
    skriv(navnFelt(), 'Egon B. Eksempel');
    luk();
    await findUgemtDialog();
    fireEvent.keyDown(document, { key: 'Escape' }); // rammer kun spørgsmålet: »Bliv«
    expect(ugemtDialog()).toBeNull();
    expect(navnFelt().value).toBe('Egon B. Eksempel');
    luk();
    await findUgemtDialog();
    klik('Forlad uden at gemme');
    expect(opret()).toBeNull();
    klik('+ Opret person »Egon Eksempel«');
    expect(navnFelt().value).toBe('Egon Eksempel');
    luk();
    expect(ugemtDialog()).toBeNull();
    expect(opret()).toBeNull();
  });

  test('Annullér kasserer uden at spørge', async () => {
    await aabn();
    skriv(navnFelt(), 'Egon B. Eksempel');
    klik('Annullér');
    expect(opret()).toBeNull();
    expect(ugemtDialog()).toBeNull();
  });

  test('under oprettelsen er alt låst, og dialogen kan ikke lukkes; bagefter er intet ugemt, og personen åbnes', async () => {
    await aabn();
    skriv(navnFelt(), 'Egon B. Eksempel');
    live();
    const svaret = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svaret.loefte);
    klik('Opret person');
    await waitFor(() => expect(navnFelt().matches(':disabled')).toBe(true));
    fireEvent.keyDown(document, { key: 'Escape' });
    fireEvent.click(opret()!.parentElement!);
    fireEvent.click(screen.getByRole('button', { name: 'Annullér' }));
    expect(ugemtDialog()).toBeNull();
    expect(opret()).toBeTruthy();
    await act(async () => { svaret.loes(svar(false, -77)); });
    await waitFor(() => expect(sti()).toBe('/redaktion/person/-77'));
    expect(opret()).toBeNull();
    expect(noegler()).toEqual([]);
  });

  test('spørges der om at gå et andet sted hen under oprettelsen, svarer gemmet, og den nye person åbnes ikke oveni', async () => {
    await aabn();
    skriv(navnFelt(), 'Egon B. Eksempel');
    live();
    const svaret = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svaret.loefte);
    klik('Opret person');
    act(() => navigate('/redaktion/person/-2'));
    await findUgemtDialog();
    await act(async () => { svaret.loes(svar(false, -77)); });
    await waitFor(() => expect(sti()).toBe('/redaktion/person/-2'));
    await iRo();
    expect(sti()).toBe('/redaktion/person/-2');
    expect(opret()).toBeNull();
  });

  test('skift af person lukker en urørt dialog; et sent svar rører ikke en nyåbnet dialog, men koblingen gennemføres', async () => {
    navigate('/redaktion/person/-1');
    render(<App />);
    fireEvent.click(await screen.findByText('+ Opret et nyt forhold'));
    skriv(screen.getAllByPlaceholderText('Søg…').at(-1)!, 'Egon Eksempel');
    klik('+ Findes ikke? Opret »Egon Eksempel«');
    live();
    const svaret = udsat<unknown>();
    mocks.submitChange.mockReturnValueOnce(svaret.loefte);
    klik('Opret person');
    act(() => navigate('/redaktion/person/-2'));
    await screen.findByText('id -2');
    expect(opret()).toBeNull();
    klik('+ Opret person');
    skriv(navnFelt(), 'Frida Eksempel');
    await act(async () => { svaret.loes(svar(false, -77)); });
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
    expect(mocks.submitChange.mock.calls[1][0]).toMatchObject({ art: 'opretUnion', subjektId: '-1', payload: { partnerA: '-1', partnerB: '-77' } });
    await iRo();
    expect(navnFelt().value).toBe('Frida Eksempel');
    expect(noegler()).toEqual(['person:ny']);
    expect(sti()).toBe('/redaktion/person/-2');
  });
});
