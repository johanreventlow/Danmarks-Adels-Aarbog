// Fletning pr. felt, når data ændres, mens en formular er åben (#552). Et urørt felt følger de nye data. Et ændret felt beholder det
// skrevne; er det også ændret i databasen, er feltet i konflikt, til redaktøren vælger. Et gem må vente på valget, ellers
// overskrives den andens rettelse i det stille. Kun steders punkt og godsers navn og art har også en versionsvagt i databasen
// (red_placer_sted, red_saet_estate): den afviser et gem, der bygger på data, som er ændret, uden at formularen har set det.
import { useState } from 'react';

// start: det gemte eller senest hentede, som »ændret« måles fra. modtaget: de data, der sidst blev set.
type Tilstand<V> = { v: V; start: V; modtaget: V; uenige: (keyof V)[] };
type Ens<V> = (a: V[keyof V], b: V[keyof V]) => boolean;

function flet<V extends object>(t: Tilstand<V>, data: V, ens: Ens<V>): Tilstand<V> {
  const ny: Tilstand<V> = { v: { ...t.v }, start: data, modtaget: data, uenige: [...t.uenige] };
  for (const k of Object.keys(data) as (keyof V)[]) {
    const foelger = ens(t.v[k], t.start[k]) || ens(t.v[k], data[k]); // urørt, eller allerede det samme
    if (!foelger && ens(t.start[k], data[k])) continue; // kun ændret her: et valg, der er truffet, står ved magt
    ny.uenige = ny.uenige.filter((x) => x !== k);
    if (foelger) ny.v[k] = data[k];
    else ny.uenige.push(k);
  }
  return ny;
}

/**
 * data: værdierne fra databasen. Et nyt objekt betyder nyhentede data, så kalderen skal holde det stabilt (useMemo).
 * ens: om to værdier er det samme for redaktøren. pause: vent med nye data, fx mens der gemmes.
 */
export function useFletning<V extends object>(data: V, ens: Ens<V>, pause = false) {
  const [gemtTilstand, setTilstand] = useState<Tilstand<V>>({ v: data, start: data, modtaget: data, uenige: [] });
  let t = gemtTilstand;
  if (!pause && t.modtaget !== data) { t = flet(t, data, ens); setTilstand(t); }
  const aendret = (k: keyof V) => !ens(t.v[k], t.start[k]);
  return {
    v: t.v, start: t.start, aendret,
    konflikt: (k: keyof V) => t.uenige.includes(k) && aendret(k),
    saet: (del: Partial<V>) => setTilstand((nu) => ({ ...nu, v: { ...nu.v, ...del } })),
    /** Det skrevne beholdes og må gemmes. Ændres feltet igen i databasen, skal der vælges igen. */
    behold: (k: keyof V) => setTilstand((nu) => ({ ...nu, uenige: nu.uenige.filter((x) => x !== k) })),
    brugNy: (k: keyof V) => setTilstand((nu) => ({ ...nu, v: { ...nu.v, [k]: nu.start[k] }, uenige: nu.uenige.filter((x) => x !== k) })),
    nulstil: () => setTilstand((nu) => ({ ...nu, v: nu.start, uenige: [] })),
    /** Databasen har bekræftet disse værdier. */
    gemt: (v: V) => setTilstand((nu) => ({ ...nu, v, start: v, uenige: [] })),
  };
}
