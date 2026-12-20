// Holder kanttilfældene for »Livsrejse«-kortet ærlige: hvert tilfælde skal have den form, beskrivelsen lover,
// ellers prøver web- og mobiltestene, der bruger dem, noget andet end tilsigtet.
import { describe, expect, it } from 'vitest';
import { boundsOf } from '../geoSelectors';
import { samlKortSteder } from '../kortSteder';
import { LIVSREJSE_KANTTILFAELDE } from './livsrejseKortFixtures';

// Ét udsnit på landsdelsniveau dækker ca. 1,5 breddegrad; derover styrer punkternes spredning zoomen.
const LANDSDEL_GRAD = 1.5;

describe('livsrejsens kanttilfælde', () => {
  for (const [navn, t] of Object.entries(LIVSREJSE_KANTTILFAELDE)) {
    it(`${navn}: ${t.beskrivelse}`, () => {
      expect(samlKortSteder(t.points).steder).toHaveLength(t.forventetSteder);
      const b = boundsOf(t.points)!;
      const spaend = Math.max(b.maxLat - b.minLat, b.maxLon - b.minLon);
      expect(spaend > LANDSDEL_GRAD).toBe(t.bredtUdsnit);
    });
  }

  it('dækker de tilfælde opgaven kræver', () => {
    const alle = Object.values(LIVSREJSE_KANTTILFAELDE);
    expect(alle.some((t) => t.forventetSteder === 1)).toBe(true); // ét sted
    expect(alle.some((t) => t.points.some((p) => p.laantFra))).toBe(true); // lånt punkt
    expect(alle.some((t) => t.points.some((p) => p.omtrentlig))).toBe(true); // hult punkt
    expect(alle.some((t) => t.points.filter((p) => p.kind === 'vielse').length >= 2)).toBe(true); // flere vielser
    expect(Math.max(...alle.map((t) => t.personNavn.length))).toBeGreaterThanOrEqual(80); // meget langt navn
  });
});
