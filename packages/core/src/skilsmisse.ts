// Skilsmisse-indeks: hvilke familier (ægteskaber) der er opløst, og hvornår. Nøglen er family-id'et UDEN »f«.
// Tre tilstande for et par: skilt (Skilsmisse), ikke skilt (null) og ukendt (undefined, når opslaget ikke er hentet
// eller fejlede) — ukendt må aldrig vises som »ikke skilt« (fail-closed).
import type { Udgave } from './editionFacts';
import { udgaveNoteTekst } from './faktaVisning';
import { datoTeksterUenige, fmtDagDato, udgaveForKilder, type ParKilder } from './vielse';
import type { FamilieModel } from './types';

export type Skilsmisse = { dateMin: string | null; dateMax: string | null };
export type Skilsmisser = Record<string, Skilsmisse>;

type Id = number | string;

// Sammenstiller fact (familie, skilsmisse) → conclusion (valgt påstand) → assertion (datoer). FAIL-CLOSED: hver familie
// med et skilsmisse-fakta er skilt, også når konklusionen ikke er afklaret, eller påstanden mangler eller er skjult —
// så er datoen blot ukendt. Datoer kommer kun fra en afklaret konklusions valgte påstand (status mangler = afklaret,
// når kalderen allerede har filtreret), og en dateret familie overskrives ikke af et udateret fakta.
export function byggSkilsmisser(
  facts: readonly { id: Id; subjekt_id: Id }[],
  konkl: readonly { target_id: Id; valgt_assertion_id: Id | null; status?: string | null }[],
  assertions: readonly { id: Id; date_min: string | null; date_max: string | null }[],
): Skilsmisser {
  const familieByFact = new Map(facts.map((f) => [String(f.id), String(f.subjekt_id)]));
  const assertionById = new Map(assertions.map((a) => [String(a.id), a]));
  const ud: Skilsmisser = {};
  for (const fam of familieByFact.values()) ud[fam] = { dateMin: null, dateMax: null };
  for (const c of konkl) {
    if (c.status != null && c.status !== 'afklaret') continue;
    const fam = familieByFact.get(String(c.target_id));
    const a = c.valgt_assertion_id == null ? undefined : assertionById.get(String(c.valgt_assertion_id));
    if (!fam || !a) continue;
    const dato = { dateMin: a.date_min ?? null, dateMax: a.date_max ?? null };
    if (dato.dateMin != null || dato.dateMax != null || (ud[fam].dateMin == null && ud[fam].dateMax == null)) ud[fam] = dato;
  }
  return ud;
}

// Ét opslag pr. model (#860 R39-17): præsenslisten spørger for hvert par og må ikke gennemløbe alle familier hver gang.
const parOpslag = new WeakMap<FamilieModel, Map<string, Skilsmisse>>();
const parNoegle = (a: string, b: string) => (a < b ? `${a}|${b}` : `${b}|${a}`);

// Parrets skilsmisse: den første skilte familie parret har (samme par kan stå i flere familier, fx samme_som-kopier).
// Parret er uordnet. undefined = ukendt, null = ikke skilt.
export function parSkilsmisse(model: FamilieModel, a: string, b: string): Skilsmisse | null | undefined {
  const s = model.skilsmisser;
  if (s == null) return undefined;
  // unionById bærer id'er før samme_som-foldning; sammenlign på kanoniske id'er.
  const canon = (id: string) => model.canonicalIdById?.[id] ?? id;
  let opslag = parOpslag.get(model);
  if (!opslag) {
    opslag = new Map();
    for (const u of Object.values(model.indexes.unionById)) {
      const hit = u.id.startsWith('f') && u.p2 != null ? s[u.id.slice(1)] : undefined;
      if (!hit) continue;
      const par = parNoegle(canon(u.p1), canon(u.p2!));
      if (!opslag.has(par)) opslag.set(par, hit);
    }
    parOpslag.set(model, opslag);
  }
  return opslag.get(parNoegle(canon(a), canon(b))) ?? null;
}

// Noter om andre udgavers uenige skilsmissedato for samme par (»DAA 1939 skriver: skilt 1883«), pr. ægtefælle. Den viste
// dato er parSkilsmisses; kendes dens udgave ikke, skrives ingen note. aegteskaber er personens familier i alle udgaver.
export function skilsmisseNoterPrAegtefaelle(
  model: FamilieModel,
  personId: string,
  aegteskaber: readonly { spouseId: string | null; familyId: string }[],
  udgaver: readonly Udgave[],
  kilder: Record<string, ParKilder>,
): Record<string, string[]> {
  const ud: Record<string, string[]> = {};
  const udgaveFor = (fam: string) => udgaveForKilder(kilder[fam]?.skilsmisse ?? [], udgaver);
  for (const spouse of new Set(aegteskaber.map((a) => a.spouseId))) {
    const vist = spouse == null ? null : parSkilsmisse(model, personId, spouse);
    if (spouse == null || !vist) continue;
    const familier = aegteskaber.filter((a) => a.spouseId === spouse).map((a) => a.familyId);
    const hoved = familier.filter((f) => model.skilsmisser?.[f] === vist).map(udgaveFor)[0];
    if (!hoved) continue;
    const prUdgave = new Map<number, { udgave: Udgave; datoer: string[] }>();
    for (const f of familier) {
      const s = model.skilsmisser?.[f];
      const u = udgaveFor(f);
      if (!s || !u || u.rang === hoved.rang || !datoTeksterUenige(fmtSkilt(vist, 'dag'), fmtSkilt(s, 'dag'))) continue;
      const n = prUdgave.get(u.rang) ?? { udgave: u.udgave, datoer: [] };
      if (!n.datoer.includes(fmtSkilt(s, 'dag'))) n.datoer.push(fmtSkilt(s, 'dag'));
      prUdgave.set(u.rang, n);
    }
    const noter = [...prUdgave].sort((a, b) => a[0] - b[0]).map(([, n]) => udgaveNoteTekst({ art: 'skriver', udgave: n.udgave, vaerdier: n.datoer }));
    if (noter.length) ud[spouse] = noter;
  }
  return ud;
}

const AAR = /^(\d{3,4})-/;

// »skilt 12. okt. 1901« (dag), »skilt 1901« (år) eller »skilt«. Dag kun når begge ender er samme dag; år når begge
// ender er samme år; ellers (ukendt eller spredt dato) blot »skilt«.
export function fmtSkilt(s: Skilsmisse, form: 'dag' | 'aar' | 'ord'): string {
  if (form === 'ord' || !s.dateMin || !s.dateMax) return 'skilt';
  if (form === 'dag' && s.dateMin === s.dateMax) {
    const dag = fmtDagDato(s.dateMin);
    if (dag) return `skilt ${dag}`;
  }
  const a = AAR.exec(s.dateMin);
  const b = AAR.exec(s.dateMax);
  return a && b && a[1] === b[1] ? `skilt ${Number(a[1])}` : 'skilt';
}
