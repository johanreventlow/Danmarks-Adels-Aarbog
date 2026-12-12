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

  it('i en meget lav container vælges siden med mest plads, og boksen holdes inden for kanten', () => {
    // y=40 i 100 px: 32 px under, 12 px over -> under
    const under = kortBoksPlacering(50, 40, 300, 100);
    expect(under).toEqual({ venstre: 8, top: 60, maxHoejde: 100 - 60 - 8 });
    // y=90 i 100 px: intet under, 62 px over -> over
    const over = kortBoksPlacering(50, 90, 300, 100);
    expect(over.top).toBeUndefined();
    expect(over.maxHoejde).toBe(90 - 20 - 8);
    // boksens yderkant (bund-forankret: hoejde - bund - maxHoejde) ligger inden for kortet
    expect(100 - over.bund! - over.maxHoejde!).toBeGreaterThanOrEqual(8);
  });

  it('seglet under kortets underkant: boksen går ikke over toppen', () => {
    const p = kortBoksPlacering(300, 700, 800, 600);
    expect(p.top).toBeUndefined();
    expect(p.bund).toBe(8);
    expect(p.maxHoejde).toBe(600 - 8 - 8);
    expect(600 - p.bund! - p.maxHoejde!).toBeGreaterThanOrEqual(8);
  });

  it('når ingen side er stor nok, vinder den største; under hvis den er lige så stor', () => {
    // 300 px højt kort, y=150: 122 px både over og under -> under (uafgjort)
    expect(kortBoksPlacering(300, 150, 800, 300).top).toBe(170);
    // y=160: 132 over, 112 under -> over
    const p = kortBoksPlacering(300, 160, 800, 300);
    expect(p.top).toBeUndefined();
    expect(p.maxHoejde).toBe(132);
  });

  it('holdes inden for bredden', () => {
    expect(kortBoksPlacering(5, 100, 800, 600).venstre).toBe(8);
    expect(kortBoksPlacering(795, 100, 800, 600).venstre).toBe(800 - 260 - 8);
  });

  it('ukendt højde giver ingen maxHoejde', () => {
    expect(kortBoksPlacering(300, 100, 0, 0).maxHoejde).toBeUndefined();
  });
});
