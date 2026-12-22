// Lodret geometri for Generationer: hvor fokuskortets midte står i rullefladen (#715).
export const STEPY = 138; // lodret afstand mellem generationer
export const CARD_H = 104;
export const CARD_W = 150;
export const CARD_GAP = 14; // vandret mellemrum mellem søskendekort
export const HSTEP = CARD_W + CARD_GAP;

// Over gitteret: linjevælgeren (det, den optager i layoutet; trykfladen er højere) og vejbeskrivelsens bånd, også
// uden tekst. Tilsammen må de højst koste gitteret 20 pt mere end det tidligere bånd på 38 pt.
export const VAELGER_H = 30;
export const BAAND_MIN_H = 22;

// Fokus står lavere end midten, så der bliver plads til rækken med far/mor og vejviseren over det.
export function fokusMidte(h: number): number {
  return Math.max(0.5 * h, Math.min(0.6 * h, h - 190));
}

// Luft over første række og under sidste: kortet er topjusteret i sin række, så top + STEPY + bund = h.
export function lodretLuft(h: number): { top: number; bund: number } {
  const top = fokusMidte(h) - CARD_H / 2;
  return { top, bund: h - top - STEPY };
}

// FAR/MOR står så højt over forælderkortets øverste kant. Noten »forældre ikke registreret« står på samme linje, når
// barnet er i fokus, og slutter ellers lige over den.
export const ETIKET_OVER_KORT = 14;
export const NOTE_BUND = ETIKET_OVER_KORT + 6; // note-bundens afstand til toppen af første række

// Rød streg til en søskende (vejRute.skraa) i mellemrummet under forælderrækken. Står fokus under forælderen, går vejen
// op fra sporets barn: kun den nederste halvdel ved midten er rød, og stregen knækker til siden midt i mellemrummet.
// Står fokus på forælderen, går vejen ned fra hende: kun den øverste halvdel er rød. Søskendekortet får sin stump ned,
// når dets midte står på skærmen (også det halvt synlige nabokort); ellers ender stregen i en pil ved kanten.
export const KANT = 10;
export type SkraaGeometri = { midt: number; slut: number; synlig: boolean; halvdel: 'nedre' | 'oevre' };
export function skraaGeometri(w: number, fra: number, til: number, fokusUnderForaelder: boolean): SkraaGeometri {
  const midt = w / 2;
  const maal = midt + (til - fra) * HSTEP;
  const synlig = maal >= KANT && maal <= w - KANT;
  const slut = Math.max(KANT, Math.min(w - KANT, maal));
  return { midt, slut, synlig, halvdel: fokusUnderForaelder ? 'nedre' : 'oevre' };
}

// Midten af søskendekortet på indeks `idx`, når rækken står på `selIndex`; null når midten er uden for skærmen.
export function soeskendeMidte(w: number, idx: number, selIndex: number): number | null {
  const x = w / 2 + (idx - selIndex) * HSTEP;
  return x >= KANT && x <= w - KANT ? x : null;
}
