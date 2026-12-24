// Personens kreds (#622 trin 4, del B): alt, personsiden viser om én person og familien, hentet i ét kald (public_person_kreds i schema.sql) og
// bygget med samme trin som hele slægtens model (bygModel.ts). Kredsen er alt eller intet: kan den ikke bruges, siger svaret »brug den fulde
// model«, og en halv familie når aldrig siden. Aftalen om felterne: docs/superpowers/plans/2026-12-22-egne-data-622-del-b.md.
import {
  byggFoedenavne, byggLinjeAdelsnavne, byggSkilsmisser, coordinateRowToExtId, EMPTY_GEO, erUkendtFunktion,
  type PublicCoordinateRow, type RawPostMarkering,
} from '@daa/core';
import type { Sb } from './forside/kilder';
import { hentKredsGeo } from './kredsGeo';
import type { TidligtSvar } from './tidligKreds';
import { bygModel, type ModelMedlemRaekke, type ModelPersonRaekke, type ModelRaekker } from './bygModel';
import type { AppModel, FamilieModel, RawLineageContext, RawLineageScheme, RawLineageSchemeEntry, RawLineageSchemeEntryLineage, RawSource } from './types';

type Id = number | string;
type Fakta = { id: Id; subjekt_id: Id };
type Konklusion = { target_id: Id; valgt_assertion_id: Id | null; status?: string | null };
export type Evidens<P> = { fakta: Fakta[]; konklusioner: Konklusion[]; paastande: P[] };
export type Tekst = { id: Id; vaerdi_tekst: string | null };

const VERSION = 1;

// Svaret fra public_person_kreds: rækker med samme kolonner og i samme orden, som loadModel henter dem.
export type KredsRaekker = {
  version: typeof VERSION;
  person_id: Id;
  personer: (ModelPersonRaekke & { er_barn: boolean })[];
  familiemedlemmer: ModelMedlemRaekke[];
  samme_som: { alias: Id; canonical: Id }[];
  koordinater: PublicCoordinateRow[];
  postmarkeringer: RawPostMarkering[];
  skilsmisser: Evidens<{ id: Id; date_min: string | null; date_max: string | null }>;
  foedenavne: Evidens<Tekst>;
  adelsnavne: Evidens<Tekst>;
  linjer: RawLineageContext[];
  skemaer: RawLineageScheme[];
  skemaindgange: RawLineageSchemeEntry[];
  skemalinjer: RawLineageSchemeEntryLineage[];
  kilder: RawSource[];
};

// Kredsen har ingen `persons`, så en funktion, der kræver hele slægten, ikke kan få den. Kun fokusId kan vises som side: om de andre i kredsen
// mangler der familie (fx søskende og børnebørn), og tallene i lineage.list gælder kun kredsen.
export type KredsModel = FamilieModel & { fokusId: string } & Pick<AppModel, 'loadGeo'>;

/** En anden person i kredsen, så siden kan vise navn og årstal, mens personens egen kreds hentes. Kredsen kender kun fokusId's familie, så her er
 * ingen: en halv familie kan ikke tegnes af rammen. null: personen er ikke i kredsen. */
export type Navneramme = FamilieModel & { fokusId: string };
export function navneramme(kreds: KredsModel, id: string): Navneramme | null {
  const fokusId = kreds.canonicalIdById?.[id] ?? id;
  const person = kreds.byId[fokusId];
  if (!person) return null;
  return { ...kreds, fokusId, byId: { [fokusId]: person }, geo: EMPTY_GEO,
    indexes: { spousesBy: {}, childIdx: {}, parentsByChild: {}, childrenByUnion: {}, unionById: {}, konfByEdge: {} } };
}

// Hvorfor den fulde model skal bruges i stedet.
export type KredsGrund = 'ukendt-funktion' | 'ukendt-version' | 'over-loft' | 'afvist-gruppe' | 'fejl';
export type KredsSvar = { kreds: KredsModel } | { findesIkke: true } | { brugFuld: true; grund: KredsGrund };

// Det, svaret om kredsen og svaret om hele slægten (slaegtSamlet.ts) har til fælles, i den form modellens bygger tager.
export const evidensRaekker = (svar: Pick<KredsRaekker, 'samme_som' | 'postmarkeringer' | 'adelsnavne' | 'skilsmisser' | 'foedenavne'>) => ({
  sammeSom: svar.samme_som.map((k) => ({ alias: String(k.alias), canonical: String(k.canonical) })),
  postRows: svar.postmarkeringer,
  adelsnavne: byggLinjeAdelsnavne(svar.adelsnavne.fakta, svar.adelsnavne.konklusioner, svar.adelsnavne.paastande),
  skilsmisser: byggSkilsmisser(svar.skilsmisser.fakta, svar.skilsmisser.konklusioner, svar.skilsmisser.paastande),
  foedenavne: byggFoedenavne(svar.foedenavne.fakta, svar.foedenavne.konklusioner, svar.foedenavne.paastande),
});

// Svarets rækker i den form, modellens bygger tager; samme felter som loadModel giver den.
export const modelRaekker = (svar: Omit<KredsRaekker, 'version' | 'person_id'>): ModelRaekker => ({
  persons: svar.personer,
  members: svar.familiemedlemmer,
  boern: new Set(svar.personer.filter((p) => p.er_barn).map((p) => String(p.id))),
  extIds: svar.koordinater.map(coordinateRowToExtId),
  lineageRows: svar.linjer,
  schemes: svar.skemaer,
  schemeEntries: svar.skemaindgange,
  schemeMappings: svar.skemalinjer,
  sources: svar.kilder,
  ...evidensRaekker(svar),
  foraeldreUkendt: null, // kun stamtræet bruger den
});

// null: kontrollen afviste en sammenlagt person i kredsen. Om resten af kredsen så foldes rigtigt, ved kun den fulde model.
export function bygKreds(sb: Sb, svar: KredsRaekker): KredsModel | null {
  const bygget = bygModel(modelRaekker(svar), { collapse: true });
  if (bygget.karantaene.length) return null;
  const { persons: _alle, ...familie } = bygget.model;
  const id = String(svar.person_id);
  const fokusId = familie.canonicalIdById?.[id] ?? id;
  return { ...familie, fokusId, loadGeo: () => hentKredsGeo(sb, bygget, fokusId) };
}

const grundFor = (fejl: unknown): KredsGrund =>
  erUkendtFunktion(fejl) ? 'ukendt-funktion' : (fejl as { code?: unknown } | null)?.code === '22023' ? 'over-loft' : 'fejl';

// Kaster aldrig. findesIkke: ingen synlig person med det id (svaret siger ikke, om hun er skjult). tidlig: startfilens svar (tidligKreds.ts), hvis der er
// et; det tolkes som databasens eget, og null betyder, at der spørges her.
export async function hentKreds(sb: Sb, id: string, tidlig: Promise<TidligtSvar | null> | null = null): Promise<KredsSvar> {
  if (!/^\d+$/.test(id)) return { findesIkke: true };
  const fuld = (grund: KredsGrund, detalje?: unknown): KredsSvar => {
    console.warn(`[kreds] ${id}: bruger den fulde model (${grund})`, ...(detalje === undefined ? [] : [detalje]));
    return { brugFuld: true, grund };
  };
  try {
    // Id'et som tekst: et bigint over 2^53 må ikke gå gennem Number().
    const { data, error } = (tidlig ? await tidlig : null) ?? await sb.rpc('public_person_kreds', { p_person_id: id });
    if (error) return fuld(grundFor(error), error);
    if (data === null) return { findesIkke: true };
    const svar = data as KredsRaekker;
    if (svar.version !== VERSION) return fuld('ukendt-version', (svar as { version?: unknown }).version);
    const kreds = bygKreds(sb, svar);
    return kreds ? { kreds } : fuld('afvist-gruppe');
  } catch (e) {
    return fuld('fejl', e);
  }
}
