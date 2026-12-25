// Slægterne, brugeren kan se (docs/superpowers/specs/2026-12-25-flere-slaegter-visning-design.md). Reglerne er fælles med web (@daa/core).
// Storen holder modellen, som brugeren må se den: linjer i slægter, der ikke er synlige, er væk. Det hentede gemmes ved
// siden af (raaLag), fordi rollen kan blive kendt, efter at modellen er landet.
import {
  besiddelsensSlaegter, linjerPrSlaegt, medSlaegt, medSynligeSlaegter, modelForSlaegt, personSlaegter, slaegtOgLinje, standardSlaegtId, STANDARDSLAEGT, synligeSlaegter, synligeVaaben,
  type LaeserSlaegt, type LinjeEntry, type Model,
} from '@daa/core';
import type { Rolle } from '../lib/auth';
import type { Aux } from './types';

export type Slaegt = LaeserSlaegt;
export const STANDARD_SLAEGT = STANDARDSLAEGT.slug;
// Står i koden, så appen kan tegnes, før listen er hentet, og når den ikke kan hentes.
export const SLAEGTER: readonly Slaegt[] = [STANDARDSLAEGT];

type RaaLag = Pick<Model, 'lineage' | 'slaegtsnavne' | 'sourcesBy' | 'linjeRaekkerBy'>;
type MedRaaLag = Model & { raaLag?: RaaLag };

export type Slaegtslag = { model: Model; slaegter: readonly Slaegt[]; slaegterFejl: boolean };

/** Modellen og slægtslisten for brugerens rolle. Er rollen ukendt, er man læser. En tom liste eller en uden standardslægten er en fejl. */
export function slaegtslag(hentet: Model, aux: Pick<Aux, 'slaegter'> | null, rolle: Rolle): Slaegtslag {
  const { raaLag, ...uden } = hentet as MedRaaLag;
  const raa: Model = raaLag ? { ...uden, ...raaLag } : hentet;
  const synlige = synligeSlaegter(aux?.slaegter ?? [], rolle === 'redaktion', STANDARD_SLAEGT);
  const standard = synlige ? null : standardSlaegtId(raa);
  const model = medSynligeSlaegter(
    raa,
    synlige ? new Set(synlige.map((s) => s.id)) : new Set(standard == null ? [] : [standard]),
    Object.fromEntries((synlige ?? []).map((s) => [s.id, s.navn])),
  );
  if (model !== raa) {
    (model as MedRaaLag).raaLag = { lineage: raa.lineage, slaegtsnavne: raa.slaegtsnavne, sourcesBy: raa.sourcesBy, linjeRaekkerBy: raa.linjeRaekkerBy };
  }
  return {
    model,
    slaegter: synlige?.map(({ id, slug, navn, ikkeUdgivet }) => ({ id, slug, navn, ...(ikkeUdgivet ? { ikkeUdgivet } : {}) })) ?? SLAEGTER,
    slaegterFejl: !synlige,
  };
}

export function findSlaegt(slug: string | undefined, slaegter: readonly Slaegt[]): Slaegt | undefined {
  return slaegter.find((slaegt) => slaegt.slug === slug);
}

/** Modellen til en slægts egne sider. Med én synlig slægt opdeles intet, så ingen kan forsvinde ved en manglende kobling. */
export function slaegtsmodel(model: Model, slaegter: readonly Slaegt[], slug: string | undefined): Model {
  const id = slaegter.length > 1 ? findSlaegt(slug, slaegter)?.id : undefined;
  if (id == null) return model;
  let delt = modeller.get(model);
  if (!delt) modeller.set(model, delt = new Map());
  let ud = delt.get(id);
  if (!ud) delt.set(id, ud = modelForSlaegt(model, id));
  return ud;
}
// Udregnes én gang pr. model og slægt: flere skærme og selectors spørger ved hver tegning.
const modeller = new WeakMap<Model, Map<string, Model>>();

/** Slægtens id i databasen: fra listen, ellers fra modellen for standardslægten; null = kendes ikke, så hentes intet for slægten. */
export function slaegtsId(model: Model | null, slaegter: readonly Slaegt[], slug: string): string | null {
  return findSlaegt(slug, slaegter)?.id ?? (model && slug === STANDARD_SLAEGT ? standardSlaegtId(model) : null);
}

/** Den slægt, hvis våben personen kan føre: personens egen, når der er præcis én. */
export function vaabenSlug(model: Model, id: string, slaegter: readonly Slaegt[]): string | null {
  if (slaegter.length <= 1) return STANDARD_SLAEGT;
  const egne = personSlaegter(model, id, slaegter);
  return egne.length === 1 ? egne[0].slaegt.slug : null;
}

/** Levetid og, når der er flere slægter, personens slægt: linjen under et navn i personlister. */
export function aarOgSlaegt(p: { id: string; years?: string }, model: Model | null, slaegter: readonly Slaegt[]): string {
  return [p.years, model && slaegter.length > 1 ? slaegtOgLinje(model, p.id, null, slaegter) : null].filter(Boolean).join(' · ');
}

/** Den slægt, en linje hører til (lineage-id); null, når den ikke kendes. */
export function linjensSlug(model: Model, lineageId: string | null, slaegter: readonly Slaegt[]): string | null {
  const id = lineageId == null ? null : model.lineage?.raekker?.find((r) => r.id === lineageId)?.slaegtId;
  return id == null ? null : slaegter.find((s) => s.id === id)?.slug ?? null;
}

/** Feedets våbenkort: våben, der kun er koblet til slægter, brugeren ikke kan se, er ikke med. slug = kortets mål. */
export function feedVaaben(
  aux: Pick<Aux, 'vaaben' | 'vaabenListe' | 'vaabenKoblinger' | 'vaabenLinjer'>, model: Model, slaegter: readonly Slaegt[],
): { id: string; slug: string }[] {
  // Koblingerne kunne ikke hentes (buildAux): et våben kan være en skjult slægts, så ingen vises.
  if (aux.vaabenListe.length > 0 && aux.vaaben.length === 0) return [];
  return synligeVaaben({
    grundlag: { koblinger: aux.vaabenKoblinger ?? [], linjer: aux.vaabenLinjer ?? [], medierPrVaaben: {} }, vaaben: aux.vaabenListe,
  }, slaegter, standardSlaegtId(model)).map((v) => ({ id: v.id, slug: v.slaegtSlug ?? STANDARD_SLAEGT }));
}

/** Præsenslisten findes kun for slægter med et præsensskema; standardslægten har altid haft den. */
export function harPraesens(model: Model | null, slaegt: Slaegt): boolean {
  return slaegt.slug === STANDARD_SLAEGT || (slaegt.id != null && !!model?.presensSlaegter?.includes(slaegt.id));
}

/** Personerne på en slægts sider; null = alle (én synlig slægt). */
export function slaegtensIder(model: Model, slaegter: readonly Slaegt[], slug: string): ReadonlySet<string> | null {
  const m = slaegtsmodel(model, slaegter, slug);
  return m === model ? null : new Set(m.persons.map((p) => p.id));
}

/** Besiddelserne på en slægts sider: dem, dens personer har ejet; de uden kobling står hos standardslægten. */
export function slaegtensBesiddelser<E extends { ejerIds?: readonly string[] | null }>(
  besiddelser: readonly E[], model: Model | null, slaegter: readonly Slaegt[], slug: string,
): E[] {
  if (!model || slaegter.length <= 1) return [...besiddelser];
  const personer = slaegter.map((slaegt) => ({ slaegt, personer: slaegtensIder(model, slaegter, slaegt.slug) ?? new Set<string>() }));
  return besiddelser.filter((e) => besiddelsensSlaegter(e, model, personer).some((s) => s.slug === slug));
}

/** Linjelisten på en flade med flere slægter: samlet pr. slægt, og hver linje siger sin slægt. */
export function linjerMedSlaegt(linjer: readonly LinjeEntry[], slaegter: readonly Slaegt[]): LinjeEntry[] {
  if (slaegter.length <= 1) return [...linjer];
  return linjerPrSlaegt(slaegter, linjer).flatMap((g) => g.linjer.map((l) => ({ ...l, navn: medSlaegt([g.slaegt.navn], l.navn) })));
}
