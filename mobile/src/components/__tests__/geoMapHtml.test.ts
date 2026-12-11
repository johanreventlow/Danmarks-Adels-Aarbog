import { geoMapHtml, KORT_ORIGIN, skalAabnesEksternt } from '../geoMapHtml';
import { Colors } from '../../theme/tokens';
import type { GeoPoint } from '../../data/types';

const punkt = (navn: string, omtrentlig?: boolean): GeoPoint =>
  ({ id: 'p1', navn, lat: 55.5, lon: 10.5, aar: [], aarUfuldstaendig: false, ...(omtrentlig === undefined ? {} : { omtrentlig }) }) as unknown as GeoPoint;

describe('skalAabnesEksternt', () => {
  it('lader den første indlæsning være (about:blank, data:, kortets egen origin)', () => {
    expect(skalAabnesEksternt('about:blank')).toBe(false);
    expect(skalAabnesEksternt('data:text/html,x')).toBe(false);
    expect(skalAabnesEksternt(KORT_ORIGIN + '/')).toBe(false);
  });
  it('sender kildeangivelsens http(s)-links ud af kortet', () => {
    expect(skalAabnesEksternt('https://www.openstreetmap.org/copyright')).toBe(true);
    expect(skalAabnesEksternt('http://protomaps.com')).toBe(true);
  });
  it('lader et domæne, der blot starter som kortets origin, gå ud', () => {
    expect(skalAabnesEksternt(KORT_ORIGIN + '.evil.example/')).toBe(true);
  });
});

describe('geoMapHtml', () => {
  it('kort spor 2: fast forklaring af hule punkter kun med et omtrentligt punkt, og ikke i minikortet', () => {
    expect(geoMapHtml([punkt('A', true), punkt('B')], 'explorer', 'k')).toContain('<div id="forklaring">Hult punkt = omtrentlig placering</div>');
    expect(geoMapHtml([punkt('B', false), punkt('C')], 'explorer', 'k')).not.toContain('id="forklaring">');
    expect(geoMapHtml([punkt('A', true)], 'mini', 'k')).not.toContain('id="forklaring">');
  });

  it('bruger ikke demotiles', () => {
    expect(geoMapHtml([punkt('A')], 'explorer')).not.toContain('demotiles.maplibre.org');
  });

  it('har ingen rå Colors.-referencer i den indlejrede JS (punktfejlen)', () => {
    expect(geoMapHtml([punkt('A')], 'explorer', 'k')).not.toMatch(/Colors\./);
  });

  it('med nøgle: Protomaps-kilde og glyph-URL', () => {
    const html = geoMapHtml([punkt('A')], 'explorer', 'k');
    expect(html).toContain('api.protomaps.com/tiles/v4.json?key=k');
    expect(html).toContain(KORT_ORIGIN + '/kortfiler/glyphs-v1/{fontstack}/{range}.pbf');
  });

  it('mini: kompakt attribution, ikke slået fra', () => {
    const html = geoMapHtml([punkt('A')], 'mini', 'k');
    expect(html).toContain('attributionControl:{compact:true}');
    expect(html).not.toContain('attributionControl: false');
  });

  it('explorer: kildeangivelsen er ikke kompakt (klapper ikke sammen)', () => {
    const html = geoMapHtml([punkt('A')], 'explorer', 'k');
    expect(html).toContain('attributionControl:{compact:false}');
  });

  it('klyngetallet bruger DAA-skriften', () => {
    expect(geoMapHtml([punkt('A')], 'explorer', 'k')).toContain('eb_garamond_regular');
  });

  it('escaper </script> i punkter og stil', () => {
    const html = geoMapHtml([punkt('</script><script>x')], 'explorer', 'k</script><script>y');
    expect(html).not.toContain('</script><script>x');
    expect(html).not.toContain('</script><script>y');
  });

  describe('det indlejrede script køres mod en maplibre-stub', () => {
    type Lag = { id: string; layout?: Record<string, unknown>; paint?: Record<string, unknown> };
    type KildeSpec = { cluster?: boolean; attribution?: string; data?: { features: { properties: Record<string, unknown> }[] } };
    function koer(mode: 'mini' | 'explorer', noegle: string | undefined, points: GeoPoint[] = [punkt('A')]) {
      const html = geoMapHtml(points, mode, noegle);
      const scripts = [...html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/g)]
        .filter((m) => !/src=/.test(m[0]))
        .map((m) => m[1]);
      expect(scripts).toHaveLength(1);
      const lag: Lag[] = [];
      const kilder: string[] = [];
      const kildeSpecs: KildeSpec[] = [];
      const kontroller: unknown[] = [];
      const handlers: Record<string, (e?: { id: string }) => void> = {};
      const billeder: StubImage[] = [];
      const addImage = jest.fn();
      let fitBoundsKald = 0;
      let fitBoundsMaxZoom: unknown;
      const deaktiverbar = { disable: () => {} };
      class StubMap {
        scrollZoom = deaktiverbar;
        dragPan = deaktiverbar;
        dragRotate = deaktiverbar;
        doubleClickZoom = deaktiverbar;
        touchZoomRotate = deaktiverbar;
        constructor(public opts: unknown) {}
        on(ev: string, a: unknown, b?: unknown) {
          if (typeof a === 'function') handlers[ev] = a as () => void;
          else void b;
        }
        addSource(id: string, spec: KildeSpec) { kilder.push(id); kildeSpecs.push(spec); }
        addLayer(l: Lag) { lag.push(l); }
        addControl(c: unknown) { kontroller.push(c); }
        fitBounds(_b: unknown, o: { maxZoom?: number }) { fitBoundsKald += 1; fitBoundsMaxZoom = o.maxZoom; }
        hasImage(id: string) { return addImage.mock.calls.some(([navn]) => navn === id); }
        addImage = addImage;
        getSource() { return {}; }
        easeTo() {}
      }
      const maplibregl = {
        Map: StubMap,
        NavigationControl: class {},
        AttributionControl: class {},
      };
      class StubImage {
        onload?: () => void;
        onerror?: () => void;
        src = '';
        constructor() { billeder.push(this); }
      }
      const win = { ReactNativeWebView: { postMessage: () => {} } };
      const krop = new Function('maplibregl', 'Image', 'window', scripts[0]);
      expect(() => krop(maplibregl, StubImage, win)).not.toThrow();
      expect(() => handlers.load()).not.toThrow();
      return { lag, kilder, kildeSpecs, kontroller, fitBoundsKald, fitBoundsMaxZoom, handlers, billeder, addImage };
    }

    it('slår alle seks træmønstre op og indlæser højst ét billede pr. navn', () => {
      const { handlers, billeder, addImage } = koer('explorer', 'k');
      const navne = ['traer-z8', 'traer-z9', 'traer-z10', 'traer-z11', 'traer-z12', 'traer-z13'];
      for (const id of [...navne, ...navne, 'andet', 'constructor']) handlers.styleimagemissing({ id });
      expect(billeder).toHaveLength(6);
      billeder.forEach((billede) => billede.onload!());
      expect(addImage.mock.calls).toEqual(navne.map((navn, i) => [
        navn, billeder[i], { pixelRatio: 128 / [16, 21, 27, 35, 46, 59][i] },
      ]));
      for (const id of navne) handlers.styleimagemissing({ id });
      expect(billeder).toHaveLength(6);
    });

    it('kort spor 2: usikre punkter er hule (paint læser omtrentlig)', () => {
      const { lag } = koer('explorer', 'k', [punkt('A', true)]);
      const p = lag.find((l) => l.id === 'unclustered-point');
      expect(p?.paint?.['circle-color']).toEqual(['case', ['get', 'omtrentlig'], 'rgba(0,0,0,0)', Colors.bordeaux]);
      expect(p?.paint?.['circle-stroke-color']).toEqual(['case', ['get', 'omtrentlig'], Colors.bordeaux, Colors.surfaceGround]);
    });

    it('kort spor 2: punkternes egenskaber bærer omtrentlig som boolean (også uden feltet)', () => {
      const { kildeSpecs } = koer('explorer', 'k', [punkt('A', true), punkt('B', false), punkt('C')]);
      expect(kildeSpecs[0].data?.features.map((f) => f.properties.omtrentlig)).toEqual([true, false, false]);
    });

    it('livsrejsen har trykbare punkter, også når begivenheder deler et lånt koordinat', () => {
      const kirke = { ...punkt('Testrup Kirke', true), placeId: '10', laantFra: 'Testrup Sogn' };
      const punkter = [{ ...kirke, detalje: 'koret' }, { ...kirke, detalje: 'Gravkapellet' }, kirke];
      const { kildeSpecs } = koer('mini', undefined, punkter);
      expect(kildeSpecs[0].cluster).toBe(false);
      expect(kildeSpecs[0].data?.features.map(({ properties }) => JSON.parse(String(properties.pointJson)))).toEqual(punkter);
    });

    it('kort spor 2: punkterne har ingen kildelinje (Wikidata nævnes ikke, PE 4/12)', () => {
      const { kildeSpecs } = koer('mini', undefined);
      expect(kildeSpecs[0].attribution).toBeUndefined();
    });

    it.each([
      ['mini', undefined],
      ['mini', 'k'],
      ['explorer', undefined],
      ['explorer', 'k'],
    ] as const)('%s, nøgle=%s: kører uden fejl og tilføjer punktlagene', (mode, noegle) => {
      const { lag, kilder, kontroller, fitBoundsKald, fitBoundsMaxZoom } = koer(mode, noegle);
      expect(fitBoundsMaxZoom).toBe(mode === 'mini' ? 10.5 : 15);
      expect(kilder).toEqual(['geo-points']);
      expect(lag.map((l) => l.id)).toEqual(['clusters', 'cluster-count', 'unclustered-point']);
      expect(lag[1].layout?.['text-font']).toEqual(['eb_garamond_regular']);
      expect(lag[1].layout?.['text-size']).toBe(11);
      expect(kontroller).toHaveLength(mode === 'explorer' ? 1 : 0);
      expect(fitBoundsKald).toBe(1);
    });
  });
});
