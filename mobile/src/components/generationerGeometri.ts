// Lodret geometri for Generationer: hvor fokuskortets midte står i rullefladen (#715).
export const STEPY = 138; // lodret afstand mellem generationer
export const CARD_H = 104;
export const CARD_W = 150;
export const CARD_GAP = 14; // vandret mellemrum mellem søskendekort
export const HSTEP = CARD_W + CARD_GAP;

// Fokus står lavere end midten, så der bliver plads til rækken med far/mor og vejviseren over det.
export function fokusMidte(h: number): number {
  return Math.max(0.5 * h, Math.min(0.6 * h, h - 190));
}

// Luft over første række og under sidste: kortet er topjusteret i sin række, så top + STEPY + bund = h.
export function lodretLuft(h: number): { top: number; bund: number } {
  const top = fokusMidte(h) - CARD_H / 2;
  return { top, bund: h - top - STEPY };
}

// FAR/MOR står så højt over forælderkortets øverste kant; noten »forældre ikke registreret« slutter lige over den.
export const ETIKET_OVER_KORT = 14;
export const NOTE_BUND = ETIKET_OVER_KORT + 6; // note-bundens afstand til toppen af første række
