// @vitest-environment jsdom
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, expect, it, vi } from 'vitest';
import { EMPTY_GEO } from '@daa/core';
import type { GeoPoint, Model } from '../../data/types';
import { OverviewMapView } from '../OverviewMapView';

const geoMap = vi.fn((_props: { points: GeoPoint[]; periode?: unknown; visUdenAar?: boolean }) => null);
vi.mock('../lazyMaps', () => ({ GeoMap: (props: Parameters<typeof geoMap>[0]) => geoMap(props), MapFallback: () => null }));
afterEach(cleanup);

const punkt = (personId: string, aar: number | null): GeoPoint => ({
  placeId: personId, navn: 'Prøveby', lat: 55, lon: 12, kind: 'dåb', personId,
  estateId: null, unionId: null, year: null, stedType: null, omtrentlig: false, laantFra: null,
  aar: aar == null ? [] : [{ fra: aar, til: aar, omtrentlig: false, relationId: null }], aarUfuldstaendig: false,
});

it('kombinerer periode, udaterede punkter og personernes linjer', () => {
  const nord = punkt('1', 1700);
  const syd = punkt('2', 1750);
  const uden = { ...punkt('3', null), lat: 56 };
  const ude = punkt('4', 1830);
  const model = {
    geo: { ...EMPTY_GEO, points: [nord, syd, uden, ude] },
    lineage: {
      byPerson: { 1: ['I'], 2: ['II'], 3: ['I'], 4: ['I'] },
      list: [{ linje: 'I', navn: 'Nordlinjen', count: 3, headId: null }, { linje: 'II', navn: 'Sydlinjen', count: 1, headId: null }],
      navn: {},
    },
  } as unknown as Model;
  render(<OverviewMapView model={model} geoLoading={false} onPickPerson={vi.fn()} onPickEstate={vi.fn()} />);
  fireEvent.change(screen.getByRole('combobox', { name: 'Til' }), { target: { value: '1750' } });
  // GeoMap får de linjefiltrerede punkter; periode og »uden årstal« afgøres inde i kortet (samlKortSteder).
  expect(geoMap.mock.lastCall?.[0]).toMatchObject({ points: [nord, syd, uden, ude], periode: { fra: 1700, til: 1750 }, visUdenAar: true });
  // Overskriften tæller steder (samme koordinat = ét sted), ikke punkter.
  expect(screen.getByText(/1700–1750.*2 steder kortlagt/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Nordlinjen' }));
  expect(geoMap.mock.lastCall?.[0]).toMatchObject({ points: [nord, uden, ude], visUdenAar: true });
  fireEvent.click(screen.getByRole('checkbox', { name: 'Vis også dem uden årstal (1)' }));
  expect(geoMap.mock.lastCall?.[0]).toMatchObject({ points: [nord, uden, ude], visUdenAar: false });
  expect(screen.getByText(/1700–1750.*1 sted/)).toBeTruthy();
});

const hael = (kind: GeoPoint['kind'], personId: string | null, extra: Partial<GeoPoint> = {}): GeoPoint => ({
  ...punkt(personId ?? 'x', 1700), kind, personId, ...extra,
});

function lagModel(punkter?: GeoPoint[]): Model {
  return {
    geo: {
      ...EMPTY_GEO,
      points: punkter ?? [
        hael('fødsel', 'p1'),
        hael('død', 'p1'),
        hael('vielse', null, { unionId: 'f1', partnere: ['p1', 'p2'] }),
      ],
    },
    lineage: {
      byPerson: { p1: ['I'], p2: ['II'] },
      list: [{ linje: 'I', navn: 'Nordlinjen', count: 1, headId: null }, { linje: 'II', navn: 'Sydlinjen', count: 1, headId: null }],
      navn: {},
    },
  } as unknown as Model;
}

it('tæller steder og viser begivenhedstal pr. lag; lag kan slås fra og til', () => {
  render(<OverviewMapView model={lagModel()} geoLoading={false} onPickPerson={vi.fn()} onPickEstate={vi.fn()} />);
  expect(screen.getByText('1 sted kortlagt', { exact: false })).toBeTruthy();
  const chip = (navn: string) => screen.getByRole('button', { name: new RegExp(navn) });
  expect(chip('Fødsel').textContent).toBe('Fødsel1');
  expect(chip('Død').textContent).toBe('Død1');
  expect(chip('Vielse').textContent).toBe('Vielse1');
  fireEvent.click(chip('Død'));
  expect(chip('Død').getAttribute('aria-pressed')).toBe('false');
  // En slukket chip beholder sit tal (hvad lagtændingen ville give).
  expect(chip('Død').textContent).toBe('Død1');
  expect(chip('Fødsel').textContent).toBe('Fødsel1');
  expect(screen.getByText('1 sted kortlagt', { exact: false })).toBeTruthy();
  expect(geoMap.mock.lastCall?.[0]).toMatchObject({ lag: ['foedsel', 'vielse', 'begravelse', 'gods'] });
});

it('alle lag slået fra giver beskeden om ingen steder og 0 i overskriften', () => {
  render(<OverviewMapView model={lagModel()} geoLoading={false} onPickPerson={vi.fn()} onPickEstate={vi.fn()} />);
  for (const navn of ['Fødsel', 'Vielse', 'Død', 'Begravelse', 'Godser']) {
    fireEvent.click(screen.getByRole('button', { name: new RegExp(navn) }));
  }
  expect(screen.getByText('Ingen steder med de valgte lag.')).toBeTruthy();
  expect(screen.getByText('0 steder kortlagt', { exact: false })).toBeTruthy();
  // Chipsene består, så lagene kan slås til igen.
  expect(screen.getByRole('button', { name: /Fødsel/ })).toBeTruthy();
});

it('tæller ikke en vielse, hvor ingen partner er i den valgte linje', () => {
  const model = lagModel([hael('vielse', null, { unionId: 'f1', partnere: ['p2'] })]);
  render(<OverviewMapView model={model} geoLoading={false} onPickPerson={vi.fn()} onPickEstate={vi.fn()} />);
  fireEvent.click(screen.getByRole('button', { name: 'Nordlinjen' }));
  expect(screen.getByRole('button', { name: /Vielse/ }).textContent).toBe('Vielse0');
  expect(screen.getByText('0 steder kortlagt', { exact: false })).toBeTruthy();
});

it('»uden årstal«-tallet tæller personer, ikke rå punkter eller steder, og kun tændte lag', () => {
  const model = lagModel([
    // Samme person, fødsel og dåb uden år på samme sted: ét grå sted, tæller 1.
    { ...hael('fødsel', 'p1'), aar: [], lat: 56 },
    { ...hael('dåb', 'p1'), aar: [], lat: 56 },
    // En anden person uden år på et andet sted.
    { ...hael('død', 'p3'), aar: [], lat: 57 },
    // Et datret punkt, så perioden har noget at vælge.
    hael('fødsel', 'p2', { lat: 55 }),
  ]);
  render(<OverviewMapView model={model} geoLoading={false} onPickPerson={vi.fn()} onPickEstate={vi.fn()} />);
  fireEvent.change(screen.getByRole('combobox', { name: 'Til' }), { target: { value: '1700' } });
  expect(screen.getByRole('checkbox', { name: 'Vis også dem uden årstal (2)' })).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: /Død/ }));
  expect(screen.getByRole('checkbox', { name: 'Vis også dem uden årstal (1)' })).toBeTruthy();
  // Slået fra: tallet viser stadig, hvad der ville komme frem.
  fireEvent.click(screen.getByRole('checkbox', { name: 'Vis også dem uden årstal (1)' }));
  expect(screen.getByRole('checkbox', { name: 'Vis også dem uden årstal (1)' })).toBeTruthy();
});

it('en udateret person på to grå steder tæller 1 i »uden årstal«', () => {
  const model = lagModel([
    { ...hael('fødsel', 'p1'), aar: [], lat: 56 },
    { ...hael('død', 'p1'), aar: [], lat: 57 },
    hael('fødsel', 'p2', { lat: 55 }),
  ]);
  render(<OverviewMapView model={model} geoLoading={false} onPickPerson={vi.fn()} onPickEstate={vi.fn()} />);
  fireEvent.change(screen.getByRole('combobox', { name: 'Til' }), { target: { value: '1700' } });
  expect(screen.getByRole('checkbox', { name: 'Vis også dem uden årstal (1)' })).toBeTruthy();
});

it('chippenes tal er tal for tal (også tocifrede) og ændres ikke af, hvilke lag der er tændt', () => {
  const fodsler = Array.from({ length: 10 }, (_, i) => hael('fødsel', 'f' + i, { lat: 55 + i / 10 }));
  render(<OverviewMapView model={lagModel([...fodsler, hael('død', 'd1')])} geoLoading={false} onPickPerson={vi.fn()} onPickEstate={vi.fn()} />);
  expect(screen.getByRole('button', { name: /Fødsel/ }).textContent).toBe('Fødsel10');
  expect(screen.getByRole('button', { name: /Død/ }).textContent).toBe('Død1');
  fireEvent.click(screen.getByRole('button', { name: /Fødsel/ }));
  expect(screen.getByRole('button', { name: /Fødsel/ }).textContent).toBe('Fødsel10');
});

it('tom besked: når perioden alene gør kortet tomt, nævnes perioden, ikke lagene', () => {
  const sent = { ...hael('død', 'p1'), aar: [{ fra: 1800, til: 1800, omtrentlig: false, relationId: null }] };
  const model = lagModel([hael('fødsel', 'p1'), sent]);
  render(<OverviewMapView model={model} geoLoading={false} onPickPerson={vi.fn()} onPickEstate={vi.fn()} />);
  fireEvent.click(screen.getByRole('button', { name: /Vielse/ })); // et lag er slået fra
  fireEvent.change(screen.getByRole('combobox', { name: 'Fra' }), { target: { value: '1710' } });
  fireEvent.change(screen.getByRole('combobox', { name: 'Til' }), { target: { value: '1720' } });
  expect(screen.getByText('Ingen steder kortlagt i den valgte periode.')).toBeTruthy();
  expect(screen.queryByText('Ingen steder med de valgte lag.')).toBeNull();
});
