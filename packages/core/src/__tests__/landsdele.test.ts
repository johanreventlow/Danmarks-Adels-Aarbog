import { describe, expect, it } from 'vitest';
import { landsdelAf, LANDSDELE, stederPrLandsdel } from '../landsdele';

// Byer på begge sider af de grænser, reglen er tegnet efter.
const BYER: [string, number, number, string | null][] = [
  ['Aalborg', 57.05, 9.92, 'nordjylland'], ['Nykøbing Mors', 56.79, 8.86, 'nordjylland'], ['Hobro', 56.64, 9.79, 'nordjylland'], ['Læsø', 57.27, 11.0, 'nordjylland'],
  ['Viborg', 56.45, 9.4, 'vestjylland'], ['Skive', 56.57, 9.03, 'vestjylland'], ['Ribe', 55.33, 8.77, 'vestjylland'],
  ['Aarhus', 56.16, 10.2, 'oestjylland'], ['Randers', 56.46, 10.04, 'oestjylland'], ['Fredericia', 55.566, 9.752, 'oestjylland'], ['Kolding', 55.49, 9.47, 'oestjylland'],
  ['Samsø', 55.85, 10.6, 'oestjylland'], ['Anholt', 56.7, 11.55, 'oestjylland'],
  ['Haderslev', 55.25, 9.49, 'soenderjylland'], ['Tønder', 54.94, 8.87, 'soenderjylland'], ['Padborg', 54.825, 9.36, 'soenderjylland'], ['Nordborg', 55.06, 9.74, 'soenderjylland'],
  ['Kegnæs', 54.86, 9.9, 'soenderjylland'],
  ['Odense', 55.4, 10.39, 'fyn'], ['Middelfart', 55.506, 9.73, 'fyn'], ['Strib', 55.54, 9.77, 'fyn'], ['Assens', 55.27, 9.9, 'fyn'], ['Bagenkop', 54.75, 10.67, 'fyn'],
  ['Lohals', 55.13, 10.91, 'fyn'], ['Marstal', 54.85, 10.52, 'fyn'],
  ['Korsør', 55.33, 11.14, 'sjaelland'], ['Kalundborg', 55.68, 11.09, 'sjaelland'], ['Roskilde', 55.64, 12.08, 'sjaelland'], ['Vordingborg', 55.008, 11.91, 'sjaelland'],
  ['Stege', 54.985, 12.28, 'sjaelland'], ['Nykøbing Sjælland', 55.92, 11.67, 'sjaelland'],
  ['København', 55.68, 12.57, 'nordsjaelland'], ['Helsingør', 56.03, 12.61, 'nordsjaelland'], ['Dragør', 55.59, 12.67, 'nordsjaelland'],
  ['Nakskov', 54.83, 11.13, 'lolland-falster'], ['Gedser', 54.57, 11.93, 'lolland-falster'], ['Stubbekøbing', 54.89, 12.04, 'lolland-falster'],
  ['Rønne', 55.1, 14.7, 'bornholm'],
  ['Flensborg', 54.78, 9.44, 'slesvig-holsten'], ['Kiel', 54.32, 10.13, 'slesvig-holsten'], ['Lübeck', 53.87, 10.69, 'slesvig-holsten'], ['Femern', 54.45, 11.2, 'slesvig-holsten'],
  ['Helsingborg', 56.05, 12.694, 'skaane'], ['Malmø', 55.6, 13.0, 'skaane'], ['Lund', 55.7, 13.19, 'skaane'],
  ['Stade', 53.6, 9.48, null], ['Göteborg', 57.7, 11.97, null], ['Oslo', 59.91, 10.75, null], ['Rostock', 54.09, 12.13, null], ['Paris', 48.86, 2.35, null],
];

describe('landsdele', () => {
  it.each(BYER)('%s', (_by, lat, lon, id) => expect(landsdelAf({ lat, lon })?.id ?? null).toBe(id));
  it('tallets plads ligger i sin egen landsdel', () => {
    for (const l of LANDSDELE) expect(landsdelAf(l)?.id).toBe(l.id);
  });
  it('fordeler stederne i fast orden uden tomme landsdele og uden at miste nogen', () => {
    const [oslo, odense, aalborg, faaborg] = [{ lat: 59.9, lon: 10.7 }, { lat: 55.4, lon: 10.39 }, { lat: 57.05, lon: 9.92 }, { lat: 55.1, lon: 10.24 }];
    const { landsdele, oevrige } = stederPrLandsdel([oslo, odense, aalborg, faaborg]);
    expect(landsdele.map((g) => [g.landsdel.id, g.steder])).toEqual([['nordjylland', [aalborg]], ['fyn', [odense, faaborg]]]);
    expect(oevrige).toEqual([oslo]);
  });
});
