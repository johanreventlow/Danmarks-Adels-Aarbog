import { geoMapHtml, KORT_ORIGIN } from '../geoMapHtml';
import type { GeoPoint } from '../../data/types';

const punkt = (navn: string): GeoPoint =>
  ({ id: 'p1', navn, lat: 55.5, lon: 10.5 }) as unknown as GeoPoint;

describe('geoMapHtml', () => {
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

  it('indlæser træmønstret ved styleimagemissing', () => {
    const html = geoMapHtml([punkt('A')], 'explorer', 'k');
    expect(html).toContain('styleimagemissing');
    expect(html).toContain('traer');
    expect(html).toContain('hasImage');
  });
});
