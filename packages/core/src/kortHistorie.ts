// Det, et sted på kortet fortæller: læserens egen forbindelse, slægterne, der mødes der, og godsets ejere gennem tiden.
// Fælles for web og mobil (spec 2026-12-29-web-og-kort-flere-slaegter, spor B; decisions.md 2027-01-02).
import { periodeAnker, type EjerRaekke } from './ejerraekke';
import { konfTekst } from './konfTekst';
import { BEGIVENHED_VERBUM, fletDubletter } from './kortSteder';
import { childrenOf, parentsOf } from './modelTraversering';
import { aneOrd } from './relationship';
import { besiddelsensSlaegter, personSlaegter, slaegtensGeo, type LaeserSlaegt } from './slaegtsvisning';
import { medStort, talord } from './stortTraeTekst';
import type { FamilieModel, Geo, GeoPoint } from './types';

/** led: antal led op. barn: næste person på vejen ned mod udgangspunktet. usikker: et led på vejen er formodet, omstridt eller uenigt. */
export type KredsPerson = { led: number; usikker: boolean; barn: string | null };

/** Personen selv og alle aner på den korteste vej; af lige korte vejes vinder en sikker. */
export function anekreds(model: FamilieModel, id: string): Map<string, KredsPerson> {
  const kreds = new Map<string, KredsPerson>(model.byId[id] ? [[id, { led: 0, usikker: false, barn: null }]] : []);
  for (let raekke = [...kreds.keys()]; raekke.length;) {
    const naeste: string[] = [];
    for (const barn of raekke) {
      const fra = kreds.get(barn)!;
      for (const { id: p } of parentsOf(model, barn)) {
        const kant = `${barn}|${p}`;
        const ny = { led: fra.led + 1, barn, usikker: fra.usikker || !!konfTekst(model.indexes.konfByEdge?.[kant]) || !!model.indexes.udgaveUenigByEdge?.[kant] };
        const gammel = kreds.get(p);
        if (!gammel) naeste.push(p);
        if (!gammel || (gammel.led === ny.led && gammel.usikker && !ny.usikker)) kreds.set(p, ny);
      }
    }
    raekke = naeste;
  }
  return kreds;
}

export type Kortkreds = 'egne' | 'aner' | 'familier';

/** Hvem kortet handler om: personen selv, personens aner eller anerne med deres ægtefæller og børn. */
export function kortkreds(model: FamilieModel, id: string, hvad: Kortkreds): ReadonlySet<string> {
  if (hvad === 'egne') return new Set(model.byId[id] ? [id] : []);
  const ud = new Set(anekreds(model, id).keys());
  if (hvad === 'familier') {
    for (const ane of [...ud]) {
      for (const { id: p } of model.indexes.spousesBy[ane] ?? []) if (p && model.byId[p]) ud.add(p);
      for (const p of childrenOf(model, ane)) ud.add(p.id);
    }
  }
  return ud;
}

/** Kredsens steder og det, den har ejet. */
export function kredsensGeo(geo: Geo, kreds: ReadonlySet<string>, besiddelser: readonly { id: string; ejerIds?: readonly string[] | null }[], model: FamilieModel): Geo {
  const ejede = besiddelser.filter((e) => e.ejerIds?.some((id) => kreds.has(model.canonicalIdById?.[id] ?? id)));
  return slaegtensGeo(geo, kreds, new Set(ejede.map((e) => e.id)));
}

// ── Læserens forbindelse til stedet ────────────────────────────────────────

export type StedForbindelse = { id: string; led: number; usikker: boolean; ord: string; gjorde: string; vej: string[] };
type StedEjer = Pick<EjerRaekke, 'personId' | 'periode'>;

const og = (l: readonly string[]) => (l.length > 1 ? `${l.slice(0, -1).join(', ')} og ${l[l.length - 1]}` : l[0] ?? '');
function aarTekst({ aar: [s] }: GeoPoint): string {
  if (!s) return '';
  if (s.fra != null && s.til != null) return s.fra === s.til ? ` ${s.omtrentlig ? 'omkring' : 'i'} ${s.fra}` : ` mellem ${s.fra} og ${s.til}`;
  return s.fra != null ? ` efter ${s.fra}` : s.til != null ? ` før ${s.til}` : '';
}

/** De personer i kredsen, der har noget med stedet at gøre, nærmeste først, med hvad de gjorde og vejen ned til udgangspunktet. */
export function stedetsForbindelser(model: FamilieModel, kreds: ReadonlyMap<string, KredsPerson>, punkter: readonly GeoPoint[], ejere: readonly StedEjer[]): StedForbindelse[] {
  const gjorde = new Map<string, string[]>();
  const tilfoej = (id: string, tekst: string) => {
    if (!kreds.has(id)) return;
    const l = gjorde.get(id) ?? gjorde.set(id, []).get(id)!;
    if (!l.includes(tekst)) l.push(tekst);
  };
  // Dubletter samles pr. slags, ikke pr. kortlag: fødsel og dåb er to begivenheder.
  const slags = new Set(punkter.map((p) => p.kind).filter((k) => k !== 'estate'));
  for (const p of [...slags].flatMap((k) => fletDubletter(punkter.filter((q) => q.kind === k))).sort((a, b) => (a.aar[0]?.fra ?? a.aar[0]?.til ?? Infinity) - (b.aar[0]?.fra ?? b.aar[0]?.til ?? Infinity) || 0)) {
    const verbum = BEGIVENHED_VERBUM[p.kind];
    const tekst = (p.kind === 'død' ? 'døde her' : `blev ${verbum} her`) + aarTekst(p);
    for (const id of p.personId ? [p.personId] : p.partnere ?? []) tilfoej(id, tekst);
  }
  for (const e of ejere) tilfoej(e.personId, `står som ejer${e.periode ? ` (${e.periode})` : ''}`);
  return [...gjorde].map(([id, l]) => {
    const { led, usikker } = kreds.get(id)!;
    const vej: string[] = [];
    for (let q: string | null = id; q; q = kreds.get(q)?.barn ?? null) vej.unshift(q);
    return { id, led, usikker, ord: led ? aneOrd(led, model.byId[id]?.koen) : '', gjorde: og(l), vej };
  }).sort((a, b) => a.led - b.led || Number(a.usikker) - Number(b.usikker));
}

// ── Slægter, der mødes ─────────────────────────────────────────────────────

/** De slægter, et punkt hører til: personernes egne (en ægtefælles er ikke partnerens) og besiddelsens ejeres. */
export function punktSlaegter(model: FamilieModel, slaegter: readonly LaeserSlaegt[], besiddelser: readonly { id: string; ejerIds?: readonly string[] | null }[]): (p: GeoPoint) => readonly string[] {
  const gods = new Map(besiddelser.map((e) => [e.id, e]));
  const gemt = new Map<string, readonly string[]>();
  const husk = (noegle: string, find: () => readonly string[]) => gemt.get(noegle) ?? gemt.set(noegle, find()).get(noegle)!;
  const person = (id: string) => husk(`p${id}`, () => personSlaegter(model, id, slaegter).map((s) => s.slaegt.slug));
  return (p) => (p.estateId != null ? husk(`g${p.estateId}`, () => besiddelsensSlaegter(gods.get(p.estateId!) ?? {}, model, slaegter).map((s) => s.slug))
    : p.personId ? person(p.personId) : [...new Set((p.partnere ?? []).flatMap(person))]);
}

/** De valgte slægter, der har noget på stedet, i valgets orden. */
export function stedetsSlaegter(punkter: readonly GeoPoint[], slaegterAf: (p: GeoPoint) => readonly string[], valgte: readonly string[]): string[] {
  const fundne = new Set(punkter.flatMap((p) => slaegterAf(p)));
  return valgte.filter((s) => fundne.has(s));
}

/**
 * Våbnene på kortet: de valgte slægter, ellers de slægter, kredsens personer og deres besiddelser oftest hører til. Uden slægter og
 * uden kreds (Alle slægter) er der ingen. `steder` er stedernes punkter; svaret er slægterne og hvert steds egne, i samme orden.
 */
export function kortetsVaaben(
  steder: readonly (readonly GeoPoint[])[], model: FamilieModel, slaegter: readonly LaeserSlaegt[], besiddelser: readonly { id: string; ejerIds?: readonly string[] | null }[],
  valg: { slugs: readonly string[] } | { kreds: ReadonlySet<string> }, maks = 4,
): { slugs: string[]; prSted: string[][] } {
  const kreds = 'kreds' in valg ? valg.kreds : null;
  const kanon = (id: string) => model.canonicalIdById?.[id] ?? id;
  // I en kreds tæller kun kredsens egne: et gods, en ane ejede, får ikke alle andre ejeres våben.
  const egne = kreds ? besiddelser.map((e) => ({ id: e.id, ejerIds: e.ejerIds?.filter((id) => kreds.has(kanon(id))) })) : besiddelser;
  const af = punktSlaegter(model, slaegter, egne);
  const fundne = steder.map((punkter) => new Set((kreds ? punkter.map((p) => (p.partnere ? { ...p, partnere: p.partnere.filter((id) => kreds.has(id)) } : p)) : punkter).flatMap((p) => af(p))));
  let slugs: readonly string[] = 'slugs' in valg ? valg.slugs : [];
  if (kreds) {
    const antal = new Map<string, number>();
    for (const s of fundne) for (const slug of s) antal.set(slug, (antal.get(slug) ?? 0) + 1);
    slugs = [...antal].sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1)).map(([slug]) => slug);
  }
  const viste = slugs.slice(0, maks);
  return { slugs: viste, prSted: fundne.map((s) => viste.filter((slug) => s.has(slug))) };
}

/** Hvad det vil sige, at slægterne mødes her; null, når de ikke gør. `slugs` er stedetsSlaegter. */
export function moedeTekst(punkter: readonly GeoPoint[], slaegterAf: (p: GeoPoint) => readonly string[], slugs: readonly string[]): string | null {
  if (slugs.length < 2) return null;
  const faelles = (p: GeoPoint) => slugs.filter((s) => slaegterAf(p).includes(s)).length;
  const par = punkter.find((p) => p.kind === 'vielse' && (p.partnere?.length ?? 0) > 1 && faelles(p) > 1);
  if (par) return `Gift med hinanden her${aarTekst(par)}`;
  const alle = medStort(slugs.length === 2 ? 'begge' : `alle ${talord(slugs.length)}`);
  const har = (slags: readonly GeoPoint['kind'][]) => slugs.every((s) => punkter.some((p) => slags.includes(p.kind) && slaegterAf(p).includes(s)));
  if (punkter.some((p) => p.kind === 'estate' && faelles(p) === slugs.length)) return `${alle} har ejet godset`;
  if (har(['vielse'])) return `${alle} har vielser her`;
  if (har(['død', 'begravelse', 'bisættelse'])) return `${alle} har døde eller begravede her`;
  if (har(['fødsel', 'dåb'])) return `${alle} har fødsler her`;
  return 'Forskellige begivenheder';
}

// ── Godsets historie ───────────────────────────────────────────────────────

/** fra/til null = ukendt. slaegt null = en ejer uden slægt i Aarbogen; så er `navn` personens. andel: bjælkens bredde, summerer til 1. */
export type GodsPeriode = { fra: number | null; til: number | null; andel: number } & (
  | { slags: 'hul' }
  | { slags: 'ejer'; slaegt: LaeserSlaegt | null; navn: string; personIds: string[] });
export type GodsHistorie = { perioder: GodsPeriode[]; udenAar: number };

const MINDSTE_ANDEL = 0.02;

/**
 * Ejerrækken samlet pr. slægt i tidsorden. Årene er bogens; »†« er ejerens dødsår. Et hul står kun mellem to kendte årstal, for
 * en ukendt slutning er ikke det samme som, at ingen ejede godset.
 */
export function godsHistorie(raekker: readonly EjerRaekke[], model: FamilieModel, slaegter: readonly LaeserSlaegt[]): GodsHistorie {
  const daterede = raekker.flatMap((r) => {
    const a = periodeAnker(r.periode);
    if (!a) return [];
    const til = a.e ?? (r.periode.includes('†') ? model.byId[r.personId]?.died ?? null : null);
    return [{ r, fra: a.s, til: til != null && a.s != null && til < a.s ? null : til }];
  }).sort((a, b) => (a.fra ?? a.til!) - (b.fra ?? b.til!));
  type Uden = GodsPeriode extends infer P ? P extends GodsPeriode ? Omit<P, 'andel'> : never : never;
  const ud: Uden[] = [];
  let slut: number | null = null; // seneste kendte slutning
  let uvis = false; // den forrige ejers slutning er ukendt
  for (const { r, fra, til } of daterede) {
    const slaegt = personSlaegter(model, r.personId, slaegter)[0]?.slaegt ?? null;
    if (!uvis && slut != null && fra != null && fra - slut > 1) ud.push({ slags: 'hul', fra: slut, til: fra });
    const sidste = ud[ud.length - 1];
    if (sidste?.slags === 'ejer' && (slaegt ? sidste.slaegt?.slug === slaegt.slug : !sidste.slaegt && sidste.personIds[0] === r.personId)) {
      sidste.til = til == null || sidste.til == null ? til : Math.max(sidste.til, til);
      if (!sidste.personIds.includes(r.personId)) sidste.personIds.push(r.personId);
    } else ud.push({ slags: 'ejer', slaegt, navn: slaegt?.navn ?? r.navn, personIds: [r.personId], fra, til });
    uvis = til == null;
    if (til != null) slut = Math.max(slut ?? til, til);
  }
  const start = (p: Uden) => p.fra ?? p.til!;
  const laengder = ud.map((p, i) => Math.max(0, (p.til ?? (ud[i + 1] ? start(ud[i + 1]) : start(p))) - start(p)));
  const mindst = MINDSTE_ANDEL * Math.max(1, laengder.reduce((a, b) => a + b, 0));
  const brede = laengder.map((l) => Math.max(l, mindst));
  const ialt = brede.reduce((a, b) => a + b, 0);
  return { perioder: ud.map((p, i) => ({ ...p, andel: brede[i] / ialt })), udenAar: raekker.length - daterede.length };
}

export function godsPeriodeAar({ fra, til }: Pick<GodsPeriode, 'fra' | 'til'>): string {
  return fra == null ? `til ${til}` : til == null ? `fra ${fra}` : fra === til ? String(fra) : `${fra}–${til}`;
}
