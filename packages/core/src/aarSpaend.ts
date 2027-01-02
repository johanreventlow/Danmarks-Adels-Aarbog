import { aarSpaend, FORBEHOLD } from './fields';
import { erRelativDato, oploesRelativDato } from './relativeDates';
import { visDato } from './visDato';
import type { AarSpaend, AppPerson, GeoDato, GeoEjerskab, GeoKind } from './types';

function isoAar(dato: string | null): number | null {
  const aar = dato?.match(/^(\d{3,})-\d{2}-\d{2}$/)?.[1];
  return aar == null ? null : Number(aar);
}

function harForbehold(tekst: string | null | undefined): boolean {
  return tekst != null && (tekst.includes('?') || tekst.match(FORBEHOLD) != null);
}

// De grænser, bogens tekst kan bevise (#820, R38-10): [tidligst, senest], null = ukendt. Bruges til at afgøre, om et bånd
// mellem forælder og barn er umuligt, så et forbehold aldrig må læses som et præcist år. Ordet læses pr. årstal: ordet foran
// det mindste år styrer »tidligst«, ordet foran det største »senest«. Et ord, listen ikke kender, giver ukendt. »ca.« får ingen
// fast bredde; bogen siger ikke, hvor bredt det er. Kortets periodefilter (begivenhedsSpaend) har sin egen læsning.
const NEUTRALT_ORD = /^(?:\d{1,2}[.?]*(?:[-/]\d{1,2}\.?)?|(?:jan|feb|mar|marts|apr|maj|may|jun|jul|aug|sep|okt|oct|nov|dec)[a-z]*\.?|den|d\.|i|på|af|og|eller|mellem|ml\.|m\.|t|født|død|døbt|faldt|dræbt|myrdet|henrettet|bisat|begravet|slutningen|begyndelsen|samme|maaned|måned|[-–—])$/;
const har = (ord: string[], ...soegte: string[]) => soegte.some((o) => ord.includes(o));

function beviser(foran: string, slags: 'foedt' | 'doed'): { nedre: boolean; oevre: boolean } {
  const raa = foran.replace(/[*†+()[\],;:]/g, ' ').split(/\s+/).filter(Boolean);
  const ord = raa.map((o) => o.replace(/\.$/, ''));
  if (har(ord, 'ikke')) return { nedre: false, oevre: false };
  if (har(ord, 'levede', 'levende', 'nævnt', 'nævnes', 'live')) return { nedre: slags === 'doed', oevre: slags === 'foedt' }; // før »var«: »var i live 1480«
  if (har(ord, 'var')) return { nedre: false, oevre: true }; // »var † 1616«, »var død Aaret efter (1364)«
  if (har(ord, 'efter', 'eft', 'aft', 'tidligst')) return { nedre: true, oevre: false };
  if (har(ord, 'før', 'bef', 'senest', 'inden')) return { nedre: false, oevre: true };
  const sikkert = raa.every((o) => NEUTRALT_ORD.test(o));
  return { nedre: sikkert, oevre: sikkert };
}

export function sikreGraenser(tekst: string | null | undefined, spaend: [number, number] | null | undefined, slags: 'foedt' | 'doed'): [number | null, number | null] {
  if (!spaend) return [null, null];
  const t = (tekst ?? '').toLowerCase();
  if (/\d\(\d\?\)/.test(t)) return [null, null]; // »147(5?)«
  let ordForan = '';
  const fund = [...t.matchAll(/\d{3,4}/g)].map((m, i, alle) => {
    const slut = m.index + m[0].length;
    const aar = Number(m[0]);
    const efter = t.slice(slut);
    // »1700/01«: det andet år er skrevet med to cifre og når til 1701.
    const kort = /^\s*[-–—/]\s*(\d{2})(?![-\d])/.exec(efter);
    const til = kort ? Math.floor(aar / 100) * 100 + Number(kort[1]) : aar;
    const tvivl = /^(?:\s*\(?\s*(?:\?|ca\b|omkr|o\.)|\s*eller (?:senere|tidligere|før|efter)|['’]?erne|\s*-?\s*tallet)/.test(efter);
    const foran = t.slice(i ? alle[i - 1].index + alle[i - 1][0].length : 0, m.index).replace(/^\/|\/$/g, ' ');
    // »ca. 1475/1480«, »1475 eller 1480«: står der kun et bindeled mellem årene, gælder ordet foran det første også det næste.
    if (!i || !/^[\s,/–—-]*(?:og|eller)?\s*$/.test(foran)) ordForan = foran;
    const b = beviser(ordForan, slags);
    return { aar, til: Math.max(aar, til), nedre: b.nedre && !tvivl, oevre: b.oevre && !tvivl };
  });
  if (!fund.length) return spaend; // ingen tekst, eller et relativt »s.å.«, som spændet allerede har opløst
  const foerst = fund.reduce((a, b) => (b.aar < a.aar ? b : a));
  const sidst = fund.reduce((a, b) => (b.til > a.til ? b : a));
  return [foerst.nedre ? foerst.aar : null, sidst.oevre ? sidst.til : null];
}

export function begivenhedsSpaend(kind: GeoKind, dato: GeoDato | undefined, person: AppPerson | undefined): AarSpaend | null {
  if (kind === 'fødsel' || kind === 'død') {
    const spaend = kind === 'fødsel' ? person?.foedtSpaend : person?.doedSpaend;
    if (!spaend) return null;
    const [fra, til] = spaend;
    const tekst = kind === 'fødsel' ? person?.foedtTekst : person?.doedTekst;
    return { fra, til, omtrentlig: fra !== til || harForbehold(tekst), relationId: null };
  }
  if (kind === 'estate' || !dato) return null;

  let fra = isoAar(dato.date_min);
  let til = isoAar(dato.date_max);
  if (fra == null && til == null) {
    if (kind === 'vielse' || !dato.date_raw || !erRelativDato(dato.date_raw)) return null;
    const reference = kind === 'dåb' ? person?.foedtTekst : person?.doedTekst;
    // Referencen skrives som på personsiden, så begge steder kan læse »1720 (14. jan.)«.
    const spaend = aarSpaend(oploesRelativDato(dato.date_raw, reference ? visDato(reference) : null, { ikkeFoerReference: true }));
    if (!spaend) return null;
    [fra, til] = spaend;
  }

  const omtrentlig = fra !== til || dato.omstridt || dato.date_qualifier === 'about'
    || dato.date_certainty === 'uncertain' || dato.date_certainty === 'ambiguous'
    || harForbehold(dato.date_raw);
  return { fra, til, omtrentlig, relationId: null };
}

export function ejerskabsSpaend(e: GeoEjerskab, ejer: AppPerson): AarSpaend | null {
  // Startens tidligste og slutningens seneste år. En ukendt start er ejerens fødselsår, en ukendt slutning ejerens
  // dødsår (designet, regel D; også »-1490-†«). Kun når den livsdato mangler, bruges den anden grænse (»senest 1490«),
  // så spændet ikke bliver helt åbent i den ende. Begge veje gør spændet omtrentligt.
  const periode = e.ejerperiode_type != null;
  const startMin = periode ? isoAar(e.ejerperiode_start_min) : null;
  const slutMax = periode ? isoAar(e.ejerperiode_end_max) : null;
  const fra = startMin ?? ejer.foedtSpaend?.[0] ?? (periode ? isoAar(e.ejerperiode_start_max) : null);
  const til = slutMax ?? ejer.doedSpaend?.[1] ?? (periode ? isoAar(e.ejerperiode_end_min) : null);
  if (fra == null && til == null) return null;
  return { fra, til, omtrentlig: startMin == null || slutMax == null, relationId: e.relationId };
}

type Id = string | number;

export function datoRaekkerTilGeoDatoer(
  facts: { id: Id }[],
  konkl: { target_id: Id; valgt_assertion_id: Id | null; status: string | null }[],
  assertions: ({ id: Id } & Omit<GeoDato, 'omstridt'>)[],
): Record<string, GeoDato> {
  const factIds = new Set(facts.map((f) => String(f.id)));
  const datoByAssertionId = new Map(assertions.map(({ id, ...dato }) => [String(id), dato]));
  const datoByFactId = new Map<string, GeoDato>();
  for (const { target_id, valgt_assertion_id, status } of konkl) {
    const factId = String(target_id);
    if (!factIds.has(factId) || valgt_assertion_id == null || (status !== 'afklaret' && status !== 'omstridt')) continue;
    const dato = datoByAssertionId.get(String(valgt_assertion_id));
    if (dato) datoByFactId.set(factId, { ...dato, omstridt: status === 'omstridt' });
  }
  return Object.fromEntries(datoByFactId);
}

/** Hvor meget der er fra hvert årti: [1590, 3] er tre spænd, der rører 1590'erne. Årtier uden noget er med, så en tidslinje får dem som huller. */
export function aartierFordeling(spaend: readonly Pick<AarSpaend, 'fra' | 'til'>[]): [aarti: number, antal: number][] {
  const graenser = spaend.flatMap(({ fra, til }): [number, number][] => {
    const a = fra ?? til, b = til ?? fra;
    return a == null || b == null ? [] : [[Math.floor(a / 10) * 10, Math.floor(b / 10) * 10]];
  });
  if (!graenser.length) return [];
  let foerst = Infinity, sidst = -Infinity;
  for (const [a, b] of graenser) { foerst = Math.min(foerst, a); sidst = Math.max(sidst, b); }
  const antal = new Array<number>(Math.max(0, (sidst - foerst) / 10 + 1)).fill(0);
  for (const [a, b] of graenser) for (let n = a; n <= b; n += 10) antal[(n - foerst) / 10] += 1;
  return antal.map((v, i) => [foerst + i * 10, v]);
}

/** Tidslinjens håndtag flyttet til begyndelsen af et årti. Der er altid mindst ét årti imellem dem, så de ikke kan krydse hinanden. */
export function flytPeriode({ fra, til }: { fra: number; til: number }, ende: 'fra' | 'til', aarti: number): { fra: number; til: number } {
  const gulv = (aar: number) => Math.floor(aar / 10) * 10;
  return ende === 'fra' ? { fra: Math.min(aarti, gulv(til)), til } : { fra, til: Math.max(aarti - 1, gulv(fra) + 9) };
}
