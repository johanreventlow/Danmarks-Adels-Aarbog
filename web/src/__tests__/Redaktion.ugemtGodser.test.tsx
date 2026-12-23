// @vitest-environment jsdom
// Opgave 7B (#552): skift mellem godser spørger, det gemte navn overlever en langsom eller fejlet genhentning, og et artsskift på
// majoratsiden tager ikke ugemt tekst med sig. Opdigtede data, negative id'er.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, beforeEach, expect, onTestFinished, test, vi } from 'vitest';
import type { EntityRecord } from '../data/redaktionRead';
import { navigate, usePath } from '../router';
import { ugemteFormularer, useUgemt } from '../data/ugemt';

const mocks = vi.hoisted(() => ({ fetchEntityRecords: vi.fn(), submitChange: vi.fn(), fetchGodsEjerforhold: vi.fn() }));
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({
  currentSession: vi.fn(async () => ({ email: 'red@example.dk', role: 'redaktion', userId: 'u1' })), onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn(),
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchPersonRelationer: vi.fn(async () => []),
  fetchRedaktionPersoner: vi.fn(async () => [{ id: '-70', navn: 'Anna Eksempel', aar: '1750-1810' }]), fetchForaeldreKonfliktAntal: vi.fn(async () => 0), fetchRedObjectMedia: vi.fn(async () => []),
  fetchSources: vi.fn(async () => [{ id: 3, titel: 'Opdigtet bog', udgave: 'Eksempeludgave', aar: 1901, slags: 'bog' }]),
  fetchHoererUnder: vi.fn(async () => []), fetchGodsEjerforhold: mocks.fetchGodsEjerforhold, fetchEntityRecords: mocks.fetchEntityRecords,
}));
// Ingen af siderne må nå nettet: de øvrige læsninger på personsiden svarer tomt eller fejler lokalt.
vi.mock('../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../data/model', () => ({ loadModel: vi.fn(async () => null) }));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()), hentHistorik: vi.fn(async () => ({ saet: [], naeste_foer_id: null })),
}));
vi.mock('../data/redaktionWrite', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionWrite')>()), submitChange: mocks.submitChange,
}));

import Redaktion from '../Redaktion';

const gods = (id: string, label: string, slags = 'gård'): EntityRecord => ({ id, label, sub: slags, badge: '⌂', slags });
const ESTATE = () => [gods('-1', 'Eksempelgård'), gods('-2', 'Andet Eksempel'), gods('-9', 'Grevskabet Eksempel', 'grevskab')];
const svar = (dryRun: boolean) => ({ dryRun, call: { fn: 'x', args: {} }, direkte: true, result: null });

// Ingen skrivning er ventet, medmindre prøven selv siger, hvad den svarer (`live()`).
// Siden fanger selv en afvist skrivning, så navnet huskes og kræves tomt efter hver prøve. Kravet stilles i
// onTestFinished: et kast i afterEach ville springe oprydningen over og fælde de næste prøver med.
const uventede: string[] = [];
const uventet = async (c: { art: string }) => { uventede.push(c.art); throw new Error(`Uventet skrivning: ${c.art}`); };
beforeEach(() => { onTestFinished(() => { expect(uventede.splice(0)).toEqual([]); }); });
function App() { return usePath().startsWith('/redaktion') ? <Redaktion /> : <div>Websiden</div>; }
const felt = (id: string) => document.getElementById(id) as HTMLInputElement;
const skriv = (id: string, v: string) => fireEvent.change(felt(id), { target: { value: v } });
const klik = (navn: string) => fireEvent.click(screen.getByRole('button', { name: navn }));
const noegler = () => ugemteFormularer().map((f) => f.noegle);
const ugemtDialog = () => screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
const iRo = () => act(async () => { await new Promise((r) => setTimeout(r, 40)); });
// Redaktøren starter uden øvetilstand (#552); herfra svarer skrivningen, at den er gemt.
const live = () => { mocks.submitChange.mockResolvedValue(svar(false)); };

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  navigate('/redaktion/estate/-1');
  mocks.fetchEntityRecords.mockReset().mockImplementation(async (e: string) => (e === 'majorat' ? ESTATE().filter((g) => g.slags === 'grevskab') : ESTATE()));
  mocks.submitChange.mockReset().mockImplementation(uventet);
  mocks.fetchGodsEjerforhold.mockReset().mockResolvedValue([]);
});
afterEach(iRo);

test('skift til et andet gods spørger ved ugemt tekst; »Bliv« bevarer den, »Forlad« skifter', async () => {
  render(<App />);
  await screen.findByText('Navn og art');
  skriv('hu-citat--1', 'opdigtet ordlyd');
  const anden = screen.getByRole('link', { name: /Andet Eksempel/ });
  fireEvent.click(anden);
  await ugemtDialog();
  klik('Bliv');
  expect(felt('hu-citat--1').value).toBe('opdigtet ordlyd');
  fireEvent.click(anden);
  await ugemtDialog();
  klik('Forlad uden at gemme');
  await waitFor(() => expect(felt('gods-navn--2')).toBeTruthy());
  expect(noegler()).toEqual([]);
});

test('fejler genhentningen, viser siden og listen det gemte navn, også når man går væk og tilbage', async () => {
  render(<App />);
  await screen.findByText('Navn og art');
  live();
  mocks.fetchEntityRecords.mockRejectedValue(new Error('opdigtet hentefejl'));
  skriv('gods-navn--1', 'Nyt eksempel');
  klik('Gem navn og art');
  expect(await screen.findByText(/Godslisten kunne ikke hentes igen/)).toBeTruthy();
  expect(screen.getByRole('link', { name: /Nyt eksempel/ })).toBeTruthy();
  act(() => navigate('/redaktion/estate/-2'));
  await waitFor(() => expect(felt('gods-navn--2')).toBeTruthy());
  act(() => navigate('/redaktion/estate/-1'));
  await waitFor(() => expect(felt('gods-navn--1')).toBeTruthy());
  expect(felt('gods-navn--1').value).toBe('Nyt eksempel');
});

test('fejler kun den ene liste, står beskeden, til netop den er hentet; »Hent igen« kan fejle og prøves igen (M2, M6)', async () => {
  render(<App />);
  await screen.findByText('Navn og art');
  live();
  mocks.fetchEntityRecords.mockImplementation(async (e: string) => { if (e === 'estate') throw new Error('opdigtet hentefejl'); return []; });
  skriv('gods-navn--1', 'Nyt eksempel');
  klik('Gem navn og art');
  const besked = () => screen.queryByText(/Godslisten kunne ikke hentes igen/);
  await waitFor(() => expect(besked()).toBeTruthy());
  await iRo();
  expect(besked()).toBeTruthy(); // at majoratlisten blev hentet, rydder ikke godslistens fejl
  expect(screen.queryByText(/Majoratlisten kunne ikke/)).toBeNull();
  // Det viste navn kan være fortrudt: det må ikke sendes med igen, blot fordi arten rettes.
  skriv('gods-art--1', 'byejendom');
  const gem = () => screen.getByRole<HTMLButtonElement>('button', { name: 'Gem navn og art' });
  expect(gem().disabled).toBe(true);
  klik('Hent igen');
  await iRo();
  expect(besked()).toBeTruthy();
  mocks.fetchEntityRecords.mockImplementation(async (e: string) => (e === 'majorat' ? [] : [gods('-1', 'Hentet igen')]));
  klik('Hent igen');
  await waitFor(() => expect(besked()).toBeNull());
  expect(felt('gods-navn--1').value).toBe('Hentet igen');
  expect(gem().disabled).toBe(false);
});

test('et ældre listesvar overskriver ikke det nyeste navn', async () => {
  render(<App />);
  await screen.findByText('Navn og art');
  live();
  const venter: ((v: EntityRecord[]) => void)[] = [];
  mocks.fetchEntityRecords.mockImplementation((e: string) => (e === 'estate' ? new Promise((r) => { venter.push(r); }) : Promise.resolve([])));
  skriv('gods-navn--1', 'Første navn');
  klik('Gem navn og art');
  await waitFor(() => expect(venter).toHaveLength(1));
  skriv('gods-navn--1', 'Andet navn');
  klik('Gem navn og art');
  await waitFor(() => expect(venter).toHaveLength(2));
  await act(async () => { venter[1]([gods('-1', 'Andet navn')]); });
  await act(async () => { venter[0]([gods('-1', 'Første navn')]); });
  expect(felt('gods-navn--1').value).toBe('Andet navn');
  expect(screen.getByRole('link', { name: /Andet navn/ })).toBeTruthy();
});

test('skifter et majorat art, bliver siden og den anden formulars ugemte tekst stående', async () => {
  navigate('/redaktion/majorat/-9');
  render(<App />);
  await screen.findByText('Navn og art');
  skriv('hu-citat--9', 'opdigtet ordlyd');
  live();
  mocks.fetchEntityRecords.mockImplementation(async (e: string) => (e === 'majorat' ? [] : [gods('-9', 'Grevskabet Eksempel')]));
  skriv('gods-art--9', 'gård');
  klik('Gem navn og art');
  await waitFor(() => expect(mocks.fetchEntityRecords).toHaveBeenCalledTimes(4));
  await iRo();
  expect(felt('hu-citat--9').value).toBe('opdigtet ordlyd');
  expect(felt('gods-art--9').value).toBe('gård');
  expect(noegler()).toEqual(['gods:-9:hoerer-under']);
});

test('findes godset ikke længere efter en genhentning, vises den ugemte tekst', async () => {
  render(<App />);
  await screen.findByText('Navn og art');
  skriv('te-citat--1', 'opdigtet om ejeren');
  live();
  mocks.fetchEntityRecords.mockImplementation(async () => [gods('-2', 'Andet Eksempel')]);
  skriv('gods-navn--1', 'Nyt eksempel');
  klik('Gem navn og art');
  const d = await screen.findByRole('dialog', { name: /lukket/ });
  expect(d.textContent).toContain('opdigtet om ejeren');
  await iRo();
  expect(noegler()).toEqual([]);
});

test('en sammenlægning, der nævnte den ugemte tekst, åbner det beholdte gods uden et spørgsmål mere', async () => {
  render(<App />);
  await screen.findByText('Navn og art');
  skriv('te-citat--1', 'opdigtet om ejeren');
  live();
  skriv('sl-soeg--1', 'andet');
  fireEvent.click(screen.getByRole('button', { name: /^Andet Eksempel/ }));
  expect(screen.getByRole('alert').textContent).toContain('opdigtet om ejeren');
  mocks.fetchEntityRecords.mockImplementation(async (e: string) => (e === 'majorat' ? [] : [gods('-2', 'Andet Eksempel')]));
  klik('Læg sammen');
  await waitFor(() => expect(window.location.pathname).toBe('/redaktion/estate/-2'));
  await iRo();
  expect(screen.queryByRole('dialog')).toBeNull();
  expect(noegler()).toEqual([]);
});

// #749: et klik på en ejer i godsets liste forlader siden.
test('et klik på en ejer spørger ved ugemt tekst; »Bliv« bevarer den, »Forlad« åbner personen', async () => {
  mocks.fetchGodsEjerforhold.mockResolvedValue([{ relationId: '-5', personId: '-70', rolle: 'ejer', periode: '1780-1800', udgave: 'Eksempeludgave' }]);
  render(<App />);
  const ejer = await screen.findByRole('link', { name: /Anna Eksempel/ });
  skriv('te-citat--1', 'opdigtet om ejeren');
  fireEvent.click(ejer);
  await ugemtDialog();
  expect(window.location.pathname).toBe('/redaktion/estate/-1');
  klik('Bliv');
  expect(felt('te-citat--1').value).toBe('opdigtet om ejeren');
  fireEvent.click(ejer);
  await ugemtDialog();
  klik('Forlad uden at gemme');
  await waitFor(() => expect(window.location.pathname).toBe('/redaktion/person/-70'));
  expect(noegler()).toEqual([]);
});

// Personsiden med et ugemt felt; registret og spørgsmålet er de rigtige.
function UgemtFelt() {
  const [aendret, setAendret] = useState(true);
  useUgemt({ noegle: 'oplysning:eksempel', navn: 'Oplysning: eksempel', aendret, nulstil: () => setAendret(false) });
  return null;
}
const vaelgGodsFraPerson = async () => {
  navigate('/redaktion/person/-70');
  render(<><App /><UgemtFelt /></>);
  fireEvent.click(await screen.findByText('+ Tilføj gods (med kilde)'));
  fireEvent.click(await screen.findByText('Andet Eksempel'));
  await ugemtDialog();
  expect(window.location.pathname).toBe('/redaktion/person/-70');
};
const valgt = () => screen.queryByText(/Valgt:/)?.textContent ?? '';

test('»Tilføj gods« på personen spørger ved ugemt tekst; »Forlad« åbner godset med personen valgt, uden at skrive', async () => {
  await vaelgGodsFraPerson();
  klik('Forlad uden at gemme');
  await waitFor(() => expect(window.location.pathname).toBe('/redaktion/estate/-2'));
  await waitFor(() => expect(valgt()).toContain('Anna Eksempel'));
  expect(noegler()).toEqual([]);
  expect(mocks.submitChange).not.toHaveBeenCalled();
});

test('»Bliv« efter »Tilføj gods« efterlader ikke et forvalg: åbnes godset senere, er ingen valgt som ejer', async () => {
  await vaelgGodsFraPerson();
  klik('Bliv');
  act(() => navigate('/redaktion/estate/-2'));
  await ugemtDialog();
  klik('Forlad uden at gemme');
  await waitFor(() => expect(felt('te-person--2')).toBeTruthy());
  expect(valgt()).toBe('');
  expect(felt('te-person--2').value).toBe('');
});

test('en ny ejer gemt LIVE: kvitteringen siger det, ejerlisten hentes igen, og formularen er tom', async () => {
  render(<App />);
  await screen.findByText('Ingen ejere registreret.');
  live();
  skriv('te-person--1', 'anna');
  klik('Anna Eksempel · 1750-1810 · #-70');
  skriv('te-kilde--1', '3'); skriv('te-citat--1', 'opdigtet ordlyd');
  mocks.fetchGodsEjerforhold.mockResolvedValue([{ relationId: '-5', personId: '-70', rolle: 'ejer', periode: null, udgave: 'Eksempeludgave' }]);
  klik('Tilføj ejer');
  expect(await screen.findByRole('link', { name: /Anna Eksempel/ })).toBeTruthy();
  expect(mocks.submitChange).toHaveBeenCalledTimes(1);
  expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'tilfoejEjerforhold', subjektId: '-1', payload: { personId: '-70', sourceId: 3, citat: 'opdigtet ordlyd' } });
  expect(document.querySelector('[data-kvittering]')!.textContent).toContain('Ejerforhold tilføjet');
  expect(felt('te-citat--1').value).toBe('');
  expect(noegler()).toEqual([]);
});

// #552: konflikten går gennem sidens `run` og vises i formularen, ikke i fejlvinduet.
const konflikt = () => Object.assign(new Error('GODS_AENDRET_IMENS: godset er ændret af en anden, siden du åbnede det'), { code: 'PT409' });
const IMENS = 'Godset er ændret af en anden, siden du åbnede det.';

test('anden har rettet godset: fejlen står ved formularen, »Hent igen« henter, og næste gem venter de nye data', async () => {
  render(<App />);
  await screen.findByText('Navn og art');
  live();
  mocks.submitChange.mockRejectedValueOnce(konflikt());
  skriv('gods-navn--1', 'Mit navn');
  klik('Gem navn og art');
  expect(await screen.findByText(IMENS)).toBeTruthy();
  expect(screen.queryByText('Ret gods fejlede')).toBeNull();
  expect(felt('gods-navn--1').value).toBe('Mit navn');
  mocks.fetchEntityRecords.mockImplementation(async (e: string) => (e === 'majorat' ? [] : [gods('-1', 'Andet navn', 'byejendom')]));
  klik('Hent igen');
  expect(await screen.findByText(/Ændret imens: nu »Andet navn«/)).toBeTruthy();
  expect(felt('gods-navn--1').value).toBe('Mit navn');
  klik('Behold min');
  klik('Gem navn og art');
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
  expect(mocks.submitChange.mock.calls[1][0].payload).toEqual({
    navn: 'Mit navn', slags: 'byejendom', forventet: { navn: 'Andet navn', slags: 'byejendom' },
  });
});

test('kommer konflikten, efter at et andet gods er valgt, vises den i fejlvinduet og ikke på det andet gods', async () => {
  render(<App />);
  await screen.findByText('Navn og art');
  live();
  let afvis!: (e: Error) => void;
  mocks.submitChange.mockReturnValueOnce(new Promise((_r, rej) => { afvis = rej; }));
  skriv('gods-navn--1', 'Mit navn');
  klik('Gem navn og art');
  await waitFor(() => expect(mocks.submitChange).toHaveBeenCalled());
  fireEvent.click(screen.getByRole('link', { name: /Andet Eksempel/ }));
  await ugemtDialog();
  klik('Forlad uden at gemme');
  await waitFor(() => expect(felt('gods-navn--2')).toBeTruthy());
  await act(async () => { afvis(konflikt()); });
  expect(await screen.findByText('Ret gods fejlede')).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Hent igen' })).toBeNull();
});
