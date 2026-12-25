// @vitest-environment jsdom
import { fireEvent, render, screen, within } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { EMPTY_GEO } from '@daa/core';

vi.mock('../../router', () => ({ navigate: vi.fn() }));
const minikort = vi.hoisted(() => ({ props: [] as Record<string, unknown>[] }));
vi.mock('../lazyMaps', () => ({
  GeoMap: () => null,
  ExpandableMiniMap: (p: Record<string, unknown>) => { minikort.props.push(p); return <div>Kort</div>; },
  MapFallback: () => <div>Henter kort</div>,
}));
const { EstatesView } = await import('../EstatesView');

const estates = [{ id: '6', navn: 'Wittenberg', slags: 'gods', ownerCount: 3 }];
const raekke = {
  raekker: [
    { personId: 'b', navn: 'Bartram Reventlow', years: '1590–1640', linje: 'I. linje', periode: '1606-†', aar: 1606 },
    { personId: 'd', navn: 'Detlef Reventlow', years: '', linje: null, periode: '', aar: null },
    { personId: 'o', navn: 'Otto Reventlow', years: '', linje: null, periode: '1690-1712 og 1744-†', aar: 1690 },
  ],
};
const vis = (o: Partial<Parameters<typeof EstatesView>[0]> = {}) => {
  const p = {
    estates, estatesFejl: false, onRetryEstates: vi.fn(), estateId: '6', estate: estates[0], info: { narrativ: '', sted: 'Holsten', media: [] },
    ejere: { status: 'ok' as const, raekke }, onRetryEjere: vi.fn(), slaegt: { slug: 'reventlow', navn: 'Reventlow' },
    geoLoading: false, onOpen: vi.fn(), onPickOwner: vi.fn(), besiddelserHref: '/slaegt/reventlow/besiddelser', onBesiddelser: vi.fn(),
    slaegtensKortHref: '/slaegt/reventlow/besiddelser?visning=kort', ...o,
  };
  return { ...render(<EstatesView {...p} />), p };
};

describe('besiddelsens side', () => {
  it('brødkrumme, overskrift med sted, ejerrækken i rækkefølge med perioden som bogen skriver den', () => {
    vis();
    const krumme = screen.getByRole('navigation', { name: 'Brødkrumme' });
    expect(within(krumme).getAllByRole('link').map((a) => a.getAttribute('href'))).toEqual(['/', '/slaegt/reventlow', '/slaegt/reventlow/besiddelser']);
    expect(screen.getByRole('heading', { level: 1 }).textContent).toBe('Wittenberg');
    expect(screen.getByText('Besiddelse · Holsten')).toBeTruthy();
    const lister = screen.getAllByRole('list');
    expect(within(lister[0]).getAllByRole('link').map((a) => a.textContent)).toEqual(['Bartram Reventlow', 'Detlef Reventlow', 'Otto Reventlow']);
    expect(within(lister[0]).getByText('1690-1712 og 1744-†')).toBeTruthy();
    expect(within(lister[0]).getByText('1590–1640 · I. linje')).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Bartram Reventlow' }).getAttribute('href')).toBe('/person/b');
  });

  it('ejere uden periode står i kronologien med »Periode ikke registreret«, uden særskilt overskrift', () => {
    vis();
    expect(screen.queryByRole('heading', { name: 'Uden årstal i bogen' })).toBeNull();
    expect(screen.getAllByRole('list')).toHaveLength(1);
    expect(within(screen.getAllByRole('list')[0]).getByText('Periode ikke registreret')).toBeTruthy();
  });

  it('ingen ejere siges med ord; fejl er en fejl med »Prøv igen«', () => {
    const { unmount } = vis({ ejere: { status: 'ok', raekke: { raekker: [] } } });
    expect(screen.getByText('Der er ikke registreret ejere af Wittenberg.')).toBeTruthy();
    unmount();
    const { p } = vis({ ejere: { status: 'fejl' } });
    expect(screen.getByRole('alert').textContent).toContain('Ejerrækken kunne ikke hentes');
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(p.onRetryEjere).toHaveBeenCalled();
  });

  it('ukendt besiddelse: »findes ikke« med vej tilbage, ikke et tavst skift til listen', () => {
    vis({ estateId: '99999', estate: null });
    expect(screen.getByRole('heading', { name: 'Besiddelsen findes ikke her' })).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Alle slægtens besiddelser' }).getAttribute('href')).toBe('/slaegt/reventlow/besiddelser');
  });

  it('godssidens minikort sender hverken fokus eller klik videre (ét punkt: godset selv)', () => {
    minikort.props.length = 0;
    const point = { placeId: 'pl', navn: 'Wittenberg', lat: 54.1, lon: 10.1, kind: 'estate', personId: null, estateId: '6', unionId: null, year: null, stedType: null, omtrentlig: false, laantFra: null, aar: [], aarUfuldstaendig: false };
    vis({ geo: { points: [point], byPerson: {}, byEstate: { '6': point } } as never });
    expect(screen.getByText('Kort')).toBeTruthy();
    const p = minikort.props.at(-1)!;
    expect(p.points).toEqual([point]);
    expect(p.fokusPersonId).toBeUndefined();
    expect(p.onVaelgPerson).toBeUndefined();
    expect(p.personNavn).toBeUndefined();
  });

  it('listen kunne ikke hentes: fejl, ikke »ingen besiddelser«', () => {
    const { p } = vis({ estateId: null, estate: null, estates: [], estatesFejl: true });
    expect(screen.getByRole('alert').textContent).toContain('Besiddelserne kunne ikke hentes');
    expect(screen.queryByText('Ingen besiddelser registreret.')).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(p.onRetryEstates).toHaveBeenCalled();
  });
});

describe('listens kort henter stederne ved behov (R38-22)', () => {
  const tom = { points: [], byPerson: {}, byEstate: {} } as never;
  const kort = () => fireEvent.click(screen.getByRole('button', { name: 'Kort' }));

  it('listen beder ikke om steder; det gør »Kort«, og imens står der ikke, at intet er kortlagt', () => {
    const onBehovGeo = vi.fn();
    vis({ estateId: null, estate: null, geo: EMPTY_GEO, onBehovGeo });
    expect(onBehovGeo).not.toHaveBeenCalled();
    kort();
    expect(onBehovGeo).toHaveBeenCalled();
    expect(screen.getByText('Henter kort')).toBeTruthy();
    expect(screen.queryByText(/er kortlagt endnu/)).toBeNull();
  });

  it('hentet uden punkter og fejlet er to forskellige svar', () => {
    const { unmount } = vis({ estateId: null, estate: null, geo: tom });
    kort();
    expect(screen.getByText('Ingen besiddelser er kortlagt endnu.')).toBeTruthy();
    unmount();
    const onProevGeoIgen = vi.fn();
    vis({ estateId: null, estate: null, geo: tom, geoFejl: true, onProevGeoIgen });
    kort();
    expect(screen.queryByText(/er kortlagt endnu/)).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(onProevGeoIgen).toHaveBeenCalled();
  });
});
