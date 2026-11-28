// Personsidens statuslinje og træets titelord (spec 2026-11-27, »Statuslinjen — regel«). Rene visningsregler:
//   [hof-/rangtitel], [egen adelstitel][ partikel-adelsnavn][, gift <feminin mandstitel> <mandens navnedel (adelsnavn/slægtsnavn/fødenavn)>]
// Anti-mål: aldrig en titel personen ikke havde. Ved tvivl (ukendt skilsmisse, ukendt navn) vises mindre.
import { adelsRang, erAdelsTitel, feminiserTitel } from './adelsTitler';
import { personensAdelsnavn } from './adelsnavn';
import { erTekniskLinje } from './lineage';
import { parSkilsmisse } from './skilsmisse';
import { hofTitel } from './titelAlgoritme';
import type { Model } from './types';

const stort = (s: string): string => (s ? s[0].toLocaleUpperCase('da') + s.slice(1) : s);

/** Ægtefæller med id (kanoniske opslag via model.byId). */
function aegtefaelleIder(model: Model, id: string): string[] {
  return (model.indexes.spousesBy[id] ?? []).map((s) => s.id).filter((x): x is string => x != null);
}

/** Har personen en (ikke-teknisk) linje i slægten, dvs. er hun/han født ind i den? */
function harSlaegtLinje(model: Model, id: string): boolean {
  return (model.lineage?.byPerson[id] ?? []).some((key) => !erTekniskLinje(key));
}

/**
 * Personens egen adelstitel (bogens stavning) — `title`, hvis den står på `ADELS_TITLER`. En kvindes titel er altid
 * hendes egen (også en ingift kvindes; spec 2026-11-28): ægteskabstitlen står kun i gift-delen.
 */
export function egenAdelstitel(model: Model, id: string): string | null {
  const titel = model.byId[id]?.title?.trim() ?? '';
  return titel && erAdelsTitel(titel) ? titel : null;
}

/** Stamtræets ene titelord: den egne adelstitel med stort begyndelsesbogstav (titlen følger navnet). */
export function traeTitel(model: Model, id: string): string | null {
  const t = egenAdelstitel(model, id);
  return t ? stort(t) : null;
}

/**
 * Navnedelen: linjens adelsnavn → slægtsnavn (født i slægten) → fødenavn → null. `medSlaegtsnavn=false` (personens egen
 * del) springer slægtsnavn-leddet over: en person i en linje uden regel vises uden navn (»Friherre«), ikke med slægtsnavn.
 */
function navnedel(model: Model, id: string, medSlaegtsnavn = true): string | null {
  const fraLinje = model.lineage ? personensAdelsnavn(id, model.lineage, model.adelsnavne ?? {}) : null;
  if (fraLinje) return fraLinje;
  const slaegt = model.slaegtsnavn?.trim();
  // Født ind i slægten: aldrig fødenavn (en linje uden regel viser slægtsnavnet, eller intet).
  if (harSlaegtLinje(model, id)) return medSlaegtsnavn && slaegt ? slaegt : null;
  return model.foedenavne?.[id]?.trim() || null;
}

/** Gift-delen (»gift grevinde af Reventlow«): højeste ægteskabstitel blandt ikke-opløste ægteskaber. */
function giftDel(model: Model, id: string): string | null {
  if (model.byId[id]?.koen !== 'kvinde') return null;
  let bedst: { rang: number; tekst: string } | null = null;
  for (const h of aegtefaelleIder(model, id)) {
    if (parSkilsmisse(model, id, h) !== null) continue; // skilt eller ukendt → ingen titel (fail-closed)
    const mt = model.byId[h]?.title?.trim();
    const fem = mt && erAdelsTitel(mt) ? feminiserTitel(mt) : null;
    if (!fem) continue;
    const navn = navnedel(model, h);
    if (!navn) continue;
    const rang = adelsRang(mt);
    if (!bedst || rang > bedst.rang) bedst = { rang, tekst: `gift ${fem.toLowerCase()} ${navn}` };
  }
  return bedst?.tekst ?? null;
}

/**
 * Statuslinjen under H1. `hofKilder` = rå titel-fakta + embedsroller; `null` = detaljer ikke hentet (ingen hof-del).
 * `null`, når ingen del kan vises.
 */
export function byggStatuslinje(model: Model, id: string, hofKilder: readonly string[] | null): string | null {
  const person = model.byId[id];
  if (!person) return null;
  const dele: string[] = [];
  if (person.koen === 'mand' && hofKilder) {
    const hof = hofTitel(hofKilder);
    if (hof) dele.push(hof);
  }
  const egen = egenAdelstitel(model, id);
  let egenDel: string | null = null;
  if (egen) {
    const adelsnavn = navnedel(model, id, false);
    egenDel = adelsnavn ? `${egen.toLowerCase()} ${adelsnavn}` : egen.toLowerCase();
    dele.push(egenDel);
  }
  const gift = giftDel(model, id);
  // »Grevinde af Reventlow, gift grevinde af Reventlow« siger intet nyt: gift-delen udelades, når den gentager egen del.
  if (gift && gift !== `gift ${egenDel}`) dele.push(gift);
  return dele.length ? stort(dele.join(', ')) : null;
}
