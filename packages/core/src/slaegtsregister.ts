// Flere slægter i samme register (docs/superpowers/specs/2026-12-25-flere-slaegter-visning-design.md). Rene regler:
// hvilke slægter en bruger ser, hvilke personer der hører til en slægts sider, og en models visning af kun de synlige.
import { erTekniskLinje } from './lineage';
import { lineageIdAfNoegle } from './adelsnavn';
import { sammeSlaegtsnavn } from './slaegtsnavn';
import type { UdenLinjeRaekke } from './slaegtSamlet';
import type { FamilieModel, Lineage, LinjeEntry, Model, SourceRef } from './types';

/** En række fra tabellen `slaegt`. */
export type SlaegtRaekke = { id: number | string; navn: string | null; slug: string | null; sorteringsnavn?: string | null; status?: string | null };
export type RegisterSlaegt = { id: string; slug: string; navn: string; sorteringsnavn: string; ikkeUdgivet: boolean };

// Udgivelsen sætter en ny slægt til `historical`. Enhver anden status, også en ny ukendt, er skjult for læsere.
const UDGIVET: ReadonlySet<string> = new Set(['active', 'historical']);
export const erUdgivetSlaegt = (status: string | null | undefined): boolean => UDGIVET.has(status ?? '');

/**
 * De slægter, brugeren kan se, alfabetisk. Redaktøren ser også dem, der ikke er udgivet (`inactive`). `null`: svaret kan
 * ikke bruges — listen er tom eller mangler standardslægten — og det er en fejl, ikke et tomt register.
 */
export function synligeSlaegter(raekker: readonly SlaegtRaekke[], redaktoer: boolean, standardSlug: string): RegisterSlaegt[] | null {
  const ud: RegisterSlaegt[] = [];
  for (const r of raekker) {
    const udgivet = erUdgivetSlaegt(r.status);
    if (!r.slug || !r.navn || !(udgivet || (redaktoer && r.status === 'inactive'))) continue;
    ud.push({ id: String(r.id), slug: r.slug, navn: r.navn, sorteringsnavn: r.sorteringsnavn?.trim() || r.navn, ikkeUdgivet: !udgivet });
  }
  if (!ud.some((s) => s.slug === standardSlug)) return null;
  return ud.sort((a, b) => a.sorteringsnavn.localeCompare(b.sorteringsnavn, 'da') || a.navn.localeCompare(b.navn, 'da'));
}

/** Slægtens id i en linjenøgle (`slaegt:<id>:lineage:…`); null for rå koder og tekniske nøgler. */
export function slaegtIdAfNoegle(key: string): string | null {
  return /^slaegt:([^:]+):/.exec(key)?.[1] ?? null;
}

type RodRaekke = { id?: number | string | null; slaegt_id?: number | string | null; slaegtsnavn?: string | null; parent_lineage_id?: number | string | null };

/** Slægtsrødderne: slægtens id → dens rod-række (den uden ophav), med linjens id og navnet. */
export function slaegtsroedder(rows: readonly RodRaekke[]): Record<string, { id: string; navn: string }> {
  const ud: Record<string, { id: string; navn: string }> = {};
  for (const r of rows) {
    if (r.slaegt_id == null || r.parent_lineage_id != null || !r.slaegtsnavn?.trim()) continue;
    const s = String(r.slaegt_id), id = Number(r.id) || 0;
    if (ud[s] && Number(ud[s].id) <= id) continue;
    ud[s] = { id: String(id), navn: r.slaegtsnavn.trim() };
  }
  return ud;
}

/** Slægtens id → navnet på dens rod. */
export const slaegtsnavnePrSlaegt = (rows: readonly RodRaekke[]): Record<string, string> =>
  Object.fromEntries(Object.entries(slaegtsroedder(rows)).map(([s, rod]) => [s, rod.navn]));

function linjernesSlaegter(lineage: Lineage | undefined, id: string): string[] {
  const ud: string[] = [];
  for (const k of lineage?.byPerson[id] ?? []) {
    const s = slaegtIdAfNoegle(k);
    if (s && !ud.includes(s)) ud.push(s);
  }
  return ud;
}

/**
 * Har personen en (ikke-teknisk) linje i slægten, dvs. er hun/han født ind i den? Bruges også af personsidens
 * faktarække »Fornavne«/»Navn« (faktaTypeNavn): for født i slægten er navne-faktummet rene fornavne; en ingift får
 * »Fornavne« kun, når fødenavnet er udskilt af navnet (#537 variant B, `UdgaveFaktaLinje.fornavne`), ellers »Navn«.
 */
export function foedtISlaegten(model: FamilieModel, id: string): boolean {
  return (model.lineage?.byPerson[id] ?? []).some((key) => !erTekniskLinje(key));
}

/** De slægter, personen hører til: dem, han har en linje i, og dem, en udgave regner ham til uden linje. En ægtefælle har ingen. */
export function personensSlaegter({ lineage }: Pick<FamilieModel, 'lineage'>, id: string): string[] {
  return [...new Set([...linjernesSlaegter(lineage, id), ...(lineage?.udenLinje?.[id] ?? [])])];
}

/** Linjelaget med slægtens medlemmer uden linje (Lineage.udenLinje). Id'erne er de rå; har den kanoniske person en linje i slægten, er han ikke uden. */
export function medMedlemmerUdenLinje(lineage: Lineage, raekker: readonly UdenLinjeRaekke[] | undefined, canon: Readonly<Record<string, string>> = {}): Lineage {
  const udenLinje: Record<string, string[]> = {};
  for (const r of raekker ?? []) {
    const id = canon[String(r.person_id)] ?? String(r.person_id), slaegt = String(r.slaegt_id);
    if (linjernesSlaegter(lineage, id).includes(slaegt) || udenLinje[id]?.includes(slaegt)) continue;
    (udenLinje[id] ??= []).push(slaegt);
  }
  return Object.keys(udenLinje).length ? { ...lineage, udenLinje } : lineage;
}

/**
 * Slægtsnavnet til navnereglerne: personens egen slægts, og for en indgift ægtefællens. Flere slægter → null (ved tvivl
 * siges mindre). Modeller uden navne pr. slægt (mobilen, ældre baser) beholder det ene navn, de har.
 */
export function slaegtsnavnFor(model: FamilieModel, id: string): string | null {
  const navne = model.slaegtsnavne;
  const reserve = model.slaegtsnavn?.trim() || null;
  if (!navne || Object.keys(navne).length === 0) return reserve;
  // Linjen går forud: en post uden nummer i en anden slægts bog ændrer ikke navnet.
  const afPerson = (x: string) => { const iLinje = linjernesSlaegter(model.lineage, x); return iLinje.length ? iLinje : personensSlaegter(model, x); };
  const egne = afPerson(id);
  const slaegter = egne.length ? egne
    : [...new Set((model.indexes.spousesBy[id] ?? []).flatMap((s) => (s.id == null ? [] : afPerson(s.id))))];
  if (slaegter.length === 0) return reserve;
  return slaegter.length === 1 ? navne[slaegter[0]] ?? null : null;
}

function naermeste({ indexes }: FamilieModel, id: string): string[] {
  return [
    ...(indexes.spousesBy[id] ?? []).flatMap((s) => (s.id == null ? [] : [s.id])),
    ...(indexes.medforaeldreBy[id] ?? []),
    ...(indexes.parentsByChild[id] ?? []),
    ...(indexes.childIdx[id] ?? []),
  ];
}

/**
 * Personerne på en slægts sider: slægtens medlemmer, med og uden linje, og deres familie. Familien følges gennem personer uden slægt, til
 * og med det første medlem af en anden slægt, men ikke gennem ham.
 */
export function slaegtensPersoner(model: FamilieModel, slaegtId: string): Set<string> {
  const ud = new Set<string>();
  for (const id of [...Object.keys(model.lineage?.byPerson ?? {}), ...Object.keys(model.lineage?.udenLinje ?? {})]) {
    if (model.byId[id] && personensSlaegter(model, id).includes(slaegtId)) ud.add(id);
  }
  const koe = [...ud];
  for (let i = 0; i < koe.length; i++) {
    for (const n of naermeste(model, koe[i])) {
      if (ud.has(n) || !model.byId[n]) continue;
      ud.add(n);
      if (personensSlaegter(model, n).length === 0) koe.push(n);
    }
  }
  return ud;
}

/** Slægtens egen: medlem, eller uden slægt og barn af en, der er slægtens egen (fx en datters børn). */
export function slaegtensEgen(model: FamilieModel, slaegtId: string, id: string, set = new Set<string>()): boolean {
  const egne = personensSlaegter(model, id);
  if (egne.length) return egne.includes(slaegtId);
  if (set.has(id)) return false; // ring i data
  set.add(id);
  return (model.indexes.parentsByChild[id] ?? []).some((p) => slaegtensEgen(model, slaegtId, p, set));
}

/**
 * Er personen gift ind i slægten? Slægtens stamtræ viser ham, men ikke hans forældre (#792). En fra en anden slægt er indgiftet; en uden
 * slægt kun, når ægtefællen eller medforælderen er slægtens egen, så fx en stamfaders forældre stadig kan følges.
 */
export function erIndgiftet(model: FamilieModel, slaegtId: string, id: string): boolean {
  if (personensSlaegter(model, id).length === 0
    && ![...(model.indexes.spousesBy[id] ?? []).flatMap((s) => (s.id == null ? [] : [s.id])), ...(model.indexes.medforaeldreBy[id] ?? [])]
      .some((x) => slaegtensEgen(model, slaegtId, x))) return false;
  return !slaegtensEgen(model, slaegtId, id);
}

/** De slægter, hvis sider viser personen: egne, ellers dem, familien fører til uden at gå gennem en anden slægts medlem. */
export function visesUnder(model: FamilieModel, id: string): string[] {
  const egne = personensSlaegter(model, id);
  if (egne.length) return egne;
  const ud: string[] = [];
  const set = new Set([id]);
  const koe = [id];
  for (let i = 0; i < koe.length; i++) {
    for (const n of naermeste(model, koe[i])) {
      if (set.has(n) || !model.byId[n]) continue;
      set.add(n);
      const s = personensSlaegter(model, n);
      if (s.length === 0) koe.push(n);
      for (const x of s) if (!ud.includes(x)) ud.push(x);
    }
  }
  return ud;
}

/** Linjer, der kun er slægten selv: slægtens eneste linje i registret, og den hedder det samme som slægten. */
export function linjerDerErSlaegten(raekker: NonNullable<Lineage['raekker']>, navne: Readonly<Record<string, readonly string[]>>): Set<string> {
  const antal: Record<string, number> = {};
  for (const r of raekker) antal[r.slaegtId] = (antal[r.slaegtId] ?? 0) + 1;
  return new Set(raekker
    .filter((r) => antal[r.slaegtId] === 1 && r.navne.some((n) => (navne[r.slaegtId] ?? []).some((s) => sammeSlaegtsnavn(n, s))))
    .map((r) => r.id));
}

function filtrer<T>(tabel: Record<string, T[]> | undefined, behold: (x: T) => boolean, ret: (x: T) => T = (x) => x): Record<string, T[]> | undefined {
  if (!tabel) return tabel;
  const ud: Record<string, T[]> = {};
  for (const [k, xs] of Object.entries(tabel)) {
    const nye = xs.filter(behold).map(ret);
    if (nye.length) ud[k] = nye;
  }
  return ud;
}

/**
 * Modellen, som brugeren må se den: linjer i slægter, der ikke er synlige, er væk overalt (også fra hvem der er født i en
 * slægt), og en linje, der kun er slægten selv, er mærket, så linjelisterne springer den over. Personerne er de samme.
 *
 * `synlige: null` = slægtslisten er ikke hentet endnu, og intet skjules. `navne` er slægternes navne fra tabellen; de
 * lægges til røddernes.
 */
export function medSynligeSlaegter<M extends FamilieModel>(
  model: M, synlige: ReadonlySet<string> | null, navne: Readonly<Record<string, string>> = {},
): M {
  const { lineage } = model;
  if (!lineage) return model;
  const vis = (slaegtId: string | null | undefined) => slaegtId == null || synlige == null || synlige.has(slaegtId);
  const slaegtAf = new Map((lineage.raekker ?? []).map((r) => [r.id, r.slaegtId]));
  const visLinje = (lineageId: string | null | undefined) => lineageId == null || vis(slaegtAf.get(lineageId));
  const alleNavne: Record<string, string[]> = {};
  for (const kilde of [model.slaegtsnavne ?? {}, navne]) for (const [id, n] of Object.entries(kilde)) (alleNavne[id] ??= []).push(n);
  const kunSlaegten = linjerDerErSlaegten(lineage.raekker ?? [], alleNavne);
  const erSkjult = [...slaegtAf.values()].some((s) => !vis(s)) || Object.values(lineage.byPerson).some((ks) => ks.some((k) => !vis(slaegtIdAfNoegle(k))))
    || Object.values(lineage.udenLinje ?? {}).some((xs) => xs.some((s) => !vis(s)));
  if (!erSkjult && kunSlaegten.size === 0) return model;

  const mrk = (l: LinjeEntry): LinjeEntry => {
    const id = lineageIdAfNoegle(l.linje);
    return id != null && kunSlaegten.has(id) ? { ...l, kunSlaegten: true } : l;
  };
  const kilde = (r: SourceRef): SourceRef => {
    if (r.lineageId == null || !kunSlaegten.has(r.lineageId)) return r;
    const { linjeNavn: _linjeNavn, ...rest } = r;
    return { ...rest, ref: r.udenLinje ?? '', kort: r.udenLinje ?? '' };
  };
  const { udenLinje: alleUden, ...linjelag } = lineage;
  const udenLinje = filtrer(alleUden, vis);
  const slaegtsnavne = model.slaegtsnavne && Object.fromEntries(Object.entries(model.slaegtsnavne).filter(([id]) => vis(id)));
  return {
    ...model,
    lineage: {
      ...linjelag,
      byPerson: filtrer(lineage.byPerson, (k) => vis(slaegtIdAfNoegle(k)))!,
      list: lineage.list.filter((l) => vis(slaegtIdAfNoegle(l.linje))).map(mrk),
      raekker: (lineage.raekker ?? []).filter((r) => vis(r.slaegtId)),
      ...(udenLinje && Object.keys(udenLinje).length ? { udenLinje } : {}),
    },
    ...(slaegtsnavne ? { slaegtsnavne } : {}),
    ...(model.sourcesBy ? { sourcesBy: filtrer(model.sourcesBy, (r) => visLinje(r.lineageId), kilde) } : {}),
    ...(model.linjeRaekkerBy ? {
      linjeRaekkerBy: filtrer(model.linjeRaekkerBy, (r) => visLinje(r.lineageId) && !(r.lineageId != null && kunSlaegten.has(r.lineageId))),
    } : {}),
  };
}

const prModel = new WeakMap<Model, Map<string, Model>>();

/**
 * Modellen til én slægts sider: kun slægtens personer og linjer i listerne. Nær familie uden slægt er med; en person fra en anden
 * slægt (fx en far) er ikke. Opslag på id og familie er hele registrets, så stamtræet stadig viser ham. Regnes én gang pr. model.
 */
export function modelForSlaegt(model: Model, slaegtId: string): Model {
  const gemte = prModel.get(model) ?? new Map<string, Model>();
  prModel.set(model, gemte);
  const gemt = gemte.get(slaegtId);
  if (gemt) return gemt;
  const ider = slaegtensPersoner(model, slaegtId);
  const ny: Model = {
    ...model,
    persons: model.persons.filter((p) => {
      if (!ider.has(p.id)) return false;
      const egne = personensSlaegter(model, p.id);
      return egne.length === 0 || egne.includes(slaegtId);
    }),
    ...(model.lineage ? { lineage: { ...model.lineage, list: model.lineage.list.filter((l) => slaegtIdAfNoegle(l.linje) === slaegtId) } } : {}),
    slaegtsnavn: model.slaegtsnavne?.[slaegtId] ?? model.slaegtsnavn,
  };
  gemte.set(slaegtId, ny);
  return ny;
}

/** Den samme model, hvor kun `persons` kan slås op: til strømmen af kort, som ellers henter kort om alle i registret. */
export function kunModellensPersoner(model: Model): Model {
  const byId = Object.fromEntries(model.persons.map((p) => [p.id, model.byId[p.id] ?? p]));
  return { ...model, byId };
}

/** Linjelisten delt pr. slægt i slægternes orden. Slægter uden en linje at vise udelades. */
export function linjerPrSlaegt<S extends { id?: string }>(
  slaegter: readonly S[], list: readonly LinjeEntry[],
): { slaegt: S; linjer: LinjeEntry[] }[] {
  return slaegter
    .map((slaegt) => ({ slaegt, linjer: list.filter((l) => !erTekniskLinje(l.linje) && !l.kunSlaegten && slaegtIdAfNoegle(l.linje) === (slaegt.id ?? null)) }))
    .filter((g) => g.linjer.length > 0);
}
