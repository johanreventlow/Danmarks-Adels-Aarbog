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
