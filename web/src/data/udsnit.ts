// Én slægts udsnit af registret (#622 punkt 1b, trin 2): det, slægtens sider viser, hentet i ét kald (public_slaegt_udsnit i schema.sql) og bygget
// med samme trin som hele registrets model (bygModel.ts). Kernen er slægten og dens nære familie og er hel. Kanten (`ikkeHeltHentet`) er aner og
// nabofamilier: de kan mangle ægtefæller, børn og søskende. Plan: docs/superpowers/plans/2027-01-01-flere-slaegter-hentning-622-trin2.md.
import {
  coordinateRowToExtId, erUkendtFunktion, evidensRaekker, modelForSlaegt, navneformerPrSlaegt,
  type EvidensSvar, type FamilierSvar, type PublicCoordinateRow, type UdenLinjeRaekke,
} from '@daa/core';
import { supabase } from '../supabase';
import { bygModel, type ModelMedlemRaekke, type ModelPersonRaekke } from './bygModel';
import { hentFaellesTabeller, hentGodserTilKort, hentSkrivemaader } from './faellesTabeller';
import { kanGaaOver, medGenforsoeg, tolerant } from './genforsoeg';
import type { AppModel, FamilieModel, Model } from './types';

type Id = number | string;
export type UdsnitRaekker = EvidensSvar & Pick<FamilierSvar, 'foraeldre_ukendt'> & {
  version: number; slaegter: Id[]; kant: Id[];
  personer: ModelPersonRaekke[]; familiemedlemmer: ModelMedlemRaekke[]; koordinater: PublicCoordinateRow[]; slaegter_uden_linje?: UdenLinjeRaekke[];
};

/** Ikke `persons`, men `personerIUdsnit`: en funktion, der kræver hele registret, kan så ikke få et udsnit ved en fejl. */
export type UdsnitModel = FamilieModel & {
  personerIUdsnit: Model['persons'];
  slaegtIder: readonly string[]; // databasens svar på, hvor personen hører til; kan rumme en for meget
  ikkeHeltHentet: ReadonlySet<string>; // kanonisk id; alle personens poster står på kanten
} & Pick<AppModel, 'loadGeo' | 'ufuldstaendig'>;
export type UdsnitNoegle = { slaegtId: string } | { personId: string };
/** brugFuld: databasen kan ikke svare i den form eller størrelse, og hele registret hentes i stedet. */
export type UdsnitSvar = { udsnit: UdsnitModel } | { findesIkke: true } | { brugFuld: true };

class BrugFuld extends Error {}

/** Afviser efter ét genforsøg, når databasen er travl: den skal ikke mødes med et større kald. */
export async function hentUdsnit(noegle: UdsnitNoegle): Promise<UdsnitSvar> {
  const args = 'slaegtId' in noegle ? { p_slaegt_id: noegle.slaegtId } : { p_person_id: noegle.personId };
  const svarP = medGenforsoeg('public_slaegt_udsnit', 500, async () => {
    // GET, så startfilens svar på samme adresse kan bruges (tidligeKald.ts).
    const { data, error } = await supabase.rpc('public_slaegt_udsnit', args, { get: true });
    // 22023 er et loft eller et ugyldigt id: et nyt forsøg giver det samme.
    if (erUkendtFunktion(error) || error?.code === '22023') throw new BrugFuld(error!.message);
    if (error) throw error;
    const svar = data as UdsnitRaekker | null;
    if (svar && !(svar.version === 1 && Array.isArray(svar.personer) && Array.isArray(svar.kant))) throw new BrugFuld('ukendt form');
    return svar;
  }, (e) => !(e instanceof BrugFuld) && kanGaaOver(e));
  const { tomtVedFejl, erUfuldstaendig } = tolerant();
  const rest = Promise.all([hentFaellesTabeller(tomtVedFejl), hentSkrivemaader(tomtVedFejl)]); // afviser aldrig
  let svar: UdsnitRaekker | null;
  try {
    svar = await svarP;
  } catch (e) {
    if (!(e instanceof BrugFuld)) throw e;
    console.warn('[udsnit] bruger hele registret:', e.message);
    return { brugFuld: true };
  }
  if (!svar) return { findesIkke: true };
  const [faelles, skrivemaader] = await rest;
  const udsnit = bygUdsnit(svar, faelles);
  if (skrivemaader.length) udsnit.navneformer = navneformerPrSlaegt(faelles.lineageRows, skrivemaader);
  if (erUfuldstaendig()) udsnit.ufuldstaendig = true;
  return { udsnit };
}

export function bygUdsnit(svar: UdsnitRaekker, faelles: Awaited<ReturnType<typeof hentFaellesTabeller>>): UdsnitModel {
  const u = svar.foraeldre_ukendt;
  const { model: { persons, ...model }, collapsed } = bygModel({
    ...faelles, persons: svar.personer, members: svar.familiemedlemmer, extIds: svar.koordinater.map(coordinateRowToExtId), ...evidensRaekker(svar),
    foraeldreUkendt: { facts: u.fakta, conclusions: u.konklusioner, assertions: u.paastande, citations: u.henvisninger }, udenLinje: svar.slaegter_uden_linje,
  }, { collapse: true });
  const kant = new Set(svar.kant.map(String)), kanon = (id: string) => model.canonicalIdById?.[id] ?? id;
  const iKernen = new Set(svar.personer.map((p) => String(p.id)).filter((id) => !kant.has(id)).map(kanon));
  return {
    ...model, personerIUdsnit: persons, slaegtIder: svar.slaegter.map(String),
    ikkeHeltHentet: new Set(persons.map((p) => p.id).filter((id) => !iKernen.has(id))),
    loadGeo: async () => (await import('./slaegtGeo')).hentSlaegtGeo(supabase, await hentGodserTilKort(), collapsed, { udsnit: true }),
  };
}

/** Modellen til slægtens sider: kun slægtens egne personer og linjer i listerne, som modelForSlaegt giver dem af hele registret. */
export const slaegtsModel = (m: UdsnitModel, slaegtId: string): Model => modelForSlaegt(udsnittetsModel(m), slaegtId);

const somModel = new WeakMap<UdsnitModel, Model>();
/** Udsnittet som en Model med udsnittets personer. Kun til sider, der selv ved, at det er et udsnit. Samme objekt hver gang, så modelForSlaegt regner én gang. */
export function udsnittetsModel(m: UdsnitModel): Model {
  const gemt = somModel.get(m);
  if (gemt) return gemt;
  const ny: Model = { ...m, persons: m.personerIUdsnit };
  somModel.set(m, ny);
  return ny;
}
