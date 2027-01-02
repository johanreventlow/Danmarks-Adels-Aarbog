// @vitest-environment jsdom
// Kort spor 4: ét segl pr. sted, klynger med antal steder, grå steder og hover/klik via stedets nøgle.
// maplibre-gl er mocket globalt (src/test/setup.ts); her lyttes der på mock-klassernes prototyper.
// Seglbillederne indlæses asynkront via Image; i denne test mockes registrerSeglBilleder, så den
// resolver straks (selve registreringen testes i kortSeglBilleder.test.ts).
import { act, cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import maplibregl from 'maplibre-gl';
import { useState, type ComponentProps } from 'react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { KORT_LAG, stedsnoegle, type KortLag, type Periode } from '@daa/core';
import { MINI_MAX_ZOOM } from '@daa/map-style';
import { LIVSREJSE_KANTTILFAELDE } from '../../../../packages/core/src/__tests__/livsrejseKortFixtures';
import type { GeoPoint } from '../../data/types';
import { GeoMap } from '../GeoMap';
import { KortFiltre, type FilterNavn } from '../KortFiltre';

// Forælder som i produktion: ejer, hvad der er åbent, og giver GeoMap det rigtige KortFiltre.
function StyretKort({ points, ...rest }: ComponentProps<typeof GeoMap>) {
  const [aaben, setAaben] = useState<FilterNavn | null>(null);
  const lagtal = { foedsel: 1, vielse: 0, doed: 1, begravelse: 0, gods: 0 } as Record<KortLag, number>;
  return (
    <GeoMap
      points={points} {...rest} filtreAabne={aaben !== null} onLukFiltre={() => setAaben(null)}
      filtre={(
        <KortFiltre
          aaben={aaben} onAaben={setAaben} linjer={[]} linje={null} onLinje={() => {}}
          periodepille={false} periode={null} udenAar={0} visUdenAar={false} onVisUdenAar={() => {}}
          lag={KORT_LAG} lagtal={lagtal} onLag={() => {}}
        />
      )}
    />
  );
}

vi.mock('../kortSeglBilleder', () => ({ registrerSeglBilleder: vi.fn(() => Promise.resolve()) }));

// Opdigtede steder (repoet er offentligt).
const LAANT: GeoPoint = {
  placeId: 'p1', navn: 'Huset', lat: 55.6, lon: 12.6, kind: 'fødsel', personId: 'per1', estateId: null, unionId: null,
  year: null, stedType: 'bygning', omtrentlig: true, laantFra: 'Bydel',
  aar: [], aarUfuldstaendig: false,
};
const SIKKER: GeoPoint = { ...LAANT, placeId: 'p2', navn: 'Købstad', stedType: 'by', omtrentlig: false, laantFra: null, lat: 56.1, lon: 10.1 };
const SIKKER_DOED: GeoPoint = { ...SIKKER, placeId: 'p3', kind: 'død', personId: 'per2' };

type Handler = (e?: unknown) => void;
type Proto = Record<string, (...a: unknown[]) => unknown>;
type LagSpec = { id: string; type?: string; filter?: unknown; layout?: Record<string, unknown>; paint?: Record<string, unknown> };
const mapProto = (maplibregl as unknown as { Map: { prototype: Proto } }).Map.prototype;
const popupProto = (maplibregl as unknown as { Popup: { prototype: Proto } }).Popup.prototype;

type Egenskaber = Record<string, unknown>;
type Fc = { features: { properties: Egenskaber }[] };

async function monter(
  points: GeoPoint[],
  opts: { mode?: 'mini' | 'explorer'; lag?: KortLag[]; periode?: Periode | null; visUdenAar?: boolean; visTal?: boolean; udenCallbacks?: boolean; styret?: boolean;
    ekstra?: Partial<ComponentProps<typeof GeoMap>> } = {},
) {
  const handlers: { ev: string; lag: string | string[] | null; fn: Handler }[] = [];
  const lag: LagSpec[] = [];
  const kilder: { id: string; spec: Record<string, unknown> }[] = [];
  const data: Record<string, Fc> = {};
  const addImage = vi.spyOn(mapProto, 'addImage');
  vi.spyOn(mapProto, 'on').mockImplementation(function (this: unknown, ev: unknown, a: unknown, b?: unknown) {
    if (typeof a === 'function') handlers.push({ ev: ev as string, lag: null, fn: a as Handler });
    else handlers.push({ ev: ev as string, lag: a as string | string[], fn: b as Handler });
    return this;
  });
  vi.spyOn(mapProto, 'addLayer').mockImplementation((l: unknown) => { lag.push(l as LagSpec); });
  vi.spyOn(mapProto, 'addSource').mockImplementation((id: unknown, spec: unknown) => {
    kilder.push({ id: id as string, spec: spec as Record<string, unknown> });
    data[id as string] = (spec as { data: Fc }).data;
  });
  vi.spyOn(mapProto, 'isStyleLoaded').mockReturnValue(true);
  vi.spyOn(mapProto, 'getSource').mockImplementation((id: unknown) => {
    if (!(id as string in data)) return undefined;
    return { setData: (d: Fc) => { data[id as string] = d; }, getClusterExpansionZoom: () => Promise.resolve(0) };
  });
  const setText = vi.spyOn(popupProto, 'setText');
  const fjern = vi.spyOn(popupProto, 'remove');
  vi.spyOn(mapProto, 'project').mockReturnValue({ x: 100, y: 100 });
  const onVaelgPerson = vi.fn();
  const onVaelgGods = vi.fn();
  const metoder = opts.udenCallbacks ? {} : { onVaelgPerson, onVaelgGods, personNavn: (id: string) => `Navn ${id}` };
  const fitBounds = vi.spyOn(mapProto, 'fitBounds');
  const Kort = opts.styret ? StyretKort : GeoMap;
  const traek = (p: GeoPoint[], o: typeof opts) => (
    <Kort points={p} mode={o.mode ?? 'explorer'} lag={o.lag} periode={o.periode}
      visUdenAar={o.visUdenAar} visTal={o.visTal} {...metoder} {...o.ekstra} />
  );
  const { rerender } = render(traek(points, opts));
  handlers.filter((h) => h.ev === 'load' && h.lag === null).forEach((h) => h.fn());
  await new Promise((r) => setTimeout(r, 0));
  // MapLibre sætter selv lag og kilde på hvert ramt objekt.
  const udloes = (ev: string, layer: string, e?: unknown) => {
    const ramt = (e as { features?: object[] } | undefined)?.features;
    const medLag = ramt ? { ...(e as object), features: ramt.map((f) => ({ layer: { id: layer }, source: 'kort-steder', ...f })) } : e;
    handlers.filter((h) => h.ev === ev && (h.lag === layer || (Array.isArray(h.lag) && h.lag.includes(layer)))).forEach((h) => h.fn(medLag));
  };
  const udloesKort = (ev: string, e?: unknown) => handlers.filter((h) => h.ev === ev && h.lag === null).forEach((h) => h.fn(e));
  const gengiv = (p: GeoPoint[], o: typeof opts) => rerender(traek(p, o));
  return { lag, kilder, data, setText, fjern, udloes, udloesKort, gengiv, fitBounds, onVaelgPerson, onVaelgGods, addImage };
}

afterEach(() => { cleanup(); vi.restoreAllMocks(); });

describe('GeoMap (kort spor 4)', () => {
  it('kilder: kort-steder klynges, kort-graa klynges ikke', async () => {
    const { kilder } = await monter([SIKKER]);
    expect(kilder.find((k) => k.id === 'kort-steder')?.spec).toMatchObject({
      type: 'geojson', cluster: true, clusterRadius: 30, clusterMaxZoom: 11,
    });
    expect(kilder.find((k) => k.id === 'kort-graa')?.spec).toMatchObject({ type: 'geojson', cluster: false });
    expect(kilder.find((k) => k.id === 'kort-steder')?.spec.attribution).toBeUndefined();
  });

  it('stedlag bruger seglbilledet efter art og variant; to lag på samme sted bliver ét samlet segl', async () => {
    const { lag, data } = await monter([SIKKER, SIKKER_DOED]);
    expect(lag.find((l) => l.id === 'kort-steder')?.layout?.['icon-image'])
      .toEqual(['concat', 'segl-', ['get', 'art'], '-', ['get', 'variant']]);
    expect(lag.find((l) => l.id === 'kort-klynger')?.layout?.['icon-image']).toBe('segl-samlet-fuld');
    expect(data['kort-steder'].features).toHaveLength(1);
    expect(data['kort-steder'].features[0].properties).toMatchObject({
      art: 'samlet', antal: 2, variant: 'fuld', visTal: true, l_foedsel: true, l_doed: true, l_vielse: false,
    });
  });

  it('et sted med ét lag får lagets egen art', async () => {
    const { data } = await monter([SIKKER]);
    expect(data['kort-steder'].features[0].properties).toMatchObject({ art: 'foedsel', antal: 1, noegle: stedsnoegle(SIKKER) });
  });

  it('et sted med et usikkert punkt får variant hul', async () => {
    const { data } = await monter([LAANT]);
    expect(data['kort-steder'].features[0].properties.variant).toBe('hul');
  });

  it('gråt usikkert sted får graa-hul', async () => {
    const { data } = await monter([LAANT, SIKKER], { periode: { fra: 1700, til: 1750 } });
    expect(data['kort-steder'].features).toHaveLength(0);
    expect(data['kort-graa'].features.map((f) => f.properties.variant).sort()).toEqual(['graa', 'graa-hul']);
  });

  it('symbollagene kolliderer ikke', async () => {
    const { lag } = await monter([SIKKER]);
    const symboler = lag.filter((l) => l.id.startsWith('kort-') && l.type === 'symbol');
    expect(symboler.map((l) => l.id)).toEqual(expect.arrayContaining(['kort-klynger', 'kort-steder', 'kort-graa', 'kort-minitegn-foedsel', 'kort-minitegn-gods']));
    for (const l of symboler) {
      expect(l.layout).toMatchObject({ 'icon-allow-overlap': true, 'text-allow-overlap': true, 'icon-ignore-placement': true });
    }
  });

  it('lagene tilføjes først, når seglbillederne er registreret', async () => {
    const { registrerSeglBilleder } = await import('../kortSeglBilleder');
    let frigiv: () => void = () => {};
    vi.mocked(registrerSeglBilleder).mockReturnValueOnce(new Promise<void>((r) => { frigiv = r; }));
    const lag: string[] = [];
    vi.spyOn(mapProto, 'addLayer').mockImplementation((l: unknown) => { lag.push((l as LagSpec).id); });
    const handlers: Handler[] = [];
    vi.spyOn(mapProto, 'on').mockImplementation(function (this: unknown, ev: unknown, a: unknown) {
      if (ev === 'load' && typeof a === 'function') handlers.push(a as Handler);
      return this;
    });
    render(<GeoMap points={[SIKKER]} />);
    handlers.forEach((h) => h());
    await new Promise((r) => setTimeout(r, 0));
    expect(lag).toEqual([]);
    frigiv();
    await new Promise((r) => setTimeout(r, 0));
    expect(lag).toContain('kort-steder');
  });

  it('minikortet viser ikke tal og har ingen klynger', async () => {
    const { lag, data } = await monter([SIKKER, SIKKER_DOED], { mode: 'mini' });
    expect(data['kort-steder'].features.length).toBeGreaterThan(0);
    expect(data['kort-steder'].features.every((f) => f.properties.visTal === false)).toBe(true);
    expect(lag.find((l) => l.id === 'kort-klynger')).toBeUndefined();
  });

  it('visTal=false slår tallene fra i explorer', async () => {
    const { data } = await monter([SIKKER], { visTal: false });
    expect(data['kort-steder'].features[0].properties.visTal).toBe(false);
  });

  it('klyngetal vises kun, når tal er slået til', async () => {
    const til = await monter([SIKKER]);
    expect(til.lag.find((l) => l.id === 'kort-klynger')?.layout?.['text-field']).toEqual(['to-string', ['get', 'point_count']]);
    cleanup();
    const fra = await monter([SIKKER], { visTal: false });
    expect(fra.lag.find((l) => l.id === 'kort-klynger')?.layout?.['text-field']).toBe('');
  });

  it('et enkelt sted bærer aldrig tal: et tal på kortet er antal steder', async () => {
    const { lag } = await monter([SIKKER, SIKKER_DOED]);
    for (const id of ['kort-steder', 'kort-graa']) expect(lag.find((l) => l.id === id)?.layout?.['text-field']).toBeUndefined();
  });

  it('lagvalget filtrerer stederne', async () => {
    const { data } = await monter([SIKKER, SIKKER_DOED], { lag: ['doed'] });
    expect(data['kort-steder'].features[0].properties).toMatchObject({ art: 'doed', antal: 1 });
  });

  const klik = (p: GeoPoint) => ({ features: [{ properties: { noegle: stedsnoegle(p) }, geometry: { type: 'Point', coordinates: [p.lon, p.lat] } }] });

  it('viser stedsdetaljer for begivenheder ved samme kortpunkt uden at ændre stedets navn', async () => {
    const kirke: GeoPoint = { ...LAANT, navn: 'Testrup Kirke', laantFra: 'Testrup Sogn', kind: 'dåb' };
    const punkter = [
      { ...kirke, factId: '1', detalje: 'koret' },
      { ...kirke, factId: '2', detalje: 'kapellet' },
      { ...kirke, factId: '3', personId: 'per2' },
    ];
    const { udloes, setText, data } = await monter(punkter);
    expect(data['kort-steder'].features).toHaveLength(1);
    udloes('mousemove', 'kort-steder', klik(kirke));
    expect(setText).toHaveBeenCalledWith(expect.stringContaining('Testrup Kirke (koret, kapellet)'));
    act(() => udloes('click', 'kort-steder', klik(kirke)));
    expect(screen.getByRole('dialog', { name: 'Testrup Kirke' })).toBeTruthy();
    expect(screen.getByText('Testrup Kirke (koret)')).toBeTruthy();
    expect(screen.getByText('Testrup Kirke (kapellet)')).toBeTruthy();
  });

  it('hover viser hver detalje én gang ved sit eget sted på det delte koordinat', async () => {
    const kirke: GeoPoint = {
      ...LAANT, navn: 'Testrup Kirke', laantFra: 'Testrup Sogn', kind: 'dåb', detalje: 'koret',
    };
    const sogn: GeoPoint = {
      ...kirke, placeId: 'sogn', navn: 'Testrup Sogn', laantFra: null, detalje: null, personId: 'per2',
    };
    const { udloes, setText } = await monter([sogn, sogn, sogn, kirke, { ...kirke, detalje: ' koret ' }]);
    udloes('mousemove', 'kort-steder', klik(kirke));
    expect(setText).toHaveBeenCalledWith(
      'Testrup Sogn · Testrup Kirke (koret) · 2 personer · omtrentlig placering',
    );
  });

  it('hover viser ikke detaljen fra en sammenflettet begivenhed uden for perioden', async () => {
    const kirke: GeoPoint = { ...LAANT, navn: 'Testrup Kirke', kind: 'dåb' };
    const medAar = (aar: number) => [{ fra: aar, til: aar, omtrentlig: false, relationId: null }];
    const { udloes, setText } = await monter([
      { ...kirke, factId: '1', detalje: 'koret', aar: medAar(1690) },
      { ...kirke, factId: '2', aar: medAar(1710) },
    ], { periode: { fra: 1700, til: 1750 } });
    udloes('mousemove', 'kort-steder', klik(kirke));
    expect(setText).toHaveBeenCalledWith('Testrup Kirke (bygning) · placeret ved Bydel · 1 person');
  });

  it('klik på et sted med to personer åbner boksen; Escape lukker', async () => {
    const { udloes, onVaelgPerson } = await monter([SIKKER, SIKKER_DOED]);
    expect(screen.queryByRole('dialog')).toBeNull();
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    expect(screen.getByRole('dialog', { name: 'Købstad' })).toBeTruthy();
    expect(onVaelgPerson).not.toHaveBeenCalled();
    // Boksen tager fokus ved åbning, så Escape rammer det fokuserede element
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Luk' }));
    fireEvent.keyDown(document.activeElement!, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('klik på et andet sted, mens boksen står åben, flytter fokus til den nye boks', async () => {
    const ANDET = { ...SIKKER, placeId: 'p9', lat: 56.5, lon: 10.5 };
    const ANDET2 = { ...ANDET, kind: 'død' as const, personId: 'per2', placeId: 'p10' };
    const { udloes } = await monter([SIKKER, SIKKER_DOED, ANDET, ANDET2]);
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    const foer = screen.getByRole('button', { name: 'Luk' });
    (document.activeElement as HTMLElement).blur();
    act(() => udloes('click', 'kort-steder', klik(ANDET)));
    const efter = screen.getByRole('button', { name: 'Luk' });
    expect(efter).not.toBe(foer);
    expect(document.activeElement).toBe(efter);
  });

  it('Escape med fokus på kortets canvas/container lukker boksen', async () => {
    const { udloes, } = await monter([SIKKER, SIKKER_DOED]);
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    expect(screen.getByRole('dialog')).toBeTruthy();
    const container = screen.getByTestId('kort-flade');
    fireEvent.keyDown(container, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('Escape på dokumentet (fx fra et andet overlay) lukker ikke boksen', async () => {
    const { udloes } = await monter([SIKKER, SIKKER_DOED]);
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.getByRole('dialog')).toBeTruthy();
  });

  it('minitegn-lagene er klikbare og åbner samme sted som seglet under dem', async () => {
    const { udloes, lag } = await monter([SIKKER, SIKKER_DOED]);
    const minitegn = lag.filter((l) => l.id.startsWith('kort-minitegn-')).map((l) => l.id);
    expect(minitegn).toHaveLength(5);
    act(() => udloes('click', 'kort-minitegn-foedsel', klik(SIKKER)));
    expect(screen.getByRole('dialog', { name: 'Købstad' })).toBeTruthy();
  });

  it('klyngetallet følger visTal efter montering', async () => {
    const setLayoutProperty = vi.spyOn(mapProto, 'setLayoutProperty');
    vi.spyOn(mapProto, 'getLayer').mockImplementation((id: unknown) => (id === 'kort-klynger' ? {} : undefined));
    const { gengiv } = await monter([SIKKER], { visTal: true });
    gengiv([SIKKER], { visTal: false });
    expect(setLayoutProperty).toHaveBeenLastCalledWith('kort-klynger', 'text-field', '');
    gengiv([SIKKER], { visTal: true });
    expect(setLayoutProperty).toHaveBeenLastCalledWith('kort-klynger', 'text-field', ['to-string', ['get', 'point_count']]);
  });

  it('boksen, der ruller, får en numerisk pixel-maxHeight og overflowY auto', async () => {
    vi.spyOn(HTMLElement.prototype, 'clientHeight', 'get').mockReturnValue(600);
    vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(800);
    const { udloes } = await monter([SIKKER, SIKKER_DOED]);
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    const dialog = screen.getByRole('dialog', { name: 'Købstad' });
    expect(dialog.style.overflowY).toBe('auto');
    expect(dialog.style.maxHeight).toBe('472px'); // project() → y=100: 600 - 120 - 8
  });

  it('klik på et sted med én person kalder onVaelgPerson direkte', async () => {
    const { udloes, onVaelgPerson } = await monter([SIKKER]);
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    expect(onVaelgPerson).toHaveBeenCalledWith('per1');
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('klik på et sted med ét gods kalder onVaelgGods direkte', async () => {
    const gods: GeoPoint = { ...SIKKER, kind: 'estate', personId: null, estateId: 'g1' };
    const { udloes, onVaelgGods } = await monter([gods]);
    act(() => udloes('click', 'kort-steder', klik(gods)));
    expect(onVaelgGods).toHaveBeenCalledWith('g1');
  });

  it('et sted med kun én vielse åbner boksen (ingen genvej)', async () => {
    const vielse: GeoPoint = {
      ...SIKKER, kind: 'vielse', personId: null, unionId: 'f1', partnere: ['per1', 'per2'], aar: [{ fra: 1783, til: 1783, omtrentlig: false, relationId: null }],
    };
    const { udloes, onVaelgPerson } = await monter([vielse]);
    act(() => udloes('click', 'kort-steder', klik(vielse)));
    expect(onVaelgPerson).not.toHaveBeenCalled();
    expect(screen.getByRole('group', { name: 'Vielse 1783: Navn per1 og Navn per2' })).toBeTruthy();
  });

  it('M4: klik på en udateret (grå) vielse med periodefilter viser én vielsesgruppe med begge navne', async () => {
    const udateret: GeoPoint = { ...SIKKER, kind: 'vielse', personId: null, unionId: 'f1', partnere: ['per1', 'per2'], aar: [], year: null };
    const dateret: GeoPoint = { ...SIKKER, placeId: 'p7', lat: 57, lon: 9, aar: [{ fra: 1720, til: 1720, omtrentlig: false, relationId: null }] };
    const { udloes } = await monter([udateret, dateret], { periode: { fra: 1700, til: 1750 } });
    act(() => udloes('click', 'kort-graa', klik(udateret)));
    const grupper = screen.getAllByRole('group');
    expect(grupper).toHaveLength(1);
    expect(grupper[0].getAttribute('aria-label')).toBe('Vielse: Navn per1 og Navn per2');
  });

  it('med fokusPersonId åbner et klik altid boksen (aldrig genvejen til siden, man står på)', async () => {
    const { udloes, onVaelgPerson } = await monter([SIKKER], { ekstra: { fokusPersonId: 'per1' } });
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    expect(onVaelgPerson).not.toHaveBeenCalled();
    expect(screen.getByRole('dialog', { name: 'Købstad' })).toBeTruthy();
    expect(screen.getByText('Født')).toBeTruthy();
  });

  it('Escape i boksen og på kortet er defaultPrevented, så en lightbox udenom ikke lukker med', async () => {
    const { udloes } = await monter([SIKKER, SIKKER_DOED]);
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    expect(fireEvent.keyDown(document.activeElement!, { key: 'Escape' })).toBe(false);
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    const container = screen.getByTestId('kort-flade');
    expect(fireEvent.keyDown(container, { key: 'Escape' })).toBe(false);
    // Uden åben boks røres hændelsen ikke (lightboxen må selv lukke).
    expect(fireEvent.keyDown(container, { key: 'Escape' })).toBe(true);
  });

  it('uden callbacks sker der intet ved klik (minikort, lightbox)', async () => {
    const { udloes } = await monter([SIKKER, SIKKER_DOED], { udenCallbacks: true });
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('klik på en klynge zoomer i stedet for at åbne boksen', async () => {
    const { udloes, onVaelgPerson } = await monter([SIKKER]);
    const expansionsZoom = vi.fn(() => Promise.resolve(9));
    vi.spyOn(mapProto, 'getSource').mockReturnValue({ setData: () => {}, getClusterExpansionZoom: expansionsZoom });
    const easeTo = vi.spyOn(mapProto, 'easeTo');
    act(() => udloes('click', 'kort-klynger', { features: [{ properties: { cluster_id: 7 }, geometry: { type: 'Point', coordinates: [10.1, 56.1] } }] }));
    await act(async () => { await Promise.resolve(); });
    expect(expansionsZoom).toHaveBeenCalledWith(7);
    expect(easeTo).toHaveBeenCalledWith({ center: [10.1, 56.1], zoom: 9 });
    expect(onVaelgPerson).not.toHaveBeenCalled();
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('boksen lukker, når kortet begynder at flytte sig (movestart)', async () => {
    const { udloes, udloesKort } = await monter([SIKKER, SIKKER_DOED]);
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    expect(screen.getByRole('dialog')).toBeTruthy();
    act(() => udloesKort('movestart'));
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('hover bruger kortStedPopupTekst via setText — og fjernes igen', async () => {
    const { setText, fjern, udloes } = await monter([LAANT, SIKKER]);
    const hent = (p: GeoPoint) =>
      ({ features: [{ properties: { noegle: stedsnoegle(p) }, geometry: { type: 'Point', coordinates: [p.lon, p.lat] } }] });
    udloes('mousemove', 'kort-steder', hent(LAANT));
    udloes('mousemove', 'kort-steder', hent(SIKKER));
    expect(setText).toHaveBeenNthCalledWith(1, 'Huset (bygning) · placeret ved Bydel · 1 person');
    expect(setText).toHaveBeenNthCalledWith(2, expect.stringContaining('Købstad'));
    udloes('mouseleave', 'kort-steder');
    expect(fjern).toHaveBeenCalled();
  });

  it('hover i minikortet nævner ikke antal (tallene er slået fra)', async () => {
    const { setText, udloes } = await monter([SIKKER, SIKKER_DOED], { mode: 'mini' });
    udloes('mousemove', 'kort-steder', klik(SIKKER));
    expect(setText).toHaveBeenCalledWith('Købstad');
  });

  it('hover i explorer nævner antal', async () => {
    const { setText, udloes } = await monter([SIKKER, SIKKER_DOED]);
    udloes('mousemove', 'kort-steder', klik(SIKKER));
    expect(setText).toHaveBeenCalledWith('Købstad · 2 personer');
  });

  it('lagskift sætter data igen, men tilpasser ikke udsnittet; periodeskift gør', async () => {
    const punkter = [SIKKER, SIKKER_DOED];
    const { data, gengiv, fitBounds } = await monter(punkter, { lag: ['foedsel', 'doed'] });
    expect(fitBounds).toHaveBeenCalledTimes(1);
    const foer = data['kort-steder'];
    gengiv(punkter, { lag: ['doed'] });
    expect(data['kort-steder']).not.toBe(foer);
    expect(data['kort-steder'].features[0].properties).toMatchObject({ art: 'doed' });
    expect(fitBounds).toHaveBeenCalledTimes(1);
    gengiv(punkter, { lag: ['doed'], periode: { fra: 1700, til: 1750 } });
    expect(fitBounds).toHaveBeenCalledTimes(2);
  });

  it('minikortet bruger 36 px padding og minikortets loft, explorer 60 og 15', async () => {
    const mini = await monter([SIKKER], { mode: 'mini' });
    expect(mini.fitBounds).toHaveBeenCalledWith(expect.anything(), expect.objectContaining({ padding: 36, maxZoom: MINI_MAX_ZOOM }));
    cleanup();
    const stor = await monter([SIKKER]);
    expect(stor.fitBounds).toHaveBeenCalledWith(expect.anything(), expect.objectContaining({ padding: 60, maxZoom: 15 }));
  });

  it('explorer med tilpasMaxZoom 8 tilpasser sig højst til 8 (Livsrejse-fuldskærm, spec 2026-12-20)', async () => {
    const stor = await monter(LIVSREJSE_KANTTILFAELDE.etSted.points, { ekstra: { tilpasMaxZoom: 8 } });
    expect(stor.fitBounds).toHaveBeenCalledWith(expect.anything(), expect.objectContaining({ padding: 60, maxZoom: 8 }));
  });

  it('hjemområdet holder fjerne steder ude; »alle« tager også et fjernt sted uden årstal med (#820, R38-19)', async () => {
    const hjemme = { ...SIKKER, lat: 55.5, lon: 11.5 };
    const fjern = { ...SIKKER, placeId: 'fjern', navn: 'Fjernby', lat: 38.7, lon: -9.1, aar: [] } as GeoPoint;
    const valg = { periode: { fra: 1000, til: 2100 }, visUdenAar: true };
    const { gengiv, fitBounds } = await monter([hjemme, fjern], { ...valg, ekstra: { hjemomraadet: true } });
    const vest = () => (fitBounds.mock.lastCall![0] as [[number, number], [number, number]])[0][0];
    expect(vest()).toBeCloseTo(11.5);
    gengiv([hjemme, fjern], { ...valg, ekstra: { hjemomraadet: false } });
    expect(vest()).toBeCloseTo(-9.1);
  });

  it('på et lavt kort med filterknapper tager luften højst en andel af pladsen (#820, R38-19)', async () => {
    vi.spyOn(HTMLElement.prototype, 'clientHeight', 'get').mockReturnValue(200);
    vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(288);
    const { fitBounds } = await monter([SIKKER], { ekstra: { filtre: <span /> } });
    expect(fitBounds).toHaveBeenCalledWith(expect.anything(), expect.objectContaining({ padding: { top: 70, bottom: 20, left: 35, right: 35 } }));
  });

  it('minikortet starter højst på landsdelsniveau (projektejeren 20/12)', async () => {
    expect(MINI_MAX_ZOOM).toBe(7);
    const mini = await monter(LIVSREJSE_KANTTILFAELDE.etSted.points, { mode: 'mini' });
    expect(mini.fitBounds).toHaveBeenCalledWith(expect.anything(), expect.objectContaining({ maxZoom: 7 }));
  });

  it('klik på tomt kort lukker boksen; klik på et segl gør ikke', async () => {
    const { udloes, udloesKort } = await monter([SIKKER, SIKKER_DOED]);
    const rammer = vi.spyOn(mapProto, 'queryRenderedFeatures');
    act(() => udloes('click', 'kort-steder', klik(SIKKER)));
    expect(screen.getByRole('dialog')).toBeTruthy();
    rammer.mockReturnValue([{}] as never);
    act(() => udloesKort('click', { point: { x: 1, y: 1 } }));
    expect(screen.getByRole('dialog')).toBeTruthy();
    rammer.mockReturnValue([]);
    act(() => udloesKort('click', { point: { x: 1, y: 1 } }));
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('en fejlet indlæsning af tegn advares om i konsollen', async () => {
    const { registrerSeglBilleder } = await import('../kortSeglBilleder');
    const fejl = new Error('billede');
    vi.mocked(registrerSeglBilleder).mockReturnValueOnce(Promise.reject(fejl));
    const advar = vi.spyOn(console, 'warn').mockImplementation(() => {});
    await monter([SIKKER]);
    expect(advar).toHaveBeenCalledWith('Kortets tegn kunne ikke indlæses', fejl);
  });

  it('en fast forklaring vises kun med mindst ét omtrentligt sted (ikke i minikortet)', async () => {
    await monter([LAANT, SIKKER]);
    expect(screen.getByTestId('kort-forklaring').textContent).toBe('Hult punkt = omtrentlig placering');
    cleanup();
    await monter([SIKKER]);
    expect(screen.queryByTestId('kort-forklaring')).toBeNull();
    cleanup();
    await monter([LAANT], { mode: 'mini' });
    expect(screen.queryByTestId('kort-forklaring')).toBeNull();
  });

  describe('plads til filtre på kortet', () => {
    it('filtre tegnes inde i rammen', async () => {
      await monter([SIKKER], { ekstra: { filtre: <button>Hele slægten</button> } });
      expect(within(screen.getByTestId('kort-filtre')).getByRole('button', { name: 'Hele slægten' })).toBeTruthy();
    });

    it('klik på et segl med åbne filtre lukker kun filtrene', async () => {
      const onLukFiltre = vi.fn();
      const { udloes, onVaelgPerson } = await monter([SIKKER], { ekstra: { filtreAabne: true, onLukFiltre } });
      act(() => udloes('click', 'kort-steder', klik(SIKKER)));
      expect(onLukFiltre).toHaveBeenCalled();
      expect(onVaelgPerson).not.toHaveBeenCalled();
      expect(screen.queryByRole('dialog')).toBeNull();
    });

    it('klik på tomt kort med åbne filtre lukker filtrene', async () => {
      const onLukFiltre = vi.fn();
      const { udloesKort } = await monter([SIKKER], { ekstra: { filtreAabne: true, onLukFiltre } });
      vi.spyOn(mapProto, 'queryRenderedFeatures').mockReturnValue([]);
      act(() => udloesKort('click', { point: { x: 1, y: 1 } }));
      expect(onLukFiltre).toHaveBeenCalledTimes(1);
    });

    it('tryk på kortet med åbent filter lukker kun filteret (rigtigt KortFiltre, forælderens tilstand)', async () => {
      const { udloes, udloesKort, onVaelgPerson } = await monter([SIKKER], { styret: true });
      fireEvent.click(screen.getByRole('button', { name: 'Med Alt' }));
      expect(screen.getByRole('dialog', { name: 'Lag' })).toBeTruthy();
      const kortflade = screen.getByTestId('kort-flade');
      // Tryk (pointerdown) lukker filteret via dokument-lytteren; først derefter kommer MapLibres click.
      fireEvent.pointerDown(kortflade);
      vi.spyOn(mapProto, 'queryRenderedFeatures').mockReturnValue([]);
      act(() => { udloes('click', 'kort-steder', klik(SIKKER)); udloesKort('click', { point: { x: 1, y: 1 } }); });
      expect(screen.queryByRole('dialog')).toBeNull();
      expect(onVaelgPerson).not.toHaveBeenCalled();
      // Næste klik uden åbent filter virker igen.
      fireEvent.pointerDown(kortflade);
      act(() => udloes('click', 'kort-steder', klik(SIKKER)));
      expect(onVaelgPerson).toHaveBeenCalledWith('per1');
    });

    it('boksen lukker, når filtrene åbner', async () => {
      // Samme points-reference: ellers lukker dataeffekten boksen, og testen beviser intet.
      const punkter = [SIKKER, SIKKER_DOED];
      const { udloes, gengiv } = await monter(punkter);
      act(() => udloes('click', 'kort-steder', klik(SIKKER)));
      expect(screen.getByRole('dialog')).toBeTruthy();
      gengiv(punkter, { ekstra: { filtreAabne: true } });
      expect(screen.queryByRole('dialog')).toBeNull();
    });

    it('forklaringen ligger under filtrene, og filtrene under stedboksen', async () => {
      await monter([LAANT], { ekstra: { filtre: <button>F</button> } });
      const z = (id: string) => Number(screen.getByTestId(id).style.zIndex);
      expect(z('kort-forklaring')).toBeLessThan(z('kort-filtre'));
      expect(z('kort-filtre')).toBeLessThan(4); // stedboksens zIndex
    });

    it('tomt kort: ingen fejl og tomTekst vises inde på kortet', async () => {
      await monter([], { ekstra: { tomTekst: 'Ingen steder med de valgte lag.' } });
      expect(screen.getByTestId('kort-tom').textContent).toBe('Ingen steder med de valgte lag.');
    });

    it('med filtre flytter kartouchen ned til venstre og kompasset op til højre', async () => {
      await monter([SIKKER], { ekstra: { pynt: { kartouche: 'Slægtens Kort' }, filtre: <button>F</button> } });
      expect(document.querySelector('.kartouche')?.classList.contains('kartouche-under-filtre')).toBe(true);
      expect(screen.getByTestId('kompasrose').classList.contains('kompas-oppe')).toBe(true);
      cleanup();
      await monter([SIKKER], { ekstra: { pynt: { kartouche: 'Slægtens Kort' } } });
      expect(document.querySelector('.kartouche')?.classList.contains('kartouche-under-filtre')).toBe(false);
      expect(screen.getByTestId('kompasrose').classList.contains('kompas-oppe')).toBe(false);
    });
  });

  describe('fuld skærm', () => {
    type Fake = { sidste: { options?: { container?: HTMLElement } } | null };
    const fake = () => (maplibregl as unknown as { FullscreenControl: Fake }).FullscreenControl;

    it('fuldSkaerm tilføjer FullscreenControl med rammen som container', async () => {
      fake().sidste = null;
      const addControl = vi.spyOn(mapProto, 'addControl');
      await monter([SIKKER], { ekstra: { fuldSkaerm: true } });
      const container = fake().sidste?.options?.container;
      expect(container?.classList.contains('kort-ramme')).toBe(true);
      expect(addControl).toHaveBeenCalledWith(fake().sidste, 'top-right');
    });

    it('uden fuldSkaerm og i minikortet ingen FullscreenControl', async () => {
      fake().sidste = null;
      await monter([SIKKER]);
      expect(fake().sidste).toBeNull();
      cleanup();
      await monter([SIKKER], { mode: 'mini', ekstra: { fuldSkaerm: true } });
      expect(fake().sidste).toBeNull();
    });

    it('boksen lukker, når kortet skifter størrelse', async () => {
      const { udloes, udloesKort } = await monter([SIKKER, SIKKER_DOED]);
      act(() => udloes('click', 'kort-steder', klik(SIKKER)));
      expect(screen.getByRole('dialog')).toBeTruthy();
      act(() => udloesKort('resize'));
      expect(screen.queryByRole('dialog')).toBeNull();
    });
  });

  describe('skygge under usikre punkter (#627)', () => {
    const SKYGGE_LAANT: GeoPoint = { ...LAANT, skyggeM: 2000 };

    for (const mode of ['explorer', 'mini'] as const) {
      it(`kilden kort-skygger er uklynget og laget kommer først (${mode})`, async () => {
        const { kilder, lag } = await monter([SKYGGE_LAANT], { mode });
        expect(kilder.find((k) => k.id === 'kort-skygger')?.spec).toMatchObject({ type: 'geojson', cluster: false });
        expect(lag[0].id).toBe('kort-skygger');
        expect(lag.findIndex((l) => l.id === 'kort-skygger')).toBeLessThan(lag.findIndex((l) => l.id === 'kort-graa'));
      });
    }

    it('setData på kort-skygger får én feature pr. vist sted med skyggeM', async () => {
      const { data } = await monter([SKYGGE_LAANT, SIKKER]);
      const fc = data['kort-skygger'];
      expect(fc.features).toHaveLength(1);
      expect(fc.features[0].properties).toEqual({});
    });

    it('grå steder med skyggeM giver ingen skygge-feature', async () => {
      const { data } = await monter([SKYGGE_LAANT], { periode: { fra: 1700, til: 1750 } });
      expect(data['kort-graa'].features).toHaveLength(1);
      expect(data['kort-skygger'].features).toHaveLength(0);
    });

    it('forklaringen nævner skyggen, når et vist sted har skyggeM', async () => {
      await monter([SKYGGE_LAANT]);
      expect(screen.getByTestId('kort-forklaring').textContent)
        .toBe('Hult punkt = omtrentlig placering · skygge = et sted i området');
    });

    it('forklaringen vises også, når et sikkert område kun har skygge (intet hult segl)', async () => {
      await monter([{ ...SIKKER, skyggeM: 2000 }]);
      expect(screen.getByTestId('kort-forklaring').textContent)
        .toBe('Hult punkt = omtrentlig placering · skygge = et sted i området');
      cleanup();
      await monter([{ ...SIKKER, skyggeM: 2000 }], { mode: 'mini' });
      expect(screen.queryByTestId('kort-forklaring')).toBeNull();
    });

    it('forklaringen er den gamle, når kun grå steder har skyggeM', async () => {
      await monter([SKYGGE_LAANT], { periode: { fra: 1700, til: 1750 } });
      expect(screen.getByTestId('kort-forklaring').textContent).toBe('Hult punkt = omtrentlig placering');
    });
  });
});

describe('det fælles kort', () => {
  const landsdel = { id: 'fyn', navn: 'Fyn', udland: false, lat: 55.3, lon: 10.4, antal: 2 };
  const faelles = { faelles: true, overblik: { kunGodser: true, valgt: null, steder: null, landsdele: [landsdel] }, vaaben: [{ slug: 'ask', navn: 'Ask', url: null }],
    stedSlaegter: new Map([[stedsnoegle(SIKKER), ['ask']]]) };
  const GODS: GeoPoint = { ...SIKKER, placeId: 'p9', kind: 'estate', personId: null, estateId: 'g1', lat: 55.2, lon: 10.5 };

  it('tal pr. landsdel, kun godser på mellemafstand og slægtens plads på stedet', async () => {
    const { data } = await monter([SIKKER, GODS], { ekstra: faelles });
    expect(data['kort-mellem'].features.map((f) => f.properties.noegle)).toEqual([stedsnoegle(GODS)]);
    expect(data['kort-steder'].features.map((f) => f.properties.v0)).toEqual(expect.arrayContaining([true, undefined]));
  });

  it('et sted med sit eget mærke tæller ikke også med i klyngerne', async () => {
    const loeftede = [{ noegle: stedsnoegle(GODS), navn: GODS.navn, lat: GODS.lat, lon: GODS.lon, omtrentlig: false, vaaben: [] }];
    const { data } = await monter([SIKKER, GODS], { ekstra: { ...faelles, loeftede } });
    expect(data['kort-steder'].features.map((f) => f.properties.noegle)).toEqual([stedsnoegle(SIKKER)]);
    expect(data['kort-mellem'].features).toEqual([]);
  });

  it('på hele fladen får panelet stedet i stedet for en boks, og kortet har egne zoomknapper', async () => {
    const onSted = vi.fn();
    const { udloes } = await monter([GODS], { ekstra: { ...faelles, hele: { bundHoejde: 0, valgt: null, onSted } } });
    act(() => udloes('click', 'kort-steder', { features: [{ properties: { noegle: stedsnoegle(GODS) }, geometry: { type: 'Point', coordinates: [GODS.lon, GODS.lat] } }] }));
    expect(onSted).toHaveBeenCalledWith(expect.objectContaining({ navn: GODS.navn }));
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.getByRole('button', { name: 'Vis det hele' })).toBeTruthy();
  });

  it('andre kort får hverken landsdele eller våben', async () => {
    const { lag } = await monter([SIKKER]);
    expect(lag.filter((l) => /landsdel|mellem|vaaben/.test(l.id))).toEqual([]);
  });
});
