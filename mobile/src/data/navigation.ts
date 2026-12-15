// Navigation i Generationer som rene overgange (#715): tilstand + handling → ny tilstand (eller null).
// Spejler storens moveSnapGen/moveSnapSib for op/ned/venstre/højre og tilføjer forældreskift.
import { foraeldreSider, sideIndeks } from './foraeldreSider';
import { boernIBogensOrden, buildSnapPath, sporHale, type ForaeldreValg } from './selectors';
import type { Model } from './types';

export type { ForaeldreValg };
export { buildSnapPath };

export type NavTilstand = { snapPath: string[]; snapDepth: number; foraeldreValg: ForaeldreValg };
export type Handling =
  | { type: 'up' } | { type: 'down' } | { type: 'left' } | { type: 'right' }
  | { type: 'skift'; barn: string; foraelder: string };

// Arbejdstæller til vejviseren; udeladt = ubegrænset.
export type Tael = { n: number; max: number };
export class BudgetUdtoemt extends Error {}
export function debiter(tael: Tael | undefined, k = 1): void {
  if (!tael) return;
  if (tael.n + k > tael.max) throw new BudgetUdtoemt('budget udtømt');
  tael.n += k;
}

export function anvendHandling(model: Model, t: NavTilstand, h: Handling, tael?: Tael): NavTilstand | null {
  debiter(tael);
  const { snapPath, snapDepth } = t;
  if (h.type === 'up' || h.type === 'down') {
    const nd = Math.max(0, Math.min(snapDepth + (h.type === 'up' ? -1 : 1), snapPath.length - 1));
    return nd === snapDepth ? null : { ...t, snapDepth: nd };
  }
  if (h.type === 'left' || h.type === 'right') {
    if (snapDepth === 0) return null;
    const sibs = boernIBogensOrden(model, snapPath[snapDepth - 1]).map((p) => p.id);
    if (sibs.length < 2) return null;
    const idx = sibs.indexOf(snapPath[snapDepth]);
    if (idx === -1) return null;
    const i = Math.max(0, Math.min(idx + (h.type === 'left' ? -1 : 1), sibs.length - 1));
    if (sibs[i] === snapPath[snapDepth]) return null;
    return { ...t, snapPath: snapPath.slice(0, snapDepth).concat(sibs[i], sporHale(model, sibs[i])), snapDepth };
  }
  // skift: kun for fokus, kun til nabosiden og kun til en gyldig forælder.
  if (snapDepth === 0 || h.barn !== snapPath[snapDepth]) return null;
  const sider = foraeldreSider(model, h.barn, snapPath[snapDepth - 1]);
  const nu = sideIndeks(sider, snapPath[snapDepth - 1]);
  const maal = sideIndeks(sider, h.foraelder);
  if (nu === -1 || maal === -1 || Math.abs(maal - nu) !== 1 || !sider[maal].gyldig) return null;
  const valg = { ...t.foraeldreValg, [h.barn]: h.foraelder };
  const opst = buildSnapPath(model, h.foraelder, null, valg);
  const over = opst.path.slice(0, opst.depth + 1); // kun opstigningen, ikke forælderens egen hale
  return {
    snapPath: over.concat(h.barn, snapPath.slice(snapDepth + 1)),
    snapDepth: over.length,
    foraeldreValg: valg,
  };
}

export function naboSkift(model: Model, t: NavTilstand, mod: 'venstre' | 'hoejre', tael?: Tael): Handling | null {
  if (t.snapDepth === 0) return null;
  const barn = t.snapPath[t.snapDepth];
  const sider = foraeldreSider(model, barn, t.snapPath[t.snapDepth - 1]);
  const nu = sideIndeks(sider, t.snapPath[t.snapDepth - 1]);
  const side = nu === -1 ? undefined : sider[nu + (mod === 'venstre' ? -1 : 1)];
  if (!side || !side.gyldig) return null;
  const h: Handling = { type: 'skift', barn, foraelder: side.id };
  return anvendHandling(model, t, h, tael) ? h : null;
}

// Sideskridt i rækkefølge fra den viste side til `foraelder`; null hvis den ikke er en gyldig side.
export function skiftTil(model: Model, t: NavTilstand, foraelder: string, tael?: Tael): Handling[] | null {
  if (t.snapDepth === 0) return null;
  const barn = t.snapPath[t.snapDepth];
  let sider = foraeldreSider(model, barn, t.snapPath[t.snapDepth - 1]);
  let maal = sideIndeks(sider, foraelder);
  if (maal === -1 || !sider[maal].gyldig) return null;
  const ud: Handling[] = [];
  let cur = t;
  for (let g = 0; g < 20; g++) {
    if (cur.snapPath[cur.snapDepth - 1] === foraelder) return ud;
    // Sidelisten ændres, når en visningskant forlades; mål og position findes derfor på id i hver runde.
    maal = sideIndeks(sider, foraelder);
    const nu = sideIndeks(sider, cur.snapPath[cur.snapDepth - 1]);
    if (nu === -1 || maal === -1) return null;
    const h: Handling = { type: 'skift', barn, foraelder: sider[nu + Math.sign(maal - nu)].id };
    const ny = anvendHandling(model, cur, h, tael);
    if (!ny) return null;
    ud.push(h);
    cur = ny;
    sider = foraeldreSider(model, barn, cur.snapPath[cur.snapDepth - 1]);
  }
  return null;
}
