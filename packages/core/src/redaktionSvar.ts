// Redaktionens svar »jeg har en bedre oplysning« og »tilføj« (#552): hvilken række rammes, og hvad ser læserne bagefter?
// Faktatyper er databasens stavemåde (»død«, »fødsel«, »navn«, »titel«); siden omsætter selv til feltnøgler.
import { erAdelsTitel } from './adelsTitler';
import { byggUdgaveFakta } from './editionFacts';
import type { Udgave, UdgaveFaktaInput } from './editionFacts';
import type { RedaktionsLinje, Rettemaal } from './redaktionsLinjer';
import { leveaarForGruppe, leveaarVirkning } from './leveaarGruppe';
import { kildetekstUdenValg } from './redaktionensOplysning';
import type { LivsRaekke, Mistet } from './leveaarGruppe';
import type { PublicPersonFactRow } from './personFacts';

export type BedreMaal =
  // erstatEgen: den valgte påstand er redaktørens egen, så det nye svar afløser den
  | { slags: 'ret'; personId: string; factId: string; assertionId: string; udgave: Udgave | null; erstatEgen?: true }
  | { slags: 'opret'; personId: string; faktatype: string }
  | { slags: 'vaelg'; maal: Rettemaal[] } // flere mulige mål: redaktøren vælger og kalder igen med valgtFactId
  | { slags: 'lukket'; grund: 'omstridt' | 'uden-valg' | 'findes-paa-nyeste' };

// `alt` = alle personens linjer og rækker: en fødsel eller død, den nyeste række allerede har, må aldrig oprettes igen.
export function maalForBedreOplysning(l: RedaktionsLinje, nyesteId: string,
  alt: { linjer: RedaktionsLinje[]; rows: PublicPersonFactRow[] }, valgtFactId?: string): BedreMaal {
  if (l.spaerret) return { slags: 'lukket', grund: l.spaerret };
  let kandidater = l.maal.filter((m) => m.personId === nyesteId);
  // fødsel/død uden mål på den nyeste, som alligevel har faktummet: målene findes i typens andre linjer
  const andetSted = !kandidater.length && (l.faktatype === 'fødsel' || l.faktatype === 'død')
    && alt.rows.some((r) => String(r.person_id) === nyesteId && r.faktatype === l.faktatype);
  if (andetSted) {
    const paaNyeste = [l, ...alt.linjer.filter((x) => x.faktatype === l.faktatype)].flatMap((x) => x.maal)
      .filter((m) => m.personId === nyesteId);
    // ét mål pr. faktum, selv om det står på flere linjer
    kandidater = [...new Map(paaNyeste.map((m) => [m.factId, m])).values()];
  }
  if (valgtFactId !== undefined) {
    const valgt = [...l.maal, ...(andetSted ? kandidater : [])].find((m) => m.factId === valgtFactId);
    if (!valgt) throw new Error(`Faktum ${valgtFactId} står ikke på linjen ${l.noegle}`);
    kandidater = [valgt];
  } else if (andetSted) {
    if (!kandidater.length) return { slags: 'lukket', grund: 'findes-paa-nyeste' };
  } else if (!kandidater.length) {
    if (l.faktatype === 'fødsel' || l.faktatype === 'død') return { slags: 'opret', personId: nyesteId, faktatype: l.faktatype };
    kandidater = l.maal;
  }
  if (kandidater.length !== 1) return { slags: 'vaelg', maal: kandidater };
  const [m] = kandidater;
  if (m.spaerret) return { slags: 'lukket', grund: m.spaerret };
  if (m.valgtAssertionId == null) return { slags: 'lukket', grund: 'uden-valg' };
  return { slags: 'ret', personId: m.personId, factId: m.factId, assertionId: m.valgtAssertionId, udgave: m.udgave, ...(m.egen ? { erstatEgen: true as const } : {}) };
}

/** Rækken, en ny fødsel eller død skal stå på for at kunne ses i leveårene: den kanoniske (først), eller den nyere bogs,
 *  når årene tages derfra. */
export function datoRaekke(raekker: LivsRaekke[]): string {
  const { kildeId } = leveaarForGruppe(raekker);
  const kilde = raekker.find((r) => r.id === kildeId)?.udgaveAar, kanonisk = raekker[0].udgaveAar;
  return kilde != null && kanonisk != null && kilde > kanonisk ? kildeId : raekker[0].id;
}

export type LaeserVirkning = 'navn' | 'titel' | 'leveaar' | 'leveaar-maaske' | 'ikke'
  | 'side' | 'side-og-leveaar' | 'side-leveaar-maaske' | 'side-og-titel';

export const LAESER_TEKST: Record<LaeserVirkning, string> = {
  navn: 'Læserne ser den i navnet øverst',
  titel: 'Læserne ser den ved navnet øverst, hvis det er personens vigtigste titel',
  leveaar: 'Læserne ser den i leveårene',
  'leveaar-maaske': 'Læserne ser den måske i leveårene',
  side: 'Læserne ser den på siden',
  'side-og-leveaar': 'Læserne ser den på siden og i leveårene',
  'side-leveaar-maaske': 'Læserne ser den på siden og måske i årene ved navnet',
  'side-og-titel': 'Læserne ser den på siden og ved navnet øverst, hvis det er personens vigtigste titel',
  ikke: 'Læserne ser ingen forskel',
};

const MED_SIDEN: Partial<Record<LaeserVirkning, LaeserVirkning>> = {
  ikke: 'side', leveaar: 'side-og-leveaar', 'leveaar-maaske': 'side-leveaar-maaske', titel: 'side-og-titel',
};
/** Den samme virkning, når oplysningen også ses på siden. */
export const ogsaaPaaSiden = (v: LaeserVirkning): LaeserVirkning => MED_SIDEN[v] ?? v;

// Redaktørens svar, før det gemmes. `factId` er null ved `opret`. Fødsel og død vises ved navnet med `dato.raw`
// (visning_foedt og visning_doed læser kun date_raw), ikke med `vaerdiTekst` eller grænserne. `erstatEgen`: den hidtil
// valgte påstand er redaktørens egen og forsvinder.
export type NyPaastand = {
  slags: 'ret' | 'opret'; personId: string; factId: string | null; faktatype: string;
  vaerdiTekst: string | null; dato: { raw: string; min: string | null; max: string | null } | null;
  kilde: { sourceId: number | null; sideTrykt: string; bogensOrd: boolean | null; note: string }; erstatEgen: boolean;
};

const NY_ID = 'ny';
// Faktatyper, hvis datogrænser er læst ud af bogens ord, når der ingen datotekst er (databasens regler med formen tekst_dato, #883).
export const TEKST_DATO_TYPER: ReadonlySet<string> = new Set(['floruit', 'dåb', 'begravelse']);
// faktum-id'et for et nyt faktum: efter alle kendte, som databasens løbenummer
const NYT_FAKTUM = String(Number.MAX_SAFE_INTEGER);

// Trykt side, som red_kildecitation gemmer og public_person_facts viser den: uden mellemrum og foranstillede nuller.
function tryktSide(side: string): string | null {
  const s = side.replace(/\s/gu, '').replace('–', '-');
  if (!s) return null;
  const [a, b] = s.split('-').map((x) => x.replace(/^0+/, ''));
  return b == null || a === b ? a : `${a}-${b}`;
}

// Rækken, `public_person_facts` giver efter red_opret_fakta / red_edit_oplysning. Kildens navn kendes kun for udgaver
// og kilder, der allerede står på personen.
function nyRaekke(input: UdgaveFaktaInput, ny: NyPaastand): PublicPersonFactRow {
  let gammel: PublicPersonFactRow | undefined;
  if (ny.slags === 'ret') {
    const faktum = input.rows.filter((r) => String(r.fact_id) === ny.factId);
    if (!faktum.length) throw new Error(`Faktum ${ny.factId} findes ikke blandt personens oplysninger`);
    gammel = faktum.find((r) => r.chosen) ?? faktum[0];
  }
  const { sourceId, bogensOrd, sideTrykt } = ny.kilde;
  const udgave = input.udgaver.find((u) => u.sourceId === String(sourceId));
  // #564: uden ny datotekst arver den rettede påstand datoen; grænserne skiftes kun med teksten eller når de manglede
  const nyTekst = ny.dato != null && ny.dato.raw !== gammel?.date_raw;
  const nyeGraenser = nyTekst || (gammel?.date_min == null && gammel?.date_max == null && ny.dato != null);
  // #883: for de typer er grænser uden datotekst læst ud af ordene og falder væk, når ordene ændres uden en ny dato.
  const foraeldede = TEKST_DATO_TYPER.has(ny.faktatype) && ny.dato == null && gammel != null && gammel.date_raw == null && (gammel.date_min != null || gammel.date_max != null)
    && ny.vaerdiTekst !== gammel.vaerdi_tekst;
  return {
    person_id: ny.personId, fact_id: gammel?.fact_id ?? NYT_FAKTUM, faktatype: ny.faktatype,
    conclusion_status: gammel?.conclusion_status ?? 'afklaret', assertion_id: NY_ID, chosen: true,
    vaerdi_tekst: ny.vaerdiTekst,
    date_raw: ny.dato?.raw ?? gammel?.date_raw ?? null,
    date_min: foraeldede ? null : (nyeGraenser ? ny.dato?.min : gammel?.date_min) ?? null,
    date_max: foraeldede ? null : (nyeGraenser ? ny.dato?.max : gammel?.date_max) ?? null,
    date_qualifier: foraeldede || nyeGraenser ? null : gammel?.date_qualifier ?? null,
    date_certainty: foraeldede || nyTekst ? null : gammel?.date_certainty ?? null,
    source_id: sourceId,
    source_label: sourceId == null ? null
      : udgave?.label ?? input.rows.find((r) => String(r.source_id) === String(sourceId))?.source_label ?? 'Ny kilde',
    side: sourceId == null ? null : tryktSide(sideTrykt),
    record_ref: null, record_label: null, citation_label: null,
    // #389: uden kilde er der ingen »vurdering«; ellers er det kun udgaven med bogens ord
    udgavens_ord: sourceId == null || (udgave != null && bogensOrd === true),
  };
}

// Inputtet, som det ser ud, når svaret er gemt.
export function medNyPaastand(input: UdgaveFaktaInput, ny: NyPaastand): UdgaveFaktaInput {
  const raekke = nyRaekke(input, ny);
  const paaFaktum = (r: PublicPersonFactRow) => String(r.fact_id) === String(raekke.fact_id);
  const gammelId = ny.erstatEgen ? input.rows.find((r) => paaFaktum(r) && r.chosen)?.assertion_id : undefined;
  const rows = input.rows
    .filter((r) => !(paaFaktum(r) && gammelId !== undefined && r.assertion_id === gammelId))
    .map((r) => (paaFaktum(r) ? { ...r, chosen: false } : r));
  // Den fortrængte påstand er ikke længere valgt: den beholder kun sin kildetekst, hvis opslaget også giver den bagefter.
  const fritekstKilde = { ...input.fritekstKilde };
  for (const r of input.rows) {
    const id = String(r.assertion_id);
    if (paaFaktum(r) && (r.assertion_id === gammelId || !kildetekstUdenValg(r.faktatype, input.egneUdenKilde?.has(id) ?? false))) delete fritekstKilde[id];
  }
  const efter = { ...input, rows: [...rows, raekke], fritekstKilde };
  if (ny.kilde.sourceId != null) return efter;
  // uden en registreret kilde: det samme, som opslaget af redaktørens egne påstande giver bagefter (egneKilderFraSvar)
  return {
    ...efter, egneUdenKilde: new Set([...(input.egneUdenKilde ?? []), NY_ID]),
    fritekstKilde: ny.kilde.note.trim() ? { ...fritekstKilde, [NY_ID]: [ny.kilde.note] } : fritekstKilde,
  };
}

// Nøglerne i læserens visning, der kun er interne id'er. To visninger, der kun skiller sig her, ser ens ud for læserne.
export const INTERNE_ID_NOEGLER: ReadonlySet<string> = new Set(['noegle', 'assertionId', 'factIds']);

// Ses den NYE oplysning på siden, når den åbner på udgaven `valgt`? Visningen skal både være ændret og afhænge af den
// nye værdi: at den gamle værdi nu står som andet udsagn, er ikke nok. Det sidste prøves ved at bytte den nye værdi
// ud med en opdigtet (datogrænserne beholdes, så rækkefølgen er uændret). Interne id'er tæller ikke.
export function sesPaaSiden(input: UdgaveFaktaInput, ny: NyPaastand, valgt: string | null): boolean {
  const vist = (i: UdgaveFaktaInput) =>
    JSON.stringify(byggUdgaveFakta(i, valgt), (k: string, v: unknown) => (INTERNE_ID_NOEGLER.has(k) ? undefined : v));
  const efter = medNyPaastand(input, ny);
  const opdigtet = (vaerdi: string | null, erstatning: string) => (vaerdi == null ? null : erstatning);
  const byttet = efter.rows.map((r) => (r.assertion_id === NY_ID
    ? { ...r, vaerdi_tekst: opdigtet(r.vaerdi_tekst, 'Ωopdigtet tekst'), date_raw: opdigtet(r.date_raw, 'Ωopdigtet dato') }
    : r));
  const efterVist = vist(efter);
  return vist(input) !== efterVist && vist({ ...efter, rows: byttet }) !== efterVist;
}

// private.person_visnings_fakt: faktummet, rækkens navn, titel, fødsel eller død tages fra.
export function visningsFaktum(rows: PublicPersonFactRow[], personId: string, faktatype: string): string | undefined {
  const rang = new Map<string, number[]>();
  for (const r of rows) {
    if (String(r.person_id) !== personId || r.faktatype !== faktatype) continue;
    const id = String(r.fact_id);
    const k = rang.get(id) ?? [0, 0, 0, Number(r.fact_id)];
    if (r.chosen) {
      const afklaret = r.conclusion_status === 'afklaret';
      const vaerdi = faktatype === 'fødsel' || faktatype === 'død' ? r.date_raw : r.vaerdi_tekst;
      k[0] = Number(afklaret && vaerdi != null);
      k[1] = Number(afklaret);
      k[2] = Number(faktatype === 'titel' && erAdelsTitel(r.vaerdi_tekst ?? ''));
    }
    rang.set(id, k);
  }
  return [...rang].sort(([, a], [, b]) => b[0] - a[0] || b[1] - a[1] || b[2] - a[2] || a[3] - b[3])[0]?.[0];
}

const VISNINGSTYPER: ReadonlySet<string> = new Set(['navn', 'titel', 'fødsel', 'død']);

// Hvor læserne ser det NYE svar, og hvilke slags oplysninger årene ved navnet holder op med at vise. `input` og
// `raekker` er personen før svaret (rækkerne i vilkårlig orden); `valgt` er den udgave, siden åbner på.
export function laeserVirkning(a: {
  ny: NyPaastand; input: UdgaveFaktaInput; valgt: string | null; nyesteId: string; nyesteHarTitel: boolean;
  raekker: LivsRaekke[];
}): { virkning: LaeserVirkning; mistet: Mistet[] } {
  const { ny, nyesteId } = a;
  for (const id of [ny.personId, nyesteId]) {
    if (!a.raekker.some((r) => r.id === id)) throw new Error(`Række ${id} er ikke blandt personens rækker`);
  }
  const t = ny.faktatype;
  const efter = medNyPaastand(a.input, ny).rows;
  const raekke = efter.find((r) => r.assertion_id === NY_ID)!;
  const side = sesPaaSiden(a.input, ny, a.valgt);
  const vises = !VISNINGSTYPER.has(t) || visningsFaktum(efter, ny.personId, t) === String(raekke.fact_id);
  // et navn, en fødsel eller en død, rækken ikke viser øverst, ændrer intet ved navnet eller livsdatoerne. Et dateret navn
  // kan dog flytte floruit (regen_person_floruit tæller alle fakta undtagen fødsel og død); det forudsiges ikke her
  if (!vises && t !== 'titel') return { virkning: side ? 'side' : 'ikke', mistet: [] };

  const felt = t === 'fødsel' ? 'foedsel' : t === 'død' ? 'doed' : null;
  // en rettelse med samme grænser som før flytter ikke floruit
  const gammel = ny.slags === 'ret' ? a.input.rows.find((r) => String(r.fact_id) === ny.factId && r.chosen) : undefined;
  const sammeGraenser = !!gammel && gammel.date_min === raekke.date_min && gammel.date_max === raekke.date_max;
  const dateret = felt ? Boolean(ny.dato?.raw.trim()) : Boolean(ny.dato?.min || ny.dato?.max) && !sammeGraenser;
  // leveårene regnes med den kanoniske (nyeste) række først
  const raekker = [...a.raekker].sort((x, y) => Number(y.id === nyesteId) - Number(x.id === nyesteId));
  // alle andre daterede oplysninger kan flytte floruit (regen_person_floruit), også en navne- eller titeldato
  const { aendret, mistet }: { aendret: boolean | 'maaske'; mistet: Mistet[] } = !dateret
    ? { aendret: false, mistet: [] }
    : leveaarVirkning(raekker, felt
      ? { id: ny.personId, felt, vaerdi: ny.dato!.raw }
      : { id: ny.personId, felt: 'anden-dato', slags: ny.slags, min: raekke.date_min, max: raekke.date_max });

  const paaNyeste = ny.personId === nyesteId;
  const harTekst = Boolean(ny.vaerdiTekst?.trim());
  let virkning: LaeserVirkning;
  if (t === 'navn' && harTekst && paaNyeste) virkning = 'navn';
  else if (t === 'titel' && harTekst && vises && (paaNyeste || !a.nyesteHarTitel)) virkning = 'titel';
  else virkning = aendret === 'maaske' ? 'leveaar-maaske' : aendret ? 'leveaar' : 'ikke';
  return { virkning: side ? ogsaaPaaSiden(virkning) : virkning, mistet };
}

// Kan svaret være »bogen er læst forkert«? Kun når kilden er udgaven selv, og påstanden står med bogens egne ord.
export function erLaesefejl(kilde: { sourceId: number | null; bogensOrd: boolean | null }, udgave: Udgave | null): boolean {
  return udgave != null && kilde.bogensOrd === true && kilde.sourceId != null && String(kilde.sourceId) === udgave.sourceId;
}
