// Søgningens rene regler (webredesign fase 6b, tegningen »Søgeresultater (web)«): match og fremhævning, levetid,
// filtre og forslag til stavemåder. Flyttet fra web/src/data/soeg.ts (mobil-paritet, bid 9), så web og mobil søger
// ens; adressens grammatik (soegFiltre/soegSti) bliver i web.
import { compareDanish } from './collation';
import { aarSpaend } from './fields';
import { andreNavne } from './navneformer';
import { foldToken } from './navnevarianter';
import { linjeNavnFor } from './slaegtskab';
import { kanoniskeLinjer, kanoniskLinje } from './lineage';
import { UDEN_NAVN, UNAVNGIVET_BARN } from './personNavn';
import { modelForSlaegt, slaegtIdAfNoegle } from './slaegtsregister';
import { besiddelsensSlaegter, type LaeserSlaegt } from './slaegtsvisning';
import type { AppPerson, Model } from './types';

// Den del af en besiddelse, søgningen bruger (web's EstateItem og mobilens EstateListEntry har begge felterne).
export type SoegGods = { id: string; navn: string; slags: string; ownerCount: number; ejerIds?: readonly string[] | null };

export type SoegType = 'alt' | 'personer' | 'besiddelser';
export type SoegSort = 'match' | 'navn' | 'foedt';
export type SoegFiltre = {
  q: string; type: SoegType;
  slaegter: readonly string[]; // de valgte slægters slug; tom = alle
  linje: string | null;
  fra: number | null; til: number | null; // levetid, hele år
  sort: SoegSort; bm: boolean;
};
export const STANDARD_FILTRE: SoegFiltre = { q: '', type: 'alt', slaegter: [], linje: null, fra: null, til: null, sort: 'match', bm: false };

export type Maerke = [number, number]; // [start, slut) i navnet
type Ramt = { rang: number; maerker: Maerke[] };

const ORD = /[\s,.()[\]-]+/;
const ordAf = (s: string) => s.toLowerCase().split(ORD).filter(Boolean);
// Første forekomst, helst i begyndelsen af et ord.
function forekomst(navn: string, t: string): number {
  let i = navn.indexOf(t);
  let foerste = i;
  while (i > 0 && !ORD.test(navn[i - 1])) i = navn.indexOf(t, i + 1);
  return i >= 0 ? i : foerste;
}

// Match af et navn. Rang: 0 navnet begynder med søgeordet, 1 et ord gør, 2 navnet indeholder det, 3 alle søgeordene
// står i navnet, 4 kun ens efter stavemåde-foldning (Detlev/Detlef, Reventlov/Reventlow). Kun bogstavret
// genfundne søgeord fremhæves; et foldet match vises uden fremhævning.
export function matchNavn(navn: string, q: string): Ramt | null {
  const n = navn.toLowerCase();
  const s = q.trim().toLowerCase();
  if (!s) return { rang: 0, maerker: [] };
  if (n.includes(s)) {
    const i = forekomst(n, s);
    return { rang: i === 0 ? 0 : !ORD.test(n[i - 1]) ? 2 : 1, maerker: [[i, i + s.length]] };
  }
  const toks = ordAf(s);
  const maerker: Maerke[] = [];
  for (const t of toks) {
    if (!n.includes(t)) { maerker.length = 0; break; }
    const i = forekomst(n, t);
    maerker.push([i, i + t.length]);
  }
  if (maerker.length === toks.length && toks.length > 0) return { rang: 3, maerker: maerker.sort((a, b) => a[0] - b[0]) };
  const navnFold = ordAf(n).map(foldToken);
  const qFold = toks.map(foldToken);
  if (qFold.length && qFold.every((t) => navnFold.some((w) => w.startsWith(t)))) return { rang: 4, maerker: [] };
  return null;
}

// Titler og småord, man siger foran eller i et navn, men som ikke er en del af det i Aarbogen (»grev Christian Ditlev«).
const TITLER = new Set(['grev', 'greve', 'grevinde', 'lensgreve', 'lensgrevinde', 'rigsgreve', 'rigsgrevinde', 'komtesse', 'comtesse',
  'baron', 'baronesse', 'friherre', 'friherreinde', 'hr', 'herr', 'fru', 'frøken', 'frk', 'von', 'af', 'til', 'de']);
const kunTitler = (s: string) => { const o = ordAf(s); return o.length > 0 && o.every((t) => TITLER.has(t)); };
const UDEN_TITEL = 5; // træf, der kun findes uden titlen, kommer efter alle andre (matchNavn giver 0-4)

// Match af en persons navn: som matchNavn, men en titel i søgeordet spærrer ikke. Først prøves søgeordet, som det står; en
// titel skal da begynde et ord i navnet (»hr« er ikke »Christian«, men »otto de« er på vej mod »Otto Detlef«). Ellers prøves det uden titlerne. Gælder ikke godser og
// steder, hvor »til« og »af« kan være en del af navnet.
export function matchPersonnavn(navn: string, q: string): Ramt | null {
  const titler = ordAf(q).filter((t) => TITLER.has(t));
  if (!titler.length || kunTitler(q)) return matchNavn(navn, q);
  const navneord = ordAf(navn);
  const direkte = titler.every((t) => navneord.some((o) => o.startsWith(t))) ? matchNavn(navn, q) : null;
  if (direkte) return direkte;
  const m = matchNavn(navn, q.split(/\s+/).filter((o) => !kunTitler(o)).join(' '));
  return m && { ...m, rang: m.rang + UDEN_TITEL };
}

// Som matchPersonnavn; rammer navnet ikke bogstavret, prøves det også med slægtens andre skrivemåder, og det bedste træf tæller. Intet fremhæves
// da, for ordet står ikke i navnet.
type Navnemodel = Parameters<typeof andreNavne>[0];
function matchPerson(model: Navnemodel, p: AppPerson, q: string): Ramt | null {
  let bedst = matchPersonnavn(p.name, q);
  if (bedst && bedst.rang < 4) return bedst;
  for (const navn of andreNavne(model, p.id, p.name)) {
    const m = matchPersonnavn(navn, q);
    if (m && (!bedst || m.rang < bedst.rang)) bedst = { rang: m.rang, maerker: [] };
  }
  return bedst;
}

// Levetidens spænd i hele år: fra det tidligste mulige fødselsår til det seneste mulige dødsår. En usikker dato
// tæller i hele sin bredde (»† 1406/1410« → 1410). Mangler det ene endepunkt, regnes et menneskeliv (100 år) fra
// det andet, så en person med kun dødsår 1708 rører 1608–1708. Uden årstal: null (kan ikke placeres i en periode).
// »ca. 1660« er ét år; bogen siger ikke, hvor bredt »ca.« er.
export const LIVSLAENGDE = 100;
type Leveaar = { born: number | null; died: number | null; foedtSpaend?: [number, number] | null; doedSpaend?: [number, number] | null };
export function levetid(p: Leveaar): [number, number] | null {
  const f = p.foedtSpaend ?? (p.born != null ? [p.born, p.born] : null);
  const d = p.doedSpaend ?? (p.died != null ? [p.died, p.died] : null);
  const lo = f?.[0] ?? (d ? d[0] - LIVSLAENGDE : null);
  const hi = d?.[1] ?? (f ? f[1] + LIVSLAENGDE : null);
  return lo == null || hi == null ? null : [lo, hi];
}
export function roererPerioden(p: Leveaar, fra: number | null, til: number | null): boolean | null {
  if (fra == null && til == null) return true;
  const s = levetid(p);
  if (!s) return null;
  return (til == null || s[0] <= til) && (fra == null || s[1] >= fra);
}

// Årstal i søgeordet (#444, projektejeren 3/12): »reventlow 1748« betyder født eller død 1748 — sådan skelner man to
// med samme navn. Et ord på 3-4 cifre er et årstal, ikke en del af navnet; flere årstal skal alle rammes (født det
// ene, død det andet). En usikker dato rammer i hele sin bredde (»1747/49« rammer 1748). Levede-i-perioden er fra/til.
// Årstallet må stå, som man skriver det (#820, R38-09): »f. 1751«, »født ca. 1751«, »*1751 †1801«, »1751-1801«, »(1751)«.
// Mærket foran smides væk; »d. y.« og andre ord i navnet røres ikke, fordi et mærke kun læses lige foran et årstal.
const AARSSPAEND = /(^|\D)(\d{3,4})\s*[-–—−/]\s*(?=\d{3,4}(?!\d))/g;
const AARSTAL = /(^|[\s,;(]|(?=[*†]))(?:(?:født|fødte|døde|død|circa|ca|omkring|omkr|efter|før|senest|nævnes|nævnt|f|d|o|i)(?:\.\s*|\s+)|[*†]\s*)*(\d{3,4})(?=$|[\s,;.)?*†])/gi;
export function delAarstal(q: string): { navn: string; aar: number[] } {
  const aar: number[] = [];
  const rest = q.trim().replace(AARSSPAEND, '$1$2 ').replace(AARSTAL, (_hele, foran: string, a: string) => { aar.push(Number(a)); return `${foran} `; });
  if (!aar.length) return { navn: q.trim().split(/\s+/).filter(Boolean).join(' '), aar };
  // Tegn, der hørte til årstallet, står nu alene (»Prøvesen, « eller »( )«).
  const navn = rest.split(/\s+/).map((o) => o.replace(/^[,;(]+|[,;)]+$/g, '')).filter((o) => /[^\s.,;:()*†?–—−/-]/.test(o)).join(' ');
  return { navn, aar };
}
const rammerAar = (aar: number, spaend: [number, number] | null | undefined, enkelt: number | null) =>
  spaend ? spaend[0] <= aar && aar <= spaend[1] : enkelt === aar;
// Uden livsdatoer viser listen »Nævnes 1363«; så er det det årstal, læseren kan søge på.
export function foedtEllerDoed(p: Leveaar & { floruit?: string | null }, aar: number): boolean {
  if (p.floruit && levetid(p) == null) return rammerAar(aar, aarSpaend(p.floruit), null);
  return rammerAar(aar, p.foedtSpaend, p.born) || rammerAar(aar, p.doedSpaend, p.died);
}

// Overskriften, når intet er fundet — fælles for web og mobil (#444). Et årstal i søgeordet står ikke i »hedder«
// (»Ingen hedder »reventlow 1760««), men som det, det betyder: født eller død det år.
export function ingenTitel(f: SoegFiltre): string {
  if (!f.q.trim()) return 'Ingen passer til afgrænsningen';
  const { navn, aar } = delAarstal(f.q);
  const ingen = f.type === 'besiddelser' ? 'Ingen besiddelse' : f.type === 'personer' ? 'Ingen person' : 'Ingen';
  const aarTekst = `født eller død ${aar.join(' og ')}`;
  if (!aar.length) return `${ingen} hedder »${navn}«`;
  if (!navn) return `${ingen} er ${aarTekst}`;
  return `${ingen} hedder »${navn}« og er ${aarTekst}`;
}
// Til læsere, der ikke ser levende (gæster og medlemmer i prøveversionen; kun redaktører ser dem): et tomt
// resultat kan skyldes, at personen er nulevende og skjult (#444, ordlyd godkendt af projektejeren 3/12).
export const LEVENDE_SKJULT_TEKST = 'Nulevende personer vises ikke offentligt.';
// Kun i »Er vi i familie?« (#820, R38-03): dér er en afdød forælder vejen videre; på Min side vælger man sig selv.
export const BEGYND_MED_AFDOED = 'Begynd med en afdød forælder, bedste- eller oldeforælder.';

export type PersonRaekke = {
  id: string; name: string; years: string; title: string; born: number | null;
  linje: string | null; maerker: Maerke[]; rang: number;
};
export type GodsRaekke = { id: string; navn: string; slags: string; ejere: number; maerker: Maerke[]; rang: number };
export type SlaegtTraef = { slaegt: LaeserSlaegt; maerker: Maerke[]; rang: number };
export type SoegResultat = {
  slaegter: SlaegtTraef[]; personer: PersonRaekke[]; godser: GodsRaekke[];
  udenAar: number; // personer, der matcher alt andet, men ikke kan placeres i perioden
};

const sortér = <R extends { rang: number }>(rows: R[], sort: SoegSort, navn: (r: R) => string, born: (r: R) => number | null) =>
  rows.sort((a, b) =>
    sort === 'foedt' ? (born(a) ?? 99999) - (born(b) ?? 99999) || compareDanish(navn(a), navn(b))
      : sort === 'match' ? a.rang - b.rang || compareDanish(navn(a), navn(b))
        : compareDanish(navn(a), navn(b)));

/** Personerne i de valgte slægter: dem, hver slægts forside tæller (også ægtefæller uden egen slægt). null = alle. */
export function valgtePersoner(model: Model, valgte: readonly string[], slaegter: readonly LaeserSlaegt[]): ReadonlySet<string> | null {
  const fundne = slaegter.filter((s) => valgte.includes(s.slug));
  if (valgte.length === 0 || (fundne.length > 0 && slaegter.length === 1)) return null; // én synlig slægt deles ikke op
  return new Set(fundne.flatMap((s) => (s.id == null ? [] : modelForSlaegt(model, s.id).persons.map((p) => p.id))));
}

/** Slægterne, filtret gælder: de valgte, ellers den valgte linjes (et link fra før slægtsvalget har kun linjen). */
export function valgteSlaegter(model: Pick<Model, 'lineage'> | null, f: SoegFiltre, slaegter: readonly LaeserSlaegt[]): readonly string[] {
  if (f.slaegter.length || !f.linje) return f.slaegter;
  const id = slaegtIdAfNoegle(kanoniskLinje(model?.lineage, f.linje));
  return slaegter.filter((s) => id != null && s.id === id).map((s) => s.slug);
}

// Så mange slægter kan vælges direkte; er der flere, skriver man for at finde dem.
export const MAKS_SLAEGTSVALG = 8;
/** Slægterne at vælge imellem. Er der mange, står de valgte først, så de altid kan ses; `flere` er dem, der ikke er plads til. */
export function slaegtsvalg<S extends LaeserSlaegt>(slaegter: readonly S[], valgte: readonly string[], tekst: string): { vist: readonly S[]; flere: number } {
  if (slaegter.length <= MAKS_SLAEGTSVALG) return { vist: slaegter, flere: 0 };
  const erValgt = (s: S) => valgte.includes(s.slug);
  const fundne = slaegter.filter((s) => !erValgt(s) && matchNavn(s.navn, tekst));
  return { vist: [...slaegter.filter(erValgt), ...fundne.slice(0, MAKS_SLAEGTSVALG)], flere: Math.max(0, fundne.length - MAKS_SLAEGTSVALG) };
}

// »NN«, »N. N.«, »Anna«, »(Søn)«: et navn, der ikke kan skille to personer ad.
const kortNavn = (navn: string) =>
  navn === UDEN_NAVN || navn === UNAVNGIVET_BARN || ordAf(navn).filter((o) => !TITLER.has(o) && o !== 'n' && o !== 'nn').length <= 1;
/** Hvor en person med et kort navn hører til: »gift med …«, ellers »barn af …« eller »forælder til …«. Nævner kun personer i modellen. */
export function hoererTil(model: Pick<Model, 'byId' | 'indexes'>, id: string): string | null {
  const { spousesBy, parentsByChild, childIdx } = model.indexes;
  if (!kortNavn(model.byId[id]?.name ?? '')) return null;
  const foerste = (ider: Iterable<string | null>) => [...ider].map((x) => (x == null ? undefined : model.byId[x]?.name)).find((n) => n && !kortNavn(n));
  const aegtefaelle = foerste((spousesBy[id] ?? []).map((s) => s.id));
  if (aegtefaelle) return `gift med ${aegtefaelle}`;
  const forael = foerste(parentsByChild[id] ?? []);
  if (forael) return `barn af ${forael}`;
  const barn = foerste(childIdx[id] ?? []);
  return barn ? `forælder til ${barn}` : null;
}

// slaegter: dem, læseren kan se. De bruges til slægtsvalget og er selv med i resultatet.
export function soeg(model: Model, estates: readonly SoegGods[], f: SoegFiltre, bogmaerker?: ReadonlySet<string>, slaegter: readonly LaeserSlaegt[] = []): SoegResultat {
  const personer: PersonRaekke[] = [];
  const iSlaegterne = valgtePersoner(model, f.slaegter, slaegter);
  let udenAar = 0;
  // Linjefiltret er kanonisk (slutreview I-1): en chip for »Den holstenske linje« finder personer fra alle udgaver; en
  // ældre udgavenøgle i et delt link filtrerer som sin kanoniske linje.
  const linje = f.linje ? kanoniskLinje(model.lineage, f.linje) : null;
  const { navn: q, aar } = delAarstal(f.q);
  for (const p of model.persons) {
    // Et delt link med bm=1 hos en læser uden bogmærker: filteret gælder ikke (ellers en tom side uden forklaring).
    if (f.bm && bogmaerker && !bogmaerker.has(p.id)) continue;
    if (iSlaegterne && !iSlaegterne.has(p.id)) continue;
    if (linje && !kanoniskeLinjer(model.lineage, p.id).includes(linje)) continue;
    const m = matchPerson(model, p, q);
    if (!m) continue;
    if (!aar.every((a) => foedtEllerDoed(p, a))) continue;
    const r = roererPerioden(p, f.fra, f.til);
    if (r === null) { udenAar++; continue; }
    if (!r) continue;
    personer.push({ id: p.id, name: p.name, years: p.years, title: p.title, born: p.born, linje: linjeNavnFor(model, p.id), maerker: m.maerker, rang: m.rang });
  }
  // Godser kender hverken linje, levetid eller bogmærker; filtrerer man på dem, søges der kun i personer. Uden
  // søgeord er siden personregistret (Personer i hovedmenuen); godserne kommer kun med, når man vælger dem.
  // Et årstal i søgeordet gælder også kun personer (#444).
  const kunPersoner = (f.bm && !!bogmaerker) || f.linje != null || f.fra != null || f.til != null || aar.length > 0;
  const godser: GodsRaekke[] = [];
  if (!kunPersoner && (q !== '' || f.type === 'besiddelser')) {
    for (const e of estates) {
      if (iSlaegterne && !besiddelsensSlaegter(e, model, slaegter).some((s) => f.slaegter.includes(s.slug))) continue;
      const m = matchNavn(e.navn, q);
      if (m) godser.push({ id: e.id, navn: e.navn, slags: e.slags, ejere: e.ownerCount, maerker: m.maerker, rang: m.rang });
    }
  }
  // Slægterne selv, når man søger i alt; også på deres andre skrivemåder, som da ikke fremhæves.
  const fundneSlaegter: SlaegtTraef[] = [];
  if (!kunPersoner && f.type === 'alt' && f.slaegter.length === 0 && q !== '') {
    for (const slaegt of slaegter) {
      const m = matchNavn(slaegt.navn, q);
      const andet = (model.navneformer?.[slaegt.id ?? ''] ?? []).flatMap((n) => matchNavn(n, q)?.rang ?? []);
      if (m || andet.length) fundneSlaegter.push({ slaegt, maerker: m?.maerker ?? [], rang: m?.rang ?? Math.min(...andet) });
    }
  }
  return {
    slaegter: sortér(fundneSlaegter, 'match', (r) => r.slaegt.navn, () => null),
    personer: sortér(personer, f.sort, (r) => r.name, (r) => r.born),
    godser: sortér(godser, f.sort === 'foedt' ? 'navn' : f.sort, (r) => r.navn, () => null),
    udenAar,
  };
}

// Personvælgernes liste (web og mobil, #820): samme match og årstal som søgesiden. Uden søgeord alle i alfabetisk orden.
// Ens navne står efter fødeår (ellers dødsår), så de kan skelnes; uden årstal sidst.
export function personTraef<P extends AppPerson>(model: { persons: readonly P[] } & Navnemodel, q: string): P[] {
  const { navn, aar } = delAarstal(q);
  const ramte: { p: P; rang: number }[] = [];
  for (const p of model.persons) {
    const m = matchPerson(model, p, navn);
    if (m && aar.every((a) => foedtEllerDoed(p, a))) ramte.push({ p, rang: m.rang });
  }
  const ordenAar = (p: P) => p.born ?? p.died ?? 99999;
  return ramte.sort((a, b) => a.rang - b.rang || compareDanish(a.p.name, b.p.name) || ordenAar(a.p) - ordenAar(b.p)).map((r) => r.p);
}

export type PersonForslag = { id: string; name: string; years: string; linje: string | null };
// Webbens vælger. iAlt er alle, der passer, så læseren kan få at vide, at listen er afkortet. Loftet er langt over den
// største gruppe med samme navn (22 i dag); en person uden årstal kan ikke skilles ud på andet end at stå i listen.
export const MAKS_FORSLAG = 100;
export function personForslag(model: Model, q: string, n = MAKS_FORSLAG): { forslag: PersonForslag[]; iAlt: number } {
  if (!q.trim()) return { forslag: [], iAlt: 0 };
  const alle = personTraef(model, q);
  return { iAlt: alle.length, forslag: alle.slice(0, n).map((p) => ({ id: p.id, name: p.name, years: p.years, linje: linjeNavnFor(model, p.id) })) };
}

// Afstand mellem to ord (Levenshtein), til stavemåde-forslag.
function afstand(a: string, b: string): number {
  const d = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) {
    let diag = d[0];
    d[0] = i;
    for (let j = 1; j <= b.length; j++) {
      const op = d[j];
      d[j] = Math.min(d[j] + 1, d[j - 1] + 1, diag + (a[i - 1] === b[j - 1] ? 0 : 1));
      diag = op;
    }
  }
  return d[b.length];
}

// Andre stavemåder af søgeordet: ord fra navnene, der ligner et søgeord (højst én fejl pr. fire bogstaver, mindst
// én), men som søgningen ikke allerede rammer (ikke samme ord, ikke ens efter foldning, ikke indeholder søgeordet).
// Bruges som »Mente du …?«, når intet findes, og som »Andre stavemåder«, når noget findes: »Reventlow« ↔ »Reventlou«.
// Et søgeord, der intet navn rammer, skiftes først ud (»Otto Revenlow« → »Otto Reventlow«); ellers det første med
// naboer. Ord under fem bogstaver får ingen naboer: én fejl i »Otto« eller »Ida« er et andet navn, ikke en stavemåde.
// Højst tre forslag.
// Et par, hvor kun det ene ord ender på -a/-e, er typisk to navne (Christian/Christina, Benedict/Benedicte), ikke
// to stavemåder af ét; de foreslås ikke.
export const MIN_STAVEORD = 5;
const kvindeEndelse = (w: string) => /[ae]$/.test(w);
// Review 37 Y7: ordbogen (ord → som i bogen, plus den foldede form) bygges én gang pr. model, ikke ved hvert
// tastetryk. stavemaader tager både en færdig ordbog og (som før) en navneliste.
export type Staveordbog = { ord: ReadonlyMap<string, string>; foldet: ReadonlyMap<string, string> };
export function byggStaveordbog(navne: readonly string[]): Staveordbog {
  const ord = new Map<string, string>(); // lille → som i bogen
  for (const navn of navne) for (const w of navn.split(ORD)) if (w.length >= 3 && !ord.has(w.toLowerCase())) ord.set(w.toLowerCase(), w);
  const foldet = new Map<string, string>();
  for (const k of ord.keys()) foldet.set(k, foldToken(k));
  return { ord, foldet };
}
export function stavemaader(kilde: readonly string[] | Staveordbog, q: string, n = 3): string[] {
  const toks = q.trim().split(/\s+/).filter(Boolean);
  if (!toks.length) return [];
  const { ord: ordbog, foldet } = Array.isArray(kilde) ? byggStaveordbog(kilde) : (kilde as Staveordbog);
  const rammer = (t: string) => { const tf = foldToken(t); for (const k of ordbog.keys()) if (k.includes(t) || foldet.get(k)!.startsWith(tf)) return true; return false; };
  const raekkefoelge = toks.map((t, i) => ({ i, ingen: !rammer(t.toLowerCase()) })).sort((a, b) => Number(b.ingen) - Number(a.ingen) || a.i - b.i).map((x) => x.i);
  for (const i of raekkefoelge) {
    if (toks[i].length < MIN_STAVEORD) continue;
    const lt = toks[i].toLowerCase();
    if (kunTitler(lt) || /\d/.test(lt)) continue; // »greve« er ikke en stavemåde af Grete, og et årstal er ikke et navn
    const tf = foldToken(lt);
    const max = Math.max(1, Math.floor(lt.length / 4));
    const naboer = [...ordbog.entries()]
      .filter(([k]) => k !== lt && !k.includes(lt) && foldet.get(k) !== tf && kvindeEndelse(k) === kvindeEndelse(lt))
      .map(([k, v]) => ({ v, d: afstand(lt, k) }))
      .filter((x) => x.d <= max)
      .sort((a, b) => a.d - b.d || compareDanish(a.v, b.v))
      .slice(0, n);
    if (naboer.length) return naboer.map((x) => toks.map((t, j) => (j === i ? x.v : t)).join(' '));
  }
  return [];
}
