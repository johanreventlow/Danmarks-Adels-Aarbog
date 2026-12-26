// Personsidens statuslinje og træets titelord (spec 2026-11-27, »Statuslinjen — regel«). Rene visningsregler:
//   [hof-/rangtitel], [egen adelstitel][ partikel-adelsnavn][, gift [1° ]<feminin mandstitel> <mandens navnedel (adelsnavn/slægtsnavn/fødenavn)>[, 2° …]]
// Anti-mål: aldrig en titel personen ikke havde. Ved tvivl (ukendt skilsmisse, ukendt navn) vises mindre.
import { erAdelsTitel, feminiserTitel } from './adelsTitler';
import { personensAdelsnavn } from './adelsnavn';
import { erTekniskLinje } from './lineage';
import { slaegtsnavnFor } from './slaegtsregister';
import { parSkilsmisse } from './skilsmisse';
import { hofTitel } from './titelAlgoritme';
import type { FamilieModel } from './types';

const stort = (s: string): string => (s ? s[0].toLocaleUpperCase('da') + s.slice(1) : s);

/** Ægtefæller med id (kanoniske opslag via model.byId). */
function aegtefaelleIder(model: FamilieModel, id: string): string[] {
  return (model.indexes.spousesBy[id] ?? []).map((s) => s.id).filter((x): x is string => x != null);
}

/**
 * Har personen en (ikke-teknisk) linje i slægten, dvs. er hun/han født ind i den? Bruges også af personsidens
 * faktarække »Fornavne«/»Navn« (faktaTypeNavn): for født i slægten er navne-faktummet rene fornavne; en ingift får
 * »Fornavne« kun, når fødenavnet er udskilt af navnet (#537 variant B, `UdgaveFaktaLinje.fornavne`), ellers »Navn«.
 */
export function foedtISlaegten(model: FamilieModel, id: string): boolean {
  return (model.lineage?.byPerson[id] ?? []).some((key) => !erTekniskLinje(key));
}

/**
 * Personens egen adelstitel (bogens stavning) — `title`, hvis den står på `ADELS_TITLER`. En kvindes titel er altid
 * hendes egen (også en ingift kvindes; spec 2026-11-28): ægteskabstitlen står kun i gift-delen.
 */
export function egenAdelstitel(model: FamilieModel, id: string): string | null {
  const titel = model.byId[id]?.title?.trim() ?? '';
  return titel && erAdelsTitel(titel) ? titel : null;
}

/** Stamtræets ene titelord: den egne adelstitel med stort begyndelsesbogstav (titlen følger navnet). */
export function traeTitel(model: FamilieModel, id: string): string | null {
  const t = egenAdelstitel(model, id);
  return t ? stort(t) : null;
}

/**
 * Navnedelen: linjens adelsnavn → slægtsnavn (født i slægten) → fødenavn → null. `medSlaegtsnavn=false` (personens egen
 * del) springer slægtsnavn-leddet over: en person i en linje uden regel vises uden navn (»Friherre«), ikke med slægtsnavn.
 */
function navnedel(model: FamilieModel, id: string, medSlaegtsnavn = true): string | null {
  const fraLinje = model.lineage ? personensAdelsnavn(id, model.lineage, model.adelsnavne ?? {}) : null;
  if (fraLinje) return fraLinje;
  const slaegt = slaegtsnavnFor(model, id);
  // Født ind i slægten: aldrig fødenavn (en linje uden regel viser slægtsnavnet, eller intet).
  if (foedtISlaegten(model, id)) return medSlaegtsnavn && slaegt ? slaegt : null;
  return model.foedenavne?.[id]?.trim() || null;
}

/**
 * Gift-delen (»gift grevinde af Reventlow«): alle ikke-opløste ægteskaber med en titel. Flere vises med bogens
 * ordenstal, »gift 1° grevinde Friis, 2° grevinde Holstein« (projektejeren 29/11; afløser »højeste rang vinder«).
 */
function giftDele(model: FamilieModel, id: string): string[] {
  if (model.byId[id]?.koen !== 'kvinde') return [];
  const dele: { nr: number; tekst: string }[] = [];
  // Ordenstallet er pladsen i unionernes orden (family_id stigende, som loaderne bygger dem); også ægteskaber uden titel
  // eller med skilsmisse tæller med. Målt 29/11 som anon: hos alle 60 personer med flere ægteskaber og
  // `family_member.ordinal` følger family_id-ordenen ordinal (18 har intet ordinal; ordinal når ikke modellen).
  // Samme mand fra to udgaver uden samme_som-kobling (person 409: to rækker for én greve, * 1864 † 1906) står som to
  // ægtefæller i modellen. Samme fødsels- og dødsår = samme mand: ét ægteskab, ét ordenstal (ved tvivl vises mindre).
  const samme = (a: string, b: string) => {
    const pa = model.byId[a], pb = model.byId[b];
    return !!pa && !!pb && pa.born != null && pa.born === pb.born && pa.died === pb.died;
  };
  const maend: string[] = [];
  for (const h of aegtefaelleIder(model, id)) if (!maend.some((x) => samme(x, h))) maend.push(h);
  maend.forEach((h, i) => {
    if (parSkilsmisse(model, id, h) !== null) return; // skilt eller ukendt → ingen titel (fail-closed)
    const mt = model.byId[h]?.title?.trim();
    const fem = mt && erAdelsTitel(mt) ? feminiserTitel(mt) : null;
    if (!fem) return;
    const navn = navnedel(model, h);
    if (!navn) return;
    dele.push({ nr: i + 1, tekst: `${fem.toLowerCase()} ${navn}` });
  });
  if (dele.length <= 1) return dele.map((d) => `gift ${d.tekst}`);
  return [`gift ${dele.map((d) => `${d.nr}° ${d.tekst}`).join(', ')}`];
}

/**
 * Statuslinjen under H1. `hofKilder` = rå titel-fakta + embedsroller; `null` = detaljer ikke hentet (ingen hof-del).
 * `null`, når ingen del kan vises.
 */
export function byggStatuslinje(model: FamilieModel, id: string, hofKilder: readonly string[] | null): string | null {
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
  const [gift] = giftDele(model, id);
  // »Grevinde af Reventlow, gift grevinde af Reventlow« siger intet nyt: gift-delen udelades, når den gentager egen del.
  if (gift && gift !== `gift ${egenDel}`) dele.push(gift);
  return dele.length ? stort(dele.join(', ')) : null;
}
