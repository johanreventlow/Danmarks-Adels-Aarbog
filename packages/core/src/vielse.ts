// Vielsesdato ved en ægtefælle: »⚭ 18. nov. 1670« når dagen kendes, »⚭ 1670« når kun året kendes, »⚭ ca. 1688«
// når Aarbogen skriver »ca.«, ellers intet. Ind kommer vielsesfaktummets valgte påstand som ISO-interval
// (date_min, date_max) plus kvalifikator og rå tekst. Strengen læses direkte (ingen Date), så en tidszone aldrig kan
// flytte dagen. I prod er kvalifikatoren tom for alle vielser, så »ca.« findes kun i den rå tekst (»Gift ca. 1688«).
import { sorterUdgaver, type StedForFakta, type StedForFaktum, type Udgave } from './editionFacts';
import { udgaveNoteTekst } from './faktaVisning';
import { stederForenelige } from './stedForenelighed';

const MAANEDER = ['jan.', 'feb.', 'marts', 'april', 'maj', 'juni', 'juli', 'aug.', 'sept.', 'okt.', 'nov.', 'dec.'];

const ISO = /^(\d{3,4})-(\d{2})-(\d{2})/;
const CA = /(^|[\s(])(ca\.|omkring|omkr\.)(\s|$)/i;

// En ISO-dag (»1943-11-26«) som i Aarbogen: »26. nov. 1943«; tom streng, hvis strengen ikke er en gyldig dag.
// Bruges også af forsidens dato-kort (»På denne dag«/»I denne måned«).
export function fmtDagDato(iso: string): string {
  const m = ISO.exec(iso);
  const maaned = m ? MAANEDER[Number(m[2]) - 1] : undefined;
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

export type VielseVisning = { tekst: string; noter: string[] };

type Post = { dato: string; sted: StedForFaktum | null; udgave: Udgave | null; rang: number | null };

// Pr. ægtefælle (person-id): vielsestekst (dato · sted) og noter om andre udgavers uenige sted. Datoen vælges som før
// (mest præcise). Kan udgaven for et sted ikke afgøres (ingen eller flere kendte udgaver som kilde), gættes der ikke:
// er stederne uenige, vises intet sted og ingen note; er de forenelige, vises stedet uden note.
export function vielseVisningPrAegtefaelle(
  aegteskaber: readonly { spouseId: string | null; familyId: string }[],
  datoer: Record<string, string>,
  steder: Record<string, VielsesSted>,
  udgaver: readonly Udgave[],
): Record<string, VielseVisning> {
  const sorteret = sorterUdgaver([...udgaver]);
  const udgaveFor = (kilder: string[]): Udgave | null => {
    const kendte = sorteret.filter((u) => kilder.includes(u.sourceId));
    return kendte.length === 1 ? kendte[0] : null;
  };
  const prSpouse = new Map<string, Post[]>();
  for (const a of aegteskaber) {
    if (!a.spouseId) continue;
    const v = steder[a.familyId];
    const udgave = v ? udgaveFor(v.kilder) : null;
    (prSpouse.get(a.spouseId) ?? prSpouse.set(a.spouseId, []).get(a.spouseId)!).push({
      dato: datoer[a.familyId] ?? '', sted: v?.sted ?? null, udgave, rang: udgave ? sorteret.indexOf(udgave) : null,
    });
  }
  const ud: Record<string, VielseVisning> = {};
  for (const [spouse, poster] of prSpouse) {
    const dato = poster.reduce((bedst, p) => (vielsePraecision(p.dato) > vielsePraecision(bedst) ? p.dato : bedst), '');
    const medSted = poster.filter((p): p is Post & { sted: StedForFaktum } => p.sted != null);
    const hoved = vaelgHoved(medSted);
    const noter: string[] = [];
    if (hoved && hoved.rang != null) {
      const prUdgave = new Map<number, { udgave: Udgave; navne: string[]; sammeDato: boolean }>();
      for (const p of medSted) {
        if (p === hoved || p.rang == null || p.udgave == null || p.rang === hoved.rang || stederForenelige(hoved.sted, p.sted!)) continue;
        const n = prUdgave.get(p.rang) ?? { udgave: p.udgave, navne: [], sammeDato: false };
        if (!n.navne.includes(p.sted!.navn)) n.navne.push(p.sted!.navn);
        if (p.dato && p.dato === dato) n.sammeDato = true;
        prUdgave.set(p.rang, n);
      }
      for (const [, n] of [...prUdgave].sort((a, b) => a[0] - b[0])) {
        noter.push(udgaveNoteTekst({ art: 'sted', udgave: n.udgave, steder: n.navne, sammeDato: n.sammeDato }));
      }
    }
    const tekst = dato && hoved ? `${dato} · ${hoved.sted.navn}` : dato || (hoved ? `⚭ ${hoved.sted.navn}` : '');
    if (tekst || noter.length) ud[spouse] = { tekst, noter };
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
