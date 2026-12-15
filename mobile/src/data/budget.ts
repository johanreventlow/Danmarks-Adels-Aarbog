// Arbejdstæller til vejviseren (#715): én tæller føres gennem alle funktioner, søgningen kalder. Udeladt = ubegrænset.
// Eget modul, så både selectors.ts og navigation.ts kan debitere uden en cirkulær import.
export type Tael = { n: number; max: number };
export class BudgetUdtoemt extends Error {}
export function debiter(tael: Tael | undefined, k = 1): void {
  if (!tael) return;
  if (tael.n + k > tael.max) throw new BudgetUdtoemt('budget udtømt');
  tael.n += k;
}
