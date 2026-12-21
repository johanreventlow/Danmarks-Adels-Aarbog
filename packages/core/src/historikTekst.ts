// Historikken som almindeligt dansk — ren logik uden DOM/RN, delt af web og mobil. Én linje (`red_historik`s
// `linjer`) bliver én sætning; et sæt bliver en overskrift, resten af linjerne og antallet af skjulte linjer.
// Ingen værdi afkortes eller gættes. `null` i foer/efter kan betyde »skjult« (ikke »tom«), så der skrives aldrig
// »fjernet« eller »tom« på det grundlag. Drifttesten holder HISTORIK_FELTNAVN i trit med `private.historik_linjer_for`.
import { faktaTypeNavn } from './faktaVisning';
import type { HistorikLinje, HistorikSaet } from './fortrydelse';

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

export function historikLinje(l: HistorikLinje): string {
  const noun = emne(l);
  if (noun === null) return 'Ændring';
  const verbum = l.op === 'INSERT' ? 'Tilføjede' : l.op === 'DELETE' ? 'Slettede' : 'Rettede';
  const sted = l.slags === 'sted' && (l.felt === 'lat' || l.felt === 'lon') && l.op === 'UPDATE';
  if (sted) return 'Flyttede punktet på kortet';
  if (l.slags === 'tekst' && l.felt === 'tekst') return 'Tekst ændret';
  if (l.slags === 'person' && l.felt === 'staged' && l.op === 'UPDATE' && l.foer === 'true' && l.efter === 'false') return 'Publicerede personen';

  // Selve rækken (værdien, forbindelsen): felt er målets eget navn.
  const identitet = l.om !== null && l.felt === l.om;
  if (l.slags === 'oplysning' && identitet) {
    if (l.op === 'INSERT') return l.efter !== null ? `${verbum} ${noun}: ${l.efter}` : `${verbum} ${noun}`;
    if (l.op === 'DELETE') return l.foer !== null ? `${verbum} ${noun}: ${l.foer}` : `${verbum} ${noun}`;
    if (l.foer !== null && l.foer === l.efter) return `Rettede kilden til ${noun}`;
    if (l.foer !== null && l.efter !== null) return `Rettede ${noun}: ${l.foer} → ${l.efter}`;
    const d = ændring(l, false);
    return d ? `Rettede ${noun} (${d})` : `Rettede ${noun}`;
  }
  if ((l.slags === 'relation' || l.slags === 'familie') && identitet && l.op !== 'UPDATE') {
    const hvem = [l.modpart, l.om].filter((x): x is string => x !== null).join(', ');
    return hvem ? `${verbum} ${noun}: ${hvem}` : `${verbum} ${noun}`;
  }

  if (l.felt === 'tekst') return `${verbum} ${noun}: tekst ændret`;
  const feltNavn = HISTORIK_FELTNAVN[l.felt];
  if (feltNavn === undefined) return `Ændring af ${noun}`;

  // Et felt på et mål: en forbindelse nævnes med sin modpart og rolle, når de er kendt.
  let hvad = l.slags === 'person' ? feltNavn : `${noun}, ${feltNavn}`;
  if ((l.slags === 'relation' || l.slags === 'familie') && (l.modpart !== null || l.om !== null)) {
    hvad = `${noun} (${[l.modpart, l.om].filter((x) => x !== null).join(', ')}), ${feltNavn}`;
  }
  if (l.slags === 'oplysning') hvad = `${noun}, ${feltNavn}`;
  const d = ændring(l, true);
  return d ? `${verbum} ${hvad}: ${d}` : `${verbum} ${hvad}`;
}

function saetSaetning(s: HistorikSaet): string {
  if (s.tekstpublicering.length > 0) {
    const t = s.tekstpublicering[0].event_type;
    if (t === 'reversal') return 'Publicering af tekst fortrudt';
    if (t.startsWith('withdraw')) return 'Tekst taget ned';
    return 'Tekst publiceret';
  }
  if (s.reverterer_id !== null) return 'Fortrydelse af en tidligere ændring';
  if (s.handling === null) return 'Samlet ændring';
  return 'Ændring';
}

export function historikTekst(s: HistorikSaet): { overskrift: string; linjer: string[]; flere: number } {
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
