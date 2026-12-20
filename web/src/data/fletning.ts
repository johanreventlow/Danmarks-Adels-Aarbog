// Fletning pr. felt, når data ændres, mens en formular er åben (#552). Et urørt felt følger de nye data. Et ændret felt beholder det
// skrevne; er det også ændret i databasen, er feltet i konflikt, til redaktøren vælger. Et gem må vente på valget: skrivningerne har
// ingen versionsvagt, så det ville ellers overskrive den andens rettelse i det stille.
import { useState } from 'react';

type Tilstand<V> = { v: V; start: V; set: V; uenige: (keyof V)[] }; // start: det gemte, set: de senest modtagne data
const praecis = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

function flet<V extends object>(t: Tilstand<V>, data: V, ens: (a: V[keyof V], b: V[keyof V]) => boolean): Tilstand<V> {
  const ny: Tilstand<V> = { v: { ...t.v }, start: { ...t.start }, set: data, uenige: [...t.uenige] };
  for (const k of Object.keys(data) as (keyof V)[]) {
    if (praecis(t.set[k], data[k])) continue;
    const foelger = ens(t.v[k], t.start[k]) || ens(t.v[k], data[k]); // urørt, eller allerede det samme
    ny.start[k] = data[k];
    ny.uenige = ny.uenige.filter((x) => x !== k);
    if (foelger) ny.v[k] = data[k];
    else ny.uenige.push(k);
  }
  return ny;
}

/** data: værdierne fra databasen. ens: om to værdier er det samme for redaktøren. pause: vent med nye data, fx mens der gemmes. */
export function useFletning<V extends object>(data: V, ens: (a: V[keyof V], b: V[keyof V]) => boolean, pause = false) {
  const [gemtTilstand, setTilstand] = useState<Tilstand<V>>({ v: data, start: data, set: data, uenige: [] });
  let t = gemtTilstand;
  if (!pause && !praecis(t.set, data)) { t = flet(t, data, ens); setTilstand(t); }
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
