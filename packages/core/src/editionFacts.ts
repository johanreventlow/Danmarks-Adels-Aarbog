// 6e-1 (spec 2026-11-12-trin6e-laeserflade-design.md §5.1-5.4): fakta for en foldet person vist pr. bogudgave.
// Hver oplysning står én gang i den valgte udgaves egne ord; den anden udgave nævnes som note (»✓ også i …«,
// »… skriver: …«) eller samles under »Kun i …«. Projektets værste fejl er et falsk »✓ også« eller en udgaves
// oplysning, der forsvinder uden spor — derfor: konservativ lighed, og alt fra en anden udgave, som ingen note
// dækker, går til kunI.
import { erAdelsTitel } from './adelsTitler';
import { fornavneFoerFoedenavn, navnRummerSlaegtsnavn, sammeSlaegtsnavn } from './slaegtsnavn';
import {
  FAKTA_UDELADT,
  datoVisesIForvejen,
  factSource,
  factValue,
  staarITeksten,
  typeRank,
  visDel,
  type PersonFactSource,
  type PersonFactStatement,
  type PublicPersonFactRow,
} from './personFacts';
import { ENKELTVAERDI_TYPER, erTomFaktaVaerdi, faktaVaerdierEns, normaliserFaktaVaerdi } from './factEquality';
import { erRelativDato, indeholderDato, oploesRelativDato, type OploesValg } from './relativeDates';
import { postFrase, type Koordinat, type PostMarkering } from './postMarkeringer';
import {
  REDAKTIONENS, erRedaktionens, redaktionensKilder, unikkeKilder,
  type RedaktionensKilde,
} from './redaktionensOplysning';
import { stedEtiket } from './stedEtiket';
import { navnIndeholder, stederForenelige } from './stedForenelighed';

// #687: stedet på faktumlinjen (spec 2026-12-17-sted-i-faktumlinjen-design.md). Et faktums sted (fact.sted_id → place) og
// den valgfrie detalje (fact_steddetalje), pr. fact_id. Klienterne henter dem uden databaseændring (vej C).
// #731: faktatype, parentId (første led i forælderkæden), forfaedre (hele kæden) og kaedeUkendt (opslaget fejlede) er valgfri.
export type StedForFaktum = {
  stedId: number; navn: string; detalje: string | null;
  faktatype?: string; parentId?: number | null; forfaedre?: number[]; kaedeUkendt?: true;
};
export type StedForFakta = Record<string, StedForFaktum>;
export type StedRaekke = {
  id: string | number;
  sted_id?: string | number | null;
  faktatype?: string | null;
  place?: StedPlace | StedPlace[] | null;
};
type StedPlace = { navn?: string | null; type?: string | null; parent_id?: string | number | null };

// Omsætter `fact`-rækker (id, sted_id, faktatype, place:sted_id(navn,type,parent_id)) og detaljer (fact_id → detalje) til `StedForFakta`.
// V1: et sted af typen »relativ_henvisning« eller uden navn giver intet sted; manglende `place`/`sted_id` tåles.
export function stedForFaktaFraRaekker(raekker: StedRaekke[], detaljer: Record<string, string> = {}): StedForFakta {
  const ud: StedForFakta = {};
  for (const r of raekker) {
    if (r.sted_id == null) continue;
    const stedId = Number(r.sted_id);
    const place = Array.isArray(r.place) ? r.place[0] : r.place;
    const navn = place?.navn?.trim();
    if (!Number.isFinite(stedId) || !place || !navn || place.type === 'relativ_henvisning') continue;
    const parent = place.parent_id === undefined ? undefined : place.parent_id === null || !Number.isFinite(Number(place.parent_id)) ? null : Number(place.parent_id);
    ud[String(r.id)] = {
      stedId, navn, detalje: detaljer[String(r.id)]?.trim() || null,
      ...(r.faktatype ? { faktatype: r.faktatype } : {}), ...(parent !== undefined ? { parentId: parent } : {}),
    };
  }
  return ud;
}

// Fælles sted for en række fakta: præcis ét `stedId` blandt dem med sted (ellers null). Detaljen bruges kun, når alle
// fakta med stedet har samme detalje (M1); ellers kun navnet.
function faellesSted(kort: StedForFakta | undefined, ider: string[]): { navn: string; detalje: string | null } | null {
  const med = ider.flatMap((id) => (kort?.[id] ? [kort[id]] : []));
  if (!med.length || new Set(med.map((s) => s.stedId)).size !== 1) return null;
  return { navn: med[0].navn, detalje: new Set(med.map((s) => s.detalje ?? '')).size === 1 ? med[0].detalje : null };
}

// #731: som `faellesSted`, men med hele stedet (stedId, forælderkæde) til forenelighedstjek. Detaljen følger M1.
function entydigtSted(kort: StedForFakta | undefined, ider: string[]): StedForFaktum | null {
  const fs = faellesSted(kort, ider);
  if (!fs) return null;
  const foerste = ider.flatMap((id) => (kort?.[id] ? [kort[id]] : []))[0];
  return { ...foerste, navn: fs.navn, detalje: fs.detalje };
}

// Sammenligning uden forskel på store og små bogstaver (selve `staarITeksten` ændres ikke).
const staarCI = (tekst: string, del: string) => staarITeksten(tekst.toLowerCase(), del.toLowerCase());

export type Udgave = { sourceId: string; label: string; aar: number | null };
export type UdgaveFaktaInput = {
  rows: PublicPersonFactRow[];
  udgaver: Udgave[]; // kun source.slags = 'DAA-udgave'
  udgaveForPersonRaekke: Record<string, string>; // person_id → sourceId fra ekstern nøgle
  fritekstKilde: Record<string, string[]>; // assertion_id → alle citat_tekst for citationer uden source_id
  // #552 (spec 2026-12-23 §6.1): redaktørens egne påstande uden source_id og bogpost (assertion.uforanderlig = false)
  egneUdenKilde?: ReadonlySet<string>;
  kildeopslagFejlet?: true; // opslaget bag fritekstKilde og egneUdenKilde fejlede
  slukketEnighed?: ReadonlySet<string>; // faktatyper uden »✓ også« (spec §5.4)
  // slægtens navn (model.slaegtsnavn) — kun til #541's navneregel (overskuddet i en omtales navn må være slægtsnavnet)
  slaegtsnavn?: string | null;
  // #541 rest (spec 2026-12-01-henvisningsposter-design.md): markeringer mellem poster (rå række-id'er; hele modellens —
  // kun par blandt personens egne rækker tæller) og postens koordinat pr. rå række-id (sted + herkomst).
  postMarkeringer?: PostMarkering[];
  koordinatForPersonRaekke?: Record<string, Koordinat>;
  koen?: string | null; // personens køn — til den dæmpede notes pronomen (`ogsaaSomTekst`)
  // #543: personen er født i slægten (core `foedtISlaegten`) → navnelinjen bærer redaktørens rensede navn (`valgtNavn`)
  foedtISlaegten?: boolean;
  // #687: faktums sted pr. fact_id; uden den er output uændret
  stedForFakta?: StedForFakta;
};
// #543: redaktørens rensede navn (valgt, uden udgavekilde), når udgavevisningen viser bogens egen, afvigende tekst.
// `medSlaegtsnavn` (slaegtsnavn.ts `navnRummerSlaegtsnavn`) afgør etiketten »Navn« frem for »Fornavne«.
export type ValgtNavn = { vaerdi: string; udgave: Udgave; medSlaegtsnavn: boolean };
// #541 rest: et faktum fra en markeret post (henvisning eller fejl), som hovedopslaget ikke dækker. `frase` er postens
// sted (»på s. 12« / »som II-14«, ellers »et andet sted«); `fejl` = redaktionen vurderer posten som bogens fejl.
// `factIds` (#552): de fakta, noten står for.
export type OgsaaSom = { udgave: Udgave; frase: string; vaerdi: string; fejl: boolean; factIds?: string[] };
export function ogsaaSomTekst(o: OgsaaSom, koen: string | null | undefined): string {
  const pron = koen === 'mand' ? 'ham' : koen === 'kvinde' ? 'hende' : 'personen';
  return `${o.udgave.label} nævner ${pron} også ${o.frase}: ${o.vaerdi}${o.fejl ? ' (formentlig fejl i bogen)' : ''}`;
}
// #731: `sted` = samme værdi, men den anden udgaves faktum har et modsigende sted (træder i stedet for `enig`);
// `steder[i]` på en `skriver`-note hører til `vaerdier[i]` (null = uden sted) og udelades helt, når alle er null.
export type UdgaveNote =
  | { art: 'enig'; udgave: Udgave }
  | { art: 'skriver'; udgave: Udgave; vaerdier: string[]; steder?: (string | null)[] }
  | { art: 'sted'; udgave: Udgave; steder: string[]; sammeDato: boolean };
// #552 (spec 2026-12-23 §6.1): redaktionens valgte oplysning, som den er skrevet (relative datoer opløses ikke). `ved` = bogens
// værdi, oplysningen hører til; kun i en »Kun i …«-post med flere værdier.
export type RedaktionensOplysning = { vaerdi: string; kilder: RedaktionensKilde[]; ved?: string; factIds?: string[] };
export type UdgaveFaktaLinje = {
  noegle: string;
  faktatype: string;
  vaerdi: string; // '' for et omstridt faktum uden valgt påstand; udsagnene står da i `andre`
  kilder: PersonFactSource[];
  omstridt: boolean;
  andre: PersonFactStatement[];
  noter: UdgaveNote[];
  // #537: kun på en ingifts navne-linje, når visningen også viser fødenavnet — fornavnene alene (»Anna«), vist under
  // »Fornavne«. `vaerdi` forbliver det hele navn og er det, der sammenlignes.
  fornavne?: string;
  // #537/#521: fornavnene er taget fra redaktørens valgte navn (fx titlen fjernet), fordi bogens tekst — udgavens egen
  // påstand, som vises og sammenlignes — afviger. Bogens tekst står da ved siden af (»DAA 2018-20 skriver: …«).
  bogensNavn?: { udgave: Udgave; vaerdi: string };
  // #543: kun for født i slægten (`UdgaveFaktaInput.foedtISlaegten`) — redaktørens rensede navn vises i stedet for
  // `vaerdi`, som står under som bogens tekst (faktaVisning.ts). `vaerdi` er stadig det, der sammenlignes.
  valgtNavn?: ValgtNavn;
  // #541 rest: dæmpede noter under linjen — fakta fra en markeret post i udgaven, som hovedopslaget ikke dækker. De
  // indgår aldrig i noter (✓/»skriver«) eller »Kun i …«.
  ogsaaSom?: OgsaaSom[];
  // #541 rest: hele linjen er en dæmpet note (hovedopslaget mangler typen); `vaerdi` = notens værdi, ingen noter.
  daempet?: OgsaaSom;
  // #687: hvor begivenheden fandt sted (»Slesvig Domkirke (koret)«), vist efter værdien. Kun når stedet er entydigt og
  // ikke allerede står i værdien; aldrig på dæmpede linjer, tomme linjer eller linjer, hvor stedet selv er værdien.
  sted?: string;
  redaktionens?: RedaktionensOplysning[]; // #552: vises under linjen; `vaerdi` er stadig bogens
  erRedaktionens?: RedaktionensKilde[]; // #552: linjens egen værdi er redaktionens; dens registrerede kilder, tom = ingen
  // #552 (spec §6.2): linjens egne fakta, så »Ret« kan finde dem. Fakta bag noterne (»skriver«, ✓, dæmpede) er ikke med;
  // en dæmpet linjes egne er notens.
  factIds?: string[];
};
export type KunIUdgave = {
  udgave: Udgave; faktatype: string; vaerdier: string[]; steder?: (string | null)[]; redaktionens?: RedaktionensOplysning[];
  factIds?: string[]; // #552: alle fakta i posten
};
export type UdgaveFaktaVisning = { linjer: UdgaveFaktaLinje[]; kunI: KunIUdgave[] };

// ---- intern model ----

// En værdi i begge former: `vaerdi` vises (ensartede datoer), `kildeVaerdi` er kildens skrivemåde og bruges kun til
// sammenligning — den må aldrig nå ud i de offentlige typer.
export type Dobbeltform = { vaerdi: string; kildeVaerdi: string };

// Ens, når de viste former ELLER kildens former er ens. Det sidste led er reglen fra før omskrivningen, så ingen
// enighed går tabt (fx datoen i teksten i den ene udgave og i datofeltet i den anden).
export const ensFakta = (t: string, a: Dobbeltform, b: Dobbeltform) =>
  faktaVaerdierEns(t, a.vaerdi, b.vaerdi) || faktaVaerdierEns(t, a.kildeVaerdi, b.kildeVaerdi);

// En gruppe sammenlagte fakta (en linje eller en værdi i »Kun i …«): den viste værdi og kildeformen af ALLE i gruppen.
export type Gruppe = { vaerdi: string; kildeVaerdier: string[] };
// Ligner værdien gruppen — den viste form, eller et af gruppens fakta i kildens form?
export const gruppeEns = (t: string, g: Gruppe, x: Dobbeltform) =>
  g.kildeVaerdier.some((kildeVaerdi) => ensFakta(t, { vaerdi: g.vaerdi, kildeVaerdi }, x));

type Paastand = Dobbeltform & { assertionId: string; rows: PublicPersonFactRow[]; chosen: boolean; bundet: boolean };

type Udsagn = Dobbeltform & { assertionId: string };
export type BogensUdsagn = Udsagn & { udgave: Udgave };

// Et faktums visning i sin egen udgave (§5.2).
//  - 'egen': den viste påstand er udgavens egen → får noter og indgår i andre udgavers noter.
//  - 'som-i-dag': ingen udgaveegen påstand (redaktørfaktum) eller ingen udgave → vises, men aldrig i noter.
//  - 'uden-valg': ingen vist værdi (omstridt uden valg, eller tomt valg med andre udsagn) → vaerdi '' og alt i
//    `andre`; i andre udgaver tæller udgavens EGNE udsagn (`usikre`) som »skriver«, aldrig som ✓.
export type FaktumVisning = {
  factId: string;
  personId: string;
  // #552 (redaktionens linjer; aldrig i læserens output): rækkens egen udgave, også når der ikke vises udgaver; den viste
  // påstand (null = ingen, se `usikre`); den valgte og dens værdi; og alle ikke-tomme udsagn, der er en bogs egne ord.
  hjemUdgave: Udgave | null;
  vistAssertionId: string | null;
  valgtAssertionId: string | null;
  valgtForm: Dobbeltform | null;
  redaktionen: { kilder: RedaktionensKilde[]; faktaKilder: PersonFactSource[] } | null; // den valgte påstand er redaktionens og ikke tom
  bogensUdsagn: BogensUdsagn[];
  faktatype: string;
  udgave: string | null;
  art: 'egen' | 'som-i-dag' | 'uden-valg';
  omstridt: boolean;
  vaerdi: string;
  kildeVaerdi: string;
  kilder: PersonFactSource[];
  andre: PersonFactStatement[];
  usikre: Udsagn[];
  fornavne?: string; // #537, sat af medFornavne
  bogensNavn?: { udgave: Udgave; vaerdi: string }; // #537/#521, sat af medFornavne
  valgtNavn?: ValgtNavn; // #543, sat af medFornavne
  // redaktørens valgte værdi uden udgavekilde, når udgavens egen påstand vises i stedet (vist ≠ valgt, og ikke ens);
  // null = det valgte udsagn er en ANDEN udgaves (så deles navnet ikke). Kun til medFornavne.
  valgtVaerdi?: string | null;
  // #541: den viste påstands dato (tom kvalifikator = exact, tom sikkerhed = certain)
  dato?: { min: string | null; max: string | null; kval: string; sikkerhed: string };
  // #541 rest: faktum fra en markeret post, som hovedopslaget ikke dækker → dæmpet note (`linjerFor`), aldrig i puljen
  markeret?: OgsaaSom;
  // #541 rest 3/12: en omtales udækkede navn vist som note — tæller dog stadig i den anden udgaves sammenligning
  // (puljer), så dens »skriver«/✓ er uændret (#545's I2: intet falsk ✓)
  iSammenligning?: true;
  // #687 (V3): faktum uden værdi, men med sted → `vaerdi` er stedets etiket. Aldrig reference, aldrig dæmpet note.
  stedSomVaerdi?: true;
  // #731 (D2.5): stedet alene, men en anden række har en værdi af typen → faktummet er aldrig i puljen og sammenlignes aldrig som tekst
  udenforSammenligning?: true;
};

const unikkeRaekker = (rows: PublicPersonFactRow[]) => {
  const seen = new Set<string>();
  return rows.filter((r) => {
    const k = JSON.stringify(r);
    if (seen.has(k)) return false; // samme række fra flere medlems-id'er
    seen.add(k);
    return true;
  });
};

export const sorterUdgaver = (udgaver: Udgave[]) =>
  udgaver
    .map((u, i) => ({ u, i }))
    .sort((a, b) => (a.u.aar === b.u.aar ? a.i - b.i : a.u.aar == null ? 1 : b.u.aar == null ? -1 : b.u.aar - a.u.aar))
    .map((x) => x.u);

// En påstands værdi i den ønskede form; for dåb/begravelse med relative datoer opløst (se `oploser`).
type VaerdiFor = (r: PublicPersonFactRow, form: 'vist' | 'kilde') => string;
const raaVaerdi: VaerdiFor = (r, form) => factValue(r, undefined, form);
const formerFor = (r: PublicPersonFactRow, vaerdiFor: VaerdiFor): Dobbeltform =>
  ({ vaerdi: vaerdiFor(r, 'vist'), kildeVaerdi: vaerdiFor(r, 'kilde') });

// Påstanden som »Andre udsagn«, ét pr. henvisning, så ingen kilde går tabt; bogens, importens og navnenes kilde er som
// `factSource`. Redaktionens har kun dens registrerede kilder; uden nogen siger etiketten, at den er redaktionens (#552).
function udsagnAf(p: Paastand, vaerdiFor: VaerdiFor, input: UdgaveFaktaInput): PersonFactStatement[] {
  const udsagn = (r: PublicPersonFactRow, source: PersonFactSource): PersonFactStatement =>
    ({ assertionId: p.assertionId, value: vaerdiFor(r, 'vist'), source });
  if (!erRedaktionens(p.rows, input)) return p.rows.map((r) => udsagn(r, factSource(r)));
  const medKilde = p.rows.flatMap((r) => redaktionensKilder([r], input).map(({ tekst, vurdering }) =>
    udsagn(r, { ...factSource(r), label: tekst, vurdering: vurdering || undefined })));
  return medKilde.length ? medKilde : [udsagn(p.rows[0], { ...factSource(p.rows[0]), label: REDAKTIONENS })];
}

const unikkeEfterLabel = (kilder: PersonFactSource[]) => {
  const seen = new Set<string>();
  return kilder.filter((k) => {
    const nogle = k.recordRef ?? k.label;
    return seen.has(nogle) ? false : (seen.add(nogle), true);
  });
};

const unikkeUdsagn = (st: PersonFactStatement[]) => {
  const seen = new Set<string>();
  return st.filter((s) => {
    const k = `${s.assertionId}\u0000${s.source.label}`;
    return seen.has(k) ? false : (seen.add(k), true);
  });
};

// Distinkte værdier efter lighedsreglen, i første-set-rækkefølge. Hver gruppe samler alle sine kildeformer, så en senere
// værdi sammenlignes med dem alle (`medlemmer` = posterne selv). Helt uafhængigt af rækkefølgen er resultatet dog ikke: »ABT 1712«, teksten
// »Kammerherre o. 1712« og derefter »o. 1712« giver stadig to værdier, som før.
export const distinkte = <T extends Dobbeltform>(faktatype: string, poster: T[]) => {
  const ud: (T & Gruppe & { medlemmer: T[] })[] = [];
  for (const v of poster) {
    const g = ud.find((u) => gruppeEns(faktatype, u, v));
    if (g) {
      g.kildeVaerdier.push(v.kildeVaerdi);
      g.medlemmer.push(v);
    } else ud.push({ ...v, kildeVaerdier: [v.kildeVaerdi], medlemmer: [v] });
  }
  return ud;
};

// #389: falsk kun for en redaktørs »min vurdering« (udgavens_ord === false); manglende felt = sand (gammel DB-form).
export function erUdgavensOrd(r: { udgavens_ord?: boolean | null }): boolean {
  return r.udgavens_ord !== false;
}

export function udgaveForRaekker(input: UdgaveFaktaInput): Record<string, string | null> {
  const kendte = new Set(input.udgaver.map((u) => u.sourceId));
  const citerede = new Map<string, Set<string>>();
  for (const r of input.rows) {
    const pid = String(r.person_id);
    const s = citerede.get(pid) ?? new Set<string>();
    if (erUdgavensOrd(r) && r.source_id != null && kendte.has(String(r.source_id))) s.add(String(r.source_id));
    citerede.set(pid, s);
  }
  const ud: Record<string, string | null> = {};
  for (const [pid, s] of citerede) {
    const ext = input.udgaveForPersonRaekke[pid];
    // ekstern nøgle først; ellers den ene DAA-udgave, rækkens citationer peger på; ellers null (vises i alle)
    ud[pid] = ext != null && kendte.has(ext) ? ext : s.size === 1 ? [...s][0] : null;
  }
  return ud;
}

// Er påstanden udgavens egen (§5.2)? Bundet til udgavens post, citation til udgaven, eller en fritekstkilde,
// hvor ALLE tekster nævner netop denne udgave og ingen anden (tom liste eller modstrid → nej).
// En binding til en ANDEN udgaves post tæller ikke: så ville den udgave bekræfte sig selv (§5.1).
function erEgen(p0: Paastand, udgave: Udgave, input: UdgaveFaktaInput): boolean {
  // #552: redaktionens oplysning er aldrig bogens ord, heller ikke når en kildetekst på den nævner udgaven (navne som før)
  if (erRedaktionens(p0.rows, input)) return false;
  // #389: kun rækker, hvor citationen er udgavens egne ord, kan gøre påstanden til udgavens egen.
  const p = { ...p0, rows: p0.rows.filter(erUdgavensOrd) };
  const andenUdgave = (r: PublicPersonFactRow) =>
    r.source_id != null && String(r.source_id) !== udgave.sourceId && input.udgaver.some((u) => u.sourceId === String(r.source_id));
  if (p.rows.some((r) => r.record_ref && !andenUdgave(r))) return true;
  if (p.rows.some((r) => r.source_id != null && String(r.source_id) === udgave.sourceId)) return true;
  if (!p.rows.some((r) => r.source_id == null)) return false;
  const tekster = input.fritekstKilde[p.assertionId] ?? [];
  const andre = input.udgaver.filter((u) => u.sourceId !== udgave.sourceId);
  return tekster.length > 0
    && tekster.every((t) => t.includes(udgave.label) && !andre.some((u) => t.includes(u.label)));
}

// Alle fakta med deres visning i egen udgave, i buildPersonFacts' orden (typeorden, date_min, fact_id), med relative
// datoer opløst. `udenUdgaver`: valgt = null → alt som én udgave, valgt påstand som i dag.
// `foldet`: omtaler og markerede poster, der er lagt ind under et andet faktum (fact_id → det dækkende fact_id).
function fakta(input: UdgaveFaktaInput, udenUdgaver: boolean): { fs: FaktumVisning[]; foldet: ReadonlyMap<string, string> } {
  const raa = faktaRaa(input, udenUdgaver, raaVaerdi);
  const relativ = raa.some((f) => RELATIV_REFERENCE[f.faktatype]
    && [f.vaerdi, ...f.andre.map((a) => a.value), ...f.usikre.map((u) => u.vaerdi)].some(erRelativDato));
  const vist = relativ ? faktaRaa(input, udenUdgaver, oploser(referencer(raa), { ikkeFoerReference: true })) : raa;
  const { fs, foldet } = udenUdgaver ? { fs: vist, foldet: new Map<string, string>() } : udenDaekkedeOmtaler(vist, input);
  return { fs: medFornavne(fs, input), foldet };
}

// #541 (spec 2026-11-30-samme-person-to-gange-design.md; undtagelse fra trin 6e §5.2/§5.3 i docs/decisions.md): når to
// fra slægten gifter sig, gentager hver post ægtefællens data med en henvisning (»(se nr. N)«, »(se S. N)«), og importen
// oprettede en person for omtalen. Har personen PRÆCIS én egen post i udgaven (koordinat), lægges et omtalefaktum, som
// egen posts faktum af samme type dækker, ind under egen post: det vises ikke og indgår ikke i andre udgavers noter.
// Alt andet fra omtalen (uenighed, redaktørfakta, omstridte, typer egen post mangler) vises som i dag.
const DATOTYPER: ReadonlySet<string> = new Set(['fødsel', 'dåb', 'død', 'begravelse']);
// Ægtefælle-formens småord (fast liste; slutreview 30/11: ikke »alt med lille forbogstav«, så tilnavne som »den yngre«
// og OCR-fejl som »marie« ikke skjules).
const PARTIKLER: ReadonlySet<string> = new Set(['af', 'til', 'de', 'von', 'zu', 'der', 'født']);
const ord = (s: string) => s.split(/\s+/u).map((w) => w.replace(/^[,;:.]+|[,;:.]+$/gu, '')).filter((w) => w !== '');

// Står egen posts navn `e` ordret (ordgrænse, ens versaler) i omtalens `o`, og er hvert ord i overskuddet ægtefælle-
// formens tillæg — et af småordene (»af«, »til«), en adelstitel (»komtesse«, »Comtesse«), godset efter »til« (»til
// Glasau«) eller slægtsnavnet? Et ekstra fornavn (»Anna« / »Anna Marie …«), en rangtitel eller en fremmed slægt efter
// »af«/»von« (»Marie von Holstein« — ellers et falsk ✓ i den anden udgave) dækkes ikke (projektejerens stramning og
// slutreview 30/11).
function navnDaekker(e: string, o: string, slaegtsord: ReadonlySet<string>): boolean {
  return kaldenavnsformer(e).some((ee) => navnDaekkerOrdret(ee, o, slaegtsord));
}

// MIDLERTIDIG (#603: bruges kun af omtaledækningen og fjernes med den).
// #541 restmåling 2/12: egen posts navn med et kaldenavn i parentes (»Marie (Mimi) Sophie«, »Hinrich (Henrik) Carl«)
// dækker en omtale, der skriver navnet uden parentesen — enten uden kaldenavnet (»Marie Sophie«) eller med kaldenavnet i
// stedet for ordet foran (»Henrik Carl«). Formerne udledes KUN af egen posts navn, så omtalen aldrig skjules, når den selv
// rummer noget, egen post ikke har (et kaldenavn, et ekstra fornavn, en anden stavemåde). Højst tre parenteser.
const KALDENAVN = /(\S+)\s+\(([\p{L}\p{M}' -]+)\)/gu;
function kaldenavnsformer(e: string): string[] {
  const ee = e.trim().replace(/\s+/gu, ' ');
  const fund = [...ee.matchAll(KALDENAVN)];
  if (!fund.length || fund.length > 3) return [ee];
  let former = [''];
  let rest = 0;
  for (const m of fund) {
    const foer = ee.slice(rest, m.index);
    const kald = m[2].trim();
    former = former.flatMap((f) => [`${f}${foer}${m[1]}`, `${f}${foer}${kald}`]);
    rest = m.index! + m[0].length;
  }
  return [ee, ...former.map((f) => (f + ee.slice(rest)).replace(/\s+/gu, ' ').trim())];
}

function navnDaekkerOrdret(ee: string, o: string, slaegtsord: ReadonlySet<string>): boolean {
  const oo = o.trim().replace(/\s+/gu, ' ');
  if (!ee) return false;
  for (let i = oo.indexOf(ee); i !== -1; i = oo.indexOf(ee, i + 1)) {
    const foer = oo[i - 1], efter = oo[i + ee.length];
    if ((foer != null && /[\p{L}\p{N}]/u.test(foer)) || (efter != null && /[\p{L}\p{N}]/u.test(efter))) continue;
    const overskud = [ord(oo.slice(0, i)), ord(oo.slice(i + ee.length))];
    if (overskud.every((ws) => ws.every((w, j) => PARTIKLER.has(w) || erAdelsTitel(w)
      || (j > 0 && ws[j - 1] === 'til') || slaegtsord.has(w)))) return true;
  }
  return false;
}

const klar = (f: FaktumVisning) => f.art === 'egen' && f.vaerdi !== '' && !f.omstridt && !f.andre.length && !f.udenforSammenligning
  && !uopløstRelativ(f.faktatype, f.vaerdi);

function daekker(e: FaktumVisning, o: FaktumVisning, slaegtsord: ReadonlySet<string>): boolean {
  if (e.faktatype !== o.faktatype || !klar(e) || !klar(o)) return false;
  const t = o.faktatype;
  if (DATOTYPER.has(t)) {
    const de = e.dato, dO = o.dato;
    if (!de || !dO || de.min !== dO.min || de.max !== dO.max || de.kval !== dO.kval || de.sikkerhed !== dO.sikkerhed) return false;
    // de strukturerede felter alene dækker aldrig: den viste (opløste) tekst skal også være ens eller stå i egen posts
    // (slutreview I1 — ellers forsvandt en afvigende opløst »s.d.« eller et »omkr.«). »Står i« måles kun på kildens egen
    // ordlyd: den omskrevne ville dække flere omtaler (»3. juni 1712« står i »efter 3. juni 1712«).
    return ensFakta(t, e, o) || staarITeksten(e.kildeVaerdi, o.kildeVaerdi);
  }
  if (t === 'navn') return navnDaekker(e.vaerdi, o.vaerdi, slaegtsord);
  return ensFakta(t, e, o);
}

// #541 rest (spec 2026-12-01-henvisningsposter-design.md »Visning«): en markeret post dækkes af hovedopslaget som ovenfor
// — og for en dato, der mangler struktur (date_min) på den ene side, også når den viste tekst er ens efter lighedsreglen
// (fejlpostens datoer har ofte ingen struktur). Aldrig ved afvigende tekst (»omkr.«, »?«, andet år).
function daekkerMarkeret(e: FaktumVisning, o: FaktumVisning, slaegtsord: ReadonlySet<string>): boolean {
  if (daekker(e, o, slaegtsord)) return true;
  return DATOTYPER.has(o.faktatype) && e.faktatype === o.faktatype && klar(e) && klar(o)
    && (e.dato?.min == null || o.dato?.min == null) && ensFakta(o.faktatype, e, o);
}

// #541 rest: personens rækker i én udgave, delt i markerede poster (X → hovedopslaget Y) og resten (`egne`, #545).
//  - markeret: `postMarkeringer` har X → Y, og både X og Y er blandt personens rækker med koordinat i udgaven. En
//    markering til en række uden for personen eller i en anden udgave (fx efter en fjernet samme_som, Review Focus 1)
//    ignoreres, og det samme gør enhver tvetydig markering (flere mål fra X, eller en kæde) — de vises som i dag.
//  - oversigt (MIDLERTIDIG, #603/#604 — udleder ud fra herkomst; markeringerne ovenfor er data og bliver): koordinatens
//    herkomst er `legacy_external_id`, og præcis én af personens rækker i udgaven har en
//    `placement` (6d-2a's regel). Foldes som en markeret post under den placement, men uden »fejl« (kontrollerens
//    afgørelse 1/12: oversigten skriver groft — år mod fuld dato, kortform af navnet — så #545's dækning foldede intet).
//    Er oversigtsrækken eller placement-rækken selv med i en markering, foldes den ikke og vises som i dag.
type Markeret = { til: string; ogsaa: Omit<OgsaaSom, 'vaerdi'> };
function postKlasser(pids: string[], udgave: Udgave, input: UdgaveFaktaInput) {
  const iU = new Set(pids);
  const koord = input.koordinatForPersonRaekke ?? {};
  const ms = (input.postMarkeringer ?? []).filter((m) => m.fra !== m.til && iU.has(m.fra) && iU.has(m.til));
  const markeret = new Map<string, Markeret>();
  for (const m of ms) {
    const tvetydig = ms.some((n) => n !== m && (n.fra === m.fra || n.fra === m.til || n.til === m.fra));
    if (tvetydig) continue;
    // frasen kun fra en koordinat i den viste udgave (en anden udgaves side/nr ville pege forkert)
    const k = koord[m.fra];
    const frase = (k?.sourceId === udgave.sourceId ? postFrase(k) : null) ?? 'et andet sted';
    markeret.set(m.fra, { til: m.til, ogsaa: { udgave, frase, fejl: m.rolle === 'fejlpost_af' } });
  }
  const herkomst = (p: string) => (koord[p]?.sourceId === udgave.sourceId ? koord[p].provenance : null);
  const placements = pids.filter((p) => herkomst(p) === 'placement');
  const iMarkering = (p: string) => ms.some((m) => m.fra === p || m.til === p);
  if (placements.length === 1 && !ms.some((m) => m.fra === placements[0])) {
    for (const p of pids) {
      if (herkomst(p) !== 'legacy_external_id' || iMarkering(p)) continue;
      // oversigtsrækkens nr er et internt id (fx »1939-7«), som læseren ikke kan slå op → siden, ellers »i oversigten«
      const k = koord[p];
      const side = k?.sourceId === udgave.sourceId ? k.side : null;
      markeret.set(p, { til: placements[0], ogsaa: { udgave, frase: side !== null ? `på s. ${side}` : 'i oversigten', fejl: false } });
    }
  }
  return { markeret, egne: pids.filter((p) => !markeret.has(p)) };
}

function udenDaekkedeOmtaler(fs: FaktumVisning[], input: UdgaveFaktaInput): { fs: FaktumVisning[]; foldet: Map<string, string> } {
  const foldet = new Map<string, string>();
  // udgave → personens rækker (pid) med koordinat i udgaven. Kortet er hele modellens (web og mobil giver alle personers
  // koordinater med), så kun pid'er blandt personens egne rækker tæller (prod-tjek 30/11).
  const iUdgave = new Map<string, string[]>();
  for (const pid of new Set(input.rows.map((r) => String(r.person_id)))) {
    const u = input.udgaveForPersonRaekke[pid];
    if (u != null) iUdgave.set(u, [...(iUdgave.get(u) ?? []), pid]);
  }
  const klasser = new Map<string, ReturnType<typeof postKlasser>>();
  for (const u of input.udgaver) {
    const pids = iUdgave.get(u.sourceId);
    if (pids) klasser.set(u.sourceId, postKlasser(pids, u, input));
  }
  // Slægtsord: slægtens navn og efternavnet (sidste ord) i udgavens EGNE fødenavne — ikke en anden udgaves eller
  // redaktørens, som kunne frigive et fornavn (slutreview M2).
  const slaegtsord = (u: string) => new Set([
    ...ord(input.slaegtsnavn ?? ''),
    ...fs.filter((f) => f.faktatype === 'fødenavn' && f.art === 'egen' && f.udgave === u).flatMap((f) => ord(f.vaerdi).slice(-1)),
  ].filter((w) => !PARTIKLER.has(w)));
  const tilbage = fs.flatMap((o): FaktumVisning[] => {
    const k = o.udgave == null ? undefined : klasser.get(o.udgave);
    if (!k) return [o];
    const m = k.markeret.get(o.personId);
    if (m) {
      // markeret post: dækket af hovedopslaget → vises ikke; udækket udgaveeget, entydigt faktum → dæmpet note; alt andet
      // (omstridt, andre udsagn, redaktørfaktum, uden valg) vises som i dag (Review Focus 4)
      const so = slaegtsord(o.udgave!);
      if (o.stedSomVaerdi) return []; // #687: et sted alene bliver aldrig en ny dæmpet note
      const daekkende = fs.find((e) => e.personId === m.til && e.udgave === o.udgave && daekkerMarkeret(e, o, so));
      if (daekkende) {
        foldet.set(o.factId, daekkende.factId);
        return [];
      }
      return [o.art === 'egen' && !o.omstridt && !o.andre.length ? { ...o, markeret: { ...m.ogsaa, vaerdi: o.vaerdi } } : o];
    }
    // MIDLERTIDIG (#603): #545's udledte omtaledækning herfra og ned; markeringerne ovenfor er data og bliver.
    // #545: markerede rækker (også oversigtsrækker) tæller ikke som egen post
    if (k.egne.length !== 1 || o.personId === k.egne[0]) return [o];
    const so = slaegtsord(o.udgave!);
    const daekkende = fs.find((e) => e.personId === k.egne[0] && e.udgave === o.udgave && daekker(e, o, so));
    if (daekkende) {
      foldet.set(o.factId, daekkende.factId);
      return [];
    }
    // MIDLERTIDIG (#603: fjernes, når genimporten følger henvisninger; ligesom #545-grenen ovenfor og kaldenavnsformer).
    // #541 rest (projektejeren 3/12): et udækket NAVN fra en omtale uden koordinat i udgaven (ægtefælleomtale, 1939's
    // oversigter) står som dæmpet note under egen posts navn — samme mekanisme som de markerede poster: intet tabes,
    // men omtalens navnevariant er ikke et ligeværdigt andet navn. Den tæller stadig i andre udgavers sammenligning
    // (`iSammenligning`), så deres »… skriver«/✓ er som før. Kun navn: en anden dato, titel o.l. i omtalen står stadig som egen linje (#545).
    if (o.faktatype === 'navn' && o.art === 'egen' && !o.omstridt && !o.andre.length
      && !(iUdgave.get(o.udgave!) ?? []).includes(o.personId)
      && fs.some((e) => e.personId === k.egne[0] && e.udgave === o.udgave && e.faktatype === 'navn' && klar(e))) {
      const udgave = input.udgaver.find((u) => u.sourceId === o.udgave)!;
      const side = input.rows.find((r) => String(r.fact_id) === o.factId && String(r.source_id) === o.udgave && r.side)?.side ?? null;
      return [{ ...o, markeret: { udgave, frase: side ? `på s. ${side}` : 'et andet sted', fejl: false, vaerdi: o.vaerdi }, iSammenligning: true }];
    }
    return [o];
  });
  return { fs: tilbage, foldet };
}

// #537 (projektejeren 30/11, variant B — afløser #401 løsning A, hvor fødenavn-linjen blev skjult): en ingifts navn
// (»Anna Hansen«) vises som fornavne (»Anna«), når HVER visning, navnet står i, viser ét og samme fødenavn:
//  - navn med udgave U står i U's visning sammen med U's og udgaveløse fødenavne → de skal alle være samme navn;
//  - navn uden udgave står i alle visninger → der skal være et udgaveløst fødenavn, og ALLE fødenavne være samme navn.
// Kræver et entydigt, ikke-omstridt navn og fødenavne. Kun visning: `vaerdi` forbliver hel, så lighed, noter og
// »Kun i …« sammenligner som før (ingen falsk ✓, ingen ny uenighed). Sammenlægning: se linjerFor.
const entydig = (f: FaktumVisning) => f.vaerdi !== '' && !f.omstridt && !f.andre.length && !f.usikre.length;
// Preview-fund 30/11 (projektejeren valgte B): viser udgavevisningen bogens egen påstand (»Anna komtesse Hansen«), mens
// redaktørens valgte navn er renset (#521: »Anna Hansen«, uden kilde), tages fornavnene fra det valgte navn, og bogens
// tekst står ved siden af (`bogensNavn`) — ellers blev titlen hængende i »Fornavne«. `vaerdi` er uændret bogens tekst.
function medFornavne(fs: FaktumVisning[], input: UdgaveFaktaInput): FaktumVisning[] {
  const udgaver = input.udgaver;
  const alleFoedenavne = fs.filter((g) => g.faktatype === 'fødenavn');
  return fs.map(({ valgtVaerdi, ...g }) => {
    // #543: født i slægten → redaktørens rensede navn bæres videre (før fødenavn-tjekket: født i slægten har næsten
    // aldrig et fødenavn). Aldrig for en markeret post (#541) — dens faktum er en dæmpet note.
    const u = udgaver.find((x) => x.sourceId === g.udgave);
    const f: FaktumVisning = input.foedtISlaegten && typeof valgtVaerdi === 'string' && u
      && g.faktatype === 'navn' && entydig(g) && !g.markeret
      ? { ...g, valgtNavn: { vaerdi: valgtVaerdi, udgave: u, medSlaegtsnavn: navnRummerSlaegtsnavn(valgtVaerdi, g.vaerdi, input.slaegtsnavn) } }
      : g;
    if (f.faktatype !== 'navn' || !entydig(f) || f.udenforSammenligning || valgtVaerdi === null) return f;
    const foedenavne = f.udgave == null
      ? (alleFoedenavne.some((g) => g.udgave == null) ? alleFoedenavne : [])
      : alleFoedenavne.filter((g) => g.udgave === f.udgave || g.udgave == null);
    if (!foedenavne.length || !foedenavne.every((g) => entydig(g) && sammeSlaegtsnavn(g.vaerdi, foedenavne[0].vaerdi))) return f;
    // #541 rest: et fødenavn, der kun står som dæmpet note (markeret post), deler ikke navnet — så stod efternavnet kun i
    // noten; et afvigende markeret fødenavn spærrer derimod som ovenfor (konservativt)
    if (foedenavne.every((g) => g.markeret)) return f;
    const fraBogen = fornavneFoerFoedenavn(f.vaerdi, foedenavne[0].vaerdi);
    // valgt = bogens fornavne (»Detlef« mod bogens »Detlef de Reventlou«): bogens tekst er netop fornavne + fødenavn
    if (valgtVaerdi === undefined || (fraBogen != null && faktaVaerdierEns('navn', fraBogen, valgtVaerdi))) {
      return fraBogen == null ? f : { ...f, fornavne: fraBogen };
    }
    const fornavne = fornavneFoerFoedenavn(valgtVaerdi, foedenavne[0].vaerdi);
    const udgave = udgaver.find((u) => u.sourceId === f.udgave);
    // valgtVaerdi sættes kun i en udgaves visning (vist ≠ valgt), så udgaven findes altid her
    return fornavne == null || !udgave ? f : { ...f, fornavne, bogensNavn: { udgave, vaerdi: f.vaerdi } };
  });
}

function faktaRaa(input: UdgaveFaktaInput, udenUdgaver: boolean, vaerdiFor: VaerdiFor): FaktumVisning[] {
  const raekkeUdgave = udgaveForRaekker(input);
  const udgaveMap = new Map(input.udgaver.map((u) => [u.sourceId, u]));
  const byFact = new Map<string, PublicPersonFactRow[]>();
  for (const r of unikkeRaekker(input.rows)) {
    if (FAKTA_UDELADT.includes(r.faktatype)) continue;
    const k = String(r.fact_id);
    const g = byFact.get(k);
    if (g) g.push(r);
    else byFact.set(k, [r]);
  }

  // #687 (V3, I1): stedet som værdi kun når INGEN række (alle medlems-id'er og udgaver) har en ikke-tom værdi af typen.
  const kort = input.stedForFakta;
  const typerMedVaerdi = kort ? new Set(input.rows.filter((r) => !erTomFaktaVaerdi(vaerdiFor(r, 'vist'))).map((r) => r.faktatype)) : null;
  // #731 (D2.5): har en anden række en værdi af typen, beholdes stedet alene kun, når der vises udgaver — som `udenforSammenligning`
  const stedSomVaerdi = (faktatype: string, factId: string): { tekst: string; udenfor: boolean } | null => {
    const eget = kort?.[factId];
    if (!kort || !eget) return null;
    const udenfor = typerMedVaerdi!.has(faktatype);
    if (udenfor && udenUdgaver) return null;
    const ider = [...new Set(input.rows.filter((r) => r.faktatype === faktatype).map((r) => String(r.fact_id)))]
      .filter((id) => kort[id]?.stedId === eget.stedId);
    const fs = faellesSted(kort, ider);
    return fs ? { tekst: stedEtiket(fs), udenfor } : null;
  };

  const ordnet = [...byFact.values()].sort((ra, rb) => {
    const a = ra[0], b = rb[0];
    return typeRank(a.faktatype) - typeRank(b.faktatype)
      || (a.date_min === b.date_min ? 0 : a.date_min == null ? 1 : b.date_min == null ? -1 : a.date_min < b.date_min ? -1 : 1)
      || Number(a.fact_id) - Number(b.fact_id);
  });

  const ud: FaktumVisning[] = [];
  for (const rs of ordnet) {
    const first = rs[0];
    const hjemUdgave = udgaveMap.get(raekkeUdgave[String(first.person_id)] ?? '') ?? null;
    const udgave = udenUdgaver ? undefined : hjemUdgave ?? undefined;

    // én påstand pr. assertion (rækkerne er én pr. påstand × citation)
    const paastande = new Map<string, Paastand>();
    for (const r of rs) {
      const k = String(r.assertion_id);
      const p = paastande.get(k);
      if (p) {
        p.rows.push(r);
        p.chosen ||= r.chosen;
        p.bundet ||= !!r.record_ref;
      } else {
        paastande.set(k, { assertionId: k, rows: [r], ...formerFor(r, vaerdiFor), chosen: r.chosen, bundet: !!r.record_ref });
      }
    }
    const alle = [...paastande.values()];
    const valgt = alle.find((p) => p.chosen);
    // Hvilken bogs egne ord er påstanden? Rækkens egen udgave først, ellers den udgave, den citerer ordret.
    const bogFor = (p: Paastand): Udgave | undefined => (hjemUdgave && erEgen(p, hjemUdgave, input) ? hjemUdgave
      : input.udgaver.find((u) => p.rows.some((r) => erUdgavensOrd(r) && String(r.source_id) === u.sourceId)));
    const base = { factId: String(first.fact_id), personId: String(first.person_id), faktatype: first.faktatype, udgave: udgave?.sourceId ?? null,
      omstridt: first.conclusion_status === 'omstridt', hjemUdgave,
      valgtAssertionId: valgt?.assertionId ?? null,
      valgtForm: valgt ? { vaerdi: valgt.vaerdi, kildeVaerdi: valgt.kildeVaerdi } : null,
      redaktionen: valgt && !erTomFaktaVaerdi(valgt.vaerdi) && erRedaktionens(valgt.rows, input)
        ? { kilder: redaktionensKilder(valgt.rows, input), faktaKilder: unikkeEfterLabel(valgt.rows.map(factSource)) } : null,
      bogensUdsagn: alle.flatMap((p): BogensUdsagn[] => {
        const bog = erTomFaktaVaerdi(p.vaerdi) ? undefined : bogFor(p);
        return bog ? [{ assertionId: p.assertionId, vaerdi: p.vaerdi, kildeVaerdi: p.kildeVaerdi, udgave: bog }] : [];
      }) };
    const ikkeTomme = (ps: Paastand[]) => ps.flatMap((p) => udsagnAf(p, vaerdiFor, input)).filter((s) => !erTomFaktaVaerdi(s.value));

    // Udgavens egne, ikke-tomme udsagn blandt ps — kun de kan indgå i en anden udgaves noter.
    const egneVaerdier = (ps: Paastand[]) => (udgave
      ? ps.filter((p) => erEgen(p, udgave, input)).flatMap((p) => p.rows.map((r): Udsagn => ({ ...formerFor(r, vaerdiFor), assertionId: p.assertionId })))
        .filter((v) => !erTomFaktaVaerdi(v.vaerdi))
      : []);
    const udenVaerdi = (andre: PersonFactStatement[], usikre: Udsagn[]) => {
      if (andre.length) ud.push({ ...base, art: usikre.length ? 'uden-valg' : 'som-i-dag', vistAssertionId: null, vaerdi: '', kildeVaerdi: '', kilder: [], andre, usikre });
    };

    if (!valgt) {
      udenVaerdi(ikkeTomme(alle), egneVaerdier(alle));
      continue;
    }

    let vist = valgt;
    let art: FaktumVisning['art'] = 'som-i-dag';
    if (udgave) {
      if (erEgen(valgt, udgave, input)) art = 'egen';
      else {
        const alternativ = alle
          // et tomt alternativ må ikke sluge redaktørens ikke-tomme valg → så vises valget som i dag
          .filter((p) => p !== valgt && !erTomFaktaVaerdi(p.vaerdi) && erEgen(p, udgave, input))
          .sort((a, b) => Number(b.bundet) - Number(a.bundet) || Number(a.assertionId) - Number(b.assertionId)
            || (a.assertionId < b.assertionId ? -1 : a.assertionId > b.assertionId ? 1 : 0))[0];
        if (alternativ) {
          vist = alternativ;
          art = 'egen';
        }
      }
    }
    // Andre udsagn = øvrige påstande, men ikke et tilsidesat redaktørvalg uden udgavens egen kilde: det vises
    // som redaktionens oplysning under bogens ord (`haegtRedaktionensPaa`, #552), for navne kun i navnet øverst.
    const oevrige = alle.filter((p) => p !== vist && !(vist !== valgt && p === valgt));
    const andre = ikkeTomme(oevrige);
    if (erTomFaktaVaerdi(vist.vaerdi)) {
      // Tom vist værdi: ingen linje — medmindre faktummet har andre, ikke-tomme udsagn; de må ikke forsvinde.
      // De vises som ved omstridt uden valg (vaerdi '', alt i `andre`) og tæller aldrig som ✓ i andre udgaver.
      // #687 (V3): har faktummet intet udsagn, men et sted — og ingen anden række af typen har en værdi — er stedet værdien.
      const sted = andre.length ? null : stedSomVaerdi(first.faktatype, base.factId);
      if (sted != null) {
        const vr0 = vist.rows[0];
        ud.push({ ...base, art, vistAssertionId: vist.assertionId, vaerdi: sted.tekst, kildeVaerdi: sted.tekst, kilder: unikkeEfterLabel(vist.rows.map(factSource)), andre: [], usikre: [],
          stedSomVaerdi: true, ...(sted.udenfor ? { udenforSammenligning: true as const } : {}),
          dato: { min: vr0.date_min, max: vr0.date_max, kval: vr0.date_qualifier ?? 'exact', sikkerhed: vr0.date_certainty ?? 'certain' } });
        continue;
      }
      udenVaerdi(andre, egneVaerdier(oevrige));
      continue;
    }
    const vr = vist.rows[0];
    ud.push({ ...base, art, vistAssertionId: vist.assertionId, vaerdi: vist.vaerdi, kildeVaerdi: vist.kildeVaerdi, kilder: unikkeEfterLabel(vist.rows.map(factSource)), andre, usikre: [],
      dato: { min: vr.date_min, max: vr.date_max, kval: vr.date_qualifier ?? 'exact', sikkerhed: vr.date_certainty ?? 'certain' },
      ...(vist !== valgt && !erTomFaktaVaerdi(valgt.vaerdi) && !ensFakta(first.faktatype, valgt, vist)
        // et valgt udsagn citeret til en anden DAA-udgave er den udgaves ord — det deles ikke ind i denne (Opus-review);
        // en »min vurdering« med henvisning til udgaven (#389, udgavens_ord falsk) er ikke udgavens ord
        ? (valgt.rows.some((r) => erUdgavensOrd(r) && r.source_id != null && udgaveMap.has(String(r.source_id)))
          ? { valgtVaerdi: null } : { valgtVaerdi: valgt.vaerdi })
        : {}) });
  }
  return ud;
}

// ---- relative datoer (§5.4a, afgørelse 12) ----

// Dåb opløses ud fra fødslen, begravelse og bisættelse ud fra døden på samme personrække.
const RELATIV_REFERENCE: Record<string, string> = { dåb: 'fødsel', begravelse: 'død', bisættelse: 'død' };
// En (uopløst) relativ dato må aldrig give ✓ — spec'en nævner dåb, begravelse, død, titel og dekoration; her gælder
// det alle typer (også fødsel o.l., 0 på stand-in), undtagen navne, hvor »S. A.« kan være initialer.
const RELATIV_FRI: ReadonlySet<string> = new Set(['navn', 'tilnavn']);
export const uopløstRelativ = (faktatype: string, v: string) => !RELATIV_FRI.has(faktatype) && erRelativDato(v);

// Referencen er rækkens viste fødsel/død (personrække + type → værdi). Den er null (flertydig), når rækken viser
// mere end én værdi af typen, der ikke er ens efter lighedsreglen, eller når et faktum af typen er omstridt eller
// uden vist værdi (final review O-I2/C4) — så opløses intet, og bogens tekst vises.
type Referencer = Map<string, Dobbeltform | null>;
function referencer(fs: FaktumVisning[]): Referencer {
  const ud: Referencer = new Map();
  for (const f of fs) {
    if (!Object.values(RELATIV_REFERENCE).includes(f.faktatype)) continue;
    if (f.stedSomVaerdi) continue; // #687: et sted alene er hverken reference eller flertydighed
    const k = `${f.personId}\u0000${f.faktatype}`;
    const før = ud.get(k);
    if (før === null) continue;
    if (f.vaerdi === '' || f.omstridt) ud.set(k, null);
    else if (før === undefined) ud.set(k, f);
    else if (!ensFakta(f.faktatype, før, f)) ud.set(k, null);
  }
  return ud;
}

// Værdien med relative datoer opløst — pr. del (vaerdi_tekst, date_raw) før dobbelttjekket i factValue (§5.8).
// Kan et led i en af delene ikke opløses, vises hele værdien som bogens tekst; den forbliver relativ og kan derfor aldrig give ✓ (se `ens`).
// Begge former opløses mod den VISTE reference: så er de altid opløst eller uopløst sammen (kildeformen »1712 (25. marts)«
// kan ikke læses som reference), og værnet mod ✓ på en uopløst dato dækker også kildeformen.
// `kaedebrud` (måling): fact_id'er, hvor et relativt datofelt ved siden af en tekst med dato hindrede opløsningen.
function oploser(ref: Referencer, valg: OploesValg, kaedebrud?: Set<string>): VaerdiFor {
  return (r, form) => {
    const refType = RELATIV_REFERENCE[r.faktatype];
    if (!refType) return factValue(r, undefined, form);
    const reference = ref.get(`${String(r.person_id)}\u0000${refType}`)?.vaerdi ?? null;
    const tekst = visDel(r.vaerdi_tekst);
    const dato = visDel(r.date_raw);
    let raekke = r;
    if (tekst && dato && erRelativDato(dato) && indeholderDato(tekst)) {
      // Et datofelt, der står ordret i teksten (visningens regel, #478), er intet selvstændigt led: teksten opløses
      // for sig, og kæden af datoer i teksten tjekkes af `oploesRelativDato`. Ellers kan feltets »s.d.«/»s.m.«
      // henvise til tekstens dato i stedet for referencen (»bisat 5. april s.å. og begravet« + »s.d.«), og intet
      // opløses — hele værdien er bogens tekst (final review C3).
      if (!datoVisesIForvejen(tekst, dato)) {
        kaedebrud?.add(String(r.fact_id));
        return factValue(r, undefined, form);
      }
      raekke = { ...r, date_raw: null };
    }
    let fejl = false;
    const opl = factValue(raekke, (v) => {
      if (!erRelativDato(v)) return v;
      const o = oploesRelativDato(v, reference, valg);
      if (o == null) fejl = true;
      return o ?? v;
    }, form);
    // kan én del ikke opløses, vises hele værdien som bogens tekst (ingen halvt opløst blanding)
    return fejl ? factValue(r, undefined, form) : opl;
  };
}

// #687: `egneIder` = linjens egne (ikke-markerede) fakta, til stedets kandidater; `stedSomVaerdi` = stedet er selve værdien.
// #731: `egenIder` = kun de fakta, der er den valgte udgaves egne (art === 'egen'); redaktørens og rækker uden udgave er ikke med.
// #731: `kunSted` = linjen er et sted alene, mens en anden række har en værdi af typen (`udenforSammenligning`).
// `kildeVaerdier`: kildeformen af ALLE linjens sammenlagte fakta (ikke de markerede) — en anden udgave kan ligne hvilken som helst.
export type Linje = UdgaveFaktaLinje & { egen: boolean; norm: string | null; kildeVaerdier: string[]; egneIder: string[]; egenIder: string[]; stedSomVaerdi?: true; kunSted?: true;
  // #552: de fakta, linjen er bygget af. En markeret post er kun med, når den selv er linjen (`daempet`) — heller ikke når
  // dens værdi er lig hovedlinjens og kun dens kilde er lagt til: en rettelse af linjen må ikke ramme henvisningen.
  fakta: FaktumVisning[];
  // #552: markerede poster, der er lagt til linjen: med samme værdi (`optagneIder`) eller som dæmpet note (`noteIder`)
  optagneIder: string[]; noteIder: string[] };

const unikke = (ider: string[]) => [...new Set(ider)];
const medFaktum = (x: { factIds?: string[] }, factId: string) => { x.factIds = unikke([...(x.factIds ?? []), factId]); };

export function linjerFor(fs: FaktumVisning[]): Linje[] {
  const linjer: Linje[] = [];
  const ids = new Map<Linje, string[]>();
  for (const f of fs) {
    if (f.markeret) continue; // #541 rest: hægtes på nedenfor (en markeret post kan sortere før hovedopslaget)
    // tom linje og uopløst relativ dato sammenlægges aldrig (samme tekst kan betyde forskellige datoer)
    const norm = f.vaerdi === '' || uopløstRelativ(f.faktatype, f.vaerdi) ? null : normaliserFaktaVaerdi(f.faktatype, f.vaerdi);
    const hit = norm == null ? undefined
      : linjer.find((l) => l.faktatype === f.faktatype && l.norm !== null && gruppeEns(f.faktatype, l, f));
    if (hit) {
      // sammenlægning (§5.2): samme type og ens værdi → én linje, kilderne samlet
      hit.kilder = unikkeEfterLabel([...hit.kilder, ...f.kilder]);
      hit.andre = unikkeUdsagn([...hit.andre, ...f.andre]);
      hit.omstridt ||= f.omstridt;
      hit.egen ||= f.art === 'egen';
      // #537: en sammenlagt linje står kun delt, når alle dens fakta var delt ens, og den hverken er omstridt eller
      // har andre udsagn (slutreview I1) — ellers afhang visningen af fact_id-rækkefølgen
      if (hit.fornavne !== f.fornavne || hit.omstridt || hit.andre.length) {
        delete hit.fornavne;
        delete hit.bogensNavn;
      } else if (!f.bogensNavn) delete hit.bogensNavn; // to fakta med ens bogtekst: står én udelt, er den ikke afvigende
      // #543: det rensede navn står kun, når alle fakta i linjen har samme rensede navn (som #537 ovenfor)
      if (!hit.valgtNavn || !f.valgtNavn || hit.omstridt || hit.andre.length
        || !faktaVaerdierEns('navn', hit.valgtNavn.vaerdi, f.valgtNavn.vaerdi)) delete hit.valgtNavn;
      hit.kildeVaerdier.push(f.kildeVaerdi);
      hit.fakta.push(f);
      ids.get(hit)!.push(f.factId);
      hit.egneIder.push(f.factId);
      if (f.art === 'egen') hit.egenIder.push(f.factId);
      continue;
    }
    const l: Linje = {
      noegle: '', faktatype: f.faktatype, vaerdi: f.vaerdi, kilder: f.kilder, omstridt: f.omstridt,
      andre: unikkeUdsagn(f.andre), noter: [], egen: f.art === 'egen', norm, kildeVaerdier: [f.kildeVaerdi],
      egneIder: [f.factId], egenIder: f.art === 'egen' ? [f.factId] : [], fakta: [f], optagneIder: [], noteIder: [],
      ...(f.stedSomVaerdi ? { stedSomVaerdi: true as const } : {}),
      ...(f.udenforSammenligning ? { kunSted: true as const } : {}),
      // sammenlagte linjer har ens norm; den første fakta bestemmer fornavnene
      ...(f.fornavne != null ? { fornavne: f.fornavne } : {}),
      ...(f.bogensNavn != null ? { bogensNavn: f.bogensNavn } : {}),
      ...(f.valgtNavn != null ? { valgtNavn: f.valgtNavn } : {}),
    };
    linjer.push(l);
    ids.set(l, [f.factId]);
  }
  // #541 rest: en markeret posts udækkede faktum står som dæmpet note under første linje af samme type; mangler typen,
  // som en dæmpet linje på typens plads. Ingen af delene er `egen`, så de får ingen noter og dækker intet i »Kun i …«.
  const kildeAf = new Map<OgsaaSom, string>(); // noternes kildeform (OgsaaSom er offentlig og bærer kun den viste)
  const former = (o: OgsaaSom): Dobbeltform => ({ vaerdi: o.vaerdi, kildeVaerdi: kildeAf.get(o)! });
  const samme = (a: OgsaaSom, b: OgsaaSom, t: string) => a.udgave.sourceId === b.udgave.sourceId && a.frase === b.frase
    && a.fejl === b.fejl && ensFakta(t, former(a), former(b));
  for (const f of fs) {
    if (!f.markeret) continue;
    const o: OgsaaSom = { ...f.markeret, factIds: [f.factId] };
    kildeAf.set(o, f.kildeVaerdi);
    // ens med en linje af typen (fx et hovedopslag, der ikke er `klar`, fordi det har andre udsagn) → lagt sammen med
    // linjen som i første gennemløb; en note må ikke gentage linjens egen værdi (task-review 1/12)
    const ensLinje = uopløstRelativ(f.faktatype, o.vaerdi) ? undefined
      : linjer.find((l) => l.faktatype === f.faktatype && !l.daempet && l.norm !== null && gruppeEns(f.faktatype, l, f));
    if (ensLinje) {
      ensLinje.kilder = unikkeEfterLabel([...ensLinje.kilder, ...f.kilder]);
      ids.get(ensLinje)!.push(f.factId);
      ensLinje.optagneIder.push(f.factId);
      continue;
    }
    const vaert = linjer.find((l) => l.faktatype === f.faktatype && !l.daempet);
    if (vaert) {
      const noter = (vaert.ogsaaSom ??= []);
      vaert.noteIder.push(f.factId);
      const kendt = noter.find((n) => samme(n, o, f.faktatype));
      if (kendt) medFaktum(kendt, f.factId);
      else noter.push(o);
      continue;
    }
    const ens = linjer.find((l) => l.faktatype === f.faktatype && l.daempet && samme(l.daempet, o, f.faktatype));
    if (ens) {
      ens.kilder = unikkeEfterLabel([...ens.kilder, ...f.kilder]);
      ens.fakta.push(f);
      medFaktum(ens.daempet!, f.factId);
      ids.get(ens)!.push(f.factId);
      continue;
    }
    const l: Linje = { noegle: '', faktatype: f.faktatype, vaerdi: o.vaerdi, kilder: f.kilder, omstridt: false, andre: [],
      noter: [], egen: false, norm: null, kildeVaerdier: [f.kildeVaerdi], egneIder: [], egenIder: [], fakta: [f], optagneIder: [], noteIder: [], daempet: o };
    const efter = linjer.findIndex((m) => typeRank(m.faktatype) > typeRank(f.faktatype));
    linjer.splice(efter === -1 ? linjer.length : efter, 0, l);
    ids.set(l, [f.factId]);
  }
  for (const l of linjer) l.noegle = `${l.faktatype}:${ids.get(l)!.join('+')}`;
  return linjer;
}

// `factIds` = linjens egne fakta; dertil dem, `haegtRedaktionensPaa` har lagt til som kilde for linjens egen værdi.
const offentlig = ({ egen: _e, norm: _n, kildeVaerdier: _v, egneIder: _i, egenIder: _g, stedSomVaerdi: _s, kunSted: _k, fakta, optagneIder: _o, noteIder: _m, factIds, ...l }: Linje): UdgaveFaktaLinje =>
  ({ ...l, factIds: unikke([...fakta.map((f) => f.factId), ...(factIds ?? [])]) });

// #687 (V2): `sted` på en almindelig linje, efter noteløkken. Kandidater = linjens egne fakta plus de fakta, der giver ✓
// (`enigIder`). Markerede fakta (også fejl) er aldrig kandidat. Kun ét forskelligt stedId blandt kandidaterne med sted.
// #731 (D2.1): har den valgte udgaves egne fakta ét sted, er det linjens eget og vises uanset de andre udgaver (kun de ✓-fakta
// med samme stedId er med til detaljen, M1). To forskellige egne steder → intet sted. Returnerer linjens sted pr. linje.
// #731 (D2.1-2): `ks` = kun-sted-fakta (`udenforSammenligning`): den valgte udgaves egne giver linjen eget sted, når linjens
// fakta intet har, og andre udgavers udfylder et tomt sted. Begge dele kun, når typen har én linje, og kun hvis de er enige.
type LinjeSted = { sted: StedForFaktum; eget: boolean };
// Pkt. 9: kun fakta, der er udgavens egne, tæller; kun-sted-fakta bruges kun, når ingen af linjens umarkerede fakta har et sted;
// en anden udgaves udfylder kun, når den ingen værdi har af typen, eller dens værdi giver linjen ✓ (`andre(l)` afgør det).
type KunStedFakta = { egne: FaktumVisning[]; andre: (l: Linje) => FaktumVisning[] };
function medSted(input: UdgaveFaktaInput, linjer: Linje[], markeretIder: ReadonlySet<string>,
  enigIder: (l: Linje) => string[] = () => [], ks: KunStedFakta = { egne: [], andre: () => [] }): Map<Linje, LinjeSted> {
  const ud = new Map<Linje, LinjeSted>();
  const kort = input.stedForFakta;
  if (!kort) return ud;
  for (const l of linjer) {
    if (l.daempet || l.vaerdi === '' || l.stedSomVaerdi) continue;
    const ikkeMarkeret = (ider: string[]) => ider.filter((id) => !markeretIder.has(id));
    const enLinje = linjer.filter((m) => m.faktatype === l.faktatype && !m.daempet).length === 1;
    const ksTilladt = enLinje && ikkeMarkeret(l.egneIder).every((id) => !kort[id]);
    const ksIder = (fs: FaktumVisning[]) => (ksTilladt ? ikkeMarkeret(fs.filter((f) => f.faktatype === l.faktatype).map((f) => f.factId)) : []);
    let egne = ikkeMarkeret(l.egenIder);
    let egneSteder = new Set(egne.flatMap((id) => (kort[id] ? [kort[id].stedId] : [])));
    if (!egneSteder.size) {
      const eks = ksIder(ks.egne).filter((id) => kort[id]);
      const ksSteder = new Set(eks.map((id) => kort[id].stedId));
      if (ksSteder.size > 1) continue; // egne kun-sted-fakta er uenige: intet sted
      if (ksSteder.size === 1) { egne = [...egne, ...eks]; egneSteder = ksSteder; }
    }
    if (egneSteder.size > 1) continue;
    const eget = egneSteder.size === 1;
    const enige = ikkeMarkeret(enigIder(l));
    const ider = eget
      ? [...egne, ...enige.filter((id) => kort[id]?.stedId === [...egneSteder][0])]
      : [...ikkeMarkeret(l.egneIder), ...enige, ...ksIder(ks.andre(l))];
    const fs = entydigtSted(kort, ider);
    if (!fs) continue;
    ud.set(l, { sted: fs, eget });
    // ingen gentagelse: står navnet i værdien, udelades stedet; står kun detaljen, vises kun navnet
    if (staarCI(l.vaerdi, fs.navn)) continue;
    const detalje = fs.detalje && staarCI(l.vaerdi, fs.detalje) ? null : fs.detalje;
    l.sted = stedEtiket({ navn: fs.navn, detalje });
  }
  return ud;
}

// #731: stedets visning ved en andens værdi — null, når stedet allerede står i værdien (navnet i hele ord).
function stedVedVaerdi(vaerdi: string, sted: StedForFaktum | null): string | null {
  if (!sted || navnIndeholder(vaerdi, sted.navn)) return null;
  return stedEtiket({ navn: sted.navn, detalje: sted.detalje && staarCI(vaerdi, sted.detalje) ? null : sted.detalje });
}

// #731 (D2.3-4, 7): en `enig`-note bliver en `sted`-note, når den valgte udgaves eget sted modsiger stedet på de fakta i den
// anden udgave, der giver ✓ (kun dem; den anden udgaves øvrige fakta er ikke med). Er mindst ét af stederne foreneligt med
// linjens, eller står et af stednavnene i den ens værdi, forbliver den `enig`. Markerede fakta giver aldrig en stednote.
// Selvstændigt trin efter noteløkken; kun-sted-fakta behandles til sidst i `kunStedNoter`.
function stednoter(input: UdgaveFaktaInput, linjer: Linje[], linjeSted: ReadonlyMap<Linje, LinjeSted>,
  enigPrUdgave: ReadonlyMap<Linje, ReadonlyMap<string, string[]>>, markeretIder: ReadonlySet<string>,
  ksEgne: FaktumVisning[], ksAndre: FaktumVisning[]): void {
  const kort = input.stedForFakta;
  if (!kort) return;
  for (const l of linjer) {
    const eget = linjeSted.get(l);
    if (!eget?.eget || !l.egen) continue;
    l.noter = l.noter.map((n) => {
      if (n.art !== 'enig') return n;
      const ider = (enigPrUdgave.get(l)?.get(n.udgave.sourceId) ?? []).filter((id) => !markeretIder.has(id) && kort[id]);
      const andre = ider.map((id) => kort[id]);
      if (!andre.length || andre.some((x) => stederForenelige(eget.sted, x))) return n;
      if (navnIndeholder(l.vaerdi, eget.sted.navn) || andre.some((x) => navnIndeholder(l.vaerdi, x.navn))) return n;
      const steder = [...new Set(andre.map((x) => x.stedId))]
        .map((sid) => stedEtiket(entydigtSted(kort, ider.filter((id) => kort[id].stedId === sid))!));
      return { art: 'sted' as const, udgave: n.udgave, steder, sammeDato: indeholderDato(l.vaerdi) };
    });
  }
  kunStedNoter(input, linjer, linjeSted, markeretIder, ksEgne, ksAndre);
}

// Den valgte udgaves egne kun-sted-fakta af en type (steder), som tæller som forenelige i stednoterne (pkt. 9).
const egneKunSted = (kort: StedForFakta, ksEgne: FaktumVisning[], t: string, markeretIder: ReadonlySet<string>): StedForFaktum[] =>
  ksEgne.filter((f) => f.faktatype === t && kort[f.factId] && !markeretIder.has(f.factId)).map((f) => kort[f.factId]);

// #731 (D2.5): en anden udgaves kun-sted-faktum sammenlignes med alle den valgte udgaves linjer af typen med et eget sted
// (eller, for en linje der selv er et sted alene, dets sted). Er det foreneligt med mindst én, eller nævnes det i en linjes
// værdi, gives ingen note; ellers står noten (med `sammeDato: false`) kun på den første, sammen med en eksisterende stednote fra samme udgave.
function kunStedNoter(input: UdgaveFaktaInput, linjer: Linje[], linjeSted: ReadonlyMap<Linje, LinjeSted>,
  markeretIder: ReadonlySet<string>, ksEgne: FaktumVisning[], ksAndre: FaktumVisning[]): void {
  const kort = input.stedForFakta;
  if (!kort) return;
  for (const t of new Set(ksAndre.map((f) => f.faktatype))) {
    // kun den valgte udgaves egne linjer (pkt. 9), sammenlignet på deres egne fakta
    const egneLinjer = linjer.filter((l) => l.faktatype === t && !l.daempet && l.vaerdi !== '' && l.egen);
    const refs = egneLinjer.flatMap((l) => {
      const eget = linjeSted.get(l);
      const sted = eget?.eget ? eget.sted : l.kunSted ? entydigtSted(kort, l.egenIder.filter((id) => !markeretIder.has(id))) : null;
      return sted ? [{ l, sted }] : [];
    });
    if (!refs.length) continue;
    const forenelige = [...refs.map((r) => r.sted), ...egneKunSted(kort, ksEgne, t, markeretIder)];
    for (const u of new Set(ksAndre.filter((f) => f.faktatype === t).map((f) => f.udgave!))) {
      const ider = ksAndre.filter((f) => f.faktatype === t && f.udgave === u && kort[f.factId] && !markeretIder.has(f.factId)).map((f) => f.factId);
      const modsigende = ider.filter((id) => !forenelige.some((x) => stederForenelige(x, kort[id]))
        && !egneLinjer.some((l) => navnIndeholder(l.vaerdi, kort[id].navn)));
      const steder = [...new Set(modsigende.map((id) => kort[id].stedId))]
        .map((sid) => stedEtiket(entydigtSted(kort, modsigende.filter((id) => kort[id].stedId === sid))!));
      if (!steder.length) continue;
      const maal = refs.find((r) => r.l.noter.some((n) => n.art === 'sted' && n.udgave.sourceId === u)) ?? refs[0];
      const i = maal.l.noter.findIndex((n) => n.art === 'sted' && n.udgave.sourceId === u);
      const eksisterende = i >= 0 ? maal.l.noter[i] : null;
      if (eksisterende?.art === 'sted') maal.l.noter[i] = { ...eksisterende, steder: [...new Set([...eksisterende.steder, ...steder])], sammeDato: false };
      else maal.l.noter.push({ art: 'sted', udgave: input.udgaver.find((x) => x.sourceId === u)!, steder, sammeDato: false });
    }
  }
}

// En anden udgaves viste værdier af én type. `sikker` = viste værdi af et faktum med udgaveegen påstand;
// usikker = udsagn fra et omstridt faktum uden valg (tæller som »skriver«, aldrig som ✓).
// `faktum` og `assertionId` (det viste udsagn) følger med til redaktionens rettemål (#552).
export type Pulje = (Udsagn & { sikker: boolean; factId: string; faktum: FaktumVisning })[];

function puljer(fs: FaktumVisning[], udgaveId: string): Map<string, Pulje> {
  const ud = new Map<string, Pulje>();
  for (const f of fs) {
    if (f.udgave !== udgaveId || f.art === 'som-i-dag') continue; // redaktørfakta indgår ikke i noter (§5.2)
    if (f.udenforSammenligning) continue; // #731: et sted alene sammenlignes aldrig som tekst
    // #541 rest: en markeret posts dæmpede note giver hverken ✓, »skriver« eller »Kun i …« — undtagen en omtales navnenote
    if (f.markeret && !f.iSammenligning) continue;
    const p = ud.get(f.faktatype) ?? [];
    if (f.art === 'egen') p.push({ vaerdi: f.vaerdi, kildeVaerdi: f.kildeVaerdi, sikker: true, factId: f.factId, faktum: f, assertionId: f.vistAssertionId! });
    else for (const v of f.usikre) p.push({ ...v, sikker: false, factId: f.factId, faktum: f });
    ud.set(f.faktatype, p);
  }
  return ud;
}

export function udgaverMedFakta(input: UdgaveFaktaInput): string[] {
  const { fs } = fakta(input, false);
  return sorterUdgaver(input.udgaver).map((u) => u.sourceId).filter((id) => fs.some((f) => f.udgave === id));
}

// #687: udgaver, hvis eneste fakta er stedet som værdi (V3). De har en chip, men må ikke ændre standardudgaven
// (`byggUdgaveVaelger`'s fjerde parameter), som før V3.
export function udgaverKunMedStedfakta(input: UdgaveFaktaInput): string[] {
  const { fs } = fakta(input, false);
  return udgaverMedFakta(input).filter((id) => fs.filter((f) => f.udgave === id).every((f) => f.stedSomVaerdi));
}

// Læserens linjer med alt det interne (id'er og fakta bag). Den ene krop bag både læserens visning (`byggUdgaveFakta`) og
// redaktionens (`byggRedaktionsLinjer`, #552), så de to aldrig kan vise hver sit.
export type KunIPost = Dobbeltform & { sted: string | null; medlemmer: Pulje };
// En anden udgaves værdier bag en note på linjen: `enig` (✓, eller stednoten ved samme værdi) eller `skriver`.
export type AndenUdgave = { udgave: Udgave; rolle: 'enig' | 'skriver'; medlemmer: Pulje };
export type Opbygning = {
  linjer: Linje[];
  kunI: { udgave: Udgave; faktatype: string; poster: KunIPost[] }[];
  andre: ReadonlyMap<Linje, AndenUdgave[]>;
  linjeSted: ReadonlyMap<Linje, LinjeSted>;
  skjulte: FaktumVisning[]; // andre udgavers fakta uden bogens egne ord (redaktørfakta): læseren ser dem først i den udgave
  kunSted: FaktumVisning[]; // udgavernes egne fakta, der kun har et sted, mens typen har en værdi andetsteds (#731)
  foldet: ReadonlyMap<string, string>; // foldet faktum → det faktum, der dækkede det (#552)
  markeretIder: ReadonlySet<string>;
};

export function byggOp(input: UdgaveFaktaInput, valgt: string | null): Opbygning {
  if (valgt == null) {
    const alle = linjerFor(fakta(input, true).fs);
    const steder = medSted(input, alle, new Set());
    for (const l of alle) l.noter = [];
    return { linjer: alle, kunI: [], andre: new Map(), linjeSted: steder, skjulte: [], kunSted: [], foldet: new Map(), markeretIder: new Set() };
  }
  const { fs, foldet } = fakta(input, false);
  // den valgte udgaves rækker + rækker uden entydig udgave (vises i alle, men sammenlignes aldrig)
  // #731 (D2.5): et sted alene (`udenforSammenligning`) bliver kun en linje, når den valgte udgave og rækker uden udgave ingen værdi har af typen
  const iVisning = fs.filter((f) => f.udgave === valgt || f.udgave == null);
  const medVaerdi = new Set(iVisning.filter((f) => !f.udenforSammenligning).map((f) => f.faktatype));
  const linjer = linjerFor(iVisning.filter((f) => !(f.udenforSammenligning && medVaerdi.has(f.faktatype))));
  const slukket = input.slukketEnighed ?? new Set<string>();
  const kunI: Opbygning['kunI'] = [];
  const andre = new Map<Linje, AndenUdgave[]>();
  const laegAnden = (l: Linje, a: AndenUdgave) => { andre.set(l, [...(andre.get(l) ?? []), a]); };
  const enigPrUdgave = new Map<Linje, Map<string, string[]>>(); // #687/#731: fakta i andre udgaver, der giver linjen et ✓, pr. udgave
  const enigIder = (l: Linje): string[] => [...(enigPrUdgave.get(l)?.values() ?? [])].flat(); // samme, samlet over udgaver
  const markeretIder = new Set(fs.filter((f) => f.markeret).map((f) => f.factId));
  const kort = input.stedForFakta;
  // #731 (D2.6): den anden udgaves sted ved en værdi — kun for sikre værdier med ét entydigt sted, uden markerede fakta
  const stedForVaerdi = (t: string, p: Pulje, v: Gruppe): StedForFaktum | null => {
    const gruppe = p.filter((x) => gruppeEns(t, v, x));
    if (!kort || !gruppe.length || !gruppe.every((x) => x.sikker)) return null;
    return entydigtSted(kort, gruppe.map((x) => x.factId).filter((id) => !markeretIder.has(id)));
  };
  const ksFakta = fs.filter((f) => f.udenforSammenligning && !f.markeret);
  // pkt. 9: kun en udgaves egne kun-sted-fakta tæller; en anden udgaves udfylder kun, når den ingen værdi har af typen eller giver ✓
  const egneKs = ksFakta.filter((f) => f.art === 'egen' && f.udgave != null);
  const ksEgne = egneKs.filter((f) => f.udgave === valgt);
  const ksAndre = egneKs.filter((f) => f.udgave !== valgt);
  const harVaerdi = (u: string, t: string) => fs.some((f) => f.udgave === u && f.faktatype === t && !f.udenforSammenligning && f.art !== 'som-i-dag' && !f.markeret);
  const ks: KunStedFakta = {
    egne: ksEgne,
    andre: (l) => ksAndre.filter((f) => f.faktatype === l.faktatype && (!harVaerdi(f.udgave!, f.faktatype) || enigPrUdgave.get(l)?.has(f.udgave!))),
  };
  // N5: højst én »Kun i …«-post pr. udgave og faktatype; hver værdi bærer sit sted, så steder[i] hører til vaerdier[i]
  const laegKunI = (udgave: Udgave, faktatype: string, vaerdier: (Dobbeltform & { medlemmer: Pulje })[], steder?: (string | null)[]) => {
    const nye = vaerdier.map((v, j): KunIPost => ({ vaerdi: v.vaerdi, kildeVaerdi: v.kildeVaerdi, sted: steder?.[j] ?? null, medlemmer: v.medlemmer }));
    const gl = kunI.find((k) => k.udgave.sourceId === udgave.sourceId && k.faktatype === faktatype);
    if (!gl) { kunI.push({ udgave, faktatype, poster: nye }); return; }
    const gamle = [...gl.poster];
    for (const x of nye) {
      const ens = gamle.find((v) => ensFakta(faktatype, v, x));
      if (ens) ens.medlemmer = [...ens.medlemmer, ...x.medlemmer];
      else gl.poster.push(x);
    }
  };
  const skriverNoter: { l: Linje; note: Extract<UdgaveNote, { art: 'skriver' }>; kandidater: (StedForFaktum | null)[] }[] = [];

  for (const anden of sorterUdgaver(input.udgaver)) {
    if (anden.sourceId === valgt) continue;
    const pulje = puljer(fs, anden.sourceId);
    const typer = [...pulje.keys()].map((t, i) => ({ t, i }))
      .sort((a, b) => typeRank(a.t) - typeRank(b.t) || a.i - b.i).map((x) => x.t);
    for (const t of typer) {
      const egne = linjer.filter((l) => l.egen && l.faktatype === t);
      // #731 (pkt. 8): begge udgaver har kun et sted, kæden er ukendt, stedene er forskellige og navnene uforenelige → hverken ✓
      // eller »skriver«; den andens sted står under »Kun i …«
      // Ukendt mod mindst én af den valgtes linjer, og ingen af dem har samme sted eller et navn, der rummer det andet (N2).
      const linjeSted2 = (l: Linje) => (kort && l.stedSomVaerdi && !l.kunSted ? entydigtSted(kort, l.egneIder) ?? l.egneIder.map((id) => kort[id]).find(Boolean) ?? null : null);
      const ukendt = (x: { factId: string }) => {
        const b = kort?.[x.factId];
        const a = egne.flatMap((l) => { const sted = linjeSted2(l); return sted ? [sted] : []; });
        if (!b || !a.length) return false;
        const samme = a.some((y) => y.stedId === b.stedId || navnIndeholder(y.navn, b.navn) || navnIndeholder(b.navn, y.navn));
        return !samme && a.some((y) => !!(y.kaedeUkendt || b.kaedeUkendt));
      };
      const alleP = pulje.get(t)!;
      const pUkendt = alleP.filter((x) => ukendt(x));
      const p = alleP.filter((x) => !pUkendt.includes(x));
      if (pUkendt.length) laegKunI(anden, t, distinkte(t, pUkendt));
      if (!p.length) continue;
      const alle = distinkte(t, p);
      // En uopløst relativ dato giver aldrig ✓ — hverken som linjen eller som den anden udgaves værdi (§5.4a).
      // #731 (D2.5): begge udgaver har kun et sted → forenelige steder er ikke en uenighed (Nordby mod Nordby Slot)
      const stedLigner = (l: Linje, x: { factId: string }): boolean | null => {
        const a = linjeSted2(l);
        const b = kort?.[x.factId];
        return a && b ? stederForenelige(a, b) : null;
      };
      const ens = (l: Linje, x: Pulje[number]) => x.sikker
        && !uopløstRelativ(t, l.vaerdi) && !uopløstRelativ(t, x.vaerdi) && (stedLigner(l, x) ?? gruppeEns(t, l, x));
      const giverEnig = (l: Linje, enige: Pulje) => {
        const ider = enige.map((x) => x.factId);
        laegAnden(l, { udgave: anden, rolle: 'enig', medlemmer: enige });
        const pr = enigPrUdgave.get(l) ?? enigPrUdgave.set(l, new Map()).get(l)!;
        pr.set(anden.sourceId, [...(pr.get(anden.sourceId) ?? []), ...ider]);
      };
      const skriver = (l: Linje, vaerdier = alle) => {
        const note = { art: 'skriver' as const, udgave: anden, vaerdier: vaerdier.map((v) => v.vaerdi) };
        l.noter.push(note);
        laegAnden(l, { udgave: anden, rolle: 'skriver', medlemmer: vaerdier.flatMap((v) => v.medlemmer) });
        skriverNoter.push({ l, note, kandidater: vaerdier.map((v) => stedForVaerdi(t, p, v)) });
      };
      // #731 (D2.5): linjen er et sted alene, den anden udgave har en værdi. Modsiger dens sted alle linjernes steder, er det
      // »skriver« (kun på første linje, datoen står én gang); ellers (forenelig, ukendt sted) tilføjer den blot noget → »Kun i …«.
      const ksLinjer = egne.filter((l) => l.kunSted);
      if (ksLinjer.length) {
        const lSteder = ksLinjer.map((l) => entydigtSted(kort!, l.egenIder.filter((id) => !markeretIder.has(id))));
        const modsiger = (v: (typeof alle)[number]) => {
          const k = stedForVaerdi(t, p, v);
          return !!k && lSteder.every((x) => !!x && !stederForenelige(x, k));
        };
        const mod = alle.filter(modsiger), ovrige = alle.filter((v) => !modsiger(v));
        if (mod.length) skriver(ksLinjer[0], mod);
        if (ovrige.length) {
          laegKunI(anden, t, ovrige, ovrige.map((v) => stedVedVaerdi(v.vaerdi, stedForVaerdi(t, p, v))));
        }
        continue;
      }
      for (const l of egne) {
        if (slukket.has(t)) skriver(l);
        else if (ENKELTVAERDI_TYPER.has(t)) {
          if (p.every((x) => ens(l, x))) {
            l.noter.push({ art: 'enig', udgave: anden });
            giverEnig(l, p);
          } else skriver(l);
        } else if (p.some((x) => ens(l, x))) {
          l.noter.push({ art: 'enig', udgave: anden });
          giverEnig(l, p.filter((x) => ens(l, x)));
        }
      }
      // Dækket af noterne: enkeltværdi og slukket dækker alt, når der er en egen linje; flerværdi kun de parrede.
      const udaekket = !egne.length ? alle
        : slukket.has(t) || ENKELTVAERDI_TYPER.has(t) ? []
          : distinkte(t, p.filter((x) => !egne.some((l) => ens(l, x))));
      if (udaekket.length) {
        // #731 (D2.6): i »Kun i …« vises stedet altid (ellers mistede bisættelse o.a. flerværdityper det)
        laegKunI(anden, t, udaekket, udaekket.map((v) => stedVedVaerdi(v.vaerdi, stedForVaerdi(t, p, v))));
      }
    }
  }
  const linjeSted = medSted(input, linjer, markeretIder, enigIder, ks);
  stednoter(input, linjer, linjeSted, enigPrUdgave, markeretIder, ksEgne, ksAndre);
  // #731 (D2.6): en »skriver«-note viser den andens sted, når det modsiger linjens sted eller linjen intet sted har
  for (const { l, note, kandidater } of skriverNoter) {
    const linjens = linjeSted.get(l)?.sted ?? null;
    const steder = note.vaerdier.map((v, i) => {
      const k = kandidater[i];
      return k && !(linjens && stederForenelige(linjens, k)) ? stedVedVaerdi(v, k) : null;
    });
    if (steder.some((x) => x != null)) note.steder = steder;
  }
  // etiketten »navn (detalje)« → stedets rigtige navn fra stedkortet (længste match; et navn kan selv have en parentes)
  const stedNavn = (etiket: string): string => Object.values(kort ?? {}).map((s) => s.navn)
    .filter((n) => etiket === n || etiket.startsWith(`${n} (`)).sort((a, b) => b.length - a.length)[0];
  // pkt. 9: viser udgavens »skriver« på linjen allerede et sted, gentages det ikke i en stednote
  for (const l of linjer) {
    l.noter = l.noter.flatMap((n): UdgaveNote[] => {
      if (n.art !== 'sted') return [n];
      const skriverne = l.noter.flatMap((m) => (m.art === 'skriver' && m.udgave.sourceId === n.udgave.sourceId ? [m] : []));
      // samme sted = samme navn, uanset detalje (kun den ene række kan have en)
      const vist = new Set(skriverne.flatMap((m) => (m.steder ?? []).flatMap((x) => (x ? [stedNavn(x)] : []))));
      // N3: står stedets navn i en værdi på samme udgaves »skriver«-note, gentages det heller ikke
      const steder = n.steder.filter((x) => !vist.has(stedNavn(x)) && !skriverne.some((m) => m.vaerdier.some((v) => navnIndeholder(v, stedNavn(x)))));
      return steder.length ? [{ ...n, steder }] : [];
    });
  }
  const skjulte = fs.filter((f) => f.udgave != null && f.udgave !== valgt && f.art === 'som-i-dag');
  return { linjer, kunI, andre, linjeSted, skjulte, kunSted: egneKs, foldet, markeretIder };
}

// Fakta, der kun kan have én værdi pr. person: oplysningen hører til typen, også når den er gemt på et andet faktum.
const EN_BEGIVENHED: ReadonlySet<string> = new Set([...DATOTYPER, 'bisættelse']);

// Påstandens id stigende; en endnu ikke gemt påstand (id'et er ikke et tal) er den nyeste.
const efterPaastand = (a: FaktumVisning, b: FaktumVisning): number => {
  const [x, y] = [a, b].map((f) => { const n = Number(f.valgtAssertionId); return Number.isNaN(n) ? Infinity : n; });
  return x === y ? 0 : x - y;
};

// #552 (spec 2026-12-23 §6.1): redaktionens oplysninger hægtes på læserens færdige linjer. De gælder personen, så alle rækkers er
// med, uanset udgaven. Bogens ord, noter og »Kun i …« ændres ikke. Oplysningerne tages fra de rå fakta, før relative datoer
// opløses og omtaler foldes, så ingen af de to trin kan ændre eller sluge dem.
type KunIOpbygget = Opbygning['kunI'][number];
function haegtRedaktionensPaa(input: UdgaveFaktaInput, valgt: string | null, op: Opbygning)
  : { linjer: Linje[]; kunI: ReadonlyMap<KunIOpbygget, RedaktionensOplysning[]>; vist: ReadonlyMap<string, string> } {
  const kunI = new Map<KunIOpbygget, RedaktionensOplysning[]>();
  const vist = new Map<string, string>(); // redaktionens faktum → værdien, som læseren ser den; alle får en plads nedenfor
  // de to slags i `erRedaktionens`; uden dem er der intet at hægte på (de fleste personer)
  if (!input.egneUdenKilde?.size && !input.rows.some((r) => r.udgavens_ord === false)) return { linjer: op.linjer, kunI, vist };
  const raa = new Map(faktaRaa(input, valgt == null, raaVaerdi).map((f) => [f.factId, f]));
  const oplysninger = [...raa.values()].filter((f) => f.redaktionen).sort(efterPaastand);
  if (!oplysninger.length) return { linjer: op.linjer, kunI, vist };

  const har = (l: Linje, factId: string) => l.fakta.some((f) => f.factId === factId);
  // viser faktummet selv oplysningen (og ikke bogens ord)?
  const viserDen = (f: FaktumVisning) => f.redaktionen != null && f.vistAssertionId === f.valgtAssertionId;
  for (const l of op.linjer) {
    const egne = l.fakta.map((f) => raa.get(f.factId)!);
    // en optaget markeret post har samme værdi i bogen, så linjen er også bogens
    if (l.optagneIder.length || !egne.every(viserDen)) continue;
    // som den er skrevet; en relativ dato vises kun, når ingen af linjens fakta har den hele
    l.vaerdi = (egne.find((f) => !uopløstRelativ(f.faktatype, f.vaerdi)) ?? egne[0]).vaerdi;
    l.erRedaktionens = unikkeKilder(oplysninger.filter((f) => har(l, f.factId)).flatMap((f) => f.redaktionen!.kilder));
  }

  const ens = (f: FaktumVisning, vaerdi: string) => faktaVaerdierEns(f.faktatype, vaerdi, f.valgtForm!.vaerdi);
  const flet = (kilder: RedaktionensKilde[], f: FaktumVisning) => unikkeKilder([...kilder, ...f.redaktionen!.kilder]);
  const laegTil = (liste: RedaktionensOplysning[], f: FaktumVisning, ved?: string) => {
    const kendt = liste.find((x) => x.ved === ved && ens(f, x.vaerdi));
    vist.set(f.factId, kendt?.vaerdi ?? f.valgtForm!.vaerdi);
    if (kendt) { kendt.kilder = flet(kendt.kilder, f); medFaktum(kendt, f.factId); }
    else liste.push({ vaerdi: f.valgtForm!.vaerdi, kilder: f.redaktionen!.kilder, factIds: [f.factId], ...(ved != null ? { ved } : {}) });
  };
  const giver = (rolle: AndenUdgave['rolle'], factId: string) => op.linjer.find((l) =>
    op.andre.get(l)?.some((a) => a.rolle === rolle && a.medlemmer.some((x) => x.factId === factId)));

  // Værter søges kun blandt de færdige linjer og »Kun i …«; oplysninger uden vært får deres egen linje bagefter.
  const udenVaert: FaktumVisning[] = [];
  for (const f of oplysninger) {
    // et foldet faktum har samme vært som det, der dækkede det
    const vedFaktum = op.foldet.get(f.factId) ?? f.factId;
    const egen = op.linjer.find((l) => har(l, vedFaktum) || l.optagneIder.includes(vedFaktum));
    if (egen && viserDen(f)) { // linjen er selv oplysningen
      vist.set(f.factId, egen.vaerdi);
      continue;
    }
    // faktummets egen tekst i bogen er den samme; linjens og postens værdi kan være opløst
    const somBogen = ens(f, f.vaerdi);
    // »enig« går forud for »skriver«: dér viser linjen faktummets egen værdi
    const enig = giver('enig', vedFaktum);
    const afTypen = EN_BEGIVENHED.has(f.faktatype) ? op.linjer.filter((l) => l.faktatype === f.faktatype && !l.daempet) : [];
    const post = op.kunI.flatMap((k) => k.poster.map((p) => ({ k, p }))).find(({ p }) => p.medlemmer.some((x) => x.factId === vedFaktum));
    // bogens ord går forud: en linje, der selv er redaktionens, er kun vært, når bogen intet har
    const vaert = egen ?? op.linjer.find((l) => l.noteIder.includes(vedFaktum)) ?? enig ?? giver('skriver', vedFaktum)
      ?? afTypen.find((l) => !l.erRedaktionens) ?? (post ? undefined : afTypen[0]);
    if (vaert) {
      vist.set(f.factId, vaert.vaerdi); // laegTil retter den, når oplysningen får sin egen linje under værten
      if (somBogen && (vaert === egen || vaert === enig)) continue;
      if (!ens(f, vaert.vaerdi)) laegTil(vaert.redaktionens ??= [], f);
      else if (vaert.erRedaktionens) { vaert.erRedaktionens = flet(vaert.erRedaktionens, f); medFaktum(vaert, f.factId); }
    } else if (post) {
      const { k, p } = post;
      vist.set(f.factId, p.vaerdi);
      if (somBogen || ens(f, p.vaerdi)) continue;
      laegTil(kunI.get(k) ?? kunI.set(k, []).get(k)!, f, k.poster.length > 1 ? p.vaerdi : undefined);
    } else udenVaert.push(f);
  }

  const linjer = [...op.linjer];
  for (const f of udenVaert) {
    const t = f.faktatype;
    const afTypen = linjer.filter((l) => l.faktatype === t && !l.daempet);
    // vises værdien allerede som redaktionens, samles kilderne dér; er den bogens, er der intet at tilføje
    const selv = afTypen.find((l) => l.erRedaktionens && ens(f, l.vaerdi));
    if (selv) {
      vist.set(f.factId, selv.vaerdi);
      selv.erRedaktionens = flet(selv.erRedaktionens!, f);
      medFaktum(selv, f.factId);
      continue;
    }
    const under = [...linjer.filter((l) => l.faktatype === t).map((l) => l.redaktionens),
      ...op.kunI.filter((k) => k.faktatype === t).map((k) => kunI.get(k))].flatMap((x) => x ?? []).find((x) => ens(f, x.vaerdi));
    if (under) {
      vist.set(f.factId, under.vaerdi);
      under.kilder = flet(under.kilder, f);
      medFaktum(under, f.factId);
      continue;
    }
    const bogens = afTypen.find((l) => ens(f, l.vaerdi));
    vist.set(f.factId, bogens?.vaerdi ?? f.valgtForm!.vaerdi);
    if (bogens) continue;
    const [ny] = linjerFor([{ ...f, ...f.valgtForm!, kilder: f.redaktionen!.faktaKilder, andre: viserDen(f) ? f.andre : [] }]);
    medSted(input, [ny], op.markeretIder);
    ny.erRedaktionens = f.redaktionen!.kilder;
    const efter = linjer.findIndex((l) => typeRank(l.faktatype) > typeRank(t));
    linjer.splice(efter === -1 ? linjer.length : efter, 0, ny);
  }
  return { linjer, kunI, vist };
}

/** Redaktionens oplysninger på læserens side i udgaven: faktum → værdien, læseren ser. Navne og oplysninger, hvis kilde ikke
 *  kendes, er ikke med. Regnes af det samme trin som siden (`byggUdgaveFakta`). */
export const redaktionensPaaSiden = (input: UdgaveFaktaInput, valgt: string | null): ReadonlyMap<string, string> =>
  haegtRedaktionensPaa(input, valgt, byggOp(input, valgt)).vist;

export function byggUdgaveFakta(input: UdgaveFaktaInput, valgt: string | null): UdgaveFaktaVisning {
  const op = byggOp(input, valgt);
  const { linjer, kunI } = haegtRedaktionensPaa(input, valgt, op);
  return {
    linjer: linjer.map(offentlig),
    kunI: op.kunI.map((k): KunIUdgave => {
      const redaktionens = kunI.get(k);
      return {
        udgave: k.udgave, faktatype: k.faktatype, vaerdier: k.poster.map((x) => x.vaerdi),
        ...(k.poster.some((x) => x.sted != null) ? { steder: k.poster.map((x) => x.sted) } : {}),
        ...(redaktionens ? { redaktionens } : {}),
        factIds: unikke(k.poster.flatMap((x) => x.medlemmer.map((m) => m.factId))),
      };
    }),
  };
}

// Til målingen (tools/maal-6e1; bevidst ikke eksporteret fra index.ts): hvert vist faktum, hvis viste værdi før
// opløsningen er en relativ dato, med personrækkens udgave, om core opløste det, referencen (kun dåb/begravelse), og
// om det kun er reglen »ikke før referencen«, der hindrer opløsningen.
export type RelativDatoStatus = {
  factId: string; faktatype: string; udgave: string | null; oploest: boolean; reference: string | null;
  foerReference: boolean;
  referenceFlertydig: boolean; // rækken har flere forskellige eller omstridte fødsler/døde (reference null)
  kaedebrud: boolean; // et relativt datofelt står ved siden af en tekst med dato (final review C3)
  bogensTekst: string; // den viste værdi før opløsningen (kun til målingens kontrolark; skrives aldrig ud på stdout)
  vist: string; // den viste værdi efter opløsningen
};
export function relativeDatoer(input: UdgaveFaktaInput): RelativDatoStatus[] {
  const raa = faktaRaa(input, false, raaVaerdi);
  const ref = referencer(raa);
  const kaedebrud = new Set<string>();
  const opl = faktaRaa(input, false, oploser(ref, { ikkeFoerReference: true }, kaedebrud));
  const uden = faktaRaa(input, false, oploser(ref, {}));
  return raa.flatMap((f, i) => {
    if (f.vaerdi === '' || !erRelativDato(f.vaerdi)) return [];
    const refType = RELATIV_REFERENCE[f.faktatype];
    const k = `${f.personId}\u0000${refType}`;
    return [{
      factId: f.factId, faktatype: f.faktatype, udgave: f.udgave, bogensTekst: f.vaerdi, vist: opl[i].vaerdi,
      oploest: !erRelativDato(opl[i].vaerdi),
      reference: refType ? ref.get(k)?.vaerdi ?? null : null,
      foerReference: erRelativDato(opl[i].vaerdi) && !erRelativDato(uden[i].vaerdi),
      referenceFlertydig: !!refType && ref.has(k) && ref.get(k) === null,
      kaedebrud: !!refType && kaedebrud.has(f.factId),
    }];
  });
}
