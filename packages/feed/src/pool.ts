// Kandidat-pool (spec §3.3). Porteret fra mobile/src/data/buildFeed.ts — builders er
// UÆNDREDE i logik, men UDEN caps (FEED_CAPS/cap() udgår; poolen er alle kandidater).
// Model importeres fra @daa/core; builders er derfor kun afhængige af Model-felter,
// ikke af nogen app-specifik type.
import { bogensNummer, computeRelationship, erIkkeGods, kortLivsdato, rensOrddeling } from '@daa/core';
import { stableHash } from './prng';
import { isExactDay } from './types';
import type {
  FeedAux, FeedCard, HaendelserBy, LivsdatoBy, Model, NaevntGrundlag, StorieBy,
} from './types';

// Første bogstav i navnet; parenteser og andre tegn springes over (»(Søn)« → »S«, ikke »(«).
export const initialsOf = (name: string): string => (name.match(/\p{L}/u)?.[0] ?? '?').toUpperCase();

// Stabil id-komparator — genbrugt af alle gruppe-sorteringer (determinisme).
export const byIdStr = (a: { id: string }, b: { id: string }): number => a.id.localeCompare(b.id);

// Første sætning på 40–180 tegn (undgå fragmenter/løb). null hvis intet passer.
export function firstQuotableSentence(bio: string): string | null {
  const parts = bio.split(/(?<=[.!?])\s+/);
  for (const raw of parts) {
    const s = raw.trim();
    if (s.length >= 40 && s.length <= 180) return s;
  }
  return null;
}

// Nedre grænse for et brugbart narrativ i portræt-/dagensperson-kort: "et par sætninger",
// afledt af firstQuotableSentence's eksisterende 40-tegns minimum for ÉN sætning ovenfor
// (× ca. 2-3 sætninger) — ikke et vilkårligt tal. Et enkelt kort fragment ("Nævnt 1650.")
// skal ikke kunne bære et helt portræt-kort alene.
export const MIN_BIO_LAENGDE = 120;

// Kortet viser højst fem linjer, men en skærmlæser læser hele teksten som kortets navn (#820, R38-05). Teksten afkortes
// derfor selv, ved en ordgrænse; hele biografien står på personens side.
const KORT_BIO_TEGN = 600;
export function kortBio(bio: string): string {
  if (bio.length <= KORT_BIO_TEGN) return bio;
  const stykke = bio.slice(0, KORT_BIO_TEGN + 1);
  const ordgraense = stykke.search(/\s\S*$/);
  return `${stykke.slice(0, ordgraense > 0 ? ordgraense : KORT_BIO_TEGN).trimEnd()} …`;
}

export function harBrugbarBio(bio: string): boolean {
  return bio.trim().length >= MIN_BIO_LAENGDE;
}

// Portrait/citat trækker fra samme bio-population, men en person optræder ALDRIG som begge
// (spec §3.3a, v3-spec §3.3a): deterministisk hash-partition. Citat-slot uden brugbar
// sætning falder helt ud. `excludeId` (spec §3, task 3) udelader dagens person — den
// vises som sit eget 'dagensperson'-kort i stedet (disjunkthed).
export function buildPortraitAndCitat(
  model: Model,
  excludeId: string | null = null,
  haendelserBy: HaendelserBy = {},
  usedStorieHaendelseIds: ReadonlySet<string> = new Set(),
  // Når citat er slået fra (kaldersiden, se FeedInputs.disabledKinds) skal ingen bio-person
  // routes til citat-partitionen uden portræt-fallback — de skal i stedet altid have et portræt.
  citatEnabled = true,
): { portraits: FeedCard[]; citater: FeedCard[]; usedCitatHaendelseIds: Set<string> } {
  const bioPersons = model.persons
    .filter((p) => harBrugbarBio(p.bio) && p.id !== excludeId)
    .sort(byIdStr);
  const portraits: FeedCard[] = [];
  const citater: FeedCard[] = [];
  const usedCitatHaendelseIds = new Set<string>();
  for (const p of bioPersons) {
    const isCitatSlot = citatEnabled && stableHash(p.id) % 4 === 0;
    if (isCitatSlot) {
      const kandidater = (haendelserBy[p.id] ?? []).filter(
        (item) => !item.rygrad && !usedStorieHaendelseIds.has(item.id)
          && item.klausul.length >= 40 && item.klausul.length <= 180,
      );
      const valgt = kandidater.length > 0
        ? kandidater[stableHash(p.id) % kandidater.length]
        : null;
      const quote = valgt?.klausul ?? firstQuotableSentence(rensOrddeling(p.bio)); // #600
      if (quote == null) continue; // ingen portræt-fallback → partitionerne forbliver disjunkte
      if (valgt) usedCitatHaendelseIds.add(valgt.id);
      citater.push({
        kind: 'citat', id: 'citat:' + p.id, personId: p.id, quote,
        source: valgt?.kilde ?? (p.years ? `${p.name}, ${p.years}` : p.name),
        kicker: 'Fra Aarbogen',
      });
    } else {
      portraits.push({
        kind: 'portrait', id: 'portrait:' + p.id, personId: p.id, name: p.name,
        years: p.years, initials: initialsOf(p.name), title: p.title !== '' ? p.title : null,
        bio: kortBio(rensOrddeling(p.bio)), kicker: 'Portræt', // #600
      });
    }
  }
  return { portraits, citater, usedCitatHaendelseIds };
}

// Hændelser uden rygrads-kobling er feed-kandidater. En klausul, der allerede er valgt
// som citat, udelades for at samme kildeuddrag ikke optræder i to kort-flavours.
export function buildArkivKort(
  model: Model,
  haendelserBy: HaendelserBy,
  usedCitatHaendelseIds: ReadonlySet<string>,
): FeedCard[] {
  const out: FeedCard[] = [];
  for (const [personId, items] of Object.entries(haendelserBy)) {
    const p = model.byId[personId];
    if (!p) continue;
    for (const item of items) {
      if (item.rygrad || usedCitatHaendelseIds.has(item.id)) continue;
      const aarLabel = item.dateRaw != null && item.dateRaw !== ''
        ? item.dateRaw
        : item.dato.min?.slice(0, 4) ?? null;
      out.push({
        kind: 'arkiv', id: 'arkiv:' + item.id, personId, name: p.name,
        klausul: item.klausul, aarLabel, kategori: item.kategori, kilde: item.kilde,
        ...(item.interessant ? { interessant: true as const } : {}),
        kicker: 'Årbogen skriver',
      });
    }
  }
  return out.sort(byIdStr);
}

// Runde jubilæer: num delelig med 50 og ≥100 (100/150/200…). Både fødsel og død.
// Dag-præcis opgradering (spec §6.3): når livsdatoBy har en eksakt dato for personen der
// matcher dagens MM-DD (todayISO), opgraderes teksten ("… — på dagen") og paaDagen sættes —
// scoringen (task 4) bruger paaDagen til et timeliness-boost. livsdatoBy/todayISO er valgfrie
// (bagudkompatibelt: uden dem er adfærden identisk med den oprindelige års-regel).
// #476: et jubilæum kræver et sikkert år. Bogens forbehold (»efter«, »ca.«, »o.«, »var †«, »(?)«), et spænd
// (»1576/80«, »mellem … og …«) eller et årsspænd i data gør året til et skøn, og så regnes der ikke »450 år siden«.
// Uden bogens tekst (ældre fixtures) gælder årstallet, medmindre spændet siger andet.
function sikkertAar(
  aar: number,
  tekst: string | null | undefined,
  spaend: readonly [number, number] | null | undefined,
): boolean {
  if (spaend && spaend[0] !== spaend[1]) return false;
  return !tekst || kortLivsdato(tekst) === String(aar);
}

export function buildJubilaeer(
  model: Model,
  today: number,
  livsdatoBy: LivsdatoBy = {},
  todayISO?: string,
): FeedCard[] {
  const todayMMDD = todayISO ? todayISO.slice(5, 10) : null;
  const out: FeedCard[] = [];
  for (const p of model.persons) {
    const sider = [
      [p.born, 'født', p.foedtTekst, p.foedtSpaend],
      [p.died, 'død', p.doedTekst, p.doedSpaend],
    ] as const;
    for (const [year, hvad, tekst, spaend] of sider) {
      if (year == null || !sikkertAar(year, tekst, spaend)) continue;
      const num = today - year;
      if (num >= 100 && num % 50 === 0) {
        const dato = hvad === 'født' ? livsdatoBy[p.id]?.foedt : livsdatoBy[p.id]?.doed;
        const paaDagen = Boolean(
          todayMMDD && isExactDay(dato) && dato?.min && dato.min.slice(5, 10) === todayMMDD,
        );
        const verbum = hvad === 'født' ? 'blev født' : 'døde';
        out.push({
          kind: 'jubilaeum', id: `jubilaeum:${p.id}:${hvad}:${num}`, personId: p.id, num,
          name: p.name,
          sub: paaDagen
            ? `${num} år siden ${p.name} ${verbum} — på dagen`
            : `${num} år siden ${p.name} ${verbum}`,
          kicker: 'Jubilæum',
          ...(paaDagen ? { paaDagen: true as const } : {}),
        });
      }
    }
  }
  return out.sort(byIdStr);
}

export function buildGods(aux: FeedAux): FeedCard[] {
  return aux.godsListe
    // Rækker markeret »ikke et gods« vises ikke for læserne (#471).
    .filter((g) => !erIkkeGods(g.slags))
    .map((g): FeedCard => ({
      kind: 'gods', id: 'gods:' + g.id, estateId: String(g.id), navn: g.navn,
      // Ingen »slags« i teksten: alle hedder i dag »gods«, også stamhuse og grevskaber (decisions.md 2026-11-13).
      meta: g.ownerCount > 0 ? `${g.ownerCount} ${g.ownerCount === 1 ? 'ejer' : 'ejere'} i Aarbogen` : 'Besiddelse',
      ownerDots: Math.min(g.ownerCount, 7), kicker: 'Besiddelse',
    }))
    .sort(byIdStr);
}

// forbundet: kun unions m. p2!==null OG begge personer i byId. Navne fra byId.
export function buildForbundet(model: Model): FeedCard[] {
  const out: FeedCard[] = [];
  for (const u of Object.values(model.indexes.unionById)) {
    if (u.p2 == null || u.ugift) continue;
    const a = model.byId[u.p1];
    const b = model.byId[u.p2];
    if (!a || !b) continue;
    out.push({
      kind: 'forbundet', id: 'forbundet:' + u.id, aName: a.name, bName: b.name,
      aInit: initialsOf(a.name), bInit: initialsOf(b.name),
      marBottom: u.year ? `gift ${u.year}` : 'gift', kicker: 'Forbundet',
    });
  }
  return out.sort(byIdStr);
}

export function buildEmbeder(model: Model, aux: FeedAux): FeedCard[] {
  const out: FeedCard[] = [];
  for (const [pid, offices] of Object.entries(aux.officesBy)) {
    const p = model.byId[pid];
    if (!p) continue;
    for (const o of offices) {
      out.push({
        kind: 'embede', id: `embede:${pid}:${o.label}:${o._y}`, personId: pid,
        label: o.label, name: p.name, period: o.period, init: initialsOf(p.name), kicker: 'Embede',
      });
    }
  }
  return out.sort(byIdStr);
}

export function buildVaaben(aux: FeedAux): FeedCard[] {
  return aux.vaabenListe
    .map((v): FeedCard => ({
      kind: 'vaaben', id: 'vaaben:' + v.id, armsId: String(v.id),
      blazon: v.blasonering && v.blasonering.trim() !== '' ? v.blasonering
        : 'Blasoneringen indlæses fra Aarbogen, når våbenet knyttes.',
      foot: 'Se slægtens våben ›', kicker: 'Våben',
    }))
    .sort(byIdStr);
}

// slaegt: kun når meId+focusId begge sat og distinkte; skip hvis found:false.
export function buildSlaegt(model: Model, meId: string | null, focusId: string | null): FeedCard[] {
  if (!meId || !focusId || meId === focusId) return [];
  const a = model.byId[meId];
  const b = model.byId[focusId];
  if (!a || !b) return [];
  const rel = computeRelationship(model, meId, focusId);
  if (!rel.found) return [];
  return [{
    kind: 'slaegt', id: `slaegt:${meId}:${focusId}`, aId: meId, bId: focusId,
    aName: a.name, bName: b.name, rel: rel.label, foot: 'Se slægtskabet ›', kicker: 'Er I i familie?',
  }];
}

// »Nævnt i Aarbogen«: personer bogen nævner (har et nummer i model.sourcesBy), men som feedet ellers
// intet kort har til — ingen tekst overhovedet (heller ikke en kort), ingen titel, embeder, godser,
// børn, hændelser eller historier. Kaldes med den udtyndede safeModel (kun sikkert døde); dens
// `indexes` er den fulde graf, så også levende børn tæller som børn. Forældrenavne slås kun op i
// safeModel.byId — en levende eller ukendt forælder nævnes ikke.
export function buildNaevnt(
  model: Model,
  grundlag: NaevntGrundlag,
  aux: FeedAux,
  haendelserBy: HaendelserBy,
  storieBy: StorieBy,
): FeedCard[] {
  const out: FeedCard[] = [];
  for (const p of model.persons) {
    if (p.privat || p.bio.trim() !== '' || p.title.trim() !== '') continue;
    const kilde = bogensNummer(model.sourcesBy, p.id);
    if (!kilde) continue;
    if (grundlag.personerMedMereEndNavn.has(p.id)) continue;
    if ((aux.officesBy[p.id]?.length ?? 0) > 0) continue;
    if ((haendelserBy[p.id]?.length ?? 0) > 0 || (storieBy[p.id]?.length ?? 0) > 0) continue;
    const boernePrUnion = model.indexes.childrenByUnion[p.id] ?? {};
    if (Object.values(boernePrUnion).some((boern) => boern.length > 0)) continue;
    // Invariant 7: et formodet/omstridt forældreled vises med ordet, ikke som sikkert.
    const foraeldre = (model.indexes.parentsByChild[p.id] ?? [])
      .map((id) => {
        const navn = model.byId[id]?.name;
        if (!navn) return null;
        const konf = model.indexes.konfByEdge?.[`${p.id}|${id}`];
        return konf === 'formodet' || konf === 'omstridt' ? `${navn} (${konf})` : navn;
      })
      .filter((navn): navn is string => Boolean(navn));
    out.push({
      kind: 'naevnt', id: 'naevnt:' + p.id, personId: p.id, name: p.name, years: p.years,
      relation: foraeldre.length > 0 ? `Barn af ${foraeldre.join(' og ')}` : null,
      kilde, kicker: 'Nævnt i Aarbogen',
    });
  }
  return out.sort(byIdStr);
}
