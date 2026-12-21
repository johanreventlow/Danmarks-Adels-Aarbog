// @vitest-environment jsdom
import { render, screen, fireEvent, within } from '@testing-library/react';
import { MapLightbox, ExpandableMiniMap } from '../MapLightbox';
import type { GeoPoint } from '../../data/types';
import { MINI_MAX_ZOOM } from '@daa/map-style';

const geoMap = vi.fn((_props: { tilpasMaxZoom?: number; visTal?: boolean; fuldSkaerm?: boolean; mode?: string; onVaelgPerson?: unknown; onVaelgGods?: unknown; personNavn?: unknown }) => null);
vi.mock('../GeoMap', () => ({ GeoMap: (props: Parameters<typeof geoMap>[0]) => geoMap(props) }));

const POINTS: GeoPoint[] = [
  { placeId: 'p1', navn: 'Prøveby', lat: 55.5, lon: 10, kind: 'fødsel', personId: 'per1', estateId: null, unionId: null, year: 1700, stedType: null, omtrentlig: false, laantFra: null, aar: [], aarUfuldstaendig: false },
];

describe('MapLightbox', () => {
  it('renderer det forstørrede kort + backdrop', () => {
    render(<MapLightbox points={POINTS} onClose={vi.fn()} />);
    expect(screen.getByTestId('map-lightbox-backdrop')).toBeTruthy();
    expect(screen.getByTestId('map-lightbox-content')).toBeTruthy();
  });

  it('det forstørrede kort åbner på landsdelsniveau', () => {
    render(<MapLightbox points={POINTS} onClose={vi.fn()} />);
    expect(geoMap.mock.lastCall?.[0]).toMatchObject({ mode: 'explorer', tilpasMaxZoom: MINI_MAX_ZOOM });
  });

  it('det forstørrede kort viser ikke tal og har ingen klikhandling', () => {
    render(<MapLightbox points={POINTS} onClose={vi.fn()} />);
    expect(geoMap.mock.lastCall?.[0]).toMatchObject({ mode: 'explorer', visTal: false, fuldSkaerm: true });
    const props = geoMap.mock.lastCall?.[0];
    expect(props?.onVaelgPerson).toBeUndefined();
    expect(props?.onVaelgGods).toBeUndefined();
    expect(props?.personNavn).toBeUndefined();
  });

  it('viser hver begivenheds sted ved samme kirke med lånte koordinater', () => {
    const kirke: GeoPoint = {
      ...POINTS[0], navn: 'Testrup Kirke', laantFra: 'Testrup Sogn', omtrentlig: true, kind: 'dåb',
    };
    const punkter = [
      { ...kirke, factId: '1', detalje: 'koret' },
      { ...kirke, factId: '2', detalje: 'kapellet' },
      { ...kirke, factId: '3', year: null },
      { ...kirke, factId: '4', year: null, detalje: ' ' },
      { ...kirke, factId: '5', detalje: ' koret ' },
    ];
    render(<ExpandableMiniMap points={punkter} />);
    fireEvent.click(screen.getByRole('button', { name: 'Forstør kortet' }));
    const liste = within(screen.getByRole('list', { name: 'Livsrejsens begivenheder' }));
    expect(liste.getAllByRole('listitem').map((li) => li.textContent)).toEqual([
      'Dåb 1700 · Testrup Kirke (koret)', 'Dåb 1700 · Testrup Kirke (kapellet)', 'Dåb · Testrup Kirke',
    ]);
    expect(punkter.map((p) => p.navn)).toEqual(Array(5).fill('Testrup Kirke'));
  });

  it('samler vielser på partnersæt og skelner år, deltagere og viste steder', () => {
    const vielse: GeoPoint = {
      ...POINTS[0], kind: 'vielse', personId: null, partnere: ['1', '2'], unionId: 'f1', detalje: 'koret',
    };
    render(<MapLightbox onClose={vi.fn()} points={[
      vielse,
      { ...vielse, unionId: 'f2', partnere: ['2', '1'] },
      { ...vielse, unionId: 'f3', partnere: ['1', '3'] },
      { ...vielse, unionId: 'f4', year: 1701 },
      { ...vielse, unionId: 'f5', navn: 'Prøvekapellet' },
      { ...vielse, unionId: 'f6', partnere: ['1'] },
      { ...vielse, unionId: 'f7', partnere: ['1'] },
    ]} />);
    expect(screen.getAllByRole('listitem').map((li) => li.textContent)).toEqual([
      'Vielse 1700 · Prøveby (koret)', 'Vielse 1700 · Prøveby (koret)',
      'Vielse 1701 · Prøveby (koret)', 'Vielse 1700 · Prøvekapellet (koret)',
      'Vielse 1700 · Prøveby (koret)', 'Vielse 1700 · Prøveby (koret)',
    ]);
  });

  it('viser ingen begivenhedsliste, når ingen begivenhed har en detalje', () => {
    render(<ExpandableMiniMap points={[{ ...POINTS[0], kind: 'dåb', factId: '1' }]} />);
    fireEvent.click(screen.getByRole('button', { name: 'Forstør kortet' }));
    expect(screen.queryByRole('list', { name: 'Livsrejsens begivenheder' })).toBeNull();
  });

  it('backdrop-klik lukker', () => {
    const onClose = vi.fn();
    render(<MapLightbox points={POINTS} onClose={onClose} />);
    fireEvent.click(screen.getByTestId('map-lightbox-backdrop'));
    expect(onClose).toHaveBeenCalled();
  });

  it('Escape lukker', () => {
    const onClose = vi.fn();
    render(<MapLightbox points={POINTS} onClose={onClose} />);
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(onClose).toHaveBeenCalled();
  });

  it('klik på kort-container lukker IKKE (stopPropagation)', () => {
    const onClose = vi.fn();
    render(<MapLightbox points={POINTS} onClose={onClose} />);
    fireEvent.click(screen.getByTestId('map-lightbox-content'));
    expect(onClose).not.toHaveBeenCalled();
  });

  it('×-knap lukker', () => {
    const onClose = vi.fn();
    render(<MapLightbox points={POINTS} onClose={onClose} />);
    fireEvent.click(screen.getByTitle('Luk (Esc)'));
    expect(onClose).toHaveBeenCalled();
  });
});

describe('ExpandableMiniMap', () => {
  it('viser mini-kort uden overlay før klik', () => {
    render(<ExpandableMiniMap points={POINTS} />);
    expect(screen.getByTestId('minimap-expand-trigger')).toBeTruthy();
    expect(screen.queryByTestId('map-lightbox-backdrop')).toBeNull();
  });

  it('klik på mini-kort åbner lightboxen', () => {
    render(<ExpandableMiniMap points={POINTS} />);
    fireEvent.click(screen.getByTestId('minimap-expand-trigger'));
    expect(screen.getByTestId('map-lightbox-backdrop')).toBeTruthy();
  });

  it('Escape lukker den åbnede lightbox igen', () => {
    render(<ExpandableMiniMap points={POINTS} />);
    fireEvent.click(screen.getByTestId('minimap-expand-trigger'));
    expect(screen.getByTestId('map-lightbox-backdrop')).toBeTruthy();
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(screen.queryByTestId('map-lightbox-backdrop')).toBeNull();
  });
});

describe('MapLightbox — tastatur og skærmlæser (review 37 W8)', () => {
  it('forstør-fladen er en knap, og overlayet er en navngiven modal dialog', () => {
    render(<ExpandableMiniMap points={POINTS} />);
    fireEvent.click(screen.getByRole('button', { name: 'Forstør kortet' }));
    expect(screen.getByRole('dialog', { name: 'Forstørret kort' }).getAttribute('aria-modal')).toBe('true');
    expect(screen.getByRole('button', { name: 'Luk kortet' })).toBeTruthy();
  });

  it('×-knappen kalder onClose præcis én gang', () => {
    const onClose = vi.fn();
    render(<MapLightbox points={POINTS} onClose={onClose} />);
    fireEvent.click(screen.getByRole('button', { name: 'Luk kortet' }));
    expect(onClose).toHaveBeenCalledTimes(1);
  });
});
