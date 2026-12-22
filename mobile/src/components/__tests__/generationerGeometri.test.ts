import { BAAND_MIN_H, CARD_H, ETIKET_OVER_KORT, HSTEP, KANT, STEPY, VAELGER_H, fokusMidte, lodretLuft, skraaGeometri, soeskendeMidte } from '../generationerGeometri';

describe('skraaGeometri (rød streg til en søskende)', () => {
  // iPhone 17 Pro er 402 pt bred: nabokortets midte (w/2 + HSTEP = 365) lå før et halvt punkt over grænsen, så
  // stumpen ned i kortet aldrig blev tegnet.
  it.each([375, 402, 430])('nabokortet får sin stump ned (w=%i)', (w) => {
    for (const til of [0, 2]) {
      const g = skraaGeometri(w, 1, til, true);
      expect(g.synlig).toBe(true);
      expect(g.slut).toBeCloseTo(w / 2 + (til - 1) * HSTEP);
    }
  });

  it('kort uden for skærmen ender i en pil ved kanten', () => {
    const hoejre = skraaGeometri(402, 0, 2, true);
    expect(hoejre.synlig).toBe(false);
    expect(hoejre.slut).toBe(402 - KANT);
    const venstre = skraaGeometri(402, 3, 0, true);
    expect(venstre.synlig).toBe(false);
    expect(venstre.slut).toBe(KANT);
  });

  it('fokus under forælderen: nederste halvdel er rød; fokus på forælderen: øverste', () => {
    expect(skraaGeometri(402, 0, 1, true).halvdel).toBe('nedre');
    expect(skraaGeometri(402, 0, 1, false).halvdel).toBe('oevre');
  });

  it('soeskendeMidte følger rækkens valgte kort og er null uden for skærmen', () => {
    expect(soeskendeMidte(402, 2, 1)).toBeCloseTo(201 + HSTEP);
    expect(soeskendeMidte(402, 0, 2)).toBeNull();
  });
});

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

describe('plads til linjevælgeren over gitteret', () => {
  test('MOR og noten er i billedet, når gitteret er 394 pt', () => {
    const foraelderTop = fokusMidte(394) - CARD_H / 2 - STEPY;
    expect(foraelderTop - ETIKET_OVER_KORT).toBeGreaterThanOrEqual(0);
  });

  test('vælger og bånd koster højst 20 pt mere end det gamle bånd (38 pt)', () => {
    expect(VAELGER_H + BAAND_MIN_H - 38).toBeLessThanOrEqual(20);
  });
});
