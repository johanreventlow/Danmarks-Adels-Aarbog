import { CARD_H, STEPY, fokusMidte, lodretLuft } from '../generationerGeometri';

describe('generationerGeometri', () => {
  it('fokusMidte følger reglen max(0,5h, min(0,6h, h-190))', () => {
    expect(fokusMidte(360)).toBeCloseTo(180);
    expect(fokusMidte(414)).toBeCloseTo(224);
    expect(fokusMidte(492)).toBeCloseTo(295.2);
    expect(fokusMidte(820)).toBeCloseTo(492);
  });

  it.each([360, 414, 480, 492, 820])('luften summer til højden (h=%i)', (h) => {
    const { top, bund } = lodretLuft(h);
    expect(top + STEPY + bund).toBeCloseTo(h);
  });

  it.each([360, 480, 820])('kortmidten ved første og sidste snap er fokusMidte (h=%i)', (h) => {
    const { top, bund } = lodretLuft(h);
    const n = 4;
    const indhold = top + n * STEPY + bund;
    const maxRul = indhold - h;
    expect(maxRul).toBeCloseTo((n - 1) * STEPY);
    // kortets midte i viewport = top + CARD_H/2 - rulleforskydning
    expect(top + CARD_H / 2).toBeCloseTo(fokusMidte(h));
    expect(top + (n - 1) * STEPY + CARD_H / 2 - (n - 1) * STEPY).toBeCloseTo(fokusMidte(h));
  });
});
