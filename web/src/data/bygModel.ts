// Rækker ind, visningsmodel ud: alle byggetrin mellem databasen og Model (persons + unions + parentChild → buildModel og lagene ovenpå).
// Ren og uden databasekald, så hele slægten (model.ts) og én persons kreds (kreds.ts) går gennem præcis de samme trin (#622 trin 4, del B).
// Rolle-vokab: partner = forælder-par, barn = blodslægt.
import {
  boernIder, buildGenCoords, buildModel, buildParentsUnknown, byggBogNr, byggFamilier, byggPostMarkeringer, collapseSameAs, EMPTY_GEO, fmtVisningsAar,
  kanoniskeFoedenavne, livsdatoFelter, medMedlemmerUdenLinje, personVisningsnavn, slaegtsnavnePrSlaegt, slaegtsrodensNavn,
  type CollapseResult, type ForaeldreUkendtRaekker, type LinjeAdelsnavne, type QuarantineNote, type RawPostMarkering, type Skilsmisser,
  type SlaegtMedlemRaekke, type SlaegtPersonRaekke, type UdenLinjeRaekke,
} from '@daa/core';
import { buildLineage, stamtavleSkemaOpslag } from './lineage';
import { buildSources } from './sources';
import { byggLinjeRaekker } from './linjeRaekker';
import { byggUdgaveAar, byggUdgaveModel } from './udgaver';
import { byggErStamtavle } from './stamtavleKilder';
import { normalizeKoen, type AppPerson, type Db, type Model, type RawExtId, type RawLineageContext, type RawLineageScheme, type RawLineageSchemeEntry, type RawLineageSchemeEntryLineage, type RawSource, type SameAsEdge } from './types';

export type ModelPersonRaekke = SlaegtPersonRaekke;
export type ModelMedlemRaekke = SlaegtMedlemRaekke;
export type { ForaeldreUkendtRaekker };

// Rækkefølgen i listerne betyder noget: flere trin lader den første vinde. Den er databasens (se loadModel og public_person_kreds).
export type ModelRaekker = {
  persons: ModelPersonRaekke[];
  members: ModelMedlemRaekke[];
  // Hvem er barn i en familie (»Unavngivet barn«)? Udeladt = afgøres af members; kredsen ved det også om dem, hvis familie ikke er med.
  boern?: ReadonlySet<string>;
  extIds: RawExtId[];
  lineageRows: RawLineageContext[];
  schemes: RawLineageScheme[];
  schemeEntries: RawLineageSchemeEntry[];
  schemeMappings: RawLineageSchemeEntryLineage[];
  sources: RawSource[];
  ugifteFamilier?: readonly (number | string)[];
  sammeSom: SameAsEdge[];
  postRows: RawPostMarkering[];
  adelsnavne: LinjeAdelsnavne;
  skilsmisser: Skilsmisser | null; // null = ukendt
  foedenavne: Record<string, string>; // rå person-id'er
  foraeldreUkendt: ForaeldreUkendtRaekker | null; // null = ikke hentet
  udenLinje?: UdenLinjeRaekke[]; // slægtens medlemmer uden linje; mangler fra en ældre database og fra tabelvejen (slaegtTabeller.ts)
};

// collapsed er sammenfoldningen, som geo-laget også bygger på. karantaene: grupper, kontrollen afviste (de vises hver for sig).
export type BygModelSvar = { model: Model; collapsed: CollapseResult; karantaene: QuarantineNote[] };

export function bygModel(r: ModelRaekker, { collapse }: { collapse: boolean }): BygModelSvar {
  // Barn uden navn vises som »Unavngivet barn« (#388); erBarn ud fra family_member, ikke et fast id.
  const boern = r.boern ?? boernIder(r.members);
  const appPersons: AppPerson[] = r.persons.map((p) => ({
    id: String(p.id),
    // Fallback til visning_navn er MIDLERTIDIG kompat (spec §4.9) — visning_fuldt_navn er NULL
    // for personer der endnu ikke er regenereret efter udledt-slægtsnavn-backfillen.
    name: personVisningsnavn(p, boern.has(String(p.id))),
    // born/died, spændene og teksterne: samme læsning som forside-filens Vercel-funktion (#607 pkt 1c).
    ...livsdatoFelter(p.visning_foedt, p.visning_doed),
    floruit: p.visning_floruit ?? null,
    years: fmtVisningsAar(p.visning_foedt, p.visning_doed, p.visning_floruit),
    title: p.visning_titel ?? '',
    fornavne: p.visning_navn ?? null,
    bio: '',
    privat: Boolean(p.privat),
    levende: Boolean(p.levende),
    koen: normalizeKoen(p.koen),
  }));

  // koen pr. person — bruges KUN til at afgøre forælder-rækkefølge nedenfor (ordinal er
  // ægteskabs-nummer, ikke far/mor-markør; to forældre i samme familie har typisk begge
  // ordinal=1 for deres respektive første ægteskab, så en ordinal-sortering er vilkårlig).
  const koenById: Record<string, string | null> = {};
  appPersons.forEach((p) => { koenById[p.id] = p.koen ?? null; });

  // Familie-medlemmer → unions (partner × partner) + parentChild (partner → barn).
  const { unions, parentChild } = byggFamilier(r.members, koenById, r.ugifteFamilier);

  const rawDb: Db = { persons: appPersons, unions, parentChild };

  // samme_som-collapse FØR buildModel: fold flere person-rækker der er samme fysiske person til
  // ÉN kanonisk post (spec 2026-07-02). Kun afklarede identiteter foldes; konflikter karantæneres.
  const extMap = new Map(r.extIds.map((x) => [String(x.person_id), { linje: x.linje, nr: x.nr, nr_label: x.nr_label ?? null }]));
  // Udgaven pr. person-række (byggUdgaveModel), så sammenfoldningen kan sige, hvilken udgave der nævner hvilken
  // forælder, når udgaverne er uenige (collapseSameAs, udgaveUenig).
  const udgaveModel = byggUdgaveModel(r.sources, r.extIds);
  const udgaveAarForPersonRaekke = byggUdgaveAar(appPersons.map((p) => p.id), r.sources, r.extIds, unions);
  const collapsed = collapseSameAs(rawDb, collapse ? r.sammeSom : [], extMap, udgaveModel.udgaveForPersonRaekke, udgaveAarForPersonRaekke);
  const canon = collapsed.canonicalIdById;
  const skema = { schemes: r.schemes, entries: r.schemeEntries, mappings: r.schemeMappings };
  const pu = r.foraeldreUkendt;

  const model: Model = {
    ...buildModel(collapsed.db),
    lineage: medMedlemmerUdenLinje(buildLineage(r.extIds, r.lineageRows, canon, skema, r.sources), r.udenLinje, canon),
    sourcesBy: buildSources(r.extIds, r.sources, canon, stamtavleSkemaOpslag(skema)),
    linjeRaekkerBy: byggLinjeRaekker(r.extIds, r.sources, canon, skema),
    canonicalIdById: canon,
    // Review 37 M11: redaktionens fold-prognose skal se det rå grundlag (ægteskaber + alle forældrekanter).
    ...(collapse ? {} : { grundlagDb: rawDb }),
    ...udgaveModel,
    udgaveAarForPersonRaekke,
    postMarkeringer: byggPostMarkeringer(r.postRows),
    // Geo-lag: starter TOMT (review 27 P3, "lazy geo-kæde") — steder og stedfakta hentes først ved første kort-brug (loadGeo).
    geo: EMPTY_GEO,
    genCoordsByPerson: buildGenCoords(r.extIds, r.lineageRows, canon),
    bogNrBy: byggBogNr(r.extIds, canon, byggErStamtavle(r.lineageRows, r.schemes)),
    ...(pu ? { parentsUnknownByPerson: buildParentsUnknown(pu.facts, pu.conclusions, pu.assertions, pu.citations, canon) } : {}),
    adelsnavne: r.adelsnavne,
    // Slægtsrodens navn (»Reventlow«) til statuslinjens »gift … af …« for ingifte uden linjens adelsnavn — som mobilen.
    slaegtsnavn: slaegtsrodensNavn(r.lineageRows),
    slaegtsnavne: slaegtsnavnePrSlaegt(r.lineageRows),
    presensSlaegter: [...new Set(r.schemes.filter((s) => s.kind === 'presensliste').map((s) => String(s.slaegt_id)))],
    skilsmisser: r.skilsmisser,
    foedenavne: kanoniskeFoedenavne(r.foedenavne, canon),
  };
  // Påfør proveniens på de foldede kanoniske personer (til badge i detalje-panelet).
  for (const [id, prov] of Object.entries(collapsed.mergedFrom)) {
    if (model.byId[id]) model.byId[id].mergedFrom = prov;
  }
  return { model, collapsed, karantaene: collapsed.quarantined };
}
