import { expect, it } from 'vitest';
import { validateStyleMin } from '@maplibre/maplibre-gl-style-spec';
import { standardKortStil, protomapsKilde, KORT_SKRIFTER, PAPIR } from '../index';

const glyphs = 'https://x/{fontstack}/{range}.pbf';

it('giver en gyldig detaljestil med bygninger, POI, småveje og bydelsnavne', () => {
  const stil = standardKortStil({ kilde: protomapsKilde('k'), glyphs });
  expect(validateStyleMin(stil)).toEqual([]);
  expect(stil.layers.map((lag) => lag.id)).toEqual(expect.arrayContaining([
    'buildings', 'pois', 'roads_minor', 'places_subplace',
  ]));
});

it('bruger kun egne skrifter og ingen ikoner', () => {
  const stil = standardKortStil({ kilde: protomapsKilde('k'), glyphs });
  const tilladte = Object.values(KORT_SKRIFTER).flat();
  const symboler = stil.layers.filter((lag) => lag.type === 'symbol');
  expect(symboler.length).toBeGreaterThan(0);
  expect(stil.sprite).toBeUndefined();
  for (const lag of symboler) {
    expect(lag.layout?.['icon-image']).toBeUndefined();
    JSON.parse(JSON.stringify(lag.layout), (key, value: unknown) => {
      if (key === 'text-font') {
        // Format-sektioner med egne skrifter ville tilsidesætte lagets skrifttype.
        expect(Array.isArray(value) && value.every((navn) => tilladte.includes(navn))).toBe(true);
      }
      return value;
    });
    expect(lag.layout?.['text-font']).toEqual(KORT_SKRIFTER.normal);
  }
});

it('viser kun papirfladen uden flisekilde', () => {
  const stil = standardKortStil({ kilde: null, glyphs });
  expect(stil.sources).toEqual({});
  expect(stil.layers).toEqual([{ id: 'papir', type: 'background', paint: { 'background-color': PAPIR } }]);
});

it('forstørrer tekst uden at flytte zoomudtrykket fra toppen', () => {
  const stil = standardKortStil({ kilde: protomapsKilde('k'), glyphs });
  const symboler = stil.layers.filter((lag) => lag.type === 'symbol');
  expect(symboler.find((lag) => lag.id === 'roads_labels_minor')?.layout?.['text-size']).toBeCloseTo(14.4);
  expect(symboler.find((lag) => lag.id === 'water_label_ocean')?.layout?.['text-size']).toEqual([
    'interpolate', ['linear'], ['zoom'], 3, 12, 10, 12 * 1.2,
  ]);
  expect(symboler.find((lag) => lag.id === 'places_locality')?.layout?.['text-size']).toMatchObject([
    'interpolate', ['linear'], ['zoom'], 2, ['*', expect.arrayContaining(['case']), 1.2],
    4, expect.any(Array), 6, expect.any(Array), 8, expect.any(Array), 10, expect.any(Array), 15, expect.any(Array),
  ]);
  for (const lag of symboler) {
    expect(lag.paint?.['text-halo-color']).toBe('#fff');
    expect(lag.paint?.['text-halo-width']).toBeGreaterThanOrEqual(1.5);
  }
  expect(validateStyleMin(stil)).toEqual([]);
});

it('viser bydelsnavne, kirker og herregårde ved zoom 12–13', () => {
  const stil = standardKortStil({ kilde: protomapsKilde('k'), glyphs });
  expect(stil.layers).toEqual(expect.arrayContaining([
    expect.objectContaining({ id: 'places_subplace', minzoom: 12 }),
    expect.objectContaining({ id: 'kirker_og_herregaarde', 'source-layer': 'pois', minzoom: 13 }),
  ]));
});

it('viser mørkere bygninger med omrids', () => {
  const stil = standardKortStil({ kilde: protomapsKilde('k'), glyphs });
  expect(stil.layers).toEqual(expect.arrayContaining([
    expect.objectContaining({ id: 'buildings', paint: { 'fill-color': '#b8b0a3', 'fill-opacity': 0.85 } }),
    expect.objectContaining({ id: 'bygning_omrids', type: 'line', 'source-layer': 'buildings' }),
  ]));
});

it('kirkenavne ligger under bynavnene, og bygningsomrids starter ved zoom 14', () => {
  const stil = standardKortStil({ kilde: protomapsKilde('k'), glyphs });
  const ids = stil.layers.map((lag) => lag.id);
  expect(ids.indexOf('kirker_og_herregaarde')).toBeGreaterThan(-1);
  expect(ids.indexOf('kirker_og_herregaarde')).toBeLessThan(ids.indexOf('places_subplace'));
  expect(stil.layers.find((lag) => lag.id === 'bygning_omrids')?.minzoom).toBe(14);
});
