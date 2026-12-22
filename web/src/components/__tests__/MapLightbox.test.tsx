// @vitest-environment jsdom
import { act, render, screen, fireEvent, within, createEvent } from '@testing-library/react';
import { MapLightbox, ExpandableMiniMap } from '../MapLightbox';
import type { ReactNode } from 'react';
import type { GeoPoint } from '../../data/types';
import { MINI_MAX_ZOOM } from '@daa/map-style';

const geoMap = vi.fn((_props: { tilpasMaxZoom?: number; visTal?: boolean; fuldSkaerm?: boolean; mode?: string; onVaelgPerson?: unknown; onVaelgGods?: unknown; personNavn?: unknown; fokusPersonId?: unknown }): ReactNode => null);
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
    expect(props?.fokusPersonId).toBeUndefined();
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

describe('MapLightbox — klik på livsrejsens punkter (fokus)', () => {
  const navn = (id: string) => (id === 'per1' ? 'Anna Test' : null);

  it('giver kortet fokus, navneopslag og et klik, der lukker lightboxen først og så navigerer', () => {
    const kald: string[] = [];
    const onClose = vi.fn(() => { kald.push('luk'); });
    const onVaelgPerson = vi.fn((id: string) => { kald.push('vis:' + id); });
    render(<MapLightbox points={POINTS} onClose={onClose} fokusPersonId="per1" personNavn={navn} onVaelgPerson={onVaelgPerson} />);
    const props = geoMap.mock.lastCall![0];
    expect(props.fokusPersonId).toBe('per1');
    expect(props.personNavn).toBe(navn);
    (props.onVaelgPerson as (id: string) => void)('per2');
    expect(kald).toEqual(['luk', 'vis:per2']);
  });

  it('ExpandableMiniMap sender fokus videre til lightboxen, men ikke til minikortet', () => {
    const onVaelgPerson = vi.fn();
    render(<ExpandableMiniMap points={POINTS} fokusPersonId="per1" personNavn={navn} onVaelgPerson={onVaelgPerson} />);
    expect(geoMap.mock.lastCall![0]).toMatchObject({ mode: 'mini' });
    expect(geoMap.mock.lastCall![0].onVaelgPerson).toBeUndefined();
    fireEvent.click(screen.getByRole('button', { name: 'Forstør kortet' }));
    const props = geoMap.mock.lastCall![0];
    expect(props).toMatchObject({ mode: 'explorer', fokusPersonId: 'per1', personNavn: navn });
    act(() => (props.onVaelgPerson as (id: string) => void)('per2'));
    expect(screen.queryByTestId('map-lightbox-backdrop')).toBeNull();
    expect(onVaelgPerson).toHaveBeenCalledWith('per2');
  });

  it('uden onVaelgPerson (godssidens minikort) er der intet klik', () => {
    render(<ExpandableMiniMap points={POINTS} />);
    fireEvent.click(screen.getByRole('button', { name: 'Forstør kortet' }));
    expect(geoMap.mock.lastCall![0].onVaelgPerson).toBeUndefined();
    expect(geoMap.mock.lastCall![0].fokusPersonId).toBeUndefined();
  });

  it('M2: kun callback uden fokusPersonId giver ingen klikhandler', () => {
    render(<MapLightbox points={POINTS} onClose={vi.fn()} onVaelgPerson={vi.fn()} />);
    expect(geoMap.mock.lastCall![0].onVaelgPerson).toBeUndefined();
  });

  it('Escape, som boksen allerede har brugt (defaultPrevented), lukker ikke lightboxen', () => {
    const onClose = vi.fn();
    render(<MapLightbox points={POINTS} onClose={onClose} />);
    const brugt = createEvent.keyDown(window, { key: 'Escape' });
    brugt.preventDefault();
    fireEvent(window, brugt);
    expect(onClose).not.toHaveBeenCalled();
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(onClose).toHaveBeenCalledTimes(1);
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

it('fejler det forstørrede kort, bliver dialogen og minikortet stående (#820, R38-01)', () => {
  const fejl = vi.spyOn(console, 'error').mockImplementation(() => {});
  geoMap.mockImplementation((p) => { if (p.mode === 'explorer') throw new Error('fejl'); return <div data-testid="mini" />; });
  render(<ExpandableMiniMap points={POINTS} />);
  fireEvent.click(screen.getByRole('button', { name: 'Forstør kortet' }));
  expect(screen.getByRole('dialog', { name: 'Forstørret kort' })).toBeTruthy();
  expect(screen.getByText('Kortet kunne ikke vises.')).toBeTruthy();
  expect(screen.getByTestId('mini')).toBeTruthy();
  fejl.mockRestore();
});
