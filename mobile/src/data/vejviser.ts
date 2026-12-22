// Vejviseren (#715): én vej fra fokus op ad gyldige kanter (parentsOf) til én fælles ane og derfra ned til dig. Fokus
// eller dig kan selv være anen; ingen vej går ned og op igen. Handlingerne udledes ved at simulere navigationens egne
// overgange (anvendHandling), og hvert trin efterprøves mod den kant, det faktisk passerer. En vej, der ikke kan
// udføres, er ingen vej. Spec: 2026-12-11-mobil-stamtrae-ux-design, »Vejviseren og den røde streg«.
import { BudgetUdtoemt, debiter, type Tael } from './budget';
import { foraeldreSider, sideIndeks, type ForaelderRolle } from './foraeldreSider';
import { anvendHandling, skiftTil, type Handling, type NavTilstand } from './navigation';
import { boernIBogensOrden } from './selectors';
import type { Model } from './types';

export type VejTrin = { handling: Handling; efter: NavTilstand }; // forventet tilstand efter handlingen
// start: tilstanden, vejen er regnet fra (restFra genkender den).
export type Vej = { start: NavTilstand; personer: string[]; trin: VejTrin[]; omstridte: number };
export type Restvej = { start: NavTilstand; trin: VejTrin[]; personer: string[] }; // den del, der endnu ikke er udført
export const VEJ_BUDGET = 4000;
const MAKS_DYBDE = 40;

const fokusAf = (t: NavTilstand): string | undefined => t.snapPath[t.snapDepth];
const vistForaelder = (t: NavTilstand): string | undefined => (t.snapDepth > 0 ? t.snapPath[t.snapDepth - 1] : undefined);
// Gyldig kant = forælderen står i barnets fødselsfamilie (som parentsOf).
const gyldig = (model: Model, barn: string | undefined, foraelder: string | undefined): boolean =>
  barn != null && foraelder != null && Boolean(model.byId[foraelder])
  && (model.indexes.parentsByChild[barn] ?? []).includes(foraelder);

function sammeTilstand(a: NavTilstand, b: NavTilstand): boolean {
  if (a.sporLinje !== b.sporLinje || a.snapDepth !== b.snapDepth || a.snapPath.length !== b.snapPath.length) return false;
  for (let i = 0; i < a.snapPath.length; i++) if (a.snapPath[i] !== b.snapPath[i]) return false;
  const ka = Object.keys(a.foraeldreValg);
  if (ka.length !== Object.keys(b.foraeldreValg).length) return false;
  return ka.every((k) => Object.prototype.hasOwnProperty.call(b.foraeldreValg, k) && b.foraeldreValg[k] === a.foraeldreValg[k]);
}
const noegle = (t: NavTilstand): string => JSON.stringify([
  t.sporLinje, t.snapDepth, t.snapPath, Object.keys(t.foraeldreValg).sort().map((k) => [k, t.foraeldreValg[k]]),
]);

// Opstigning i lag: lag[d] = aner d led over startpersonen → børnene i lag d-1, de nås gennem. Lagene gemmer ikke
// stierne (de kan være eksponentielt mange ved anetab); stierne opregnes dovent, kortest først.
type Opstigning = { lag: Map<string, string[]>[]; faerdig: boolean };
const nyOpstigning = (model: Model, start: string): Opstigning => ({ lag: [new Map([[start, []]])], faerdig: !model.byId[start] });

// Næste lag; hver besøgt forælder koster 1. Laget lægges først til, når det er fuldstændigt.
function udvid(model: Model, o: Opstigning, tael: Tael): void {
  if (o.faerdig) return;
  if (o.lag.length - 1 >= MAKS_DYBDE) { o.faerdig = true; return; }
  const ny = new Map<string, string[]>();
  for (const p of o.lag[o.lag.length - 1].keys()) {
    for (const q of model.indexes.parentsByChild[p] ?? []) {
      if (!model.byId[q]) continue;
      debiter(tael);
      const via = ny.get(q);
      if (via) via.push(p);
      else ny.set(q, [p]);
    }
  }
  if (ny.size) o.lag.push(ny);
  else o.faerdig = true;
}

// Et lags pris = antal kanter i det (det, udvid debiterede, da laget blev bygget).
const lagPris = (lag: Map<string, string[]>): number => {
  let n = 0;
  for (const via of lag.values()) n += via.length;
  return n;
};

// Dine opstigninger genbruges på tværs af kald: nøglen er kanterne (uændrede, når withBios udskifter model) og dig.
// Genbrug sparer tid, ikke budget: findVej betaler et gemt lag igen, så resultatet ikke afhænger af cachens tilstand.
const digCache = new WeakMap<object, Map<string, Opstigning>>();
function digOpstigning(model: Model, meId: string): Opstigning {
  let pr = digCache.get(model.indexes.parentsByChild);
  if (!pr) { pr = new Map(); digCache.set(model.indexes.parentsByChild, pr); }
  let o = pr.get(meId);
  if (!o) { o = nyOpstigning(model, meId); pr.set(meId, o); }
  return o;
}

// Stier [start … anen] med præcis u led, uden gentagen person; hver besøgt person koster 1.
function* stier(o: Opstigning, anen: string, u: number, tael: Tael): Generator<string[]> {
  const kaede: string[] = new Array(u + 1);
  kaede[u] = anen;
  const brugt = new Set([anen]);
  function* ned(niveau: number, person: string): Generator<string[]> {
    if (niveau === 0) { yield kaede.slice(); return; }
    for (const barn of o.lag[niveau].get(person) ?? []) {
      if (brugt.has(barn)) continue;
      debiter(tael);
      brugt.add(barn);
      kaede[niveau - 1] = barn;
      yield* ned(niveau - 1, barn);
      brugt.delete(barn);
    }
  }
  yield* ned(u, anen);
}

// Laveste antal handlinger for en vej med u led op og w led ned: hvert led én handling, men når vejen både går op og
// ned, erstatter ét søskendetrin »op til anen og ned igen«.
const nedreGraense = (u: number, w: number): number => (u > 0 && w > 0 ? u + w - 1 : u + w);
// (u, w)-par med nedre grænse L.
function parMedGraense(L: number): Array<[number, number]> {
  if (L === 0) return [[0, 0]];
  const ud: Array<[number, number]> = [[0, L]];
  for (let u = 1; u <= L; u++) ud.push([u, L + 1 - u]);
  ud.push([L, 0]);
  return ud;
}

// Simulerer vejen `personer` (anen på indeks a) fra t. null = kan ikke udføres, passerer en ugyldig kant, gentager en
// tilstand eller bliver længere end loftet.
function simuler(model: Model, t0: NavTilstand, personer: string[], a: number, loft: number, tael: Tael): VejTrin[] | null {
  const trin: VejTrin[] = [];
  const set = new Set([noegle(t0)]);
  let cur = t0;
  const k = personer.length - 1;
  const gaa = (h: Handling, ok: (s: NavTilstand) => boolean): boolean => {
    if (trin.length >= loft) return false;
    const ny = anvendHandling(model, cur, h, tael);
    if (!ny || !ok(ny)) return false;
    const n = noegle(ny);
    if (set.has(n)) return false;
    set.add(n);
    trin.push({ handling: h, efter: ny });
    cur = ny;
    return true;
  };
  // Kanten mellem fokus og den viste forælder (efter ned og søskendetrin).
  const kantOver = (s: NavTilstand): boolean => gyldig(model, fokusAf(s), vistForaelder(s));
  // Sørg for, at q står som forælder over fokus: skift side for side.
  const vis = (q: string): boolean => {
    if (vistForaelder(cur) === q) return true;
    const barn = fokusAf(cur);
    const hs = skiftTil(model, cur, q, tael);
    if (!hs || !hs.length) return false;
    for (const h of hs) if (!gaa(h, (s) => fokusAf(s) === barn && kantOver(s))) return false;
    return vistForaelder(cur) === q;
  };
  // Søskendetrin under den viste forælder til maal; hvert landingssted efterprøves.
  const sidelaens = (maal: string): boolean => {
    const P = vistForaelder(cur);
    if (P === undefined) return false;
    const sibs = boernIBogensOrden(model, P, tael).map((p) => p.id);
    let i = sibs.indexOf(fokusAf(cur) ?? '');
    const j = sibs.indexOf(maal);
    if (i < 0 || j < 0) return false;
    while (i !== j) {
      const r = j > i ? 1 : -1;
      const naeste = sibs[i + r];
      if (!gaa({ type: r > 0 ? 'right' : 'left' }, (s) => fokusAf(s) === naeste && kantOver(s))) return false;
      i += r;
    }
    return true;
  };

  const w = k - a;
  // Op til anen; går vejen også ned, kun til barnet under anen (genvejen tager resten).
  const opTil = a > 0 && w > 0 ? a - 1 : a;
  for (let i = 0; i < opTil; i++) {
    const op = personer[i + 1];
    if (!vis(op)) return null;
    if (!gaa({ type: 'up' }, (s) => fokusAf(s) === op && gyldig(model, s.snapPath[s.snapDepth + 1], op))) return null;
  }
  let i = opTil;
  if (a > 0 && w > 0) {
    if (!vis(personer[a]) || !sidelaens(personer[a + 1])) return null;
    i = a + 1;
  }
  for (; i < k; i++) {
    if (!gaa({ type: 'down' }, kantOver)) return null;
    if (fokusAf(cur) !== personer[i + 1] && !sidelaens(personer[i + 1])) return null;
  }
  return fokusAf(cur) === personer[k] ? trin : null;
}

// Omstridte kanter (konfByEdge 'omstridt') langs en id-følge; kantens retning afgøres af, hvem der er forælder.
function omstridteAf(model: Model, personer: string[]): number {
  let n = 0;
  for (let i = 0; i + 1 < personer.length; i++) {
    const [x, y] = [personer[i], personer[i + 1]];
    const noeglen = gyldig(model, x, y) ? `${x}|${y}` : `${y}|${x}`;
    if (model.indexes.konfByEdge[noeglen] === 'omstridt') n++;
  }
  return n;
}

// Kanter fra fokus i vejens retning, der står i den viste sti, talt indtil første kant, der ikke gør.
function synligtStykke(t: NavTilstand, personer: string[], a: number): number {
  const pos = new Map<string, number>();
  t.snapPath.forEach((id, i) => pos.set(id, i));
  let n = 0;
  for (let i = 0; i + 1 < personer.length; i++) {
    const p = pos.get(personer[i]);
    const q = pos.get(personer[i + 1]);
    if (p == null || q == null || q !== p + (i < a ? -1 : 1)) break;
    n++;
  }
  return n;
}

type Kandidat = { personer: string[]; trin: VejTrin[]; omstridte: number; synlig: number; noegle: string };
// Færrest handlinger; færrest omstridte kanter; længst synligt stykke; stabil orden på id-følgen.
const bedre = (x: Kandidat, y: Kandidat): boolean =>
  x.trin.length !== y.trin.length ? x.trin.length < y.trin.length
    : x.omstridte !== y.omstridte ? x.omstridte < y.omstridte
      : x.synlig !== y.synlig ? x.synlig > y.synlig
        : x.noegle < y.noegle;

// opts.tael (diagnose/test): en ekstern tæller i stedet for budget.
export function findVej(
  model: Model, t: NavTilstand, meId: string, opts: { rest?: Restvej; budget?: number; tael?: Tael } = {},
): Vej | null {
  const f = fokusAf(t);
  if (f == null) return null;
  if (f === meId) return { start: t, personer: [meId], trin: [], omstridte: 0 };
  // En efterprøvet rest beholdes, medmindre en kandidat har strengt færre trin.
  const rest = opts.rest ? restFra(opts.rest, t) : null;
  const tael = opts.tael ?? { n: 0, max: opts.budget ?? VEJ_BUDGET };
  let bedst: Kandidat | null = null;
  const loft = (): number => (bedst ? bedst.trin.length : rest ? rest.trin.length - 1 : Infinity);

  try {
    const dig = digOpstigning(model, meId);
    const fok = nyOpstigning(model, f);
    let digBetalt = 1; // lag 0 er gratis
    for (let L = 1; L <= loft(); L++) {
      while (!fok.faerdig && fok.lag.length - 1 < L) udvid(model, fok, tael);
      while (digBetalt <= L) {
        if (digBetalt < dig.lag.length) debiter(tael, lagPris(dig.lag[digBetalt]));
        else if (!dig.faerdig) udvid(model, dig, tael);
        if (digBetalt >= dig.lag.length) break;
        digBetalt++;
      }
      if (fok.faerdig && dig.faerdig && L > fok.lag.length - 1 + dig.lag.length - 1) break;
      for (const [u, w] of parMedGraense(L)) {
        if (u >= fok.lag.length || w >= dig.lag.length) continue;
        const ld = dig.lag[w];
        const aner = [...fok.lag[u].keys()].filter((x) => ld.has(x)).sort();
        for (const anen of aner) {
          for (const op of stier(fok, anen, u, tael)) {
            for (const ned of stier(dig, anen, w, tael)) {
              debiter(tael);
              const personer = op.concat(ned.slice(0, -1).reverse());
              if (new Set(personer).size !== personer.length) continue;
              if (nedreGraense(u, w) > loft()) continue;
              const trin = simuler(model, t, personer, u, loft(), tael);
              if (!trin) continue;
              const k: Kandidat = {
                personer, trin, omstridte: omstridteAf(model, personer), synlig: synligtStykke(t, personer, u),
                noegle: personer.join('|'),
              };
              if (!bedst || bedre(k, bedst)) bedst = k;
            }
          }
        }
      }
    }
  } catch (e) {
    // Grænsen nået: den bedste fuldt simulerede kandidat (eller resten) gælder; intet halvfærdigt er gemt.
    if (!(e instanceof BudgetUdtoemt)) throw e;
  }

  const b = bedst as Kandidat | null;
  if (b && (!rest || b.trin.length < rest.trin.length)) {
    return { start: t, personer: b.personer, trin: b.trin, omstridte: b.omstridte };
  }
  if (rest) return { start: t, personer: rest.personer, trin: rest.trin, omstridte: omstridteAf(model, rest.personer) };
  return null;
}

// ── Pillen og den røde streg (#715): begge tegnes af den samme vej ───────────────────────────────────────────────

type Pil = '▲' | '▼' | '◂' | '▸';
export type VejVisning =
  | { status: 'fremme' } | { status: 'ingen' }
  | { status: 'vej'; pil: Pil; tekst: string; vej: Vej; maalForaelder: string | null };

const foer = (t: NavTilstand, trin: VejTrin[], i: number): NavTilstand => (i === 0 ? t : trin[i - 1].efter);

// Skiftet til én side: rolle og navn, og position (»3 af 3«), når flere sider har samme rolle.
function skiftTekst(model: Model, t: NavTilstand, barn: string, foraelder: string): string {
  const sider = foraeldreSider(model, barn, vistForaelder(t) ?? null, t.sporLinje);
  const maal = sider.find((s) => s.id === foraelder);
  const rolle: ForaelderRolle = maal?.rolle ?? 'forælder';
  const samme = sider.filter((s) => s.rolle === rolle);
  const placering = samme.length > 1 && maal ? `, ${sider.indexOf(maal) + 1} af ${sider.length}` : '';
  return `Vælg ${rolle} · ${model.byId[foraelder]?.name ?? ''}${placering}`;
}

// Pillens rutebeskrivelse: første handling som den står; ellers løb i rækkefølge (»2 op · vælg mor · 1 ned«). Et skift
// er et løb for sig og tæller ikke som »til siden«. Består vejen af ét lodret løb, slutter teksten »til dig« (#715).
export function ruteTekst(model: Model, t: NavTilstand, trin: VejTrin[]): string {
  if (!trin.length) return '';
  const foerste = trin[0].handling;
  if (foerste.type === 'skift') return skiftTekst(model, t, foerste.barn, foerste.foraelder);
  const loeb: { ord: string; n: number }[] = [];
  trin.forEach(({ handling: h }, i) => {
    let ord: string;
    if (h.type === 'skift') {
      const rolle = foraeldreSider(model, h.barn, vistForaelder(foer(t, trin, i)) ?? null, t.sporLinje).find((s) => s.id === h.foraelder)?.rolle ?? 'forælder';
      ord = `vælg ${rolle}`;
    } else ord = h.type === 'up' ? 'op' : h.type === 'down' ? 'ned' : 'til siden';
    const sidste = loeb[loeb.length - 1];
    if (sidste?.ord === ord) sidste.n++;
    else loeb.push({ ord, n: 1 });
  });
  const tekst = loeb.map((l) => (l.ord.startsWith('vælg') ? l.ord : `${l.n} ${l.ord}`)).join(' · ');
  return loeb.length === 1 && loeb[0].ord !== 'til siden' ? `${tekst} til dig` : tekst;
}

// Pil og tekst for den næste handling mod dig. Tre tilstande holdes adskilt: fremme (fokus er dig), ingen påvist vej
// (inkl. budgettet nået) og en vej. rest: en tidligere vej, restFra har kendt igen (se findVej).
export function vejTilMig(model: Model, t: NavTilstand, meId: string, rest?: Restvej): VejVisning {
  const vej = findVej(model, t, meId, rest ? { rest } : {});
  if (!vej) return { status: 'ingen' };
  if (!vej.trin.length) return { status: 'fremme' };
  const h = vej.trin[0].handling;
  const tekst = ruteTekst(model, t, vej.trin);
  if (h.type === 'skift') {
    const sider = foraeldreSider(model, h.barn, vistForaelder(t) ?? null, t.sporLinje);
    // Pilen peger dertil, hvor forælderen står, som ved søskende (projektejeren 15/12).
    const pil: Pil = sideIndeks(sider, h.foraelder) > sideIndeks(sider, vistForaelder(t) ?? '') ? '▸' : '◂';
    return { status: 'vej', pil, tekst, vej, maalForaelder: h.foraelder };
  }
  const pil: Pil = h.type === 'up' ? '▲' : h.type === 'down' ? '▼' : h.type === 'left' ? '◂' : '▸';
  return { status: 'vej', pil, tekst, vej, maalForaelder: null };
}

// Den røde streg langs vejen, ud fra de faktiske forælder→barn-kanter (ikke handlingerne). Rækkerne er sporets rækker.
//  lodret: mellemrum g (række g → g+1), hvor stregen går lige langs sporet (synlige, gyldige kanter frem til første, der
//          ikke vises);
//  skraa: mellemrum g, hvor stregen går fra forælderen (midt) over rækken til barnet på indeks `til` (sporets barn står
//         på `fra`); fortsaetter: barnet, hvorunder vejen fortsætter uden for de viste rækker;
//  skift: vejen kræver en anden forælder end den viste: forælderrækken d (barnets dybde − 1), målforælderen og den side,
//         hun står på. Den fravalgte kant får ingen rød streg.
export type VejRute = {
  lodret: number[];
  skraa: { gap: number; fra: number; til: number } | null;
  fortsaetter: { d: number; idx: number } | null;
  skift: { d: number; maalForaelder: string; rolle: ForaelderRolle; side: 'venstre' | 'hoejre' } | null;
};

export function vejRute(model: Model, t: NavTilstand, vej: Vej): VejRute {
  const ud: VejRute = { lodret: [], skraa: null, fortsaetter: null, skift: null };
  const pos = new Map<string, number>();
  t.snapPath.forEach((id, i) => pos.set(id, i));
  const { personer } = vej;
  for (let i = 0; i + 1 < personer.length; i++) {
    const [x, y] = [personer[i], personer[i + 1]];
    const px = pos.get(x);
    if (px == null) break;
    const py = pos.get(y);
    if (gyldig(model, x, y)) { // op: y er forælder til x
      if (py === px - 1) { ud.lodret.push(py); continue; }
      const vist = px >= 1 ? t.snapPath[px - 1] : undefined;
      if (vist === undefined) break;
      const sider = foraeldreSider(model, x, vist, t.sporLinje);
      const nu = sideIndeks(sider, vist);
      const maal = sideIndeks(sider, y);
      if (nu >= 0 && maal >= 0) ud.skift = { d: px - 1, maalForaelder: y, rolle: sider[maal].rolle, side: maal > nu ? 'hoejre' : 'venstre' };
      break;
    }
    // ned: x er forælder til y
    if (py === px + 1) { ud.lodret.push(px); continue; }
    const under = t.snapPath[px + 1];
    if (under == null) break;
    const sibs = boernIBogensOrden(model, x).map((p) => p.id);
    const fra = sibs.indexOf(under);
    const til = sibs.indexOf(y);
    if (fra < 0 || til < 0) break;
    ud.skraa = { gap: px, fra, til };
    if (i + 2 < personer.length) ud.fortsaetter = { d: px + 1, idx: til };
    break;
  }
  ud.lodret.sort((a, b) => a - b);
  return ud;
}

// t strukturelt lig vejens start eller et trins `efter` → resten derfra med start = t og de slægtspersoner, der endnu
// ikke er passeret; ellers null. Står fokus uden for vejen (en søskende undervejs), begynder personerne ved forælderen.
export function restFra(vej: Vej | Restvej, t: NavTilstand): Restvej | null {
  if (sammeTilstand(vej.start, t)) return { start: t, trin: vej.trin, personer: vej.personer };
  let m = 0;
  for (let j = 0; j < vej.trin.length; j++) {
    const s = vej.trin[j].efter;
    let idx = vej.personer.indexOf(fokusAf(s) ?? '');
    if (idx < 0) idx = vej.personer.indexOf(vistForaelder(s) ?? '');
    if (idx > m) m = idx;
    if (sammeTilstand(s, t)) return { start: t, trin: vej.trin.slice(j + 1), personer: vej.personer.slice(m) };
  }
  return null;
}
