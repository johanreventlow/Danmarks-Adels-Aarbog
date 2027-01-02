import { kodTilKort, laesFraKort } from '../kort/daaKortProtokol';

describe('laesFraKort', () => {
  it.each([
    { t: 'klar' },
    { t: 'stedTryk', noegle: '55.50000,10.50000' },
    { t: 'klyngeTryk', noegler: ['a', 'b'] },
    { t: 'udsnit', bbox: [179, 54, 185, 57], center: [182, 55], zoom: 0, bruger: true },
  ])('accepterer $t', (besked) => {
    expect(laesFraKort(JSON.stringify(besked))).toEqual(besked);
  });

  it.each([
    '{',
    'null',
    '[]',
    '{"t":"ukendt"}',
    '{"t":"stedTryk"}',
    '{"t":"stedTryk","noegle":12}',
    '{"t":"klyngeTryk","noegler":["a",3]}',
    '{"t":"klyngeTryk","noegler":"a"}',
    '{"t":"udsnit","bbox":[8,54,15,57],"center":[10,55],"zoom":1e999,"bruger":false}',
    '{"t":"udsnit","bbox":[8,54,15],"center":[10,55],"zoom":6,"bruger":false}',
    '{"t":"udsnit","bbox":[8,54,15,57],"center":[10,"55"],"zoom":6,"bruger":false}',
    '{"t":"udsnit","bbox":[8,54,15,57],"center":[10,55],"zoom":6,"bruger":"true"}',
  ])('afviser %s', (data) => {
    expect(laesFraKort(data)).toBeNull();
  });
});

it('sender en komplet steder-besked som JSON', () => {
  expect(kodTilKort({ t: 'steder', v: 4, visTal: true, forklaring: false, skygger: [], skyggeForklaring: false, overblik: null, steder: [] }))
    .toBe('{"t":"steder","v":4,"visTal":true,"forklaring":false,"skygger":[],"skyggeForklaring":false,"overblik":null,"steder":[]}');
});

it('roundtripper skygger og skyggeForklaring som gyldig JSON', () => {
  const besked = {
    t: 'steder' as const, v: 5, visTal: true, forklaring: true,
    skygger: [{ lat: 55.5, lon: 10.5 }], skyggeForklaring: true, overblik: null, steder: [],
  };
  expect(JSON.parse(kodTilKort(besked))).toEqual(besked);
});
