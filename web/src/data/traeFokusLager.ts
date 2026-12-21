// Stamtræets fokus (spec 2026-11-29-stamtrae-fokus): seneste stamtræ-fokus og »Senest set«, kun i denne browser.
// localStorage kan kaste (privat vindue, blokerede site-data, fuld kvote): så huskes intet, men siden vælter aldrig.
import { parseSenestSet } from '@daa/core';

export const TRAE_FOKUS_KEY = 'daa_trae_fokus';
export const SENEST_SET_KEY = 'daa_senest_set';

const laes = (k: string): string | null => {
  try { return typeof window !== 'undefined' ? window.localStorage.getItem(k) : null; } catch { return null; }
};
const gem = (k: string, v: string | null): void => {
  try { if (v) window.localStorage.setItem(k, v); else window.localStorage.removeItem(k); } catch { /* huskes ikke */ }
};

export const laesTraeFokus = (): string | null => laes(TRAE_FOKUS_KEY);
export const gemTraeFokus = (id: string | null): void => gem(TRAE_FOKUS_KEY, id);
export const laesSenestSet = (): string[] => parseSenestSet(laes(SENEST_SET_KEY));
export const gemSenestSet = (liste: string[]): void => gem(SENEST_SET_KEY, JSON.stringify(liste));
