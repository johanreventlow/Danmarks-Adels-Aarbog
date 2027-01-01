// Vielsesdato ved en ægtefælle: »⚭ 18. nov. 1670« når dagen kendes, »⚭ 1670« når kun året kendes, »⚭ ca. 1688«
// når Aarbogen skriver »ca.«, ellers intet. Ind kommer vielsesfaktummets valgte påstand som ISO-interval
// (date_min, date_max) plus kvalifikator og rå tekst. Strengen læses direkte (ingen Date), så en tidszone aldrig kan
// flytte dagen. I prod er kvalifikatoren tom for alle vielser, så »ca.« findes kun i den rå tekst (»Gift ca. 1688«).
import { MAANED_KORT } from './factEquality';
import { sorterUdgaver, type StedForFakta, type StedForFaktum, type Udgave } from './editionFacts';
import { udgaveNoteTekst } from './faktaVisning';
import { stederForenelige } from './stedForenelighed';

const ISO = /^(\d{3,4})-(\d{2})-(\d{2})/;
const CA = /(^|[\s(])(ca\.|omkring|omkr\.)(\s|$)/i;

// En ISO-dag (»1943-11-26«) som i Aarbogen: »26. nov. 1943«; tom streng, hvis strengen ikke er en gyldig dag.
// Bruges også af forsidens dato-kort (»På denne dag«/»I denne måned«).
export function fmtDagDato(iso: string): string {
  const m = ISO.exec(iso);
  const maaned = m ? MAANED_KORT[Number(m[2]) - 1] : undefined;
  return m && maaned ? `${Number(m[3])}. ${maaned} ${Number(m[1])}` : '';
}

export type VielseKvalifikation = { qualifier?: string | null; raw?: string | null };

export function fmtVielse(dateMin: string | null, dateMax: string | null, k: VielseKvalifikation = {}): string {
  const a = dateMin ? ISO.exec(dateMin) : null;
  const b = dateMax ? ISO.exec(dateMax) : null;
  if (!a || !b) return '';
  const aar = Number(a[1]);
  if (Number(b[1]) !== aar) return '';
  const ca = k.qualifier === 'about' || (k.raw != null && CA.test(k.raw));
  if (ca) return `⚭ ca. ${aar}`;
  // Kun en eksakt (eller ukvalificeret) dato må vises som dag eller år; før/efter giver intet frem for en for præcis
  // dato (samme regel som isExactDay i @daa/feed).
  if (k.qualifier != null && k.qualifier !== 'exact') return '';
  const dag = a[0] === b[0] ? fmtDagDato(a[0]) : '';
  if (dag) return `⚭ ${dag}`;
  return `⚭ ${aar}`;
}

// Præcision af en formateret vielsestekst, så den mest præcise vinder, når et par står i flere familier (fx en
// sammenfoldet ægtefælle i både 1939 og 2018-20): dag 3 · år 2 · ca.-år 1 · intet 0.
export function vielsePraecision(tekst: string): number {
  if (!tekst) return 0;
  if (tekst.startsWith('⚭ ca.')) return 1;
  return /^⚭ \d+\. /.test(tekst) ? 3 : 2;
}

// Vielsesdatoer pr. familie ud fra kædens tre rækkesæt: fact (familie, vielse) → conclusion (valgt påstand) →
// assertion (date_min/date_max). Nøglen er family-id'et, værdien færdig tekst fra fmtVielse; familier uden brugbar
// dato udelades, og står en familie med flere vielser, vinder den mest præcise. Flyttet fra web/src/data/vielser.ts
// (mobil-paritet, batch 6): hentningen bliver i appen, sammenstillingen er delt.
type VielseId = number | string;
export function vielsesDatoerPrFamilie(
  facts: readonly { id: VielseId; subjekt_id: VielseId }[],
  konkl: readonly { target_id: VielseId; valgt_assertion_id: VielseId | null }[],
  assertions: readonly { id: VielseId; date_min: string | null; date_max: string | null; date_qualifier?: string | null; date_raw?: string | null }[],
): Record<string, string> {
  // Den rå tekst bærer »ca.« (kvalifikatoren er tom for alle vielser i prod), så den læses med.
  const tekstByAssertion = new Map(assertions.map((a) =>
    [String(a.id), fmtVielse(a.date_min, a.date_max, { qualifier: a.date_qualifier, raw: a.date_raw })]));
  const familieByFact = new Map(facts.map((f) => [String(f.id), String(f.subjekt_id)]));
  const ud: Record<string, string> = {};
  for (const c of konkl) {
    const fam = familieByFact.get(String(c.target_id));
    const tekst = c.valgt_assertion_id == null ? '' : tekstByAssertion.get(String(c.valgt_assertion_id)) ?? '';
    if (fam && tekst && vielsePraecision(tekst) > vielsePraecision(ud[fam] ?? '')) ud[fam] = tekst;
  }
  return ud;
}

// #737: vielsesstedet. Hovedstedet er nyeste udgaves sted (samme princip som kortet, #731 B1: den nyere udgaves forfatter
// har haft de gamle oplysninger foran sig); har den intet, bruges næste udgave med et sted. En anden udgaves sted, der ikke
// er foreneligt (stederForenelige), bliver en note med samme ordlyd som personens egne begivenheder (udgaveNoteTekst).
// Appene henter kun data; sammenstillingen og teksten er delt, så web og mobil viser det samme.

// En families vielsessted og de kilder (source-id'er), dens vielsespåstande er citeret fra; udgaven afledes heraf.
export type VielsesSted = { sted: StedForFaktum; kilder: string[] };

// Vielsessted pr. familie ud fra fact-rækkerne (familie, vielse), stedkortet (fact-id → sted) og kilderne pr. fact-id.
// Står en familie med flere vielser med forskellige steder, udelades den: hvilket sted der gælder, kan ikke afgøres.
export function vielsesStederPrFamilie(
  facts: readonly { id: VielseId; subjekt_id: VielseId }[],
  stedForFakta: StedForFakta,
  kilderPrFaktum: Record<string, string[]>,
): Record<string, VielsesSted> {
  const prFamilie = new Map<string, VielsesSted[]>();
  for (const f of facts) {
    const s = stedForFakta[String(f.id)];
    if (!s) continue;
    const fam = String(f.subjekt_id);
    (prFamilie.get(fam) ?? prFamilie.set(fam, []).get(fam)!).push({ sted: s, kilder: kilderPrFaktum[String(f.id)] ?? [] });
  }
  const ud: Record<string, VielsesSted> = {};
  for (const [fam, liste] of prFamilie) {
    if (new Set(liste.map((v) => v.sted.stedId)).size === 1) {
      ud[fam] = { sted: liste[0].sted, kilder: [...new Set(liste.flatMap((v) => v.kilder))].sort() };
    }
  }
  return ud;
}

// Hvilke kilder (source-id'er) familiens vielse og skilsmisse er citeret fra, så en uenig dato kan tilskrives sin udgave.
// Den valgte påstands kilder gælder; har den ingen (en redaktørs dato med fri kildetekst), bruges kilderne på faktummets
// øvrige påstande. Mangler familien her, er udgaven ukendt, og der skrives ingen note.
export type ParKilder = { vielse: string[]; skilsmisse: string[] };

export function parKilderPrFamilie(
  facts: readonly { id: VielseId; subjekt_id: VielseId; faktatype: string }[],
  konkl: readonly { target_id: VielseId; valgt_assertion_id: VielseId | null }[],
  assertions: readonly { id: VielseId; target_id: VielseId }[],
  citationer: readonly { assertion_id: VielseId | null; source_id: VielseId | null }[],
): Record<string, ParKilder> {
  const kilderFor = (ider: Set<string>) =>
    citationer.filter((c) => c.source_id != null && ider.has(String(c.assertion_id))).map((c) => String(c.source_id));
  const ud: Record<string, ParKilder> = {};
  for (const f of facts) {
    const valgt = konkl.find((c) => String(c.target_id) === String(f.id))?.valgt_assertion_id;
    if (valgt == null || (f.faktatype !== 'vielse' && f.faktatype !== 'skilsmisse')) continue;
    const egne = kilderFor(new Set([String(valgt)]));
    const kilder = egne.length ? egne
      : kilderFor(new Set(assertions.filter((a) => String(a.target_id) === String(f.id)).map((a) => String(a.id))));
    const par = (ud[String(f.subjekt_id)] ??= { vielse: [], skilsmisse: [] });
    par[f.faktatype] = [...new Set([...par[f.faktatype], ...kilder])];
  }
  return ud;
}

// Den ene kendte udgave blandt kilderne og dens rang (0 = nyeste); null, når ingen eller flere udgaver er kilde.
export function udgaveForKilder(kilder: readonly string[], udgaver: readonly Udgave[]): { udgave: Udgave; rang: number } | null {
  const kendte = sorterUdgaver([...udgaver]).map((udgave, rang) => ({ udgave, rang })).filter((u) => kilder.includes(u.udgave.sourceId));
  return kendte.length === 1 ? kendte[0] : null;
}

// Kan to viste datoer (»⚭ 24. okt. 1708«, »⚭ 1708«, »⚭ ca. 1708«, »skilt 1883«) ikke være samme dag? En dag og dens år er
// forenelige; »ca.« tillader to års afstand (som dataauditten); en tekst uden år kan ikke være uenig.
export function datoTeksterUenige(a: string, b: string): boolean {
  const aar = (t: string) => /(\d{3,4})$/.exec(t);
  const [x, y] = [aar(a), aar(b)];
  if (!x || !y || a === b) return false;
  const afstand = Math.abs(Number(x[1]) - Number(y[1]));
  if (/ca\. /.test(a) || /ca\. /.test(b)) return afstand > 2;
  const dag = (t: string) => /\d+\. \S+ \d{3,4}$/.test(t);
  return afstand > 0 || (dag(a) && dag(b));
}

// `familyId`: familien bag dato og sted, når parret står i flere (redaktionens »Ret vielsen«, #552).
export type VielseVisning = { tekst: string; noter: string[]; familyId?: string };

type Post = { familyId: string; dato: string; datoUdgave: { udgave: Udgave; rang: number } | null; sted: StedForFaktum | null; udgave: Udgave | null; rang: number | null };

// Pr. ægtefælle (person-id): vielsestekst (dato · sted) og noter om andre udgavers uenige dato og sted. Den mest præcise
// dato vises; er to lige præcise, vinder nyeste udgave. En anden udgaves uenige dato bliver en note (»DAA 1939 skriver:
// ⚭ 24. okt. 1708«), når begge datoers udgave er kendt (kilder); er dens sted også uenigt, står det i samme note.
// Kan udgaven for et sted ikke afgøres (ingen eller flere kendte udgaver som kilde), gættes der ikke:
// er stederne uenige, vises intet sted og ingen note; er de forenelige, vises stedet uden note.
export function vielseVisningPrAegtefaelle(
  aegteskaber: readonly { spouseId: string | null; familyId: string }[],
  datoer: Record<string, string>,
  steder: Record<string, VielsesSted>,
  udgaver: readonly Udgave[],
  kilder: Record<string, ParKilder> = {},
): Record<string, VielseVisning> {
  const prSpouse = new Map<string, Post[]>();
  for (const a of aegteskaber) {
    if (!a.spouseId) continue;
    const v = steder[a.familyId];
    const u = v ? udgaveForKilder(v.kilder, udgaver) : null;
    (prSpouse.get(a.spouseId) ?? prSpouse.set(a.spouseId, []).get(a.spouseId)!).push({
      familyId: a.familyId, dato: datoer[a.familyId] ?? '', sted: v?.sted ?? null, udgave: u?.udgave ?? null, rang: u?.rang ?? null,
      datoUdgave: udgaveForKilder(kilder[a.familyId]?.vielse ?? [], udgaver),
    });
  }
  const ud: Record<string, VielseVisning> = {};
  for (const [spouse, poster] of prSpouse) {
    const datoHoved = poster.reduce((bedst, p) => {
      const forskel = vielsePraecision(p.dato) - vielsePraecision(bedst.dato);
      const nyere = p.datoUdgave != null && bedst.datoUdgave != null && p.datoUdgave.rang < bedst.datoUdgave.rang;
      return forskel > 0 || (forskel === 0 && nyere) ? p : bedst;
    });
    const dato = datoHoved.dato;
    // Andre udgavers uenige datoer pr. rang; kun når den viste datos egen udgave er kendt (gæt ikke).
    const uenigeDatoer = new Map<number, { udgave: Udgave; datoer: string[] }>();
    for (const p of poster) {
      if (!datoHoved.datoUdgave || !p.datoUdgave || p.datoUdgave.rang === datoHoved.datoUdgave.rang || !datoTeksterUenige(dato, p.dato)) continue;
      const n = uenigeDatoer.get(p.datoUdgave.rang) ?? { udgave: p.datoUdgave.udgave, datoer: [] };
      if (!n.datoer.includes(p.dato)) n.datoer.push(p.dato);
      uenigeDatoer.set(p.datoUdgave.rang, n);
    }
    const medSted = poster.filter((p): p is Post & { sted: StedForFaktum } => p.sted != null);
    const hoved = vaelgHoved(medSted);
    const noterPrRang = new Map<number, string>();
    if (hoved && hoved.rang != null) {
      const prUdgave = new Map<number, { udgave: Udgave; navne: string[]; sammeDato: boolean }>();
      for (const p of medSted) {
        if (p === hoved || p.rang == null || p.udgave == null || p.rang === hoved.rang || stederForenelige(hoved.sted, p.sted!)) continue;
        const n = prUdgave.get(p.rang) ?? { udgave: p.udgave, navne: [], sammeDato: false };
        if (!n.navne.includes(p.sted!.navn)) n.navne.push(p.sted!.navn);
        if (p.dato && p.dato === dato) n.sammeDato = true;
        prUdgave.set(p.rang, n);
      }
      for (const [rang, n] of prUdgave) {
        const d = uenigeDatoer.get(rang);
        noterPrRang.set(rang, d
          ? udgaveNoteTekst({ art: 'skriver', udgave: n.udgave, vaerdier: [`${d.datoer.join('; ')} · ${n.navne.join('; ')}`] })
          : udgaveNoteTekst({ art: 'sted', udgave: n.udgave, steder: n.navne, sammeDato: n.sammeDato }));
      }
    }
    for (const [rang, d] of uenigeDatoer) {
      if (!noterPrRang.has(rang)) noterPrRang.set(rang, udgaveNoteTekst({ art: 'skriver', udgave: d.udgave, vaerdier: d.datoer }));
    }
    const noter = [...noterPrRang].sort((a, b) => a[0] - b[0]).map(([, n]) => n);
    const tekst = dato && hoved ? `${dato} · ${hoved.sted.navn}` : dato || (hoved ? `⚭ ${hoved.sted.navn}` : '');
    if (tekst || noter.length) ud[spouse] = { tekst, noter, 
      // Kommer stedet eller en note fra en anden familie end datoen, udpeges ingen: redaktionen får et link til hver.
      ...(poster.length > 1 && dato && !noter.length && (!hoved || datoHoved.sted?.navn === hoved.sted.navn) ? { familyId: datoHoved.familyId } : {}) };
  }
  return ud;
}

// Nyeste udgaves sted (laveste rang); ét sted alene bruges, som det er. Uafgjort rang eller ukendt udgave blandt uenige
// steder giver intet hovedsted (gæt ikke); er alle steder forenelige, tages det af laveste kendte rang, ellers det første.
function vaelgHoved<T extends Post & { sted: StedForFaktum }>(poster: T[]): T | null {
  if (poster.length <= 1) return poster[0] ?? null;
  const alleForenelige = poster.every((p) => stederForenelige(poster[0].sted, p.sted) && stederForenelige(p.sted, poster[0].sted));
  const kendte = poster.filter((p) => p.rang != null).sort((a, b) => a.rang! - b.rang!);
  if (kendte.length === poster.length) {
    const nyeste = kendte.filter((p) => p.rang === kendte[0].rang);
    if (nyeste.length === 1 || nyeste.every((p) => stederForenelige(nyeste[0].sted, p.sted))) return kendte[0];
    return null;
  }
  return alleForenelige ? (kendte[0] ?? poster[0]) : null;
}
