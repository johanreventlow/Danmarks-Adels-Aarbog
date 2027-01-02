// @vitest-environment jsdom
// Det fælles kort: alle slægter, valgte slægter og en persons aner. Opdigtede personer, år og steder; selve kortet er en attrap.
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { buildModel, stedsnoegle, type AppPerson } from '@daa/core';
import type { ComponentProps } from 'react';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import type { GeoPoint, Model } from '../../data/types';
import type { GeoMap } from '../GeoMap';

type KortProps = ComponentProps<typeof GeoMap>;
let kortet: KortProps;
vi.mock('../lazyMaps', () => ({ GeoMap: (p: KortProps) => { kortet = p; return <div>{p.filtre}{p.hele?.bund}{p.tomTekst}</div>; }, MapFallback: () => <p>Venter</p> }));
vi.mock('../../data/useSlaegtsVaaben', () => ({
  useVaabenMaerker: (slugs: string[] = []) => slugs.map((slug) => ({ slug, navn: slug, url: null })), useSlaegtsVaaben: () => null,
}));
const fetchEstateOwners = vi.fn();
vi.mock('../../data/public', () => ({ fetchEstateOwners: (...a: unknown[]) => fetchEstateOwners(...a) }));
const { FaelleskortView } = await import('../FaelleskortView');
const { navigate } = await import('../../router');

const { MigRolleContext } = await import('../../data/migRolle');
const P = (id: string, name: string, koen: 'mand' | 'kvinde', born: number): AppPerson => ({ id, name, born, died: null, years: `* ${born}`, title: '', bio: '', privat: false, koen });
const punkt = (p: Partial<GeoPoint>): GeoPoint => ({
  placeId: 'x', navn: 'Prøveby', lat: 55.3, lon: 10.4, kind: 'fødsel', personId: null, estateId: null, unionId: null, year: null, stedType: null,
  omtrentlig: false, laantFra: null, aar: [], aarUfuldstaendig: false, ...p,
});
const FAR = punkt({ placeId: 'a', navn: 'Askeby', personId: 'far' });
const MOR = punkt({ placeId: 'b', navn: 'Birkeby', personId: 'mor', lat: 55.4, lon: 10.5 });
const GODS = punkt({ placeId: 'c', navn: 'Prøvegård', kind: 'estate', estateId: 'g', lat: 55.35, lon: 10.3 });
const PUNKTER = [FAR, MOR, GODS];
const model = {
  ...buildModel({
    persons: [P('jeg', 'Ib', 'mand', 1750), P('far', 'Otto', 'mand', 1720), P('mor', 'Anna', 'kvinde', 1722)],
    unions: [{ id: 'u', p1: 'far', p2: 'mor', p2_name: null, year: null }],
    parentChild: [{ child: 'jeg', parent: 'far', union: 'u' }, { child: 'jeg', parent: 'mor', union: 'u' }],
  }),
  geo: { points: PUNKTER, byPerson: {}, byEstate: { g: GODS } },
  lineage: { byPerson: { far: ['slaegt:1:lineage:11'], mor: ['slaegt:2:lineage:21'] }, list: [], navn: {} },
} as unknown as Model;
const SLAEGTER = [{ id: '1', slug: 'ask', navn: 'Ask' }, { id: '2', slug: 'birk', navn: 'Birk' }] as unknown as Parameters<typeof FaelleskortView>[0]['slaegter'];
const ESTATES = [{ id: 'g', navn: 'Prøvegård', ejerIds: ['far', 'mor'] }] as unknown as Parameters<typeof FaelleskortView>[0]['estates'];

const vis = (o: Partial<Parameters<typeof FaelleskortView>[0]> = {}) => render(
  <FaelleskortView model={model} slaegter={SLAEGTER} estates={ESTATES} estatesFejl={false} meId="jeg" geoLoading={false} geoFejl={false} onProevGeoIgen={vi.fn()} onPickPerson={vi.fn()} onPickEstate={vi.fn()} {...o} />);
const tryk = (navn: string | RegExp) => fireEvent.click(screen.getByRole('button', { name: navn }));
const kryds = (navn: string) => fireEvent.click(screen.getByRole('checkbox', { name: navn }));
const steder = () => kortet.points.map((p) => p.navn).sort();

beforeEach(() => { window.history.replaceState(null, '', '/kort'); fetchEstateOwners.mockResolvedValue([]); });
afterEach(cleanup);

it('begynder med alle slægter: godserne pr. landsdel, og resten efter ønske', () => {
  vis();
  expect(steder()).toEqual(['Askeby', 'Birkeby', 'Prøvegård']);
  expect(kortet.overblik).toMatchObject({ kunGodser: true, landsdele: [{ id: 'fyn', antal: 1 }] });
  expect(screen.getByRole('button', { name: /^Fyn/ })).toBeTruthy();
  tryk('Vis også begivenheder');
  expect(kortet.overblik).toMatchObject({ kunGodser: false, landsdele: [{ id: 'fyn', antal: 3 }] });
});

it('en landsdel kan vælges, og Tilbage genskaber valget og stedet på kortet', async () => {
  vis();
  act(() => kortet.onUdsnit!([8, 54, 15, 58], 6));
  tryk(/^Fyn/);
  expect(screen.getByRole('heading', { level: 2, name: 'Fyn' })).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Vis hele Danmark' })).toBeTruthy();
  tryk('‹ Tilbage');
  await waitFor(() => expect(kortet.udsnit?.bbox).toEqual([8, 54, 15, 58]));
  expect(screen.queryByRole('button', { name: '‹ Tilbage' })).toBeNull();
});

it('valgte slægter viser deres egne steder og våben', () => {
  vis();
  tryk(/^Viser/);
  kryds('Ask');
  expect(steder()).toEqual(['Askeby', 'Prøvegård']);
  expect(kortet.overblik).toBeNull();
  expect(kortet.vaaben?.map((v) => v.slug)).toEqual(['ask']);
  kryds('Birk');
  expect(kortet.stedSlaegter?.get(stedsnoegle(GODS))).toEqual(['ask', 'birk']);
});

it('en valgt landsdel: naboerne står som tal, og dens bedst belyste godser har navn på kortet', () => {
  vis();
  expect(kortet.overblik).toMatchObject({ valgt: null, steder: null });
  expect(kortet.loeftede).toEqual([]);
  tryk(/^Fyn/);
  expect(kortet.overblik).toMatchObject({ valgt: 'fyn', steder: new Set([stedsnoegle(GODS)]) });
  expect(kortet.loeftede?.map((s) => s.navn)).toEqual(['Prøvegård']);
});

it('to slægter: »Her mødes de« siger hvordan, og stedet åbnes i panelet med slægter og naboer', () => {
  vis();
  tryk(/^Viser/);
  kryds('Ask');
  kryds('Birk');
  expect(screen.getByRole('heading', { level: 2, name: 'Ask og Birk' })).toBeTruthy();
  expect(kortet.loeftede).toMatchObject([{ navn: 'Prøvegård', vaaben: [{ slug: 'ask' }, { slug: 'birk' }] }]);
  const moede = within(screen.getByRole('region', { name: 'Her mødes de' })).getByRole('button');
  expect(moede.textContent).toContain('Begge har ejet godset');
  expect(within(screen.getByRole('region', { name: 'Steder med flest oplysninger' })).getAllByRole('button')[0].textContent).toContain('Gods, 2 oplysninger');
  fireEvent.click(moede);
  expect(screen.getByRole('heading', { level: 2, name: 'Prøvegård' })).toBeTruthy();
  expect(within(screen.getByRole('region', { name: 'Slægter knyttet til stedet' })).getAllByRole('button')).toHaveLength(2);
  expect(within(screen.getByRole('region', { name: 'I nærheden' })).getAllByRole('button').map((b) => b.textContent)).toEqual([expect.stringContaining('Birkeby'), expect.stringContaining('Askeby')].reverse());
});

it('»Dine aner« viser anernes steder, og de øvrige valg følger personen', () => {
  vis();
  tryk(/^Viser/);
  tryk(/^Dine aner/);
  expect(steder()).toEqual(['Askeby', 'Birkeby', 'Prøvegård']);
  tryk('Egne steder');
  expect(steder()).toEqual([]);
  expect(screen.getByText(/Ingen steder kortlagt/)).toBeTruthy();
});

it('uden »Det er mig« er der ingen »Dine aner«', () => {
  vis({ meId: null });
  tryk(/^Viser/);
  expect(screen.queryByRole('button', { name: /^Dine aner/ })).toBeNull();
});

it('søgningen finder steder, slægter og personer', () => {
  vis();
  tryk(/^Viser/);
  const felt = () => screen.getByRole('searchbox');
  fireEvent.change(felt(), { target: { value: 'Otto' } });
  tryk(/^Otto/);
  expect(steder()).toEqual(['Askeby', 'Prøvegård']);
  expect(screen.getByRole('button', { name: 'Egne steder' }).getAttribute('aria-pressed')).toBe('true');
  tryk(/^Viser/);
  fireEvent.change(felt(), { target: { value: 'Birkeby' } });
  tryk('Birkeby');
  expect(kortet.hele?.valgt?.noegle).toBe(stedsnoegle(MOR));
  expect(kortet.udsnit).toBeTruthy();
  tryk(/^Viser/);
  fireEvent.change(felt(), { target: { value: 'zzz' } });
  expect(screen.getByText('Intet her hedder sådan.')).toBeTruthy();
});

it('en slægt fra søgningen lægges til de valgte, højst fire', () => {
  const mange = ['Ask', 'Birk', 'Ceder', 'Dun', 'Eg'].map((navn, i) => ({ id: String(i + 1), slug: navn.toLowerCase(), navn })) as unknown as typeof SLAEGTER;
  vis({ slaegter: mange });
  tryk(/^Viser/);
  const soegOgTryk = (navn: string) => { fireEvent.change(screen.getByRole('searchbox'), { target: { value: navn } }); tryk(navn); };
  const valgte = () => kortet.vaaben?.map((v) => v.slug);
  soegOgTryk('Ask');
  soegOgTryk('Birk');
  soegOgTryk('Birk');
  expect(valgte()).toEqual(['ask', 'birk']);
  soegOgTryk('Ceder');
  soegOgTryk('Dun');
  fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'Eg' } });
  expect(screen.getByRole('button', { name: 'Eg' })).toHaveProperty('disabled', true);
  expect(screen.getByText('Højst fire slægter ad gangen.')).toBeTruthy();
});

it('stedet i panelet: din forbindelse, og en fejl i ejerne siges', async () => {
  fetchEstateOwners.mockRejectedValue(new Error('opdigtet'));
  vis();
  tryk('Vis også begivenheder');
  const vaelg = (p: GeoPoint) => act(() => kortet.hele!.onSted({ noegle: stedsnoegle(p) } as Parameters<NonNullable<KortProps['hele']>['onSted']>[0]));
  vaelg(FAR);
  expect(screen.getByText('Din forbindelse til Askeby')).toBeTruthy();
  expect(screen.getByText('Din far, Otto, blev født her.')).toBeTruthy();
  vaelg(GODS);
  await waitFor(() => expect(screen.getByText('Godsets ejere kunne ikke hentes.')).toBeTruthy());
});

it('panelet: et tryk på en slægt viser kun den, og »Nulstil« fører tilbage til alle', () => {
  vis();
  tryk('Birk 1 gods');
  expect(steder()).toEqual(['Birkeby', 'Prøvegård']);
  tryk('Nulstil');
  expect(kortet.overblik).toMatchObject({ kunGodser: true });
});

it('henter og fejler uden at vise et tomt kort', () => {
  vis({ geoLoading: true });
  expect(screen.getByText('Indlæser kortlagte steder…')).toBeTruthy();
  cleanup();
  vis({ estates: null, estatesFejl: true });
  expect(screen.getByText(/Besiddelserne kunne ikke hentes/)).toBeTruthy();
});

const adresse = () => window.location.pathname + window.location.search;

it('valget står i adressen, og browserens Tilbage går ét valg tilbage', async () => {
  vis();
  tryk(/^Viser/);
  kryds('Ask');
  expect(adresse()).toBe('/kort?slaegt=ask');
  kryds('Birk');
  expect(adresse()).toBe('/kort?slaegt=ask,birk');
  act(() => window.history.back());
  await waitFor(() => expect(steder()).toEqual(['Askeby', 'Prøvegård']));
  expect(adresse()).toBe('/kort?slaegt=ask');
});

it('et delt link åbner de samme slægter og den samme periode, og ukendte slægter springes over', () => {
  window.history.replaceState(null, '', '/kort?slaegt=ask,findesikke&fra=1700&til=1799');
  vis();
  expect(steder()).toEqual(['Askeby', 'Prøvegård']);
  expect(kortet.periode).toEqual({ fra: 1700, til: 1799 });
});

it('»Dine aner« kommer aldrig i adressen, men huskes i historikken', () => {
  const foerste = vis();
  tryk(/^Viser/);
  tryk(/^Dine aner/);
  expect(steder()).toEqual(['Askeby', 'Birkeby', 'Prøvegård']);
  expect(adresse()).toBe('/kort');
  foerste.unmount(); // til en anden side og tilbage igen
  vis();
  expect(screen.getByRole('heading', { level: 2, name: 'Dine aner' })).toBeTruthy();
  expect(adresse()).toBe('/kort');
});

it('et link med læserens egen person mister den i adressen, også når »Det er mig« vælges bagefter', () => {
  const tal = { ...model, byId: { ...model.byId, 7: { ...model.byId.jeg, id: '7' } } } as Model;
  window.history.replaceState(null, '', '/kort?person=7&kreds=aner&fra=1700&til=1799');
  const { rerender } = vis({ model: tal, meId: null });
  expect(adresse()).toBe('/kort?person=7&kreds=aner&fra=1700&til=1799');
  rerender(<FaelleskortView model={tal} slaegter={SLAEGTER} estates={ESTATES} estatesFejl={false} meId="7" geoLoading={false} geoFejl={false} onProevGeoIgen={vi.fn()} onPickPerson={vi.fn()} onPickEstate={vi.fn()} />);
  expect(adresse()).toBe('/kort?fra=1700&til=1799');
  expect(screen.getByRole('heading', { level: 2, name: 'Dine aner' })).toBeTruthy();
});

it('et menuklik på Kort begynder forfra', () => {
  vis();
  tryk(/^Viser/);
  kryds('Ask');
  act(() => navigate('/kort'));
  expect(steder()).toEqual(['Askeby', 'Birkeby', 'Prøvegård']);
});

it('et valg, der ikke flytter kortet, får også sit udsnit tilbage', async () => {
  vis();
  tryk('Vis også begivenheder');
  act(() => kortet.onUdsnit!([8, 54, 15, 58], 6));
  tryk(/^Viser/);
  kryds('Ask'); // kortet melder ikke om en flytning her
  kryds('Birk');
  act(() => kortet.onUdsnit!([10, 55, 11, 56], 9));
  act(() => window.history.back());
  await waitFor(() => expect(kortet.udsnit?.bbox).toEqual([8, 54, 15, 58]));
});

it('en ændret periode er skrevet med det samme, så et klik væk fra siden ikke taber den', () => {
  const aar = { ...model, geo: { ...model.geo, points: PUNKTER.map((p) => ({ ...p, aar: [{ fra: 1700, til: 1890 }] })) } } as Model;
  vis({ model: aar });
  fireEvent.change(screen.getByLabelText('Århundrede'), { target: { value: '1700' } });
  expect(adresse()).toBe('/kort?fra=1700&til=1799');
});

it('et gemt udsnit vises også, når valget ingen steder har', () => {
  window.history.replaceState({ kort: { lag: [] }, kortUdsnit: [9, 55, 10, 56] }, '', '/kort');
  vis();
  expect(kortet.udsnit?.bbox).toEqual([9, 55, 10, 56]);
});

it('er den valgte en forfar, er det forfarens aner, og de kommer heller ikke i adressen', () => {
  render(<MigRolleContext.Provider value="forfar"><FaelleskortView model={model} slaegter={SLAEGTER} estates={ESTATES} estatesFejl={false} meId="jeg" geoLoading={false} geoFejl={false} onProevGeoIgen={vi.fn()} onPickPerson={vi.fn()} onPickEstate={vi.fn()} /></MigRolleContext.Provider>);
  tryk(/^Viser/);
  expect(screen.queryByRole('button', { name: /^Dine aner/ })).toBeNull();
  tryk(/^Din forfars aner/);
  expect(screen.getByRole('heading', { level: 2, name: 'Din forfars aner' })).toBeTruthy();
  expect(window.location.pathname + window.location.search).toBe('/kort');
});
