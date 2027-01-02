export * from './generations';
export * from './getAll';
export * from './collation';
export * from './mentions';
export * from './fields';
export * from './embedeOrden';
export * from './livsdatoFelter';
export * from './pickPreferredBio';
export * from './bioVersions';
export * from './relationship';
export * from './collapseSameAs';
export { leveaarForGruppe } from './leveaarGruppe';
export type { LivsRaekke } from './leveaarGruppe';
export { datoRaekke, erLaesefejl, INTERNE_ID_NOEGLER, LAESER_TEKST, laeserVirkning, maalForBedreOplysning, medNyPaastand, ogsaaPaaSiden, sesPaaSiden, TEKST_DATO_TYPER, visningsFaktum } from './redaktionSvar';
export type { BedreMaal, LaeserVirkning, NyPaastand } from './redaktionSvar';
export * from './placementCoordinates';
export { FAKTA_UDELADT, VURDERING_FORKLARING, buildPersonFacts } from './personFacts';
export type { PublicPersonFactRow, PersonFactSource, PersonFactStatement, PersonFactView } from './personFacts';
export { REDAKTION_UNDTAGET, egneKilderFraSvar, erRedaktionens, kildeopslagIder } from './redaktionensOplysning';
export type { PaastandMedCitationer, RedaktionensKilde } from './redaktionensOplysning';
export { byggUdgaveFakta, ogsaaSomTekst, redaktionensPaaSiden, stedForFaktaFraRaekker, udgaveForRaekker, udgaverKunMedStedfakta, udgaverMedFakta } from './editionFacts';
export type { KunIUdgave, OgsaaSom, RedaktionensOplysning, StedForFakta, StedForFaktum, StedRaekke, Udgave, UdgaveFaktaInput, UdgaveFaktaLinje, UdgaveFaktaVisning, UdgaveNote } from './editionFacts';
export { byggRedaktionsLinjer } from './redaktionsLinjer';
export type { RedaktionsLinje, Rettemaal, StedMaal } from './redaktionsLinjer';
export * from './editionSelector';
export * from './factEquality';
export { erRelativDato, oploesRelativDato } from './relativeDates';
export type { OploesValg } from './relativeDates';
export { visDato } from './visDato';
export * from './sammeSomPreflight';
export * from './buildFamilyGraph';
export * from './familieArter'; // egen fil: kun redaktionen bruger den, så den ikke fylder i læserens startpakke
export * from './eraAdvarsel'; // egen fil: kun redaktionen bruger den
export * from './familier';
export * from './buildGeo';
export * from './tomGeo';
export * from './stedEtiket';
export * from './stedRelativ';
export * from './stedForenelighed';
export * from './aarSpaend';
export * from './geoSelectors';
export * from './kortSteder';
export * from './udsnit';
export * from './landsdele';
export * from './kortvalg';
export * from './kortHistorie';
export * from './buildModel';
export * from './tree';
export * from './slaegtledVisning';
export * from './navnevarianter';
export * from './matchUdgaver';
export * from './kildeProveniens';
export * from './linjeVisning';
export * from './slaegtsrod';
export * from './slaegter';
export * from './slaegtsregister';
export * from './slaegtsvisning';
export * from './forsideSlaegter';
export * from './slaegtslinjevalg';
export * from './entityDescriptions';
export * from './presensLabels';
export * from './presensListe';
export * from './ocrKvalitet';
export * from './physicalPersonIds';
export * from './familieKilder';
export * from './vielse';
export * from './skilsmisse';
export * from './recordLabel';
export { KONFIDENS_VALUES, KONFIDENS_RANK } from './types';
export type {
  RawExtId,
  RawLineage,
  RawSource,
  LineageContext,
  RawLineageContext,
  RawLineageScheme,
  RawLineageSchemeEntry,
  RawLineageSchemeEntryLineage,
  SlaegtRef,
  LineageRef,
  LineageSchemeEntryRef,
  EntityDescription,
  CoatOfArmsAssociation,
  RawEstate,
  RawPlace,
  RawFact,
  Union,
  ParentChild,
  UdgaveUenig,
  Koen,
  Konfidens,
  AppPerson,
  Db,
  SameAsEdge,
  Provenance,
  QuarantineNote,
  CollapseResult,
  ModelPerson,
  ModelIndexes,
  Model,
  FamilieModel,
  Lineage,
  SourceRef,
  LinjeEntry,
  GeoKind,
  GeoPoint,
  Geo,
  AarSpaend,
  Periode,
  GeoDato,
  GeoEjerskab,
} from './types';
export * from './b6Note';
export * from './bogensOrden';
export * from './kunIAeldreUdgave';
export * from './personNavn';
export { fornavneFoerFoedenavn, sammeSlaegtsnavn, slutterPaaSlaegtsnavn, udenSlaegtsnavnTilSidst } from './slaegtsnavn';
export { ADELS_TITLER, ADELS_RANG, adelsRang, erAdelsTitel, feminiserTitel } from './adelsTitler';
export { adelsnavnForLinjer, byggLinjeAdelsnavne, formelNavneform, lineageIdAfNoegle, personensAdelsnavn } from './adelsnavn';
export type { LinjeAdelsnavne } from './adelsnavn';
export * from './navneformer';
export { byggFoedenavne, kanoniskeFoedenavne } from './foedenavn';
export * from './sletVej';
export * from './mediaVisning';
export * from './embedeEtiket';
// Ikke `export *`: søgningen har allerede en GodsRaekke (soeg.ts).
export { godsLinjer, samlEmbeder } from './embeder';
// 6e-projektionen (linjer, udgaver, kilder) — flyttet fra web/src/data (mobil-paritet, batch 3).
export * from './lineage';
export * from './linjeRaekker';
export * from './udgaver';
export * from './postMarkeringer';
export * from './stamtavleKilder';
export * from './sources';
export * from './kunIAeldre';
export * from './ingenPostI';
// Familieblokken i bogens rækkefølge — flyttet fra web/src/data (mobil-paritet, batch 6).
export * from './modelTraversering';
export * from './konfTekst';
export * from './fokusTrae';
export * from './stortTrae';
export * from './stortTraeTekst';
export * from './udgaveUenig';
export * from './faktaVisning';
// Slægtskab som kontekst over navnet og »Er vi i familie?«-teksterne — flyttet fra web/src/data (mobil-paritet, batch 7).
export * from './slaegtskab';
export * from './sammeSomRetning';
export * from './skriveFejl';
// Billedernes lagerstier og filformat (#860 R39-21).
export * from './mediaPaths';
export * from './udgaveArbejdsliste';
export * from './estates';
export * from './ejerforhold';
export * from './omSlaegten';
export * from './godserIUdgave';
export * from './statuslinje';
export { hofTitel } from './titelAlgoritme';
// Besiddelsens ejerrække og ejertal — flyttet fra web/src/data (mobil-paritet, bid 9).
export * from './ejerraekke';
export * from './personGodser';
// Søgningens match, levetid, filtre og stavemåder — flyttet fra web/src/data/soeg.ts (mobil-paritet, bid 9).
export * from './soeg';
export * from './stamtraeFokus';
// #600: blød bindestreg + mellemrum fra PDF'ens orddeling samles i visningen.
export * from './orddeling';
export * from './vaabenOversigt';
// Kortredaktøren (#602): koordinat-tekst og effektivt punkt (eget eller lånt fra forælderen).
export * from './koordinat';
export * from './effektivKoordinat';
export * from './skygge';
export * from './fortrydelse';
export * from './historikTekst';
export * from './slaegtSamlet';
// Besked om fejl hos en læser (#820 R38-34): hvad der må sendes, og serverens kontrol af det.
export * from './fejlmelding';
// Databasens felter som typer (#860 R39-22), lavet af schema.sql.
export type { Database, Json, RpcNavn } from './databaseTyper';
export * from './dbId';
export * from './redaktionLaes';
