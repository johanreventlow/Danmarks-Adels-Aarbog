// Slægterne på læserens sider, fælles for web og mobil (docs/superpowers/specs/2026-12-25-flere-slaegter-visning-design.md): hvilken slægt en person, et
// våben eller en besiddelse hører til. Reglerne om personer og linjer bor i slaegtsregister.ts; her kobles de til de slægter, brugeren kan se.
import { erTekniskLinje } from './lineage';
import { erIndgiftet, personensSlaegter, slaegtensEgen, slaegtIdAfNoegle, visesUnder } from './slaegtsregister';
import { sammeSlaegtsnavn } from './slaegtsnavn';
import type { FamilieModel, Geo, Model } from './types';
import type { VaabenKobling, VaabenLinje, VaabenRaekke } from './vaabenOversigt';

/** En slægt, brugeren kan se. `id` mangler, til slægtslisten er hentet; `ikkeUdgivet` ser kun redaktøren. */
export type LaeserSlaegt = { id?: string; slug: string; navn: string; ikkeUdgivet?: boolean };

/** Den slægt, der vises, før slægtslisten er hentet, eller når den ikke kan hentes. */
export const STANDARDSLAEGT: LaeserSlaegt = { slug: 'reventlow', navn: 'Reventlow' };

// Slægter, projektejeren har udpeget som uddøde. Kan ikke afledes af status: »historical« betyder ikke uddød (decisions.md 2026-12-28).
const UDDOEDE_SLAEGTER: ReadonlySet<string> = new Set(['revenfeld', 'walstorp', 'muggele']);
export function erUddoed(slug: string): boolean {
  return UDDOEDE_SLAEGTER.has(slug);
}

export type PersonSlaegt = { navn: string; slaegt: LaeserSlaegt };

/** Standardslægtens id, før slægtslisten er hentet: rodens navn; siger ingen rod et navn, den eneste slægt, modellen rummer. */
export function standardSlaegtId(model: Pick<FamilieModel, 'lineage' | 'slaegtsnavne'>): string | null {
  const navn = STANDARDSLAEGT.navn;
  const navne = Object.entries(model.slaegtsnavne ?? {});
  if (navne.length) return navne.find(([, n]) => sammeSlaegtsnavn(n, navn))?.[0] ?? null; // en kreds kan rumme en ny slægt alene
  const ider = new Set([
    ...(model.lineage?.raekker ?? []).map((r) => r.slaegtId),
    ...Object.values(model.lineage?.byPerson ?? {}).flat().map(slaegtIdAfNoegle),
  ].filter((x): x is string => x != null));
  return ider.size === 1 ? [...ider][0] : null;
}

/** Personens egne slægter i slægternes orden, kun dem, listen har bekræftet (før den: standardslægten). En ægtefælle har ingen. */
export function personSlaegter(model: FamilieModel, id: string, slaegter: readonly LaeserSlaegt[]): PersonSlaegt[] {
  const ider = personensSlaegter(model, id);
  if (ider.length === 0) {
    // Linjer uden slægt i nøglen (ældre rækker uden skema) har altid været standardslægtens.
    const uden = (model.lineage?.byPerson[id] ?? []).some((k) => !erTekniskLinje(k));
    return uden ? [{ navn: STANDARDSLAEGT.navn, slaegt: slaegter.find((s) => s.slug === STANDARDSLAEGT.slug) ?? STANDARDSLAEGT }] : [];
  }
  const standard = slaegter.some((s) => s.id == null) ? standardSlaegtId(model) : null;
  return slaegter.filter((s) => ider.includes(s.id ?? standard ?? '')).map((slaegt) => ({ navn: slaegt.navn, slaegt }));
}

/** Navnene på personens slægter, der ikke er udgivet (kun redaktøren har dem i listen); en ægtefælle følger familiens. */
export function ikkeUdgivne(model: FamilieModel, id: string, slaegter: readonly LaeserSlaegt[]): string[] {
  if (!slaegter.some((s) => s.ikkeUdgivet)) return [];
  const egne = visesUnder(model, id);
  const fundne = slaegter.filter((s) => s.id != null && egne.includes(s.id));
  return personensSlaegter(model, id).length || fundne.every((s) => s.ikkeUdgivet) ? fundne.filter((s) => s.ikkeUdgivet).map((s) => s.navn) : [];
}

/**
 * Den slægt, hvis stamtræ personen vises i: den, læseren står i, når personen er på dens sider; ellers personens egen (den
 * første i alfabetet); ellers den eneste, familien fører til. null = træet uden slægt.
 */
export function traeSlug(model: Model | FamilieModel | null, id: string, slaegter: readonly LaeserSlaegt[], her: { slug: string; personer: ReadonlySet<string> } | null = null): string | null {
  if (slaegter.length <= 1) return STANDARDSLAEGT.slug; // også mens listen hentes: en anden slægt nævnes ikke, før den er bekræftet
  if (her?.personer.has(id)) return her.slug;
  if (!model) return her?.slug ?? STANDARDSLAEGT.slug;
  const egne = personSlaegter(model, id, slaegter);
  if (egne.length) return egne[0].slaegt.slug;
  const under = visesUnder(model, id);
  return under.length === 1 ? slaegter.find((s) => s.id === under[0])?.slug ?? null : null;
}

/** Vejen fra en indgiftet til hendes egen slægts stamtræ: »Hendes slægt: Birk«. Tom, når hun ikke er indgiftet, eller hendes slægt ikke kan ses. */
export function indgiftetsSlaegter(model: Model | FamilieModel, id: string, slaegtId: string, slaegter: readonly LaeserSlaegt[]): { slug: string; tekst: string }[] {
  if (!erIndgiftet(model, slaegtId, id)) return [];
  const koen = model.byId[id]?.koen;
  const hvis = koen === 'kvinde' ? 'Hendes slægt' : koen === 'mand' ? 'Hans slægt' : 'Egen slægt';
  // Står hun ikke selv i en slægt, er det forældrenes.
  return slaegter.filter((s) => s.id != null && slaegtensEgen(model, s.id, id)).map((s) => ({ slug: s.slug, tekst: `${hvis}: ${s.navn}` }));
}

/** »Ask · Den unge linje«. En linje, hvis navn er eller begynder med slægtens, siger den allerede: »Ask til Skov« og ikke »Ask · Ask til Skov«. */
export function medSlaegt(slaegter: readonly string[], linje: string | null): string | null {
  if (!linje) return slaegter.join(', ') || null;
  if (slaegter.some((n) => sammeSlaegtsnavn(n, linje))) return slaegter.join(', ');
  if (slaegter.length === 1 && linje.startsWith(`${slaegter[0]} `)) return linje;
  return [slaegter.join(', '), linje].filter(Boolean).join(' · ');
}

/** Slægt og linje under et navn, når der er flere slægter at skelne. */
export function slaegtOgLinje(model: FamilieModel | null, id: string, linje: string | null, slaegter: readonly LaeserSlaegt[]): string | null {
  if (!model || slaegter.length <= 1) return linje;
  return medSlaegt(personSlaegter(model, id, slaegter).map((s) => s.navn), linje);
}

/**
 * De slægter, en besiddelse hører til: ejernes egne, og for en ejer uden slægt (en ægtefælle) familiens. At ejeren står på en
 * anden slægts sider som nær familie, tæller ikke. Uden kobling til nogen slægt hører den ikke under nogen og står kun, hvor alle slægter
 * vises. Med én synlig slægt deles intet op.
 * `slaegtIder` er databasens svar; det bruges, når modellen kun er et udsnit og måske ikke har ejeren (#622).
 */
export function besiddelsensSlaegter(e: { ejerIds?: readonly string[] | null; slaegtIder?: readonly string[] }, model: FamilieModel, slaegter: readonly LaeserSlaegt[]): LaeserSlaegt[] {
  if (slaegter.length <= 1) return [...slaegter];
  const ider = new Set(e.slaegtIder ?? (e.ejerIds ?? []).flatMap((id) => visesUnder(model, model.canonicalIdById?.[id] ?? id)));
  return slaegter.filter((s) => s.id != null && ider.has(s.id));
}

/** Våben-id → de slægter, det er koblet til (selv eller gennem en linje). Tomt sæt: koblet, men slægten kendes ikke. */
export function vaabensSlaegter(grundlag: { koblinger: readonly VaabenKobling[]; linjer: readonly { id: string; slaegtId?: string | null }[] }): Map<string, Set<string>> {
  const slaegtAf = new Map(grundlag.linjer.map((l) => [l.id, l.slaegtId ?? null]));
  const ud = new Map<string, Set<string>>();
  for (const k of grundlag.koblinger) {
    const s = k.ejerType === 'slaegt' ? k.ejerId : slaegtAf.get(k.ejerId) ?? null;
    const slaegter = ud.get(k.vaabenId) ?? new Set();
    if (s != null) slaegter.add(s);
    ud.set(k.vaabenId, slaegter); // også uden slægt: et koblet våben er ikke ukoblet
  }
  return ud;
}

/**
 * Våbnene til forsidens kort. Et våben, der kun er koblet til slægter, brugeren ikke kan se, er ikke med; på en slægts forside
 * (`kunSlug`) kun dens egne. De ukoblede er standardslægtens. Er koblingerne ikke hentet (`null`), vises ingen, og kan en
 * koblings slægt ikke findes, vises våbnet ikke: det kan være en skjult slægts. `standardId`: dens id, når slægtslisten ikke kunne hentes.
 */
export function synligeVaaben<M>(
  { grundlag, vaaben }: { grundlag: { koblinger: readonly VaabenKobling[] | null; linjer: readonly VaabenLinje[]; medierPrVaaben: Record<string, M[]> }; vaaben: readonly VaabenRaekke[] }, slaegter: readonly LaeserSlaegt[], standardId: string | null, kunSlug: string | null = null,
): (VaabenRaekke & { media: M[]; slaegtSlug?: string })[] {
  if (!grundlag.koblinger) return [];
  const koblet = vaabensSlaegter({ koblinger: grundlag.koblinger, linjer: grundlag.linjer });
  return vaaben.flatMap((v) => {
    const slugs = !koblet.has(v.id) ? [STANDARDSLAEGT.slug] : slaegter.filter((s) => koblet.get(v.id)!.has(s.id ?? standardId ?? '')).map((s) => s.slug);
    const slaegtSlug = slugs.find((s) => kunSlug === null || s === kunSlug);
    return slaegtSlug ? [{ ...v, media: grundlag.medierPrVaaben[v.id] ?? [], ...(slaegtSlug === STANDARDSLAEGT.slug ? {} : { slaegtSlug }) }] : [];
  });
}

/** Kortets punkter på en slægts sider: dens personers og ægteskabers steder og dens besiddelser. */
export function slaegtensGeo(geo: Geo, personer: ReadonlySet<string>, besiddelser: ReadonlySet<string>): Geo {
  return {
    ...geo,
    points: geo.points.filter((p) => (p.estateId != null ? besiddelser.has(p.estateId)
      : p.personId != null ? personer.has(p.personId) : (p.partnere ?? []).some((id) => personer.has(id)))),
    byEstate: Object.fromEntries(Object.entries(geo.byEstate).filter(([id]) => besiddelser.has(id))),
  };
}
