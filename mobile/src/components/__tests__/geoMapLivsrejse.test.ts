// »Livsrejse«-kortet på personsiden må ikke starte tættere på end landsdelsniveau (projektejeren 20/12), så man
// kan se, hvor i landet stederne ligger — også når der kun er ét punkt. Kanttilfældene er opdigtede tvillinger af
// virkelige poster (se livsrejseKortFixtures.ts).
import { MINI_MAX_ZOOM } from '@daa/map-style';
import { geoMapHtml } from '../geoMapHtml';
import { LIVSREJSE_KANTTILFAELDE } from '../../../../packages/core/src/__tests__/livsrejseKortFixtures';
import type { GeoPoint } from '../../data/types';

const LANDSDEL_ZOOM = 7;

describe('Livsrejse-kortets startudsnit', () => {
  for (const [navn, t] of Object.entries(LIVSREJSE_KANTTILFAELDE)) {
    it(`minikort, ${navn}: starter højst på landsdelsniveau`, () => {
      const html = geoMapHtml(t.points as GeoPoint[], 'mini', 'k');
      expect(html).toContain(`maxZoom: ${LANDSDEL_ZOOM},`);
    });
  }

  for (const [navn, t] of Object.entries(LIVSREJSE_KANTTILFAELDE)) {
    it(`fuldskærm, ${navn}: åbner højst på landsdelsniveau`, () => {
      const html = geoMapHtml(t.points as GeoPoint[], 'explorer', 'k', { tilpasMaxZoom: MINI_MAX_ZOOM, visTal: false });
      expect(html).toContain(`maxZoom: ${LANDSDEL_ZOOM},`);
    });
  }
});
