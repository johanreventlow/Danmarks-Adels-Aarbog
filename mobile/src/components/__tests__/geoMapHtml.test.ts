import { geoMapHtml, KORT_FORKLARING_SKYGGE, KORT_KLAR, KORT_ORIGIN, skalAabnesEksternt } from '../geoMapHtml';
import { MINI_MAX_ZOOM } from '@daa/map-style';
import { Colors } from '../../theme/tokens';
import type { GeoPoint } from '../../data/types';

const punkt = (navn: string, omtrentlig?: boolean, skyggeM: number | null = null): GeoPoint =>
  ({ id: 'p1', kind: 'fødsel', personId: 'p1', navn, lat: 55.5, lon: 10.5, aar: [], aarUfuldstaendig: false, skyggeM, ...(omtrentlig === undefined ? {} : { omtrentlig }) }) as unknown as GeoPoint;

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
    type KildeSpec = { cluster?: boolean; clusterProperties?: unknown; attribution?: string; data?: { features: { properties: Record<string, unknown> }[] } };
    function koer(
      mode: 'mini' | 'explorer', noegle: string | undefined, points: GeoPoint[] = [punkt('A')],
      opts?: Parameters<typeof geoMapHtml>[3], fejl?: { sourceId?: string; tile?: object },
    ) {
      const html = geoMapHtml(points, mode, noegle, opts);
      const scripts = [...html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/g)]
        .filter((m) => !/src=/.test(m[0]))
        .map((m) => m[1]);
      expect(scripts).toHaveLength(1);
      const lag: Lag[] = [];
      const kilder: string[] = [];
      const kildeSpecs: KildeSpec[] = [];
      const kontroller: unknown[] = [];
      const handlerListe: Record<string, ((e?: { id: string }) => void)[]> = {};
      const klik: Record<string, (e: unknown) => void> = {};
      const handlers = new Proxy({} as Record<string, (e?: { id: string }) => void>, {
        get: (_, ev: string) => (e?: { id: string }) => (handlerListe[ev] ?? []).forEach((h) => h(e)),
      });
      const beskeder: string[] = [];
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
          if (typeof a === 'function') (handlerListe[ev] ??= []).push(a as () => void);
          else if (ev === 'click') klik[a as string] = b as (e: unknown) => void;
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
      const win = { ReactNativeWebView: { postMessage: (m: string) => { beskeder.push(m); } } };
      const krop = new Function('maplibregl', 'Image', 'window', scripts[0]);
      expect(() => krop(maplibregl, StubImage, win)).not.toThrow();
      if (fejl) handlers.error(fejl as never);
      expect(() => handlers.load()).not.toThrow();
      return { lag, kilder, kildeSpecs, kontroller, fitBoundsKald, fitBoundsMaxZoom, handlers, billeder, addImage, klik, beskeder };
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

    it('mini: segl uden tal og uden klynger', () => {
      const html = geoMapHtml([punkt('A')], 'mini', 'k');
      expect(html).toContain('segl-');
      expect(html).toContain('styleimagemissing');
      const { kildeSpecs, lag } = koer('mini', undefined, [punkt('A'), { ...punkt('B'), lat: 56 }]);
      expect(kildeSpecs[0].cluster).toBe(false);
      expect(html).not.toContain('cluster: true');
      expect(kildeSpecs[0].data?.features.map((f) => f.properties.visTal)).toEqual([false, false]);
      expect(lag.map((l) => l.id)).not.toContain('kort-klynger');
    });

    it('explorer: klynger med sum og tal', () => {
      const { kildeSpecs, lag } = koer('explorer', 'k', [punkt('A')]);
      expect(kildeSpecs[0].cluster).toBe(true);
      expect(kildeSpecs[0].clusterProperties).toEqual({ sum: ['+', ['get', 'antal']] });
      expect(lag.map((l) => l.id)).toContain('kort-klynger');
      expect(kildeSpecs[0].data?.features.every((f) => f.properties.visTal === true)).toBe(true);
    });

    it('tryk sender det oprindelige GeoPoint med sin placeId', () => {
      const orig = { ...punkt('Testrup', true), placeId: '10', personId: 'p1' } as unknown as GeoPoint;
      const andet = { ...orig, placeId: '11' } as GeoPoint;
      const { klik, beskeder, kildeSpecs } = koer('mini', undefined, [orig, andet]);
      expect(kildeSpecs[0].data?.features).toHaveLength(1);
      klik['kort-steder']({ features: [{ properties: kildeSpecs[0].data!.features[0].properties }] });
      expect(beskeder.map((b) => JSON.parse(b))).toEqual([KORT_KLAR, orig]); // klar først, så GeoMap ved, at kortet kom frem
    });

    it('melder sig ikke klar, når baggrundskortets kilde ikke kunne hentes; en enkelt flise tæller ikke (R39-44)', () => {
      expect(koer('mini', 'k', undefined, undefined, { sourceId: 'protomaps' }).beskeder).toEqual([]);
      expect(koer('mini', 'k', undefined, undefined, { sourceId: 'protomaps', tile: {} }).beskeder).toEqual([JSON.stringify(KORT_KLAR)]);
    });

    it('0 punkter giver gyldig HTML uden fitBounds', () => {
      const html = geoMapHtml([], 'mini', 'k');
      expect(html).toContain('<script>');
      const { fitBoundsKald, kildeSpecs } = koer('mini', 'k', []);
      expect(fitBoundsKald).toBe(0);
      expect(kildeSpecs[0].data?.features).toEqual([]);
    });

    it('1 punkt giver én feature', () => {
      expect(koer('explorer', 'k').kildeSpecs[0].data?.features).toHaveLength(1);
    });

    it('to punkter fra to udgaver på samme sted giver én feature', () => {
      const a = { ...punkt('A'), personId: 'p1' } as unknown as GeoPoint;
      const b = { ...a, placeId: '99', navn: 'A (anden udgave)' } as GeoPoint;
      expect(koer('mini', undefined, [a, b]).kildeSpecs[0].data?.features).toHaveLength(1);
    });

    it('kort spor 2: punkterne har ingen kildelinje (Wikidata nævnes ikke, PE 4/12)', () => {
      const { kildeSpecs } = koer('mini', undefined);
      expect(kildeSpecs[0].attribution).toBeUndefined();
    });

    it('kort-skygger: kilde og lag står før kort-steder, og SKYGGER har én feature for et lånt punkt', () => {
      const html = geoMapHtml([punkt('A', true, 1000), punkt('B')], 'mini', 'k');
      expect(html).toContain('kort-skygger');
      const skyggeLagPos = html.indexOf('map.addLayer({"id":"kort-skygger"');
      expect(skyggeLagPos).toBeGreaterThan(-1);
      expect(skyggeLagPos).toBeLessThan(html.indexOf("id: 'kort-steder', type: 'symbol'"));
      const { kildeSpecs, lag } = koer('mini', undefined, [{ ...punkt('A', true, 1000) }, { ...punkt('B'), lat: 56 }]);
      expect(lag[0].id).toBe('kort-skygger');
      const skygger = kildeSpecs[1].data!.features as unknown as { geometry: { coordinates: number[] }; properties: Record<string, never> }[];
      expect(skygger).toHaveLength(1);
      expect(skygger[0].geometry.coordinates).toEqual([10.5, 55.5]);
      expect(skygger[0].properties).toEqual({});
    });

    it('kort-skygger: sikkert punkt giver ingen skygge-features', () => {
      expect(koer('explorer', 'k', [punkt('A')]).kildeSpecs[1].data?.features).toEqual([]);
    });

    it('forklaring: skygge-tekst kun når et vist sted har skygge (explorer), ellers den gamle, mini ingen', () => {
      const med = geoMapHtml([punkt('A', true, 1000)], 'explorer', 'k');
      expect(med).toContain(`<div id="forklaring">${KORT_FORKLARING_SKYGGE}</div>`);
      const uden = geoMapHtml([punkt('A', true)], 'explorer', 'k');
      expect(uden).toContain('<div id="forklaring">Hult punkt = omtrentlig placering</div>');
      expect(uden).not.toContain('skygge =');
      expect(geoMapHtml([punkt('A', true, 1000)], 'mini', 'k')).not.toContain('id="forklaring">');
    });

    it('forklaring: også når et sikkert område kun har skygge (intet hult punkt)', () => {
      expect(geoMapHtml([punkt('A', false, 2000)], 'explorer', 'k'))
        .toContain(`<div id="forklaring">${KORT_FORKLARING_SKYGGE}</div>`);
      expect(geoMapHtml([punkt('A', false)], 'explorer', 'k')).not.toContain('id="forklaring">');
    });

    it.each([
      ['mini', undefined],
      ['mini', 'k'],
      ['explorer', undefined],
      ['explorer', 'k'],
    ] as const)('%s, nøgle=%s: kører uden fejl og tilføjer segllagene', (mode, noegle) => {
      const { lag, kilder, kontroller, fitBoundsKald, fitBoundsMaxZoom } = koer(mode, noegle);
      expect(fitBoundsMaxZoom).toBe(mode === 'mini' ? MINI_MAX_ZOOM : 15);
      expect(kilder).toEqual(['kort-steder', 'kort-skygger']);
      const minitegn = ['foedsel', 'vielse', 'doed', 'begravelse', 'gods'].map((l) => 'kort-minitegn-' + l);
      expect(lag.map((l) => l.id)).toEqual(['kort-skygger', ...(mode === 'explorer' ? ['kort-klynger'] : []), 'kort-steder', ...minitegn]);
      expect(lag.find((l) => l.id === 'kort-steder')?.layout?.['text-font']).toEqual(['eb_garamond_regular']);
      expect(kontroller).toHaveLength(mode === 'explorer' ? 1 : 0);
      expect(fitBoundsKald).toBe(1);
    });

    // Livsrejse-fuldskærm (spec 2026-12-20): valgfrit tilpasningsloft og tal-valg; uden opts er explorer uændret.
    const tekstPaa = (lag: Lag[], id: string) => lag.find((l) => l.id === id)?.layout?.['text-field'];
    const visTalPaaSteder = (kildeSpecs: KildeSpec[]) => kildeSpecs[0].data?.features.map((f) => f.properties.visTal);

    it('explorer uden opts: loft 15, tal på steder og klyngesum', () => {
      const { fitBoundsMaxZoom, kildeSpecs, lag } = koer('explorer', 'k');
      expect(fitBoundsMaxZoom).toBe(15);
      expect(visTalPaaSteder(kildeSpecs)).toEqual([true]);
      expect(tekstPaa(lag, 'kort-klynger')).toEqual(['to-string', ['get', 'sum']]);
    });

    it('explorer med tilpasMaxZoom 8: fitBounds får 8', () => {
      expect(koer('explorer', 'k', undefined, { tilpasMaxZoom: 8 }).fitBoundsMaxZoom).toBe(8);
    });

    it('explorer med visTal false: ingen tal på steder og tom klyngetekst', () => {
      const { kildeSpecs, lag } = koer('explorer', 'k', undefined, { visTal: false });
      expect(visTalPaaSteder(kildeSpecs)).toEqual([false]);
      expect(tekstPaa(lag, 'kort-klynger')).toBe('');
    });

    it('mini med visTal true: stadig ingen tal', () => {
      expect(visTalPaaSteder(koer('mini', 'k', undefined, { visTal: true }).kildeSpecs)).toEqual([false]);
    });
  });
});
