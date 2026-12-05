import { visVejValg } from '../visVej';

const sted = { lat: 55.12345, lon: 10.5, navn: 'Engly' };

it('tilbyder Apple Maps og Google Maps med koordinater på iOS', () => {
  expect(visVejValg(sted, 'ios')).toEqual([
    { etiket: 'Apple Maps', url: 'https://maps.apple.com/?daddr=55.12345,10.5' },
    { etiket: 'Google Maps', url: 'https://www.google.com/maps/dir/?api=1&destination=55.12345,10.5' },
  ]);
});

it('tilbyder én geo-henvisning med navn på Android', () => {
  expect(visVejValg(sted, 'android')).toEqual([
    { etiket: 'Kortapp', url: 'geo:55.12345,10.5?q=55.12345,10.5(Engly)' },
  ]);
});

it('URL-koder navn med mellemrum, parenteser, æ og & og bruger punktum i koordinaterne', () => {
  const stedMedTegn = { ...sted, lon: -10.5, navn: 'Engly (sæde) & Åly' };
  expect(visVejValg(stedMedTegn, 'android')).toEqual([
    { etiket: 'Kortapp', url: 'geo:55.12345,-10.5?q=55.12345,-10.5(Engly%20%28s%C3%A6de%29%20%26%20%C3%85ly)' },
  ]);
});
