// Historikken som almindeligt dansk — ren logik uden DOM/RN, delt af web og mobil. Én linje (`red_historik`s
// `linjer`) bliver én sætning; et sæt bliver en overskrift, resten af linjerne og antallet af skjulte linjer.
// Ingen værdi afkortes eller gættes. `null` i foer/efter kan betyde »skjult« (ikke »tom«), så der skrives aldrig
// »fjernet« eller »tom« på det grundlag. Drifttesten holder HISTORIK_FELTNAVN i trit med `private.historik_linjer_for`.
import { faktaTypeNavn } from './faktaVisning';
import type { HistorikLinje, HistorikSaet, Tekstpublicering } from './fortrydelse';

/** Danske navne på kolonner og felter, som historikken kan nævne (nøgle = `felt`). */
export const HISTORIK_FELTNAVN: Readonly<Record<string, string>> = {
  levende: 'levende',
  privat: 'privat',
  staged: 'kladde',
  koen: 'køn',
  linje: 'linje',
  nr: 'nummer',
  slaegtled_lokal: 'slægtled (lokalt)',
  slaegtled_gennem: 'slægtled (gennem)',
  slaegt_id: 'slægt',
  lineage_id: 'linje',
  faktatype: 'type',
  status: 'status',
  rolle: 'rolle',
  konfidens: 'sikkerhed',
  erhvervelsesmaade: 'erhvervelsesmåde',
  type: 'type',
  ordinal: 'rækkefølge',
  navn: 'navn',
  lat: 'bredde',
  lon: 'længde',
  koord_sikkerhed: 'sikkerhed på placeringen',
  wikidata_qid: 'Wikidata-id',
  parent_id: 'overordnet sted',
  navneform: 'navneform',
  slags: 'slags',
  sted_id: 'sted',
  godssted_id: 'godssted',
  titel: 'titel',
  dato: 'dato',
  periode: 'periode',
  tekst: 'tekst',
};

const SLAGS_NAVN: Readonly<Record<string, string>> = {
  person: 'personen',
  relation: 'forbindelse',
  familie: 'familieforbindelse',
  sted: 'sted',
  gods: 'gods',
  organisation: 'organisation',
  billede: 'billede',
  kilde: 'kilde',
  vaaben: 'våben',
  linje: 'linje',
  slaegt: 'slægt',
  tekst: 'tekst',
};

const vaerdi = (v: string): string => (v === 'true' ? 'ja' : v === 'false' ? 'nej' : v);

/** Det, linjen handler om: faktatypen (småt), eller slagsets ord. */
function emne(l: HistorikLinje): string | null {
  if (l.slags === 'oplysning') return l.om ? faktaTypeNavn(l.om).toLowerCase() : 'en oplysning';
  return SLAGS_NAVN[l.slags] ?? null;
}

/** `foer → efter`, eller den halve form, når kun den ene side kendes (den anden kan være skjult). */
function ændring(l: HistorikLinje, bool: boolean): string {
  const f = l.foer === null ? null : bool ? vaerdi(l.foer) : l.foer;
  const e = l.efter === null ? null : bool ? vaerdi(l.efter) : l.efter;
  if (f !== null && e !== null) return f === e ? '' : `${f} → ${e}`;
  if (f !== null) return `var ${f}`;
  if (e !== null) return `nu ${e}`;
  return '';
}

/** Felter, der er rækkens eget navn: ved oprettelse og sletning er værdien nok. */
const EGET_NAVN: ReadonlySet<string> = new Set(['navn', 'titel', 'navneform']);

const verbum = (l: HistorikLinje): string => (l.op === 'INSERT' ? 'Tilføjede' : l.op === 'DELETE' ? 'Slettede' : 'Rettede');
const erForbindelse = (l: HistorikLinje): boolean => l.slags === 'relation' || l.slags === 'familie';
/** Forbindelsens modpart og rolle, så vidt de er kendt. */
const hvem = (...dele: Array<string | null>): string => dele.filter((x) => x !== null).join(', ');

export function historikLinje(l: HistorikLinje): string {
  const noun = emne(l);
  if (noun === null) return 'Ændring';
  if (l.slags === 'sted' && (l.felt === 'lat' || l.felt === 'lon') && l.op === 'UPDATE') return 'Flyttede punktet på kortet';
  if (l.slags === 'person' && l.felt === 'staged' && l.op === 'UPDATE' && l.foer === 'true' && l.efter === 'false') return 'Publicerede personen';
  if (l.felt === 'tekst') return tekstLinje(l, noun);
  // Selve rækken (værdien, forbindelsen): felt er målets eget navn. Alt andet er en kolonne på den.
  if (l.om !== null && l.felt === l.om) {
    if (l.slags === 'oplysning') return oplysningRaekke(l, noun);
    if (erForbindelse(l)) return forbindelseRaekke(l, noun);
  }
  return kolonne(l, noun);
}

/** Intet at vise ud over, at der er en tekst: »ændret« passer kun ved UPDATE. */
function tekstLinje(l: HistorikLinje, noun: string): string {
  if (l.slags === 'tekst') return l.op === 'INSERT' ? 'Tekst tilføjet' : l.op === 'DELETE' ? 'Tekst slettet' : 'Tekst ændret';
  const navne = erForbindelse(l) ? hvem(l.modpart, l.om) : '';
  if (l.op === 'UPDATE') return `${verbum(l)} ${noun}${navne ? ` (${navne})` : ''}: tekst ændret`;
  return `${verbum(l)} ${noun}${navne ? `: ${navne}` : ''}`;
}

function oplysningRaekke(l: HistorikLinje, noun: string): string {
  if (l.op !== 'UPDATE') {
    const v = l.op === 'INSERT' ? l.efter : l.foer;
    return v !== null ? `${verbum(l)} ${noun}: ${v}` : `${verbum(l)} ${noun}`;
  }
  if (l.foer !== null && l.foer === l.efter) return `Rettede kilden til ${noun}`;
  if (l.foer !== null && l.efter !== null) return `Rettede ${noun}: ${l.foer} → ${l.efter}`;
  const d = ændring(l, false);
  return d ? `Rettede ${noun} (${d})` : `Rettede ${noun}`;
}

/** Ved en flytning er modparten selv værdien; så nævnes den ikke også i parentesen. */
function forbindelseRaekke(l: HistorikLinje, noun: string): string {
  const navne = hvem(l.modpart, l.om);
  if (l.op !== 'UPDATE') {
    const v = l.op === 'INSERT' ? l.efter : l.foer;
    const tillæg = v !== null && v !== l.modpart ? ` (${v})` : '';
    return `${verbum(l)} ${noun}: ${navne}${tillæg}`;
  }
  if (l.foer !== null && l.foer === l.efter) return `Rettede kilden til ${noun} (${navne})`;
  const d = ændring(l, false);
  if (!d) return `Rettede ${noun} (${navne})`;
  const gentaget = l.modpart === l.foer || l.modpart === l.efter;
  return `Rettede ${noun} (${gentaget ? l.om : navne}): ${d}`;
}

/** En kolonne på et mål: en forbindelse nævnes med sin modpart og rolle, når de er kendt. */
function kolonne(l: HistorikLinje, noun: string): string {
  const feltNavn = HISTORIK_FELTNAVN[l.felt];
  if (feltNavn === undefined) return `Ændring af ${noun}`;
  const navne = erForbindelse(l) ? hvem(l.modpart, l.om) : '';
  const maal = navne ? `${noun} (${navne})` : noun;
  const egetNavn = l.op !== 'UPDATE' && EGET_NAVN.has(l.felt) && l.slags !== 'oplysning' && !erForbindelse(l);
  const hvad = l.slags === 'person' ? feltNavn : egetNavn ? maal : `${maal}, ${feltNavn}`;
  // Ved oprettelse og sletning er der kun én side; »nu«/»var« hører til en rettelse.
  const enkelt = l.op === 'INSERT' ? l.efter : l.foer;
  const d = l.op === 'UPDATE' ? ændring(l, true) : enkelt === null ? '' : vaerdi(enkelt);
  return d ? `${verbum(l)} ${hvad}: ${d}` : `${verbum(l)} ${hvad}`;
}

/** Sætningen for hver værdi i CHECK'en `narrative_publication_event_event_type_check` (drifttest). */
export const HISTORIK_TEKSTHAENDELSER: Readonly<Record<string, string>> = {
  published: 'Tekst publiceret',
  published_revision: 'Tekst publiceret',
  withdrawn: 'Tekst taget ned',
  legacy_withdrawn: 'Tekst taget ned',
  reversal: 'Publicering af tekst fortrudt',
  baseline: 'Ændring af tekst',
  draft_created: 'Ændring af tekst',
  draft_updated: 'Ændring af tekst',
  draft_discarded: 'Ændring af tekst',
  revalidated: 'Ændring af tekst',
  legacy_migrated: 'Ændring af tekst',
};

const STILLE_TEKST = 'Ændring af tekst';

/** Den teksthændelse, sættet vises og fortrydes som: den fortrydelige, ellers den, der siger mest om, hvad der skete. */
export function vistTekstpublicering(s: Pick<HistorikSaet, 'tekstpublicering'>): Tekstpublicering | undefined {
  const alle = s.tekstpublicering;
  return alle.find((p) => p.kan_fortrydes)
    ?? alle.find((p) => (HISTORIK_TEKSTHAENDELSER[p.event_type] ?? STILLE_TEKST) !== STILLE_TEKST)
    ?? alle[0];
}

function saetSaetning(s: HistorikSaet): string {
  const tekst = vistTekstpublicering(s);
  if (tekst) return HISTORIK_TEKSTHAENDELSER[tekst.event_type] ?? STILLE_TEKST;
  if (s.reverterer_id !== null) return 'Fortrydelse af en tidligere ændring';
  if (s.handling === null) return 'Samlet ændring';
  if (s.handling === 'red_publicer_personer' || s.handling === 'red_publicer_udgave') return publiceretSaetning(s);
  return 'Ændring';
}

/** Kildens egen historik har ingen linjer ved publicering; antallet læses af sættets person-poster. */
function publiceretSaetning(s: HistorikSaet): string {
  const n = s.poster.filter((p) => p.type === 'person').length;
  if (n === 0) return 'Publicerede personer';
  return `Publicerede ${n} ${n === 1 ? 'person' : 'personer'}`;
}

/** Et slettet sted (#746): stedet er overskriften. Rækkerne er stedet og dets navneformer; et skjult navn nævnes ikke. */
function sletStedTekst(s: HistorikSaet): { overskrift: string; linjer: string[]; flere: number } {
  const navn = s.linjer.find((l) => l.felt === 'navn')?.foer ?? null;
  const linjer = s.linjer.flatMap((l) => (l.felt === 'navneform' && l.foer !== null ? [`Slettede navneform: ${l.foer}`] : []));
  return { overskrift: navn === null ? 'Slettede et sted' : `Slettede sted: ${navn}`, linjer, flere: Math.max(0, s.antal_linjer - 1 - linjer.length) };
}

export function historikTekst(s: HistorikSaet): { overskrift: string; linjer: string[]; flere: number } {
  if (s.handling === 'red_slet_sted') return sletStedTekst(s);
  const tekster: string[] = [];
  for (const l of s.linjer) {
    const t = historikLinje(l);
    // Bredde og længde i samme sæt er ét flyt af punktet.
    if (t === 'Flyttede punktet på kortet' && tekster.includes(t)) continue;
    tekster.push(t);
  }
  const flere = Math.max(0, s.antal_linjer - s.linjer.length);
  if (tekster.length === 0) return { overskrift: saetSaetning(s), linjer: [], flere };
  return { overskrift: tekster[0], linjer: tekster.slice(1), flere };
}
