// Data til redaktionens samlede personside (#552): personens rækker (én pr. trykt udgave) og alt, siden viser om dem.
// Hentes som ét svar, så fakta, evidens og leveår altid hører sammen.
import { datoRaekke, physicalPersonIds, type LivsRaekke, type PublicPersonFactRow, type RedaktionsLinje, type Rettemaal } from '@daa/core';
import { supabase } from '../supabase';
import { fetchPersonDetail, type PersonDetailData } from '../data/public';
import { hentFaktaDetaljer } from '../data/kortredaktoer';
import { FAKTATYPE_FELT, fetchPersonEvidence, fetchPersonRelationer, hentKanSes, type FeltEvidens, type Oplysning, type PersonRelation } from '../data/redaktionRead';
import type { AppModel } from '../data/types';

export type Gruppe = { ids: string[]; nyesteId: string; uafklaret: boolean }; // ids[0] = nyesteId
export type Samlet = {
  gruppe: Gruppe; detail: PersonDetailData; livsraekker: LivsRaekke[]; relationer: PersonRelation[];
  evidens: Map<string, FeltEvidens[]> | null; // null = evidensen kunne ikke hentes
  egne: ReadonlySet<string>; // påstande, redaktionen selv har skrevet
};

/** Rækken, et nyt svar af denne slags lægges på: den forreste, men for fødsel og død den, leveårene kan ses fra. */
export const raekkeForNyt = (samlet: Samlet, faktatype: string): string =>
  faktatype === 'fødsel' || faktatype === 'død' ? datoRaekke(samlet.livsraekker) : samlet.gruppe.nyesteId;

// Kun egne nøgler: id'et kommer fra adressen, og /constructor er ingen person.
const har = (tabel: object | undefined, noegle: string) => Object.prototype.hasOwnProperty.call(tabel ?? {}, noegle);

/** Personens rækker ud fra et id fra enhver af udgaverne. null = ukendt id. En række, der ikke kunne foldes entydigt, står alene. */
export function findGruppe(model: AppModel, id: string): Gruppe | null {
  const kanonisk = har(model.canonicalIdById, id) ? model.canonicalIdById![id] : id;
  if (!har(model.byId, kanonisk)) return null;
  if (model.sammeSomKarantaene?.includes(id)) return { ids: [id], nyesteId: id, uafklaret: true };
  return { ids: physicalPersonIds(kanonisk, model.byId[kanonisk].mergedFrom), nyesteId: kanonisk, uafklaret: false };
}

/** Skrivelagets nøgle for databasens faktatype (»død« → `doed`); null = typen kan ikke rettes på siden. Oversættes kun her. */
export function feltForFaktatype(faktatype: string): string | null {
  return har(FAKTATYPE_FELT, faktatype) ? FAKTATYPE_FELT[faktatype] : null;
}

/** Et mål, der kan rettes: faktummet og det udsagn, det viser. */
export type RetMaal = { maal: Rettemaal; faktum: FeltEvidens; oplysning: Oplysning };

/** Linjens mål med evidens. Uden evidens, ved omstridte og uvalgte og ved fakta uden et vist udsagn rettes intet. */
export function rettemaalMedEvidens(linje: RedaktionsLinje, evidens: Samlet['evidens']): RetMaal[] {
  if (linje.spaerret) return [];
  return linje.maal.flatMap((maal) => {
    if (maal.spaerret || maal.vistAssertionId === null) return [];
    const faktum = evidens?.get(maal.personId)?.find((f) => String(f.factId) === maal.factId);
    const oplysning = faktum?.oplysninger.find((o) => String(o.assertionId) === maal.vistAssertionId);
    return faktum && oplysning && feltForFaktatype(faktum.faktatype) ? [{ maal, faktum, oplysning }] : [];
  });
}

/** Er påstanden stadig den valgte på faktummet? Med `vist` (rækken, siden viser) også med samme status, tekst og dato.
 *  Læsefejl tjekkes af databasen selv. */
export async function gentjekValg(maal: { personId: string; factId: string; valgtAssertionId: string }, vist?: PublicPersonFactRow): Promise<'uaendret' | 'aendret'> {
  const [{ felter, ukendte }, fakta] = await Promise.all([fetchPersonEvidence(maal.personId), vist ? hentFakta([maal.personId]) : []]);
  const faktum = [...Object.values(felter).flat(), ...(ukendte ?? [])].find((f) => String(f.factId) === maal.factId);
  if (String(faktum?.konklusionAssertionId) !== maal.valgtAssertionId) return 'aendret';
  if (!vist) return 'uaendret';
  const nu = fakta.filter((r) => String(r.fact_id) === maal.factId && String(r.assertion_id) === maal.valgtAssertionId);
  return faktaAftryk(nu, vist.faktatype) === faktaAftryk([vist], vist.faktatype) ? 'uaendret' : 'aendret';
}

/** Er påstanden mærket som en bogs egne ord? */
export const erBogensOrd = (o: Oplysning): boolean => o.kilder.some((k) => k.kvalitet === 'primær');

/** Hvorfor blev den gamle påstand ikke afløst? Databasens svar siger kun, at den ikke blev det. */
export async function slaaErstatningOp(maal: { personId: string; gammelId: string; nyId: string }): Promise<{ nyErValgt: boolean; gammel: 'bogens-ord' | 'staar' | 'vaek' }> {
  const { felter, ukendte } = await fetchPersonEvidence(maal.personId);
  const fakta = [...Object.values(felter).flat(), ...(ukendte ?? [])];
  const gammel = fakta.flatMap((f) => f.oplysninger).find((o) => String(o.assertionId) === maal.gammelId);
  return { nyErValgt: fakta.some((f) => String(f.konklusionAssertionId) === maal.nyId), gammel: !gammel ? 'vaek' : erBogensOrd(gammel) ? 'bogens-ord' : 'staar' };
}

/** Rolle, periode og gods, som de står i databasen. */
export const ejerforholdAftryk = (r: PersonRelation): string => JSON.stringify([r.objektId, r.rolleRaa, r.periodeRaa, r.ikkeGods]);

/** Står ejerforholdet, som siden viser det? Databasen kontrollerer det ikke. Kaster, når det ikke kan læses. */
export async function gentjekEjerforhold(vist: PersonRelation): Promise<'uaendret' | 'aendret'> {
  const nu = (await fetchPersonRelationer(vist.personId, { redaktion: true })).find((r) => r.relationId === vist.relationId);
  return nu && ejerforholdAftryk(nu) === ejerforholdAftryk(vist) ? 'uaendret' : 'aendret';
}

/** Står faktaene stadig med det sted, og er de stadig uden præcisering? Til stedflytningen: databasen får ikke det gamle sted med. */
export async function gentjekSted(maal: { personId: string; factId: string; stedId: number }[]): Promise<'uaendret' | 'aendret'> {
  const ids = [...new Set(maal.map((m) => m.personId))];
  const [evidens, detaljer] = await Promise.all([Promise.all(ids.map(fetchPersonEvidence)), hentFaktaDetaljer(maal.map((m) => m.factId))]);
  const fakta = evidens.flatMap((e) => [...Object.values(e.felter).flat(), ...(e.ukendte ?? [])]);
  return maal.every((m) => !detaljer.has(m.factId) && fakta.some((f) => String(f.factId) === m.factId && Number(f.stedId) === m.stedId))
    ? 'uaendret' : 'aendret';
}

async function hentFakta(ids: string[]): Promise<PublicPersonFactRow[]> {
  const { data, error } = await supabase.rpc('public_person_facts', { p_person_ids: ids.map(Number) });
  if (error) throw error;
  if (!Array.isArray(data)) throw new Error('Personens oplysninger kunne ikke læses.');
  return data as PublicPersonFactRow[];
}

// Personens fakta af én slags, som de står: hvilke fakta der findes, og hvad der er valgt.
// Databasen giver én række pr. kildehenvisning, så en påstand med to kilder tæller én gang.
export const faktaAftryk = (rows: PublicPersonFactRow[], faktatype: string): string => JSON.stringify([...new Set(rows.filter((r) => r.faktatype === faktatype)
  .map((r) => JSON.stringify([r.person_id, r.fact_id, r.assertion_id, r.conclusion_status, r.chosen, r.vaerdi_tekst, r.date_raw].map(String))))].sort());

/** Står personens fakta af denne slags, som siden viser dem? Til nye oplysninger: databasen ser ikke selv, at der er kommet en. */
export async function gentjekFakta(ids: string[], faktatype: string, viste: PublicPersonFactRow[]): Promise<'uaendret' | 'aendret'> {
  return faktaAftryk(await hentFakta(ids), faktatype) === faktaAftryk(viste, faktatype) ? 'uaendret' : 'aendret';
}

async function personRaekker<T extends { id: number | string }>(ids: string[], kolonner: string): Promise<Map<string, T>> {
  const { data, error } = await supabase.from('person').select(kolonner).in('id', ids.map(Number));
  if (error) throw error;
  return new Map(((data ?? []) as unknown as T[]).map((r) => [String(r.id), r]));
}

async function hentLivsraekker(ids: string[], udgaveAar: AppModel['udgaveAarForPersonRaekke']): Promise<LivsRaekke[]> {
  type Raa = { id: number; visning_foedt: string | null; visning_doed: string | null; visning_floruit: string | null };
  const raekker = await personRaekker<Raa>(ids, 'id,visning_foedt,visning_doed,visning_floruit');
  return ids.map((id) => {
    const r = raekker.get(id);
    return { id, foedt: r?.visning_foedt || null, doed: r?.visning_doed || null, floruit: r?.visning_floruit || null, udgaveAar: udgaveAar?.[id] ?? null };
  });
}

async function hentEvidens(ids: string[]): Promise<Samlet['evidens']> {
  try {
    const svar = await Promise.all(ids.map(fetchPersonEvidence));
    return new Map(ids.map((id, i) => [id, [...Object.values(svar[i].felter).flat(), ...(svar[i].ukendte ?? [])]]));
  } catch (e) {
    console.warn('[samlet] evidensen kunne ikke hentes:', e);
    return null;
  }
}

export async function hentSamlet(model: AppModel, gruppe: Gruppe): Promise<Samlet> {
  const { ids, nyesteId } = gruppe;
  const [detail, evidens, relationer, livsraekker] = await Promise.all([
    fetchPersonDetail(nyesteId, ids, false, { udgaver: model.udgaver ?? [], udgaveForPersonRaekke: model.udgaveForPersonRaekke ?? {} }, true),
    hentEvidens(ids),
    Promise.all(ids.map((id) => fetchPersonRelationer(id, { redaktion: true }))),
    hentLivsraekker(ids, model.udgaveAarForPersonRaekke),
  ]);
  const egne = new Set([...(evidens?.values() ?? [])].flat()
    .flatMap((f) => f.oplysninger.filter((o) => o.uforanderlig === false).map((o) => String(o.assertionId))));
  return { gruppe, detail, evidens, egne, livsraekker, relationer: relationer.flat().sort((a, b) => a.relationId - b.relationId) };
}

/** Rækkens navn og synlighed. `levende` null = det er ikke oplyst; gæster ser kun en række, der er mærket som død.
 *  `skjult`: databasens svar er, at gæster ikke ser rækken, også når den kun er skjult, fordi personen er død for nylig (#909). */
export type PersonStatus = { id: string; navn: string | null; levende: boolean | null; privat: boolean; upubliceret: boolean; skjult?: boolean };
export async function hentPersonStatus(ids: string[]): Promise<PersonStatus[]> {
  type Raa = { id: number; visning_navn: string | null; visning_fuldt_navn: string | null; levende: boolean | null; privat: boolean | null; staged: boolean | null };
  const [raekker, kanSes] = await Promise.all([
    personRaekker<Raa>(ids, 'id,visning_navn,visning_fuldt_navn,levende,privat,staged'),
    Promise.all(ids.map((id) => hentKanSes(Number(id)))),
  ]);
  if (kanSes.includes(undefined)) throw new Error('Det kunne ikke hentes, om gæster kan se personen');
  return ids.map((id, i) => {
    const r = raekker.get(id);
    return { id, navn: r?.visning_fuldt_navn || r?.visning_navn || null, levende: r?.levende ?? null, privat: r?.privat === true, upubliceret: r?.staged === true, skjult: !kanSes[i] };
  });
}
