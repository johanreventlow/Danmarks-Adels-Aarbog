import { describe, expect, it } from 'vitest';
import { kortBoksPlacering } from '../kortBoksPlacering';

describe('kortBoksPlacering', () => {
  it('under seglet: top = y+20 og maxHoejde = resten af containeren minus 8', () => {
    expect(kortBoksPlacering(300, 100, 800, 600)).toEqual({ venstre: 170, top: 120, maxHoejde: 600 - 120 - 8 });
  });

  it('over seglet, når der ikke er plads nedenunder: bund-forankret og maxHoejde = y-20-8', () => {
    const p = kortBoksPlacering(300, 500, 800, 600);
    expect(p.top).toBeUndefined();
    expect(p.bund).toBe(600 - 500 + 20);
    expect(p.maxHoejde).toBe(500 - 20 - 8);
  });

  it('i en meget lille container er maxHoejde aldrig under 80', () => {
    expect(kortBoksPlacering(50, 40, 300, 100).maxHoejde).toBe(80);
    expect(kortBoksPlacering(50, 90, 300, 100).maxHoejde).toBe(80);
  });

  it('holdes inden for bredden', () => {
    expect(kortBoksPlacering(5, 100, 800, 600).venstre).toBe(8);
    expect(kortBoksPlacering(795, 100, 800, 600).venstre).toBe(800 - 260 - 8);
  });

  it('ukendt højde giver ingen maxHoejde', () => {
    expect(kortBoksPlacering(300, 100, 0, 0).maxHoejde).toBeUndefined();
  });
});
