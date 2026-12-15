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

// Vejviserpillens top ligger så højt over fokuskortets midte; noten »forældre ikke registreret« skal slutte over den.
export const PILLE_OVER_MIDTE = 94;
export const NOTE_BUND = PILLE_OVER_MIDTE - CARD_H / 2 + 4; // note-bundens afstand til toppen af første række
