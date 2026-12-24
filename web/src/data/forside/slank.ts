// Forside-filen bærer kun det, forsidens bladtyper kan vise (#622 trin 6). Før hentede hver læser alle hændelser og biografier i fuld længde,
// og første blad ventede på det hele: på et langsomt net over fire af seks sekunder.
//
// Reglen: blade og rækkefølge er de samme som med den fulde fil (slank.test.ts). Den gælder de bladtyper, der er slået til i dag; tændes en, der
// bruger mere (TEMP_DISABLED_KINDS), følger det fulde indhold med igen af sig selv. Et fastgjort blad vises, selv om typen er slukket: redaktionen
// kan fastgøre portrætter og historier, så historiernes hændelser følger altid med.
// Kun relative importer af afhængighedsfrie filer: Edge-bundtet kan ikke slå @daa/* op (edgeImporter.test.ts).
import { rensOrddeling } from '../../../../packages/core/src/orddeling';
import { TEMP_DISABLED_KINDS } from '../../../../packages/feed/src/score';
import type { BioRaekker } from '../feedAux';
import type { HaendelseRowsResult } from '../haendelser';
import type { LivsdatoRows } from './kilder';

/** Den gruppe af samme_som-rækker, en person hører til. Browseren folder ikke altid gruppen (karantæne): så er hver række sin egen person. */
export type Gruppe = (personId: number | string) => string;

const DAG_MS = 24 * 3600_000;
const slukket = (...slags: ('historie' | 'arkiv' | 'citat' | 'jubilaeum' | 'naevnt')[]) => slags.every((s) => TEMP_DISABLED_KINDS.has(s));

// »På denne dag« viser dage i læserens måned. Browseren bruger filen, til den er 48 timer gammel; et døgn til hver side dækker tidszonerne.
export function maaneder(nu: Date): ReadonlySet<string> {
  return new Set([-1, 0, 1, 2, 3].map((d) => new Date(nu.getTime() + d * DAG_MS).toISOString().slice(5, 7)));
}

type Dato = { date_min: string | null; date_max: string | null };
const erDagIMaaned = (d: Dato, i: ReadonlySet<string>) => d.date_min !== null && d.date_min === d.date_max && i.has(d.date_min.slice(5, 7));

// Bladet viser højst 600 tegn (kortBio i @daa/feed), efter at bløde orddelinger er fjernet. Lidt mere følger med, så bladet afkorter selv.
const BLAD_TEGN = 620;
export function kortTekst(tekst: string): string {
  let n = 650;
  while (n < tekst.length && rensOrddeling(tekst.slice(0, n)).length < BLAD_TEGN) n += 50;
  return tekst.length <= n ? tekst : tekst.slice(0, n);
}

type BioRow = { person_id: number | string; narrative_text: string; source_record_ref?: string | null };
const erBioRow = (r: unknown): r is BioRow =>
  typeof r === 'object' && r !== null && 'person_id' in r && typeof (r as Record<string, unknown>).narrative_text === 'string';

export function slankBios(bios: BioRaekker, gruppe: Gruppe | null): BioRaekker {
  if (!slukket('citat')) return bios; // et citat kan stå hvor som helst i teksten
  const antal = new Map<string, number>();
  if (gruppe) for (const r of bios.rows) if (erBioRow(r)) antal.set(gruppe(r.person_id), (antal.get(gruppe(r.person_id)) ?? 0) + 1);
  return {
    ...bios,
    rows: bios.rows.map((r) => {
      if (!erBioRow(r)) return r;
      const kort = { ...r, narrative_text: kortTekst(r.narrative_text) };
      // Postens nøgle afgør kun rækkefølgen mellem flere tekster om samme person.
      if (gruppe && 'source_record_ref' in r && antal.get(gruppe(r.person_id)) === 1) kort.source_record_ref = null;
      return kort;
    }),
  };
}

export function slankLivsdato(l: LivsdatoRows, gruppe: Gruppe | null, i: ReadonlySet<string>): LivsdatoRows {
  if (!gruppe || !slukket('jubilaeum')) return l;
  const paastand = new Map(l.assertions.map((a) => [String(a.id), a]));
  const valgt = new Map(l.conclusions.map((c) => [String(c.target_id), c.valgt_assertion_id]));
  const datoFor = (faktum: number | string) => paastand.get(String(valgt.get(String(faktum))));
  // Hele gruppen: browseren vælger selv mellem en foldet persons datoer (buildLivsdatoBy).
  const med = new Set(l.facts.filter((f) => { const d = datoFor(f.id); return d !== undefined && erDagIMaaned(d, i); }).map((f) => gruppe(f.subjekt_id)));
  const facts = l.facts.filter((f) => med.has(gruppe(f.subjekt_id)));
  const fakta = new Set(facts.map((f) => String(f.id)));
  const conclusions = l.conclusions.filter((c) => fakta.has(String(c.target_id)));
  const paastande = new Set(conclusions.map((c) => String(c.valgt_assertion_id)));
  return { facts, conclusions, assertions: l.assertions.filter((a) => paastande.has(String(a.id))) };
}

const LANG_BIO = 200; // FORSIDE_MIN_BIO i @daa/feed (låst med en test)

// Hændelserne bruges til to ting: dagene i »På denne dag«, og at en person overhovedet har en hændelse (harIndhold i @daa/feed). Til det sidste er
// én række nok pr. personrække, og den er overflødig for den, hvis biografi alene er lang nok. historier: hændelser, en historie peger på.
export function slankHaendelser(
  h: HaendelseRowsResult, bios: BioRaekker | null, kandidater: ReadonlySet<string>, gruppe: Gruppe | null, i: ReadonlySet<string>,
  historier: ReadonlySet<string>,
): HaendelseRowsResult {
  if (!gruppe || !slukket('historie', 'arkiv', 'citat', 'naevnt')) return h;
  const bioLang = new Map<string, boolean>(); // alle gruppens biografier er lange: browseren vælger selv, hvilken en foldet person får
  const harBio = new Set<string>();
  for (const r of bios && !bios.fejlede.length ? bios.rows : []) {
    if (!erBioRow(r)) continue;
    harBio.add(String(r.person_id));
    const g = gruppe(r.person_id);
    bioLang.set(g, (bioLang.get(g) ?? true) && r.narrative_text.trim().length >= LANG_BIO);
  }
  const rows: HaendelseRowsResult['rows'] = [];
  const dage = new Set<string>();
  const bevis = new Map<string, HaendelseRowsResult['rows'][number]>();
  for (const r of h.rows) {
    if (historier.has(String(r.id))) { rows.push(r); continue; }
    if (r.feed_status === 'skjult' || r.fact_id !== null || r.relation_id !== null || !kandidater.has(String(r.subjekt_id))) continue;
    const p = String(r.subjekt_id);
    if (erDagIMaaned(r, i)) { rows.push(r); dage.add(p); continue; }
    if (harBio.has(p) && bioLang.get(gruppe(p))) continue;
    const foer = bevis.get(p);
    if (!foer || r.klausul.length < foer.klausul.length) bevis.set(p, r);
  }
  for (const [p, r] of bevis) if (!dage.has(p)) rows.push(r);
  const narrativer = new Set(rows.map((r) => String(r.narrative_id)));
  return { rows, narrativer: h.narrativer.filter((n) => narrativer.has(String(n.id))), sources: h.sources };
}
