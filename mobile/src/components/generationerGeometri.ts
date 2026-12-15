// Lodret geometri for Generationer: hvor fokuskortets midte står i rullefladen (#715).
export const STEPY = 138; // lodret afstand mellem generationer
export const CARD_H = 104;

// Fokus står lavere end midten, så der bliver plads til rækken med far/mor og vejviseren over det.
export function fokusMidte(h: number): number {
  return Math.max(0.5 * h, Math.min(0.6 * h, h - 190));
}

// Luft over første række og under sidste: kortet er topjusteret i sin række, så top + STEPY + bund = h.
export function lodretLuft(h: number): { top: number; bund: number } {
  const top = fokusMidte(h) - CARD_H / 2;
  return { top, bund: h - top - STEPY };
}
