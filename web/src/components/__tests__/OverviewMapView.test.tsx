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
  const uden = punkt('3', null);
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
  expect(screen.getByText(/1700–1750.*3 steder/)).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Nordlinjen' }));
  expect(geoMap.mock.lastCall?.[0]).toMatchObject({ points: [nord, uden, ude], visUdenAar: true });
  fireEvent.click(screen.getByRole('checkbox', { name: 'Vis også dem uden årstal (1)' }));
  expect(geoMap.mock.lastCall?.[0]).toMatchObject({ points: [nord, uden, ude], visUdenAar: false });
  expect(screen.getByText(/1700–1750.*1 sted/)).toBeTruthy();
});
