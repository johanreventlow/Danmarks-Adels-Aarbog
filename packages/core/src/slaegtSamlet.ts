// Hele slægtens rækker i to kald (#622 trin 4, del C): public_slaegt_personer og public_slaegt_familier (schema.sql) svarer med de rækker, appene
// ellers henter side for side fra tabellerne, i samme orden. Fælles for web og mobil, så de ikke kan læse svaret forskelligt. Aftalen om felterne:
// docs/superpowers/plans/2026-12-23-samlet-hentning-622.md.
import { byggLinjeAdelsnavne, type LinjeAdelsnavne } from './adelsnavn';
import { byggFoedenavne } from './foedenavn';
import type { buildParentsUnknown } from './generations';
import { erUkendtFunktion } from './placementCoordinates';
import type { RawPostMarkering } from './postMarkeringer';
import { byggSkilsmisser, type Skilsmisser } from './skilsmisse';

type Id = number | string;
type Fakta = { id: Id; subjekt_id: Id };
type Konklusion = { target_id: Id; valgt_assertion_id: Id | null; status?: string | null };
type Evidens<P> = { fakta: Fakta[]; konklusioner: Konklusion[]; paastande: P[] };
type Tekst = { id: Id; vaerdi_tekst: string | null };

export type SlaegtPersonRaekke = {
  id: Id; visning_navn: string | null; visning_fuldt_navn: string | null; visning_foedt: string | null;
  visning_doed: string | null; visning_floruit?: string | null; visning_titel: string | null; koen: string | null; privat: boolean | null; levende?: boolean | null;
};
/** Et medlem af slægten uden linje: feltet slaegter_uden_linje i public_slaegt_personer og public_person_kreds. En ældre database har det ikke. */
export type UdenLinjeRaekke = { person_id: Id; slaegt_id: Id };
export type SlaegtMedlemRaekke = { family_id: Id; person_id: Id; rolle: string | null; ordinal: number | null; konfidens: string | null };
export type ForaeldreUkendtRaekker = {
  facts: Parameters<typeof buildParentsUnknown>[0];
  conclusions: Parameters<typeof buildParentsUnknown>[1];
  assertions: Parameters<typeof buildParentsUnknown>[2];
  citations: Parameters<typeof buildParentsUnknown>[3];
};

/** Den del, svaret om personens kreds (web: kreds.ts) og svaret om hele slægten har til fælles. */
export type EvidensSvar = {
  ugifte_familier?: Id[]; // mangler, til blokken ugift-union er i databasen
  samme_som: { alias: Id; canonical: Id }[];
  postmarkeringer: RawPostMarkering[];
  skilsmisser: Evidens<{ id: Id; date_min: string | null; date_max: string | null }>;
  foedenavne: Evidens<Tekst>;
  adelsnavne: Evidens<Tekst>;
};
export type EvidensRaekker = {
  ugifteFamilier?: Id[]; // familier, hvor forældrene ikke var gift
  sammeSom: { alias: string; canonical: string }[];
  postRows: RawPostMarkering[];
  adelsnavne: LinjeAdelsnavne;
  skilsmisser: Skilsmisser | null; // null = ukendt
  foedenavne: Record<string, string>; // rå person-id'er
};
export const evidensRaekker = (svar: EvidensSvar): EvidensRaekker => ({
  ugifteFamilier: svar.ugifte_familier,
  sammeSom: svar.samme_som.map((k) => ({ alias: String(k.alias), canonical: String(k.canonical) })),
  postRows: svar.postmarkeringer,
  adelsnavne: byggLinjeAdelsnavne(svar.adelsnavne.fakta, svar.adelsnavne.konklusioner, svar.adelsnavne.paastande),
  skilsmisser: byggSkilsmisser(svar.skilsmisser.fakta, svar.skilsmisser.konklusioner, svar.skilsmisser.paastande),
  foedenavne: byggFoedenavne(svar.foedenavne.fakta, svar.foedenavne.konklusioner, svar.foedenavne.paastande),
});

const VERSION = 1;
export type PersonerSvar = { version: typeof VERSION; personer: SlaegtPersonRaekke[]; slaegter_uden_linje?: UdenLinjeRaekke[] };
export type FamilierSvar = EvidensSvar & {
  version: typeof VERSION;
  familiemedlemmer: SlaegtMedlemRaekke[];
  foraeldre_ukendt: {
    fakta: ForaeldreUkendtRaekker['facts'];
    konklusioner: ForaeldreUkendtRaekker['conclusions'];
    paastande: ForaeldreUkendtRaekker['assertions'];
    henvisninger: ForaeldreUkendtRaekker['citations'];
  };
};

/** De rækker, der følger slægten; de små tabeller (linjer, kilder, koordinater) hentes for sig. */
export type SlaegtRaekker = EvidensRaekker & { persons: SlaegtPersonRaekke[]; members: SlaegtMedlemRaekke[]; foraeldreUkendt: ForaeldreUkendtRaekker; udenLinje?: UdenLinjeRaekke[] };

/** Databasen har ikke kaldet, eller den svarer i en form, denne udgave ikke kender: et nyt forsøg hjælper ikke, en ny udgave gør.
 * `sikkert`: databasen har selv sagt det. Et tomt svar giver samme fejl, men kan også komme fra et mellemled på vejen. */
export class SlaegtKanIkkeBruges extends Error {
  constructor(besked: string, readonly sikkert: boolean) { super(besked); }
}

type Klient = { rpc(navn: string, args: object, valg: { get: true }): PromiseLike<{ data: unknown; error: unknown }> };
// Appens egne genforsøg (genforsoeg.ts i web og mobil): deres advarsler nævner appens indlæser.
type Genforsoeg = {
  medGenforsoeg<T>(hvad: string, ventMs: number, kald: () => Promise<T>, proevIgen?: (e: unknown) => boolean): Promise<T>;
  kanGaaOver(e: unknown): boolean;
};

/** Alt eller intet, efter ét genforsøg pr. kald. Afviser med SlaegtKanIkkeBruges, når databasen ikke kan svare samlet. */
export async function hentSlaegtSamlet(sb: Klient, { medGenforsoeg, kanGaaOver }: Genforsoeg): Promise<SlaegtRaekker> {
  const hent = <T extends { version: number }>(navn: string): Promise<T> =>
    medGenforsoeg(navn, 500, async () => {
      // GET: kun da prøver Supabase-klienten selv igen ved netudfald og 503, som ved tabelopslagene.
      const { data, error } = await sb.rpc(navn, {}, { get: true });
      if (erUkendtFunktion(error)) throw new SlaegtKanIkkeBruges(`${navn} findes ikke`, true);
      if (error) throw error;
      const version = (data as T | null)?.version;
      if (version !== VERSION) throw new SlaegtKanIkkeBruges(`${navn} svarede i en ukendt form`, typeof version === 'number');
      return data as T;
    }, (e) => !(e instanceof SlaegtKanIkkeBruges) && kanGaaOver(e));
  const [p, f] = await Promise.all([hent<PersonerSvar>('public_slaegt_personer'), hent<FamilierSvar>('public_slaegt_familier')]);
  const u = f.foraeldre_ukendt;
  return {
    persons: p.personer,
    udenLinje: p.slaegter_uden_linje,
    members: f.familiemedlemmer,
    ...evidensRaekker(f),
    foraeldreUkendt: { facts: u.fakta, conclusions: u.konklusioner, assertions: u.paastande, citations: u.henvisninger },
  };
}
