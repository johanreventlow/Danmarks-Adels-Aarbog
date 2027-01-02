// Det store stamtræ (spec 2026-12-29-web-og-kort-flere-slaegter-design.md §A3) som ren opstilling: hvor kortene står, og hvilke
// streger der går mellem dem. Ingen DOM, så hver streg kan prøves mod data fra ethvert udgangspunkt.
//
// Regler:
// - En streg til et barn går kun fra personer, der er barnets forældre i modellen. Har barnet en anden forælder end den, der står ved
//   siden af, går stregen fra den rigtige; kendes kun én, går den fra denne ene.
// - Modellen er den, læseren må se. En person, der ikke er i den, får hverken kort, streg, antal eller plads.
// - Er en person ikke hentet helt (`ikkeHeltHentet`), siger kortet ikke et antal børn; er en forælder det ikke, siger det ikke et antal søskende.
// - Ægteskaber, børn og søskende kommer fra byggFokusRaekker, så træet og appen følger samme regler og rækkefølge.
import { byggFokusRaekker, type FokusRaekker } from './fokusTrae';
import { konfTekst } from './konfTekst';
import { parentsOf } from './modelTraversering';
import type { FamilieModel } from './types';

export const TRAE = { bredde: 172, hoejde: 84, mellemrum: 20, par: 74, trin: 152, maksBoern: 6, grenLed: 34 } as const;
const { bredde: B, hoejde: H, mellemrum: GAB, par: PAR, trin: TRIN, maksBoern: MAKS } = TRAE;

type Plads = { noegle: string; x: number; y: number; w: number }; // x: midten; y: slægtled (0 = midten, negativ = op)
export type TraeKort = Plads & {
  slags: 'kort'; id: string | null; navn: string; // id er null for en ægtefælle, der kun er et navn
  rolle: 'person' | 'mage' | 'side'; // side: en udfoldet søskende til en ane
  boern?: number; boernAabne?: boolean; soeskende?: number; soeskendeAabne?: boolean; foraeldre?: boolean; foraeldreAabne?: boolean;
  hoejre?: boolean; gentaget?: boolean; top?: number;
};
export type TraeFlere = Plads & { slags: 'flere'; tekst: string; aabner: string };
export type GrenPlads = { id: string; i: number; af: GrenPlads | null; usikker: boolean };
export type TraeGren = Plads & { slags: 'gren'; id: string; h: number; top: number; led: number; medRod: boolean; pladser: GrenPlads[][]; faelles: string[]; usikre: number };
export type TraeNode = TraeKort | TraeFlere | TraeGren;
export type TraeStreg =
  | { slags: 'gift'; id: string; x0: number; x1: number; bue: number | null; y: number; aar: number | null; tekstX: number }
  | { slags: 'foraeldre'; id: string; x0: number; x1: number; y: number }
  // Fra forældrene (`fra`) i række y til barnet i rækken under. `fraX` er hver forælders midte, til den røde vej.
  | { slags: 'barn'; id: string; fra: string[]; fraX: Record<string, number>; barn: string; x0: number; x1: number; y: number; midt: boolean; bus: number; usikker: boolean; top?: [number, number] };
export type Opstilling = { noder: TraeNode[]; streger: TraeStreg[] };

/** En fremhævet vej: kun dens personer foldes ud. `lodret`: barn → den forælder, der skal stå lige over. */
export type TraeSpor = { personer: ReadonlySet<string>; lodret?: ReadonlyMap<string, string> };
export type TraeValg = {
  midte: string; op: number; ned: number;
  aabne?: Readonly<Record<string, boolean>>; // 'o'|'n'|'s' + person-id: forældre, børn og søskende foldet ud eller ind
  alle?: Readonly<Record<string, boolean>>; // person-id (alle børn) eller 's' + person-id (alle søskende)
  soeskende?: boolean; // midtens søskende vist fra start
  spor?: TraeSpor | null;
};

type Blok = { noder: TraeNode[]; streger: TraeStreg[]; kontur: Record<number, [number, number]>; mageX: Record<string, number> };
const blok = (): Blok => ({ noder: [], streger: [], kontur: {}, mageX: {} });
const udvid = (b: Blok, y: number, l: number, r: number) => { const c = b.kontur[y]; b.kontur[y] = c ? [Math.min(c[0], l), Math.max(c[1], r)] : [l, r]; };
function saet<N extends TraeNode>(b: Blok, n: N): N { b.noder.push(n); udvid(b, n.y, n.x - n.w / 2, n.x + n.w / 2); return n; }
function flytStreg(s: TraeStreg, dx: number) {
  s.x0 += dx; s.x1 += dx;
  if (s.slags === 'gift') { s.tekstX += dx; if (s.bue != null) s.bue += dx; }
  if (s.slags === 'barn') for (const k of Object.keys(s.fraX)) s.fraX[k] += dx;
}
function indsaet(a: Blok, b: Blok, dx: number) {
  for (const n of b.noder) { n.x += dx; a.noder.push(n); }
  for (const s of b.streger) { flytStreg(s, dx); a.streger.push(s); }
  for (const [y, [l, r]] of Object.entries(b.kontur)) udvid(a, Number(y), l + dx, r + dx);
}
/** Hvor langt b skal stå til højre for a, så ingen række rører en anden. */
function afstand(a: Blok, b: Blok): number {
  let d = -Infinity;
  for (const [y, [l]] of Object.entries(b.kontur)) { const c = a.kontur[Number(y)]; if (c) d = Math.max(d, c[1] - l + GAB); }
  return d === -Infinity ? 0 : d;
}

const antal = (n: number, en: string, flere: string) => `${n} ${n === 1 ? en : flere}`;
type Mage = { id: string | null; navn: string; aar: number | null };
type Opslag = ReturnType<typeof lavOpslag>;
function lavOpslag(model: FamilieModel) {
  const gemt = new Map<string, FokusRaekker | null>();
  const raekker = (id: string) => { let r = gemt.get(id); if (r === undefined) gemt.set(id, r = byggFokusRaekker(model, id)); return r; };
  const ophav = (id: string) => parentsOf(model, id).map((p) => p.id);
  const mager = (id: string): Mage[] => {
    const r = raekker(id);
    if (!r) return [];
    const ugifte = r.boerneGrupper.flatMap((g) => (g.aegteskab?.ugift ? [g.aegteskab] : []));
    return [...r.aegteskaber, ...ugifte].map((a) => ({ id: a.aegtefaelleId, navn: a.navn, aar: a.unionId && !a.ugift ? model.indexes.unionById?.[a.unionId]?.year ?? null : null }));
  };
  // Børnene i bogens rækkefølge, samlet pr. ægteskab; nr er ægteskabets plads i mager, -1 = ukendt.
  const boern = (id: string): { id: string; nr: number }[] => {
    const ms = mager(id), set = new Map<string, number>();
    for (const g of raekker(id)?.boerneGrupper ?? []) for (const b of g.boern) {
      if (set.has(b.person.id)) continue;
      const egne = ophav(b.person.id);
      let nr = ms.findIndex((m) => m.id != null && egne.includes(m.id));
      if (nr < 0 && g.aegteskab) nr = ms.findIndex((m) => m.id === g.aegteskab!.aegtefaelleId && m.navn === g.aegteskab!.navn);
      set.set(b.person.id, nr);
    }
    return [...set].map(([barn, nr]) => ({ id: barn, nr })).sort((a, b) => (a.nr < 0 ? ms.length : a.nr) - (b.nr < 0 ? ms.length : b.nr));
  };
  const mangler = (id: string) => !!model.ikkeHeltHentet?.has(id);
  return {
    ophav, mager, boern,
    boernKendt: (id: string) => !mangler(id),
    soeskendeKendt: (id: string) => !ophav(id).some(mangler),
    flok: (id: string) => raekker(id)?.soeskende.map((s) => s.person.id) ?? [id],
    navn: (id: string) => model.byId[id]?.name ?? '',
    koen: (id: string) => model.byId[id]?.koen,
    usikker: (barn: string, fra: readonly string[]) => fra.some((f) => !!konfTekst(model.indexes.konfByEdge?.[`${barn}|${f}`])),
  };
}

const kort = (o: Opslag, id: string, noegle: string, x: number, y: number, rolle: TraeKort['rolle'] = 'person'): TraeKort =>
  ({ slags: 'kort', id, navn: o.navn(id), noegle, x, y, w: B, rolle });
const barnStreg = (o: Opslag, s: { fra: string[]; fraX: Record<string, number>; barn: string; x0: number; x1: number; y: number; midt: boolean; bus?: number }): TraeStreg =>
  ({ slags: 'barn', id: `${s.fra.join('+')}>${s.barn}`, bus: 0, ...s, usikker: o.usikker(s.barn, s.fra) });
/** En ægtefælle mere end den første på samme side: stregen går uden om den første (bue). */
function giftStreg(b: Blok, id: string, m: Mage, fra: number, foerste: boolean, x: number, side: number, y: number) {
  b.streger.push({ slags: 'gift', id: `${id}=${m.id ?? m.navn}`, x0: fra + side * B / 2, x1: x - side * B / 2, bue: foerste ? null : side * 40,
    y, aar: m.aar, tekstX: x - side * (B / 2 + PAR / 2) });
}

export function opstilTrae(model: FamilieModel, valg: TraeValg): Opstilling {
  const { midte, op, ned, aabne = {}, alle = {}, spor = null } = valg;
  const tom = { noder: [], streger: [] };
  if (!model.byId[midte]) return tom;
  const o = lavOpslag(model);
  const er = (r: string, id: string, std: boolean) => aabne[r + id] ?? (spor ? false : std);

  // Personen, ægtefællerne og efterkommerne.
  const nede = (id: string, y: number, dybde: number, noegle: string, sti: readonly string[]): Blok => {
    const b = blok(), ms = o.mager(id), bs = o.boern(id).filter((c) => !sti.includes(c.id));
    const kendt = o.boernKendt(id), aaben = kendt && bs.length > 0 && er('n', id, dybde > 0);
    saet(b, { ...kort(o, id, noegle, 0, y), boern: kendt ? bs.length : undefined, boernAabne: aaben });
    const medMager = !spor && (noegle === '0' || aaben);
    const ankre = ms.map(() => 0);
    if (medMager) {
      let v = 0, h = 0; // første ægtefælle til venstre, når der er flere
      ms.forEach((m, i) => {
        const side = ms.length > 1 && i === 0 ? -1 : 1, fra = side < 0 ? v : h, x = fra + side * (B + PAR);
        saet(b, { slags: 'kort', id: m.id, navn: m.navn, noegle: `${noegle}+${i}`, x, y, w: B, rolle: 'mage' });
        ankre[i] = x - side * (B / 2 + PAR / 2);
        giftStreg(b, id, m, 0, fra === 0, x, side, y);
        if (side < 0) v = x; else h = x;
      });
    }
    if (!aaben) return b;
    const paaVej = (c: string) => !!spor?.personer.has(c);
    const vis = alle[id] || (!spor && bs.length <= MAKS + 1) ? bs : bs.filter((c, i) => (spor ? paaVej(c.id) : i < MAKS));
    const rk = blok(), sat: { id: string | null; x: number; nr: number }[] = [];
    for (const c of vis) {
      const k = nede(c.id, y + 1, dybde - 1, `${noegle}/${c.id}`, [...sti, id]), foer = sat[sat.length - 1];
      const x = foer ? afstand(rk, k) + (c.nr !== foer.nr ? 24 : 0) : 0;
      indsaet(rk, k, x); sat.push({ ...c, x });
    }
    if (vis.length < bs.length) {
      const k = blok();
      saet(k, { slags: 'flere', tekst: vis.length ? `${antal(bs.length - vis.length, 'barn', 'børn')} mere` : antal(bs.length, 'barn', 'børn'), aabner: id, noegle: `${noegle}/flere`, x: 0, y: y + 1, w: B });
      const x = sat.length ? afstand(rk, k) : 0;
      indsaet(rk, k, x); sat.push({ id: null, x, nr: sat[sat.length - 1]?.nr ?? -1 });
    }
    const brugt = [...new Set(sat.map((s) => s.nr))];
    const skub = brugt.reduce((sum, nr) => { const v = sat.filter((s) => s.nr === nr); return sum + (v[0].x + v[v.length - 1].x) / 2 - (ankre[nr] ?? 0); }, 0) / brugt.length;
    indsaet(b, rk, -skub);
    for (const s of sat) {
      if (s.id == null) continue;
      const x1 = s.x - skub, bus = (brugt.indexOf(s.nr) - (brugt.length - 1) / 2) * 12, egne = o.ophav(s.id);
      // Er udgaverne uenige om den anden forælder, går der en streg fra hvert af de viste ægteskaber.
      const fra = medMager ? ms.map((m, i) => ({ m, i })).filter(({ m, i }) => (m.id != null ? egne.includes(m.id) : i === s.nr)) : [];
      if (!fra.length) b.streger.push(barnStreg(o, { fra: [id], fraX: { [id]: 0 }, barn: s.id, x0: 0, x1, y, midt: false, bus }));
      for (const { m, i } of fra) b.streger.push(barnStreg(o, { fra: m.id ? [id, m.id] : [id], fraX: { [id]: 0 }, barn: s.id, x0: ankre[i], x1, y, midt: true, bus }));
    }
    return b;
  };

  // En ane, der står flere steder, folder sig ud det laveste sted, hvor der er flest led tilbage.
  const naermest = new Map<string, number>([[midte, 0]]);
  for (const [id, led] of naermest) if (er('o', id, op > led)) for (const q of o.ophav(id)) if (!naermest.has(q)) naermest.set(q, led + 1);
  const set = new Set<string>();
  // En ane, med halvsøskendes anden forælder (ekstra) og egne søskende yderst og egne forældre over sig.
  const oppe = (id: string, y: number, dybde: number, noegle: string, side: number, ekstra: string[]): Blok => {
    const b = blok(), gentaget = !spor && (set.has(id) || naermest.get(id) !== -y);
    if (!gentaget) set.add(id);
    const n = saet(b, { ...kort(o, id, noegle, 0, y), hoejre: side > 0, gentaget });
    let kant = 0;
    ekstra.forEach((q, i) => {
      const x = kant + side * (B + PAR);
      saet(b, kort(o, q, `${noegle}+${q}`, x, y, 'mage'));
      b.mageX[q] = x - side * (B / 2 + PAR / 2);
      giftStreg(b, id, o.mager(id).find((m) => m.id === q) ?? { id: q, navn: o.navn(q), aar: null }, 0, i === 0, x, side, y);
      kant = x;
    });
    if (gentaget) return b;
    const flok = o.flok(id), ss = spor ? [] : flok.filter((c) => c !== id), kendt = o.soeskendeKendt(id);
    const aabne_ = kendt && ss.length > 0 && er('s', id, false);
    Object.assign(n, { soeskende: kendt ? ss.length : undefined, soeskendeAabne: aabne_ });
    const sat: [string, number][] = [];
    if (aabne_) {
      const her = flok.indexOf(id), naer = [...ss].sort((a, c) => Math.abs(flok.indexOf(a) - her) - Math.abs(flok.indexOf(c) - her));
      const vis = ss.length > MAKS && !alle[`s${id}`] ? ss.filter((c) => naer.indexOf(c) < 4) : ss;
      let x = kant + side * (B / 2 + 44);
      const naeste = () => { const midt = x + side * B / 2; x += side * (B + GAB); return midt; };
      for (const c of side < 0 ? [...vis].reverse() : vis) { const cx = naeste(); saet(b, kort(o, c, `${noegle}~${c}`, cx, y, 'side')); sat.push([c, cx]); }
      if (vis.length < ss.length) saet(b, { slags: 'flere', tekst: `${ss.length - vis.length} søskende mere`, aabner: `s${id}`, noegle: `${noegle}~flere`, x: naeste(), y, w: B });
    }
    foraeldre(b, n, id, y, dybde, noegle, sat);
    return b;
  };

  // Forældrene over en person, og stregerne ned til personen og de søskende, der står ved siden af.
  const foraeldre = (b: Blok, n: TraeKort, id: string, y: number, dybde: number, noegle: string, sidekort: [string, number][]) => {
    const op_ = o.ophav(id);
    n.foraeldre = op_.length > 0;
    n.foraeldreAabne = op_.length > 0 && er('o', id, dybde > 0);
    if (!n.foraeldreAabne) return;
    // Halvsøskendes anden forælder står ved siden af den fælles, i ægteskabernes rækkefølge.
    const anden: Record<string, string[]> = {};
    for (const q of op_) {
      const ms = o.mager(q).map((m) => m.id);
      anden[q] = [...new Set(sidekort.flatMap(([c]) => { const ph = o.ophav(c); return ph.includes(q) ? ph.filter((x) => x !== q && !op_.includes(x)) : []; }))]
        .filter((x) => !op_.slice(0, op_.indexOf(q)).some((tidl) => anden[tidl]?.includes(x))).sort((a, c) => ms.indexOf(a) - ms.indexOf(c));
    }
    const bl = op_.map((q, i) => oppe(q, y - 1, dybde - 1, `${noegle}^${q}`, i === 0 ? -1 : 1, anden[q]));
    const pos = [0], samlet = blok();
    indsaetKontur(samlet, bl[0], 0);
    for (let i = 1; i < bl.length; i++) { pos[i] = Math.max(afstand(samlet, bl[i]), pos[i - 1] + B + PAR); indsaetKontur(samlet, bl[i], pos[i]); }
    const lodret = spor?.lodret?.get(id), li = lodret ? op_.indexOf(lodret) : -1;
    const nul = li >= 0 ? pos[li] : (pos[0] + (pos[1] ?? pos[0])) / 2;
    const px = Object.fromEntries(op_.map((q, i) => [q, pos[i] - nul]));
    bl.forEach((k, i) => indsaet(b, k, pos[i] - nul));
    const [a1, a2] = op_, midt = a2 ? (px[a1] + px[a2]) / 2 : px[a1];
    if (a2) b.streger.push({ slags: 'foraeldre', id: `${a1}|${a2}`, x0: px[a1] + B / 2, x1: px[a2] - B / 2, y: y - 1 });
    const spor_: string[] = [];
    for (const [c, x] of [[id, 0] as [string, number], ...sidekort]) {
      const egne = o.ophav(c), kendte = egne.filter((q) => op_.includes(q)), rest = egne.filter((q) => !op_.includes(q));
      const streg = (fra: string[], x0: number, m: boolean) => {
        const k = fra.join('/'); if (!spor_.includes(k)) spor_.push(k);
        b.streger.push(barnStreg(o, { fra, fraX: Object.fromEntries(fra.map((q) => [q, px[q] ?? x0])), barn: c, x0, x1: x, y: y - 1, midt: m, bus: [0, 12, -12][spor_.indexOf(k) % 3] }));
      };
      const sammen = a2 && kendte.includes(a1) && kendte.includes(a2);
      if (sammen) streg([a1, a2], midt, true);
      for (const q of kendte) {
        if (sammen && (q === a1 || q === a2)) continue;
        const anden_ = rest.find((r) => anden[q].includes(r));
        if (anden_) streg([q, anden_], px[q] + bl[op_.indexOf(q)].mageX[anden_], true); else streg([q], px[q], false);
      }
    }
  };

  const b = nede(midte, 0, ned, '0', []), n0 = b.noder[0] as TraeKort, flok = o.flok(midte), sidekort: [string, number][] = [];
  if (!spor && flok.length > 1) {
    n0.soeskende = o.soeskendeKendt(midte) ? flok.length - 1 : undefined; // søskende, vi har, står der alligevel
    n0.soeskendeAabne = er('s', midte, valg.soeskende ?? true);
    if (n0.soeskendeAabne) {
      const i = flok.indexOf(midte), kortere = flok.length > MAKS + 1 && !alle[`s${midte}`];
      const fra = kortere && i > 3 ? i - 2 : 0, til = kortere && flok.length - i > 4 ? i + 3 : flok.length;
      const saml = (tekst: string, k: string) => { const q = blok(); saet(q, { slags: 'flere', tekst, aabner: `s${midte}`, noegle: `0~${k}`, x: 0, y: 0, w: B }); return q; };
      const samletekst = (k: number, hvor: string) => `${n0.soeskende === undefined ? 'Flere' : k} søskende ${hvor}`; // af et udsnit kan der være flere, end vi har
      const een = (c: string) => nede(c, 0, 0, `0~${c}`, []);
      for (const [c, k] of [...flok.slice(fra, i).reverse().map((c) => [c, een(c)] as const), ...(fra ? [[null, saml(samletekst(fra, 'før'), 'foer')] as const] : [])]) {
        const x = -afstand(k, b); indsaet(b, k, x); if (c) sidekort.push([c, x]);
      }
      for (const [c, k] of [...flok.slice(i + 1, til).map((c) => [c, een(c)] as const), ...(til < flok.length ? [[null, saml(samletekst(flok.length - til, 'efter'), 'efter')] as const] : [])]) {
        const x = afstand(b, k); indsaet(b, k, x); if (c) sidekort.push([c, x]);
      }
    }
  }
  foraeldre(b, n0, midte, 0, op, '0', sidekort);
  return { noder: b.noder, streger: b.streger };
}
function indsaetKontur(a: Blok, b: Blok, dx: number) { for (const [y, [l, r]] of Object.entries(b.kontur)) udvid(a, Number(y), l + dx, r + dx); }

/** Alle veje op fra `fra` til `til`, begge med. Kun gennem personer, der selv har `til` som ane, så vejene ikke eksploderer. */
export function vejeOp(model: FamilieModel, fra: string, til: string, maks = 16): string[][] {
  const naar = new Map<string, boolean>(), ud: string[][] = [];
  const kan = (id: string): boolean => {
    if (id === til) return true;
    const g = naar.get(id);
    if (g !== undefined) return g;
    naar.set(id, false); // en ring i data kan ikke give en uendelig vej
    const r = parentsOf(model, id).some((p) => kan(p.id));
    naar.set(id, r);
    return r;
  };
  const gaa = (sti: string[]) => {
    if (ud.length >= maks) return;
    const id = sti[sti.length - 1];
    if (id === til) { ud.push(sti); return; }
    for (const p of parentsOf(model, id)) if (!sti.includes(p.id) && kan(p.id)) gaa([...sti, p.id]);
  };
  if (model.byId[fra] && model.byId[til] && fra !== til) gaa([fra]);
  const usikker = (v: string[]) => v.slice(1).some((p, i) => !!konfTekst(model.indexes.konfByEdge?.[`${v[i]}|${p}`]));
  return ud.map((v) => ({ v, u: usikker(v) })).sort((a, b) => Number(a.u) - Number(b.u) || a.v.length - b.v.length).map((x) => x.v);
}

/** Linjen op gennem fædrene eller mødrene, så langt den kendes. */
export function foelgLinjen(model: FamilieModel, id: string, koen: 'mand' | 'kvinde'): string[] {
  const v = [id];
  for (;;) {
    const p = parentsOf(model, v[v.length - 1]).find((q) => q.koen === koen);
    if (!p || v.includes(p.id)) return v;
    v.push(p.id);
  }
}

// ── Grene: de nærmeste led er kort, resten er små træer af våben ───────────

/** Ældre led samlet som pladser: række r har op til 2^r, og `i` er pladsen i rækken. Faren står til venstre. */
function pladser(model: FamilieModel, id: string, led: number): GrenPlads[][] {
  const r: GrenPlads[][] = [[{ id, i: 0, af: null, usikker: false }]];
  for (let l = 1; l <= led; l++) {
    r.push(r[l - 1].flatMap((a) => {
      const f = parentsOf(model, a.id).slice(0, 2);
      return f.map((p, k) => ({
        id: p.id, i: a.i * 2 + (f.length > 1 ? k : p.koen === 'kvinde' ? 1 : 0), af: a,
        usikker: !!konfTekst(model.indexes.konfByEdge?.[`${a.id}|${p.id}`]),
      }));
    }));
  }
  return r;
}

const GRENE: Record<string, string> = { m: 'Fars aner', k: 'Mors aner', mm: 'Farfars aner', mk: 'Farmors aner', km: 'Morfars aner', kk: 'Mormors aner' };
/** Grenens navn efter vejen op fra midten, fx »Farmors aner«; kendes et køn ikke, eller er vejen længere, personens eget navn. */
export function grenNavn(model: FamilieModel, vej: readonly string[]): string {
  const k = vej.slice(1).map((id) => { const koen = model.byId[id]?.koen; return koen === 'mand' ? 'm' : koen === 'kvinde' ? 'k' : '?'; }).join('');
  const navn = model.byId[vej[vej.length - 1]]?.name ?? '';
  return GRENE[k] ?? `Aner til ${navn}`;
}

/**
 * Træet med de ældste led samlet i grene. `vej` er vejen op til den åbne gren (kun midten = ingen åben), `op` antal led i alt.
 * På smal skærm står de fire grene to og to.
 */
export function opstilGrene(model: FamilieModel, { vej, op, smal = false }: { vej: readonly string[]; op: number; smal?: boolean }): Opstilling {
  const midte = vej[0], b = blok();
  if (!model.byId[midte]) return { noder: [], streger: [] };
  const o = lavOpslag(model), aaben = vej.length - 1, led = Math.max(op, aaben ? aaben + 3 : 0);
  const rest = led - aaben, fire = smal && !aaben, naer = smal ? 1 : aaben && rest <= 3 ? rest : 2, gemt = rest - naer;
  // Aner med flere forskellige børn på vejen: her mødes to veje.
  const boernAf = new Map<string, Set<string>>();
  for (const a of pladser(model, midte, led).flat()) if (a.af) { if (!boernAf.has(a.id)) boernAf.set(a.id, new Set()); boernAf.get(a.id)!.add(a.af.id); }
  const gren = (id: string, noegle: string, y: number, antalLed: number, x = 0, bund = y * TRIN, medRod = false): TraeGren | null => {
    const pl = pladser(model, id, antalLed);
    if (pl[1].length === 0 && !medRod) return null;
    const ider = [...new Set(pl.slice(1).flat().map((a) => a.id))], faelles = ider.filter((i) => (boernAf.get(i)?.size ?? 0) > 1);
    const usikre = new Set(pl.flat().filter((a) => a.usikker).map((a) => `${a.af!.id}|${a.id}`)).size;
    while (pl.length > 1 && pl[pl.length - 1].length === 0) pl.pop();
    const h = (medRod ? 112 : 78) + (faelles.length || usikre ? 24 : 0) + (pl.length - 1) * TRAE.grenLed;
    return { slags: 'gren', id, noegle: `${noegle}*`, x, y: y - 1, w: smal ? B : Math.max(B, 2 ** (pl.length - 1) * 15 + 10), h, top: bund - h, led: pl.length - 1, medRod, pladser: pl, faelles, usikre };
  };
  const opad = (id: string, y: number, n: number, noegle: string): Blok => {
    const k = blok(), f = o.ophav(id).slice(0, 2);
    saet(k, { ...kort(o, id, noegle, 0, y), top: y * TRIN });
    if (!f.length) return k;
    if (n === 0) { if (gemt > 0 && !fire) { const g = gren(id, noegle, y, gemt); if (g) saet(k, g); } return k; }
    const bl = f.map((q) => opad(q, y - 1, n - 1, `${noegle}^${q}`)), d = bl[1] ? Math.max(afstand(bl[0], bl[1]), B + (fire ? GAB : PAR)) : 0;
    bl.forEach((q, i) => indsaet(k, q, i ? d / 2 : -d / 2));
    const fraX = Object.fromEntries(f.map((q, i) => [q, i ? d / 2 : -d / 2]));
    if (bl[1]) k.streger.push({ slags: 'foraeldre', id: f.join('|'), x0: -d / 2 + B / 2, x1: d / 2 - B / 2, y: y - 1 });
    k.streger.push(barnStreg(o, { fra: f, fraX, barn: id, x0: 0, x1: 0, y: y - 1, midt: f.length > 1 }));
    return k;
  };
  const noegleAf = (i: number) => ['0', ...vej.slice(1, i + 1)].join('^');
  indsaet(b, opad(vej[aaben], -aaben, naer, noegleAf(aaben)), 0);
  // Vejen ned til midten står tættere, så den åbne gren får pladsen.
  const TAET = 104;
  for (let i = aaben - 1; i >= 0; i--) {
    const top = -aaben * TRIN + (aaben - i) * TAET;
    saet(b, { ...kort(o, vej[i], noegleAf(i), 0, -i), top });
    b.streger.push({ ...barnStreg(o, { fra: [vej[i + 1]], fraX: { [vej[i + 1]]: 0 }, barn: vej[i], x0: 0, x1: 0, y: -i - 1, midt: false }), top: [top - TAET + H, top] } as TraeStreg);
  }
  if (fire && gemt > 0) {
    let bund = -TRIN - 26;
    for (const q of [...o.ophav(midte).slice(0, 2)].reverse()) {
      const par = o.ophav(q).slice(0, 2).map((g, i) => gren(g, `0^${q}^${g}`, -2, gemt - 1, (i ? 1 : -1) * (B + GAB) / 2, bund, true)).filter((g): g is TraeGren => !!g);
      par.forEach((g) => saet(b, g));
      if (par.length) bund -= Math.max(...par.map((g) => g.h)) + 18;
    }
  }
  return { noder: b.noder, streger: b.streger };
}

/** Kortets eller grenens overkant i billedet. */
export const nodeTop = (n: TraeNode): number => ('top' in n && n.top != null ? n.top : n.y * TRIN);
export const nodeHoejde = (n: TraeNode): number => (n.slags === 'gren' ? n.h : H);

const OP = ['', 'Forældre', 'Bedsteforældre', 'Oldeforældre', 'Tipoldeforældre', 'Tiptipoldeforældre'];
const NED = ['', 'Børn', 'Børnebørn', 'Oldebørn', 'Tipoldebørn'];
/** Slægtleddets navn set fra midten; 0 er midtens egen generation. */
export const generationsNavn = (y: number): string => (y < 0 ? OP[-y] ?? `${-y - 3}×tipoldeforældre` : y ? NED[y] ?? 'Efterkommere' : '');
