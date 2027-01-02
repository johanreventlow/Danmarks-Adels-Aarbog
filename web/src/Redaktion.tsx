// Redaktør-arbejdsbord (web) — port af design/project/Reventlow-redaktion.dc.html.
// Tre paneler: entitets-nav · record-liste · editor. Person-editoren redigerer evidens-laget
// (konklusion ← oplysninger) via de rigtige red_*-RPC'er; generiske entiteter foreslås til
// staging (red_suggest). Øvetilstand viser, hvad der ville ske; ellers skriver den (redaktøren starter uden). Pixel-tro mod designet,
// men struktur er ren React (ikke prototypens DCLogic).
import { Fragment, useCallback, useEffect, useId, useMemo, useRef, useState } from 'react';
import { navigate, saetNavigationsvagt, usePath } from './router';
import { forladSikkert as forladUgemt, ugemteLinjer, ugemtVagt, useMeldGemt, useUgemt } from './data/ugemt';
import { Link } from './Link';
import { personPath, redaktionPersonPath, redaktionSamletPath } from './data/nav';
import { sammeSomEtiket } from './data/sammeSom';
import { useSlaegtsliste } from './data/useSlaegter';
import { IkkeUdgivet } from './components/IkkeUdgivet';
import { SammenlignUdgaver, rydSammenlignCache } from './components/SammenlignUdgaver';
import { FeedStyring } from './components/FeedStyring';
import { signIn, signOut, currentSession, onAuthChange, loginFejlTekst, type RedSession } from './data/auth';
import {
  buildTidslinje, fetchHaendelserForPerson, fetchStoriesForPerson, storyPrefillFraPost, fetchPersonEvidence, fetchNarrativer, fetchSources, fetchLineages,
  fetchPersonFamilie, fetchPersonRelationer, fetchSammeSomLinks, fetchSammeSomPar, fetchRedPersonMedia, fetchRedObjectMedia, fetchForaeldreUkendtMarkering, type RedPerson, type PersonEvidence,
  type FeltEvidens, type Oplysning, type EntityRecord, type PersonFamilie, type PersonRelation, type SammeSomLink,
  type HaendelsePost, type StoryPost, type TidslinjePost, type PersonNarrativ, type SourceRow, type LineageRow, type PersonMedia, type ForaeldreUkendtMarkering, SLAEGT_SUBJEKT_ID,
  fetchVaabenEjere, fetchHoererUnder, sorterHoererUnder, type HoererUnder,
  fetchForaeldreSlot, fetchBarnFamilie, type ForaeldreSlot, type BarnFamilie,
  fetchMediaBibliotek, fetchMediaAnvendelse, fetchUdrensPreview, formatMedieAlder, fetchPersonNarrativeRecords, type MediaBibliotekPost, type MediaAnvendelse, type MedieKoe, type UdrensPreview,
} from './data/redaktionRead';
import { initialOf, FAMILIE_ARTER, STANDARDSLAEGT, filterlinjerUnderSlaegt, linjerTilTekst, linjevalg, medSynligeSlaegter, slaegtsroedder, slaegtIdAfNoegle, type LaeserSlaegt, GRADE_FORAELDER_UKENDT, GRADE_INGEN_FORBINDELSE, MEDIA_SLAGS, MEDIA_SLAGS_STANDARD, eksisterendeMedierTilValg, foldePrognose, foretrukketMedieSlags, insertAt, makeToken, mediaSlagsLabel, normaliserOcrDato, fortrydValg, type HistorikSaet, prognoseGrundlag, kanFortrydesTekst, UDEN_NAVN, kildefeltTekst, type OcrFelt, type SameAsEdge, type PersonKvalitetsarkRow } from '@daa/core';
import { loadModel } from './data/model';
import type { Model } from './data/types';
import { submitChange as sendAendring, describeCall, erAlleredeFortrudt, erFortrydKonflikt, fortrydFejlTekst, FORTRYD_IKKE_HERFRA, oversaetFejl, planCall, resumeMediaUpload, DATE_FELT, FELT_FAKTATYPE, TEKST_DATO_FELT, harSendt, type Change, type RpcCall } from './data/redaktionWrite';
import { SkriveKvittering, byggKvittering, kvitteringFraSvar, medTabtSvar, type Kvittering, type KvitteringPost } from './components/SkriveKvittering';
import { tekniskKald } from './data/aendringTekst';
import { Dialog } from './components/kortredaktoer/Dialog';
import { byggOcrPaastand, kanRetteLaesefejl, laesefejlStartvaerdi } from './data/ocrPaastand';
import { HistorikPanel } from './components/HistorikPanel';
import { kildeAf } from './data/kildeAf';
import { useFortryd, type FortrydUdfald } from './components/useFortryd';
import { GodsRedigering } from './components/GodsRedigering';
import { VaabenEjere } from './components/VaabenEjere';
import { StedPlacering, type StedOnske } from './components/kortredaktoer/StedPlacering';
import { OPRET_PERSON_NOEGLE, OpretPersonDialog, type OpretPersonInput } from './components/OpretPersonDialog';
import { FamilieArkVisning } from './components/FamilieArkVisning';
import { aarstalslinjer, type AarstalsGrundlag } from './redaktion/aarstalstjek';
import { fetchFamilieArk, tvillinger as findTvillinger, type FamilieArk } from './data/familieArk';
import { LevendeKnap } from './components/LevendeKnap';
import { PersonNarrativeRecordEditor, kildepostNoegle, recordId as kildepostId, type NarrativFokus } from './components/PersonNarrativeRecordEditor';
import type { HistorikType } from './data/historik';
import {
  fetchPersonKvalitetsark, fetchPersonKvalitetsarkRaekke, fetchOcrHistorik, retOcrFelt, oversaetOcrFejl, type OcrHistorikEntry,
} from './data/personKvalitetsark';
import { usePersonListe } from './usePersonListe';
import { useSmalSkaerm } from './useSmalSkaerm';
import { PanelGraense } from './components/PanelGraense';
import { PersonKvalitetsark } from './components/PersonKvalitetsark';
import { OcrKildepanel, type RetOcrFeltInput } from './components/OcrKildepanel';
import { createStorySaveGuard, saveStoryWithSources, storySaveClosesEditor } from './data/storySave';
import { buildVariants, type BuiltVariants } from './data/mediaUpload';
import {
  decideMediaDedup, deriveMediaDedupTarget, ensureExistingMediaLinked,
  executeMediaDedupResume, fetchExistingMediaBySha, fetchMediaLinked, mediaDetailRoute,
  type MediaDedupHit, type MediaDedupTarget,
} from './data/mediaDedup';
import { executeMediaMerge, fetchMediaMergeRelationEvidence, findMediaMergeCandidates, mediaMentionFingerprint, sortMediaForQueue } from './data/mediaMerge';
import { executeUdrens } from './data/mediaUdrens';
import { GemtUdenSvarFejl, LoggetUdFejl, UafklaretFejl, hentMinHandling, nyHandling, skriveFejlTitel, taalTabtSvar } from './data/handling';
import { executeDaekKildetekst, executePurgeOprydning, executeRensNavnILog, executeSletHelt, purgeStorage } from './data/personPurge';
import { SletPersonDialog } from './components/SletPersonDialog';
import { Skrivemaader } from './components/Skrivemaader';
import { SkiftStedDialog } from './components/SkiftStedDialog';
import { SlettedePersoner } from './components/SlettedePersoner';
import { PersonPurgeUdbakke } from './components/PersonPurgeUdbakke';
import { withUrl, fetchMediaFakta, type MediaFakta } from './data/media';
import { supabase } from './supabase';
import { buildBrowse } from './data/browse';
import { HENTES_SOM_LISTE, familieRaekker, filtrer, hentRaekker, personRaekker, postRaekker, bogPladser, soegRaekker } from './data/redaktionLister';
import { kanoniskeLinjerPrPerson } from './data/lineage';
import { initials } from './data/format';
import { NarrativRenderer } from './components/NarrativRenderer';
import { Lightbox } from './components/Lightbox';
import { MediaDetaljeOverlay, MEDIA_FAKTA_ETIKET } from './components/MediaDetaljeOverlay';
import { UgemtDialog } from './components/UgemtDialog';
import { bekraeftLinje, bekraeftUgemt, spoergKunForRedaktionen, useBekraeft, type BekraeftValg } from './components/BekraeftDialog';
import { KildepersonaKo } from './components/KildepersonaKo';
import { DatoHint, datoPayload as bygDatoPayload, harEgetDatofelt } from './components/DatoHint';
import { OpretKildeContext, type NyKildeInput } from './components/NyKilde';
import { KildeFelt, TOM_KILDE, datoForstaaet, kildeFejlTekst, kildeTilAendring, kildeValgKlar, sammeKilde, type KildeValg } from './components/KildeFelt';
import { FELT_DEFS, EKSTRA_FELT_DEFS, FAKTATYPER_MED_STED } from './data/redaktionFelter';
import { T } from './theme';
import { SignedImg } from './components/SignedImg';
import { STORY_DATO_KVALIFIKATORER } from './data/datoKvalifikatorer';
import { laesRetMaal, tilbageSti } from './data/retAdresse';
import { erOevende, glemRet, huskOeve } from './components/ret/useRetTil';
import { SamletPerson, type Gemt, type SamletKontrakt } from './redaktion/SamletPerson';
import { findGruppe } from './redaktion/samletData';
import { useAndrePoster } from './redaktion/andrePosterData';
import { FamiliePaaAndrePoster, PostensAarbog } from './redaktion/AndrePoster';
import { laesAdresse, parseRedaktionPath, redaktionPath, skrivAdresse } from './redaktion/adresse';
import { ForaeldreListe } from './redaktion/ForaeldreListe';
import { useForaeldreMangler } from './redaktion/useForaeldreMangler';
import { husketListe, huskListe } from './redaktion/listeRaekkefoelge';
import { Ramme } from './redaktion/Ramme';
import { Overblik } from './redaktion/Overblik';
import { Soegning } from './redaktion/Soegning';
import { PostListe } from './redaktion/PostListe';
import { PostNavigation } from './redaktion/PostNavigation';
import { useKolonner } from './redaktion/useKolonner';
import { FORAELDRE_MAERKE, slagsFor, type ListeRaekke } from './redaktion/slags';
import { useListeAdresse } from './redaktion/useListeAdresse';
import { TilfoejEmbede } from './redaktion/svar/EmbedeForm';
import { aendrerSamletModel, fortrydelseAendrerSamletModel, useSamletModel } from './redaktion/useSamletModel';

const MEDIA_RETTIGHED_STATUS = ['ukendt', 'public_domain', 'licenseret', 'tilladelse_givet', 'begraenset', 'spaerret'] as const;
type StoryDraft = {
  storyId: number | null; titel: string; tekst: string; privat: boolean;
  haendelseId: number | null; dateMin: string; dateMax: string;
  dateQualifier: string; dateRaw: string;
  kilder: { sourceId: number; side: string }[];
};
const storyUdkastFra = (story: StoryPost): StoryDraft => ({
  storyId: story.id, titel: story.titel ?? '', tekst: story.tekst, privat: story.privat,
  haendelseId: story.haendelseId, dateMin: story.dato.min ?? '', dateMax: story.dato.max ?? '',
  dateQualifier: story.dato.qualifier ?? '', dateRaw: story.dato.raw ?? '',
  kilder: story.kilder.map((k) => ({ sourceId: k.sourceId, side: k.side ?? '' })),
});
// Det, en åben historie sammenlignes med. kilder: null = historien er gemt, men ikke kilderne: de er ugemte, uanset om
// redaktøren har rørt dem (en forudfyldt kilde er netop ikke rørt), og uanset hvad serveren har.
type StoryStart = Omit<StoryDraft, 'kilder'> & { kilder: StoryDraft['kilder'] | null };
// Nye data til en åben historie: de felter, redaktøren har ændret siden start, bliver stående; resten følger serveren.
const medNyeStoryData = (udkast: StoryDraft, start: StoryStart, ny: StoryDraft): StoryDraft => Object.fromEntries(
  (Object.keys(ny) as (keyof StoryDraft)[]).map((k) => [k, JSON.stringify(udkast[k]) === JSON.stringify(start[k]) ? ny[k] : udkast[k]])) as StoryDraft;
const GENERELT = `Generelt om ${STANDARDSLAEGT.navn}`; // den eneste slægt, hvis indledning kan skrives her

function SlaegtOverskrift({ slaegt }: { slaegt: LaeserSlaegt }) {
  return (
    <div role="heading" aria-level={3} style={{ display: 'flex', alignItems: 'center', gap: 8, padding: '12px 10px 4px', fontFamily: T.sans, fontSize: 13, fontWeight: 600, color: T.ink }}>
      {slaegt.navn}{slaegt.ikkeUdgivet && <IkkeUdgivet />}
    </div>
  );
}

type NarrativUdkast = { tekst: string; privat: boolean; side: string };
const TOMT_NARRATIV: NarrativUdkast = { tekst: '', privat: false, side: '' };
const narrativUdkastFra = (n: PersonNarrativ | null | undefined): NarrativUdkast =>
  ({ tekst: n?.tekst ?? '', privat: n?.privat ?? false, side: n?.side ?? '' });
const TOM_MEDIAFORM = { slags: MEDIA_SLAGS_STANDARD as string, titel: '', kunstner: '', datering: '', rettighederStatus: 'ukendt', maaPubliceres: false };
type MediaDedupState = {
  existing: MediaDedupHit; built: BuiltVariants; target: MediaDedupTarget | null; alreadyLinked: boolean;
};
// Det, der står på en række i Embeder & godser i stedet for krydset.
type Beskyttet = { chip: string; tekst?: string; handling?: React.ReactNode };
// Forklaringen ved en række, der er læst ud af bogen (hverv/godser): ingen fjern-handling, kun rettelse.
const BOGENS_UDSAGN = { chip: 'Fra bogen', tekst: 'Bogens udsagn slettes ikke. Er det læst forkert, rettes det.' };
// Kunne bogens påstande ikke slås op, kan rækken hverken påstås fra bogen eller fjernes (sikker standard).
const KILDE_UKENDT = { chip: 'Kilden kunne ikke kontrolleres', tekst: 'Rækken kan ikke fjernes, før kilden er kontrolleret.' };
const OPRETTELSE_FORTRUDT = 'Posten findes ikke længere: oprettelsen er fortrudt.';
const feltEtiket = (felt: string) => [...FELT_DEFS, ...EKSTRA_FELT_DEFS].find(([k]) => k === felt)?.[1] ?? felt;
// Nøgler i registret over ugemte formularer (data/ugemt.ts).
const oplysningNoegle = (assertionId: number) => `oplysning:${assertionId}`;
const tilfoejNoegle = (factId: number) => `oplysning:tilfoej:${factId}`;
const nyOplysningNoegle = (pid: string, felt: string) => `oplysning:ny:${pid}:${felt}`;
const laesefejlNoegle = (assertionId: number) => `oplysning:laesefejl:${assertionId}`;
const historieNoegle = (storyId: number | null) => `historie:${storyId ?? 'ny'}`;
const uploadNoegle = (nr: number) => `upload:${nr}`;
type Godsliste = 'estate' | 'majorat';
const NY_UDGAVE_NOEGLE = 'narrativ:ny-udgave';
// Et fieldset uden eget udseende: låser alle felter i én formular, mens den gemmes.
const FELTGRUPPE = { border: 0, padding: 0, margin: 0, minWidth: 0 } as const;
const foraeldetBjaelke: React.CSSProperties = { position: 'sticky', top: 0, zIndex: 5, display: 'flex', alignItems: 'center', gap: 12, padding: '9px 18px', background: T.surfaceGround, borderBottom: `1px solid ${T.danger}`, color: T.danger, fontSize: 13 };
const FEJLAGTIG_KOPI = 'Er det en fejlagtig kopi, kan oprettelsen fortrydes i godsets historik.';
// Forklaringen ved en række i Embeder & godser. Kun 'ingen' har et kryds; et gods, redaktionen selv har tilføjet, får
// desuden kilden og »Træk tilbage« (godsRaekke).
const beskyttelse = (r: PersonRelation): Beskyttet | undefined => {
  if (r.oprindelse === 'ingen') return undefined;
  if (r.oprindelse === 'redaktion') return { chip: 'Tilføjet af redaktionen' };
  return r.oprindelse === 'bog' ? BOGENS_UDSAGN : KILDE_UKENDT;
};
// Siderne, der har et historikpanel (historikAfsnit); »Se historik« i kvitteringen går kun dertil.
const HISTORIK_SIDER = new Set(['person', 'estate', 'majorat', 'family', 'slaegt', 'arms', 'media']);
const OEVET_FORTRYDELSE = 'Øvetilstand: ville fortryde ændringen. Intet er gemt.';
/**
 * Posten, kvitteringens »Se historik« går til: den, der var åben, da skrivningen begyndte. En oprettelse går til den nye
 * post, en sammenlægning til den, der er tilbage; en sletning (også af et sted) og en ny kilde har ingen. På en side uden panel (en arbejdskø) bruges ændringens person eller gods.
 */
function kvitteringsPost(change: Change, result: unknown, sted: KvitteringPost | undefined): KvitteringPost | undefined {
  if (change.art === 'opretVaaben') return result != null ? { entity: 'arms', id: String(result) } : undefined;
  if (change.art === 'opretPerson' || change.art === 'opretEstate' || (change.art === 'uploadMedia' && change.subjektType === 'media')) {
    return result != null ? { entity: change.subjektType, id: String(result) } : undefined;
  }
  if (change.art === 'sletPerson' || change.art === 'sletSted' || change.art === 'opretKilde') return undefined;
  // Efter en sammenlægning findes det gamle gods ikke: historikken står på det, der er tilbage.
  if (change.art === 'sammenlaegEstate') return { entity: sted?.entity ?? 'estate', id: String(change.payload?.tilId) };
  if (sted) return sted;
  const { subjektType: entity, subjektId: id } = change;
  return (entity === 'person' || entity === 'estate') && id ? { entity, id } : undefined;
}

// Historikpanelets type og id som kvitteringens post.
const PANEL_ENTITY: Record<string, string> = { coat_of_arms: 'arms', lineage: 'slaegt' };
const panelPost = ({ type, id }: { type: string; id: number }): KvitteringPost =>
  ({ entity: PANEL_ENTITY[type] ?? type, id: type === 'slaegt' ? 'generelt' : String(id) });
// Change-arter der kan ændre et materiale-galleri (Slice 0h) — bruges til at afgøre om
// person-editorens/objekt-editorens medieliste skal genhentes efter et gemt kald.
const MEDIA_ARTER = new Set(['uploadMedia', 'opdaterMedia', 'genopretMedia', 'mediaRettigheder', 'mediaFakta', 'fjernMedia', 'sletRelation', 'sletMediaRelationUdenEvidens', 'tilknytMedia', 'erstatMediaFil', 'udrensMedia', 'saetPortraet', 'saetVaabenmaerke']);
// Generiske entiteter med et materiale-galleri (Slice 0h) — spejler mobiles HAR_MATERIALE.
const HAR_OBJEKT_MATERIALE = new Set(['estate', 'arms']);
// --- Tokens (fra designet) ---

// #552 (projektejeren 1/12): »Embeder & hverv« er fjernet — embeder rettes på personen.
const MANGE_FELT = new Set(['dekoration']);
// UI-entitetsnøgle → DB subjekt_type + primær-felt (til forslag via red_suggest). Eksplicit
// map, så UI-nøgler ('org','arms') ikke lækker rå til basen, der bruger fulde navne.
const ENTITY_DB: Record<string, { type: string; felt: string }> = {
  estate: { type: 'estate', felt: 'navn' },
  source: { type: 'source', felt: 'titel' },
  org: { type: 'organisation', felt: 'navn' },
  arms: { type: 'coat_of_arms', felt: 'blasonering' },
  narrative: { type: 'narrative', felt: 'tekst' },
  family: { type: 'family', felt: 'type' },
  majorat: { type: 'majorat', felt: 'navn' },
  media: { type: 'media', felt: 'titel' },
};
const konklusionAf = (f: FeltEvidens): Oplysning | undefined => f.oplysninger.find((o) => o.erKonklusion) ?? f.oplysninger[0];
// Eksporteret for testbarhed.
export { kildeAf };

// #389: databasens kildefejl (ERRCODE 22023) har formen »KILDE_<KODE>: <dansk tekst>«. Teksten (uden koden) vises ved
// kildefeltet; null = ikke en kildefejl (den går som før til det fælles panel).

// #389: KildeFelt-valget → ændringens kildefelter. Noten går altid som p_kilde_fritekst (citat_tekst); bog, trykt side og
// bogens ord / min vurdering kun med en valgt bog (data-laget udelader en tom side). Uden bog: fritekst som i dag.

// #389: »Ret« forudfylder bog og trykt side fra påstandens første citation med source_id, men aldrig valget bogens ord /
// min vurdering. Noten fra en fritekst-kilde (ingen bundet citation) eller fra redaktørens egen bundne citation (samme
// prøve som kildeAf: uforanderlig === false og kvalitet sat). En importeret citations citat_tekst er bogens ordlyd, og
// #388's scriptbundne rettelser (kvalitet NULL) gentager hele kildeangivelsen i citat_tekst — noten bliver tom (valg A).
function retKildeStart(o: Oplysning): KildeValg {
  const bundet = o.kilder.find((k) => k.sourceId != null);
  if (bundet) {
    const egen = o.uforanderlig === false && bundet.kvalitet != null;
    return { ...TOM_KILDE, sourceId: bundet.sourceId, sideTrykt: bundet.sideTrykt ?? '', note: egen ? bundet.citatTekst ?? '' : '' };
  }
  return { ...TOM_KILDE, note: o.kilder[0]?.citatTekst ?? '' };
}
// Medlemmer (ikke-redaktør) sender forslag via red_suggest, som kun bærer fritekst (spec: forslagskøen røres ikke). De
// beholder derfor fritekstfeltet fra før #389, og »Ret« forudfylder det med visningsstrengen som før.
const retFritekstStart = (o: Oplysning): KildeValg => ({ ...TOM_KILDE, note: kildeAf(o) === 'ingen kilde' ? '' : kildeAf(o) });

// Fritekst-kildefeltet fra før #389 (til medlemmer): kun noten bruges; uden bog sendes den som p_kilde_fritekst.
function FritekstKilde({ faktatype, skjult, vaerdi, onChange, placeholder, style }: {
  faktatype: string; skjult: boolean; vaerdi: KildeValg; onChange: (v: KildeValg) => void; placeholder: string; style: React.CSSProperties;
}) {
  const id = useId();
  return (
    <>
      <input value={vaerdi.note} onChange={(e) => onChange({ ...vaerdi, note: e.target.value })} placeholder={placeholder} aria-label="Kildeangivelse" aria-describedby={id} style={style} />
      <div id={id} style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 4 }}>{kildefeltTekst({ faktatype, kilde: 'ingen', skjult })}</div>
    </>
  );
}
// Kunne den gemte side ikke omregnes (side_trykt mangler, PDF-siden findes), siges det ved feltet, så længe redaktøren
// står på samme bog uden at have skrevet en trykt side — aldrig lydløst tab.
function sideAdvarsel(k: { sourceId: number | null; sideTrykt?: string | null; side?: string | null } | undefined, v: KildeValg): string | null {
  if (!k || k.sourceId == null || k.sideTrykt || !k.side) return null;
  if (v.sourceId !== k.sourceId || v.sideTrykt.trim() !== '') return null;
  return `Den gemte side (PDF ${k.side}) kunne ikke omregnes. Skriv den trykte side.`;
}

// Task 9b (personers OCR-kvalitetsark, integrationshalvdel): Liste/Kvalitetsark-visning for
// person-entiteten. Gemmes i localStorage, men kun genbrugt hvis værdien rent faktisk er en
// af de to gyldige — en tidligere/fremmed værdi (eller korrupt localStorage) falder tilbage
// til 'liste', som altid er tilgængelig (Global Constraints: "Alle personer" er first-class).
type PersonVisning = 'liste' | 'kvalitetsark';
const PERSON_VISNING_STORAGE_KEY = 'redaktion.personVisning';
function laesGemtPersonVisning(): PersonVisning {
  try {
    const v = window.localStorage.getItem(PERSON_VISNING_STORAGE_KEY);
    return v === 'kvalitetsark' ? 'kvalitetsark' : 'liste';
  } catch {
    return 'liste';
  }
}


// /redaktion kræver login (webredesign fase 0). Ydersiden tjekker sessionen og viser login-
// skærmen; Arbejdsbord monteres først, når der er en session. Så sker alle dets hentninger som den
// indloggede bruger — før blev de lavet anonymt ved mount og ikke gentaget efter login, så
// RLS-beskyttede rækker manglede, indtil siden blev genindlæst. 'tjekker' holdes adskilt fra
// »ikke logget ind«, så en redaktør ikke ser login-skærmen blinke, mens sessionen genskabes.
export default function Redaktion() {
  const [session, setSession] = useState<RedSession | null | 'tjekker'>('tjekker');
  const [sessionFejl, setSessionFejl] = useState('');
  // Den viste brugers id: null på login-skærmen, undefined mens sessionen tjekkes.
  const brugerRef = useRef<string | null | undefined>(undefined);
  // Den viste session som objekt: et logout og nyt login er en ny session, også for samme bruger.
  const vistRef = useRef<RedSession | null>(null);
  // Kun det nyeste opslag må sætte sessionen; et sessionsskift gør tidligere opslag forældede.
  const generationRef = useRef(0);
  // Har der stået et arbejdsbord, siden login-skærmen sidst blev vist? Så skal et logout udefra forklares.
  const varAabenRef = useRef(false);
  // Den, der selv trykkede »Log ud«, til Supabase melder SIGNED_OUT, eller et nyt login lykkes.
  const egetLogoutRef = useRef<string | null>(null);
  const loginIgangRef = useRef(false);
  // Bruger-id fra det seneste auth-event under eget login (undefined = ingen).
  const loginEventRef = useRef<string | null | undefined>(undefined);

  const vis = (s: RedSession | null | 'tjekker', fejl = '') => {
    const bruger = s === 'tjekker' ? undefined : s?.userId ?? null;
    if (bruger !== brugerRef.current) rydSammenlignCache();
    brugerRef.current = bruger;
    vistRef.current = s === 'tjekker' ? null : s;
    if (s !== 'tjekker') varAabenRef.current = s !== null;
    if (s !== null) egetLogoutRef.current = null; // login-skærmen forlades: det gamle logout må ikke skjule senere skift
    setSessionFejl(fejl);
    setSession(s);
  };
  const hentSession = () => {
    const gen = ++generationRef.current;
    currentSession().then((s) => { if (gen === generationRef.current) vis(s); }).catch((e) => {
      if (gen !== generationRef.current) return;
      console.warn('[redaktion] session-load fejlede:', e);
      vis(null, loginFejlTekst(e));
    });
  };
  // Sessionsskift uden for redaktionens eget login/logout: logout i en anden fane, udløb og brugerskift (#763).
  // Arbejdsbordet lukkes straks, også med ugemt tekst (projektejeren 20/12). Supabase sender også SIGNED_IN og
  // TOKEN_REFRESHED for SAMME bruger, bl.a. når fanen får fokus; de må intet ændre.
  useEffect(() => {
    hentSession();
    const afmeld = onAuthChange((event, userId) => {
      if (event === 'INITIAL_SESSION') return; // hentSession tager opstarten
      if (event === 'SIGNED_OUT') egetLogoutRef.current = null;
      if (loginIgangRef.current) { loginEventRef.current = userId; return; } // logInd afgør selv sit svar
      if (event === 'SIGNED_OUT' || userId === null) {
        generationRef.current++;
        // Efter eget »Log ud« står login-skærmen allerede; så er der intet at forklare.
        if (brugerRef.current !== null) {
          vis(null, varAabenRef.current ? 'Du er blevet logget ud, fx i en anden fane eller fordi dit login er udløbet. Ugemte rettelser er ikke gemt.' : '');
        }
      } else if (userId === egetLogoutRef.current) {
        // Logout er undervejs eller mislykkedes (fx offline med udløbet login): Supabase kan stadig melde den gamle
        // session. Skærmen må ikke åbne sig selv igen; det kræver SIGNED_OUT eller et nyt login.
      } else if (userId !== brugerRef.current) {
        const gen = ++generationRef.current;
        vis('tjekker');
        setTimeout(() => { if (gen === generationRef.current) hentSession(); }, 0); // intet Supabase-kald inde i auth-callbacken (deadlock)
      }
    });
    // Uden for redaktionen lytter ingen, der kan rydde cachen ved logout; den må derfor ikke overleve /redaktion.
    return () => { afmeld(); rydSammenlignCache(); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  const logInd = async (email: string, pw: string) => {
    generationRef.current++;
    loginIgangRef.current = true;
    loginEventRef.current = undefined;
    let taget = false;
    try {
      const s = await signIn(email, pw);
      // Loggede en anden ind, eller blev der logget ud, i en anden fane undervejs, er svaret forældet.
      taget = loginEventRef.current === undefined || loginEventRef.current === s.userId;
      if (taget) vis(s);
    } finally {
      loginIgangRef.current = false;
      // Et afvist login ophæver ikke eget logout: den gamle session må stadig ikke åbne skærmen.
      if (!taget && loginEventRef.current && loginEventRef.current !== egetLogoutRef.current) { vis('tjekker'); hentSession(); }
    }
  };
  if (session === 'tjekker') return <div aria-busy="true" style={{ minHeight: '100vh', background: T.surfaceGround }} />;
  if (!session) return <RedaktionLogin key={sessionFejl} fejl={sessionFejl} logInd={logInd} />;
  // key: et skift af bruger giver et frisk arbejdsbord uden den forrige brugers data.
  return <Arbejdsbord key={session.userId} session={session} erAktuel={() => vistRef.current === session} onLogout={() => { egetLogoutRef.current = session.userId; vis(null); }} />;
}

// Login-skærmen for /redaktion: samme formular som før lå i en modal over arbejdsbordet.
function RedaktionLogin({ fejl, logInd }: { fejl: string; logInd: (email: string, pw: string) => Promise<void> }) {
  const [login, setLogin] = useState({ email: '', pw: '', err: fejl, busy: false });
  const doLogin = async () => {
    if (login.busy) return;
    if (!login.email.trim() || !login.pw) { setLogin((l) => ({ ...l, err: 'Udfyld e-mail og adgangskode' })); return; }
    setLogin((l) => ({ ...l, busy: true, err: '' }));
    try { await logInd(login.email, login.pw); setLogin((l) => ({ ...l, busy: false })); }
    catch (e) { setLogin((l) => ({ ...l, busy: false, err: loginFejlTekst(e) })); }
  };
  return (
    <div style={{ minHeight: '100vh', display: 'flex', flexDirection: 'column', background: T.surfaceGround, fontFamily: T.sans, color: T.ink }}>
      <div style={{ flex: 'none', height: 66, display: 'flex', alignItems: 'center', gap: 13, padding: '0 26px', background: T.surfaceRaised, borderBottom: `1px solid ${T.line}` }}>
        <img src="/daf-logo.png" alt="Dansk Adels Forening" style={{ width: 40, height: 40, objectFit: 'contain' }} />
        <div style={{ flex: 1 }}>
          <div style={{ fontFamily: T.serif, fontSize: 21, fontWeight: 600, lineHeight: 1, color: T.ink }}>Danmarks Adels Aarbog</div>
          <div style={{ fontFamily: T.mono, fontSize: 11, letterSpacing: '.16em', textTransform: 'uppercase', color: T.inkMuted, marginTop: 2 }}>Redaktion · Dansk Adels Forening</div>
        </div>
        <Link href="/" style={{ fontSize: 13, fontWeight: 600, color: T.bordeaux }}>Til Aarbogen</Link>
      </div>
      <main style={{ flex: 1, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: 24 }}>
        <form onSubmit={(e) => { e.preventDefault(); void doLogin(); }} aria-labelledby="red-login-titel" style={{ width: 380, maxWidth: '100%', background: T.surfaceRaised, borderRadius: 16, border: '1px solid rgba(34,31,26,.14)', boxShadow: '0 24px 60px rgba(0,0,0,.12)', padding: '22px 24px 20px' }}>
          <h1 id="red-login-titel" style={{ margin: 0, fontFamily: T.serif, fontSize: 22, fontWeight: 600 }}>Redaktør-login</h1>
          <p style={{ fontSize: 13, color: T.inkMuted, margin: '3px 0 15px' }}>Redaktionens arbejdsbord kræver, at du er logget ind. Hvad du kan rette, afgøres af din rolle.</p>
          <label htmlFor="red-login-email" style={lbl}>E-mail</label>
          <input id="red-login-email" type="email" autoComplete="username" value={login.email} onChange={(e) => setLogin((l) => ({ ...l, email: e.target.value }))} placeholder="redaktion@adelsaarbog.dk" style={{ ...inp, background: '#fff' }} />
          <label htmlFor="red-login-pw" style={{ ...lbl, marginTop: 11 }}>Adgangskode</label>
          <input id="red-login-pw" type="password" autoComplete="current-password" value={login.pw} onChange={(e) => setLogin((l) => ({ ...l, pw: e.target.value }))} style={{ ...inp, background: '#fff' }} />
          {login.err && <div role="alert" style={{ fontSize: 12.5, color: T.danger, marginTop: 9 }}>{login.err}</div>}
          <div style={{ display: 'flex', marginTop: 16, justifyContent: 'flex-end' }}>
            <button type="submit" disabled={login.busy} style={{ ...btnGreen, fontFamily: T.sans, border: 0, background: T.bordeaux }}>{login.busy ? 'Logger ind…' : 'Log ind'}</button>
          </div>
        </form>
      </main>
    </div>
  );
}

function Arbejdsbord({ session, erAktuel, onLogout }: { session: RedSession; erAktuel: () => boolean; onLogout: () => void }) {
  const path = usePath();
  // --- Sene svar (#552, #763) --- Et svar kan komme, efter at arbejdsbordet er lukket (logout, brugerskift, væk fra siden). Så må
  // det hverken åbne noget, melde den næste brugers formular gemt eller skrive videre i dennes navn. De tre herunder afløser
  // derfor modulernes egne overalt i arbejdsbordet. En flertrins-skrivning må gerne gøres færdig, når kun siden er forladt.
  const monteretRef = useRef(true);
  useEffect(() => { monteretRef.current = true; return () => { monteretRef.current = false; }; }, []);
  const forladSikkert = useCallback((fortsaet: () => void, praefiks?: string) => {
    if (monteretRef.current) forladUgemt(fortsaet, praefiks);
  }, []);
  const meldGemt = useMeldGemt();
  const erAktuelRef = useRef(erAktuel);
  erAktuelRef.current = erAktuel;
  // skriveRevision tæller op efter hver skrivning (også en fejlet: den kan være nået delvist frem), så historikpanelerne
  // henter igen. aendringsRevision tæller kun op efter en fortrydelse.
  const [skriveRevision, setSkriveRevision] = useState(0);
  const [aendringsRevision, setAendringsRevision] = useState(0);
  // Fortrydelser med ukendt udfald. De kan være slået igennem, så Steder henter igen; resten af arbejdsbordet røres ikke.
  const [uklareFortrydelser, setUklareFortrydelser] = useState(0);
  const [samletRevision, setSamletRevision] = useState(0); // den samlede sides model er forældet (#552)
  const submitChange = useCallback<typeof sendAendring>((change, opts) => (erAktuelRef.current()
    ? sendAendring(change, { ...opts, erAktuel: () => erAktuelRef.current() })
      .catch((e) => {
        if (e instanceof UafklaretFejl && (change.art === 'fortryd' || change.art === 'fortrydNarrativPublicering')) setUklareFortrydelser((n) => n + 1);
        throw e;
      })
      .finally(() => {
        if (opts.dryRun) return;
        setSkriveRevision((n) => n + 1);
        if (aendrerSamletModel(change)) setSamletRevision((n) => n + 1);
      })
    : Promise.reject(new LoggetUdFejl(harSendt(opts.noegle)))), []);
  const [fortrudtBesked, setFortrudtBesked] = useState('');
  const stedSpaerre = useRef<Promise<void> | null>(null);
  const [fortrydelserUdefra, setFortrydelserUdefra] = useState(0); // undervejs lige nu; Steder er låst, så længe der er nogen
  const [stedOnske, setStedOnske] = useState<StedOnske | null>(null); // kvitteringens vej til et sted
  // Enhver fortrydelse går herigennem, undtagen den fra Steders eget panel, hvor ruden selv holder spærren. Steder er låst fra
  // klikket, til udfaldet er kendt, også når man først går derhen imens; så henter ruden igen, før den låses op. Kun når ruden
  // er åben, ventes der på det, den er i gang med.
  const medStederLaast = useCallback(async <R,>(fortrydelse: () => Promise<R>): Promise<R> => {
    setFortrydelserUdefra((n) => n + 1);
    try {
      if (valgtRef.current.entity === 'steder') await stedSpaerre.current;
      return await fortrydelse();
    } finally {
      setFortrydelserUdefra((n) => n - 1);
    }
  }, []);
  // Redaktøren gemmer med det samme (det gemte kan fortrydes) og vælger selv øvetilstand til; andre roller starter i den
  // (#552). Valget huskes i fanen for den samme bruger. Rollen er kendt, før arbejdsbordet monteres.
  const [dryRun, setDryRun] = useState(() => session.role !== 'redaktion' || erOevende(session.userId));
  useEffect(() => { huskOeve(dryRun && session.role === 'redaktion' ? session.userId : null); }, [dryRun, session]);
  const [showAnno, setShowAnno] = useState(true);
  // Personers OCR-kvalitetsark (Task 9b) — kun for entity==='person' && role==='redaktion'
  // (håndhæves ved render, ikke her). Grid-rækkerne caches for sessionen (kvGridFetchedRef),
  // celle-valgets historik hentes dovent pr. (person, felt) i en separat effekt nedenfor.
  const { adresse: iAdressen, skift: skiftAdresse, saetSoeg: saetAdresseSoeg, soegNu } = useListeAdresse();
  // Kun redaktionen henter, hvem der mangler afgjorte forældre, så filteret findes ikke for andre (#552).
  const udenForaeldreFilter = session.role !== 'redaktion';
  const adresse = useMemo(() => (udenForaeldreFilter && iAdressen.filter === FORAELDRE_MAERKE ? { ...iAdressen, filter: null } : iAdressen), [udenForaeldreFilter, iAdressen]);
  const query = adresse.q;
  const [personVisning, setPersonVisningState] = useState<PersonVisning>(laesGemtPersonVisning);
  const [kvRows, setKvRows] = useState<PersonKvalitetsarkRow[]>([]);
  const [kvLoading, setKvLoading] = useState(false);
  const [kvError, setKvError] = useState<string | null>(null);
  const kvGridFetchedRef = useRef(false);
  const [kvSelected, setKvSelected] = useState<{ personId: string; felt: OcrFelt } | null>(null);
  const [kvHistorik, setKvHistorik] = useState<OcrHistorikEntry[]>([]);
  const [kvHistorikLoading, setKvHistorikLoading] = useState(false);
  const [kvBusy, setKvBusy] = useState(false);
  const [kvSaveError, setKvSaveError] = useState<string | null>(null);
  // Initialiseres synkront fra URL'en (deep link, fx /redaktion/person/123) — overlever login-flowet uændret.
  const initialPath = parseRedaktionPath(window.location.pathname);
  const [entity, setEntity] = useState(() => initialPath.entity);
  const [recordId, setRecordId] = useState<string | null>(() => initialPath.recordId);
  const [visning, setVisning] = useState(() => initialPath.visning);
  // Kom man via »Ret« på læsersiden (#552)? Adressen læses kun her: målet åbnes én gang, og udgaven huskes til vejen tilbage.
  const [retFra, setRetFra] = useState(() => {
    const maal = initialPath.visning && initialPath.recordId ? laesRetMaal(window.location.search) : null;
    return maal && { id: initialPath.recordId!, maal, brugt: false };
  });
  const retHer = entity === 'person' && retFra?.id === recordId ? retFra : null;
  const tilbage = retHer && session.role === 'redaktion' ? tilbageSti(retHer.id, retHer.maal.udgave) : null;
  const visSamlet = entity === 'person' && !!recordId && visning === 'samlet' && session.role === 'redaktion';
  const setPersonVisning = useCallback((v: PersonVisning) => {
    setPersonVisningState(v);
    try { window.localStorage.setItem(PERSON_VISNING_STORAGE_KEY, v); } catch { /* localStorage utilgængelig — visningen huskes blot ikke */ }
  }, []);
  // Den, der bruger listen, har valgt listen: ellers ville en ryddet søgning vise kvalitetsarket.
  const valgtListe = useCallback(() => { if (personVisning !== 'liste' && adresse.entity === 'person') setPersonVisning('liste'); }, [personVisning, adresse.entity, setPersonVisning]);
  const skift = useCallback<typeof skiftAdresse>((ret) => { valgtListe(); skiftAdresse(ret); }, [valgtListe, skiftAdresse]);
  const saetSoeg = useCallback((q: string) => { valgtListe(); saetAdresseSoeg(q); }, [valgtListe, saetAdresseSoeg]);
  // Kvalitetsarket vises kun for redaktionen og aldrig med et id i adressen: et link til en person viser personen. Det gemte valg
  // gælder kun adressen helt uden parametre, så et link til listen med en søgning viser listen.
  const visKvalitetsark = entity === 'person' && !recordId && session.role === 'redaktion'
    && (adresse.visning === 'kvalitetsark' || (personVisning === 'kvalitetsark' && !window.location.search));
  // Bekræftelser før sletning og synlighedsskift (#552). Nøglen følger det åbne emne: et skift af person eller entitet
  // lukker en åben bekræftelse, så den aldrig kan udføres mod et andet emne end det, der blev spurgt om. Det gør et skift af
  // øvetilstand også: et ja givet i øvetilstand må ikke blive en rigtig skrivning.
  const { spoerg: spoergRedaktion, dialog: bekraeftDialog } = useBekraeft(`${entity}:${recordId}:${dryRun}`);

  // Egen dialog til årstallene (R40-02): spørgsmålet kan komme, mens en anden bekræftelse er ved at gemme.
  const { spoerg: spoergAarstal, dialog: aarstalDialog } = useBekraeft(`${entity}:${recordId}:${dryRun}`);
  const spoergAarstalRef = useRef(spoergAarstal);
  spoergAarstalRef.current = spoergAarstal;

  const { persons, setPersons, foraeldede, hentLinje, hentPersonLinje, hentAllePersoner, fjernPerson } = usePersonListe();
  const [henterLinjer, setHenterLinjer] = useState(false);
  const [proevet, setProevet] = useState<string[] | null>(null); // listen over forældede linjer, da »Hent linjen igen« sidst blev prøvet: står den uændret, lykkedes det ikke
  const [recCache, setRecCache] = useState<Record<string, EntityRecord[]>>({});
  const [evidence, setEvidence] = useState<PersonEvidence | null>(null);
  const [haendelser, setHaendelser] = useState<HaendelsePost[]>([]);
  const [stories, setStories] = useState<StoryPost[]>([]);
  const [storyEditor, setStoryEditor] = useState<StoryDraft | null>(null);
  const [storyStart, setStoryStart] = useState<StoryStart | null>(null); // det, formularen åbnede med (#552)
  const [storySaving, setStorySaving] = useState(false);
  const storySaveGuardRef = useRef(createStorySaveGuard());
  const [haendelseNotice, setHaendelseNotice] = useState('');
  // »Ret i kilden« (decisions 2026-12-02, #558): hvilken hændelse viser lige nu tilbuddet om at skjule den.
  const [retKildeHaendelse, setRetKildeHaendelse] = useState<number | null>(null);
  const [narrativFokus, setNarrativFokus] = useState<NarrativFokus | null>(null);
  // Narrativ pr. udgave: liste (faner) + aktiv kilde + redigerbart udkast for den aktive fane.
  const [narrativer, setNarrativer] = useState<PersonNarrativ[]>([]);
  const [personNarrativeRefresh, setPersonNarrativeRefresh] = useState(0);
  const [aktivSourceId, setAktivSourceId] = useState<number | null>(null);
  const [narrativUdkast, setNarrativUdkast] = useState<NarrativUdkast>(TOMT_NARRATIV);
  const [narrativStart, setNarrativStart] = useState<NarrativUdkast>(TOMT_NARRATIV); // den valgte udgaves gemte tekst
  const [narrativGemmer, setNarrativGemmer] = useState(false); // gælder både teksten og »Ny udgave«
  const narrativGemmerRef = useRef(false);
  const visNarrativ = useCallback((n: NarrativUdkast) => { setNarrativUdkast(n); setNarrativStart(n); }, []);
  // Cursor-position i narrativ-textarea'en (billeder-i-narrativer 2026-07-05, Slice C2) — ref, ikke
  // state: påvirker aldrig render-output, kun læst ved billed-indsættelse (samme mønster som
  // mobile's narrativSelPos).
  const narrativTextareaRef = useRef<HTMLTextAreaElement>(null);
  const narrativSelPos = useRef(0);
  const [mediaPickerOpen, setMediaPickerOpen] = useState(false);
  const [sources, setSources] = useState<SourceRow[]>([]);
  // #389: kunne kildelisten ikke hentes, siger kildefeltet det (ellers ser en forudfyldt bog ud til at mangle).
  const [kildelisteFejl, setKildelisteFejl] = useState(false);
  const [lineages, setLineages] = useState<LineageRow[]>([]);
  const [nyUdgave, setNyUdgave] = useState<{ titel: string; udgave: string; aar: string } | null>(null);
  const [model, setModel] = useState<Model | null>(null);
  const samletModel = useSamletModel(visSamlet, model, samletRevision);
  const [familie, setFamilie] = useState<PersonFamilie | null>(null);
  const [relationer, setRelationer] = useState<PersonRelation[] | null>(null);
  const [sammeSom, setSammeSom] = useState<SammeSomLink[]>([]);
  const [sammeSomHentning, setSammeSomHentning] = useState<'fejl' | 'igen' | null>(null); // 'igen': »Prøv igen« er trykket
  // Materiale (mediehåndtering Slice 0g). fetchRedPersonMedia signerer allerede internt (ét sted,
  // som media.ts's loadMediaItems) — media[].url er klar til brug, ingen separat uri-state/effekt.
  const [media, setMedia] = useState<PersonMedia[]>([]);
  const [mediaBibliotek, setMediaBibliotek] = useState<MediaBibliotekPost[]>([]);
  const [mediaAnvendelse, setMediaAnvendelse] = useState<MediaAnvendelse | undefined>();
  const [mediaAnvendelseFejl, setMediaAnvendelseFejl] = useState('');
  // Medie-fakta (medie-metadata Task 5): kilde/beskrivelse-felter til "Kilde og beskrivelse"-
  // sektionen i overlayet. undefined = henter stadig eller intet valgt medie (overlayet viser
  // en loader, jf. MediaDetaljeOverlay's fakta-prop-kontrakt).
  // Svaret husker sit billede, så et nyt billedvindue aldrig åbner med det forriges felter.
  const [mediaFaktaSvar, setMediaFaktaSvar] = useState<{ id: string; fakta: MediaFakta } | undefined>();
  const [udrensPreview, setUdrensPreview] = useState<UdrensPreview | undefined>();
  const [mediaLightbox, setMediaLightbox] = useState<number | null>(null); // Slice A
  const [mediaDetalje, setMediaDetalje] = useState<{ id: string; subjektType: string; subjektId: string } | null>(null);
  const mediaDetaljeRef = useRef(mediaDetalje);
  const mediaFakta = mediaDetalje && mediaFaktaSvar?.id === mediaDetalje.id ? mediaFaktaSvar.fakta : undefined;
  const [mediaTilknytPicker, setMediaTilknytPicker] = useState<{ mediaId: string; maalType: 'person' | 'estate' | 'coat_of_arms' | 'lineage' } | null>(null);
  const [mediaTilknytQuery, setMediaTilknytQuery] = useState('');
  // Materialets »Vælg eksisterende«: målet, som et allerede uploadet billede knyttes til (tilknytMedia).
  const [vaelgEksisterende, setVaelgEksisterende] = useState<MediaDedupTarget | null>(null);
  const [vaelgEksisterendeQuery, setVaelgEksisterendeQuery] = useState('');
  // nr skelner to valgte filer, så et sent svar på den ene upload aldrig rører den anden.
  const [mediaPick, setMediaPick] = useState<{ file: File; previewUrl: string; nr: number } | null>(null);
  const mediaPickNr = useRef(0);
  const mediaPickRef = useRef(mediaPick);
  mediaPickRef.current = mediaPick;
  const [mediaDedup, setMediaDedup] = useState<MediaDedupState | null>(null);
  const [mediaForm, setMediaForm] = useState(TOM_MEDIAFORM);
  const [mediaBusy, setMediaBusy] = useState(false); // Slice B2: klient-genkodning tager et øjeblik
  const [mediaGemmerNr, setMediaGemmerNr] = useState<number | null>(null); // den fil, hvis felter er låst, mens den gemmes
  // Retningsbekræftelse for et nyt samme_som-link: den valgte person + hvem der er kanonisk.
  const [ssConfirm, setSsConfirm] = useState<{ personId: string; navn: string; kanoniskId: string } | null>(null);
  // Alle eksisterende samme_som-kanter til dialogens fold-prognose (null = hentes, 'fejl' = kunne ikke hentes).
  // Uden dem ligner forældre, der allerede er koblet på tværs af udgaverne, konkurrerende forældre.
  const [ssKanter, setSsKanter] = useState<SameAsEdge[] | null | 'fejl'>(null);
  const ssPersonId = ssConfirm?.personId ?? null;
  useEffect(() => {
    if (ssPersonId === null) return;
    let aktiv = true;
    setSsKanter(null);
    fetchSammeSomPar()
      .then((par) => { if (aktiv) setSsKanter(par.map((p) => ({ alias: p.aId, canonical: p.bId }))); })
      .catch(() => { if (aktiv) setSsKanter('fejl'); });
    return () => { aktiv = false; };
  }, [ssPersonId]);
  // 'partner' opretter en NY union; 'unionPartner' tilføjer til en eksisterende (reparerer fx
  // 1939-loaderens mor-løse børne-familier uden at flytte børnene).
  const [picker, setPicker] = useState<{ kind: 'barn' | 'partner' | 'unionPartner' | 'gods' | 'sammeSom'; familyId?: string } | null>(null);
  // »+ Tilføj hverv« (#552): formularen med kilde står åben på denne række.
  const [embedePaa, setEmbedePaa] = useState<string | null>(null);
  // #553: opret person. kobling/derefter er sat, når oprettelsen starter fra »Vælg barn/partner«: den nye person kobles straks.
  const [opretPerson, setOpretPerson] = useState<{ navn: string; kobling?: string; kobl?: Change; derefter?: (id: string, noegle: string, navn: string) => void } | null>(null);
  const opretPersonRef = useRef(opretPerson);
  opretPersonRef.current = opretPerson;
  const [pickQuery, setPickQuery] = useState('');
  // Flyt et barn til et af PERSONENS EGNE andre forhold (brugerfund 2026-07-02: forkert
  // mor/far-par). Ikke en fri søgning som `picker` ovenfor — bevidst begrænset til de forhold
  // der allerede vises på denne side, så et barn ikke kan flyttes til en urelateret persons familie.
  const [flytBarn, setFlytBarn] = useState<{ fraFamilyId: string; personId: string; rolle: string; navn: string } | null>(null);
  const [loadErr, setLoadErr] = useState<string | null>(null);
  // En skrivning er gemt, men personen kunne ikke hentes igen: det viste kan være ældre end databasen (#552).
  const [foraeldet, setForaeldet] = useState<string | null>(null);
  // Slægts/linje-narrativ kunne ikke hentes (review 37 W3): vises som fejl, ikke som »ingen tekst endnu«.
  const [narrativFejl, setNarrativFejl] = useState<string | null>(null);
  const [fortrudtKilde, setFortrudtKilde] = useState<number | null>(null); // udgave, en fortrydelse har slettet
  // Review 37 W1: hvad redaktøren har valgt LIGE NU (det faktiske valg i state, også når /redaktion
  // auto-vælger første person uden at ændre URL'en). En skrivning, der blev startet for person A, må
  // ikke genindlæse A under B's navn, når den afsluttes.
  const valgtRef = useRef({ entity, recordId });
  valgtRef.current = { entity, recordId };
  const erValgt = useCallback((ent: string, id: string | null | undefined) =>
    valgtRef.current.entity === ent && valgtRef.current.recordId === (id ?? null), []);
  // #749: personsidens »Tilføj gods« skriver intet; den husker, hvilken person der skal stå valgt i godsets »Tilføj ejer«.
  const [forvalg, setForvalg] = useState<{ estateId: string; personId: string } | null>(null);
  // Åbn en bestemt record (record-liste-klik + "Åbn person"-links i familie/relations-visningen). Er den allerede åben,
  // er der intet at forlade og derfor heller intet at spørge om. Selve valget skifter, når adressen gør.
  // forvalg: godsvælgeren på personsiden åbner godset med personen forvalgt (#749); alle andre åbninger rydder forvalget.
  // liste: posten åbnes fra den viste liste, så adressen beholder listens søgning og filter.
  const openRecord = useCallback((e: string, id: string, valg: { forvalg?: boolean; liste?: boolean; visning?: 'samlet' | null } = {}) => {
    if (!monteretRef.current) return;
    if (!valg.forvalg) setForvalg(null);
    if (erValgt(e, id) && !parseRedaktionPath(window.location.pathname).visning) return;
    if (valg.liste) skift(); // tilbageknappen skal føre til listen, som den ser ud nu
    navigate(valg.liste ? skrivAdresse({ ...laesAdresse(window.location.pathname, window.location.search), recordId: id, visning: valg.visning ?? null }) : redaktionPath(e, id));
  }, [erValgt, skift]);

  const [expanded, setExpanded] = useState<Record<string, boolean>>({});
  const [editingAssert, setEditingAssert] = useState<number | null>(null);
  // Det, »Redigér oplysning« åbnede med: afviger felterne herfra, er der ugemt tekst (#552).
  const [retStart, setRetStart] = useState<{ assertionId: number; felt: string; vaerdi: string; dato: string; kilde: KildeValg } | null>(null);
  // »Ret læsefejl« (decisions 2026-11-20): OCR-rettelse af en kildepåstand på stedet.
  const [laesefejlAssert, setLaesefejlAssert] = useState<number | null>(null);
  const [addingFact, setAddingFact] = useState<number | null>(null);
  // #775: »Skift sted« på et faktakort (kun rolle redaktion). Hører til personen, den blev åbnet på.
  // `familie`: åbnet fra familiearket; så er pid familiens id.
  const [skiftSted, setSkiftSted] = useState<{ pid: string; familie?: boolean; factId: number; stedId: number | null; stedNavn: string | null; label: string } | null>(null);
  // Opret-FØRSTE-oplysning for et felt uden noget fact endnu (factId er den syntetiske -1-
  // placeholder, se renderFactCard) — nøglet på (person, felt), IKKE kun felt-navn: flere tomme
  // felter (fx overhoved + naturalisering) deler ellers samme -1-sentinel og ville åbne samtidigt,
  // OG et felt-navn alene ville ikke nulstilles korrekt ved personskift (fandtes ikke i loadPerson's
  // reset, og scratch ryddes aldrig) — begge dele kunne lække en persons udkast ind på den næste.
  const [addingNyFelt, setAddingNyFelt] = useState<{ pid: string; felt: string } | null>(null);
  const [scratch, setScratch] = useState<Record<string, string>>({});

  // Review 37 P11: én »Slet person…«-dialog; den vælger selv mellem den fortrydelige og den fulde sletning.
  const [sletPerson, setSletPerson] = useState<{ id: string; navn: string; direkteHelt?: boolean } | null>(null);
  const [purgeRevision, setPurgeRevision] = useState(0);
  // Kvittering nederst efter en skrivning (#552). Kun fejl bruger et vindue (fejlVindue); den afløser det gamle RPC-panel.
  // Hver kvittering (også ingen) har et løbenummer: et opslag, der svarer efter næste skrivning, »Luk« eller en fejl, kasseres.
  const [kvittering, setKvittering] = useState<Kvittering | null>(null);
  const kvitteringRef = useRef(kvittering);
  kvitteringRef.current = kvittering;
  const kvitteringNr = useRef(0);
  const saetKvittering = useCallback((k: Kvittering | null) => {
    setKvittering(k);
    return ++kvitteringNr.current;
  }, []);
  const [historikMaal, setHistorikMaal] = useState<KvitteringPost | null>(null); // »Se historik« på vej
  // Den post, der er åben (kun redaktionen har historik). Er billedvinduet åbent, er det billedet.
  const aabentSted = useCallback((): KvitteringPost | undefined => {
    if (session.role !== 'redaktion') return undefined;
    const billede = mediaDetaljeRef.current;
    if (billede) return { entity: 'media', id: billede.id };
    const { entity: ent, recordId: id } = valgtRef.current;
    return id && HISTORIK_SIDER.has(ent) ? { entity: ent, id } : undefined;
  }, [session.role]);
  // »Se historik« i kvitteringen: rulles til og får fokus, når posten er valgt og panelet tegnet.
  // Uden afhængigheder med vilje: overskriften findes først, når posten er hentet og panelet tegnet.
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (!historikMaal || historikMaal.entity !== entity || (historikMaal.id !== recordId && !visSamlet)) return;
    const overskrift = document.getElementById('historik');
    if (!overskrift) return;
    overskrift.scrollIntoView?.({ block: 'start' });
    overskrift.focus();
    setHistorikMaal(null);
  });
  const [fejlVindue, setFejlVindue] = useState<{ titel: string; tekst: string; linjer: string[] } | null>(null);
  // En ny skrivning fjerner den forrige kvittering og fejl; en fejl fjerner kvitteringen (den hørte til en tidligere skrivning).
  const begyndSkrivning = useCallback(() => {
    saetKvittering(null); setFejlVindue(null); setHistorikMaal(null);
    return aabentSted(); // kalderen holder selv på den: en senere skrivning må ikke flytte denne kvitterings post
  }, [saetKvittering, aabentSted]);
  const visFejl = useCallback((titel: string, tekst: string, linjer: string[] = []) => {
    saetKvittering(null);
    setFejlVindue({ titel, tekst, linjer });
  }, [saetKvittering]);
  // Filteret gives videre til komponenter, der spørger (se spoergKunForRedaktionen).
  const spoerg = useCallback(
    (valg: BekraeftValg) => spoergKunForRedaktionen(session.role, spoergRedaktion, visFejl)(valg),
    [session.role, spoergRedaktion, visFejl],
  );
  // Slår op, hvad handlingen faktisk gemte. Kvitteringen står allerede: fejler eller hænger opslaget, bliver den, som den er.
  // Uden post er der ingen historik at gå til, og »Fortryd« er den eneste vej tilbage: så prøves der igen, først af sig selv
  // og derefter med »Prøv igen«.
  // Svarer med antallet af ændringssæt; null = ukendt, aldrig »intet ændret«.
  const slaaOp = useCallback(async (nr: number, noegle: string, udenPost: boolean, forsoeg = udenPost ? 2 : 1): Promise<number | null> => {
    const aktuel = () => monteretRef.current && erAktuelRef.current() && kvitteringNr.current === nr;
    for (let i = 0; i < forsoeg; i++) {
      try {
        const { saet, antal } = await hentMinHandling(noegle);
        if (aktuel()) setKvittering((k) => k && { ...k, saet: antal === 1 ? saet[0] : undefined, opslagFejlet: undefined });
        return antal;
      } catch (e) {
        console.warn('[redaktion] opslag af den gemte ændring fejlede:', e);
        if (!aktuel()) return null;
      }
    }
    if (udenPost) setKvittering((k) => k && { ...k, opslagFejlet: { noegle, henter: false } });
    return null;
  }, []);
  const proevOpslagIgen = (noegle: string) => {
    setKvittering((k) => k && { ...k, opslagFejlet: { noegle, henter: true } });
    void slaaOp(kvitteringNr.current, noegle, true, 1);
  };
  const visKvittering = useCallback((slags: Kvittering['slags'], udfoert: string, villeGoere: string, teknisk: string,
    valg?: { noegle?: string; post?: KvitteringPost }) => {
    setFejlVindue(null);
    const gemtAfRedaktionen = slags === 'gemt' && session.role === 'redaktion';
    const nr = saetKvittering({ ...byggKvittering(slags, { udfoert, villeGoere }, teknisk), post: gemtAfRedaktionen ? valg?.post : undefined });
    if (gemtAfRedaktionen && valg?.noegle) void slaaOp(nr, valg.noegle, !valg.post);
    return nr;
  }, [session.role, saetKvittering, slaaOp]);
  // Svar fra submitChange: dansk tekst ud fra ændringen; RPC-navn og JSON ligger under »Teknisk«.
  // `samlet`: handlingen har flere skrivekald, så ét fundet sæt ville ikke dække den; der slås ikke op.
  const visSvar = useCallback((change: Change,
    res: { dryRun: boolean; direkte: boolean; call: RpcCall; result?: unknown; noegle?: string; svarTabt?: true },
    opts: { sted: KvitteringPost | undefined; samlet?: boolean; linjer?: string[]; vis?: Kvittering['vis'] }) => {
    setFejlVindue(null);
    const gemtAfRedaktionen = !res.dryRun && res.direkte && session.role === 'redaktion';
    const post = gemtAfRedaktionen ? kvitteringsPost(change, res.result, opts.sted) : undefined;
    const nr = saetKvittering({ ...kvitteringFraSvar(change, res), linjer: opts.linjer, vis: gemtAfRedaktionen ? opts.vis : undefined, post });
    // En fortrydelse kan ikke selv fortrydes.
    const slaasOp = gemtAfRedaktionen && !opts.samlet && res.noegle && change.art !== 'fortryd' && change.art !== 'fortrydNarrativPublicering';
    return { nr, antalSaet: slaasOp ? slaaOp(nr, res.noegle!, !post) : Promise.resolve(null) };
  }, [session.role, saetKvittering, slaaOp]);

  const role = session?.role;
  // Alle slægter, også dem, der ikke er udgivet. Til de er hentet (eller hvis det fejler), står linjerne uden slægt.
  const { slaegter, klar: slaegterKlar, fejl: slaegterFejl, proevIgen: hentSlaegterIgen } = useSlaegtsliste(role === 'redaktion', role === 'redaktion');
  const linjer = useMemo(() => linjevalg(lineages, slaegter), [lineages, slaegter]);
  // Hentes slægterne igen (fx efter et skift af adgangskode), bliver de viste linjer stående, til svaret er her. Ellers lukkes
  // en åben linjetekst, og det ugemte går tabt.
  const nyeTekstlinjer = useMemo(() => linjerTilTekst(lineages, slaegter), [lineages, slaegter]);
  const sidsteTekstlinjer = useRef(nyeTekstlinjer);
  useEffect(() => { if (slaegterKlar) sidsteTekstlinjer.current = nyeTekstlinjer; }, [slaegterKlar, nyeTekstlinjer]);
  const tekstlinjer = slaegterKlar || !sidsteTekstlinjer.current.length ? nyeTekstlinjer : sidsteTekstlinjer.current;
  const rolleRef = useRef(role);
  rolleRef.current = role;
  // #554 trin 1: hører_under-koblinger for det valgte majorat (gårdene) eller den valgte gård (majoraterne).
  // undefined = henter, 'fejl' = kunne ikke hentes (vises som fejl, ikke som »ingen«).
  const [hoererUnder, setHoererUnder] = useState<HoererUnder[] | 'fejl' | undefined>(undefined);
  const [godsRevision, setGodsRevision] = useState(0);
  // #556: familiearket. Alle familier hentes samlet, første gang »Familier« åbnes (kun for redaktører), og
  // genhentes efter en LIVE-ændring (familieRevision). 'fejl' vises som fejl, aldrig som »ingen familier«.
  const [familieArk, setFamilieArk] = useState<FamilieArk[] | 'fejl' | undefined>(undefined);
  const [familieTvillinger, setFamilieTvillinger] = useState<Map<string, string[]>>(new Map());
  const [familieRevision, setFamilieRevision] = useState(0);
  // Er listen ikke frisk ('henter' eller 'fejl'), kan en påstand ikke åbnes til rettelse med sin gamle værdi (#552).
  const [familieHentning, setFamilieHentning] = useState<'henter' | 'ok' | 'fejl'>('henter');
  const genhentFamilier = useCallback(() => { setFamilieHentning('henter'); setFamilieRevision((v) => v + 1); }, []);
  useEffect(() => {
    if ((entity !== 'family' && entity !== 'soeg') || role !== 'redaktion') return;
    let alive = true;
    setFamilieHentning('henter');
    Promise.all([fetchFamilieArk(), fetchSammeSomPar()])
      .then(([ark, par]) => {
        if (!alive) return;
        const id = valgtRef.current.recordId;
        const tabt = ugemteLinjer(`familie:${id}`);
        if (tabt.length && !ark.some((a) => a.familyId === id)) visFejl('En formular er lukket', 'Familien findes ikke længere. Det, du havde skrevet, er ikke gemt:', tabt);
        setFamilieArk(ark); setFamilieTvillinger(findTvillinger(ark, par)); setFamilieHentning('ok');
      })
      // Fejler en genhentning, bliver den viste familie (og en åben formular) stående med en besked.
      .catch(() => { if (alive) { setFamilieArk((foer) => (Array.isArray(foer) ? foer : 'fejl')); setFamilieHentning('fejl'); } });
    return () => { alive = false; };
  }, [entity, role, familieRevision, visFejl]);
  useEffect(() => {
    setHoererUnder(undefined);
    if ((entity !== 'majorat' && entity !== 'estate') || !recordId) return;
    let alive = true;
    fetchHoererUnder(entity === 'majorat' ? 'majorat' : 'gaard', recordId)
      .then((rows) => { if (alive) setHoererUnder(rows); })
      .catch(() => { if (alive) setHoererUnder('fejl'); });
    return () => { alive = false; };
  }, [entity, recordId, godsRevision]);
  const sc = (k: string, fb = '') => (scratch[k] !== undefined ? scratch[k] : fb);
  const setSc = (k: string, v: string) => setScratch((s) => ({ ...s, [k]: v }));
  // #389: kildefelternes valg, fejl og igangværende gem pr. formular (nøgler som scratch: 'add:<factId>',
  // 'ny:<pid>:<felt>', 'ed:<assertionId>'). Tom fejltekst = ingen fejl.
  const [kildeValg, setKildeValg] = useState<Record<string, KildeValg>>({});
  const [kildeFejl, setKildeFejl] = useState<Record<string, string>>({});
  const [gemmerKilde, setGemmerKilde] = useState<Record<string, boolean>>({});
  const gemmerKildeRef = useRef<Set<string>>(new Set());
  const kv = (k: string) => kildeValg[k] ?? TOM_KILDE;
  const setKv = (k: string, v: KildeValg) => setKildeValg((s) => ({ ...s, [k]: v }));
  const aabnKilde = (k: string, v: KildeValg = TOM_KILDE) => { setKv(k, v); setKildeFejl((s) => ({ ...s, [k]: '' })); };

  // --- Ugemte ændringer (#552) --- Kun redaktionen: for et medlem er adfærden uændret.
  // Vagten og dialogen findes kun, mens arbejdsbordet er vist; log ud (eller et brugerskifte) fjerner begge.
  useEffect(() => { saetNavigationsvagt(ugemtVagt); return () => saetNavigationsvagt(null); }, []);
  const retNoegle = 'ed:' + editingAssert;
  const retAendret = editingAssert !== null && retStart?.assertionId === editingAssert
    && (sc(retNoegle + ':v', retStart.vaerdi) !== retStart.vaerdi || sc(retNoegle + ':d', retStart.dato) !== retStart.dato
      || !sammeKilde(kv(retNoegle), retStart.kilde));
  useUgemt({
    noegle: oplysningNoegle(editingAssert ?? 0), navn: `Oplysning: ${retStart ? feltEtiket(retStart.felt) : ''}`,
    aendret: role === 'redaktion' && retAendret,
    // Indtastningen ryddes ikke her: aabnRet skriver startværdierne igen, hver gang formularen åbnes.
    nulstil: () => setEditingAssert(null),
  });
  // Tilføj/ny oplysning åbner altid tomme (aabnTilfoej/aabnNyOplysning), så alt indtastet er ugemt.
  const harIndtastning = (n: string) => sc(n + ':v') !== '' || sc(n + ':d') !== '' || !sammeKilde(kv(n), TOM_KILDE);
  const [tilfoejFelt, setTilfoejFelt] = useState('');
  useUgemt({
    noegle: tilfoejNoegle(addingFact ?? 0), navn: `Ny oplysning: ${feltEtiket(tilfoejFelt)}`,
    aendret: role === 'redaktion' && addingFact !== null && harIndtastning('add:' + addingFact),
    nulstil: () => setAddingFact(null),
  });
  const nyFormNoegle = addingNyFelt ? `ny:${addingNyFelt.pid}:${addingNyFelt.felt}` : '';
  useUgemt({
    noegle: nyOplysningNoegle(addingNyFelt?.pid ?? '', addingNyFelt?.felt ?? ''), navn: `Ny oplysning: ${feltEtiket(addingNyFelt?.felt ?? '')}`,
    aendret: role === 'redaktion' && addingNyFelt !== null && harIndtastning(nyFormNoegle),
    nulstil: () => setAddingNyFelt(null),
  });
  const [lfStart, setLfStart] = useState<{ assertionId: number; felt: string; vaerdi: string } | null>(null);
  const lfAendret = laesefejlAssert !== null && lfStart?.assertionId === laesefejlAssert
    && (sc(`ocr:${laesefejlAssert}:v`) !== lfStart.vaerdi || sc(`ocr:${laesefejlAssert}:ok`) === '1');
  useUgemt({
    noegle: laesefejlNoegle(laesefejlAssert ?? 0), navn: `Læsefejl: ${lfStart ? feltEtiket(lfStart.felt) : ''}`,
    aendret: role === 'redaktion' && lfAendret,
    nulstil: () => setLaesefejlAssert(null),
  });
  const storyAendret = storyEditor !== null && JSON.stringify(storyEditor) !== JSON.stringify(storyStart);
  useUgemt({
    noegle: historieNoegle(storyEditor?.storyId ?? null), navn: storyEditor?.storyId == null ? 'Ny minihistorie' : `Minihistorie: ${storyStart?.titel || 'uden titel'}`,
    aendret: role === 'redaktion' && storyAendret,
    nulstil: () => { storySaveGuardRef.current.invalidate(); setStoryEditor(null); },
  });
  useUgemt({
    noegle: uploadNoegle(mediaPick?.nr ?? 0), navn: `Valgt billede: ${mediaPick?.file.name ?? ''}`,
    aendret: role === 'redaktion' && mediaPick !== null,
    nulstil: () => { setMediaDedup(null); setMediaPick(null); setMediaForm(TOM_MEDIAFORM); },
  });
  // Startværdierne skrives, hver gang en formular åbnes, så en kasseret indtastning ikke hænger ved. Er en anden oplysnings-
  // formular ændret, spørges der først.
  const udfyldRet = (felt: string, o: Oplysning) => {
    const n = 'ed:' + o.assertionId;
    const start = { assertionId: o.assertionId, felt, vaerdi: o.vaerdi, dato: o.dateRaw ?? '',
      kilde: role === 'redaktion' ? retKildeStart(o) : retFritekstStart(o) };
    setEditingAssert(o.assertionId); setRetStart(start);
    setSc(n + ':v', start.vaerdi); setSc(n + ':d', start.dato); aabnKilde(n, start.kilde);
  };
  const udfyldLaesefejl = (f: FeltEvidens, o: Oplysning) => {
    const vaerdi = laesefejlStartvaerdi(f, o);
    setLaesefejlAssert(o.assertionId); setLfStart({ assertionId: o.assertionId, felt: f.felt, vaerdi });
    setSc(`ocr:${o.assertionId}:v`, vaerdi); setSc(`ocr:${o.assertionId}:ok`, '');
  };
  const toemIndtastning = (n: string) => { setSc(n + ':v', ''); setSc(n + ':d', ''); aabnKilde(n); };
  const aabnOplysning = (aabn: () => void) => forladSikkert(aabn, 'oplysning');
  const aabnRet = (felt: string, o: Oplysning) => aabnOplysning(() => { setLaesefejlAssert(null); setAddingFact(null); udfyldRet(felt, o); });
  const aabnLaesefejl = (f: FeltEvidens, o: Oplysning) => aabnOplysning(() => { setEditingAssert(null); setAddingFact(null); udfyldLaesefejl(f, o); });
  const aabnTilfoej = (f: FeltEvidens) => aabnOplysning(() => { setAddingFact(f.factId); setTilfoejFelt(f.felt); toemIndtastning('add:' + f.factId); });
  const aabnNyOplysning = (pid: string, felt: string) => aabnOplysning(() => { setAddingNyFelt({ pid, felt }); toemIndtastning(`ny:${pid}:${felt}`); });
  // Er det åbne billede ikke længere på den netop hentede liste, lukkes dets vindue; ugemte felter i det nævnes.
  // Har redaktøren selv bekræftet, at billedet (og den ugemte tekst, som bekræftelsen nævnte) skal væk, siges det ikke igen.
  const bekraeftetVaekRef = useRef<string | null>(null);
  const lukBilledeHvisVaek = useCallback((liste: { id: string }[], fraBiblioteket: boolean) => {
    const aaben = mediaDetaljeRef.current;
    if (!aaben || (aaben.subjektType === 'media') !== fraBiblioteket) return;
    if (liste.some((m) => m.id === aaben.id)) { bekraeftetVaekRef.current = null; return; } // fx også knyttet til på anden vis
    const tabt = bekraeftetVaekRef.current === aaben.id ? [] : ugemteLinjer(`billede:${aaben.id}`);
    bekraeftetVaekRef.current = null;
    setMediaDetalje(null);
    if (tabt.length) visFejl('Billedvinduet er lukket', 'Billedet findes ikke længere her. Det, du havde skrevet i disse felter, er ikke gemt:', tabt);
  }, [visFejl]);
  const refreshMediaBibliotek = useCallback(() => {
    fetchMediaBibliotek().then((v) => { lukBilledeHvisVaek(v, true); setMediaBibliotek(v); }).catch((e) => setLoadErr(oversaetFejl(String(e?.message ?? e))));
  }, [lukBilledeHvisVaek]);
  // Eksplicit genhentning af medie-fakta efter et LIVE gem/fjern (medie-metadata Task 5). Bruges af
  // onGemFakta/onFjernFakta i renderMediaDetalje — 'tilbagetraekFakta' er en generisk art og udløser
  // derfor IKKE run()'s automatiske MEDIA_ARTER-refetch (MM-08). mediaDetaljeRef-tjekket (samme
  // mønster som run()'s post-write mediaAnvendelse-refetch) beskytter mod at et medie-skift midt i
  // kaldet skriver stale fakta ind for det medie brugeren har forladt.
  const refetchMediaFakta = useCallback(() => {
    const id = mediaDetaljeRef.current?.id;
    if (!id) return Promise.resolve();
    return fetchMediaFakta([Number(id)]).then((m) => {
      // ?? {}: et medie UDEN fakta har ingen kort i map'et — uden fallback ville "intet fundet"
      // forblive umuligt at skelne fra "henter stadig" (begge er undefined), og overlayets loader
      // ville aldrig forsvinde for et medie der reelt bare ikke har kilde-felter endnu.
      if (mediaDetaljeRef.current?.id === id) setMediaFaktaSvar({ id, fakta: m.get(id) ?? {} });
    }).catch((e) => {
      // De viste felter bliver stående: undefined ville skjule sektionen og dermed ugemt tekst i den (#552).
      if (mediaDetaljeRef.current?.id === id) setLoadErr(`Billedets felter kunne ikke hentes igen, så visningen kan være forældet: ${oversaetFejl(String((e as Error)?.message ?? e))}`);
    });
  }, []);

  // --- Personers OCR-kvalitetsark (Task 9b) ---
  const kvSelectedRef = useRef(kvSelected);
  kvSelectedRef.current = kvSelected;
  // Henter hele grid'et — kaldes ved første indgang i kvalitetsark-tilstand (nedenfor, ref-gated
  // så et tilstands-skift frem og tilbage ikke genhenter) OG eksplicit fra "Genindlæs"-knappen.
  const loadKvalitetsark = useCallback(() => {
    setKvLoading(true); setKvError(null);
    fetchPersonKvalitetsark().then((rows) => {
      // Er den valgte række væk, forsvinder kildepanelet; en ugemt rettelse i det må ikke gå tabt uden besked (#552).
      const tabt = ugemteLinjer('ocr');
      if (tabt.length && !rows.some((x) => x.personId === kvSelectedRef.current?.personId)) {
        visFejl('Kildepanelet er lukket', 'Personen findes ikke længere i kvalitetsarket. Denne rettelse er ikke gemt:', tabt);
      }
      setKvRows(rows); setKvLoading(false);
    })
      .catch((e) => { setKvError(oversaetOcrFejl(e)); setKvLoading(false); });
  }, [visFejl]);
  useEffect(() => {
    if (!visKvalitetsark) return;
    if (kvGridFetchedRef.current) return;
    kvGridFetchedRef.current = true;
    loadKvalitetsark();
  }, [visKvalitetsark, loadKvalitetsark]);
  // Korrektionshistorik hentes dovent pr. valgt celle (person+felt) — ALDRIG én gang pr.
  // grid-række. `red_ocr_historik` slår op på (import_key, record_key, felt), ikke person_id —
  // rækker uden importanker viser derfor "ikke tilgængelig" i panelet i stedet for at blive hentet.
  useEffect(() => {
    if (!kvSelected) { setKvHistorik([]); return; }
    const row = kvRows.find((r) => r.personId === kvSelected.personId);
    if (!row || row.importKey === null || row.recordKey === null) { setKvHistorik([]); return; }
    let alive = true;
    setKvHistorikLoading(true);
    fetchOcrHistorik(row.importKey, row.recordKey, kvSelected.felt)
      .then((h) => { if (alive) setKvHistorik(h); })
      .catch(() => { if (alive) setKvHistorik([]); })
      .finally(() => { if (alive) setKvHistorikLoading(false); });
    return () => { alive = false; };
  }, [kvSelected, kvRows]);
  // Listen, med den åbne person, som man kom fra: »Liste« fører tilbage til den.
  const foerArketRef = useRef<string | null>(null);
  // Skift mellem liste og ark afmonterer det, der vises: fra listen kan alt være ugemt, fra arket kun panelets rettelse.
  const skiftPersonVisning = (v: PersonVisning) => {
    if (v === (visKvalitetsark ? 'kvalitetsark' : 'liste')) return;
    forladSikkert(() => {
      setPersonVisning(v);
      const liste = foerArketRef.current ?? skrivAdresse({ entity: 'person' });
      foerArketRef.current = v === 'kvalitetsark' ? window.location.pathname + window.location.search : null;
      navigate(v === 'kvalitetsark' ? skrivAdresse({ entity: 'person', visning: v }) : liste);
    });
  };
  const handleKvSelect = useCallback((sel: { personId: string; felt: OcrFelt }) => {
    const nu = kvSelectedRef.current;
    if (nu?.personId === sel.personId && nu.felt === sel.felt) return;
    forladSikkert(() => { setKvSaveError(null); setKvSelected(sel); }, 'ocr');
  }, [forladSikkert]);
  const handleKvClosePanel = useCallback(() => { setKvSelected(null); setKvSaveError(null); }, []);
  const handleKvOpenPerson = useCallback((id: string) => openRecord('person', id), [openRecord]);
  // Gemning erstatter KUN den returnerede række (matchet på personId) — griddet genhentes
  // aldrig i sin helhed efter et gemt kald (Global Constraints). Kaster videre ved fejl, så
  // OcrKildepanel's `await onSave(...)` afvises (panelet nulstiller intet af sig selv ved fejl —
  // det er `error`-proppen, sat her, der viser fejlen ved næste render).
  const handleKvSave = useCallback(async (input: RetOcrFeltInput) => {
    const celle = kvSelectedRef.current;
    setKvBusy(true); setKvSaveError(null);
    begyndSkrivning(); // en gammel kvittering må ikke stå ved siden af denne skrivning (#552)
    try {
      const noegle = nyHandling();
      let svarTabt = false;
      const updated = await retOcrFelt(input, noegle).catch((e) => {
        if (!(e instanceof GemtUdenSvarFejl)) throw e;
        svarTabt = true; // gemt: rækken, svaret skulle have givet, hentes i stedet
        return fetchPersonKvalitetsarkRaekke(input.personId).catch(() => null);
      });
      hentPersonLinje(input.personId);
      if (!updated) {
        visFejl('Ændringen er gemt', 'OCR-rettelsen er gemt, men rækken kunne ikke hentes igen. Hent siden igen, før du retter mere i den.');
        return;
      }
      setKvRows((rows) => rows.map((r) => (r.personId === updated.personId ? updated : r)));
      const tekst = input.status === 'godkendt' ? ['OCR-læsningen er godkendt', 'godkende OCR-læsningen']
        : input.status === 'udskudt' ? ['OCR-læsningen er udskudt', 'udskyde OCR-læsningen']
          : ['OCR-læsningen er rettet', 'rette OCR-læsningen'];
      visKvittering('gemt', medTabtSvar(tekst[0], svarTabt || undefined), tekst[1], '', { noegle, post: { entity: 'person', id: updated.personId } });
    } catch (e) {
      // Er en anden celle åbnet imens, hører fejlen ikke til ved den: så siges den i fejlvinduet.
      if (kvSelectedRef.current === celle) setKvSaveError(oversaetOcrFejl(e));
      else visFejl(skriveFejlTitel(e, 'OCR-rettelsen fejlede'), oversaetOcrFejl(e));
      throw e;
    } finally {
      setKvBusy(false);
    }
  }, [begyndSkrivning, visKvittering, visFejl, hentPersonLinje]);
  // Stale-fingerprint-genindlæsning af ÉN kilderække (klik på "Genindlæs kilderække" i panelet ved
  // OCR_FINGERPRINT_STALE). Review 37 Y1: henter kun den persons række og erstatter den, som ved gemning.
  const handleKvRefreshRow = useCallback(async (personId: string): Promise<PersonKvalitetsarkRow> => {
    const found = await fetchPersonKvalitetsarkRaekke(personId);
    if (!found) throw new Error('Personen findes ikke længere i kvalitetsarket.');
    setKvRows((rows) => rows.map((r) => (r.personId === found.personId ? found : r)));
    return found;
  }, []);

  // --- Initial load --- (sessionen er allerede genskabt af Redaktion ovenfor)
  // Redaktion collapser IKKE: navne slås op på de rå DB-poster (spec §8 — model holdes separat).
  useEffect(() => {
    loadModel({ collapse: false }).then(setModel).catch((e) => {
      console.warn('[redaktion] model-load fejlede:', e);
      setLoadErr(oversaetFejl(String(e?.message ?? e)));
    });
  }, []);
  const [personTilstand, setPersonTilstand] = useState<'henter' | 'fejl' | 'klar'>('henter');
  const hentPersonlisten = useCallback(() => {
    setPersonTilstand('henter');
    hentAllePersoner().then(() => setPersonTilstand('klar')).catch((e) => { setPersonTilstand('fejl'); setLoadErr(oversaetFejl(String(e?.message ?? e))); });
  }, [hentAllePersoner]);
  useEffect(hentPersonlisten, [hentPersonlisten]);
  // Kilde-liste (udgave-picker) er person-uafhængig → hentes én gang. opretUdgave refresher selv.
  useEffect(() => {
    fetchSources().then((s) => { setSources(s); setKildelisteFejl(false); })
      .catch(() => { setSources([]); setKildelisteFejl(true); });
  }, []);
  const [linjeTilstand, setLinjeTilstand] = useState<'henter' | 'fejl' | 'klar'>('henter');
  const hentLinjer = useCallback(() => {
    setLinjeTilstand('henter');
    fetchLineages().then((l) => { setLineages(l); setLinjeTilstand('klar'); }).catch(() => { setLineages([]); setLinjeTilstand('fejl'); });
  }, []);
  // Linje-listen bruges af 'slaegt'-entiteten og kvalitetsarket — dovent hentet ved første besøg der (ikke ved
  // hver person-visning), refetches ikke når man forlader/genbesøger fanen (lineages.length>0).
  useEffect(() => {
    if ((entity !== 'slaegt' && !visKvalitetsark) || lineages.length > 0) return;
    hentLinjer();
  }, [entity, visKvalitetsark, lineages.length, hentLinjer]);

  // Navigationen kan holdes af vagten (ugemt tekst, #552): valget skifter derfor først, når adressen gør (effekten på path
  // nedenfor), og alt andet, der skal ske sammen med den, ligger i forladSikkert.
  // Skift entitets-fane (sidebar-nav): listen uden valgt post, søgning og filter.
  const goToEntity = (e: string) => navigate(redaktionPath(e, null));
  // Synkroniserer entity/recordId med den AKTUELLE URL (usePath() reagerer BÅDE på egne
  // navigate()-kald OG på browserens back/forward — /simplify-fund: erstatter en hånd-rullet
  // window.addEventListener('popstate', …) med den delte hook router.ts allerede eksponerer).
  useEffect(() => {
    const p = parseRedaktionPath(path);
    // Andre end redaktører ser ikke Overblik og lander på Personer.
    if (p.entity === 'overblik' && session.role !== 'redaktion') { navigate(redaktionPath('person', null), { replace: true, forbiVagt: true }); return; }
    setEntity(p.entity);
    setRecordId(p.recordId);
    setVisning(p.visning);
  }, [path, session.role]);
  // Skift af emne nulstiller alle formularer (de ville ellers stå som ugemte uden at kunne ses, eller følge med til det næste
  // emne). En genindlæsning af samme emne rører dem ikke (hentPerson).
  useEffect(() => {
    setEditingAssert(null); setLaesefejlAssert(null); setAddingFact(null); setAddingNyFelt(null);
    setScratch({}); setKildeValg({}); setKildeFejl({});
    setStoryEditor(null); setRetKildeHaendelse(null);
    setNyUdgave(null); setOpretPerson(null); setEmbedePaa(null); setSkiftSted(null);
    setMediaDedup(null); setMediaPick(null); setMediaForm(TOM_MEDIAFORM);
    if (entity !== 'media') setMediaDetalje(null); // mediebiblioteket åbner selv det valgte billede
    if (recordId) setFortrudtBesked('');
  }, [entity, recordId]);
  // Navigation kan ikke annullere et allerede sendt RPC-kald, men invaliderer dets UI-resultat,
  // så en sen completion aldrig lukker eller overskriver editoren for en anden person.
  useEffect(() => { storySaveGuardRef.current.invalidate(); }, [entity, recordId]);

  // Poster for den åbne slags. Personer og familier bygges af deres egne data (raekker nedenfor).
  const records = useMemo(() => recCache[entity] ?? [], [entity, recCache]);

  // Lazy entitets-liste pr. type, kun ÉN gang (ref-dedup → effekten genkører ikke når cachen fyldes).
  const fetchedRef = useRef<Set<string>>(new Set());
  // De lister, der ikke kunne hentes igen efter en ændring. Hver liste rydder kun sin egen fejl.
  const [godsHentefejl, setGodsHentefejl] = useState<Godsliste[]>([]);
  const visGodsliste = useCallback((e: Godsliste, rs: EntityRecord[]) => {
    setRecCache((c) => ({ ...c, [e]: rs }));
    setGodsHentefejl((f) => f.filter((x) => x !== e));
  }, []);
  const godsGenRef = useRef(0); // et ældre svar må ikke vise godslisten fra før den seneste ændring
  const [listeFejl, setListeFejl] = useState<string[]>([]); // slags, hvis liste ikke kunne hentes
  // Eneste vej til en slags liste. Er den hentet eller på vej, sker der intet.
  const hentListe = useCallback((e: string) => {
    if (!HENTES_SOM_LISTE.includes(e) || fetchedRef.current.has(e)) return;
    fetchedRef.current.add(e);
    const gen = godsGenRef.current;
    const foraeldet = () => (e === 'estate' || e === 'majorat') && gen !== godsGenRef.current; // refreshGodser har taget over
    setListeFejl((f) => f.filter((x) => x !== e));
    hentRaekker(e).then(({ records: rs }) => {
      if (foraeldet()) return;
      if (e === 'estate' || e === 'majorat') visGodsliste(e, rs);
      else setRecCache((c) => ({ ...c, [e]: rs }));
    }).catch(() => {
      if (foraeldet()) return;
      fetchedRef.current.delete(e);
      setListeFejl((f) => [...f, e]);
    });
  }, [visGodsliste]);
  const genhentVaaben = () => { fetchedRef.current.delete('arms'); hentListe('arms'); };
  const mediaInputRef = useRef<HTMLInputElement>(null);
  // Ryd den midlertidige preview-blob-URL når valget skiftes/annulleres/gemmes (undgår at ophobe
  // objectURL'er en session igennem).
  useEffect(() => {
    if (!mediaPick) return;
    return () => URL.revokeObjectURL(mediaPick.previewUrl);
  }, [mediaPick]);
  useEffect(() => {
    if (entity === 'media') { refreshMediaBibliotek(); return; }
    if (entity === 'soeg') { ['estate', 'org', 'source'].forEach(hentListe); return; }
    hentListe(entity);
  }, [entity, refreshMediaBibliotek, hentListe]);
  // #555: godsredigeringens vælgere (gård, majorat, sammenlægning) bruger hele godslisten — også på en majoratside.
  useEffect(() => {
    if (entity === 'majorat' && role === 'redaktion') hentListe('estate');
  }, [entity, role, hentListe]);

  useEffect(() => {
    mediaDetaljeRef.current = mediaDetalje;
    if (!mediaDetalje) { setMediaAnvendelse(undefined); setMediaAnvendelseFejl(''); setMediaFaktaSvar(undefined); return; }
    let aktiv = true;
    setMediaAnvendelse(undefined);
    setMediaAnvendelseFejl('');
    setMediaFaktaSvar(undefined);
    fetchMediaAnvendelse(mediaDetalje.id)
      .then((a) => { if (aktiv) setMediaAnvendelse(a); })
      .catch(() => { if (aktiv) setMediaAnvendelseFejl('Kunne ikke kontrollere anvendelser. Sletning er derfor blokeret.'); });
    // MM-08: samme aktiv-guard som anvendelse-hentningen ovenfor — et hurtigt medie-skift må
    // ikke lade en sen .then() skrive stale fakta ind for det NYE (nu åbne) medie.
    fetchMediaFakta([Number(mediaDetalje.id)])
      .then((m) => { if (aktiv) setMediaFaktaSvar({ id: mediaDetalje.id, fakta: m.get(mediaDetalje.id) ?? {} }); })
      .catch(() => { if (aktiv) setMediaFaktaSvar(undefined); });
    return () => { aktiv = false; };
  }, [mediaDetalje?.id]);
  useEffect(() => {
    setUdrensPreview(undefined);
    if (!mediaDetalje) return;
    const detaljeMedia = entity === 'media'
      ? mediaBibliotek.find((m) => m.id === mediaDetalje.id)
      : media.find((m) => m.id === mediaDetalje.id);
    if (detaljeMedia?.uploadStatus !== 'fjernet') return;
    let aktiv = true;
    fetchUdrensPreview(mediaDetalje.id)
      .then((preview) => { if (aktiv) setUdrensPreview(preview); })
      .catch(() => { if (aktiv) setUdrensPreview(undefined); });
    return () => { aktiv = false; };
  }, [mediaDetalje?.id, entity, mediaBibliotek, media]);
  useEffect(() => {
    if (entity !== 'media') return;
    if (!recordId) { setMediaDetalje(null); return; }
    if (!mediaBibliotek.some((m) => m.id === recordId)) return;
    setMediaDetalje({ id: recordId, subjektType: 'media', subjektId: recordId });
  }, [entity, recordId, mediaBibliotek]);

  // Evidens + narrativ når en person vælges.
  // skipMedia: run()'s post-write reload kalder loadPerson efter ETHVERT gemt ændring (allerede
  // eksisterende, bredt over-fetchende mønster for evidens/narrativer/familie/relationer/sammeSom
  // — urørt her). Medielisten er IKKE føjet ind i den samme ubetingede liste: den er to sekventielle
  // DB-kald (relation→media), så den fetches kun ved persons-valg eller efter en uploadMedia-ændring,
  // ikke ved fx en narrativ- eller privat-toggle-gem (cost-uden-gevinst, /simplify-fund).
  // Generaliseret fra person-only (billeder-i-narrativer 2026-07-05, Slice C3) — genbruges nu også
  // af slægts/linje-narrativ-editoren, samme udgave-fane-tilstand (narrativer/aktivSourceId/
  // narrativUdkast/nyUdgave), blot et andet (subjekt_type, subjekt_id).
  // Generationsvagt (review 37 W3): kun det nyeste kald må skrive udkast-state; et sent svar for en
  // tidligere linje ville ellers lægge dens tekst i editoren for den nu valgte linje.
  const narrativGenRef = useRef(0);
  const loadNarrativer = useCallback((subjektType: string, subjektId: number) => {
    const gen = ++narrativGenRef.current;
    setNarrativer([]); setAktivSourceId(null); setNyUdgave(null); setNarrativFejl(null);
    visNarrativ(TOMT_NARRATIV);
    fetchNarrativer(subjektType, subjektId).then((ns) => {
      if (gen !== narrativGenRef.current) return;
      setNarrativer(ns);
      const first = ns[0];
      setAktivSourceId(first?.sourceId ?? 1);
      visNarrativ(narrativUdkastFra(first));
    }).catch((e) => {
      if (gen !== narrativGenRef.current) return;
      setNarrativer([]); setAktivSourceId(null); visNarrativ(TOMT_NARRATIV);
      setNarrativFejl(oversaetFejl(String((e as Error)?.message ?? e)));
    });
  }, [visNarrativ]);

  // Request-generation: øges ved hvert loadPerson-kald. Hver .then/.catch nedenfor sætter kun state,
  // hvis generationen stadig er den aktuelle — ellers kan et sent svar for person A (valgt før B,
  // men svaret lander sidst) overskrive B's visning, og en forældet fejl ville ligne en aktuel.
  const personGenRef = useRef(0);
  // model lander typisk EFTER personlisten. loadPerson læser den via en ref i stedet for at have
  // den som dependency — ellers genskabes callbacken, effekten nedenfor kører igen, og hele
  // person-pakken hentes om og igangværende redigering nulstilles. Ref frem for at flytte
  // navneopslaget til rendering, fordi fetchPersonFamilie bruger model inde i selve mappingen.
  const modelRef = useRef<Model | null>(model);
  modelRef.current = model;
  // Hvilken model familie sidst blev mappet med (null = navne mangler endnu, vises som '#id').
  const familieModelRef = useRef<Model | null>(null);

  // Materialet har sin egen generation: en genindlæsning uden medier må ikke kassere et mediesvar, der er undervejs.
  const mediaGenRef = useRef(0);
  const visMedia = useCallback((v: PersonMedia[]) => { lukBilledeHvisVaek(v, false); setMedia(v); }, [lukBilledeHvisVaek]);

  // Historielisten rettes på stedet efter et bekræftet gem, så »Redigér« og spørgsmålet om synlighed aldrig bygger på den gamle
  // udgave, mens der hentes, eller hvis hentningen fejler (#552). En hentning, der er begyndt før, må ikke sætte den gamle tilbage.
  const historieHentningRef = useRef(0);
  const retHistorier = useCallback((ret: (alle: StoryPost[]) => StoryPost[]) => { historieHentningRef.current++; setStories(ret); }, []);

  // Et svar gælder kun, når der ikke er begyndt en nyere indlæsning (gen). Rollen læses af en ref, så loadPerson ikke
  // skifter identitet med den.
  const hentRelationer = useCallback((id: string, gen: number, meld?: (e: unknown) => void) => {
    const aktuel = () => gen === personGenRef.current;
    fetchPersonRelationer(id, { redaktion: rolleRef.current === 'redaktion' }).then((v) => { if (aktuel()) setRelationer(v); })
      .catch((e) => {
        if (aktuel()) setRelationer((cur) => cur ?? []);
        if (meld) meld(e); else if (aktuel()) setForaeldet(oversaetFejl(String((e as Error)?.message ?? e)));
      });
  }, []);

  // Fejlen står i felterne, der bruger koblingerne: en tom liste ville ligne »ingen« (#860 R39-12).
  const hentSammeSom = useCallback((id: string, gen: number) => {
    const aktuel = () => gen === personGenRef.current;
    fetchSammeSomLinks(id).then((v) => { if (aktuel()) { setSammeSom(v); setSammeSomHentning(null); } })
      .catch((e) => { console.warn('[redaktion] samme-person-koblinger kunne ikke hentes:', e); if (aktuel()) setSammeSomHentning('fejl'); });
  }, []);
  const hentSammeSomIgen = (id: string) => { setSammeSomHentning('igen'); hentSammeSom(id, personGenRef.current); };

  // Henter personens data og lader både visning og formularer stå, til svarene kommer. Bruges efter en skrivning på samme
  // person: kun den formular, der blev gemt, lukker (det gør kalderen selv), og fejler hentningen, bliver det viste stående.
  const hentPerson = useCallback((id: string, opts?: { skipMedia?: boolean; nyPerson?: boolean }) => {
    const gen = ++personGenRef.current;
    const aktuel = () => gen === personGenRef.current;
    const meldFejl = opts?.nyPerson ? setLoadErr : setForaeldet;
    const meld = (e: unknown) => { if (aktuel()) meldFejl(oversaetFejl(String((e as Error)?.message ?? e))); };
    setForaeldet(null);
    setHaendelseNotice('');
    fetchPersonEvidence(id).then((v) => { if (aktuel()) setEvidence(v); }).catch(meld);
    fetchHaendelserForPerson(id).then((v) => { if (aktuel()) setHaendelser(v); }).catch(meld);
    const historieNr = ++historieHentningRef.current;
    fetchStoriesForPerson(id).then((v) => { if (aktuel() && historieNr === historieHentningRef.current) setStories(v); }).catch(meld);
    // Fejl meldes via loadErr (tidligere blev de til tom state og lignede "ingen data"); tom state sættes kun, når intet er hentet.
    familieModelRef.current = modelRef.current;
    fetchPersonFamilie(id, modelRef.current).then((v) => { if (aktuel()) setFamilie(v); })
      .catch((e) => { if (aktuel()) setFamilie((cur) => cur ?? { somPartner: [], somBarn: [] }); meld(e); });
    hentRelationer(id, gen, meld);
    hentSammeSom(id, gen);
    if (!opts?.skipMedia) {
      const mediaGen = ++mediaGenRef.current;
      fetchRedPersonMedia(id).then((v) => { if (mediaGen === mediaGenRef.current) visMedia(v); })
        .catch((e) => { if (mediaGen === mediaGenRef.current) meldFejl(oversaetFejl(String((e as Error)?.message ?? e))); });
    }
  }, [visMedia, hentRelationer, hentSammeSom]);
  // En ny person: den forriges data væk først, så de aldrig står under det nye navn. Formularerne nulstiller postskiftet.
  const loadPerson = useCallback((id: string) => {
    setEvidence(null); setHaendelser([]); setStories([]); setNarrativFokus(null); setFamilie(null); setRelationer(null); setSammeSom([]); setSammeSomHentning(null); setMedia([]);
    // Person/DAA-narrativer læses kun af den record-bundne editor. Den generiske
    // source-nøglede læser er fortsat kun til slægt/linje-editoren nedenfor.
    setNarrativer([]); setAktivSourceId(null); visNarrativ(TOMT_NARRATIV);
    hentPerson(id, { nyPerson: true });
  }, [hentPerson, visNarrativ]);

  // En åben formular må ikke pege på noget, der er væk efter en genindlæsning: den lukkes, og var den ændret, vises teksten. En
  // urørt rettelse får i stedet den nye værdi. Er formularen selv ved at blive gemt, afgør dens eget svar det.
  const visteFoer = useRef<{ evidence: PersonEvidence | null; stories: StoryPost[] }>({ evidence: null, stories: [] });
  useEffect(() => {
    const foer = visteFoer.current.evidence;
    if (!evidence || foer === evidence) { visteFoer.current.evidence = evidence; return; }
    const gemmesNu = [retNoegle, 'ocr:' + laesefejlAssert, 'add:' + addingFact, nyFormNoegle].some((n) => gemmerKilde[n]);
    if (gemmesNu) return; // effekten kører igen, når svaret er kommet
    visteFoer.current.evidence = evidence;
    if (!foer) return; // en ny person: formularerne er netop nulstillet
    const fakta = Object.values(evidence.felter).flat();
    const find = (assertionId: number | null) => {
      for (const f of fakta) { const o = f.oplysninger.find((x) => x.assertionId === assertionId); if (o) return { f, o }; }
      return null;
    };
    const tabt: string[] = [];
    const indtastet = (n: string) => [sc(n + ':v'), sc(n + ':d'), kv(n).sideTrykt, kv(n).note].filter((x) => x.trim()).join(' · ');
    if (editingAssert !== null) {
      const nu = find(editingAssert);
      if (!nu) { if (retAendret) tabt.push(`${feltEtiket(retStart!.felt)}: ${indtastet(retNoegle)}`); setEditingAssert(null); }
      else if (!retAendret) udfyldRet(nu.f.felt, nu.o);
    }
    if (laesefejlAssert !== null) {
      const nu = find(laesefejlAssert);
      if (!nu) { if (lfAendret) tabt.push(`${feltEtiket(lfStart!.felt)}: ${sc(`ocr:${laesefejlAssert}:v`)}`); setLaesefejlAssert(null); }
      else if (!lfAendret) udfyldLaesefejl(nu.f, nu.o);
    }
    if (addingFact !== null && !fakta.some((f) => f.factId === addingFact)) {
      if (harIndtastning('add:' + addingFact)) tabt.push(`${feltEtiket(tilfoejFelt)}: ${indtastet('add:' + addingFact)}`);
      setAddingFact(null);
    }
    // Feltet har fået sin første oplysning: formularen »opret den første« har ikke længere et kort at stå i.
    if (addingNyFelt && !MANGE_FELT.has(addingNyFelt.felt) && evidence.felter[addingNyFelt.felt]?.length) {
      if (harIndtastning(nyFormNoegle)) tabt.push(`${feltEtiket(addingNyFelt.felt)}: ${indtastet(nyFormNoegle)}`);
      setAddingNyFelt(null);
    }
    if (tabt.length && role === 'redaktion') visFejl('En formular er lukket', 'Oplysningen er ændret eller slettet imens. Det, du havde skrevet, er ikke gemt:', tabt);
    // Kun nye data (eller et afsluttet gem) udløser kontrollen; resten læses, som det er nu.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [evidence, gemmerKilde]);
  useEffect(() => {
    const foer = visteFoer.current.stories;
    visteFoer.current.stories = stories;
    const id = storyEditor?.storyId;
    const nu = stories.find((x) => x.id === id);
    if (nu && storyEditor && storyStart) {
      const ny = storyUdkastFra(nu);
      setStoryEditor(medNyeStoryData(storyEditor, storyStart, ny));
      setStoryStart(storyStart.kilder === null ? { ...ny, kilder: null } : ny);
      return;
    }
    // Kun en historie, der var på listen og nu er væk: en nyoprettet kan mangle på den, til listen er hentet.
    if (id == null || !foer.some((x) => x.id === id)) return;
    storySaveGuardRef.current.invalidate();
    if (storyAendret && role === 'redaktion') visFejl('Historien er lukket', 'Historien findes ikke længere. Det, du havde skrevet, er ikke gemt:', [storyEditor!.titel, storyEditor!.tekst].filter(Boolean));
    setStoryEditor(null);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [stories]);

  // Når model lander efter personen: kun familie-navnene (mappet med model) genhentes — ingen
  // nulstilling af redigeringstilstand. Samme generation som det igangværende loadPerson, så et
  // nyere personskift kasserer svaret.
  useEffect(() => {
    if (!model || entity !== 'person' || !recordId || familieModelRef.current !== null) return;
    const gen = personGenRef.current;
    familieModelRef.current = model;
    fetchPersonFamilie(recordId, model)
      .then((v) => { if (gen === personGenRef.current) setFamilie(v); })
      .catch((e) => { if (gen === personGenRef.current) setLoadErr(oversaetFejl(String((e as Error)?.message ?? e))); });
  }, [model, entity, recordId]);

  // Skift aktiv udgave-fane; udkastet bliver den fanes gemte narrativ. Er teksten eller »Ny udgave« ændret, spørges der først.
  const vaelgUdgave = (sourceId: number | null) => {
    if (narrativGemmerRef.current) return;
    if (sourceId === aktivSourceId) { forladSikkert(() => setNyUdgave(null), NY_UDGAVE_NOEGLE); return; }
    forladSikkert(() => {
      setAktivSourceId(sourceId); setNyUdgave(null);
      visNarrativ(narrativUdkastFra(narrativer.find((x) => x.sourceId === sourceId)));
    }, 'narrativ');
  };

  // Indsæt et token ved cursor-position i narrativ-textarea'en (billeder-i-narrativer 2026-07-05,
  // Slice C2). setSelectionRange kræver at elementet har fokus igen — refocus FØR det, ellers
  // flytter browseren blot cursor uden effekt.
  const insertNarrativToken = useCallback((token: string) => {
    const r = insertAt(narrativUdkast.tekst, narrativSelPos.current, token);
    setNarrativUdkast((u) => ({ ...u, tekst: r.text }));
    narrativSelPos.current = r.cursor;
    requestAnimationFrame(() => {
      const el = narrativTextareaRef.current;
      if (el) { el.focus(); el.setSelectionRange(r.cursor, r.cursor); }
    });
  }, [narrativUdkast.tekst]);

  // Opret en ny DAA-udgave (source) via det delte submitChange-flow — så dry-run/staging/rolle-
  // routing honoreres som for al anden skrivning. På LIVE bruges det nye source-id straks (skift
  // aktiv fane, tomt udkast); på dry-run vises kun previewet (intet oprettet).
  // ny: den netop oprettede udgave. Kan listen ikke hentes, står den der alligevel, så fanen har sit navn.
  const hentKilderEfterNyUdgave = useCallback(async (ny?: SourceRow) => {
    try {
      setSources(await fetchSources()); // udgave-listen er global
      setKildelisteFejl(false);
    } catch (e) {
      if (ny) setSources((alle) => (alle.some((k) => k.id === ny.id) ? alle : [...alle, ny]));
      setLoadErr(`${ny && ny.slags !== 'DAA-udgave' ? 'Kilden' : 'Udgaven'} er gemt, men kildelisten kunne ikke hentes igen. Hent siden igen, før du opretter flere. ${oversaetFejl(String((e as Error)?.message ?? e))}`);
    }
  }, []);
  const opretUdgave = useCallback(async () => {
    if (!nyUdgave || !nyUdgave.titel.trim() || narrativGemmerRef.current) return;
    narrativGemmerRef.current = true; setNarrativGemmer(true);
    const change: Change = { art: 'opretKilde', subjektType: 'source', subjektId: '', payload: {
      titel: nyUdgave.titel.trim(), slags: 'DAA-udgave',
      udgave: nyUdgave.udgave.trim() || null, aar: nyUdgave.aar.trim() ? Number(nyUdgave.aar) : null } };
    // Editorens identitet ved start: skifter redaktøren til en anden linje/record undervejs, må
    // svaret ikke sætte fane og udkast i den nu viste editor (review 37).
    const gen = narrativGenRef.current;
    try {
      const sted = begyndSkrivning();
      const res = await submitChange(change, { dryRun, role });
      visSvar(change, res, { sted });
      if (!res.dryRun && res.direkte && res.result != null) {
        // Skrivningen er bekræftet: formularen lukkes, før listen hentes, så en hentefejl ikke ligner et mislykket gem.
        if (gen === narrativGenRef.current) { setNyUdgave(null); meldGemt(NY_UDGAVE_NOEGLE); }
        const { titel, slags, udgave, aar } = change.payload as Omit<SourceRow, 'id'>;
        await hentKilderEfterNyUdgave({ id: Number(res.result), titel, slags, udgave, aar });
        if (gen !== narrativGenRef.current) return;
        // En ugemt tekst i den viste udgave må ikke forsvinde, fordi den nye bliver valgt.
        forladSikkert(() => { setAktivSourceId(Number(res.result)); visNarrativ(TOMT_NARRATIV); }, 'narrativ');
      }
    } catch (e) {
      if (e instanceof GemtUdenSvarFejl) {
        // Udgaven findes, men dens id er ukendt: den vælges på listen i stedet for at blive oprettet igen.
        if (gen === narrativGenRef.current) { setNyUdgave(null); meldGemt(NY_UDGAVE_NOEGLE); }
        visFejl(skriveFejlTitel(e, ''), 'Udgaven er oprettet, men svaret gik tabt. Vælg den på listen under »+ Ny udgave« i stedet for at oprette den igen.');
        await hentKilderEfterNyUdgave();
      } else visFejl(skriveFejlTitel(e, 'Ny udgave fejlede'), oversaetFejl(String((e as Error)?.message ?? e)));
    }
    finally { narrativGemmerRef.current = false; setNarrativGemmer(false); }
  }, [nyUdgave, dryRun, role, begyndSkrivning, visSvar, visFejl, visNarrativ, forladSikkert, meldGemt, submitChange, hentKilderEfterNyUdgave]);
  // Et valg-skift (også person → linje/objekt) gør alle igangværende person- og narrativsvar forældede.
  // Deklareret FØR indlæsnings-effekten, så loadPerson's egen generation efterfølgende er den nyeste.
  useEffect(() => {
    personGenRef.current++; narrativGenRef.current++; mediaGenRef.current++;
  }, [entity, recordId]);
  useEffect(() => {
    if (entity === 'person' && recordId && !visSamlet) loadPerson(recordId); // den samlede side henter selv
  }, [entity, recordId, visSamlet, loadPerson]);

  // Sørg for at picker-entiteten er hentet når picker åbner.
  useEffect(() => {
    const ent = picker?.kind === 'gods' ? 'estate' : null;
    if (ent && !recCache[ent]) hentListe(ent);
  }, [picker, recCache, hentListe]);
  useEffect(() => {
    if (!mediaTilknytPicker) return;
    const ent = mediaTilknytPicker.maalType === 'estate' ? 'estate'
      : mediaTilknytPicker.maalType === 'coat_of_arms' ? 'arms' : null;
    if (ent && !recCache[ent]) hentListe(ent);
    if (mediaTilknytPicker.maalType === 'lineage' && lineages.length === 0) hentLinjer();
  }, [mediaTilknytPicker, recCache, lineages.length, hentListe, hentLinjer]);

  const curPerson = persons.find((p) => p.id === recordId) ?? null;
  const { andre: andrePoster, proevIgen: hentAndrePosterIgen } = useAndrePoster(entity === 'person' && !visSamlet ? recordId : null, sammeSom, model);
  // Skifter det viste majorat art, forsvinder det af majoratlisten. Siden bliver stående til næste valg: de andre formularer på den
  // kan have ugemt tekst (#552).
  const vistMajoratRef = useRef<string | null>(null);
  const iListen = records.find((r) => r.id === recordId) ?? null;
  if (entity !== 'majorat') vistMajoratRef.current = null;
  else if (iListen) vistMajoratRef.current = recordId;
  const curRecord = iListen
    ?? (entity === 'majorat' && recordId && vistMajoratRef.current === recordId ? (recCache.estate ?? []).find((r) => r.id === recordId) : null) ?? null;

  const vaabenId = entity === 'arms' && role === 'redaktion' ? curRecord?.id : undefined;
  const [vaabenRevision, setVaabenRevision] = useState(0);
  const vaabenNoegle = vaabenId == null ? undefined : `${vaabenId}:${vaabenRevision}`;
  const [vaabenEjere, setVaabenEjere] = useState<{
    noegle: string; data?: Awaited<ReturnType<typeof fetchVaabenEjere>>; fejl?: string;
  }>();
  useEffect(() => {
    setVaabenEjere(undefined);
    if (vaabenNoegle == null) return;
    let aktiv = true;
    fetchVaabenEjere().then((data) => {
      if (aktiv) setVaabenEjere({ noegle: vaabenNoegle, data });
    }).catch((e) => {
      if (aktiv) setVaabenEjere({ noegle: vaabenNoegle, fejl: oversaetFejl(String(e?.message ?? e)) });
    });
    return () => { aktiv = false; };
  }, [vaabenNoegle]);

  // Slægts/linje-narrativ-editor (billeder-i-narrativer 2026-07-05, Slice C3): recordId 'generelt'
  // → den faste sentinel (SLAEGT_SUBJEKT_ID, ikke en fremmednøgle); ethvert andet recordId → et
  // lineage.id (fra fetchLineages, valgt i renderList's slaegt-gren).
  const slaegtSubjekt = useMemo(() => {
    if (entity !== 'slaegt' || !recordId) return null;
    if (recordId === 'generelt') return { type: 'slaegt' as const, id: SLAEGT_SUBJEKT_ID, label: GENERELT };
    const l = tekstlinjer.find((x) => x.id === recordId);
    return l ? { type: 'lineage' as const, id: Number(l.id), label: l.label } : null;
  }, [entity, recordId, tekstlinjer]);
  // Den række, slægtsnavnet står på: skrivemåder af det hører til den, uanset hvilken af slægtens linjer der er åben.
  const slaegtensRod = useMemo(() => {
    const slaegt = slaegtSubjekt?.type === 'lineage' ? lineages.find((l) => l.id === slaegtSubjekt.id)?.slaegt_id : null;
    return slaegt == null ? null : slaegtsroedder(lineages)[String(slaegt)] ?? null;
  }, [slaegtSubjekt, lineages]);
  useUgemt({
    noegle: `narrativ:tekst:${slaegtSubjekt?.type}:${slaegtSubjekt?.id}:${aktivSourceId}`, navn: `Slægtstekst: ${slaegtSubjekt?.label ?? ''}`,
    aendret: role === 'redaktion' && slaegtSubjekt !== null && (narrativUdkast.tekst !== narrativStart.tekst
      || narrativUdkast.privat !== narrativStart.privat || narrativUdkast.side !== narrativStart.side),
    nulstil: () => setNarrativUdkast(narrativStart),
  });
  useUgemt({
    noegle: NY_UDGAVE_NOEGLE, navn: 'Ny udgave',
    aendret: role === 'redaktion' && slaegtSubjekt !== null && nyUdgave !== null && Object.values(nyUdgave).some((x) => x !== ''),
    nulstil: () => setNyUdgave(null),
  });
  useEffect(() => {
    if (!slaegtSubjekt) return;
    loadNarrativer(slaegtSubjekt.type, slaegtSubjekt.id);
    setMedia([]);
    if (slaegtSubjekt.type !== 'lineage') return;
    let aktiv = true;
    fetchRedObjectMedia('lineage', String(slaegtSubjekt.id))
      .then((v) => { if (aktiv) setMedia(v); }).catch(() => { if (aktiv) setMedia([]); });
    return () => { aktiv = false; };
    // Kun et nyt emne: linjelisten giver et nyt objekt for samme emne, og en genhentning ville overskrive det skrevne.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [slaegtSubjekt?.type, slaegtSubjekt?.id, loadNarrativer]);

  // Er den valgte udgave fortrudt, hentes teksten igen. Med ugemt tekst spørges der først; bliver redaktøren, står teksten,
  // og editoren forklarer, hvorfor den ikke kan gemmes.
  const udgaveFortrudt = fortrudtKilde !== null && aktivSourceId === fortrudtKilde;
  useEffect(() => {
    if (!udgaveFortrudt || !slaegtSubjekt) return;
    const { type, id } = slaegtSubjekt;
    const sted = valgtRef.current.recordId;
    forladSikkert(() => { if (valgtRef.current.recordId === sted) loadNarrativer(type, id); }, 'narrativ');
    // Kun en ny fortrydelse (eller valget af den fortrudte udgave) udløser det; samme emne må ikke spørge igen.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [fortrudtKilde, aktivSourceId]);

  // Objekt-foto (Slice 0h): estate/arms er de eneste generiske entiteter med et materiale-galleri
  // (jf. renderGenericEditor). Genbruger person-editorens media/mediaPick/mediaForm-state — de to
  // render-stier er gensidigt udelukkende via `entity`, så der er ingen race på delt state.
  const refreshObjMedia = useCallback(() => {
    if (!HAR_OBJEKT_MATERIALE.has(entity) || !curRecord) return;
    const db = ENTITY_DB[entity];
    const ent = entity, id = curRecord.id;
    // Fejler en genhentning, bliver det viste materiale (og et åbent billedvindue) stående.
    fetchRedObjectMedia(db.type, id)
      .then((v) => { if (erValgt(ent, id)) visMedia(v); })
      .catch((e) => { if (erValgt(ent, id)) setLoadErr(oversaetFejl(String((e as Error)?.message ?? e))); });
  }, [entity, curRecord, erValgt, visMedia]);
  useEffect(() => {
    if (!HAR_OBJEKT_MATERIALE.has(entity)) return;
    setMedia([]);
    refreshObjMedia();
    // refreshObjMedia afhænger kun af entity+curRecord.id reelt (curRecord-objektet skifter
    // reference oftere end det); undgår gen-fetch-loop på uændret post.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [entity, curRecord?.id]);

  // Person-browse spejler Følgesvend: driv af den redaktør-authoritative `persons` (RedPerson har
  // allerede id/navn/born) + linje-metadata fra `model.lineage`. id-rummene flugter fordi redaktør-
  // modellen loades `collapse:false` (model-person-id == rå RedPerson-id); et `name`-alias lader
  // RedPerson opfylde buildBrowse's minimale BrowsePerson-shape. Kun beregnet for person-entiteten
  // (null ellers) — så et søge-tastetryk under fx Kilder ikke browser hele slægten unødigt.
  const linjeList = useMemo(() => {
    const navne = Object.fromEntries(slaegter.flatMap((s) => (s.id ? [[s.id, s.navn]] : [])));
    return model ? medSynligeSlaegter(model, null, navne).lineage?.list ?? [] : []; // mærker de linjer, der kun er slægten selv
  }, [model, slaegter]);
  const linjegrupper = useMemo(() => filterlinjerUnderSlaegt(slaegter, linjeList), [slaegter, linjeList]);
  const linjetekst = (l: { linje: string; navn: string | null; kunSlaegten?: boolean }) =>
    (l.kunSlaegten ? slaegter.find((s) => s.id === slaegtIdAfNoegle(l.linje))?.navn : null) ?? l.navn ?? `Linje ${l.linje}`;
  // Listens nøgler er kanoniske (én pr. linje på tværs af udgaver); filtret slår op i samme nøglerum.
  const linjeByPerson = useMemo(() => (model?.lineage ? kanoniskeLinjerPrPerson(model.lineage) : undefined), [model]);
  // Uden valgt post fylder listen hele bredden. Billeder har sin egen opdeling, og kun redaktionen har en liste over familier.
  const kunListe = !recordId && entity !== 'media' && (entity !== 'family' || role === 'redaktion');
  const smalSkaerm = useSmalSkaerm();
  const postVisning = smalSkaerm && entity === 'person' && role === 'redaktion' ? 'samlet' as const : null; // R40-11
  const linjenavne = useMemo(() => {
    const navne = new Map(linjeList.map((l) => [l.linje, l.navn ?? `Linje ${l.linje}`]));
    return Object.fromEntries(Object.entries(linjeByPerson ?? {}).map(([id, l]) => [id, l.map((x) => navne.get(x) ?? x)]));
  }, [linjeList, linjeByPerson]);
  const { kolonner, fejl: kolonneFejl } = useKolonner(entity, kunListe && role === 'redaktion', skriveRevision + aendringsRevision);
  const foraeldreFilter = entity === 'person' && adresse.filter === FORAELDRE_MAERKE;
  const { mangler, proevIgen: hentManglerIgen } = useForaeldreMangler(entity === 'person' && role === 'redaktion' && (kunListe || foraeldreFilter), skriveRevision + aendringsRevision);
  // Et sted kan være rettet fra en anden side, så godslisterne hentes igen, næste gang de åbnes.
  useEffect(() => {
    if (entity === 'estate' || entity === 'majorat') return; // de henter selv igen (refreshGodser)
    fetchedRef.current.delete('estate');
    fetchedRef.current.delete('majorat');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [skriveRevision, aendringsRevision]);
  const aarFor = useMemo(() => { const aar = new Map(persons.map((p) => [p.id, p.aar])); return (id: number) => aar.get(String(id)); }, [persons]);
  // Personer og familier vises både i deres liste og i søgningen; personerne også i vælgeren (barn, partner, samme person).
  const personliste = useMemo(() => (entity === 'person' || entity === 'soeg' || picker
    ? personRaekker(persons, bogPladser(sources, model?.bogNrBy, linjenavne), mangler instanceof Set ? mangler : undefined, (id) => model?.foedenavne?.[id]) : []),
  [entity, picker, persons, sources, model, linjenavne, mangler]);
  const familieliste = useMemo(() => {
    if (!Array.isArray(familieArk) || (entity !== 'family' && entity !== 'soeg')) return [];
    const navne = new Map(persons.map((p) => [p.id, p.navn]));
    return familieRaekker(familieArk, (id) => navne.get(id) ?? `#${id}`, sources);
  }, [entity, familieArk, persons, sources]);
  // Den åbne liste: alle rækker og de viste. Personer søges og filtreres som de andre; buildBrowse står for linje, rækkefølge og bogstaver.
  const raekker = useMemo((): ListeRaekke[] => {
    if (entity === 'person') return personliste;
    if (entity === 'family') return familieliste;
    const udgaveAf = (id: string) => sources.find((s) => s.id === lineages.find((l) => String(l.id) === id)?.source_id)?.udgave ?? '';
    // Slægts/linje-tekster (Slice C3): »Generelt« (fast sentinel) og én række pr. linje, samlet pr. slægt.
    if (entity === 'slaegt') {
      const linje = (id: string, navn: string, noegle: string, slaegt?: string, sted = ''): ListeRaekke => ({ id, navn, noegle, sted, maerker: [], soegetekst: slaegt ? [navn, slaegt] : [navn], aar: [] });
      return [linje('generelt', GENERELT, 'hele slægten'), ...tekstlinjer.map((l) => linje(l.id, l.label, l.sub, l.slaegt?.navn, udgaveAf(l.id)))];
    }
    return postRaekker(entity, records).map((r) => ({ ...r, sted: [r.sted, kolonner.get(r.id)].filter(Boolean).join(' · ') }));
  }, [entity, personliste, familieliste, sources, tekstlinjer, records, kolonner, lineages]);
  const listeTilstand = (e: string): 'henter' | 'fejl' | 'klar' => (e === 'person' ? (persons.length ? 'klar' : personTilstand)
    : e === 'family' ? (familieArk === undefined ? 'henter' : familieArk === 'fejl' ? 'fejl' : 'klar')
      : e === 'slaegt' ? linjeTilstand
        : recCache[e] ? 'klar' : listeFejl.includes(e) || godsHentefejl.some((g) => g === e) ? 'fejl' : 'henter');
  const hentListenIgen = (e: string) => (e === 'person' ? void hentPersonlisten() : e === 'family' ? genhentFamilier() : e === 'slaegt' ? hentLinjer() : hentListe(e));
  // Familier og steder har kun redaktører adgang til.
  const soegeKilder = useMemo(() => {
    if (entity !== 'soeg') return {};
    const kilde = (e: string, r: () => ListeRaekke[]) => { const t = listeTilstand(e); return t === 'klar' ? r() : t; };
    return { person: kilde('person', () => personliste), ...(role === 'redaktion' ? { family: kilde('family', () => familieliste) } : {}),
      ...Object.fromEntries(['estate', 'org', 'source'].map((e) => [e, kilde(e, () => postRaekker(e, recCache[e] ?? []))])) };
    // listeTilstand læser kun det, der står her.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [entity, role, personliste, familieliste, recCache, listeFejl, godsHentefejl, familieArk, persons, personTilstand]);
  const fundne = useMemo(() => filtrer(raekker, entity, adresse), [raekker, entity, adresse]);
  // En linje, der ikke findes (længere), afgrænser ikke.
  const activeLinje = linjeList.some((l) => l.linje === adresse.linje) ? adresse.linje : null;
  const personBrowse = useMemo(() => {
    if (entity !== 'person') return null;
    const foedt = new Map(persons.map((p) => [p.id, p.born]));
    const b = buildBrowse(fundne.map((x) => ({ ...x, name: x.navn, born: foedt.get(x.id) ?? null })), '', adresse.sortering === 'aar' ? 'aar' : 'navn', query.trim() ? null : adresse.bogstav, { linjeByPerson, activeLinje });
    return { ...b, grouped: b.grouped && !query.trim() }; // bogstaver kun uden søgning
  }, [entity, persons, fundne, adresse.sortering, adresse.bogstav, query, linjeByPerson, activeLinje]);
  const viste: ListeRaekke[] = personBrowse ? (personBrowse.grouped ? personBrowse.groups.flatMap((g) => g.people) : personBrowse.flat) : fundne;

  // Udgaver personen endnu ikke har en narrativ i — kandidater til "+ Ny udgave"-picker.
  const ledigeSources = useMemo(
    () => sources.filter((s) => !narrativer.some((n) => n.sourceId === s.id)),
    [sources, narrativer],
  );
  const tidslinje = useMemo(
    () => buildTidslinje(haendelser, evidence ?? { felter: {}, koen: null }),
    [haendelser, evidence],
  );

  // Hop fra en hændelse til den tekst, den er bygget af. Personens biografi redigeres i kildepost-editoren
  // (PersonNarrativeRecordEditor), ikke i slægtens tekstfelt, så hoppet sendes dertil som et fokus.
  const hopTilHaendelse = useCallback((post: (typeof tidslinje)[number]) => {
    if (post.narrativeId == null) return;
    const narrativeId = post.narrativeId;
    setHaendelseNotice('');
    setNarrativFokus((f) => ({ sourceId: post.sourceId ?? null, narrativeId, klausul: post.klausul, noegle: (f?.noegle ?? 0) + 1 }));
  }, []);
  const vedNarrativFokus = useCallback((fundet: boolean) => {
    if (!fundet) setHaendelseNotice('Klausulen står ikke længere i teksten. Er den allerede rettet, retter hændelsen sig, når hændelserne bygges igen.');
  }, []);

  // --- Skrivning ---
  // I en ref, så et gem altid ser de nyeste år og familier.
  const aarstalsgrundlag = useRef<AarstalsGrundlag>({ persons: [], familier: [] });
  aarstalsgrundlag.current = { persons, model, aabenFamilie: entity === 'person' && recordId && familie ? { personId: recordId, familie } : undefined,
    familier: Array.isArray(familieArk) ? familieArk : [] };
  // R40-02: år, der ikke kan passe sammen, giver et spørgsmål, før noget sendes. Nej = intet gemt, og formularen bliver stående.
  // `true` uden Promise, når der intet er at spørge om: så sendes gemmet straks, som før.
  const aarstalOk = useCallback((change: Change, kobling?: Change): true | Promise<boolean> => {
    const linjer = role === 'redaktion' ? aarstalslinjer(change, aarstalsgrundlag.current, kobling) : [];
    return !linjer.length || new Promise<boolean>((svar) => spoergAarstalRef.current({
      titel: 'Kan årstallene passe?', tekst: linjer.map((l) => <div key={l}>{l}</div>), knap: 'Gem alligevel',
      fortrydelse: 'Skriver kilden det sådan, kan du godt gemme det.', udfoer: async () => svar(true), annuller: () => svar(false),
    }));
  }, [role]);
  const run = useCallback(async (change: Change, titel: string,
    options?: { refresh?: boolean; kastFejl?: boolean; kastKildeFejl?: boolean; kvittering?: boolean; noegle?: string; samlet?: boolean; post?: KvitteringPost; onKvittering?: (k: { nr: number; antalSaet: Promise<number | null> }) => void; onKonflikt?: (tekst: string) => boolean;
      aarstal?: 'spurgt' | Change }) => {
    // aarstal: 'spurgt' = der er allerede svaret; en ændring = den kobling, der følger efter oprettelsen.
    const aarstal = options?.aarstal === 'spurgt' || aarstalOk(change, options?.aarstal);
    if (aarstal !== true && !await aarstal) return undefined;
    // post: den række, der skrives til, når den ikke er den åbne (den samlede side, #552).
    // kvittering: false = delskrivning i en samlet handling (fx historiens kilder): hovedhandlingens kvittering bliver stående.
    const medKvittering = options?.kvittering !== false;
    const aaben = medKvittering ? begyndSkrivning() : undefined;
    const sted = options?.post ?? aaben;
    try {
      let svarTabt = false;
      const res = await submitChange(change, { dryRun, role, noegle: options?.noegle }).catch((e) => {
        if (!(e instanceof GemtUdenSvarFejl)) throw e;
        // Gemt, men svaret (fx et nyt id) er tabt: det meldes, og kalderen går videre som efter ethvert andet gem. Blev
        // formularen stående, ville det næste klik gemme det samme igen.
        svarTabt = true;
        visFejl(skriveFejlTitel(e, ''), e.message);
        return { dryRun: false as const, direkte: true, call: planCall(change, role), noegle: e.noegle, result: undefined, svarTabt: true as const };
      });
      if (medKvittering && !svarTabt) {
        const vist = visSvar(change, res, { sted, samlet: options?.samlet });
        options?.onKvittering?.(vist);
      }
      // Review 37 R37P11-2 (review-fund): personlisten hentes kun én gang, så privat/levende opdateres her efter en
      // direkte ændring. Ellers viser knapperne den gamle tilstand og tilbyder samme retning igen.
      if (!dryRun && res.direkte && (change.art === 'setPrivat' || change.art === 'setLevende')) {
        const felt = change.art === 'setPrivat' ? 'privat' : 'levende';
        const ny = change.payload?.[felt];
        if (typeof ny === 'boolean') setPersons((ps) => ps.map((p) => (p.id === change.subjektId ? { ...p, [felt]: ny } : p)));
      }
      if (!dryRun && res.direkte && change.subjektType === 'person' && change.subjektId
        && change.art !== 'sletPerson' && change.art !== 'sletPersonHelt') hentPersonLinje(change.subjektId);
      // sletRelation dækker også ikke-media unlinks (hverv/gods) — en ekstra, harmløs medie-refetch
      // for dem er billigere end at holde to separate art-lister i sync (/simplify-fund).
      const mediaChanged = MEDIA_ARTER.has(change.art);
      // Review 37 W1: genindlæs kun, hvis redaktøren stadig står på samme record. Er der skiftet
      // til B undervejs, har B's egen indlæsning allerede kørt, og den skal stå urørt.
      const stadigValgt = erValgt(entity, recordId);
      if (!dryRun && stadigValgt && options?.refresh !== false && entity === 'person' && recordId) hentPerson(recordId, { skipMedia: !mediaChanged });
      if (!dryRun && stadigValgt && HAR_OBJEKT_MATERIALE.has(entity) && mediaChanged) refreshObjMedia();
      // Linje-materiale (Slice C3) — "Generelt" (recordId 'generelt') har ingen billed-samling.
      if (!dryRun && stadigValgt && entity === 'slaegt' && recordId && recordId !== 'generelt' && mediaChanged) {
        fetchRedObjectMedia('lineage', recordId)
          .then((v) => { if (erValgt('slaegt', recordId)) visMedia(v); })
          .catch((e) => { if (erValgt('slaegt', recordId)) setLoadErr(oversaetFejl(String((e as Error)?.message ?? e))); });
      }
      if (!dryRun && mediaChanged && entity === 'media') refreshMediaBibliotek();
      if (!dryRun && mediaChanged && mediaDetalje) {
        const detaljeId = mediaDetalje.id;
        if (mediaDetaljeRef.current?.id === detaljeId) {
          setMediaAnvendelse(undefined); setMediaAnvendelseFejl('');
          fetchMediaAnvendelse(detaljeId).then((a) => {
            if (mediaDetaljeRef.current?.id === detaljeId) setMediaAnvendelse(a);
          }).catch(() => {
            if (mediaDetaljeRef.current?.id === detaljeId) setMediaAnvendelseFejl('Kunne ikke kontrollere anvendelser. Sletning er derfor blokeret.');
          });
        }
      }
      return res;
    } catch (e) {
      // kastFejl: kalderen (fx sletdialogen, review 37 P11) viser selv fejlen og kan skifte vej.
      if (options?.kastFejl) throw e;
      // #389: en kildefejl vises ved kildefeltet af formularen selv; alle andre fejl går til panelet som før.
      if (options?.kastKildeFejl && kildeFejlTekst(String((e as Error)?.message ?? e)) != null) throw e;
      // #552: ændret af en anden. Formularen viser det selv, hvis den stadig står der.
      if (((e as { code?: string })?.code === 'PT409' || String((e as Error)?.message ?? e).includes('PAASTAND_DRIFT')) && options?.onKonflikt?.(oversaetFejl(String((e as Error)?.message ?? e)))) return undefined;
      visFejl(skriveFejlTitel(e, `${titel} fejlede`), oversaetFejl(String((e as Error)?.message ?? e)));
      // Databasen siger, at udsagnet er bogens: rækken viser noget forældet. Kun relationerne hentes igen.
      if (change.art === 'sletRelation' && String((e as Error)?.message ?? e).includes('RELATION_BOGENS_UDSAGN')
        && entity === 'person' && recordId && erValgt(entity, recordId)) {
        // Intet er gemt her, så banneret »Ændringen er gemt, men …« (foraeldet) må ikke bruges, hvis hentningen fejler.
        hentRelationer(recordId, personGenRef.current, (he) => {
          if (erValgt(entity, recordId)) setLoadErr(`Relationerne kunne ikke hentes igen, så rækken kan være forældet. ${oversaetFejl(String((he as Error)?.message ?? he))}`);
        });
      }
      return undefined;
    }
  }, [dryRun, role, aarstalOk, entity, recordId, hentPerson, hentPersonLinje, setPersons, hentRelationer, refreshObjMedia, refreshMediaBibliotek, mediaDetalje, erValgt, visMedia, begyndSkrivning, visSvar, visFejl, submitChange]);

  // »+ Ny kilde« i kildefeltet (R40-05). refresh: false, så den åbne formular ikke forstyrres.
  const opretNyKilde = useCallback(async ({ titel, slags, aar }: NyKildeInput): Promise<number | 'gemt' | null> => {
    const res = await run({ art: 'opretKilde', subjektType: 'source', subjektId: '', payload: { titel, slags, aar } }, 'Ny kilde', { refresh: false });
    if (!res || res.dryRun) return null; // fejlen er vist, og i øvetilstand er intet oprettet
    const id = res.result != null ? Number(res.result) : null;
    // Uden id (tabt svar) findes kilden, men den skal vælges på listen i stedet for at blive oprettet igen.
    if (id == null) visFejl('Ændringen er gemt', 'Kilden er oprettet, men svaret gik tabt. Vælg den på listen »Kilde« i stedet for at oprette den igen.');
    await hentKilderEfterNyUdgave(id != null ? { id, titel, slags, udgave: null, aar } : undefined);
    return id ?? 'gemt';
  }, [run, hentKilderEfterNyUdgave, visFejl]);

  // Slægtens/linjens tekst. Felterne er låst imens, så det sendte er det, der står i dem; det bliver den nye startværdi.
  const narrativHentningRef = useRef(0); // et ældre svar må ikke vise teksten fra før det seneste gem
  const gemNarrativ = async (subjekt: { type: string; id: number | string }) => {
    // En fortrudt udgave findes ikke længere: databasen ville afvise kilde-id'et.
    if (narrativGemmerRef.current || udgaveFortrudt) return;
    const gen = narrativGenRef.current;
    const sendt = narrativUdkast;
    const noegle = `narrativ:tekst:${subjekt.type}:${subjekt.id}:${aktivSourceId}`;
    narrativGemmerRef.current = true; setNarrativGemmer(true);
    try {
      const res = await run({ art: 'narrativ', subjektType: subjekt.type, subjektId: String(subjekt.id), vaerdi: sendt.tekst,
        payload: { privat: sendt.privat, sourceId: aktivSourceId, side: sendt.side.trim() || null } }, 'Narrativ');
      if (!res || res.dryRun || !res.direkte || gen !== narrativGenRef.current) return;
      setNarrativStart(sendt);
      // Fanen viser straks det gemte; hentningen giver en ny udgave sin fane. Udkastet røres ikke.
      setNarrativer((alle) => alle.map((n) => (n.sourceId === aktivSourceId ? { ...n, ...sendt } : n)));
      const hentning = ++narrativHentningRef.current;
      fetchNarrativer(subjekt.type, Number(subjekt.id)).then((ns) => { if (gen === narrativGenRef.current && hentning === narrativHentningRef.current) setNarrativer(ns); })
        .catch((e) => { if (gen === narrativGenRef.current) setLoadErr(oversaetFejl(String((e as Error)?.message ?? e))); });
      meldGemt(noegle);
    } finally { narrativGemmerRef.current = false; setNarrativGemmer(false); }
  };

  // #389: de tre oplysningsformularer venter på run(). Lykkes en LIVE-skrivning, lukkes formularen (luk); afviser databasen
  // kilden (KILDE_…), står fejlen ved kildefeltet, og formularen og indtastningen bliver stående. Andre fejl viser run()
  // i panelet som før, og formularen bliver også stående. Et klik under en igangværende skrivning sender ikke igen.
  const gemOplysning = useCallback(async (noegle: string, change: Change, titel: string, luk: () => void) => {
    if (gemmerKildeRef.current.has(noegle)) return;
    gemmerKildeRef.current.add(noegle);
    setGemmerKilde((s) => ({ ...s, [noegle]: true }));
    setKildeFejl((s) => ({ ...s, [noegle]: '' }));
    try {
      const res = await run(change, titel, { kastKildeFejl: true });
      // I øvetilstand (og ved en fejlet skrivning) bliver formularen åben med det indtastede.
      if (res !== undefined && !res.dryRun) luk();
    } catch (e) {
      setKildeFejl((s) => ({ ...s, [noegle]: kildeFejlTekst(String((e as Error)?.message ?? e)) ?? '' }));
    } finally {
      gemmerKildeRef.current.delete(noegle);
      setGemmerKilde((s) => ({ ...s, [noegle]: false }));
    }
  }, [run]);

  // #552: vælgere og dialoger, der lukkes eller nulstilles, når en skrivning er lykkedes. I øvetilstand og ved en fejl
  // bliver de åbne (intet er gemt, og valget går ikke tabt); en ny skrivning kan ikke startes, mens én kører.
  const lukkerRef = useRef(false);
  const runOgLuk = useCallback(async (change: Change, titel: string, naarGemt: () => void) => {
    if (lukkerRef.current) return;
    lukkerRef.current = true;
    try {
      const res = await run(change, titel);
      if (res && !res.dryRun) naarGemt();
    } finally {
      lukkerRef.current = false;
    }
  }, [run]);

  // Vælgeren eller dialogen kan ikke lukkes, mens dens skrivning er i gang: svaret ville ellers lukke en ny, der er åbnet imens.
  const lukVaelger = (luk: () => void) => { if (!lukkerRef.current) luk(); };

  // Hvor mange andre steder et billede bruges, til bekræftelsen før »Fjern billedet«. Tallet må kun komme fra en kontrol af
  // NETOP dette billede: den hentede anvendelse hører til det åbne billede (mediaDetalje), og er den ikke hentet (endnu),
  // forældet eller fejlet, siger bekræftelsen det ærligt i stedet for at gætte. relationId er den, der er ved at blive fjernet.
  const andreAnvendelser = (medieId: string, relationId: string | undefined): string => {
    if (mediaDetalje?.id !== medieId || !mediaAnvendelse || mediaAnvendelseFejl) return 'Andre anvendelser er ikke kontrolleret.';
    // Tilknytninger (afbildninger) og omtaler (i tekster) er forskellige ting: kun tilknytninger kan fjernes herfra.
    const tilknytninger = mediaAnvendelse.afbildet.filter((a) => a.relationId !== relationId).length;
    const omtaler = mediaAnvendelse.mentions.length;
    if (tilknytninger === 0 && omtaler === 0) return 'Billedet bruges ikke andre steder.';
    const dele = [
      tilknytninger > 0 ? (tilknytninger === 1 ? '1 anden tilknytning' : `${tilknytninger} andre tilknytninger`) : null,
      omtaler > 0 ? (omtaler === 1 ? '1 omtale' : `${omtaler} omtaler`) : null,
    ].filter(Boolean).join(' og ');
    return `Billedet har også ${dele}.${omtaler > 0 ? ' Omtaler fjernes ikke.' : ''}`;
  };
  const medieTitel = (m: { titel: string | null; slags: string }) => m.titel || mediaSlagsLabel(m.slags) || 'Billede uden titel';
  // Spørg før et billede fjernes fra det sted, der er åbent. Værdierne er dem, der er vist nu; udfoer rammer præcis den relation.
  const spoergFjernBillede = (m: { id: string; titel: string | null; slags: string }, relationId: string, subjekt: { subjektType: string; subjektId: string }, fra?: string, ugemt: string[] = []) => {
    spoerg({
      titel: 'Fjern billedet herfra?',
      tekst: <>
        {bekraeftLinje('Billede', medieTitel(m))}
        {fra ? bekraeftLinje('Fjernes fra', fra) : null}
        <div style={{ marginTop: 6 }}>{andreAnvendelser(m.id, relationId)}</div>
        {bekraeftUgemt(ugemt)}
      </>,
      knap: 'Fjern billedet', fortrydelse: kanFortrydesTekst('red_slet_relation'), farlig: true,
      udfoer: async () => {
        // Teksten bliver stående, til billedet er fjernet: ved øvelse og fejl er intet tabt.
        if (ugemt.length) bekraeftetVaekRef.current = m.id;
        const res = await run({ art: 'sletRelation', subjektType: subjekt.subjektType, subjektId: subjekt.subjektId, relationId }, 'Fjern billede');
        if (!res || res.dryRun) bekraeftetVaekRef.current = null;
      },
    });
  };

  // Fjern en part fra et forhold. Handlingen rammer forældremængden for alle børn i forholdet, så dialogen siger hvor mange. Barnetallet
  // er det aktuelle ved åbning (u er den aktuelle union, ikke en gemt kopi); udfoer rammer præcis denne part i dette forhold.
  // Ændringen registreres på partnerens side (red_slet_familie_link: begin_change_set på p_person_id), så fortrydelsen står dér.
  const spoergFjernPart = (u: PersonFamilie['somPartner'][number], personId: string, navn: string, subjektId: string) => {
    const familyId = u.familyId;
    const antalBoern = u.boern.length;
    spoerg({
      titel: `Fjern ${navn} fra forholdet?`,
      tekst: <>{antalBoern > 0
        ? `${antalBoern} barn/børn i dette forhold mister ${navn} som forælder. Personen slettes ikke — kun tilknytningen.`
        : 'Personen slettes ikke — kun tilknytningen til dette forhold.'}</>,
      knap: 'Fjern parten', fortrydelse: 'Kan fortrydes i historikken på partnerens side.', farlig: true,
      udfoer: () => run({ art: 'sletFamilieLink', subjektType: 'person', subjektId, familyId, personId, rolle: 'partner' }, 'Fjern part'),
    });
  };
  // Fjern et forhold uden børn (red_slet_familie, #552). Databasen afviser et forhold fra bogen; dialogen siger det på forhånd.
  const spoergFjernForhold = (familyId: string, parter: string[], subjektId: string) => spoerg({
    titel: 'Fjern forholdet?',
    tekst: <>{bekraeftLinje('Parter', parter.join(' og '))}<div style={{ marginTop: 6 }}>Personerne slettes ikke. Kun forhold, der er oprettet i Redaktionen, kan fjernes; bogens forhold bliver stående.</div></>,
    knap: 'Fjern forholdet', fortrydelse: kanFortrydesTekst('red_slet_familie'), farlig: true,
    udfoer: () => run({ art: 'sletFamilie', subjektType: 'person', subjektId, familyId }, 'Fjern forhold'),
  });
  // »Privat« skifter synlighed for læserne. Retningen (til/fra) er den, der blev vist, da der blev spurgt; udfoer sender præcis den.
  // Ved »fra« forklares det, at levende personer fortsat kan være skjult (samme indhold som LevendeKnap).
  const spoergPrivat = (p: RedPerson) => {
    const ny = !p.privat;
    const change: Change = { art: 'setPrivat', subjektType: 'person', subjektId: p.id, payload: { privat: ny } };
    const udfoer = () => run(change, 'Privat');
    if (ny) {
      spoerg({
        titel: 'Skjul personen for læserne?',
        tekst: <>{bekraeftLinje('Person', p.navn)}<div style={{ marginTop: 6 }}>Personen skjules for læserne, indtil »Privat« slås fra.</div></>,
        knap: 'Skjul personen', fortrydelse: 'Kan fortrydes i historikken.', udfoer,
      });
      return;
    }
    spoerg({
      titel: 'Kan læserne se personen?',
      tekst: <>{bekraeftLinje('Person', p.navn)}<div style={{ marginTop: 6 }}>{p.levende
        ? 'Personen er markeret som levende og kan fortsat være skjult for læserne, selv om »Privat« slås fra.'
        : 'Personen og dens oplysninger kan blive synlige for læserne på siden (biografier følger deres egen publicering). Levende personer kan fortsat være skjult for læserne.'}</div></>,
      knap: 'Vis personen', fortrydelse: 'Kan fortrydes i historikken.', udfoer,
    });
  };
  // Spørgsmålet, når en historie bliver synlig eller skjult for læserne — samme ord, hvad enten det sker ved
  // statusskift eller ved »Privat« i redigeringen af en publiceret historie.
  const spoergHistorieSynlighed = (personId: string, navn: string, bliverSynlig: boolean, aendring: { etiket: string; vaerdi: string },
    historiePrivatEfter: boolean, udfoer: () => Promise<unknown>) => {
    if (bliverSynlig) {
      // Publiceret er ikke nok: en privat historie eller en privat/levende person forbliver skjult for læserne.
      const person = persons.find((x) => x.id === personId);
      spoerg({
        titel: 'Vis historien for læserne?',
        tekst: <>{bekraeftLinje('Historie', navn)}{bekraeftLinje(aendring.etiket, aendring.vaerdi)}
          <div style={{ marginTop: 6 }}>Er historien eller personen skjult (privat, levende eller ikke publiceret), forbliver historien skjult for læserne.</div>
          {historiePrivatEfter ? <div style={{ marginTop: 3 }}>Historien er markeret privat og forbliver skjult for læserne.</div> : null}
          {person?.privat ? <div style={{ marginTop: 3 }}>Personen er markeret privat, så historien forbliver skjult for læserne.</div> : null}
          {person?.levende ? <div style={{ marginTop: 3 }}>Personen er markeret som levende, så historien kan fortsat være skjult for læserne.</div> : null}</>,
        knap: 'Vis historien', fortrydelse: 'Kan fortrydes i personens historik.', udfoer,
      });
    } else {
      spoerg({
        titel: 'Skjul historien for læserne?',
        tekst: <>{bekraeftLinje('Historie', navn)}{bekraeftLinje(aendring.etiket, aendring.vaerdi)}<div style={{ marginTop: 6 }}>Historien er publiceret og skjules for læserne.</div></>,
        knap: 'Skjul historien', fortrydelse: 'Kan fortrydes i personens historik.', udfoer,
      });
    }
  };
  // Historiens status: kun skift til eller fra »publiceret« ændrer, hvad læserne ser, og kun dem spørges der om.
  const skiftStoryStatus = (personId: string, story: StoryPost, status: StoryPost['status']) => {
    const change: Change = { art: 'setStoryStatus', subjektType: 'person', subjektId: personId, storyId: story.id, storyStatus: status };
    const udfoer = async () => {
      const res = await run(change, 'Story-status', { refresh: false });
      if (!res || res.dryRun || !erValgt('person', personId)) return;
      if (res.direkte) retHistorier((alle) => alle.map((x) => (x.id === story.id ? { ...x, status } : x)));
      hentPerson(personId, { skipMedia: true });
    };
    if (status === story.status || (status !== 'publiceret' && story.status !== 'publiceret')) { void udfoer(); return; }
    spoergHistorieSynlighed(personId, story.titel || 'Historie uden titel', status === 'publiceret',
      { etiket: 'Ny status', vaerdi: status }, story.privat, udfoer);
  };

  // #555: godsredigering. Efter en LIVE-ændring genindlæses gods- og majoratlisterne (et nyt navn, en ny art eller en
  // sammenlægning flytter poster mellem dem) og koblingerne (godsRevision).
  const refreshGodser = useCallback(() => {
    const gen = ++godsGenRef.current;
    for (const e of ['estate', 'majorat'] as const) {
      fetchedRef.current.add(e);
      hentRaekker(e).then(({ records: rs }) => {
        if (gen !== godsGenRef.current) return;
        if (e === 'estate') {
          // Er det viste gods væk, forsvinder dets formularer; ugemt tekst i dem nævnes.
          const { entity: ent, recordId: id } = valgtRef.current;
          const tabt = (ent === 'estate' || ent === 'majorat') && !rs.some((r) => r.id === id) ? ugemteLinjer(`gods:${id}`) : [];
          if (tabt.length) visFejl('En formular er lukket', 'Godset findes ikke længere i listen. Det, du havde skrevet, er ikke gemt:', tabt);
        }
        visGodsliste(e, rs);
      }).catch(() => {
        if (gen !== godsGenRef.current) return;
        fetchedRef.current.delete(e);
        setGodsHentefejl((f) => (f.includes(e) ? f : [...f, e]));
      });
    }
    setGodsRevision((v) => v + 1);
  }, [visFejl, visGodsliste]);
  // Et gemt navn og en gemt art står i listerne med det samme, så de gamle værdier ikke vises igen ved en langsom eller fejlet hentning.
  const godsAendret = (id: string, rettet?: { navn: string; slags: string }) => {
    if (rettet) {
      const ret = (rs: EntityRecord[] | undefined, uden: string) => rs?.map((r) => (r.id !== id ? r
        : { ...r, label: rettet.navn, navn: rettet.navn, slags: rettet.slags || null, sub: rettet.slags || uden }));
      setRecCache((c) => ({ ...c, ...(c.estate && { estate: ret(c.estate, 'gods')! }), ...(c.majorat && { majorat: ret(c.majorat, 'majorat')! }) }));
    }
    refreshGodser();
  };
  // Ref'en spærrer for det andet af to hurtige klik, før knappen er tegnet om; tilstanden viser, at der gemmes (#820).
  const opretterRef = useRef(false);
  const [opretter, setOpretter] = useState(false);
  const opretFraSoegning = async (slags: 'estate' | 'arms', navn: string) => {
    if (opretterRef.current) return;
    opretterRef.current = true; setOpretter(true);
    try {
      const res = await (slags === 'estate'
        ? run({ art: 'opretEstate', subjektType: 'estate', subjektId: '', payload: { navn: navn.trim() } }, 'Opret gods')
        : run({ art: 'opretVaaben', subjektType: 'coat_of_arms', subjektId: '', payload: { beskrivelse: navn.trim() } }, 'Opret våben'));
      if (!res || res.dryRun) return;
      if (slags === 'estate') refreshGodser(); else genhentVaaben();
      // Gemt: knappen med det samme navn må ikke stå klar til at oprette det igen, heller ikke uden kendt id eller efter »Bliv«.
      if (soegNu().trim() === navn.trim()) saetSoeg('');
      const nyId = 'result' in res ? res.result : null;
      if (nyId != null) openRecord(slags, String(nyId));
    } finally {
      opretterRef.current = false; setOpretter(false);
    }
  };

  // #553: opret personen; ved LIVE genindlæses personlisten og modellen, og personen åbnes — eller kobles straks, når
  // oprettelsen startede fra en vælger. I dry-run oprettes intet, så der er heller intet at koble.
  const opretPersonFlow = async (input: OpretPersonInput) => {
    const ctx = opretPerson;
    const fra = valgtRef.current;
    const noegle = nyHandling(); // med kobling bagefter er det to skrivekald i én handling
    const res = await run({ art: 'opretPerson', subjektType: 'person', subjektId: '', payload: {
      navn: input.navn, koen: input.koen, levende: input.levende, foedtRaw: input.foedtRaw,
      doedRaw: input.levende ? '' : input.doedRaw, titelRaw: input.titelRaw } }, 'Opret person', { noegle, samlet: !!ctx?.derefter, aarstal: ctx?.kobl });
    if (!res || res.dryRun) return; // fejlen står i fejlvinduet, og øvetilstand intet oprettes; dialogen bliver stående
    // Kun dialogen, der sendte: er redaktøren gået videre, kan en ny være åbnet imens.
    // Sand: gemmet svarede på et åbent spørgsmål, og redaktøren er allerede på vej et andet sted hen.
    let gaaet = false;
    if (opretPersonRef.current === ctx) { setOpretPerson(null); gaaet = meldGemt(OPRET_PERSON_NOEGLE); }
    const nyId = !res.dryRun && 'result' in res && res.result != null ? String(res.result) : null;
    if (!nyId && ctx?.derefter) {
      visFejl(OPRETTET_IKKE_KOBLET, `»${input.navn}« er oprettet, men svaret gik tabt, så personen er ikke koblet${ctx.kobling ? ` ${ctx.kobling}` : ''}. ${FIND_OPRETTET}`);
    } else if (!nyId && erValgt(fra.entity, fra.recordId)) saetSoeg('');
    try { await hentAllePersoner(); } catch (e) { setLoadErr(oversaetFejl(String((e as Error)?.message ?? e))); }
    loadModel({ collapse: false }).then(setModel).catch(() => {});
    if (!nyId) return;
    if (ctx?.derefter) ctx.derefter(nyId, noegle, input.navn);
    // Er redaktøren gået et andet sted hen imens, åbnes den nye person ikke oveni.
    else if (!gaaet && erValgt(fra.entity, fra.recordId)) openRecord('person', nyId);
  };

  // Den viste post efter en fortrydelse findes måske ikke mere (fortrudt oprettelse): så vises listen.
  const visIkkeLaengere = useCallback((ent: string, id: string) => {
    if (!erValgt(ent, id)) return;
    forladSikkert(() => {
      setRecordId(null); navigate(redaktionPath(ent, null));
      setFortrudtBesked(OPRETTELSE_FORTRUDT);
    });
  }, [erValgt, forladSikkert]);

  // Henter det viste igen efter en fortrydelse (#552). Kortet, Sammenlign udgaver og kvalitetsarket lytter selv på
  // aendringsRevision. Kaldes gennem en ref, så den altid ser det, der er valgt, når svaret er kommet.
  const genhentEfterFortryd = async (s: HistorikSaet, fortrudtPaa: KvitteringPost | undefined) => {
    if (fortrydelseAendrerSamletModel(s.handling)) setSamletRevision((n) => n + 1);
    let personer: RedPerson[] | undefined;
    if (s.poster.some((p) => p.type === 'person')) {
      try {
        personer = await hentAllePersoner();
      } catch { s.poster.forEach((p) => { if (p.type === 'person') hentPersonLinje(String(p.id)); }); } // fejler det også, siger banneret det
    }
    // En fortrudt »Ny udgave« har slettet en kilde. Udgave-listen er global, så den hentes uanset, hvor man står.
    if (s.handling === 'red_opret_kilde') {
      try {
        const nye = await fetchSources();
        const vaek = sources.find((x) => !nye.some((y) => y.id === x.id));
        setSources(nye);
        setKildelisteFejl(false);
        if (vaek) setFortrudtKilde(vaek.id);
      } catch (e) { setLoadErr(oversaetFejl(String((e as Error)?.message ?? e))); }
    }
    if (s.handling === 'red_opret_vaaben') genhentVaaben(); // listen gemmes, så den hentes uanset, hvor man står
    const { entity: ent, recordId: id } = valgtRef.current;
    // Posterne i sættet nævner ikke slægt, linje og våben. Dér afgør fortrydelsens eget sted, om den viste post er berørt.
    const vedroererDetViste = fortrudtPaa?.entity === ent && fortrudtPaa?.id === id;
    const detalje = mediaDetaljeRef.current?.id;
    if (detalje) {
      void refetchMediaFakta();
      fetchMediaAnvendelse(detalje).then((a) => { if (mediaDetaljeRef.current?.id === detalje) setMediaAnvendelse(a); })
        .catch(() => { if (mediaDetaljeRef.current?.id === detalje) setMediaAnvendelseFejl('Kunne ikke kontrollere anvendelser. Sletning er derfor blokeret.'); });
    }
    const oprettelse = s.handling?.startsWith('red_opret_') ?? false;
    const tjekFindes = (hent: Promise<{ id?: string; familyId?: string }[]>) => {
      if (!oprettelse || !id) return;
      hent.then((rs) => { if (!rs.some((r) => (r.familyId ?? r.id) === id)) visIkkeLaengere(ent, id); }).catch(() => {});
    };
    if (ent === 'person' && id) {
      if (personer && !personer.some((p) => p.id === id)) visIkkeLaengere(ent, id);
      else if (!visSamlet) hentPerson(id);
    } else if (ent === 'estate' || ent === 'majorat') {
      refreshGodser();
      refreshObjMedia();
      tjekFindes(oprettelse ? hentRaekker('estate').then((h) => h.records) : Promise.resolve([]));
    } else if (ent === 'family') {
      genhentFamilier();
      tjekFindes(oprettelse ? fetchFamilieArk() : Promise.resolve([]));
    } else if (ent === 'media') {
      refreshMediaBibliotek();
    } else if (ent === 'arms') {
      if (vedroererDetViste && s.handling === 'red_opret_vaaben' && id) visIkkeLaengere(ent, id);
      else if (vedroererDetViste) setVaabenRevision((v) => v + 1); // nulstiller ejerlisten og dens valg
      refreshObjMedia();
    } else if (ent === 'slaegt' && slaegtSubjekt) {
      const { type, id: subjektId } = slaegtSubjekt;
      // Teksten hentes kun igen, når fortrydelsen hører til den (det nulstiller den valgte udgave), og kun oven i det viste,
      // hvis intet er ugemt, eller redaktøren siger ja.
      if (vedroererDetViste) forladSikkert(() => { if (erValgt(ent, id)) loadNarrativer(type, subjektId); }, 'narrativ');
      if (type === 'lineage') {
        fetchRedObjectMedia('lineage', String(subjektId)).then((v) => { if (erValgt(ent, id)) visMedia(v); })
          .catch((e) => { if (erValgt(ent, id)) setLoadErr(oversaetFejl(String((e as Error)?.message ?? e))); });
      }
    }
  };
  const genhentEfterFortrydRef = useRef(genhentEfterFortryd);
  genhentEfterFortrydRef.current = genhentEfterFortryd;

  const efterFortrydelse = useCallback(() => {
    rydSammenlignCache();
    setAendringsRevision((n) => n + 1);
  }, []);

  // Selve fortrydelsen (issue #144, #552): samme submitChange-flow som run(). B9-konflikten (»nyere ændring rører samme
  // data«) går tilbage til kalderen som et eksplicit valg om tvang i stedet for at ende i fejlvinduet.
  const udfoerFortrydelse = useCallback(async (s: HistorikSaet, force: boolean, valgt: { type: string; id: number } | null): Promise<FortrydUdfald> => {
    const { entity: ent, recordId: id } = valgtRef.current;
    const subjekt = { subjektType: ent === 'majorat' ? 'estate' : ent, subjektId: id ?? '' };
    const meldFejl = (e: unknown) => {
      const { message, code } = e as { message?: string; code?: string };
      const raw = String(message ?? e);
      const tekst = fortrydFejlTekst({ message: raw, code });
      visFejl(skriveFejlTitel(e, 'Fortryd fejlede'), tekst, tekst === FORTRYD_IKKE_HERFRA ? [raw] : []);
    };
    // Viser kvitteringen netop det sæt, der fortrydes (herfra eller fra panelet), siger den bagefter, hvad der blev af det.
    const foer = kvitteringRef.current;
    const egen = foer?.saet?.id === s.id ? { ...foer, linjer: foer.linjer?.filter((l) => l !== OEVET_FORTRYDELSE) } : null;
    const oprindelig = egen ? egen.oprindeligTekst ?? egen.tekst : '';
    const fortrudtPaa = valgt ? panelPost(valgt) : egen?.post; // hvor det fortrudte hører til
    let nr = 0;
    let sted: KvitteringPost | undefined;
    const fraStedersPanel = ent === 'steder' && (valgt?.type === 'place' || valgt?.type === 'estate');
    const erFortrudt = (change: Change) => {
      efterFortrydelse();
      if (change.art === 'fortrydNarrativPublicering') setPersonNarrativeRefresh((version) => version + 1);
      void genhentEfterFortrydRef.current(s, fortrudtPaa);
    };
    const send = async (change: Change): Promise<FortrydUdfald> => {
      try {
        const res = await submitChange(change, { dryRun, role });
        if (egen && !res.dryRun) {
          setFejlVindue(null);
          saetKvittering({ slags: 'gemt', tekst: medTabtSvar(`Fortrudt: ${oprindelig}`, res.svarTabt), teknisk: tekniskKald(res.call), post: egen.post, fortrudt: true });
        } else if (egen && !egen.post) {
          // Uden historik er kvitteringen den eneste vej tilbage: øvelsen må ikke afløse den.
          setFejlVindue(null);
          saetKvittering({ ...egen, linjer: [...(egen.linjer ?? []), OEVET_FORTRYDELSE] });
        } else visSvar(change, res, { sted });
        if (!res.dryRun) erFortrudt(change);
        return 'ok';
      } catch (e) {
        if (!force && erFortrydKonflikt(String((e as Error)?.message ?? e))) {
          // Uden tvang herfra: valget står i historikken. En nyere skrivnings kvittering røres ikke.
          if (egen && kvitteringNr.current === nr) {
            saetKvittering({ ...egen, slags: 'konflikt', tekst: `Noget nyere rører det samme. ${egen.post ? 'Se historik.' : 'Ændringen kan ikke fortrydes herfra.'}`, oprindeligTekst: oprindelig, linjer: undefined });
          }
          return 'konflikt';
        }
        const nyeste = kvitteringNr.current === nr;
        // Fortrudt i forvejen, fx af et første forsøg uden svar: det, redaktøren bad om, er sket.
        if (egen && nyeste && erAlleredeFortrudt(String((e as Error)?.message ?? e))) {
          saetKvittering({ slags: 'gemt', tekst: `Ændringen er allerede fortrudt: ${oprindelig}`, teknisk: egen.teknisk, post: egen.post, fortrudt: true });
          erFortrudt(change);
          return 'ok';
        }
        meldFejl(e);
        // Har ændringen ingen historik at gå til (fx et slettet sted), er kvitteringen den eneste vej til at prøve igen.
        if (egen && !egen.post && nyeste) saetKvittering(egen);
        return e instanceof UafklaretFejl ? 'uafklaret' : 'fejl';
      }
    };
    const udfoer = (change: Change) => (fraStedersPanel ? send(change) : medStederLaast(() => send(change)));
    // Henter fortrydelsen slægtsmodellen forfra, forsvinder den samlede sides formular med sin tekst: så spørges der først.
    // Udsættes fortrydelsen af et spørgsmål, har kalderen allerede fået 'afbrudt': en konflikt uden kvittering siges her.
    const spoergFoerst = (koer: () => Promise<FortrydUdfald>, praefiks: string): Promise<FortrydUdfald> => {
      let svar: Promise<FortrydUdfald> | undefined;
      let udsat = false;
      forladSikkert(() => {
        svar = koer();
        if (udsat && !egen) void svar.then((udfald) => {
          if (udfald === 'konflikt') visFejl('Fortryd fejlede', 'Noget nyere rører det samme. Tryk »Fortryd« i historikken igen for at vælge.');
        });
      }, praefiks);
      udsat = true;
      return svar ?? Promise.resolve('afbrudt');
    };
    const medSamletVagt = (koer: () => Promise<FortrydUdfald>): Promise<FortrydUdfald> => (
      visSamlet && !dryRun && monteretRef.current && fortrydelseAendrerSamletModel(s.handling) ? spoergFoerst(koer, 'samlet') : koer());
    const begynd = () => { sted = begyndSkrivning(); nr = kvitteringNr.current; };
    const valg = fortrydValg(s);
    if (valg.slags !== 'tekst') return medSamletVagt(() => { begynd(); return udfoer({ art: 'fortryd', ...subjekt, payload: { changeSetId: String(s.id), force } }); });
    const { publicering } = valg;
    const personId = ent === 'person' && id ? id : String(s.poster.find((p) => p.type === 'person')?.id ?? '');
    let kildepost: { noegle: string; expectedStateSha256: string };
    try {
      const current = await fetchPersonNarrativeRecords(Number(personId));
      const record = publicering.source_record_ref ? current.records.find((x) => x.sourceRecordRef === publicering.source_record_ref) : undefined;
      const legacy = publicering.source_record_ref ? undefined
        : current.legacyPublications.find((x) => x.legacyPublicationRef === publicering.legacy_publication_ref);
      const expectedStateSha256 = (record ?? legacy)?.stateSha256;
      if (!expectedStateSha256) throw new Error('NARRATIVE_RECORD_REVERSAL_STATE_UNAVAILABLE');
      kildepost = { expectedStateSha256, noegle: kildepostNoegle(record ? kildepostId(record) : `overgang:${publicering.legacy_publication_ref}`) };
    } catch (e) {
      meldFejl(e);
      return 'fejl';
    }
    const change: Change = { art: 'fortrydNarrativPublicering', subjektType: 'person', subjektId: personId, payload: {
      eventId: publicering.event_id, expectedStateSha256: kildepost.expectedStateSha256,
    } };
    // Er siden forladt, mens kildeposten blev hentet, er der ingen formular at spørge om: fortrydelsen udføres.
    if (!monteretRef.current) { begynd(); return udfoer(change); }
    // Fortrydelsen ændrer kildeposten: har netop den en ugemt rettelse, spørges der først. Panelet får straks sin knap igen, og
    // historikken hentes på ny, når den udsatte fortrydelse er lykkedes.
    // Kvitteringen ryddes først, når fortrydelsen sendes: efter »Bliv« står den stadig.
    return spoergFoerst(() => medSamletVagt(() => { begynd(); return udfoer(change); }), kildepost.noegle);
  }, [visSamlet, dryRun, role, begyndSkrivning, visSvar, visFejl, forladSikkert, submitChange, efterFortrydelse, saetKvittering, medStederLaast]);
  const { fortryd, dialog: fortrydDialog } = useFortryd(udfoerFortrydelse);

  // Ændringshistorikken på en post. Redaktion-only: red_historik er rolle-gated i DB'en, og fortryd kan ikke degradere
  // til forslag.
  const historikAfsnit = (type: HistorikType, id: string) => (role === 'redaktion' ? (
    <>
      <div id="historik" tabIndex={-1} style={sectionHeader(24)}>Ændringshistorik</div>
      <PanelGraense navn="Ændringshistorik" noegle={`${type}:${id}`}><HistorikPanel key={`${type}:${id}`} type={type} id={id} revision={skriveRevision} fortryd={fortryd} /></PanelGraense>
    </>
  ) : undefined);

  // Kvalitetsarket har sine egne data: de hentes igen efter en fortrydelse, straks eller ved næste besøg.
  useEffect(() => {
    if (aendringsRevision === 0 || !kvGridFetchedRef.current) return;
    if (visKvalitetsark) loadKvalitetsark();
    else kvGridFetchedRef.current = false;
    // Kun en fortrydelse udløser hentningen.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [aendringsRevision]);

  const submitNarrativeRecordChange = useCallback(async (change: Change, title: string): Promise<boolean> => {
    const sted = begyndSkrivning();
    try {
      const res = await submitChange(change, { dryRun, role });
      visSvar(change, res, { sted });
      return !res.dryRun;
    } catch (e) {
      const raw = String((e as Error)?.message ?? e);
      visFejl(skriveFejlTitel(e, `${title} fejlede`), oversaetFejl(raw));
      throw e;
    }
  }, [dryRun, role, begyndSkrivning, visSvar, visFejl, submitChange]);

  const aabnStory = useCallback((udkast: StoryDraft) => {
    if (storySaveGuardRef.current.busy) return;
    forladSikkert(() => {
      storySaveGuardRef.current.invalidate();
      setStoryEditor(udkast); setStoryStart(udkast);
    }, 'historie');
  }, [forladSikkert]);
  const nyStoryFraPost = useCallback((post: TidslinjePost) => {
    const p = storyPrefillFraPost(post);
    aabnStory({
      storyId: null, titel: '', tekst: p.tekst, privat: false,
      haendelseId: p.haendelseId, dateMin: p.dateMin ?? '', dateMax: p.dateMax ?? '',
      dateQualifier: p.dateQualifier ?? '', dateRaw: p.dateRaw ?? '',
      kilder: p.kilder.map((k) => ({ sourceId: k.sourceId, side: k.side ?? '' })),
    });
  }, [aabnStory]);

  const redigerStory = useCallback((story: StoryPost) => {
    aabnStory(storyUdkastFra(story));
  }, [aabnStory]);

  const gemStoryNu = useCallback(async (personId: string) => {
    if (!storyEditor?.tekst.trim()) return;
    const saveToken = storySaveGuardRef.current.start();
    if (saveToken == null) return;
    setStorySaving(true);
    const payload = {
      titel: storyEditor.titel.trim() || null, tekst: storyEditor.tekst.trim(),
      haendelseId: storyEditor.haendelseId, dateMin: storyEditor.dateMin || null,
      dateMax: storyEditor.dateMax || null, dateQualifier: storyEditor.dateQualifier || null,
      dateRaw: storyEditor.dateRaw || null, privat: storyEditor.privat,
    };
    const kilder = storyEditor.kilder.map((k) => ({
      sourceId: k.sourceId, ...(k.side.trim() ? { side: k.side.trim() } : {}),
    }));
    const change: Change = storyEditor.storyId == null
      ? { art: 'opretStory', subjektType: 'person', subjektId: personId, payload, kilder }
      : { art: 'redigerStory', subjektType: 'person', subjektId: personId,
          storyId: storyEditor.storyId, payload, kilder };
    try {
      const outcome = await saveStoryWithSources(change, kilder, run);
      // Historien er gemt, også når redaktøren har forladt editoren imens (fx til kvalitetsarket): personens data skal følge med,
      // så længe det er den samme person. Er kun kilderne fejlet, beholder listen historiens gamle kilder. En eksisterende historie,
      // der mangler på listen (personen er netop åbnet igen), tilføjes ikke her: dens status kendes først, når der er hentet.
      if ((outcome.status === 'saved' || outcome.status === 'sources-failed') && erValgt('person', personId)) {
        const { storyId } = outcome;
        const felter = {
          titel: payload.titel, tekst: payload.tekst, privat: payload.privat, haendelseId: payload.haendelseId,
          dato: { min: payload.dateMin, max: payload.dateMax, qualifier: payload.dateQualifier, raw: payload.dateRaw },
          ...(outcome.status === 'saved' ? { kilder: kilder.map((k) => {
            const kilde = sources.find((x) => x.id === k.sourceId);
            return { sourceId: k.sourceId, side: k.side ?? null, sourceTitel: kilde?.titel ?? kilde?.udgave ?? undefined };
          }) } : {}),
        };
        retHistorier((alle) => (alle.some((x) => x.id === storyId) ? alle.map((x) => (x.id === storyId ? { ...x, ...felter } : x))
          : storyEditor.storyId != null ? alle : [...alle, { id: storyId, status: 'kladde', publiceretDato: null, factId: null, relationId: null, historicalEventId: null, kilder: [], ...felter }]));
        hentPerson(personId, { skipMedia: true });
      }
      if (outcome.status === 'invalid-story-id') {
        // Historien er gemt, men uden id kan kilderne ikke knyttes til den, og et nyt »Gem« ville oprette den igen.
        visFejl('Ændringen er gemt', `Historien er gemt som kladde, men svaret gik tabt${kilder.length ? ', så kilderne er ikke gemt. Åbn den på listen over historier, og tilføj dem dér:' : '. Den står på listen over historier.'}`,
          kilder.map((k) => {
            const kilde = sources.find((x) => x.id === k.sourceId);
            return [kilde?.udgave ?? kilde?.titel ?? `Kilde #${k.sourceId}`, k.side && `s. ${k.side}`].filter(Boolean).join(', ');
          }));
        if (erValgt('person', personId)) hentPerson(personId, { skipMedia: true });
        if (!storySaveGuardRef.current.isCurrent(saveToken)) return;
        setStoryEditor(null);
        meldGemt(historieNoegle(null));
        return;
      }
      if (!storySaveGuardRef.current.isCurrent(saveToken)) return;
      if (outcome.status === 'sources-failed') setStoryStart((start) => start && { ...start, kilder: null });
      if (outcome.status === 'sources-failed') {
        setStoryEditor((draft) => draft ? { ...draft, storyId: outcome.storyId } : draft);
        return;
      }
      if (storySaveClosesEditor(outcome)) {
        setStoryEditor(null);
        if (outcome.status === 'saved') meldGemt(historieNoegle(storyEditor.storyId));
      }
    } finally {
      storySaveGuardRef.current.finish(saveToken);
      setStorySaving(false);
    }
  }, [storyEditor, sources, run, hentPerson, retHistorier, erValgt, visFejl, meldGemt]);

  // »Privat« på en publiceret historie ændrer, hvad læserne ser, i det øjeblik der gemmes — så spørges der.
  // Ændres kun tekst eller kilder, gemmes der uden spørgsmål. Annullér lader formularen stå.
  const gemStory = (personId: string) => {
    if (!storyEditor?.tekst.trim() || storySaving) return;
    const gammel = storyEditor.storyId == null ? undefined : stories.find((x) => x.id === storyEditor.storyId);
    if (gammel?.status === 'publiceret' && gammel.privat !== storyEditor.privat) {
      spoergHistorieSynlighed(personId, storyEditor.titel.trim() || gammel.titel || 'Historie uden titel', !storyEditor.privat,
        { etiket: 'Privat', vaerdi: storyEditor.privat ? 'slås til' : 'slås fra' }, storyEditor.privat, () => gemStoryNu(personId));
      return;
    }
    void gemStoryNu(personId);
  };

  // Steder ejer selv sit valg: siden får et ønske. Står man dér, spørger den selv om ugemt tekst.
  const gaaTilSted = (id: string, historik: boolean) => {
    const oensk = () => setStedOnske({ id, historik });
    if (valgtRef.current.entity === 'steder') oensk();
    else forladSikkert(() => { oensk(); goToEntity('steder'); });
  };
  // »Fortryd« i kvitteringen. Steder hentes igen efter enhver fortrydelse. Kan det lukke noget, der er skrevet i, spørges der
  // først, mens kvitteringen endnu står. Tekst andre steder bliver stående og spørges der ikke om.
  const fortrydFraKvittering = (s: HistorikSaet) => {
    const sted = kvittering?.post?.entity === 'steder' ? kvittering.post.id : null;
    const er = (...handlinger: string[]) => handlinger.includes(s.handling ?? '');
    const fjernerSted = er('sted_opret', 'kort_placer_gods');
    // Flyt lukkes kun, når begivenheder falder bort: det kan de kun fra det sted, ændringen hører til.
    // »Læg sammen« lukkes af enhver fortrydelse, uanset sted og handling.
    const praefikser = [sted ? `kort:flyt:${sted}` : 'kort:flyt:', 'kort:sammenlaeg:'];
    if (sted && fjernerSted) praefikser.push(`kort:placering:sted:${sted}`);
    if (sted && (fjernerSted || er('sted_ret', 'sted_sammenlaeg'))) praefikser.push(`kort:ret-navn:${sted}`);
    if (fjernerSted || er('sted_flyt_fakta', 'sted_sammenlaeg', 'sted_navneform_detalje')) {
      praefikser.push(sted ? `kort:navneform:${sted}:` : 'kort:navneform:');
    }
    let udfoer = () => { void fortryd(s, null); };
    for (const praefiks of praefikser) {
      const naeste = udfoer;
      udfoer = () => forladSikkert(naeste, praefiks);
    }
    udfoer();
  };
  useEffect(() => {
    if (entity !== 'steder') setStedOnske(null);
    else if (recordId) setStedOnske({ id: recordId, historik: false });
  }, [entity, recordId]);
  const seHistorik = (post: KvitteringPost) => {
    if (post.entity === 'steder') { gaaTilSted(post.id, true); return; }
    // Den samlede side har panelerne for alle personens rækker: der er ingen steder at gå hen.
    if (visSamlet && post.entity === 'person' && samletModel.model && findGruppe(samletModel.model, recordId)?.ids.includes(post.id)) {
      setHistorikMaal({ ...post });
      return;
    }
    const gaa = () => {
      setHistorikMaal({ ...post });
      openRecord(post.entity, post.id);
    };
    if (erValgt(post.entity, post.id)) gaa(); else forladSikkert(gaa);
  };

  const doLogout = () => forladSikkert(() => { glemRet(); signOut().catch(() => {}); onLogout(); });

  // Den samlede side (#552, etape 2) skriver kun herigennem. `nr` = skrivningens egen kvittering; -1 = den fik ingen.
  const gemtMed = (nr: number, svar?: unknown, antalSaet: Promise<number | null> = Promise.resolve(null)): Gemt => {
    const ret = (ny: (k: Kvittering) => Kvittering) => { if (kvitteringNr.current === nr) setKvittering((k) => k && ny(k)); };
    return { dryRun, svar, antalSaet,
      suppler: (tekst) => ret((k) => ({ ...k, linjer: [...(k.linjer ?? []), tekst] })),
      erstat: (tekst) => ret((k) => ({ ...k, tekst })) };
  };
  // Et gem fra en formular; `options` er kalderens egne.
  const gemOgMeld = async (change: Change, titel: string, options: Parameters<typeof run>[2]) => {
    let vist: { nr: number; antalSaet?: Promise<number | null> } = { nr: -1 };
    const res = await run(change, titel, { ...options, kastKildeFejl: true, onKvittering: (k) => { vist = k; } });
    return res && gemtMed(vist.nr, 'result' in res ? res.result : undefined, vist.antalSaet);
  };
  const samletKontrakt: SamletKontrakt = {
    dryRun, sources, kildelisteFejl, revision: skriveRevision, forladSikkert, fortryd,
    gem: (change, titel, valg) => gemOgMeld(change, titel, { refresh: false, onKonflikt: valg?.onKonflikt,
      // Er emnet ikke en person (et sted), gælder formularens række, ellers den åbne person (uden `post`).
      post: valg?.personId ? { entity: 'person', id: valg.personId } : change.subjektType === 'person' ? { entity: 'person', id: change.subjektId } : undefined }),
    // Uden om submitChange, som kvalitetsarkets handleKvSave: funktionen er ikke en Change. Fejl går til formularen.
    gemOcrFelt: async (input, tekst) => {
      if (!await aarstalOk({ art: 'retLaesefejl', subjektType: 'person', subjektId: input.personId, felt: input.felt === 'foedsel' ? 'foedt' : input.felt, payload: { ny: { date_raw: input.korrigeret?.raw } } })) return undefined;
      if (!erAktuelRef.current()) throw new LoggetUdFejl();
      begyndSkrivning();
      const teknisk = tekniskKald({ fn: 'red_ret_ocr_felt', args: { ...input } });
      const noegle = nyHandling();
      let svarTabt: true | undefined;
      if (!dryRun) {
        try {
          await retOcrFelt(input, noegle);
        } catch (e) {
          if (!(e instanceof GemtUdenSvarFejl)) throw e;
          svarTabt = true; // gemt; siden henter selv personen igen
        } finally {
          setSkriveRevision((n) => n + 1);
          kvGridFetchedRef.current = false; // kvalitetsarket viser samme felter
        }
        if (!erAktuelRef.current() || !monteretRef.current) throw new LoggetUdFejl(true);
        hentPersonLinje(input.personId);
      }
      return gemtMed(visKvittering(dryRun ? 'oevelse' : 'gemt', medTabtSvar(tekst.udfoert, svarTabt), tekst.villeGoere, teknisk, { noegle, post: { entity: 'person', id: input.personId } }));
    },
  };
  const aabnGammel = (id: string) => navigate(redaktionPersonPath(id));
  // Forrige/Næste udskifter adressen, så browserens tilbageknap stadig fører til listen. Vagten spørger om ugemt tekst.
  const gaaIListen = (id: string, liste: string) => {
    const [sti, soeg = ''] = liste.split('?');
    setForvalg(null);
    navigate(skrivAdresse({ ...laesAdresse(sti, soeg), recordId: id, visning: visSamlet ? 'samlet' : null }), { replace: true });
  };


  // ============ RENDER ============
  return (
    <OpretKildeContext.Provider value={role === 'redaktion' ? opretNyKilde : null}>
    <Ramme adresse={adresse} rolle={session.role} bruger={session.email ?? ''} dryRun={dryRun} dryRunLaast={mediaBusy} onDryRun={setDryRun} onLogout={doLogout}>
      <PanelGraense navn="Beskeden om forældede linjer" noegle={foraeldede} tegn={() => foraeldede.length > 0 && (
        <div role="alert" style={{ ...foraeldetBjaelke, position: 'static', flex: 'none' }}>
          <span style={{ flex: 1 }}>Ændringen er gemt, men personens linje kunne ikke hentes igen for {foraeldede.map((id) => `»${persons.find((p) => p.id === id)?.navn ?? `person ${id}`}«`).join(', ')}. Navn, årstal, »Levende« og »Privat« kan være forældet.</span>
          {!henterLinjer && proevet === foraeldede && <span>Det lykkedes ikke. Prøv igen om lidt.</span>}
          <button type="button" disabled={henterLinjer} onClick={() => { setHenterLinjer(true); setProevet(foraeldede); void Promise.all(foraeldede.map(hentLinje)).then(() => setHenterLinjer(false)); }}>{henterLinjer ? 'Henter…' : 'Hent linjen igen'}</button>
        </div>
      )} />
      <div style={{ flex: 1, display: 'flex', minHeight: 0 }}>
        {entity === 'feed' || entity === 'sammenlign' || entity === 'foraeldre-konflikter' || entity === 'kildepersonaer' || entity === 'slettede-personer' || entity === 'steder' || entity === 'soeg' || entity === 'overblik' ? (
          <div data-scroll style={{ flex: 1, minWidth: 0, overflowY: 'auto', background: T.surfaceRaised }}>
            <PanelGraense navn="Siden" noegle={entity}>
            {entity === 'overblik'
              ? session.role === 'redaktion' && <Overblik revision={skriveRevision + aendringsRevision} aarFor={aarFor} fortryd={fortryd} />
              : entity === 'soeg'
              ? <Soegning kilder={soegeKilder} medSteder={role === 'redaktion'} q={query} onSoeg={saetSoeg} onProevIgen={hentListenIgen} revision={skriveRevision + aendringsRevision} />
              : entity === 'feed'
              ? <FeedStyring role={role} model={model} run={run} spoerg={spoerg} revision={aendringsRevision} />
              : entity === 'sammenlign'
              ? <SammenlignUdgaver role={role} dryRun={dryRun} send={submitChange} onBegynd={begyndSkrivning} onSvar={visSvar}
                  revision={skriveRevision} aendringsRevision={aendringsRevision} fortryd={fortryd} />
              : entity === 'foraeldre-konflikter'
              ? <ForaeldreListe revision={skriveRevision + aendringsRevision} filter={adresse.filter === 'alle' ? 'alle' : 'mangler'} onFilter={(f) => skift({ filter: f })} onOpen={(id) => openRecord('person', id)} />
              : entity === 'slettede-personer'
              ? <><SlettedePersoner role={role} dryRun={dryRun} revision={purgeRevision + aendringsRevision}
                  sletHelt={(r) => setSletPerson({ id: r.personId, navn: `person ${r.personId}`, direkteHelt: true })} fortryd={(r, opts) => medStederLaast(async () => {
                  const res = await run({ art: 'fortryd', subjektType: 'person', subjektId: r.personId,
                    payload: { changeSetId: r.changeSetId, force: opts?.force ?? false } }, 'Fortryd sletning', { refresh: false, kastFejl: true });
                  const kunDryRun = res?.dryRun ?? dryRun;
                  if (!kunDryRun) {
                    efterFortrydelse();
                    // Den genskabte person skal straks stå i personlisten og modellen igen.
                    hentAllePersoner().catch((e) => setLoadErr(oversaetFejl(String(e?.message ?? e))));
                    loadModel({ collapse: false }).then(setModel).catch((e) => setLoadErr(oversaetFejl(String(e?.message ?? e))));
                  }
                  return { dryRun: kunDryRun };
                })} />
                {role === 'redaktion' && <div style={{ padding: '0 26px 26px', maxWidth: 720 }}><PersonPurgeUdbakke dryRun={dryRun} role={role} revision={purgeRevision} onBegynd={begyndSkrivning}
                  submitChange={submitChange} erAktuel={() => erAktuelRef.current()} /></div>}</>
              : entity === 'steder'
              ? <StedPlacering role={role} dryRun={dryRun} send={submitChange} fortryd={fortryd} aendringsRevision={aendringsRevision + uklareFortrydelser} spaerre={stedSpaerre} laast={fortrydelserUdefra > 0} onBegynd={begyndSkrivning} onSvar={visSvar}
                  onske={stedOnske} onOnskeBrugt={() => setStedOnske(null)} startSoeg={adresse.q} />
              : <KildepersonaKo filter={adresse.filter ?? undefined} onFilter={(f) => skift({ filter: f })} role={role} dryRun={dryRun} onBegynd={begyndSkrivning} onKvittering={(slags, udfoert, villeGoere, teknisk) => visKvittering(slags, udfoert, villeGoere, teknisk)} />}
            </PanelGraense>
          </div>
        ) : visSamlet ? (
          <div data-scroll style={{ flex: 1, minWidth: 0, overflowY: 'auto', background: T.surfaceRaised }}>
            <PostNavigation entity={entity} id={recordId} onGaa={gaaIListen} />
            <PanelGraense navn="Personen" noegle={recordId}>
            <SamletPerson id={recordId} model={samletModel.model} modelFejl={samletModel.fejl} onProevIgen={samletModel.proevIgen}
              kontrakt={samletKontrakt} historikRaekke={historikMaal?.entity === 'person' ? historikMaal.id : null} onGammel={aabnGammel}
              tilbage={tilbage} retMaal={retHer && !retHer.brugt ? retHer.maal : null} onRetBrugt={() => setRetFra((r) => r && { ...r, brugt: true })} />
            </PanelGraense>
          </div>
        ) : visKvalitetsark ? (
          <PanelGraense navn="Kvalitetsarket" tegn={renderKvalitetsark} />
        ) : (
          <>
            {/* På en telefon er der ikke plads til begge dele; »Tilbage til listen« står over posten. */}
            {!kunListe && !(smalSkaerm && recordId) && (entity !== 'family' || role === 'redaktion') && <PanelGraense navn="Listen" noegle={entity} tegn={renderList} />}
            <div data-scroll style={{ flex: 1, minWidth: 0, background: T.surfaceRaised, ...(kunListe ? { display: 'flex', flexDirection: 'column' } : { overflowY: 'auto' }) }}>
              {recordId && <PostNavigation entity={entity} id={recordId} onGaa={gaaIListen} />}
              {entity === 'person' && recordId && foraeldet && (
                <div role="alert" style={foraeldetBjaelke}>
                  <span style={{ flex: 1 }}>Ændringen er gemt, men siden kunne ikke hentes igen. Det, du ser, kan være forældet: {foraeldet}</span>
                  <button type="button" onClick={() => hentPerson(recordId)}>Hent igen</button>
                </div>
              )}
              {(entity === 'estate' || entity === 'majorat') && godsHentefejl.length > 0 && (
                <div role="alert" style={foraeldetBjaelke}>
                  <span style={{ flex: 1 }}>
                    {godsHentefejl.map((e) => `${e === 'estate' ? 'Godslisten' : 'Majoratlisten'} kunne ikke hentes igen. `)}Det, du ser, kan være forældet, så navn og art kan først gemmes, når det er hentet.
                  </span>
                  <button type="button" onClick={refreshGodser}>Hent igen</button>
                </div>
              )}
              {fortrudtBesked && !recordId ? <div role="status" style={{ margin: 18, fontSize: 14, color: T.ink }}>{fortrudtBesked}</div> : null}
              {loadErr && <pre style={{ margin: 18, color: T.danger, fontSize: 13, whiteSpace: 'pre-wrap' }}>{loadErr}</pre>}
              {kunListe ? <div style={{ flex: 1, minHeight: 0, display: 'flex' }}><PanelGraense navn="Listen" noegle={entity} tegn={renderList} /></div> : <PanelGraense navn="Posten" noegle={`${entity}:${recordId}`}
                tegn={entity === 'person' ? renderPersonEditor : entity === 'slaegt' ? renderSlaegtEditor : entity === 'media' ? renderMediaBibliotekEditor : renderGenericEditor} />}
            </div>
          </>
        )}
      </div>
      <PanelGraense navn="Skift sted" noegle={skiftSted?.pid === recordId ? skiftSted : null} skriver onLuk={() => setSkiftSted(null)} tegn={() => skiftSted && skiftSted.pid === recordId && !!skiftSted.familie === (entity === 'family') && role === 'redaktion' && <SkiftStedDialog key={skiftSted.factId}
        factId={skiftSted.factId} stedId={skiftSted.stedId} stedNavn={skiftSted.stedNavn} label={skiftSted.label}
        send={(change) => runOgLuk(change, 'Skift sted', () => {
          setSkiftSted((nu) => (nu === skiftSted ? null : nu)); // et sent svar må ikke lukke en dialog, der er åbnet siden
          if (skiftSted.familie) genhentFamilier();
        })}
        onLuk={() => setSkiftSted(null)} />} />
      <PanelGraense navn="Slet person" noegle={sletPerson} skriver onLuk={() => setSletPerson(null)} tegn={() => sletPerson && <SletPersonDialog key={sletPerson.id}
        personId={sletPerson.id} navn={persons.find((p) => p.id === sletPerson.id)?.navn ?? sletPerson.navn} dryRun={dryRun} role={role} direkteHelt={sletPerson.direkteHelt}
        sletFortrydeligt={() => run({ art: 'sletPerson', subjektType: 'person', subjektId: sletPerson.id }, 'Sletning', { kastFejl: true })}
        // Også ved fejl: går svaret tabt, kan personen være slettet i basen.
        executeHelt={(opts) => { begyndSkrivning(); return executeSletHelt({ ...opts, role, erAktuel: () => erAktuelRef.current() }, { ...purgeStorage, submit: submitChange }).finally(rydSammenlignCache); }}
        rensHelt={(opts) => { begyndSkrivning(); return executeRensNavnILog({ ...opts, role }, (c, o) => submitChange(c, { ...o, erAktuel: () => erAktuelRef.current() })); }}
        kildeNavn={(id) => { const s = sources.find((x) => String(x.id) === String(id)); return s?.udgave || s?.titel || `Kilde ${id}`; }}
        // #883: en dækning ændrer også andres tekster, så intet hentet må blive stående og kunne gemmes igen. Også ved fejl (tabt svar).
        daekHelt={(opts) => { begyndSkrivning(); return executeDaekKildetekst({ ...opts, role }, (c, o) => submitChange(c, { ...o, erAktuel: () => erAktuelRef.current() }))
          .finally(() => { if (!opts.dryRun) { setRecCache({}); fetchedRef.current.clear(); rydSammenlignCache(); } }); }}
        oprydningHelt={() => { begyndSkrivning(); return executePurgeOprydning({ dryRun, role, erAktuel: () => erAktuelRef.current() }, { ...purgeStorage, submit: submitChange }); }}
        onClose={() => setSletPerson(null)} onHeltSlettet={() => {
          fjernPerson(sletPerson.id);
          setKvRows((rs) => rs.filter((r) => r.personId !== sletPerson.id));
          if (erValgt('person', sletPerson.id)) navigate(redaktionPath('person', null), { replace: true, forbiVagt: true });
          // Tøm også »hentet«-markeringen, ellers genhentes tidligere besøgte entitetslister aldrig (Codex-review P2).
          setRecCache({}); fetchedRef.current.clear(); setPurgeRevision((n) => n + 1);
          rydSammenlignCache();
          loadModel({ collapse: false }).then(setModel).catch((e) => setLoadErr(oversaetFejl(String(e?.message ?? e))));
        }} />} />
      <PanelGraense navn="Fejlbeskeden" noegle={fejlVindue} onLuk={() => setFejlVindue(null)} tegn={renderFejlVindue} />
      <PanelGraense navn="Kvitteringen" noegle={kvittering} onLuk={() => saetKvittering(null)}>
        <SkriveKvittering kvittering={kvittering} onLuk={() => saetKvittering(null)}
          onFortryd={fortrydFraKvittering} onSeHistorik={seHistorik} onVis={(p) => gaaTilSted(p.id, false)} onProevIgen={proevOpslagIgen} tilbage={tilbage} />
      </PanelGraense>
      <PanelGraense navn="Vælgeren" noegle={picker} onLuk={() => { setPicker(null); setPickQuery(''); }} tegn={renderPicker} />
      <PanelGraense navn="Opret person" noegle={opretPerson} skriver onLuk={() => setOpretPerson(null)} tegn={() => opretPerson && <OpretPersonDialog startNavn={opretPerson.navn} kobling={opretPerson.kobling}
        onOpret={opretPersonFlow} onLuk={() => setOpretPerson(null)} />} />
      <PanelGraense navn="Samme person" noegle={ssConfirm} onLuk={() => setSsConfirm(null)} tegn={renderSammeSomConfirm} />
      <PanelGraense navn="Flyt barn" noegle={flytBarn} onLuk={() => setFlytBarn(null)} tegn={renderFlytBarnPicker} />
      <PanelGraense navn="Billedvælgeren" noegle={mediaPickerOpen} onLuk={() => setMediaPickerOpen(false)} tegn={renderMediaPicker} />
      <PanelGraense navn="Tilknyt billede" noegle={mediaTilknytPicker} onLuk={() => { setMediaTilknytPicker(null); setMediaTilknytQuery(''); }} tegn={renderMediaTilknytPicker} />
      <PanelGraense navn="Vælg billede" noegle={vaelgEksisterende} onLuk={() => { setVaelgEksisterende(null); setVaelgEksisterendeQuery(''); }} tegn={renderVaelgEksisterendeMedie} />
      <PanelGraense navn="Billedet" noegle={mediaDetalje} skriver onLuk={() => setMediaDetalje(null)} tegn={renderMediaDetalje} />
      <PanelGraense navn="Billedet findes allerede" noegle={mediaDedup} onLuk={() => setMediaDedup(null)} tegn={renderMediaDedupDialog} />
      {bekraeftDialog}
      {aarstalDialog}
      {fortrydDialog}
      <UgemtDialog />
    </Ramme>
    </OpretKildeContext.Provider>
  );

  // ---- Personers OCR-kvalitetsark (Task 9b) ----
  // Vist kun for entity==='person' og en redaktør-session — den almindelige liste/editor
  // forbliver default og uændret for enhver anden entitet/rolle. Gengivet BÅDE i liste-header'et
  // (renderPostListe) og øverst i kvalitetsark-arbejdsområdet, så et skift virker begge veje.
  function renderPersonVisningToggle() {
    if (entity !== 'person' || role !== 'redaktion') return null;
    return (
      <div role="group" aria-label="Personvisning" style={{ display: 'flex', background: T.surfaceSunken, borderRadius: 7, padding: 2, gap: 2, flex: 'none' }}>
        {([['liste', 'Liste'], ['kvalitetsark', 'Kvalitetsark']] as const).map(([v, label]) => (
          <button key={v} type="button" aria-pressed={v === (visKvalitetsark ? 'kvalitetsark' : 'liste')} onClick={() => skiftPersonVisning(v)}
            style={{ border: 0, fontFamily: T.sans, fontSize: 11.5, fontWeight: 600, padding: '4px 9px', borderRadius: 5, cursor: 'pointer', background: v === (visKvalitetsark ? 'kvalitetsark' : 'liste') ? T.bordeaux : 'transparent', color: v === (visKvalitetsark ? 'kvalitetsark' : 'liste') ? T.onBordeaux : T.inkSecondary }}>
            {label}
          </button>
        ))}
      </div>
    );
  }

  // Erstatter det tidligere liste+editor-areal med grid (flex 1) + et fast kildepanel til højre,
  // når en celle er valgt (Global Constraints: "wide desktop workspace", ingen mobil-styles).
  function renderKvalitetsark() {
    const selectedRow = kvSelected ? kvRows.find((r) => r.personId === kvSelected.personId) ?? null : null;
    return (
      <>
        <div style={{ flex: 1, minWidth: 0, display: 'flex', flexDirection: 'column', background: T.surfaceRaised }}>
          <div style={{ flex: 'none', display: 'flex', alignItems: 'center', gap: 10, padding: '12px 16px', borderBottom: `1px solid ${T.line}` }}>
            {renderPersonVisningToggle()}
            <span style={{ fontFamily: T.serif, fontSize: 18, fontWeight: 600 }}>Personers OCR-kvalitetsark</span>
            <button type="button" onClick={loadKvalitetsark} disabled={kvLoading}
              style={{ marginLeft: 'auto', border: '1px solid rgba(34,31,26,.16)', borderRadius: 6, padding: '5px 10px', background: T.surfaceRaised, cursor: kvLoading ? 'default' : 'pointer', fontSize: 12.5 }}>
              {kvLoading ? 'Genindlæser…' : 'Genindlæs'}
            </button>
          </div>
          <div style={{ flex: 1, minHeight: 0 }}>
            <PersonKvalitetsark rows={kvRows} loading={kvLoading} error={kvError} selected={kvSelected}
              linjer={lineages} slaegter={slaegter}
              onSelect={handleKvSelect} onOpenPerson={handleKvOpenPerson} />
          </div>
        </div>
        {kvSelected && selectedRow && (
          <OcrKildepanel key={`${kvSelected.personId}:${kvSelected.felt}`}
            row={selectedRow} felt={kvSelected.felt} historik={kvHistorik} historikLoading={kvHistorikLoading}
            busy={kvBusy} error={kvSaveError} proevekoersel={dryRun}
            onSave={handleKvSave} onClose={handleKvClosePanel}
            onOpenPerson={handleKvOpenPerson} onRefreshRow={handleKvRefreshRow}
          />
        )}
      </>
    );
  }

  // ---- Listen ----
  function renderList() { return entity === 'media' ? renderMedieListe() : renderPostListe(); }
  function renderPostListe() {
    const slags = slagsFor(entity);
    if (!slags) return <div style={{ padding: 30, color: T.inkMuted }}>Den side findes ikke i redaktionen.</div>;
    const b = personBrowse;
    const navn = query.trim();
    const husket = kunListe ? husketListe() : null;
    const grund = listeTilstand(entity);
    const tilstand = grund !== 'klar' || !foraeldreFilter || mangler instanceof Set ? grund : mangler === 'fejl' ? 'fejl' : 'henter';
    const opretKnap: React.CSSProperties = { marginTop: 8, border: 0, background: 'transparent', padding: 0, fontFamily: T.sans, fontSize: 13, fontWeight: 600, color: T.bordeaux, cursor: 'pointer', display: 'block' };
    return (
      <PostListe slags={slags} udenMaerke={udenForaeldreFilter ? FORAELDRE_MAERKE : undefined} tilstand={tilstand} raekker={viste} ialt={raekker.length} adresse={adresse} valgtId={recordId} bred={kunListe && !smalSkaerm} postVisning={postVisning}
        onProevIgen={() => (entity === 'person' && persons.length ? hentManglerIgen() : hentListenIgen(entity))}
        rul={husket?.tilbage === skrivAdresse(adresse) ? husket.rul : 0}
        onAabn={(id, rul) => { huskListe({ entity, ids: viste.map((r) => r.id), tilbage: skrivAdresse({ ...adresse, recordId: null }), rul }); openRecord(entity, id, { liste: true, visning: postVisning }); }} onSoeg={saetSoeg} onSkift={skift}
        handling={{ titel: renderPersonVisningToggle(), opret: role !== 'redaktion' ? undefined : entity === 'person' ? (
          // #553: opret en ny person. Navnet tages fra søgefeltet og kan rettes i dialogen.
          <button type="button" onClick={() => setOpretPerson({ navn })} style={opretKnap}>{navn ? `+ Opret person »${navn}«` : '+ Opret person'}</button>
        ) : entity === 'estate' ? (
          // #555: opret et nyt gods (red_opret_estate). Navnet tages fra søgefeltet, så »findes ikke → opret« er ét skridt.
          <button type="button" disabled={!navn || opretter} onClick={() => void opretFraSoegning('estate', query)} style={{ ...opretKnap, ...(!navn || opretter ? { cursor: 'default', opacity: 0.5 } : {}) }}>
            {opretter ? 'Opretter gods…' : navn ? `+ Opret gods »${navn}«` : '+ Nyt gods (skriv navnet i søgefeltet)'}
          </button>
        ) : entity === 'arms' ? (
          // #555: som godser. Beskrivelsen (blasoneringen) er det, våbnet kendes på; billede og ejere tilføjes på våbnets side.
          <button type="button" disabled={!navn || opretter} onClick={() => void opretFraSoegning('arms', query)} style={{ ...opretKnap, textAlign: 'left', ...(!navn || opretter ? { cursor: 'default', opacity: 0.5 } : {}) }}>
            {opretter ? 'Opretter våben…' : navn ? `+ Opret våben »${navn}«` : '+ Nyt våben (skriv beskrivelsen i søgefeltet)'}
          </button>
        ) : undefined }}
        besked={(kolonneFejl || (mangler === 'fejl' && !foraeldreFilter)) && <div role="status" style={{ padding: '0 16px 10px', fontSize: 13, color: T.inkMuted }}>Nogle oplysninger kunne ikke hentes, så en kolonne eller et mærke mangler.</div>}
        overListen={b ? renderLinjerOgBogstaver(b) : entity === 'slaegt' ? renderSlaegterFejl() : undefined}
        foerRaekke={(r, forrige) => {
          if (b?.grouped) return initialOf(r.navn) !== (forrige && initialOf(forrige.navn))
            && <div style={{ padding: '7px 9px 3px', fontFamily: T.serif, fontSize: 16, fontWeight: 600, color: T.goldInk, borderBottom: '1px solid rgba(34,31,26,.07)' }}>{initialOf(r.navn)}</div>;
          const slaegtAf = (x: ListeRaekke | undefined) => (entity === 'slaegt' && x ? tekstlinjer.find((l) => l.id === x.id)?.slaegt : null);
          const slaegt = slaegtAf(r);
          return slaegt && slaegt !== slaegtAf(forrige) && <SlaegtOverskrift slaegt={slaegt} />;
        }} />
    );
  }

  function renderSlaegterFejl() {
    return slaegterFejl && tekstlinjer === nyeTekstlinjer && linjer.length > tekstlinjer.length && (
      <div role="alert" style={{ padding: 10, fontSize: 13, color: T.inkMuted }}>
        Slægterne kunne ikke hentes, så linjerne vises ikke.{' '}
        <button type="button" onClick={hentSlaegterIgen} style={{ border: 0, padding: 0, background: 'none', cursor: 'pointer', font: 'inherit', fontWeight: 600, color: T.bordeaux }}>Hent slægterne igen</button>
      </div>
    );
  }

  // Linje-filter (§9.2) og alfabet-hop: gælder kun personer.
  function renderLinjerOgBogstaver(b: NonNullable<typeof personBrowse>) {
    return (
      <>
        {linjeList.length > 0 && (
          <div style={{ padding: '0 14px 8px' }}>
            <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.inkMuted, marginBottom: 7 }}>Linjer</div>
            {[{ slaegt: null, linjer: [null] }, ...linjegrupper].map((g, i) => (
            <div key={i === 0 ? 'alle' : g.slaegt?.slug ?? 'uden'} role="group" aria-label={g.slaegt?.navn} style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginBottom: 6 }}>
              {g.slaegt && <div style={{ width: '100%', display: 'flex', alignItems: 'center', gap: 8, fontFamily: T.sans, fontSize: 12.5, fontWeight: 600, color: T.ink, marginTop: 2 }}>{g.slaegt.navn}{g.slaegt.ikkeUdgivet && <IkkeUdgivet />}</div>}
              {g.linjer.map((l) => {
                const on = activeLinje === (l?.linje ?? null);
                return (
                  <div key={l?.linje ?? 'all'} onClick={() => skift({ linje: l?.linje ?? null })} title={l?.navn ?? undefined} style={{ padding: '5px 11px', borderRadius: 15, fontFamily: T.sans, fontSize: 12.5, fontWeight: 600, cursor: 'pointer', background: on ? T.bordeaux : 'transparent', color: on ? T.onBordeaux : T.inkMuted, border: `1px solid ${on ? T.bordeaux : T.lineStrong}` }}>{l ? linjetekst(l) : 'Alle'}</div>
                );
              })}
            </div>
            ))}
          </div>
        )}
        {b.grouped && b.letters.length > 1 && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 3, padding: '0 14px 9px' }}>
            {[{ key: null as string | null, label: 'Alle' }, ...b.letters.map((l) => ({ key: l as string | null, label: l }))].map((L) => {
              const on = adresse.bogstav === L.key;
              return (
                <span key={L.label} onClick={() => skift({ bogstav: L.key })} style={{ fontFamily: T.mono, fontSize: 11, fontWeight: 500, minWidth: 19, height: 19, padding: '0 3px', display: 'flex', alignItems: 'center', justifyContent: 'center', borderRadius: 5, cursor: 'pointer', background: on ? T.bordeaux : T.surfaceSunken, color: on ? T.onBordeaux : T.inkMuted }}>{L.label}</span>
              );
            })}
          </div>
        )}
      </>
    );
  }

  function renderMedieListe() {
    const mediaKoe = (adresse.filter ?? 'alle') as MedieKoe | 'alle';
    const mediaQuery = query.trim().toLowerCase();
    const mediaFiltered = sortMediaForQueue(mediaBibliotek.filter((m) => {
      if (mediaKoe !== 'alle' && !m.koeer.includes(mediaKoe)) return false;
      return !mediaQuery || [m.titel, m.kunstner, m.originalFilnavn].filter(Boolean).join(' ').toLowerCase().includes(mediaQuery);
    }), mediaKoe);
    const mediaKoer: { key: MedieKoe | 'alle'; label: string }[] = [
      { key: 'alle', label: 'Alle' }, { key: 'rettigheder', label: 'Rettigheder' },
      { key: 'loese', label: 'Løse' }, { key: 'strandede', label: 'Strandede' },
      { key: 'papirkurv', label: 'Papirkurv' }, { key: 'dubletter', label: 'Mulige dubletter' },
    ];
    return (
      <div data-scroll style={{ flex: 'none', width: 286, borderRight: `1px solid ${T.line}`, background: T.surfaceGround, overflowY: 'auto', display: 'flex', flexDirection: 'column' }}>
        <div style={{ padding: '16px 16px 10px', position: 'sticky', top: 0, background: T.surfaceGround, zIndex: 2 }}>
          <div style={{ fontFamily: T.serif, fontSize: 21, fontWeight: 600, marginBottom: 9 }}>{slagsFor('media')!.flertal}</div>
          <input value={query} onChange={(e) => saetSoeg(e.target.value)} placeholder="Søg…" aria-label="Søg i medier" style={{ width: '100%', fontSize: 14, color: T.ink, background: T.surfaceRaised, border: '1px solid rgba(34,31,26,.14)', borderRadius: 8, padding: '9px 11px', outline: 'none' }} />
        </div>
        {role === 'redaktion' && <div style={{ padding: '0 16px 12px' }}>{renderBilledUpload({ subjektType: 'media', subjektId: '', uploadTarget: {} })}</div>}
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, padding: '0 14px 10px' }}>
          {mediaKoer.map((k) => {
            const aktiv = mediaKoe === k.key;
            const antal = k.key === 'alle' ? mediaBibliotek.length : mediaBibliotek.filter((m) => m.koeer.includes(k.key as MedieKoe)).length;
            return <button type="button" key={k.key} onClick={() => skift({ filter: k.key })}
              style={{ border: 0, borderRadius: 6, padding: '5px 8px', cursor: 'pointer', background: aktiv ? T.bordeaux : T.surfaceSunken, color: aktiv ? T.onBordeaux : T.inkMuted, fontFamily: T.mono, fontSize: 9.5 }}>
              {k.label} ({antal})
            </button>;
          })}
        </div>
        <div style={{ padding: '2px 10px 12px' }}>
          {mediaFiltered.map((m) => {
            const erBillede = m.mimeType?.startsWith('image/') === true && !!m.thumbUrl;
            const antalBrug = m.antalAfbildet + m.antalMentions;
            const alder = m.koeer.includes('strandede') ? formatMedieAlder(m.createdAt) : null;
            return (
              <div key={m.id} onClick={() => forladSikkert(() => { openRecord('media', m.id, { liste: true }); setMediaDetalje({ id: m.id, subjektType: 'media', subjektId: m.id }); })}
                style={{ display: 'flex', alignItems: 'center', gap: 10, padding: '9px', borderRadius: 9, cursor: 'pointer', background: m.id === recordId ? T.surfaceSunken : 'transparent', opacity: m.uploadStatus === 'fjernet' ? .55 : 1 }}>
                {erBillede ? <SignedImg src={m.thumbUrl!} alt={m.titel ?? m.slags} style={{ width: 42, height: 42, borderRadius: 7, objectFit: 'cover', background: T.surfaceSunken, flex: 'none' }} />
                  : <span style={{ width: 42, height: 42, borderRadius: 7, background: T.surfaceSunken, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', color: T.inkMuted, flex: 'none', fontSize: 17 }}>▤<small style={{ fontSize: 8 }}>{mediaSlagsLabel(m.slags)}</small></span>}
                <div style={{ flex: 1, minWidth: 0 }}>
                  <div style={{ fontFamily: T.serif, fontSize: 15.5, fontWeight: 600, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{m.titel || '(uden titel)'}</div>
                  <div style={{ fontFamily: T.mono, fontSize: 9, color: T.inkMuted, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                    {mediaSlagsLabel(m.slags)}{m.uploadStatus !== 'klar' ? ` · ${m.uploadStatus}` : ''}{m.maaPubliceres ? '' : ' · ej publiceret'}
                  </div>
                  <div style={{ fontSize: 10.5, color: T.inkMuted, marginTop: 2 }}>bruges {antalBrug} {antalBrug === 1 ? 'sted' : 'steder'}</div>
                  {alder ? (
                    <div style={{ fontSize: 10.5, color: alder.includes('muligvis i gang') ? T.inkMuted : T.inkMuted, marginTop: 2 }}>
                      {alder}
                    </div>
                  ) : null}
                </div>
              </div>
            );
          })}
          {!mediaFiltered.length && <div style={{ padding: '22px 10px', textAlign: 'center', fontSize: 13.5, color: T.inkMuted }}>{mediaBibliotek.length ? 'Ingen træffere' : 'Henter medier…'}</div>}
        </div>
      </div>
    );
  }

  function renderMediaBibliotekEditor() {
    const valgt = mediaBibliotek.find((m) => m.id === recordId);
    return (
      <div style={{ padding: '28px 30px', maxWidth: 760 }}>
        <div style={{ fontFamily: T.serif, fontSize: 29, fontWeight: 600 }}>Mediebibliotek</div>
        <div style={{ marginTop: 8, color: T.inkMuted, fontSize: 14, lineHeight: 1.5 }}>
          {valgt ? <>Valgt: <b>{valgt.titel || '(uden titel)'}</b>. Klik på rækken igen for at åbne filsiden.</>
            : 'Vælg et medie i listen for at åbne filsiden, redigere metadata og se hvor det bruges.'}
        </div>
        <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap', marginTop: 18 }}>
          {([['rettigheder', 'Rettigheder'], ['loese', 'Løse'], ['strandede', 'Strandede'], ['papirkurv', 'Papirkurv'], ['dubletter', 'Mulige dubletter']] as const).map(([key, label]) => (
            <div key={key} style={{ background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 10, padding: '12px 15px', minWidth: 120 }}>
              <div style={{ fontFamily: T.serif, fontSize: 22, fontWeight: 600 }}>{mediaBibliotek.filter((m) => m.koeer.includes(key)).length}</div>
              <div style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted }}>{label}</div>
            </div>
          ))}
        </div>
      </div>
    );
  }

  // ---- Person-editor ----
  function renderPersonEditor() {
    if (!curPerson) return <div style={{ padding: 30, color: T.inkMuted }}>Vælg en person.</div>;
    const p = curPerson;
    return (
      <div style={{ padding: '24px 30px 60px', maxWidth: 780 }}>
        <div style={{ display: 'flex', alignItems: 'flex-start', gap: 16 }}>
          <div style={{ width: 64, height: 64, borderRadius: '50%', background: T.bordeauxTint, border: `1.5px solid ${T.bordeaux}`, display: 'flex', alignItems: 'center', justifyContent: 'center', fontFamily: T.serif, fontSize: 24, fontWeight: 600, color: T.bordeaux }}>{initials(p.navn)}</div>
          <div style={{ flex: 1, minWidth: 0 }}>
            <div style={{ fontFamily: T.serif, fontSize: 30, fontWeight: 600, lineHeight: 1 }}>{p.navn}</div>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, marginTop: 7 }}>
              <span style={{ fontFamily: T.mono, fontSize: 11, color: T.inkMuted }}>{p.aar || '—'}</span>
              <span style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted, background: T.surfaceSunken, borderRadius: 5, padding: '3px 7px' }}>id {p.id}</span>
              <span style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted, background: T.surfaceSunken, borderRadius: 5, padding: '3px 7px' }}>{evidence?.koen ?? 'køn ?'}</span>
              <Link href={personPath(p.id)} style={{ fontSize: 12, fontWeight: 600, color: T.bordeaux }}>Vis på websiden ↗</Link>
              {role === 'redaktion' && <Link href={redaktionSamletPath(p.id)} style={{ fontSize: 12, fontWeight: 600, color: T.bordeaux }}>Åbn samlet</Link>}
              {p.efternavnAfledt && <span title="Efternavnet er afledt af linje-medlemskab, ikke en del af bogens rå navn" style={{ fontFamily: T.mono, fontSize: 10, color: T.bordeaux, background: '#f4e2e6', border: '1px solid rgba(136,26,51,.16)', borderRadius: 5, padding: '3px 7px' }}>efternavn afledt af linje</span>}
            </div>
          </div>
          <div style={{ display: 'flex', flexDirection: 'column', gap: 7, alignItems: 'flex-end' }}>
            <button type="button" aria-pressed={p.privat} onClick={() => spoergPrivat(p)} style={{ display: 'flex', alignItems: 'center', gap: 8, background: p.privat ? T.bordeauxTint : T.surfaceGround, border: `1.5px solid ${p.privat ? T.bordeaux : 'rgba(34,31,26,.16)'}`, borderRadius: 8, padding: '6px 11px', cursor: 'pointer', fontFamily: 'inherit' }}>
              <span aria-hidden="true" style={{ width: 26, height: 15, borderRadius: 8, background: p.privat ? T.bordeaux : '#cfc6b5', position: 'relative' }}><span style={{ position: 'absolute', top: 1.5, left: p.privat ? 12.5 : 1.5, width: 11, height: 11, borderRadius: '50%', background: '#fff' }} /></span>
              <span style={{ fontSize: 13, fontWeight: 600, color: p.privat ? T.bordeaux : T.inkMuted }}>Privat</span>
            </button>
            {/* Review 37 R37P11-2: levende kan rettes efter oprettelsen; afdød-retningen kræver bekræftelse. */}
            <LevendeKnap personId={p.id} levende={p.levende} privat={p.privat} run={run} />
            {/* Review 37 P11: én knap; dialogen afgør, om sletningen kan fortrydes, eller om personen skal slettes helt. */}
            <button type="button" onClick={() => setSletPerson({ id: p.id, navn: p.navn })} style={{ display: 'flex', alignItems: 'center', gap: 7, background: T.surfaceRaised, border: '1.5px solid rgba(138,43,43,.3)', borderRadius: 8, padding: '6px 11px', cursor: 'pointer', fontFamily: 'inherit' }}>
              <span aria-hidden="true" style={{ fontSize: 13, color: T.danger }}>🗑</span><span style={{ fontSize: 13, fontWeight: 600, color: T.danger }}>Slet person…</span>
            </button>
          </div>
        </div>

        <PostensAarbog id={p.id} model={model} andre={andrePoster === 'fejl' ? null : andrePoster} onAabn={(id) => openRecord('person', id)} samlet={role === 'redaktion'} />
        {andrePoster === 'fejl' ? <HentFejlLinje style={{ marginTop: 8 }} onProevIgen={hentAndrePosterIgen}>Kunne ikke hente personens poster i andre årbøger.</HentFejlLinje>
          : sammeSomHentning === 'fejl' && <HentFejlLinje style={{ marginTop: 8 }} onProevIgen={() => hentSammeSomIgen(p.id)}>Kunne ikke hente, om personen har poster i andre årbøger.</HentFejlLinje>}

        {/* key: ny person = nyt kildefelt — bog, side og bogens ord må aldrig følge med til den næste person (#389). */}
        <PanelGraense navn="Forældre" noegle={p.id}>
        <ForaeldrePaastandeControl key={`paastande-${p.id}`} personId={p.id} run={run} sammeSom={sammeSom} koblinger={sammeSomHentning} hentKoblinger={() => hentSammeSomIgen(p.id)} />
        </PanelGraense>

        <button type="button" aria-pressed={showAnno} onClick={() => setShowAnno((v) => !v)} style={{ marginTop: 14, border: 0, background: 'transparent', padding: 0, font: 'inherit', fontSize: 12.5, fontWeight: 600, color: T.bordeaux, cursor: 'pointer' }}>Forklaringer: {showAnno ? 'skjul' : 'vis'}</button>
        {showAnno && (
          <div style={{ marginTop: 16, ...annoBox }}>
            <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.1em', textTransform: 'uppercase', color: T.bordeaux, marginBottom: 4 }}>Sådan virker evidens-laget</div>
            <div style={{ fontSize: 13.5, lineHeight: 1.5, color: T.inkSecondary }}>Hvert <b>faktum</b> vises som en <b>konklusion</b> (den blåstemplede værdi) ovenpå en eller flere <b>oplysninger</b>, hver med sin <b>kildeangivelse</b>. Redaktøren tilføjer oplysninger og vælger konklusionen; intet overskrives destruktivt.</div>
          </div>
        )}

        <div style={sectionHeader(22)}>Kerne-fakta · konklusion ← oplysninger</div>
        {!evidence && <div style={{ color: T.inkMuted, fontSize: 13.5 }}>Henter evidens…</div>}
        <PanelGraense navn="Kerne-fakta" noegle={p.id} tegn={() => <>
        {evidence && FELT_DEFS.flatMap(([felt, label]) => (evidence.felter[felt] ?? [{ felt, faktatype: felt, factId: -1, konklusionAssertionId: null, oplysninger: [], uenig: false, stedId: null, stedNavn: null } as FeltEvidens]).map((f) => renderFactCard(p.id, label, f)))}
        {evidence && renderEkstraFelter(p.id, evidence)}
        {evidence?.ukendte?.length ? renderUkendteFelter(evidence.ukendte) : null}
        </>} />

        <div style={sectionHeader(22)}>Hændelser · tidslinje fra prosaen</div>
        {haendelseNotice && <div style={{ ...annoBox, color: T.bordeaux, fontSize: 12.5, marginBottom: 8 }}>{haendelseNotice}</div>}
        <PanelGraense navn="Hændelser" noegle={p.id} tegn={() => (
        <div style={{ display: 'flex', flexDirection: 'column', gap: 7 }}>
          {tidslinje.map((post) => {
            const dato = post.dato.raw ?? (post.dato.min && post.dato.max && post.dato.min !== post.dato.max
              ? `${post.dato.min} – ${post.dato.max}` : post.dato.min ?? post.dato.max ?? 'udateret');
            const statusser = ['kandidat','interessant','skjult'] as const;
            return <div key={post.id} style={{ background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: 10, padding: '10px 12px' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginBottom: 5 }}>
                <span style={{ fontFamily: T.mono, fontSize: 10, color: T.bordeaux }}>{dato}</span>
                <span style={{ fontFamily: T.mono, fontSize: 9, color: T.inkMuted, background: T.surfaceSunken, borderRadius: 5, padding: '2px 5px' }}>{post.art === 'rygrad' ? 'RYGRAD' : (post.kategori ?? 'ANDET').toUpperCase()}</span>
                <span style={{ flex: 1 }} />
                <button type="button" disabled={storySaving} onClick={() => nyStoryFraPost(post)}
                  style={{ border: '1px solid rgba(136,26,51,.28)', background: T.surfaceRaised, color: T.bordeaux, borderRadius: 6, padding: '3px 7px', fontFamily: T.mono, fontSize: 9, cursor: storySaving ? 'default' : 'pointer' }}>
                  + Historie
                </button>
                {post.art === 'haendelse' && post.haendelseId != null && <span style={{ display: 'flex', gap: 3 }}>
                  {statusser.map((status) => <span key={status}
                    onClick={() => run({ art: 'haendelseStatus', subjektType: 'person', subjektId: p.id, haendelseId: post.haendelseId, status }, 'Feed-status')}
                    style={{ fontFamily: T.mono, fontSize: 9, fontWeight: 600, padding: '3px 6px', borderRadius: 5, cursor: 'pointer', background: post.feedStatus === status ? T.bordeaux : T.surfaceSunken, color: post.feedStatus === status ? T.onBordeaux : T.inkMuted }}>
                    {status}
                  </span>)}
                </span>}
              </div>
              <div onClick={() => hopTilHaendelse(post)} style={{ fontFamily: T.serif, fontSize: 17, fontStyle: 'italic', lineHeight: 1.35, cursor: post.narrativeId != null ? 'pointer' : 'default' }}>“{post.klausul}”</div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginTop: 4 }}>
                <span style={{ flex: 1, fontFamily: T.mono, fontSize: 9.5, color: T.inkMuted }}>{[post.sourceTitel, post.side ? `s. ${post.side}` : null].filter(Boolean).join(', ') || 'kilde mangler'}</span>
                {post.art === 'haendelse' && post.haendelseId != null && post.narrativeId != null && retKildeHaendelse !== post.haendelseId && (
                  <button type="button" onClick={() => {
                    // Allerede skjult: intet at tilbyde — gå direkte til teksten.
                    if (post.feedStatus === 'skjult') hopTilHaendelse(post); else setRetKildeHaendelse(post.haendelseId ?? null);
                  }}
                    style={{ border: 0, background: 'none', padding: 0, color: T.bordeaux, fontSize: 12, fontWeight: 600, cursor: 'pointer' }}>
                    Ret i kilden
                  </button>
                )}
              </div>
              {post.art === 'haendelse' && post.haendelseId != null && retKildeHaendelse === post.haendelseId && (
                <div role="group" aria-label="Ret i kilden" style={{ ...annoBox, marginTop: 8, fontSize: 12.5, lineHeight: 1.45 }}>
                  Hændelsen er bygget af bogteksten og retter sig først, når hændelserne bygges igen. Ret fejlen i teksten,
                  og skjul hændelsen imens, så læserne ikke ser den forkerte. Når hændelserne er bygget igen, kan du vise den nye.
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, marginTop: 8 }}>
                    <button type="button" onClick={async () => {
                      setRetKildeHaendelse(null);
                      // Skjul først (run afventes, så en fejl vises, før teksten overtager skærmen), og gå så til teksten.
                      await run({ art: 'haendelseStatus', subjektType: 'person', subjektId: p.id, haendelseId: post.haendelseId, status: 'skjult' }, 'Feed-status');
                      hopTilHaendelse(post);
                    }} style={{ ...btnGreen, border: 0 }}>Skjul og gå til teksten</button>
                    <button type="button" onClick={() => { setRetKildeHaendelse(null); hopTilHaendelse(post); }}
                      style={{ ...btnGhost, border: 0, background: 'none' }}>Gå til teksten uden at skjule</button>
                    <button type="button" onClick={() => setRetKildeHaendelse(null)} style={{ ...btnGhost, border: 0, background: 'none' }}>Annullér</button>
                  </div>
                </div>
              )}
            </div>;
          })}
          {!tidslinje.length && <div style={{ color: T.inkMuted, fontSize: 13 }}>Ingen daterede poster endnu.</div>}
        </div>
        )} />

        <div style={sectionHeader(18)}>Minihistorier · alle statusser</div>
        <PanelGraense navn="Minihistorier" noegle={p.id} tegn={() => (
        <div style={{ display: 'flex', flexDirection: 'column', gap: 7 }}>
          {stories.map((story) => (
            <div key={story.id} style={{ background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: 10, padding: '10px 12px' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                <span style={{ fontFamily: T.serif, fontWeight: 600, fontSize: 17 }}>{story.titel || 'Historie uden titel'}</span>
                <span style={{ flex: 1 }} />
                {(['kladde', 'klar', 'publiceret', 'arkiveret'] as const).map((status) => (
                  <button key={status} type="button"
                    onClick={() => skiftStoryStatus(p.id, story, status)}
                    style={{ border: 0, borderRadius: 5, padding: '3px 6px', cursor: 'pointer', fontFamily: T.mono,
                      fontSize: 9, fontWeight: 600, background: story.status === status ? T.bordeaux : T.surfaceSunken,
                      color: story.status === status ? T.inkOnInverse : T.inkMuted }}>
                    {status}
                  </button>
                ))}
                <button type="button" disabled={storySaving} onClick={() => redigerStory(story)}
                  style={{ border: '1px solid rgba(34,31,26,.15)', background: T.surfaceGround, color: T.ink,
                    borderRadius: 6, padding: '3px 7px', fontFamily: T.mono, fontSize: 9, cursor: storySaving ? 'default' : 'pointer' }}>
                  Redigér
                </button>
              </div>
              <div style={{ marginTop: 5, fontSize: 13.5, lineHeight: 1.45, color: T.inkMuted }}>{story.tekst}</div>
              <div style={{ marginTop: 5, fontFamily: T.mono, fontSize: 9.5, color: T.inkMuted }}>
                {story.dato.raw || story.dato.min || 'udateret'} · {story.kilder.map((k) => [k.sourceTitel, k.side ? `s. ${k.side}` : null].filter(Boolean).join(', ')).filter(Boolean).join(' · ') || 'kilde mangler'}
              </div>
            </div>
          ))}
          {!stories.length && <div style={{ color: T.inkMuted, fontSize: 13 }}>Ingen historier endnu.</div>}
        </div>
        )} />

        <PanelGraense navn="Historien" noegle={p.id} tegn={() => storyEditor && (
          <div aria-busy={storySaving} style={{ marginTop: 10, background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '14px 15px' }}>
            <div style={{ display: 'flex', alignItems: 'center', marginBottom: 10 }}>
              <span style={{ fontFamily: T.serif, fontSize: 19, fontWeight: 600 }}>{storyEditor.storyId == null ? 'Ny minihistorie' : `Redigér historie #${storyEditor.storyId}`}</span>
              <span style={{ flex: 1 }} />
              <button type="button" disabled={storySaving} onClick={() => {
                if (storySaveGuardRef.current.busy) return;
                forladSikkert(() => { storySaveGuardRef.current.invalidate(); setStoryEditor(null); }, 'historie');
              }} style={{ border: 0, background: 'transparent', color: T.inkMuted, cursor: storySaving ? 'default' : 'pointer' }}>Luk</button>
            </div>
            <fieldset disabled={storySaving} style={{ border: 0, padding: 0, margin: 0, minWidth: 0 }}>
            <input value={storyEditor.titel} placeholder="Titel (valgfri)"
              onChange={(e) => setStoryEditor((s) => s && ({ ...s, titel: e.target.value }))}
              style={{ width: '100%', border: '1px solid rgba(34,31,26,.16)', borderRadius: 7, padding: '8px 9px', background: T.surfaceRaised, color: T.ink }} />
            <textarea value={storyEditor.tekst} rows={5} placeholder="Omskriv til en minihistorie på cirka 40–90 ord"
              onChange={(e) => setStoryEditor((s) => s && ({ ...s, tekst: e.target.value }))}
              style={{ width: '100%', marginTop: 8, resize: 'vertical', border: '1px solid rgba(34,31,26,.16)', borderRadius: 7, padding: '8px 9px', background: T.surfaceRaised, color: T.ink, lineHeight: 1.5 }} />
            <div style={{ marginTop: 3, fontFamily: T.mono, fontSize: 9.5, color: T.inkMuted }}>
              {storyEditor.tekst.trim() ? storyEditor.tekst.trim().split(/\s+/).length : 0} ord · vejledende norm 40–90
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4,minmax(0,1fr))', gap: 7, marginTop: 9 }}>
              {([['dateMin', 'Dato min'], ['dateMax', 'Dato max'], ['dateQualifier', 'Kvalifikator'], ['dateRaw', 'Dato som skrevet']] as const).map(([key, label]) => (
                key === 'dateQualifier' ? (
                  // Review 37 R37B-4: et valgfelt med netop de værdier, story_date_qualifier_chk tillader.
                  <select key={key} aria-label={label} value={storyEditor.dateQualifier}
                    onChange={(e) => setStoryEditor((s) => s && ({ ...s, dateQualifier: e.target.value }))}
                    style={{ minWidth: 0, border: '1px solid rgba(34,31,26,.16)', borderRadius: 7, padding: '7px 8px', background: T.surfaceRaised, color: T.ink }}>
                    {STORY_DATO_KVALIFIKATORER.map(([v, l]) => <option key={v || 'tom'} value={v}>{l}</option>)}
                    {!STORY_DATO_KVALIFIKATORER.some(([v]) => v === storyEditor.dateQualifier) && (
                      <option value={storyEditor.dateQualifier}>{storyEditor.dateQualifier}</option>
                    )}
                  </select>
                ) : (
                <input key={key} value={storyEditor[key]} placeholder={label}
                  onChange={(e) => setStoryEditor((s) => s && ({ ...s, [key]: e.target.value }))}
                  style={{ minWidth: 0, border: '1px solid rgba(34,31,26,.16)', borderRadius: 7, padding: '7px 8px', background: T.surfaceRaised, color: T.ink }} />
                )
              ))}
            </div>
            <label style={{ display: 'flex', alignItems: 'center', gap: 6, marginTop: 8, fontSize: 12.5, color: T.inkMuted }}>
              <input type="checkbox" checked={storyEditor.privat}
                onChange={(e) => setStoryEditor((s) => s && ({ ...s, privat: e.target.checked }))} /> Privat
            </label>
            <div style={{ marginTop: 10, fontFamily: T.mono, fontSize: 10, color: T.goldInk }}>KILDER</div>
            {storyEditor.kilder.map((k, i) => (
              <div key={`${k.sourceId}-${i}`} style={{ display: 'grid', gridTemplateColumns: '1fr 1fr auto', gap: 7, marginTop: 6 }}>
                <select value={k.sourceId} onChange={(e) => setStoryEditor((s) => s && ({ ...s,
                  kilder: s.kilder.map((x, j) => j === i ? { ...x, sourceId: Number(e.target.value) } : x) }))}
                  style={{ border: '1px solid rgba(34,31,26,.16)', borderRadius: 7, padding: '7px 8px', background: T.surfaceRaised, color: T.ink }}>
                  {sources.map((source) => <option key={source.id} value={source.id}>{source.titel ?? source.udgave ?? `Kilde #${source.id}`}</option>)}
                </select>
                <input value={k.side} placeholder="Side" onChange={(e) => setStoryEditor((s) => s && ({ ...s,
                  kilder: s.kilder.map((x, j) => j === i ? { ...x, side: e.target.value } : x) }))}
                  style={{ border: '1px solid rgba(34,31,26,.16)', borderRadius: 7, padding: '7px 8px', background: T.surfaceRaised, color: T.ink }} />
                <button type="button" onClick={() => setStoryEditor((s) => s && ({ ...s, kilder: s.kilder.filter((_, j) => j !== i) }))}
                  style={{ border: 0, background: T.surfaceSunken, color: T.bordeaux, borderRadius: 6, cursor: 'pointer' }}>Fjern</button>
              </div>
            ))}
            <div style={{ display: 'flex', gap: 8, marginTop: 9 }}>
              <button type="button" disabled={!sources.length}
                onClick={() => setStoryEditor((s) => s && ({ ...s, kilder: [...s.kilder, { sourceId: sources[0].id, side: '' }] }))}
                style={{ border: '1px solid rgba(34,31,26,.15)', background: T.surfaceRaised, color: T.ink, borderRadius: 7, padding: '7px 10px', cursor: sources.length ? 'pointer' : 'default' }}>+ Kilde</button>
              <button type="button" disabled={!storyEditor.tekst.trim()} onClick={() => gemStory(p.id)}
                style={{ border: 0, background: T.bordeaux, color: T.onBordeaux, borderRadius: 7, padding: '8px 13px', cursor: storyEditor.tekst.trim() ? 'pointer' : 'default' }}>Gem historie</button>
            </div>
            </fieldset>
          </div>
        )} />

        <PanelGraense navn="Familie og relationer" noegle={p.id} tegn={() => renderFamilieRelationer(p.id)} />

        <PanelGraense navn="Biografien" noegle={p.id}>
        <PersonNarrativeRecordEditor key={`kildeposter:${p.id}`} personId={Number(p.id)} revision={personNarrativeRefresh + aendringsRevision} advar={role === 'redaktion'} onChange={submitNarrativeRecordChange}
          fokus={narrativFokus} onFokus={vedNarrativFokus} spoerg={spoerg} />
        </PanelGraense>

        <PanelGraense navn="Materiale" noegle={p.id} tegn={() => renderMateriale({ subjektType: 'person', subjektId: p.id, uploadTarget: { afbildetPersonId: p.id } })} />

        {historikAfsnit('person', String(p.id))}
      </div>
    );
  }

  // Narrativ-editor (udgave-faner + tekstfelt + billed-indsættelse + forhåndsvisning) —
  // generaliseret fra person-only (billeder-i-narrativer 2026-07-05, Slice C3) til ethvert subjekt
  // ('person' | 'slaegt' | 'lineage'), så person-editoren og den nye slægts/linje-editor genbruger
  // ÉN implementering i stedet for en parallel kopi. Læser stadig den fælles narrativer/
  // aktivSourceId/narrativUdkast/nyUdgave-state (sat af loadNarrativer for det aktuelle subjekt).
  function renderNarrativEditor(subjekt: { type: string; id: number | string }) {
    return (
      <>
        <div style={sectionHeader(24)}>Narrativ · biografi</div>
        <div style={{ background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '14px 15px' }}>
          {/* Udgave-faner: én pr. kilde subjektet har en narrativ i, + evt. ny (ugemt) udgave + "+ Ny udgave" */}
          <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap', marginBottom: 10 }}>
            {narrativer.map((n) => (
              <div key={n.id} onClick={() => vaelgUdgave(n.sourceId)} style={{ fontSize: 12.5, padding: '4px 10px', borderRadius: 7, cursor: 'pointer',
                background: n.sourceId === aktivSourceId ? T.bordeaux : 'transparent', color: n.sourceId === aktivSourceId ? T.onBordeaux : T.inkMuted,
                border: `1px solid ${n.sourceId === aktivSourceId ? T.bordeaux : 'rgba(34,31,26,.16)'}` }}>
                {n.udgave ?? n.sourceTitel ?? `Kilde ${n.sourceId ?? '—'}`}{n.privat ? ' · privat' : ''}
              </div>
            ))}
            {aktivSourceId != null && !narrativer.some((n) => n.sourceId === aktivSourceId) && (
              <div style={{ fontSize: 12.5, padding: '4px 10px', borderRadius: 7, background: T.bordeaux, color: T.onBordeaux, border: `1px solid ${T.bordeaux}` }}>
                {sources.find((s) => s.id === aktivSourceId)?.udgave ?? `Kilde ${aktivSourceId}`} · ny
              </div>
            )}
            <div onClick={() => setNyUdgave((u) => u ?? { titel: '', udgave: '', aar: '' })} style={{ fontSize: 12.5, padding: '4px 10px', borderRadius: 7, cursor: 'pointer', border: '1px dashed rgba(34,31,26,.3)', color: T.inkMuted }}>+ Ny udgave</div>
          </div>

          {udgaveFortrudt && (
            <div role="alert" style={{ ...annoBox, marginBottom: 10, fontSize: 12.5, color: T.danger }}>
              Udgaven er fortrudt og findes ikke længere. Teksten kan ikke gemmes her; kopiér den, før du vælger en anden udgave.
            </div>
          )}

          {/* Ny udgave: vælg eksisterende kilde subjektet ikke har endnu, ELLER opret en ny DAA-udgave */}
          {nyUdgave != null && (
            <div style={{ ...annoBox, marginBottom: 10, padding: '10px 11px', display: 'flex', flexDirection: 'column', gap: 8 }}>
              <div style={{ fontSize: 11.5, color: T.inkMuted }}>Vælg en udgave subjektet ikke har endnu:</div>
              <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                {ledigeSources.map((s) => (
                  <div key={s.id} onClick={() => vaelgUdgave(s.id)} style={{ fontSize: 12.5, padding: '4px 9px', borderRadius: 6, cursor: 'pointer', border: '1px solid rgba(34,31,26,.16)', color: T.inkMuted }}>
                    {s.udgave ?? s.titel ?? `Kilde ${s.id}`}
                  </div>
                ))}
                {ledigeSources.length === 0 && <span style={{ fontSize: 12, color: T.inkMuted }}>(ingen ledige)</span>}
              </div>
              <div style={{ fontSize: 11.5, color: T.inkMuted, marginTop: 2 }}>… eller opret en ny DAA-udgave:</div>
              <fieldset disabled={narrativGemmer} style={{ ...FELTGRUPPE, display: 'flex', gap: 6, flexWrap: 'wrap', alignItems: 'center' }}>
                <input placeholder="Titel" value={nyUdgave.titel} onChange={(e) => setNyUdgave((u) => ({ ...u!, titel: e.target.value }))} style={{ fontSize: 12.5, padding: '5px 8px', border: '1px solid rgba(34,31,26,.16)', borderRadius: 6, background: '#fff', color: T.inkSecondary, outline: 'none', flex: 1, minWidth: 120 }} />
                <input placeholder="Udgave (DAA 1982-84)" value={nyUdgave.udgave} onChange={(e) => setNyUdgave((u) => ({ ...u!, udgave: e.target.value }))} style={{ fontSize: 12.5, padding: '5px 8px', border: '1px solid rgba(34,31,26,.16)', borderRadius: 6, background: '#fff', color: T.inkSecondary, outline: 'none', width: 150 }} />
                <input placeholder="År" value={nyUdgave.aar} onChange={(e) => setNyUdgave((u) => ({ ...u!, aar: e.target.value }))} style={{ fontSize: 12.5, padding: '5px 8px', border: '1px solid rgba(34,31,26,.16)', borderRadius: 6, background: '#fff', color: T.inkSecondary, outline: 'none', width: 64 }} />
                <div onClick={opretUdgave} style={{ fontSize: 12.5, fontWeight: 600, color: T.inkOnInverse, background: T.success, borderRadius: 6, padding: '6px 11px', cursor: narrativGemmer ? 'default' : 'pointer', opacity: narrativGemmer ? 0.45 : 1 }}>Opret</div>
              </fieldset>
            </div>
          )}

          <fieldset disabled={narrativGemmer} style={FELTGRUPPE}>
          <div style={{ marginBottom: 6 }}>
            <span onClick={() => { if (!narrativGemmer) setMediaPickerOpen(true); }} style={{ fontSize: 12.5, fontWeight: 600, color: T.bordeaux, cursor: 'pointer' }}>🖼 Indsæt billede</span>
          </div>
          <textarea ref={narrativTextareaRef} value={narrativUdkast.tekst}
            onChange={(e) => setNarrativUdkast((u) => ({ ...u, tekst: e.target.value }))}
            onSelect={(e) => { narrativSelPos.current = e.currentTarget.selectionStart ?? 0; }}
            style={{ width: '100%', height: 104, fontSize: 14, lineHeight: 1.55, color: T.inkSecondary, background: '#fff', border: '1px solid rgba(34,31,26,.16)', borderRadius: 9, padding: '11px 12px', outline: 'none', resize: 'vertical' }} />
          {/* Passiv forhåndsvisning — viser hvordan [[type:id|tekst]]-links renderes for publikum,
              så redaktøren kan se om en redigering har brudt et eksisterende link. Ikke klikbar
              (undgår at navigere væk fra en igangværende redigering, jf. review 12 fund om
              korrumperbare tokens i den rå textarea). Fanger KUN knækket token-grammatik — et
              syntaktisk gyldigt token der peger på forkert id ser identisk ud med et korrekt. */}
          {!!narrativUdkast.tekst && (
            <div style={{ marginTop: 8, ...annoBox, fontSize: 12.5, lineHeight: 1.5, color: T.inkMuted }}>
              <div style={{ fontSize: 10.5, letterSpacing: '.08em', textTransform: 'uppercase', color: T.inkMuted, marginBottom: 3 }}>Sådan vises det for besøgende</div>
              <NarrativRenderer tekst={narrativUdkast.tekst} onPickPerson={() => {}} hrefFor={(id) => redaktionPath('person', id)} linkColor={T.bordeaux} inactiveColor={T.inkMuted} />
            </div>
          )}
          <div style={{ display: 'flex', alignItems: 'center', gap: 10, marginTop: 9 }}>
            <label style={{ fontSize: 12, color: T.inkMuted, display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer' }}>
              <input type="checkbox" checked={narrativUdkast.privat} onChange={(e) => setNarrativUdkast((u) => ({ ...u, privat: e.target.checked }))} /> privat
            </label>
            <label style={{ fontSize: 12, color: T.inkMuted, display: 'flex', alignItems: 'center', gap: 5 }}>
              side <input value={narrativUdkast.side} onChange={(e) => setNarrativUdkast((u) => ({ ...u, side: e.target.value }))} placeholder="fx 209-211" style={{ fontSize: 12, padding: '4px 7px', border: '1px solid rgba(34,31,26,.16)', borderRadius: 6, background: '#fff', color: T.inkSecondary, outline: 'none', width: 78 }} />
            </label>
            <div style={{ flex: 1 }} />
            <div onClick={() => { void gemNarrativ(subjekt); }} aria-disabled={narrativGemmer || udgaveFortrudt} style={{ fontSize: 13, fontWeight: 600, color: T.inkOnInverse, background: T.success, borderRadius: 7, padding: '8px 13px', cursor: narrativGemmer || udgaveFortrudt ? 'default' : 'pointer', opacity: narrativGemmer || udgaveFortrudt ? 0.45 : 1 }}>Gem narrativ</div>
          </div>
          </fieldset>
        </div>
      </>
    );
  }

  // Slægts/linje-narrativ-editor (billeder-i-narrativer 2026-07-05, Slice C3) — vælger mellem den
  // faste "Generelt"-beskrivelse og en af de 5 navngivne linjer (venstre liste, renderList's
  // slaegt-gren), genbruger narrativ-editoren fuldt ud + Materiale for linjer (ikke "Generelt",
  // der er en sentinel uden egen billed-samling).
  function renderSlaegtEditor() {
    if (!slaegtSubjekt) return <div style={{ padding: 30, color: T.inkMuted }}>Vælg »{GENERELT}« eller en linje.</div>;
    return (
      <div style={{ padding: '24px 30px 60px', maxWidth: 780 }}>
        <div style={{ fontFamily: T.serif, fontSize: 30, fontWeight: 600, lineHeight: 1, marginBottom: 16 }}>{slaegtSubjekt.label}</div>
        {narrativFejl ? (
          <div role="alert" style={{ margin: '12px 0', color: T.danger, fontSize: 13.5 }}>
            Narrativet kunne ikke hentes: {narrativFejl}{' '}
            <span onClick={() => loadNarrativer(slaegtSubjekt.type, slaegtSubjekt.id)} style={{ fontWeight: 600, color: T.bordeaux, cursor: 'pointer' }}>Prøv igen</span>
          </div>
        ) : <PanelGraense navn="Biografien" noegle={slaegtSubjekt.id} tegn={() => renderNarrativEditor(slaegtSubjekt)} />}
        {role === 'redaktion' && slaegtensRod && <PanelGraense navn="Skrivemåder" noegle={slaegtensRod.id}>
          <Skrivemaader key={slaegtensRod.id} rod={slaegtensRod} revision={skriveRevision} sources={sources} kildelisteFejl={kildelisteFejl} dryRun={dryRun}
            run={run} spoerg={spoerg} />
        </PanelGraense>}
        {slaegtSubjekt.type === 'lineage' && <PanelGraense navn="Materiale" noegle={slaegtSubjekt.id} tegn={() => renderMateriale({
          subjektType: 'lineage', subjektId: String(slaegtSubjekt.id),
          uploadTarget: { objektType: 'lineage', objektId: String(slaegtSubjekt.id) },
        })} />}
        {historikAfsnit(slaegtSubjekt.type, String(slaegtSubjekt.id))}
      </div>
    );
  }

  // Filvælger og formular til et nyt billede: i en posts materiale og, uden mål, under Billeder (#552).
  function renderBilledUpload({ subjektType, subjektId, uploadTarget }: {
    subjektType: string; subjektId: string; uploadTarget: Record<string, unknown>;
  }) {
    const uploadLaast = mediaPick !== null && mediaPick.nr === mediaGemmerNr; // skrives der efter »Gem«, går det tabt
    const maal = deriveMediaDedupTarget(uploadTarget);
    return (
      <>
        <input ref={mediaInputRef} type="file" accept="image/*" style={{ display: 'none' }}
          onChange={(e) => {
            const file = e.target.files?.[0];
            e.target.value = '';
            if (!file) return;
            setMediaDedup(null);
            setMediaPick({ file, previewUrl: URL.createObjectURL(file), nr: ++mediaPickNr.current });
            if (!mediaForm.titel) setMediaForm((f) => ({ ...f, titel: file.name.replace(/\.[^.]+$/, '') }));
          }} />

        {!mediaPick ? (
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            <div onClick={() => mediaInputRef.current?.click()} style={{ fontSize: 13, fontWeight: 600, color: T.bordeaux, border: '1px solid rgba(136,26,51,.3)', borderRadius: 7, padding: '8px 13px', display: 'inline-block', cursor: 'pointer' }}>
              {maal ? '+ Vælg billede' : '+ Upload billede'}
            </div>
            {maal ? (
              <div onClick={() => {
                setVaelgEksisterende(maal);
                setVaelgEksisterendeQuery('');
                refreshMediaBibliotek();
              }} style={{ fontSize: 13, fontWeight: 600, color: T.bordeaux, border: '1px solid rgba(136,26,51,.3)', borderRadius: 7, padding: '8px 13px', display: 'inline-block', cursor: 'pointer' }}>
                Vælg eksisterende billede
              </div>
            ) : null}
          </div>
        ) : (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 14, alignItems: 'flex-start' }}>
            <img src={mediaPick.previewUrl} alt="" style={{ width: 96, height: 96, objectFit: 'cover', borderRadius: 10, flex: 'none' }} />
            <div style={{ flex: '1 1 180px', minWidth: 0 }}>
              <fieldset disabled={uploadLaast} style={{ ...FELTGRUPPE, opacity: uploadLaast ? 0.6 : 1 }}>
              <div style={{ display: 'flex', gap: 5, flexWrap: 'wrap', marginBottom: 8 }}>
                {MEDIA_SLAGS.map(({ code, label }) => (
                  <span key={code} onClick={uploadLaast ? undefined : () => setMediaForm((f) => ({ ...f, slags: code }))}
                    style={{ fontFamily: T.mono, fontSize: 11, fontWeight: 600, padding: '4px 8px', borderRadius: 6, cursor: 'pointer', background: mediaForm.slags === code ? T.bordeaux : T.surfaceSunken, color: mediaForm.slags === code ? T.onBordeaux : T.inkMuted }}>
                    {label}
                  </span>
                ))}
              </div>
              <input value={mediaForm.titel} onChange={(e) => setMediaForm((f) => ({ ...f, titel: e.target.value }))}
                placeholder="Titel" style={inp} />
              <div style={{ display: 'flex', gap: 8, marginTop: 8 }}>
                <input value={mediaForm.kunstner} onChange={(e) => setMediaForm((f) => ({ ...f, kunstner: e.target.value }))} placeholder="Kunstner" style={inp} />
                <input value={mediaForm.datering} onChange={(e) => setMediaForm((f) => ({ ...f, datering: e.target.value }))} placeholder="Datering" style={inp} />
              </div>
              <div style={{ display: 'flex', gap: 5, flexWrap: 'wrap', marginTop: 8 }}>
                {MEDIA_RETTIGHED_STATUS.map((s) => (
                  <span key={s} onClick={uploadLaast ? undefined : () => setMediaForm((f) => ({ ...f, rettighederStatus: s }))}
                    style={{ fontFamily: T.mono, fontSize: 10, padding: '4px 7px', borderRadius: 6, cursor: 'pointer', background: mediaForm.rettighederStatus === s ? T.bordeaux : T.surfaceSunken, color: mediaForm.rettighederStatus === s ? T.onBordeaux : T.inkMuted }}>
                    {s}
                  </span>
                ))}
              </div>
              <label style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 13, color: T.inkMuted, marginTop: 8 }}>
                <input type="checkbox" checked={mediaForm.maaPubliceres} onChange={(e) => setMediaForm((f) => ({ ...f, maaPubliceres: e.target.checked }))} />
                Må publiceres (rettigheder afklaret)
              </label>
              </fieldset>
              <div style={{ display: 'flex', gap: 8, marginTop: 10 }}>
                <div onClick={mediaBusy ? undefined : async () => {
                  if (!mediaForm.titel.trim()) return;
                  const pick = mediaPick; // denne fil og dette emne; et sent svar må ikke røre det, der er åbent til den tid
                  setMediaBusy(true); setMediaGemmerNr(pick.nr);
                  try {
                    const built = await buildVariants(pick.file);
                    const { thumb, medium, large, sha256 } = built;
                    const existing = await fetchExistingMediaBySha(sha256);
                    if (existing) {
                      const alreadyLinked = maal !== null && await fetchMediaLinked(existing.id, maal);
                      if (mediaPickRef.current === pick && erValgt(entity, recordId)) setMediaDedup({ existing, built, target: maal, alreadyLinked });
                      return;
                    }
                    const res = await run({ art: 'uploadMedia', subjektType, subjektId, payload: {
                      ...uploadTarget, slags: mediaForm.slags, titel: mediaForm.titel.trim(),
                      kunstner: mediaForm.kunstner.trim() || null, datering: mediaForm.datering.trim() || null,
                      rettighederStatus: mediaForm.rettighederStatus, maaPubliceres: mediaForm.maaPubliceres,
                      file: large.file, mimeType: large.mimeType,
                      byteSize: large.byteSize, bredde: large.bredde, hoejde: large.hoejde,
                      originalFilnavn: pick.file.name, storagePath: large.storagePath, sha256,
                      varianter: [thumb, medium],
                    } }, 'Materiale', { samlet: true });
                    // Den valgte fil og indtastningen bliver stående i øvetilstand og ved en fejl.
                    if (res && !res.dryRun && mediaPickRef.current === pick) {
                        setMediaPick(null); setMediaForm(TOM_MEDIAFORM);
                        const gaaet = meldGemt(uploadNoegle(pick.nr)); // en ventende navigation er redaktørens eget valg
                        if (!gaaet && !maal && res.result != null) openRecord('media', String(res.result)); // filsiden, hvor det kan knyttes til noget
                      }
                  } catch (e) {
                    visFejl(skriveFejlTitel(e, 'Materiale fejlede'), oversaetFejl(String((e as Error)?.message ?? e)));
                  } finally {
                    setMediaBusy(false); setMediaGemmerNr(null);
                  }
                }} style={btnGreen}>{mediaBusy ? 'Behandler…' : 'Gem'}</div>
                {annullerKnap(uploadLaast, () => { setMediaDedup(null); setMediaPick(null); setMediaForm(TOM_MEDIAFORM); })}
              </div>
            </div>
          </div>
        )}
      </>
    );
  }

  // Materiale-galleri + upload/fjern/slet — delt mellem person-editoren (afbildetPersonId) og
  // objekt-foto på generiske entiteter (estate/coat_of_arms via objektType/objektId, Slice 0h).
  // subjektType/subjektId styrer KUN red_suggest-fallbacken (buildRpcCall's uploadMedia/fjernMedia/
  // sletRelation-grene læser dem ikke) — sat til noget meningsfuldt for audit-sporet alligevel.
  function renderMateriale({ subjektType, subjektId, uploadTarget }: {
    subjektType: string; subjektId: string; uploadTarget: Record<string, unknown>;
  }) {
    const mayUpload = role === 'redaktion';
    // Lightbox (Slice A): kun url-bærende rækker er navigerbare (nogle kan mangle url, fx
    // 'kladde' eller mislykket signering) — filtrér FØR indeksering, ellers kan pil-navigation
    // lande på en url-løs post og lukke lightboxen uventet.
    const mediaMedLightbox = withUrl(media.filter((m) => m.uploadStatus === 'klar' && m.mimeType?.startsWith('image/') === true && !!m.thumbUrl));
    return (
      <>
        <div style={sectionHeader(24)}>Materiale</div>
        <div style={{ background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '14px 15px' }}>
          {media.length ? (
            <div style={{ display: 'flex', gap: 9, flexWrap: 'wrap', marginBottom: 12 }}>
              {media.map((m) => {
                const erBillede = m.mimeType?.startsWith('image/') === true && !!m.thumbUrl && !!m.url;
                return <div key={m.id} style={{ width: 96 }}>
                  {erBillede ? (
                    <SignedImg src={m.thumbUrl!} alt={m.titel ?? m.slags}
                      onClick={() => {
                        if (mayUpload) setMediaDetalje({ id: m.id, subjektType, subjektId });
                        else {
                          const i = mediaMedLightbox.findIndex((x) => x.id === m.id);
                          if (i >= 0) setMediaLightbox(i);
                        }
                      }}
                      style={{ width: 96, height: 96, objectFit: 'cover', borderRadius: 10, background: T.surfaceSunken,
                        cursor: mayUpload ? 'pointer' : 'zoom-in', opacity: m.uploadStatus === 'fjernet' ? .45 : 1 }} />
                  ) : (
                    <div onClick={() => { if (mayUpload) setMediaDetalje({ id: m.id, subjektType, subjektId }); }}
                      style={{ width: 96, height: 96, borderRadius: 10, background: T.surfaceSunken,
                        cursor: mayUpload ? 'pointer' : 'default', opacity: m.uploadStatus === 'fjernet' ? .45 : 1,
                        display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', color: T.inkMuted }}>
                      <span style={{ fontSize: 28 }}>▤</span><span style={{ fontSize: 10 }}>{mediaSlagsLabel(m.slags) || 'Dokument'}</span>
                    </div>
                  )}
                  <div style={{ fontFamily: T.mono, fontSize: 9, color: T.inkMuted, marginTop: 3, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                    {mediaSlagsLabel(m.slags)}{m.uploadStatus !== 'klar' ? ` · ${m.uploadStatus}` : ''}{m.maaPubliceres ? '' : ' · ej publiceret'}
                  </div>
                  {mayUpload ? (
                    <div style={{ display: 'flex', gap: 8, marginTop: 3 }}>
                      {m.uploadStatus === 'fjernet' ? (
                        <span onClick={() => run({ art: 'genopretMedia', subjektType, subjektId, mediaId: m.id }, 'Genopret billede')}
                          style={{ fontFamily: T.mono, fontSize: 10, color: T.success, cursor: 'pointer' }}>Genopret</span>
                      ) : <>
                        <button type="button" disabled={!m.relationId} aria-label={`Fjern billedet ${medieTitel(m)}`}
                          onClick={() => m.relationId && spoergFjernBillede(m, m.relationId, { subjektType, subjektId })}
                          style={{ background: 'none', border: 0, padding: 0, fontFamily: T.mono, fontSize: 10, color: T.inkMuted, cursor: m.relationId ? 'pointer' : 'default' }}>Fjern</button>
                      </>}
                    </div>
                  ) : null}
                </div>;
              })}
            </div>
          ) : (
            <div style={{ fontSize: 13, color: T.inkMuted, marginBottom: 10 }}>Intet materiale endnu.</div>
          )}

          {mayUpload ? (
            renderBilledUpload({ subjektType, subjektId, uploadTarget })
          ) : (
            // Upload kan ikke degradere til red_suggest (forslags-laget ejer ingen fil-bytes at
            // pege på) — modsat tekst-redigering vises knappen derfor slet ikke for ikke-redaktion.
            <div style={{ fontSize: 12.5, color: T.inkMuted }}>Kun redaktion kan tilføje materiale.</div>
          )}
        </div>
        {mediaLightbox != null && (
          <Lightbox items={mediaMedLightbox} index={mediaLightbox} onClose={() => setMediaLightbox(null)} onNavigate={setMediaLightbox} />
        )}
      </>
    );
  }


  function renderMediaDetalje() {
    if (!mediaDetalje || role !== 'redaktion') return null;
    const m = entity === 'media'
      ? mediaBibliotek.find((x) => x.id === mediaDetalje.id)
      : media.find((x) => x.id === mediaDetalje.id);
    if (!m) return null;
    const base = entity === 'media' ? mediaBibliotek : media;
    const lightboxItems = withUrl(base.filter((x) => x.uploadStatus === 'klar' && x.mimeType?.startsWith('image/') === true && !!x.thumbUrl));
    const relationId = 'relationId' in m ? m.relationId : undefined;
    // Kun bibliotekets tværgående filside ejer flet-flowet. Kandidatfunktionen tillader en
    // `fjernet` kopi, så et afbrudt flow stadig kan fortsættes fra papirkurven.
    const fletKandidater = entity === 'media' ? findMediaMergeCandidates(m, mediaBibliotek) : [];
    const erstatFil = async (file: File) => {
      try {
        const built = await buildVariants(file);
        if (m.sha256 != null && built.sha256 === m.sha256) {
          visFejl('Erstat stoppet', 'Filen er identisk med den nuværende — ingen ændring.');
          return;
        }
        const existing = await fetchExistingMediaBySha(built.sha256);
        if (existing && existing.id !== m.id) {
          visFejl('Erstat stoppet', "Brug 'Tilknyt eksisterende' i stedet for at erstatte.", [`Billedet findes allerede som medie ${existing.id}.`]);
          return;
        }
        await run({
          art: 'erstatMediaFil', subjektType: mediaDetalje.subjektType, subjektId: mediaDetalje.subjektId,
          mediaId: m.id, payload: {
            file: built.large.file, storagePath: built.large.storagePath, mimeType: built.large.mimeType,
            byteSize: built.large.byteSize, bredde: built.large.bredde, hoejde: built.large.hoejde,
            sha256: built.sha256, originalFilnavn: file.name,
            varianter: [built.thumb, built.medium],
          },
        }, 'Erstat fil');
      } catch (e) {
        visFejl(skriveFejlTitel(e, 'Erstat fil fejlede'), oversaetFejl(String((e as Error)?.message ?? e)));
      }
    };
    const udrens = async () => {
      begyndSkrivning();
      try {
        const res = await executeUdrens({ mediaId: m.id, dryRun, role, erAktuel: () => erAktuelRef.current() }, {
          submit: (change, options) => submitChange(change, options),
          removeObjects: async (bucket, stier) => supabase.storage.from(bucket).remove(stier),
        });
        // I6: en advarsel om filer, der ikke kunne ryddes op, står i selve kvitteringen, ikke under »Teknisk«.
        visKvittering(res.kind === 'dry-run' ? 'oevelse' : 'gemt',
          `Billedet er slettet permanent${res.storageAdvarsel ? `. ${res.storageAdvarsel}` : ''}`, 'slette billedet permanent', '');
        if (res.kind === 'completed') { bekraeftetVaekRef.current = m.id; setMediaDetalje(null); refreshMediaBibliotek(); }
      } catch (e) {
        visFejl(skriveFejlTitel(e, 'Udrensning fejlede'), oversaetFejl(String((e as Error)?.message ?? e)));
      }
    };
    const fletMedia = async (originalId: string, confirmedMentions: MediaAnvendelse['mentions']) => {
      begyndSkrivning();
      const noegle = nyHandling(); // fletningens trin er én handling
      const result = await executeMediaMerge({
        copyId: m.id, originalId, dryRun,
        confirmedMentionFingerprint: mediaMentionFingerprint(confirmedMentions),
      }, {
        loadState: async () => {
          const current = await fetchMediaBibliotek();
          const copy = current.find((item) => item.id === m.id);
          const original = current.find((item) => item.id === originalId);
          if (!copy) throw new Error(`Kopien #${m.id} findes ikke længere i mediebiblioteket`);
          if (!original || !findMediaMergeCandidates(copy, current).some((item) => item.id === originalId)) {
            throw new Error('Den valgte original er ikke længere en klar dublet-kandidat. Genåbn filsiden og vælg igen');
          }
          const [copyAnvendelse, originalAnvendelse] = await Promise.all([
            fetchMediaAnvendelse(copy.id), fetchMediaAnvendelse(original.id),
          ]);
          return { copyStatus: copy.uploadStatus, copyAnvendelse, originalAnvendelse };
        },
        loadRelationEvidence: fetchMediaMergeRelationEvidence,
        execute: async (change) => {
          // Hvert eksisterende RPC-kald sendes separat: hvert trin ejer dermed sit eget change_set.
          const response = await taalTabtSvar(submitChange(change, { dryRun: false, role, noegle }));
          if (response && !response.direkte) throw new Error('Flet kræver redaktør-rettigheder');
        },
      }).catch(async (error) => {
        // En write-fejl kan komme efter et eller flere gennemførte trin. Vis derfor straks den
        // autoritative papirkurv/relationstilstand, men bevar den oprindelige fejl til dialogen.
        try {
          const [current, currentAnvendelse] = await Promise.all([
            fetchMediaBibliotek(), fetchMediaAnvendelse(m.id),
          ]);
          setMediaBibliotek(current); setMediaAnvendelse(currentAnvendelse); setMediaAnvendelseFejl('');
        } catch (refreshError) {
          setLoadErr(`Fletningen stoppede, og visningen kunne ikke opdateres: ${oversaetFejl(String((refreshError as Error)?.message ?? refreshError))}`);
        }
        throw error;
      });
      if (result.kind === 'mentions-changed') {
        // Ingen writes er kørt. Opdatér varslet og kræv et nyt, eksplicit klik i overlayet.
        setMediaAnvendelse(result.state.copyAnvendelse); setMediaAnvendelseFejl('');
        return { kind: 'mentions-changed' as const, mentions: result.state.copyAnvendelse.mentions };
      }
      const preview = result.plan.steps.map((step) => step.description);
      const tekniskeLinjer = result.plan.steps.map((step) => `${step.description}: ${describeCall(planCall(step.change, role)).split('\n')[0]}`);
      visKvittering(result.kind === 'dry-run' ? 'oevelse' : 'gemt', 'Kopien er lagt sammen med originalen. Den ligger i papirkurven.',
        'lægge kopien sammen med originalen',
        result.plan.steps.map((step) => `${step.description}\n${describeCall(planCall(step.change, role))}`).join('\n\n'),
        { post: { entity: 'media', id: m.id } }); // flere trin: intet opslag
      if (result.kind === 'completed') {
        // En refresh-fejl må ikke omskrive en allerede fuldført fletning til en falsk skrivefejl.
        try {
          const [current, currentAnvendelse] = await Promise.all([
            fetchMediaBibliotek(), fetchMediaAnvendelse(m.id),
          ]);
          setMediaBibliotek(current); setMediaAnvendelse(currentAnvendelse); setMediaAnvendelseFejl('');
        } catch (error) {
          setLoadErr(`Fletningen er gennemført, men visningen kunne ikke opdateres: ${oversaetFejl(String((error as Error)?.message ?? error))}`);
        }
      }
      return { kind: result.kind, lines: preview, teknisk: tekniskeLinjer };
    };
    const vinduetsFelter = `billede:${m.id}`;
    const gemt = async (svar: ReturnType<typeof run>) => { const res = await svar; return !!res && !res.dryRun; };
    return <>
      <MediaDetaljeOverlay key={m.id}
        spoerg={spoerg}
        media={m}
        historik={historikAfsnit('media', m.id)}
        anvendelse={mediaAnvendelse}
        anvendelseFejl={mediaAnvendelseFejl}
        fletKandidater={fletKandidater}
        fakta={mediaFakta}
        onClose={() => {
          const luk = () => { setMediaDetalje(null); setMediaLightbox(null); };
          if (entity !== 'media') { forladSikkert(luk, vinduetsFelter); return; } // vinduet ligger oven på emnet, som ikke forlades
          forladSikkert(() => { luk(); setRecordId(null); navigate(skrivAdresse({ ...adresse, entity: 'media', recordId: null })); });
        }}
        onPreview={() => {
          const i = lightboxItems.findIndex((x) => x.id === m.id);
          if (i >= 0) setMediaLightbox(i);
        }}
        onGemMetadata={(payload) => gemt(run({ art: 'opdaterMedia', subjektType: mediaDetalje.subjektType,
          subjektId: mediaDetalje.subjektId, mediaId: m.id, payload }, 'Opdater medie'))}
        onGemRettigheder={(payload) => gemt(run({ art: 'mediaRettigheder', subjektType: mediaDetalje.subjektType,
          subjektId: mediaDetalje.subjektId, mediaId: m.id, payload }, 'Gem rettigheder'))}
        onGemFakta={async (changes, kildeFritekst) => {
          // Sekventielt awaited (MM-08): parallelle run()-kald ville give delvise opdateringer +
          // race om den fælles kvittering. Ét gemt fakta ad gangen, i rækkefølge.
          // run() sluger fejl internt og returnerer undefined (viser den i fejlvinduet) — uden break
          // her ville et fejlet felt midt i loopet blive tavst overskrevet af et SENERE felts
          // succes-visning, og brugeren ville tro alle felter blev gemt.
          const gemte: string[] = [];
          const noegle = changes.length > 1 ? nyHandling() : undefined; // felterne er én handling
          for (const ch of changes) {
            const res = await run({ art: 'mediaFakta', subjektType: mediaDetalje.subjektType,
              subjektId: mediaDetalje.subjektId, mediaId: m.id,
              payload: { ...ch, kildeFritekst: kildeFritekst || null } }, `Gem ${ch.faktatype}`, { noegle, samlet: noegle !== undefined });
            if (!res) break;
            if (!res.dryRun) gemte.push(ch.faktatype);
          }
          // Er noget gemt, hentes felterne igen; vinduet opdaterer kun dem, der ikke er ændret (#552). Svaret fortæller det, hvilke
          // felter der er gemt, så et nyt Gem efter en fejl kun sender resten.
          if (gemte.length) await refetchMediaFakta();
          return gemte;
        }}
        onFjernFakta={(factId) => {
          // Feltet og værdien slås op i de viste fakta nu; udfoer rammer præcis dette fakta.
          const [faktatype, vist] = Object.entries(mediaFakta ?? {}).find(([, v]) => v?.factId === factId) ?? [];
          const subjekt = { subjektType: mediaDetalje.subjektType, subjektId: mediaDetalje.subjektId };
          const mediaId = m.id;
          spoerg({
            titel: 'Fjern oplysningen fra siden?',
            tekst: <>{bekraeftLinje('Oplysning', faktatype ? (MEDIA_FAKTA_ETIKET[faktatype] ?? faktatype) : 'billedoplysning')}
              {bekraeftLinje('Nuværende værdi', vist?.vaerdi || '—')}</>,
            knap: 'Fjern oplysningen', fortrydelse: kanFortrydesTekst('red_tilbagetraek_fakta'), farlig: true,
            udfoer: async () => {
              // mediaId fortæller kvitteringen, at det er en billedoplysning (subjektType er personen, når vinduet er åbnet derfra).
              // Det indgår ikke i RPC-kaldet.
              const res = await run({ art: 'tilbagetraekFakta', ...subjekt, mediaId, factId }, 'Fjern medie-fakt');
              // tilbagetraekFakta er en generisk art (ikke i MEDIA_ARTER) → run() genhenter den ikke selv.
              if (res && !res.dryRun) await refetchMediaFakta();
            },
          });
        }}
        onFjern={() => {
          // Uden tilknytningen er billedet væk herfra, og vinduet lukker: ugemte felter nævnes i bekræftelsen.
          if (relationId) spoergFjernBillede(m, relationId, { subjektType: mediaDetalje.subjektType, subjektId: mediaDetalje.subjektId }, undefined, ugemteLinjer(vinduetsFelter));
        }}
        onFjernTilknytning={(id) => {
          const sted = mediaAnvendelse?.afbildet.find((a) => a.relationId === id)?.navn;
          spoergFjernBillede(m, id, { subjektType: 'media', subjektId: m.id }, sted, id === relationId ? ugemteLinjer(vinduetsFelter) : []);
        }}
        onTilknyt={() => setMediaTilknytPicker({ mediaId: m.id, maalType: 'person' })}
        onFlet={entity === 'media' && fletKandidater.length > 0 ? fletMedia : undefined}
        onErstatFil={erstatFil}
        onUdrens={udrens}
        udrensPreview={udrensPreview}
        onSaetPortraet={(personId, mediaId) => run({ art: 'saetPortraet', subjektType: 'person', subjektId: personId,
          personId, mediaId: mediaId ?? undefined }, mediaId ? 'Sæt portræt' : 'Fjern portræt-valg')}
        onSaetVaabenmaerke={role === 'redaktion' ? async (vaabenId, mediaId) => {
          await run({ art: 'saetVaabenmaerke', subjektType: 'coat_of_arms', subjektId: vaabenId,
            vaabenId, mediaId }, mediaId ? 'Sæt som mærke' : 'Fjern mærke-valg');
        } : undefined}
        onSlet={() => run({ art: 'fjernMedia', subjektType: mediaDetalje.subjektType,
          subjektId: mediaDetalje.subjektId, mediaId: m.id }, 'Slet billede')}
        onGenopret={() => run({ art: 'genopretMedia', subjektType: mediaDetalje.subjektType,
          subjektId: mediaDetalje.subjektId, mediaId: m.id }, 'Genopret billede')}
      />
      {entity === 'media' && mediaLightbox != null ? <Lightbox items={lightboxItems} index={mediaLightbox} onClose={() => setMediaLightbox(null)} onNavigate={setMediaLightbox} /> : null}
    </>;
  }

  // #558: ekstra-felterne. Et felt vises, når personen har det, eller når redaktøren er ved at tilføje det (så
  // formularen har et kort at stå i). For MANGE_FELT (dekoration) kan der tilføjes endnu en ved siden af de eksisterende.
  function renderEkstraFelter(pid: string, evidence: PersonEvidence) {
    const tom = (felt: string) => ({ felt, faktatype: felt, factId: -1, konklusionAssertionId: null, oplysninger: [], uenig: false, stedId: null, stedNavn: null } as FeltEvidens);
    const tilfoejer = (felt: string) => addingNyFelt?.pid === pid && addingNyFelt.felt === felt;
    // Et eget slægtsnavn tilføjes kun i den samlede visning: her vides det ikke, om personen er født i slægten.
    const mangler = EKSTRA_FELT_DEFS.filter(([felt]) => !felt.startsWith('slaegtsnavn') && !(evidence.felter[felt]?.length) && !tilfoejer(felt));
    const start = (felt: string, label: string) => {
      aabnNyOplysning(pid, felt);
      setExpanded((s) => ({ ...s, [pid + ':-1:' + label]: true }));
    };
    return (
      <>
        {EKSTRA_FELT_DEFS.flatMap(([felt, label]) => {
          const findes = evidence.felter[felt] ?? [];
          const kort = findes.map((f) => renderFactCard(pid, label, f));
          if (tilfoejer(felt) && (findes.length === 0 || MANGE_FELT.has(felt))) kort.push(renderFactCard(pid, label, tom(felt)));
          return kort;
        })}
        <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 6, margin: '4px 2px 0' }}>
          {(mangler.length > 0 || EKSTRA_FELT_DEFS.some(([felt]) => MANGE_FELT.has(felt))) && (
            <span style={{ fontSize: 12.5, color: T.inkMuted }}>+ Tilføj anden oplysning:</span>
          )}
          {mangler.map(([felt, label]) => (
            <button key={felt} type="button" onClick={() => start(felt, label)}
              style={{ border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, borderRadius: 6, padding: '3px 8px', fontSize: 12.5, color: T.bordeaux, cursor: 'pointer' }}>{label}</button>
          ))}
          {EKSTRA_FELT_DEFS.filter(([felt]) => MANGE_FELT.has(felt) && (evidence.felter[felt]?.length ?? 0) > 0 && !tilfoejer(felt)).map(([felt, label]) => (
            <button key={'ny:' + felt} type="button" onClick={() => start(felt, label)}
              style={{ border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, borderRadius: 6, padding: '3px 8px', fontSize: 12.5, color: T.bordeaux, cursor: 'pointer' }}>Endnu en {label.toLowerCase()}</button>
          ))}
        </div>
      </>
    );
  }

  // Ukendte slags oplysninger (fx en ny slags fra en import): vises som læse-kort med alle påstande og kilder, så de
  // ikke forsvinder, som de fem slags gjorde før #558. De kan ikke redigeres her, før de får et rigtigt felt.
  function renderUkendteFelter(ukendte: FeltEvidens[]) {
    return (
      <div role="group" aria-label="Andre oplysninger" style={{ marginTop: 12 }}>
        <div style={{ fontFamily: T.mono, fontSize: 10.5, textTransform: 'uppercase', color: T.inkMuted, margin: '0 2px 6px' }}>Andre oplysninger · kan endnu ikke rettes her</div>
        {ukendte.map((f) => (
          <div key={f.factId} style={{ background: T.surfaceGround, border: `1px dashed ${T.lineStrong}`, borderRadius: 12, marginBottom: 9, padding: '10px 15px' }}>
            <div style={{ fontFamily: T.mono, fontSize: 10.5, color: T.inkMuted, marginBottom: 4 }}>{f.faktatype}</div>
            {f.oplysninger.map((o) => (
              <div key={o.assertionId} style={{ display: 'flex', gap: 8, alignItems: 'baseline', fontSize: 14, padding: '2px 0' }}>
                <span style={{ width: 8, height: 8, borderRadius: '50%', flex: 'none', background: o.erKonklusion ? T.success : '#bcae93' }} title={o.erKonklusion ? 'Konklusion' : 'Påstand'} />
                <span style={{ fontFamily: T.serif, fontSize: 16 }}>{[o.vaerdiTekst, o.dateRaw].filter(Boolean).join(' · ') || o.vaerdi || '—'}</span>
                <span style={{ fontSize: 12, color: T.inkMuted }}>{o.kilder.map((k) => k.sourceUdgave || k.sourceTitel || k.citatTekst).filter(Boolean).join(' · ') || 'Kilde ikke registreret'}</span>
              </div>
            ))}
          </div>
        ))}
      </div>
    );
  }

  // #558: tekst-dato-felter viser datoen ved siden af teksten (fx ordenens navn · tildelingsår).
  // Funktionsdeklarationer (ikke const): de står efter komponentens return og skal være hoistede.
  function visVaerdi(felt: string, o: Oplysning | undefined) {
    return !o ? '' : (TEKST_DATO_FELT.has(felt) && o.dateRaw && o.vaerdiTekst ? `${o.vaerdi} · ${o.dateRaw}` : o.vaerdi);
  }
  function datoFelt(key: string, felt: string, fallback = '', skilt = false) {
    return harEgetDatofelt(felt, skilt) ? (
      <input value={sc(key, fallback)} onChange={(e) => setSc(key, e.target.value)}
        placeholder={TEKST_DATO_FELT.has(felt) ? 'Dato, som kilden skriver den (fx 1801 (3. maj)) — valgfri' : 'Dato, som kilden skriver den (fx 1801 (3. maj))'}
        aria-label="Dato" style={{ ...inp, marginTop: 7 }} />
    ) : null;
  }
  function datoPayload(key: string, felt: string, fallback = '', skilt = false) {
    return bygDatoPayload(felt, skilt, sc(key, fallback));
  }
  function datoHint(vKey: string, dKey: string, felt: string, opt: { vFallback?: string; dFallback?: string; skilt?: boolean; gammel?: Oplysning } = {}) {
    const g = opt.gammel;
    return <DatoHint felt={felt} vaerdi={sc(vKey, opt.vFallback ?? '')} dato={sc(dKey, opt.dFallback ?? '')} skilt={!!opt.skilt}
      gammel={g && { dateRaw: g.dateRaw, min: g.dato?.min, max: g.dato?.max }} />;
  }

  // »Annullér« er låst under gemmet: ellers ser oplysningen kasseret ud, selv om den bliver gemt, og svaret rammer formularen,
  // hvis den er åbnet igen imens.
  function annullerKnap(gemmer: boolean, luk: () => void) {
    return <div onClick={gemmer ? undefined : luk} aria-disabled={gemmer} style={{ ...btnGhost, opacity: gemmer ? 0.45 : 1, cursor: gemmer ? 'not-allowed' : 'pointer' }}>Annullér</div>;
  }

  // Kan læserne ikke se personen, eller vides det ikke, ser de heller ikke oplysningerne. Knapperne »Privat« og »Levende« slår igennem
  // med det samme (persons); resten følger personens egen indlæsning (evidence).
  function skjultForLaesere(pid: string): boolean {
    const p = persons.find((x) => x.id === pid);
    return !p || p.levende || p.privat || evidence?.kanSes !== true;
  }

  function renderFactCard(pid: string, label: string, f: FeltEvidens) {
    const konk = konklusionAf(f);
    const ek = pid + ':' + f.factId + ':' + label;
    const open = !!expanded[ek];
    const addKey = 'add:' + f.factId;
    const skjult = skjultForLaesere(pid);
    const faktatype = FELT_FAKTATYPE[f.felt] ?? f.faktatype; // et felt uden faktum har kun feltets nøgle
    const nyKey = 'ny:' + pid + ':' + f.felt;
    // Kun redaktionen binder kilder (KildeFelt); medlemmer sender fritekst-forslag, som ikke spærres af kildeValgKlar.
    const binder = role === 'redaktion';
    const addKlar = (!binder || kildeValgKlar(kv(addKey), sources)) && !gemmerKilde[addKey];
    const nyKlar = (!binder || kildeValgKlar(kv(nyKey), sources)) && !gemmerKilde[nyKey];
    return (
      <div key={ek} style={{ background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, marginBottom: 9, overflow: 'hidden' }}>
        <div onClick={() => setExpanded((s) => ({ ...s, [ek]: !s[ek] }))} style={{ display: 'flex', alignItems: 'center', gap: 13, padding: '12px 15px', cursor: 'pointer' }}>
          <span style={{ flex: 'none', width: 78, fontFamily: T.mono, fontSize: 10.5, textTransform: 'uppercase', color: T.inkMuted }}>{label}</span>
          <div style={{ flex: 1, minWidth: 0 }}>
            <div style={{ fontFamily: T.serif, fontSize: 19, fontWeight: 600, lineHeight: 1.1 }}>{visVaerdi(f.felt, konk) || '—'}</div>
            <div style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted, marginTop: 2, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>⮡ {konk ? kildeAf(konk) : 'ingen oplysninger'}</div>
          </div>
          {f.uenig && <span style={{ fontFamily: T.mono, fontSize: 9, textTransform: 'uppercase', color: T.danger, background: T.dangerTint, borderRadius: 5, padding: '3px 7px' }}>uenige kilder</span>}
          <span style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted, background: T.surfaceSunken, borderRadius: 5, padding: '3px 7px' }}>{f.oplysninger.length} {f.oplysninger.length === 1 ? 'oplysning' : 'oplysninger'}</span>
          <span style={{ color: '#bcae93', fontSize: 12 }}>{open ? '▾' : '▸'}</span>
        </div>
        {open && (
          <div style={{ padding: '2px 15px 14px' }}>
            {f.oplysninger.map((o) => renderOplysning(pid, f, o))}
            {role === 'redaktion' && f.factId > 0 && FAKTATYPER_MED_STED.has(f.faktatype) && (
              <div style={{ display: 'flex', alignItems: 'center', gap: 10, margin: '2px 2px 8px', fontSize: 13, color: T.inkMuted }}>
                <span>{f.stedId != null ? `Sted: ${f.stedNavn ?? `#${f.stedId}`}` : 'Sted: intet'}</span>
                <button type="button" onClick={() => setSkiftSted({ pid, factId: f.factId, stedId: f.stedId ?? null, stedNavn: f.stedNavn ?? null, label })}
                  style={{ fontSize: 12, fontWeight: 600, color: T.bordeaux, background: 'none', border: `1px solid ${T.line}`, borderRadius: 7, padding: '3px 9px', cursor: 'pointer' }}>Skift sted</button>
              </div>
            )}
            {f.factId > 0 && (addingFact === f.factId ? (
              <div role="group" aria-label="Ny oplysning" style={{ background: T.surfaceRaised, border: '1px solid rgba(34,31,26,.16)', borderRadius: 10, padding: 12, marginTop: 3 }}>
                <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.1em', textTransform: 'uppercase', color: T.bordeaux, marginBottom: 8 }}>Ny oplysning</div>
                <fieldset disabled={!!gemmerKilde[addKey]} style={FELTGRUPPE}>
                <input value={sc('add:' + f.factId + ':v')} onChange={(e) => setSc('add:' + f.factId + ':v', e.target.value)} placeholder="Værdi" style={inp} />
                {datoFelt('add:' + f.factId + ':d', f.felt)}
                {datoHint('add:' + f.factId + ':v', 'add:' + f.factId + ':d', f.felt)}
                {binder
                  ? <KildeFelt personkilde={{ faktatype, skjult }} sources={sources} kildelisteFejl={kildelisteFejl} ugemtNoegle={tilfoejNoegle(addingFact ?? 0)} vaerdi={kv(addKey)} onChange={(v) => setKv(addKey, v)} fejl={kildeFejl[addKey] || null} dryRun={dryRun} />
                  : <FritekstKilde faktatype={faktatype} skjult={skjult} vaerdi={kv(addKey)} onChange={(v) => setKv(addKey, v)} placeholder="Kildeangivelse — kilde, side/linje/nr" style={{ ...inp, marginTop: 7 }} />}
                </fieldset>
                <div style={{ display: 'flex', gap: 8, marginTop: 9 }}>
                  <div onClick={() => {
                    if (!addKlar) return;
                    void gemOplysning(addKey, { art: 'tilfoejOplysning', subjektType: 'person', subjektId: pid, factId: String(f.factId), felt: f.felt, vaerdi: sc('add:' + f.factId + ':v'), ...kildeTilAendring(kv(addKey)), ...datoPayload('add:' + f.factId + ':d', f.felt) },
                      'Tilføj oplysning', () => { setAddingFact((cur) => (cur === f.factId ? null : cur)); meldGemt(tilfoejNoegle(f.factId)); });
                  }} aria-disabled={!addKlar} style={{ ...btnGreen, opacity: addKlar ? 1 : 0.45, cursor: addKlar ? 'pointer' : 'not-allowed' }}>Registrér oplysning</div>
                  {annullerKnap(!!gemmerKilde[addKey], () => setAddingFact(null))}
                </div>
              </div>
            ) : (
              <div onClick={() => aabnTilfoej(f)} style={{ fontSize: 13, fontWeight: 600, color: T.bordeaux, cursor: 'pointer', padding: '4px 2px' }}>+ Tilføj oplysning</div>
            ))}
            {/* Feltet har INTET fact endnu (factId er -1-placeholderen) — "+ Tilføj oplysning"
                ovenfor kræver en eksisterende factId, så her opretter vi det allerførste fact. */}
            {f.factId <= 0 && (addingNyFelt?.pid === pid && addingNyFelt?.felt === f.felt ? (
              <div role="group" aria-label="Ny oplysning" style={{ background: T.surfaceRaised, border: '1px solid rgba(34,31,26,.16)', borderRadius: 10, padding: 12, marginTop: 3 }}>
                <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.1em', textTransform: 'uppercase', color: T.bordeaux, marginBottom: 8 }}>Ny oplysning</div>
                <fieldset disabled={!!gemmerKilde[nyKey]} style={FELTGRUPPE}>
                <input value={sc('ny:' + pid + ':' + f.felt + ':v')} onChange={(e) => setSc('ny:' + pid + ':' + f.felt + ':v', e.target.value)} placeholder="Værdi" style={inp} />
                {datoFelt('ny:' + pid + ':' + f.felt + ':d', f.felt)}
                {datoHint('ny:' + pid + ':' + f.felt + ':v', 'ny:' + pid + ':' + f.felt + ':d', f.felt)}
                {binder
                  ? <KildeFelt personkilde={{ faktatype, skjult }} sources={sources} kildelisteFejl={kildelisteFejl} ugemtNoegle={nyOplysningNoegle(addingNyFelt?.pid ?? '', addingNyFelt?.felt ?? '')} vaerdi={kv(nyKey)} onChange={(v) => setKv(nyKey, v)} fejl={kildeFejl[nyKey] || null} dryRun={dryRun} />
                  : <FritekstKilde faktatype={faktatype} skjult={skjult} vaerdi={kv(nyKey)} onChange={(v) => setKv(nyKey, v)} placeholder="Kildeangivelse — kilde, side/linje/nr" style={{ ...inp, marginTop: 7 }} />}
                </fieldset>
                <div style={{ display: 'flex', gap: 8, marginTop: 9 }}>
                  {/* MANGE_FELT (dekoration): altid et nyt faktum (red_opret_fakta) — red_upsert_fakta ville overskrive den viste orden. */}
                  <div onClick={() => {
                    if (!nyKlar) return;
                    void gemOplysning(nyKey, { art: MANGE_FELT.has(f.felt) ? 'opretFakta' : 'fakta', subjektType: 'person', subjektId: pid, felt: f.felt, vaerdi: sc('ny:' + pid + ':' + f.felt + ':v'), ...kildeTilAendring(kv(nyKey)), ...datoPayload('ny:' + pid + ':' + f.felt + ':d', f.felt) },
                      'Opret fakta', () => { setAddingNyFelt((cur) => (cur?.pid === pid && cur.felt === f.felt ? null : cur)); meldGemt(nyOplysningNoegle(pid, f.felt)); });
                  }} aria-disabled={!nyKlar} style={{ ...btnGreen, opacity: nyKlar ? 1 : 0.45, cursor: nyKlar ? 'pointer' : 'not-allowed' }}>Registrér oplysning</div>
                  {annullerKnap(!!gemmerKilde[nyKey], () => setAddingNyFelt(null))}
                </div>
              </div>
            ) : (
              <div onClick={() => aabnNyOplysning(pid, f.felt)} style={{ fontSize: 13, fontWeight: 600, color: T.bordeaux, cursor: 'pointer', padding: '4px 2px' }}>+ Tilføj oplysning</div>
            ))}
          </div>
        )}
      </div>
    );
  }

  function renderOplysning(pid: string, f: FeltEvidens, o: Oplysning) {
    const editing = editingAssert === o.assertionId;
    const laesefejl = laesefejlAssert === o.assertionId;
    const lfKey = 'ocr:' + o.assertionId;
    const lfVaerdi = sc(lfKey + ':v', laesefejlStartvaerdi(f, o));
    const lfBekraeft = sc(lfKey + ':ok') === '1';
    const lfDato = DATE_FELT.has(f.felt) && lfVaerdi.trim() !== '' ? normaliserOcrDato(lfVaerdi.trim()) : null;
    const lfGemmer = !!gemmerKilde[lfKey];
    const lfKald = laesefejl ? byggOcrPaastand(f, o, lfVaerdi, lfBekraeft) : null;
    const edKey = 'ed:' + o.assertionId;
    const binder = role === 'redaktion'; // kun redaktionen binder kilder; medlemmer sender fritekst-forslag
    const edKlar = (!binder || kildeValgKlar(kv(edKey), sources)) && !gemmerKilde[edKey];
    return (
      <div key={o.assertionId} style={{ display: 'flex', alignItems: 'flex-start', gap: 11, background: o.erKonklusion ? T.successTint : T.surfaceRaised, border: `1px solid ${o.erKonklusion ? 'rgba(31,91,58,.32)' : T.line}`, borderRadius: 10, padding: '10px 12px', marginBottom: 7 }}>
        <span style={{ width: 11, height: 11, borderRadius: '50%', background: o.erKonklusion ? T.success : '#bcae93', marginTop: 4 }} />
        {laesefejl ? (
          <div style={{ flex: 1, minWidth: 0 }}>
            <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.1em', textTransform: 'uppercase', color: T.bordeaux, marginBottom: 5 }}>Ret læsefejl</div>
            <div style={{ fontSize: 12.5, color: T.inkMuted, marginBottom: 7 }}>Retter bogens tekst, som den står trykt — ingen ny påstand. Originalen gemmes i påstandens historik.</div>
            <fieldset disabled={lfGemmer} style={FELTGRUPPE}>
            <input value={lfVaerdi} onChange={(e) => { setSc(lfKey + ':v', e.target.value); setSc(lfKey + ':ok', ''); }} placeholder="Teksten som den står i bogen" style={inp} />
            {lfDato && (lfDato.understood
              ? <div style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 6 }}>Forstået som {datoForstaaet(lfDato.min, lfDato.max)}</div>
              : <div style={{ fontSize: 12.5, color: T.danger, marginTop: 6 }}>
                  Kan ikke fortolkes som dato.{' '}
                  <label style={{ color: T.inkMuted, cursor: 'pointer' }}>
                    <input type="checkbox" checked={lfBekraeft} onChange={(e) => setSc(lfKey + ':ok', e.target.checked ? '1' : '')} style={{ marginRight: 5 }} />
                    Gem alligevel uden fortolket dato
                  </label>
                </div>)}
            </fieldset>
            {kildeFejl[lfKey] && <div style={{ fontSize: 12.5, color: T.danger, marginTop: 6 }}>{kildeFejl[lfKey]}</div>}
            <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginTop: 9 }}>
              <div onClick={() => {
                if (!lfKald || lfGemmer) return;
                // Formen lukkes først, når kaldet er lykkedes, og kun hvis det er den, der er åben (påstanden hører til én person).
                void gemOplysning(lfKey, { art: 'retLaesefejl', subjektType: 'person', subjektId: pid, felt: f.felt, assertionId: String(lfKald.p_assertion_id),
                  payload: { forventet: lfKald.p_forventet, ny: lfKald.p_ny } }, 'Ret læsefejl',
                  () => { setLaesefejlAssert((cur) => (cur === o.assertionId ? null : cur)); meldGemt(laesefejlNoegle(o.assertionId)); });
              }} aria-disabled={!lfKald || lfGemmer} style={{ ...btnGreen, opacity: lfKald && !lfGemmer ? 1 : 0.45, cursor: lfKald && !lfGemmer ? 'pointer' : 'not-allowed' }}>Gem rettelse</div>
              {annullerKnap(lfGemmer, () => setLaesefejlAssert(null))}
            </div>
          </div>
        ) : !editing ? (
          <>
            <div style={{ flex: 1, minWidth: 0 }}>
              <div style={{ display: 'flex', alignItems: 'baseline', gap: 8 }}>
                <span style={{ fontFamily: T.serif, fontSize: 17, fontWeight: 600 }}>{visVaerdi(f.felt, o) || '—'}</span>
                <span style={{ fontFamily: T.mono, fontSize: 9, textTransform: 'uppercase', color: o.erKonklusion ? T.success : T.inkMuted }}>{o.erKonklusion ? 'konklusion' : 'oplysning'}</span>
              </div>
              <div style={{ fontSize: 13, color: T.inkMuted, marginTop: 3 }}>§ {kildeAf(o)}</div>
            </div>
            <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 6 }}>
              {!o.erKonklusion && <div onClick={() => run({ art: 'setKonklusion', subjektType: 'person', subjektId: pid, assertionId: String(o.assertionId) }, 'Konklusion')} style={{ fontSize: 12, fontWeight: 600, color: T.success, border: '1px solid rgba(31,91,58,.4)', borderRadius: 7, padding: '6px 9px', cursor: 'pointer', whiteSpace: 'nowrap' }}>Gør til konklusion</div>}
              <div style={{ display: 'flex', gap: 4 }}>
                {role === 'redaktion' && kanRetteLaesefejl(f, o) && <span onClick={() => aabnLaesefejl(f, o)} title="Ret læsefejl" style={iconBtn}>Aa</span>}
                <span onClick={() => aabnRet(f.felt, o)} title="Redigér" style={iconBtn}>✎</span>
                {/* Kun redaktørens egne oplysninger (uforanderlig eksplicit false) kan slettes; importerede kildepåstande er uforanderlige (review trin B, 1d.1-02). Fail-closed: mangler feltet, vises knappen ikke. */}
                {o.uforanderlig === false && <button type="button" aria-label={`Slet oplysningen ${visVaerdi(f.felt, o) || '—'}`} title="Slet"
                  onClick={() => {
                    // Værdierne er dem, der står på skærmen nu; udfoer rammer præcis denne oplysning.
                    const vist = visVaerdi(f.felt, o) || '—';
                    const felt = feltEtiket(f.felt);
                    const kilde = kildeAf(o);
                    const assertionId = String(o.assertionId);
                    spoerg({
                      titel: 'Slet oplysningen?',
                      tekst: <>{bekraeftLinje('Felt', felt)}{bekraeftLinje('Værdi', vist)}{bekraeftLinje('Kilde', kilde)}</>,
                      knap: 'Slet oplysning', fortrydelse: kanFortrydesTekst('red_slet_oplysning'), farlig: true,
                      udfoer: () => run({ art: 'sletOplysning', subjektType: 'person', subjektId: pid, assertionId }, 'Slet oplysning'),
                    });
                  }}
                  style={{ ...iconBtn, background: 'transparent', padding: 0, fontFamily: 'inherit', border: '1px solid rgba(138,43,43,.3)', color: T.danger }}>🗑</button>}
              </div>
            </div>
          </>
        ) : (
          <div role="group" aria-label="Redigér oplysning" style={{ flex: 1, minWidth: 0 }}>
            <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.1em', textTransform: 'uppercase', color: T.bordeaux, marginBottom: 7 }}>Redigér oplysning</div>
            <fieldset disabled={!!gemmerKilde[edKey]} style={FELTGRUPPE}>
            <input value={sc('ed:' + o.assertionId + ':v', o.vaerdi)} onChange={(e) => setSc('ed:' + o.assertionId + ':v', e.target.value)} placeholder="Værdi" style={inp} />
            {datoFelt('ed:' + o.assertionId + ':d', f.felt, o.dateRaw ?? '', o.vaerdi !== (o.dateRaw ?? ''))}
            {datoHint('ed:' + o.assertionId + ':v', 'ed:' + o.assertionId + ':d', f.felt,
              { vFallback: o.vaerdi, dFallback: o.dateRaw ?? '', skilt: o.vaerdi !== (o.dateRaw ?? ''), gammel: o })}
            {binder
              ? <KildeFelt personkilde={{ faktatype: f.faktatype, skjult: skjultForLaesere(pid) }} sources={sources} kildelisteFejl={kildelisteFejl} ugemtNoegle={oplysningNoegle(editingAssert ?? 0)} vaerdi={kv(edKey)} onChange={(v) => setKv(edKey, v)} fejl={kildeFejl[edKey] || null}
                  advarsel={sideAdvarsel(o.kilder.find((k) => k.sourceId != null), kv(edKey))} dryRun={dryRun} />
              : <FritekstKilde faktatype={f.faktatype} skjult={skjultForLaesere(pid)} vaerdi={kv(edKey)} onChange={(v) => setKv(edKey, v)} placeholder="Kildeangivelse" style={{ ...inp, marginTop: 7 }} />}
            </fieldset>
            <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginTop: 9 }}>
              <div onClick={() => {
                if (!edKlar) return;
                void gemOplysning(edKey, { art: 'redigerOplysning', subjektType: 'person', subjektId: pid, assertionId: String(o.assertionId), felt: f.felt, vaerdi: sc('ed:' + o.assertionId + ':v', o.vaerdi), ...kildeTilAendring(kv(edKey)), ...datoPayload('ed:' + o.assertionId + ':d', f.felt, o.dateRaw ?? '', o.vaerdi !== (o.dateRaw ?? '')) },
                  'Redigér', () => { setEditingAssert((cur) => (cur === o.assertionId ? null : cur)); meldGemt(oplysningNoegle(o.assertionId)); });
              }} aria-disabled={!edKlar} style={{ ...btnGreen, opacity: edKlar ? 1 : 0.45, cursor: edKlar ? 'pointer' : 'not-allowed' }}>Gem ændring</div>
              {annullerKnap(!!gemmerKilde[edKey], () => setEditingAssert(null))}
            </div>
          </div>
        )}
      </div>
    );
  }

  // ---- Generisk editor (entiteter uden direkte RPC → red_suggest) ----
  // ---- Familie & relationer (2C-2b/2C-2a, web) ----
  function renderFamilieRelationer(pid: string) {
    const KONF = ['sikker', 'sandsynlig', 'formodet', 'omstridt'] as const;
    const hverv = (relationer ?? []).filter((r) => r.art === 'hverv');
    const godser = (relationer ?? []).filter((r) => r.art === 'gods');
    const subHeader = (label: string, onAdd: () => void, addLabel: string, mt = 0, titel?: string, visTilfoej = true) => (
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: 7, marginTop: mt }}>
        <span style={{ fontSize: 13, fontWeight: 600, color: T.inkMuted }}>{label}</span>
        {visTilfoej && <span onClick={onAdd} title={titel} style={{ fontSize: 12, fontWeight: 600, color: T.bordeaux, cursor: 'pointer' }}>{addLabel}</span>}
      </div>
    );
    const konfidensChips = (current: string | null, onChange: (k: string) => void) => (
      <div style={{ display: 'flex', gap: 3, flex: 'none' }}>
        {KONF.map((k) => (
          <span key={k} onClick={() => onChange(k)} title={k} style={{ fontFamily: T.mono, fontSize: 9, fontWeight: 600, padding: '3px 5px', borderRadius: 5, cursor: 'pointer', background: current === k ? T.bordeaux : T.surfaceSunken, color: current === k ? T.onBordeaux : T.inkMuted }}>{k.slice(0, 3)}</span>
        ))}
      </div>
    );
    // Spørg før et embede eller gods fjernes. Navn, rolle og periode er dem, rækken viser nu; udfoer rammer præcis denne relation.
    const spoergFjernRelation = (titel: string, knap: string, r: PersonRelation, subjektId: string, label: string, relationsart: Change['relationsart']) => {
      const relationId = String(r.relationId);
      spoerg({
        titel,
        tekst: <>{bekraeftLinje('Navn', r.navn)}{r.rolle ? bekraeftLinje('Rolle', r.rolle) : null}{r.periode ? bekraeftLinje('Periode', r.periode) : null}</>,
        knap, fortrydelse: kanFortrydesTekst('red_slet_relation'), farlig: true,
        udfoer: () => run({ art: 'sletRelation', subjektType: 'person', subjektId, relationId, relationsart }, label),
      });
    };
    // Redaktionens eget ejerforhold (oprindelse 'redaktion'): hele udsagnet trækkes tilbage i ét fortrydeligt sæt.
    const spoergTraekTilbage = (r: PersonRelation, subjektId: string) => {
      const relationId = String(r.relationId);
      spoerg({
        titel: 'Træk ejerforholdet tilbage?',
        tekst: <>{bekraeftLinje('Gods', r.navn)}{r.rolle ? bekraeftLinje('Rolle', r.rolle) : null}{r.periode ? bekraeftLinje('Periode', r.periode) : null}{r.kildeTekst ? bekraeftLinje('Kilde', r.kildeTekst) : null}</>,
        knap: 'Træk tilbage', fortrydelse: kanFortrydesTekst('red_slet_relation'), farlig: true,
        udfoer: () => run({ art: 'sletRelation', subjektType: 'person', subjektId, relationId, relationsart: 'ejerforhold' }, 'Træk ejerforholdet tilbage'),
      });
    };
    const godsRaekke = (r: PersonRelation) => {
      const meta = [r.rolle, r.periode].filter(Boolean).join(' · ');
      const fjern = () => spoergFjernRelation('Fjern godset?', 'Fjern godset', r, pid, 'Fjern gods', 'ejerforhold');
      let beskyttet = beskyttelse(r);
      if (r.oprindelse === 'redaktion') {
        beskyttet = {
          chip: ['Tilføjet af redaktionen', r.kildeTekst].filter(Boolean).join(' · '),
          handling: (
            <button type="button" onClick={() => spoergTraekTilbage(r, pid)} aria-label={`Træk tilbage ${r.navn}${meta ? ` · ${meta}` : ''}`}
              style={{ background: 'none', border: 0, padding: 0, marginTop: 3, fontFamily: 'inherit', fontSize: 12, fontWeight: 600, color: T.bordeaux, cursor: 'pointer' }}>Træk tilbage</button>
          ),
        };
      } else if (r.oprindelse === 'bog' && role === 'redaktion') {
        // Historikken er redaktionens. seHistorik spørger først, hvis noget er ugemt.
        beskyttet = {
          chip: BOGENS_UDSAGN.chip, tekst: `${BOGENS_UDSAGN.tekst} ${FEJLAGTIG_KOPI}`,
          handling: (
            <Link href={redaktionPath('estate', r.objektId)} onNavigate={() => seHistorik({ entity: 'estate', id: r.objektId })}
              style={{ display: 'inline-block', marginTop: 3, fontSize: 12, fontWeight: 600, color: T.bordeaux }}>Se historik på godset</Link>
          ),
        };
      }
      return linkRow(r.navn, meta, fjern, undefined, undefined, beskyttet);
    };
    // aabn (valgfri): gør navnet til et ægte link til den person (kun for person-rækker, ikke
    // hverv/godser). Sti og handler ligger i ÉT objekt, så et kaldested ikke kan give det ene
    // uden det andet og tavst miste sin klik-handler. Skifter recordId som browse-listen gør;
    // ugemte narrativ-edits kasseres stille — samme adfærd som person-listen (bevidst konsistent).
    // beskyttet (valgfri): chip og forklaring til en række, der ikke må fjernes (læst ud af bogen, eller kilden kunne ikke
    // kontrolleres). Er den sat, står chippen i stedet for krydset, og forklaringen er synlig tekst (ikke kun en title),
    // så den kan læses uden mus. Krydset er en ægte knap med navn (»Fjern <navn> · <rolle/periode>«), så det kan nås og
    // læses op med tastatur og skærmlæser, og to rækker med samme navn kan skelnes.
    const linkRow = (navn: string, meta: string, onRemove: () => void, extra?: React.ReactNode, aabn?: { href: string; onNavigate: () => void }, beskyttet?: Beskyttet) => (
      <div style={{ display: 'flex', alignItems: 'center', gap: 10, background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: 10, padding: '8px 11px', marginBottom: 6 }}>
        <div style={{ flex: 1, minWidth: 0 }}>
          {aabn ? (
            <Link href={aabn.href} onNavigate={aabn.onNavigate} title="Åbn person"
              style={{ fontFamily: T.serif, fontSize: 16, fontWeight: 600, lineHeight: 1.05, color: T.bordeaux, display: 'inline-flex', alignItems: 'center', gap: 5 }}>
              {navn}<span style={{ fontSize: 11, opacity: .55 }}>↗</span>
            </Link>
          ) : (
            <div style={{ fontFamily: T.serif, fontSize: 16, fontWeight: 600, lineHeight: 1.05, cursor: 'default', display: 'inline-flex', alignItems: 'center', gap: 5 }}>{navn}</div>
          )}
          {meta && <div style={{ fontFamily: T.mono, fontSize: 9.5, color: T.inkMuted, marginTop: 1 }}>{meta}</div>}
          {beskyttet?.tekst && <div style={{ fontSize: 11.5, color: T.inkMuted, marginTop: 2 }}>{beskyttet.tekst}</div>}
          {beskyttet?.handling}
        </div>
        {extra}
        {beskyttet ? (
          <span style={{ fontFamily: T.mono, fontSize: 9.5, letterSpacing: '.08em', textTransform: 'uppercase', color: T.goldInk, maxWidth: '45%', textAlign: 'right' }}>{beskyttet.chip}</span>
        ) : (
          <button type="button" onClick={onRemove} aria-label={`Fjern ${navn}${meta ? ` · ${meta}` : ''}`} title="Fjern"
            style={{ background: 'none', border: 'none', padding: '2px 4px', color: '#bcae93', fontSize: 14, cursor: 'pointer', flex: 'none' }}>✕</button>
        )}
      </div>
    );
    return (
      <>
        <div style={sectionHeader(26)}>Familie</div>
        <div style={{ background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '14px 15px' }}>
          {!familie ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Henter familie…</div> : (
            <>
              {familie.somPartner.map((u) => (
                <div key={u.familyId} style={{ marginBottom: 13 }}>
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: '4px 12px', alignItems: 'center', justifyContent: 'space-between', marginBottom: 7 }}>
                    <span style={{ fontSize: 13, fontWeight: 600, color: T.inkMuted }}>
                      <select aria-label="Forholdets art" value={u.type ?? ''} onChange={(e) => void run({ art: 'setFamilieType', subjektType: 'person', subjektId: pid, familyId: u.familyId, payload: { type: e.target.value } }, 'Forholdets art')}
                        style={{ font: 'inherit', color: 'inherit', padding: '2px 4px', borderRadius: 6, border: `1px solid ${T.line}`, background: T.surfaceRaised }}>
                        {!FAMILIE_ARTER.some((a) => a.type === u.type) && <option value={u.type ?? ''} disabled>ikke angivet</option>}
                        {FAMILIE_ARTER.map((a) => <option key={a.type} value={a.type}>{a.tekst}</option>)}
                      </select>{' '}
                      {u.partnere.length ? u.partnere.map((p, idx) => (
                        <span key={p.personId}>
                          <Link href={redaktionPath('person', p.personId)} onNavigate={() => openRecord('person', p.personId)} title="Åbn person" style={{ color: T.bordeaux }}>{p.navn}</Link>
                          {p.aar ? <span style={{ color: T.inkMuted, fontWeight: 500 }}> ({p.aar})</span> : null}
                          {/* Fjern part: RPC'en fandtes hele tiden, kun rækken manglede. Rammer forældre-
                              mængden for alle børn i unionen, derfor bekræftelse frem for ét klik. */}
                          <button type="button" onClick={() => spoergFjernPart(u, p.personId, p.navn, pid)} aria-label={`Fjern ${p.navn} fra forholdet`}
                            title="Fjern part fra forholdet" style={{ background: 'none', border: 0, fontFamily: 'inherit', color: '#bcae93', fontSize: 12, cursor: 'pointer', padding: '0 3px' }}>✕</button>
                          {idx < u.partnere.length - 1 ? ', ' : ''}
                        </span>
                      )) : '(ukendt partner)'}
                    </span>
                    <span style={{ display: 'flex', flexWrap: 'wrap', gap: '4px 12px' }}>
                      {/* #556: familien som helhed — begge parter, vielse, alle børn og samme par i andre udgaver. */}
                      <Link href={redaktionPath('family', u.familyId)} onNavigate={() => openRecord('family', u.familyId)} style={{ fontSize: 12, fontWeight: 600, color: T.bordeaux }}>Familieark →</Link>
                      {/* En union har to parter; læselaget projicerer kun p1/p2, så en tredje ville blive
                          forælder til børnene uden at kunne ses. DB'en afviser den — UI'et tilbyder den ikke.
                          Den viste person er selv den ene part og står ikke i partnere. */}
                      {u.partnere.length === 0 && (
                        <button type="button" onClick={() => setPicker({ kind: 'unionPartner', familyId: u.familyId })} style={{ background: 'none', border: 0, padding: 0, fontFamily: 'inherit', fontSize: 12, fontWeight: 600, color: T.bordeaux, cursor: 'pointer' }}>+ Tilføj den anden part</button>
                      )}
                      <span onClick={() => setPicker({ kind: 'barn', familyId: u.familyId })} style={{ fontSize: 12, fontWeight: 600, color: T.bordeaux, cursor: 'pointer' }}>+ Tilføj barn</span>
                      {role === 'redaktion' && u.boern.length === 0 && (
                        <button type="button" onClick={() => spoergFjernForhold(u.familyId, [persons.find((x) => x.id === pid)?.navn ?? '(uden navn)', ...u.partnere.map((p) => p.navn)], pid)}
                          style={{ background: 'none', border: 0, padding: 0, fontFamily: 'inherit', fontSize: 12, fontWeight: 600, color: T.danger, cursor: 'pointer' }}>Fjern forholdet</button>
                      )}
                    </span>
                  </div>
                  {u.boern.map((b) => {
                    return linkRow(b.navn, [b.rolle, b.aar].filter(Boolean).join(' · '), () => {
                      // Barnets og forældrenes navne er dem, der står på skærmen nu; udfoer rammer præcis dette barn i dette forhold.
                      // Den viste person står ikke blandt partnerne (mapFamilieRows udelader den), så hendes navn lægges foran.
                      const foraeldre = [persons.find((x) => x.id === pid)?.navn, ...u.partnere.map((x) => x.navn)].filter(Boolean).join(' og ') || '(ukendte forældre)';
                      const familyId = u.familyId;
                      spoerg({
                        titel: 'Fjern barnet fra familien?',
                        tekst: <>{bekraeftLinje('Barn', b.navn)}{bekraeftLinje('Forældre', foraeldre)}<div style={{ marginTop: 6 }}>Personen slettes ikke. Kun tilknytningen til familien fjernes.</div></>,
                        knap: 'Fjern barnet', fortrydelse: 'Kan fortrydes i historikken på barnets side.', farlig: true,
                        udfoer: () => run({ art: 'sletFamilieLink', subjektType: 'person', subjektId: pid, familyId, personId: b.personId, rolle: b.rolle }, 'Fjern barn'),
                      });
                    },
                      <>
                        {konfidensChips(b.konfidens, (k) => run({ art: 'setFamilieKonfidens', subjektType: 'person', subjektId: pid, familyId: u.familyId, personId: b.personId, rolle: b.rolle, konfidens: k }, 'Konfidens'))}
                        <span onClick={() => setFlytBarn({ fraFamilyId: u.familyId, personId: b.personId, rolle: b.rolle, navn: b.navn })}
                          style={{ fontFamily: T.mono, fontSize: 10, fontWeight: 600, color: T.bordeaux, cursor: 'pointer' }}>flyt→</span>
                      </>,
                      { href: redaktionPath('person', b.personId), onNavigate: () => openRecord('person', b.personId) });
                  })}
                </div>
              ))}
              {familie.somBarn.map((sb, i) => (
                <div key={sb.familyId + i} style={{ display: 'flex', alignItems: 'center', gap: 8, padding: '4px 0', fontSize: 13.5 }}>
                  <span style={{ fontFamily: T.mono, fontSize: 9.5, letterSpacing: '.08em', textTransform: 'uppercase', color: T.goldInk }}>Barn af</span>
                  <span style={{ fontFamily: T.serif, fontSize: 16, fontWeight: 600 }}>
                    {sb.foraeldre.length ? sb.foraeldre.map((f, j) => (
                      <span key={f.personId}>
                        <Link href={redaktionPath('person', f.personId)} onNavigate={() => openRecord('person', f.personId)} title="Åbn person" style={{ color: T.bordeaux }}>{f.navn}</Link>
                        {j < sb.foraeldre.length - 1 ? ' & ' : ''}
                      </span>
                    )) : '(ukendt)'}
                  </span>
                  <span style={{ fontFamily: T.mono, fontSize: 9.5, color: T.inkMuted }}>{sb.rolle}{sb.konfidens ? ` · ${sb.konfidens}` : ''}</span>
                </div>
              ))}
              <FamiliePaaAndrePoster familie={familie} model={model} andre={andrePoster === 'fejl' ? null : andrePoster} onAabn={(id) => openRecord('person', id)} />
              <button type="button" onClick={() => setPicker({ kind: 'partner' })} style={{ background: 'none', border: 0, padding: 0, fontFamily: 'inherit', fontSize: 13, fontWeight: 600, color: T.bordeaux, cursor: 'pointer', marginTop: 6 }}>+ Opret et nyt forhold</button>
            </>
          )}
        </div>
        {/* key: ny person = nyt kildefelt, som øverst (#389). */}
        <PanelGraense navn="Forældre ukendt" noegle={pid}>
        <ForaeldreUkendtControl key={`ukendt-${pid}`} personId={pid} skjult={skjultForLaesere(pid)} foraeldre={familie && familie.somBarn.flatMap((sb) => sb.foraeldre.map((f) => f.navn))} revision={aendringsRevision} run={run} spoerg={spoerg} sources={sources} kildelisteFejl={kildelisteFejl} dryRun={dryRun} binder={role === 'redaktion'} />
        </PanelGraense>

        <div style={sectionHeader(24)}>Embeder & godser</div>
        <div style={{ background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '14px 15px' }}>
          {!relationer ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Henter relationer…</div> : (
            <>
              {subHeader('Embeder, rang & hverv', () => setEmbedePaa(pid), '+ Tilføj hverv', 0, 'Kræver kilde og bogens ordlyd', role === 'redaktion')}
              {embedePaa === pid && role === 'redaktion' && (
                <TilfoejEmbede noegle={`embede:nyt:${pid}`} personId={pid} udgave={null} findes={hverv} laeserne={null}
                  kontrakt={{ sources, kildelisteFejl, dryRun, forladSikkert, gem: (change, titel) => gemOgMeld(change, titel, {}) }}
                  onGemt={() => setEmbedePaa(null)} onLuk={() => setEmbedePaa(null)} />
              )}
              {hverv.length ? hverv.map((r) => linkRow(r.navn, [r.rolle, r.periode].filter(Boolean).join(' · '), () => spoergFjernRelation('Fjern embedet?', 'Fjern embedet', r, pid, 'Fjern hverv', 'embede'), undefined, undefined, beskyttelse(r))) : <div style={{ fontSize: 12.5, color: T.inkMuted, marginBottom: 8 }}>Ingen hverv.</div>}
              {subHeader('Godser & besiddelser', () => setPicker({ kind: 'gods' }), '+ Tilføj gods (med kilde)', 10,
                'Vælg gods — kilden udfyldes på godsets side', role === 'redaktion')}
              {godser.length ? godser.map(godsRaekke) : <div style={{ fontSize: 12.5, color: T.inkMuted }}>Ingen godser.</div>}
              {subHeader('Samme person', () => setPicker({ kind: 'sammeSom' }), '+ Marker som samme person', 10)}
              {sammeSomHentning === 'fejl' ? <HentFejlLinje onProevIgen={() => hentSammeSomIgen(pid)}>Kunne ikke hente koblingerne til samme person.</HentFejlLinje>
                : sammeSomHentning === 'igen' ? <div style={{ fontSize: 13, color: T.inkMuted }}>Henter…</div>
                : sammeSom.length ? sammeSom.map((l) => {
                const modpart = persons.find((p) => p.id === l.modpartId);
                const { rolle, forklaring } = sammeSomEtiket(l.retning);
                // Rå modpart-id i stien: redaktøren arbejder i skrive-id-rummet (loadModel({ collapse: false })),
                // så en kanonisering her ville åbne en anden post end den rækken navngiver.
                const modNavn = modpart?.navn ?? `#${l.modpartId}`;
                return linkRow(
                  [modNavn, modpart?.aar ? `(${modpart.aar})` : ''].filter(Boolean).join(' '),
                  `${rolle} · ${forklaring}`,
                  () => {
                    // Årstal (eller id, når årstal mangler) skelner to personer med samme navn.
                    const denne = `${curPerson?.navn ?? `#${pid}`} (${curPerson?.aar || `id ${pid}`})`;
                    const modNavnMedAar = `${modNavn} (${modpart?.aar || `id ${l.modpartId}`})`;
                    const relationId = l.relationId;
                    spoerg({
                      titel: 'Er det ikke samme person?',
                      tekst: <>{bekraeftLinje('Person', denne)}{bekraeftLinje('Markeret som samme som', modNavnMedAar)}<div style={{ marginTop: 6 }}>Linket fjernes. De to personer slettes ikke.</div></>,
                      knap: 'Fjern linket', fortrydelse: kanFortrydesTekst('red_fjern_samme_som'), farlig: true,
                      udfoer: () => run({ art: 'fjernSammeSom', subjektType: 'person', subjektId: pid, relationId }, 'Fjern samme-person-link'),
                    });
                  },
                  undefined,
                  { href: redaktionPath('person', l.modpartId), onNavigate: () => openRecord('person', l.modpartId) },
                );
              }) : <div style={{ fontSize: 12.5, color: T.inkMuted }}>Ingen identitets-links.</div>}
            </>
          )}
        </div>
      </>
    );
  }

  // Ændringen, der kobler en valgt (eller netop oprettet, #553) person til den åbne person.
  // type 'vielse' matcher mobilens UNION_TYPER (ikke 'ægteskab').
  // Godser og embeder er ikke med her: de kræver kilde (#749, #552).
  function koblingsAendring(kind: 'barn' | 'partner' | 'unionPartner', sid: string, familyId: string | undefined, id: string): Change {
    const changes: Record<typeof kind, Change> = {
      barn: { art: 'tilfoejBarn', subjektType: 'person', subjektId: sid, payload: { familyId, barnId: id, rolle: 'barn', konfidens: null } },
      partner: { art: 'opretUnion', subjektType: 'person', subjektId: sid, payload: { partnerA: sid, partnerB: id, type: 'vielse', ordinal: null } },
      unionPartner: { art: 'tilfoejPartner', subjektType: 'person', subjektId: sid, payload: { familyId, personId: id, ordinal: null } },
    };
    return changes[kind];
  }

  function renderPicker() {
    if (!picker) return null;
    const isPerson = picker.kind === 'barn' || picker.kind === 'partner' || picker.kind === 'unionPartner' || picker.kind === 'sammeSom';
    const q = pickQuery.trim().toLowerCase();
    // Personer søges som i personlisten og vises med udgave og nummer: samme person kan stå i flere udgaver (R40-01).
    const fundne: { id: string; label: string; sub: string; sted?: string }[] = isPerson
      ? soegRaekker(personliste, pickQuery, 'person').filter((r) => entity !== 'person' || r.id !== recordId)
        .map((r) => ({ id: r.id, label: r.navn, sub: r.noegle, sted: r.sted }))
      : (recCache.estate ?? []).filter((r) => r.slags !== 'ikke_gods' && (r.label + ' ' + r.sub).toLowerCase().includes(q)).map((r) => ({ id: r.id, label: r.label, sub: r.sub }));
    const items = fundne.slice(0, 40);
    const titel = picker.kind === 'barn' ? 'Vælg barn' : picker.kind === 'partner' ? 'Opret et nyt forhold' : picker.kind === 'unionPartner' ? 'Tilføj den anden part' : picker.kind === 'sammeSom' ? 'Vælg samme person' : 'Vælg gods — kilden udfyldes på godsets side';
    // De to valg ligner hinanden, men det ene laver et forhold mere, og det andet udfylder et, der findes (#552).
    const boernenesNavne = familie?.somPartner.find((u) => u.familyId === picker.familyId)?.boern.map((b) => b.navn).join(', ');
    const forklaring = picker.kind === 'partner'
      ? `Der oprettes et nyt forhold.${familie?.somPartner.some((u) => !u.partnere.length) ? ' Mangler den anden part i et forhold, der allerede står på siden, så brug »+ Tilføj den anden part« dér i stedet.' : ''}`
      : picker.kind === 'unionPartner'
        ? `Personen sættes ind i det forhold, der allerede findes${boernenesNavne ? `, og bliver også forælder til: ${boernenesNavne}` : ''}.` : null;
    const onPick = (id: string) => {
      const sid = recordId!;
      if (picker.kind === 'sammeSom') {
        setSsConfirm({ personId: id, navn: persons.find((p) => p.id === id)?.navn ?? id, kanoniskId: sid });
        setPicker(null); setPickQuery('');
        return;
      }
      if (picker.kind === 'gods') {
        // #749: intet skrives (hverken LIVE eller i øvetilstand); kilden udfyldes i godsets »Tilføj ejer«. Forvalget sættes først,
        // når siden forlades: ellers ville det stå der efter »Bliv« og vælge personen, næste gang godset åbnes (#552).
        setPicker(null); setPickQuery('');
        forladSikkert(() => {
          setForvalg({ estateId: id, personId: sid });
          openRecord('estate', id, { forvalg: true });
        });
        return;
      }
      void runOgLuk(koblingsAendring(picker.kind, sid, picker.familyId, id), 'Tilføj', () => {
        if (entity === 'family') genhentFamilier(); // #556: familiearket genhentes
        setPicker(null); setPickQuery('');
      });
    };
    // #553: findes personen ikke, kan den oprettes herfra og kobles straks (barn, partner, part i forholdet).
    const kanOpretteHer = role === 'redaktion' && (picker.kind === 'barn' || picker.kind === 'partner' || picker.kind === 'unionPartner');
    const opretHer = () => {
      const kind = picker.kind as 'barn' | 'partner' | 'unionPartner';
      const sid = recordId!; const familyId = picker.familyId;
      const kobling = kind === 'barn' ? 'som barn i familien' : kind === 'partner' ? 'som partner' : 'som part i forholdet';
      const fraFamilie = entity === 'family';
      setOpretPerson({ navn: pickQuery.trim(), kobling, kobl: koblingsAendring(kind, sid, familyId, ''), derefter: (id, noegle, navn) => {
        void run(koblingsAendring(kind, sid, familyId, id), 'Tilføj', { noegle, samlet: true, kastFejl: true, aarstal: 'spurgt' }).then((r) => {
          if (r && !r.dryRun && fraFamilie) genhentFamilier();
        }, (e) => visFejl(skriveFejlTitel(e, OPRETTET_IKKE_KOBLET), e instanceof UafklaretFejl
          ? `»${navn}« er oprettet, men vi fik intet svar på koblingen ${kobling}. Hent siden igen, og se efter, om den er der, før du prøver igen. ${FIND_OPRETTET}`
          : `»${navn}« er oprettet, men blev ikke koblet ${kobling}: ${oversaetFejl(String((e as Error)?.message ?? e))} ${FIND_OPRETTET}`));
      } });
      setPicker(null); setPickQuery('');
    };
    return (
      <div onClick={() => lukVaelger(() => { setPicker(null); setPickQuery(''); })} style={overlay(96)}>
        <div onClick={(e) => e.stopPropagation()} style={{ width: 420, maxWidth: '100%', maxHeight: '70vh', background: T.surfaceRaised, borderRadius: 16, border: '1px solid rgba(34,31,26,.14)', boxShadow: '0 24px 60px rgba(0,0,0,.3)', display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
          <div style={{ padding: '16px 18px 12px' }}>
            <div style={{ fontFamily: T.serif, fontSize: 19, fontWeight: 600, marginBottom: 9 }}>{titel}</div>
            {forklaring && <div style={{ fontSize: 13, color: T.inkMuted, marginBottom: 9 }}>{forklaring}</div>}
            <input autoFocus value={pickQuery} onChange={(e) => setPickQuery(e.target.value)} placeholder="Søg…" style={{ ...inp, background: '#fff' }} />
          </div>
          <div data-scroll style={{ flex: 1, overflowY: 'auto', padding: '0 10px 12px' }}>
            {kanOpretteHer && (
              <button type="button" onClick={opretHer} style={{ display: 'block', width: '100%', textAlign: 'left', border: 0, background: 'transparent', padding: '8px 9px', fontSize: 13.5, fontWeight: 600, color: T.bordeaux, cursor: 'pointer' }}>
                {pickQuery.trim() ? `+ Findes ikke? Opret »${pickQuery.trim()}«` : '+ Findes ikke? Opret ny person'}
              </button>
            )}
            {items.map((it) => (
              <div key={it.id} onClick={() => onPick(it.id)} style={{ display: 'flex', alignItems: 'center', gap: 10, padding: '8px 9px', borderRadius: 9, cursor: 'pointer' }}>
                <span style={{ width: 28, height: 28, borderRadius: isPerson ? '50%' : 7, background: T.surfaceSunken, display: 'flex', alignItems: 'center', justifyContent: 'center', flex: 'none', fontFamily: T.serif, fontSize: 12, fontWeight: 600, color: T.bordeaux }}>{isPerson ? initials(it.label) : '⌂'}</span>
                <div style={{ flex: 1, minWidth: 0 }}>
                  <div style={{ fontFamily: T.serif, fontSize: 16, fontWeight: 600, lineHeight: 1.05, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{it.label}</div>
                  <div style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted }}>{it.sub}</div>
                  {it.sted && <div style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted }}>{it.sted}</div>}
                </div>
              </div>
            ))}
            {fundne.length > items.length && <div style={{ padding: '10px', fontSize: 13, color: T.inkMuted }}>Viser {items.length} af {fundne.length}. Skriv mere for at finde resten.</div>}
            {!items.length && <div style={{ padding: '18px 10px', textAlign: 'center', fontSize: 13.5, color: T.inkMuted }}>Ingen træffere.</div>}
          </div>
        </div>
      </div>
    );
  }

  function renderMediaTilknytPicker() {
    if (!mediaTilknytPicker) return null;
    const q = mediaTilknytQuery.trim().toLowerCase();
    const maalType = mediaTilknytPicker.maalType;
    const typer: { key: typeof maalType; label: string }[] = [
      { key: 'person', label: 'Person' }, { key: 'estate', label: 'Gods' },
      { key: 'coat_of_arms', label: 'Våben' }, { key: 'lineage', label: 'Linje' },
    ];
    const items: { id: string; label: string; sub: string; slaegt?: LaeserSlaegt | null }[] = maalType === 'person'
      ? persons.map((p) => ({ id: p.id, label: p.navn, sub: p.aar || '—' }))
      : maalType === 'lineage'
        ? linjer
        : (recCache[maalType === 'estate' ? 'estate' : 'arms'] ?? []).map((r) => ({ id: r.id, label: r.label, sub: r.sub }));
    const tilknyttede = new Set((mediaAnvendelse?.afbildet ?? []).map((a) => `${a.type}:${a.id}`));
    const synlige = items
      .filter((it) => !tilknyttede.has(`${maalType}:${it.id}`))
      .filter((it) => !q || `${it.label} ${it.sub} ${it.slaegt?.navn ?? ''}`.toLowerCase().includes(q)).slice(0, 50);
    const luk = () => { setMediaTilknytPicker(null); setMediaTilknytQuery(''); };
    return (
      <div onClick={() => lukVaelger(luk)} style={overlay(130)}>
        <div onClick={(e) => e.stopPropagation()} style={{ width: 460, maxWidth: '100%', maxHeight: '75vh', background: T.surfaceRaised, borderRadius: 16, border: '1px solid rgba(34,31,26,.14)', boxShadow: '0 24px 60px rgba(0,0,0,.3)', display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
          <div style={{ padding: '16px 18px 12px' }}>
            <div style={{ fontFamily: T.serif, fontSize: 19, fontWeight: 600, marginBottom: 9 }}>Tilknyt medie</div>
            <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap', marginBottom: 10 }}>
              {typer.map((t) => <button type="button" key={t.key} onClick={() => setMediaTilknytPicker((p) => p && ({ ...p, maalType: t.key }))}
                style={{ border: 0, borderRadius: 6, padding: '5px 9px', cursor: 'pointer', background: maalType === t.key ? T.bordeaux : T.surfaceSunken, color: maalType === t.key ? T.onBordeaux : T.inkMuted }}>{t.label}</button>)}
            </div>
            <input autoFocus value={mediaTilknytQuery} onChange={(e) => setMediaTilknytQuery(e.target.value)} placeholder="Søg…" style={{ ...inp, background: '#fff' }} />
          </div>
          <div data-scroll style={{ flex: 1, overflowY: 'auto', padding: '0 10px 12px' }}>
            {synlige.map((it, i) => <Fragment key={it.id}>{it.slaegt && it.slaegt !== synlige[i - 1]?.slaegt && <SlaegtOverskrift slaegt={it.slaegt} />}<div onClick={() => {
              void runOgLuk({ art: 'tilknytMedia', subjektType: 'media', subjektId: mediaTilknytPicker.mediaId, mediaId: mediaTilknytPicker.mediaId, payload: { maalType, maalId: it.id } }, 'Tilknyt medie', luk);
            }} style={{ padding: '9px 10px', borderRadius: 8, cursor: 'pointer' }}>
              <div style={{ fontFamily: T.serif, fontSize: 16, fontWeight: 600 }}>{it.label}</div>
              <div style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted }}>{it.sub}</div>
            </div></Fragment>)}
            {!synlige.length && <div style={{ padding: '18px 10px', textAlign: 'center', fontSize: 13.5, color: T.inkMuted }}>Ingen træffere.</div>}
          </div>
        </div>
      </div>
    );
  }

  // »Vælg eksisterende billede« i materialet: knyt et allerede uploadet billede til subjektet i
  // stedet for at uploade det igen. Samme skrivning (tilknytMedia) som »Tilknyt« fra billedets side.
  function renderVaelgEksisterendeMedie() {
    if (!vaelgEksisterende) return null;
    const maal = vaelgEksisterende;
    const harAllerede = new Set(media.map((m) => m.id));
    const synlige = eksisterendeMedierTilValg(mediaBibliotek, harAllerede, vaelgEksisterendeQuery, foretrukketMedieSlags(maal.maalType));
    const luk = () => { setVaelgEksisterende(null); setVaelgEksisterendeQuery(''); };
    return (
      <div onClick={() => lukVaelger(luk)} style={overlay(130)}>
        <div role="dialog" aria-label="Vælg eksisterende billede" onClick={(e) => e.stopPropagation()} style={{ width: 560, maxWidth: '100%', maxHeight: '80vh', background: T.surfaceRaised, borderRadius: 16, border: '1px solid rgba(34,31,26,.14)', boxShadow: '0 24px 60px rgba(0,0,0,.3)', display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
          <div style={{ padding: '16px 18px 12px' }}>
            <div style={{ fontFamily: T.serif, fontSize: 19, fontWeight: 600, marginBottom: 9 }}>Vælg eksisterende billede</div>
            <input autoFocus value={vaelgEksisterendeQuery} onChange={(e) => setVaelgEksisterendeQuery(e.target.value)} placeholder="Søg i titel, kunstner eller motiv…" style={{ ...inp, background: '#fff' }} />
          </div>
          <div data-scroll style={{ flex: 1, overflowY: 'auto', padding: '0 14px 14px', display: 'flex', flexWrap: 'wrap', gap: 10, alignContent: 'flex-start' }}>
            {synlige.map((m) => <div key={m.id} data-testid={`vaelg-eksisterende-${m.id}`} onClick={() => {
              void runOgLuk({ art: 'tilknytMedia', subjektType: 'media', subjektId: m.id, mediaId: m.id, payload: { maalType: maal.maalType, maalId: maal.maalId } }, 'Tilknyt eksisterende billede', luk);
            }} style={{ width: 120, cursor: 'pointer' }}>
              {m.thumbUrl
                ? <SignedImg src={m.thumbUrl} alt={m.titel ?? m.slags} style={{ width: 120, height: 120, objectFit: 'cover', borderRadius: 10, background: T.surfaceSunken }} />
                : <div style={{ width: 120, height: 120, borderRadius: 10, background: T.surfaceSunken }} />}
              <div style={{ fontSize: 12, marginTop: 3, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{m.titel || '(uden titel)'}</div>
              <div style={{ fontFamily: T.mono, fontSize: 9, color: T.inkMuted }}>{mediaSlagsLabel(m.slags)}{m.maaPubliceres ? '' : ' · ej publiceret'}</div>
            </div>)}
            {!synlige.length && <div style={{ width: '100%', padding: '18px 10px', textAlign: 'center', fontSize: 13.5, color: T.inkMuted }}>{mediaBibliotek.length ? 'Ingen træffere.' : 'Henter billeder…'}</div>}
          </div>
        </div>
      </div>
    );
  }

  function renderMediaDedupDialog() {
    if (!mediaDedup) return null;
    const { existing, built, target, alreadyLinked } = mediaDedup;
    const decision = decideMediaDedup(existing, alreadyLinked);
    const subjektLabel = !target ? '' : target.maalType === 'person'
      ? persons.find((p) => p.id === target.maalId)?.navn
      : target.maalType === 'lineage'
        ? linjer.find((l) => l.id === target.maalId)?.label
        : (recCache[target.maalType === 'coat_of_arms' ? 'arms' : 'estate'] ?? []).find((r) => r.id === target.maalId)?.label;

    const luk = () => setMediaDedup(null);
    const tilknytEksisterende = async (mediaId: string, maal: MediaDedupTarget, noegle?: string): Promise<void> => {
      await taalTabtSvar(submitChange({
        art: 'tilknytMedia', subjektType: 'media', subjektId: mediaId, mediaId,
        payload: { maalType: maal.maalType, maalId: maal.maalId },
      }, { dryRun: false, role, noegle }));
    };
    // Kaldes, når billedet er tilknyttet: en hentefejl siges for sig og må ikke ligne en mislykket tilknytning.
    const refreshAktueltMateriale = async () => {
      if (!target) { refreshMediaBibliotek(); return; }
      try {
        const v = target.maalType === 'person' ? await fetchRedPersonMedia(target.maalId) : await fetchRedObjectMedia(target.maalType, target.maalId);
        if (erValgt(entity, recordId)) setMedia(v);
      } catch (e) {
        if (erValgt(entity, recordId)) setLoadErr(`Billedet er tilknyttet, men materialet kunne ikke hentes igen. ${oversaetFejl(String((e as Error)?.message ?? e))}`);
      }
    };
    // Kun denne fil og denne dialog: er emnet skiftet imens, står en anden fils formular måske åben.
    const pick = mediaPick;
    const afslut = () => {
      setMediaDedup((cur) => (cur === mediaDedup ? null : cur));
      setMediaPick((cur) => (cur === pick ? null : cur));
    };
    const afslutGemt = () => {
      const samme = mediaPickRef.current === pick;
      afslut();
      if (pick && samme) { setMediaForm(TOM_MEDIAFORM); meldGemt(uploadNoegle(pick.nr)); }
    };

    const tilknyt = async () => {
      if (!target) return;
      const post = begyndSkrivning();
      const noegle = nyHandling();
      if (dryRun) {
        visKvittering('oevelse', 'Det eksisterende billede er tilknyttet', 'tilknytte det eksisterende billede', `Medie ${existing.id} → ${target.maalType} ${target.maalId}`);
        return; // dialogen bliver åben: intet er gemt
      }
      setMediaBusy(true); setMediaGemmerNr(pick?.nr ?? null);
      try {
        await ensureExistingMediaLinked({ mediaId: existing.id, target, alreadyLinked }, {
          link: (mediaId, maal) => tilknytEksisterende(mediaId, maal, noegle), refresh: refreshAktueltMateriale,
        });
        visKvittering('gemt', 'Det eksisterende billede er tilknyttet', 'tilknytte det eksisterende billede', `Medie ${existing.id} er tilknyttet det aktuelle subjekt.`,
          { post, noegle: alreadyLinked ? undefined : noegle }); // var det allerede tilknyttet, er intet skrevet
        afslutGemt();
      } catch (e) {
        visFejl(skriveFejlTitel(e, 'Tilknytning fejlede'), oversaetFejl(String((e as Error)?.message ?? e)));
      } finally { setMediaBusy(false); setMediaGemmerNr(null); }
    };
    const genoptag = async () => {
      const post = begyndSkrivning();
      const noegle = nyHandling(); // alle trin er én handling
      setMediaBusy(true); setMediaGemmerNr(pick?.nr ?? null);
      try {
        const result = await executeMediaDedupResume({
          dryRun, mediaId: existing.id, alreadyLinked, target,
          large: built.large, variants: [built.thumb, built.medium],
        }, {
          resume: (id, large, variants) => resumeMediaUpload(id, large, variants, { noegle, erAktuel: () => erAktuelRef.current() }),
          link: (id, maal) => tilknytEksisterende(id, maal, noegle), refresh: refreshAktueltMateriale,
        });
        if (result.kind === 'dry-run') {
          visKvittering('oevelse', 'Den afbrudte upload er gjort færdig', 'gøre den afbrudte upload færdig',
            `Eksisterende medie ${existing.id}: upload large + 2 varianter, bekræft og tilknyt om nødvendigt.`);
          return; // dialogen bliver åben: intet er gemt
        }
        visKvittering('gemt', 'Den afbrudte upload er gjort færdig', 'gøre den afbrudte upload færdig',
          `Eksisterende medie ${existing.id} er bekræftet, varianterne registreret og tilknytningen kontrolleret.`, { post }); // flere trin
        afslutGemt();
      } catch (e) {
        visFejl(skriveFejlTitel(e, 'Færdiggørelse fejlede'), oversaetFejl(String((e as Error)?.message ?? e)));
      } finally { setMediaBusy(false); setMediaGemmerNr(null); }
    };

    return (
      <div onClick={luk} style={overlay(150)}>
        <div onClick={(e) => e.stopPropagation()} style={{ width: 470, maxWidth: '100%', background: T.surfaceRaised, borderRadius: 16, border: '1px solid rgba(34,31,26,.14)', boxShadow: '0 24px 60px rgba(0,0,0,.3)', padding: '18px 20px' }}>
          <div style={{ display: 'flex', gap: 13, alignItems: 'center', marginBottom: 14 }}>
            {existing.thumbUrl
              ? <SignedImg src={existing.thumbUrl} alt={existing.titel ?? ''} style={{ width: 72, height: 72, objectFit: 'cover', borderRadius: 9, background: T.surfaceSunken }} />
              : <div style={{ width: 72, height: 72, borderRadius: 9, background: T.surfaceSunken, display: 'flex', alignItems: 'center', justifyContent: 'center', color: T.inkMuted, fontSize: 24 }}>▤</div>}
            <div>
              <div style={{ fontFamily: T.serif, fontSize: 20, fontWeight: 600 }}>
                {decision.kind === 'klar-link' ? 'Billedet findes allerede'
                  : decision.kind === 'fjernet' ? 'Billedet ligger i papirkurven'
                  : decision.kind === 'kladde' ? 'Afbrudt upload fundet' : 'Eksisterende billede fundet'}
              </div>
              <div style={{ fontSize: 13.5, color: T.inkMuted, marginTop: 3 }}>{existing.titel || '(uden titel)'}</div>
            </div>
          </div>

          {decision.kind === 'klar-link' && !target ? (
            <Link href={mediaDetailRoute(existing.id)} onNavigate={() => forladSikkert(() => { afslut(); navigate(mediaDetailRoute(existing.id)); })}
              style={{ ...btnGreen, display: 'inline-block' }}>Åbn filsiden</Link>
          ) : decision.kind === 'klar-link' ? (
            <>
              {decision.alreadyLinked && <div style={{ fontSize: 13.5, color: T.inkMuted, lineHeight: 1.5, marginBottom: 9 }}>Tilknytningen blev fundet ved pre-flight og kontrolleres igen ved handlingen.</div>}
              <div onClick={mediaBusy ? undefined : tilknyt} style={btnGreen}>{mediaBusy ? 'Behandler…' : decision.alreadyLinked
                ? `Sikr tilknytning til ${subjektLabel || 'dette subjekt'}`
                : `Tilknyt til ${subjektLabel || 'dette subjekt'} i stedet`}</div>
            </>
          ) : decision.kind === 'fjernet' ? (
            <>
              <div style={{ fontSize: 13.5, color: T.inkMuted, lineHeight: 1.5, marginBottom: 11 }}>
                Mediet skal genoprettes fra filsiden. Upload-arket genopretter det ikke automatisk.
              </div>
              <Link href={decision.route} onNavigate={() => forladSikkert(() => { afslut(); navigate(decision.route); })}
                style={{ ...btnGreen, display: 'inline-block' }}>Åbn filsiden</Link>
            </>
          ) : decision.kind === 'kladde' ? (
            <>
              <div style={{ fontSize: 13.5, color: T.inkMuted, lineHeight: 1.5, marginBottom: 11 }}>
                Uploaden blev afbrudt. De indholdsadresserede filer genbruges, og den eksisterende mediepost færdiggøres.
              </div>
              <div onClick={mediaBusy ? undefined : genoptag} style={btnGreen}>{mediaBusy ? 'Behandler…' : 'Færdiggør afbrudt upload'}</div>
            </>
          ) : (
            <div style={{ fontSize: 13.5, color: T.danger }}>Mediets status “{existing.uploadStatus}” kan ikke håndteres fra upload-arket.</div>
          )}
          <div onClick={luk} style={{ ...btnGhost, display: 'inline-block', marginTop: 9 }}>Tilbage</div>
        </div>
      </div>
    );
  }

  // Billed-vælger til narrativ-indsættelse (billeder-i-narrativer 2026-07-05, Slice C2). Viser
  // DENNE subjekts allerede indlæste egne uploadede billeder (samme `media`-state som Materiale-
  // galleriet nedenfor allerede henter — intet nyt fetch-kald).
  function renderMediaPicker() {
    if (!mediaPickerOpen) return null;
    const brugbar = media.filter((m) => m.uploadStatus === 'klar' && m.mimeType?.startsWith('image/') === true && m.thumbUrl);
    return (
      <div onClick={() => setMediaPickerOpen(false)} style={overlay(96)}>
        <div onClick={(e) => e.stopPropagation()} style={{ width: 460, maxWidth: '100%', maxHeight: '70vh', background: T.surfaceRaised, borderRadius: 16, border: '1px solid rgba(34,31,26,.14)', boxShadow: '0 24px 60px rgba(0,0,0,.3)', display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
          <div style={{ padding: '16px 18px 12px', fontFamily: T.serif, fontSize: 19, fontWeight: 600 }}>Indsæt billede</div>
          <div data-scroll style={{ flex: 1, overflowY: 'auto', padding: '0 14px 16px', display: 'flex', flexWrap: 'wrap', gap: 10 }}>
            {brugbar.map((m) => (
              <div key={m.id} onClick={() => { insertNarrativToken(makeToken('media', Number(m.id), m.titel ?? '')); setMediaPickerOpen(false); }}
                style={{ width: 100, cursor: 'pointer' }}>
                <SignedImg src={m.thumbUrl!} style={{ width: 100, height: 100, objectFit: 'cover', borderRadius: 8, background: T.surfaceSunken, display: 'block' }} />
                {m.titel && <div style={{ fontSize: 11, color: T.inkMuted, marginTop: 3, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{m.titel}</div>}
              </div>
            ))}
            {!brugbar.length && <div style={{ padding: '18px 4px', fontSize: 13.5, color: T.inkMuted }}>Ingen billeder uploadet endnu.</div>}
          </div>
        </div>
      </div>
    );
  }

  function renderSammeSomConfirm() {
    if (!ssConfirm) return null;
    const sid = recordId!;
    const redigeretNavn = persons.find((p) => p.id === sid)?.navn ?? sid;
    const kanonisk = ssConfirm.kanoniskId === sid ? { id: sid, navn: redigeretNavn } : { id: ssConfirm.personId, navn: ssConfirm.navn };
    const alias = ssConfirm.kanoniskId === sid ? { id: ssConfirm.personId, navn: ssConfirm.navn } : { id: sid, navn: redigeretNavn };
    // Rådgivende pre-flight på samme grundlag som den rigtige sammenlægning (review 37 M11): det rå grundlag fra
    // loadModel({ collapse: false }), med ægteskaber og alle forældrekanter. Samme objekt pr. model → cachen holder.
    const rawDb = model ? prognoseGrundlag(model) : { persons: [], unions: [], parentChild: [] };
    const prognose = foldePrognose(rawDb, ssKanter, { alias: alias.id, canonical: kanonisk.id });
    return (
      <div onClick={() => lukVaelger(() => setSsConfirm(null))} style={overlay(96)}>
        <div onClick={(e) => e.stopPropagation()} style={{ width: 420, maxWidth: '100%', background: T.surfaceRaised, borderRadius: 16, border: '1px solid rgba(34,31,26,.14)', boxShadow: '0 24px 60px rgba(0,0,0,.3)', padding: 20 }}>
          <div style={{ fontFamily: T.serif, fontSize: 19, fontWeight: 600, marginBottom: 14 }}>Samme person</div>
          <div style={{ fontFamily: T.mono, fontSize: 10, color: T.goldInk, marginBottom: 3 }}>KANONISK (beholdes)</div>
          <div style={{ fontFamily: T.serif, fontSize: 17, fontWeight: 600, marginBottom: 10 }}>{kanonisk.navn}</div>
          <div style={{ fontFamily: T.mono, fontSize: 10, color: T.goldInk, marginBottom: 3 }}>FOLDES IND I OVENSTÅENDE</div>
          <div style={{ fontFamily: T.serif, fontSize: 17, fontWeight: 600, marginBottom: 12 }}>{alias.navn}</div>
          <div onClick={() => setSsConfirm({ ...ssConfirm, kanoniskId: ssConfirm.kanoniskId === sid ? ssConfirm.personId : sid })}
            style={{ fontFamily: T.mono, fontSize: 12, color: T.bordeaux, cursor: 'pointer', marginBottom: 12 }}>⇅ Byt retning</div>
          {prognose.status === 'afventer' ? (
            <div style={{ fontSize: 12.5, color: T.inkMuted, marginBottom: 12, lineHeight: 1.4 }}>Tjekker eksisterende koblinger…</div>
          ) : prognose.status === 'ukendt' ? (
            <div style={{ fontSize: 12.5, color: T.inkMuted, marginBottom: 12, lineHeight: 1.4 }}>
              Kunne ikke hente de eksisterende koblinger, så det vides ikke, om personerne foldes. Linket kan stadig gemmes.
            </div>
          ) : !prognose.folder ? (
            <div style={{ fontSize: 12.5, color: T.bordeaux, marginBottom: 12, lineHeight: 1.4 }}>
              ⚠ Foldes ikke endnu — {prognose.grund}. Linket oprettes, men personerne vises separat til konflikten er løst. (redaktionel projektion — offentlig visning kan afvige)
            </div>
          ) : null}
          <div style={{ display: 'flex', gap: 10, justifyContent: 'flex-end' }}>
            <div onClick={() => lukVaelger(() => setSsConfirm(null))} style={{ padding: '9px 16px', borderRadius: 9, background: T.surfaceSunken, cursor: 'pointer', fontSize: 14, fontWeight: 600 }}>Annullér</div>
            <div onClick={() => { void runOgLuk({ art: 'sammeSom', subjektType: 'person', subjektId: sid, payload: { aliasId: alias.id, objektId: kanonisk.id } }, 'Marker som samme person', () => setSsConfirm(null)); }}
              style={{ padding: '9px 16px', borderRadius: 9, background: T.bordeaux, color: '#fff', cursor: 'pointer', fontSize: 14, fontWeight: 600 }}>Gem</div>
          </div>
        </div>
      </div>
    );
  }

  function renderFlytBarnPicker() {
    if (!flytBarn) return null;
    const pid = recordId!;
    const andre = (familie?.somPartner ?? []).filter((u) => u.familyId !== flytBarn.fraFamilyId);
    const onVael = (tilFamilyId: string) => {
      void runOgLuk({ art: 'flytBarn', subjektType: 'person', subjektId: pid,
        familyId: flytBarn.fraFamilyId, tilFamilyId, personId: flytBarn.personId, rolle: flytBarn.rolle }, 'Flyt barn', () => setFlytBarn(null));
    };
    return (
      <div onClick={() => lukVaelger(() => setFlytBarn(null))} style={overlay(96)}>
        <div onClick={(e) => e.stopPropagation()} style={{ width: 420, maxWidth: '100%', maxHeight: '70vh', background: T.surfaceRaised, borderRadius: 16, border: '1px solid rgba(34,31,26,.14)', boxShadow: '0 24px 60px rgba(0,0,0,.3)', display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
          <div style={{ padding: '16px 18px 12px' }}>
            <div style={{ fontFamily: T.serif, fontSize: 19, fontWeight: 600, marginBottom: 4 }}>Flyt {flytBarn.navn} til…</div>
            <div style={{ fontSize: 12.5, color: T.inkMuted }}>Kun personens egne andre forhold — ikke en fri søgning.</div>
          </div>
          <div data-scroll style={{ flex: 1, overflowY: 'auto', padding: '0 10px 12px' }}>
            {andre.map((u) => (
              <div key={u.familyId} onClick={() => onVael(u.familyId)} style={{ display: 'flex', alignItems: 'center', gap: 10, padding: '8px 9px', borderRadius: 9, cursor: 'pointer' }}>
                <div style={{ flex: 1, minWidth: 0 }}>
                  <div style={{ fontFamily: T.serif, fontSize: 16, fontWeight: 600, lineHeight: 1.05 }}>{u.partnere.map((p) => p.navn).join(' & ') || '(ukendt partner)'}</div>
                  <div style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted }}>{u.type}</div>
                </div>
              </div>
            ))}
            {!andre.length && <div style={{ padding: '18px 10px', textAlign: 'center', fontSize: 13.5, color: T.inkMuted }}>Personen har ingen andre registrerede forhold.</div>}
          </div>
        </div>
      </div>
    );
  }

  // #554 trin 1: et majorats gårde over tid — eller, på et gods, de majorater det har hørt under.
  // Kun visning; koblingerne rettes endnu uden for redaktionen (trin 2).
  function renderHoererUnder(side: 'majorat' | 'gaard') {
    const rows = hoererUnder;
    // På et gods vises afsnittet kun, når der er noget at vise (et gods uden majorat er det normale).
    if (side === 'gaard' && Array.isArray(rows) && rows.length === 0) return null;
    const modpart = (r: HoererUnder) => (side === 'majorat'
      ? { id: r.gaardId, navn: r.gaardNavn, entity: 'estate' } : { id: r.majoratId, navn: r.majoratNavn, entity: 'majorat' });
    const kildeTekst = (r: HoererUnder) => r.kilder.map((k) => {
      const s = sources.find((x) => x.id === k.sourceId);
      return s ? (s.udgave || s.titel || `Kilde ${s.id}`) : (k.citat || null);
    }).filter(Boolean).join(' · ');
    return (
      <>
        <div style={sectionHeader(24)}>{side === 'majorat' ? 'Gårde og byejendomme under majoratet' : 'Hører under majorat'}</div>
        <div style={{ background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '10px 15px' }}>
          {rows === undefined ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Henter…</div>
            : rows === 'fejl' ? <div style={{ fontSize: 13.5, color: T.danger }}>Kunne ikke hente koblingerne. (Det betyder ikke, at der ingen er.)</div>
            : rows.length === 0 ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Ingen gårde eller byejendomme er registreret under dette majorat.</div>
            : sorterHoererUnder(rows, (r) => modpart(r).navn).map((r) => {
              const m = modpart(r);
              const kilde = kildeTekst(r);
              return (
                <div key={r.relationId} style={{ display: 'flex', alignItems: 'baseline', gap: 12, padding: '7px 0', borderTop: `1px solid ${T.line}` }}>
                  <span style={{ fontFamily: T.mono, fontSize: 12, color: T.inkSecondary, minWidth: 82 }}>{r.periode || 'periode ukendt'}</span>
                  <Link href={redaktionPath(m.entity, m.id)} onNavigate={() => openRecord(m.entity, m.id)} style={{ flex: 1, fontSize: 14.5, fontWeight: 600, color: T.bordeaux }}>{m.navn}</Link>
                  {kilde && <span style={{ fontSize: 12, color: T.inkMuted }}>{kilde}</span>}
                </div>
              );
            })}
        </div>
      </>
    );
  }

  function renderGenericEditor() {
    const ent = slagsFor(entity);
    // Et majorat er også en estate-række, så begge sider får godsredigeringen (#555, #554 trin 2).
    const erGodsSide = entity === 'estate' || entity === 'majorat';
    const db = ENTITY_DB[entity] ?? { type: entity, felt: 'navn' };
    // #552: familier har (endnu) ingen liste her — familiearket er #556. Indtil da forklarer siden,
    // hvor familier redigeres, i stedet for at vise en tom liste uden forklaring.
    if (entity === 'family' && role === 'redaktion') {
      if (familieArk === 'fejl') return <div style={{ padding: 30, color: T.danger }}>Kunne ikke hente familierne. (Det betyder ikke, at der ingen er.)</div>;
      if (familieArk === undefined) return <div style={{ padding: 30, color: T.inkMuted }}>Henter familier…</div>;
      const ark = familieArk.find((a) => a.familyId === recordId);
      if (!ark) return <div style={{ padding: 30, color: T.inkMuted }}>Familie #{recordId} findes ikke.</div>;
      const info = (id: string) => { const p = persons.find((x) => x.id === id); return { navn: p?.navn ?? `#${id}`, aar: p?.aar ?? '' }; };
      return (
        <>
        {familieHentning === 'fejl' && (
          <div role="alert" style={foraeldetBjaelke}>
            <span style={{ flex: 1 }}>Familierne kunne ikke hentes igen. Det, du ser, kan være forældet.</span>
            <button type="button" onClick={genhentFamilier}>Hent igen</button>
          </div>
        )}
        <FamilieArkVisning
          key={ark.familyId}
          ark={ark}
          tvillinger={(familieTvillinger.get(ark.familyId) ?? []).map((id) => familieArk.find((a) => a.familyId === id)).filter((a): a is FamilieArk => !!a)}
          personInfo={info}
          kildeNavn={(id) => { const s = sources.find((x) => x.id === id); return s ? (s.udgave || s.titel || `Kilde ${id}`) : `Kilde ${id}`; }}
          link={(ent, id, tekst) => <Link href={redaktionPath(ent, id)} onNavigate={() => openRecord(ent, id)} style={{ color: T.bordeaux }}>{tekst}</Link>}
          kanRedigere
          run={run}
          spoerg={spoerg}
          onTilfoejBarn={(familyId) => setPicker({ kind: 'barn', familyId })}
          onAendret={genhentFamilier}
          onSkiftSted={(b) => setSkiftSted({ pid: ark.familyId, familie: true, factId: Number(b.factId), stedId: b.stedId,
            stedNavn: b.sted, label: b.faktatype === 'vielse' ? 'Vielse' : 'Skilsmisse' })}
          hentning={familieHentning}
          onTabt={(linjer) => visFejl('En formular er lukket', 'Oplysningen er ændret eller slettet imens. Det, du havde skrevet, er ikke gemt:', linjer)}
          sources={sources}
          kildelisteFejl={kildelisteFejl}
          dryRun={dryRun}
          historik={historikAfsnit('family', ark.familyId)}
        />
        </>
      );
    }
    if (entity === 'family') return (
      <div style={{ padding: '24px 30px', maxWidth: 620, fontSize: 14.5, lineHeight: 1.55, color: T.inkSecondary }}>
        <div style={{ fontFamily: T.serif, fontSize: 22, fontWeight: 600, color: T.ink, marginBottom: 8 }}>Familier</div>
        Familier redigeres indtil videre inde på personen, under <b>Familie</b>: tilføj barn eller partner, flyt et barn,
        ret rækkefølge og tillid. Et samlet familieark med begge parter, vielse og alle børn er på vej.
        <div style={{ marginTop: 14 }}>
          <Link href={redaktionPath('person', null)} onNavigate={() => goToEntity('person')} style={{ fontWeight: 600, color: T.bordeaux }}>Gå til Personer →</Link>
        </div>
      </div>
    );
    if (!curRecord) return <div style={{ padding: 30, color: T.inkMuted }}>{recCache[entity] || !ent ? 'Posten findes ikke i listen.' : listeFejl.includes(entity) ? 'Posten kunne ikke hentes.' : 'Henter…'}</div>;
    return (
      <div style={{ padding: '24px 30px 60px', maxWidth: 760 }}>
        <div style={{ display: 'flex', alignItems: 'flex-start', gap: 14 }}>
          <span style={{ width: 54, height: 54, borderRadius: 12, background: T.bordeauxTint, display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 24, color: T.bordeaux }}>{ent?.ikon}</span>
          <div style={{ flex: 1 }}>
            <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.12em', textTransform: 'uppercase', color: T.inkMuted }}>{ent?.flertal}</div>
            <div style={{ fontFamily: T.serif, fontSize: 28, fontWeight: 600, lineHeight: 1.05, marginTop: 2 }}>{curRecord.label}</div>
          </div>
        </div>
        {/* #552: før stod her et felt + »Foreslå ændring«, der lovede »afventer redaktionel godkendelse«. Forslaget
            endte i tabellen suggestion, som ingen skærm læser (forslag er uden for POC; #128). Siden siger nu ærligt,
            at posten ikke kan rettes her endnu (#555), i stedet for at kvittere for en ændring, der aldrig sker. */}
        {erGodsSide && role === 'redaktion' ? null : (
        <div style={{ marginTop: 16, ...annoBox, fontSize: 13.5, lineHeight: 1.5, color: T.inkSecondary }}>
          {ent?.flertal ?? 'Posten'} kan endnu ikke rettes her. Indtil videre rettes navne og sammenlægninger uden for
          redaktionen{HAR_OBJEKT_MATERIALE.has(entity) ? '; billeder kan dog tilføjes og fjernes nedenfor' : ''}.
        </div>
        )}
        {erGodsSide && renderHoererUnder(entity === 'majorat' ? 'majorat' : 'gaard')}
        {erGodsSide && role === 'redaktion' && (
          <PanelGraense navn="Godset" noegle={curRecord.id}>
          <GodsRedigering
            gods={{ id: curRecord.id, navn: curRecord.navn !== undefined ? curRecord.navn : curRecord.label === UDEN_NAVN ? null : curRecord.label, slags: curRecord.slags ?? null }}
            side={entity === 'majorat' ? 'majorat' : 'estate'}
            godser={recCache.estate}
            foraeldet={godsHentefejl.length > 0}
            sources={sources}
            personer={persons}
            forvalgtPersonId={forvalg && forvalg.estateId === curRecord.id ? forvalg.personId : undefined}
            revision={godsRevision}
            run={run}
            onAendret={(rettet) => godsAendret(curRecord.id, rettet)}
            onEjerTilfoejet={() => setForvalg(null)}
            onOpenPerson={(id) => openRecord('person', id)}
            onSammenlagt={(tilId) => openRecord('estate', tilId)}
          />
          </PanelGraense>
        )}
        {erGodsSide && historikAfsnit('estate', curRecord.id)}
        {vaabenId != null && (
          vaabenEjere?.noegle === vaabenNoegle && vaabenEjere?.data
            ? <VaabenEjere key={vaabenNoegle} vaabenId={vaabenId} data={vaabenEjere.data}
                onSaet={async (ejerType, ejerId, valgtVaabenId) => {
                  const res = await run({ art: 'saetVaaben', subjektType: ejerType, subjektId: ejerId,
                    ejerType, ejerId, vaabenId: valgtVaabenId }, valgtVaabenId ? 'Sæt våben' : 'Fjern våben');
                  const gemt = !!res?.direkte && !res.dryRun;
                  if (gemt) setVaabenRevision((v) => v + 1);
                  return gemt;
                }} />
            : <p style={{ fontSize: 13, color: T.inkMuted }}>
                {vaabenEjere?.noegle === vaabenNoegle && vaabenEjere?.fejl
                  ? `Kunne ikke hente våbnets ejere. ${vaabenEjere.fejl}` : 'Henter våbnets ejere…'}
              </p>
        )}
        {/* Objekt-foto (Slice 0h): kun estate/arms har et materiale-galleri — øvrige generiske
            entiteter (kilder, organisationer, …) har endnu intet naturligt sted at hænge det op. */}
        {HAR_OBJEKT_MATERIALE.has(entity)
          ? <PanelGraense navn="Materiale" noegle={curRecord.id} tegn={() => renderMateriale({ subjektType: db.type, subjektId: curRecord.id, uploadTarget: { objektType: db.type, objektId: curRecord.id } })} />
          : null}
        {entity === 'arms' && historikAfsnit('coat_of_arms', curRecord.id)}
      </div>
    );
  }

  // ---- Modaler ----
  function renderFejlVindue() {
    if (!fejlVindue) return null;
    const w = fejlVindue;
    return <FejlVindue titel={w.titel} tekst={w.tekst} linjer={w.linjer} onLuk={() => setFejlVindue(null)} />;
  }
}

// Fejlvindue (#552): over alle andre overlays (også billedvinduet). Fokus starter på »Luk«; formularen under bliver stående.
function FejlVindue({ titel, tekst, linjer, onLuk }: { titel: string; tekst: string; linjer: string[]; onLuk: () => void }) {
  const lukRef = useRef<HTMLButtonElement>(null);
  const tekstId = useId();
  return (
    <Dialog titel={titel} onLuk={onLuk} startFokus={lukRef} oeverst beskrevetAf={tekstId}>
      <div id={tekstId}>
        <p style={{ fontSize: 14, margin: '10px 0 0', color: T.danger, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{tekst}</p>
        {linjer.map((ln, i) => <p key={i} style={{ fontSize: 13, margin: '8px 0 0', color: T.inkMuted }}>{ln}</p>)}
      </div>
      <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 14 }}>
        <button ref={lukRef} type="button" onClick={onLuk}>Luk</button>
      </div>
    </Dialog>
  );
}

// --- delte små stilarter ---

const inp: React.CSSProperties = { width: '100%', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '8px 10px', outline: 'none' };
const lbl: React.CSSProperties = { display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, marginBottom: 4 };
const btnGreen: React.CSSProperties = { fontSize: 13, fontWeight: 600, color: T.inkOnInverse, background: T.success, borderRadius: 7, padding: '8px 13px', cursor: 'pointer' };
const btnGhost: React.CSSProperties = { fontSize: 13, fontWeight: 600, color: T.inkMuted, padding: '8px 10px', cursor: 'pointer' };
const iconBtn: React.CSSProperties = { display: 'flex', alignItems: 'center', justifyContent: 'center', width: 26, height: 26, borderRadius: 6, border: '1px solid rgba(34,31,26,.16)', color: T.inkMuted, fontSize: 13, cursor: 'pointer' };
const overlay = (z: number): React.CSSProperties => ({ position: 'fixed', inset: 0, background: 'rgba(34,27,22,.55)', display: 'flex', alignItems: 'center', justifyContent: 'center', zIndex: z, padding: 24 });
const sectionHeader = (mt: number): React.CSSProperties => ({ marginTop: mt, fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk, marginBottom: 10 });
// Personen er oprettet, men koblingen til den person eller familie, man kom fra, mangler (#552).
const OPRETTET_IKKE_KOBLET = 'Personen er oprettet, men ikke koblet';
const FIND_OPRETTET = 'Personen står på listen under Personer og kan vælges i vælgeren. Opret den ikke igen.';

const annoBox: React.CSSProperties = { border: '1px dashed rgba(136,26,51,.4)', borderRadius: 11, padding: '13px 15px', background: T.bordeauxTint };

// En læsefejl i en sektion: siges som fejl med »Prøv igen«, aldrig som en tom sektion.
function HentFejlLinje({ onProevIgen, style, children }: { onProevIgen: () => void; style?: React.CSSProperties; children: React.ReactNode }) {
  return (
    <div role="alert" style={{ fontSize: 13, color: T.danger, ...style }}>
      {children}{' '}
      <button type="button" onClick={onProevIgen} style={{ font: 'inherit', fontWeight: 600, color: T.bordeaux, background: 'none', border: 0, padding: 0, cursor: 'pointer', textDecoration: 'underline' }}>Prøv igen</button>
    </div>
  );
}

// "Forældre ukendt"-markering (docs/reviews/25): redaktør-kontrol til at markere at KILDEN ikke
// angiver en forbindelse opad. Skriver via red_upsert_fakta (grad) / red_tilbagetraek_fakta (fjern —
// retract af konklusionen, review 26 HIGH 2) gennem det almindelige `run`/submitChange-flow (dry-run/
// LIVE respekteres). Selvstændig fetch af nuværende markering (undgår at tråde state gennem editoren).
function ForaeldreUkendtControl({ personId, foraeldre, skjult, revision, run, spoerg, sources, kildelisteFejl, dryRun, binder }: {
  personId: string;
  foraeldre: string[] | null; // navnene på dem, der er registreret på denne post; null = hentes
  skjult: boolean; // læserne kan ikke se personen, eller det vides ikke
  revision: number; // stiger efter en fortrydelse: markeringen hentes igen
  run: (c: Change, label: string, options?: { kastKildeFejl?: boolean }) => Promise<{ dryRun: boolean } | undefined>;
  spoerg: (valg: BekraeftValg) => void;
  sources: SourceRow[]; kildelisteFejl: boolean; dryRun: boolean;
  binder: boolean; // redaktionen binder kilden (KildeFelt); medlemmer sender fritekst-forslag som før #389
}) {
  const [mk, setMk] = useState<ForaeldreUkendtMarkering | null | undefined>(undefined);
  const [grade, setGrade] = useState<string>(GRADE_FORAELDER_UKENDT);
  // #389: kildefeltet. Ved genmarkering forudfyldes bog, trykt side og noten fra markeringens citation (aldrig bogens
  // ord / min vurdering). En markering er altid redaktørens egen citation, så citat_tekst ER noten — bundet eller ej
  // (aldrig lydløst tab). Anderledes end »Ret oplysning«, hvor en importeret citations citat_tekst er bogens ordlyd.
  const [kilde, setKilde] = useState<KildeValg>(TOM_KILDE);
  const [kildeFejl, setKildeFejl] = useState('');
  const [gemmer, setGemmer] = useState(false);
  const gemmerRef = useRef(false);
  // Det, felterne sammenlignes med: den hentede markering, eller det senest gemte (#552).
  const [start, setStart] = useState<{ grade: string; kilde: KildeValg }>({ grade: GRADE_FORAELDER_UKENDT, kilde: TOM_KILDE });
  const aendret = binder && (grade !== start.grade || !sammeKilde(kilde, start.kilde));
  const aendretRef = useRef(aendret);
  aendretRef.current = aendret;
  const noegle = `foraeldre-ukendt:${personId}`;
  const meldGemtHer = useMeldGemt();
  useUgemt({ noegle, navn: 'Forældre ukendt', aendret, nulstil: () => { setGrade(start.grade); setKilde(start.kilde); } });
  const [reloadKey, setReloadKey] = useState(0);
  const [hentFejl, setHentFejl] = useState(false);
  useEffect(() => {
    let alive = true;
    setMk(undefined); setHentFejl(false);
    fetchForaeldreUkendtMarkering(personId)
      .then((m) => {
        if (!alive) return;
        setMk(m); setKildeFejl('');
        if (!m && !binder) return; // medlemmets felter bliver stående efter en fjernelse, som før
        const ny = {
          grade: m?.grade || GRADE_FORAELDER_UKENDT,
          kilde: binder
            ? { ...TOM_KILDE, sourceId: m?.kildeSourceId ?? null, sideTrykt: m?.kildeSideTrykt ?? '', note: m?.kilde ?? '' }
            : { ...TOM_KILDE, note: m?.kilde ?? '' },
        };
        if (!aendretRef.current) { setGrade(ny.grade); setKilde(ny.kilde); } // ugemt tekst bliver stående
        setStart(ny);
      })
      .catch(() => { if (alive) { setMk(null); setHentFejl(true); } });
    return () => { alive = false; };
  }, [personId, reloadKey, revision, binder]);
  // Genindlæs først når skrivningen er afsluttet (run afventes) — ingen gæt-timer på skrive-latens.
  const genindlaes = () => setReloadKey((k) => k + 1);
  const klar = (!binder || kildeValgKlar(kilde, sources)) && !gemmer && foraeldre !== null;
  const marker = async () => {
    if (!klar || gemmerRef.current) return;
    gemmerRef.current = true; setGemmer(true); setKildeFejl('');
    try {
      const res = await run({ art: 'markerForaeldreUkendt', subjektType: 'person', subjektId: personId, vaerdi: grade, ...kildeTilAendring(kilde) },
        'Forældre ukendt', { kastKildeFejl: true });
      // En fejlet skrivning og øvetilstand genindlæser ikke: genindlæsningen ville overskrive det, redaktøren har valgt.
      if (res !== undefined && !res.dryRun) { setStart({ grade, kilde }); genindlaes(); meldGemtHer(noegle); }
    } catch (e) {
      setKildeFejl(kildeFejlTekst(String((e as Error)?.message ?? e)) ?? '');
    } finally {
      gemmerRef.current = false; setGemmer(false);
    }
  };
  // Har personen forældre, ville markeringen modsige siden: spørg først (R40-03). En markering, der findes, rettes uden spørgsmål.
  const vilMarkere = () => {
    if (!klar) return;
    if (mk || !foraeldre?.length) { void marker(); return; }
    spoerg({
      titel: 'Personen har allerede forældre. Markér alligevel?',
      tekst: <>{bekraeftLinje('Registrerede forældre', foraeldre.join(' og '))}{bekraeftLinje('Markeres som', gradeLabel(grade))}<div style={{ marginTop: 6 }}>Forældrene bliver stående på siden.</div></>,
      knap: 'Markér alligevel', fortrydelse: kanFortrydesTekst('red_upsert_fakta'), udfoer: marker,
    });
  };
  // Den gemte markerings kilde: en bundet citation vises som bog + trykt side (+ note), ellers friteksten som før.
  const mkBog = mk?.kildeSourceId != null ? sources.find((s) => s.id === mk.kildeSourceId) : undefined;
  const markeretKilde = mk?.kildeSourceId != null
    ? [mkBog?.udgave ?? mkBog?.titel ?? `Kilde #${mk.kildeSourceId}`, mk.kildeSideTrykt ? `s. ${mk.kildeSideTrykt}` : null]
        .filter(Boolean).join(', ') + (mk.kilde ? ` · ${mk.kilde}` : '')
    : mk?.kilde ?? null;
  const gradeLabel = (g: string) => g === GRADE_FORAELDER_UKENDT ? 'Forælder findes, men er ukendt for os' : 'Bogen forbinder ikke personen opad';
  // Spørg først. Markeringen og dens kilde er dem, der står på skærmen nu; udfoer rammer præcis dette fakta.
  const fjern = () => {
    if (!mk) return;
    const factId = String(mk.factId);
    spoerg({
      titel: 'Fjern oplysningen fra siden?',
      tekst: <>{bekraeftLinje('Oplysning', 'Forældre ukendt')}{bekraeftLinje('Nuværende værdi', gradeLabel(mk.grade))}{markeretKilde ? bekraeftLinje('Kilde', markeretKilde) : null}</>,
      knap: 'Fjern oplysningen', fortrydelse: kanFortrydesTekst('red_tilbagetraek_fakta'), farlig: true,
      udfoer: async () => {
        const res = await run({ art: 'tilbagetraekFakta', subjektType: 'person', subjektId: personId, factId }, 'Fjern forældre-ukendt');
        if (res && !res.dryRun) genindlaes();
      },
    });
  };
  return (
    <div role="group" aria-label="Forældre ukendt" style={{ marginTop: 14, border: `1px solid ${mk ? 'rgba(136,26,51,.25)' : 'rgba(34,31,26,.14)'}`, borderRadius: 11, padding: '12px 14px', background: mk ? '#faf1dc' : T.surfaceGround }}>
      <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.12em', textTransform: 'uppercase', color: T.goldInk, marginBottom: 8 }}>
        Forældre ukendt — kilden forbinder ikke opad
      </div>
      {mk === undefined ? (
        <div style={{ fontSize: 13, color: T.inkMuted }}>Henter markering…</div>
      ) : hentFejl ? (
        // Uden den gemte markering vises felterne ikke: standardgraden kunne blive gemt oven i den. Ugemt tekst består.
        <HentFejlLinje onProevIgen={genindlaes}>Kunne ikke hente, om personen er markeret.</HentFejlLinje>
      ) : (
        <>
          {mk && (
            <div style={{ fontSize: 13.5, color: T.inkSecondary, marginBottom: 9, lineHeight: 1.45 }}>
              Markeret: <b>{gradeLabel(mk.grade)}</b>{markeretKilde ? <> · kilde: <i>{markeretKilde}</i></> : ''}.
              Personen viser en kandidat-kolonne (forrige slægtled) i stamtræet.
            </div>
          )}
          <fieldset disabled={gemmer} style={FELTGRUPPE}>
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, alignItems: 'center' }}>
            <select value={grade} onChange={(e) => setGrade(e.target.value)} style={{ fontFamily: T.sans, fontSize: 13, padding: '6px 8px', borderRadius: 7, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink }}>
              <option value={GRADE_FORAELDER_UKENDT}>Forælder ukendt (findes, men ukendt)</option>
              <option value={GRADE_INGEN_FORBINDELSE}>Ingen forbindelse angivet</option>
            </select>
          </div>
          {binder
            ? <KildeFelt personkilde={{ faktatype: 'forældre_ukendt', skjult }} sources={sources} kildelisteFejl={kildelisteFejl} vaerdi={kilde} onChange={setKilde} fejl={kildeFejl || null} dryRun={dryRun} />
            : <FritekstKilde faktatype="forældre_ukendt" skjult={skjult} vaerdi={kilde} onChange={setKilde} placeholder="Kilde (fx DAA 1939 s.97)"
                style={{ marginTop: 8, width: '100%', fontFamily: T.sans, fontSize: 13, padding: '6px 9px', borderRadius: 7, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink }} />}
          </fieldset>
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, alignItems: 'center', marginTop: 9 }}>
            <div onClick={vilMarkere} aria-disabled={!klar} style={{ fontSize: 13, fontWeight: 600, color: '#fff', background: T.bordeaux, borderRadius: 7, padding: '7px 13px', cursor: klar ? 'pointer' : 'not-allowed', opacity: klar ? 1 : 0.45 }}>{mk ? 'Opdatér' : 'Markér'}</div>
            {mk && <button type="button" onClick={fjern} aria-label="Fjern markeringen af forældre ukendt" style={{ fontSize: 13, fontWeight: 600, color: T.danger, background: 'transparent', fontFamily: 'inherit', border: '1px solid rgba(138,43,43,.3)', borderRadius: 7, padding: '6px 12px', cursor: 'pointer' }}>Fjern</button>}
          </div>
        </>
      )}
    </div>
  );
}

// Forældrefamilie-slot (Problem 2): konkurrerende forældre-påstande for DENNE person. Renderes kun
// når der findes påstande (typisk efter en tværudgave-konflikt); mirrorer fact-card-oplysnings-listen
// (kilde-badge + valgt-markering + "vælg denne"). Adjudikation = red_vaelg_foraeldre via run().
function ForaeldrePaastandeControl({ personId, run, sammeSom, koblinger, hentKoblinger }: { koblinger: 'fejl' | 'igen' | null; hentKoblinger: () => void; personId: string; run: (c: Change, label: string) => Promise<{ dryRun: boolean } | undefined>; sammeSom: SammeSomLink[] }) {
  const [slot, setSlot] = useState<ForaeldreSlot | null | undefined>(undefined);
  const [egen, setEgen] = useState<BarnFamilie | null>(null); // personens EGEN fødselsfamilie + udgave
  const [rivaler, setRivaler] = useState<{ fraId: string; fam: BarnFamilie }[]>([]);
  const [fejl, setFejl] = useState(false);
  const [konfidens, setKonfidens] = useState('sikker');
  const [reloadKey, setReloadKey] = useState(0);
  useEffect(() => {
    let alive = true; setSlot(undefined); setRivaler([]); setEgen(null); setFejl(false);
    // §6 trin (a): hent samme_som-linkede personers fødselsfamilier (rival-udgavers forældre).
    // Ekskludér reflexive self-links (samme_som bruges også til within-udgave-dubletter).
    // Fejler ét af opslagene, siges det: et tomt felt ville ligne »ingen uenighed« (#860 R39-12).
    Promise.all([
      fetchForaeldreSlot(personId),
      fetchBarnFamilie(personId),
      Promise.all(sammeSom.filter((l) => l.modpartId !== personId).map((l) => fetchBarnFamilie(l.modpartId).then((f) => f ? { fraId: l.modpartId, fam: f } : null))),
    ]).then(([s, f, rs]) => {
      if (!alive) return;
      setSlot(s); setEgen(f); setRivaler(rs.filter((r): r is { fraId: string; fam: BarnFamilie } => r != null));
    }).catch((e) => { console.warn('[redaktion] forældre kunne ikke hentes:', e); if (alive) setFejl(true); });
    return () => { alive = false; };
  }, [personId, reloadKey, sammeSom]);
  // Genindlæs først når skrivningen er afsluttet (run afventes) — ingen gæt-timer på skrive-latens.
  const genindlaes = () => setReloadKey((k) => k + 1);
  const vaelg = async (assertionId: number) => {
    const res = await run({ art: 'vaelgForaeldre', subjektType: 'person', subjektId: personId, payload: { assertionId, konfidens } }, 'Vælg forældrefamilie');
    if (res && !res.dryRun) genindlaes();
  };
  const importer = async (fam: BarnFamilie) => {
    const res = await run({ art: 'foraeldrePaastand', subjektType: 'person', subjektId: personId,
      payload: { barnId: personId, familyId: fam.familyId, sourceId: fam.sourceId ?? undefined, citat: fam.udgave ? `Importeret fra ${fam.udgave} (samme_som)` : undefined } }, 'Importér forældre-påstand');
    if (res && !res.dryRun) genindlaes();
  };
  if (fejl || koblinger === 'fejl') {
    return <HentFejlLinje onProevIgen={() => { if (koblinger === 'fejl') hentKoblinger(); if (fejl) genindlaes(); }} style={{ marginTop: 14 }}>Kunne ikke hente, om kilderne er uenige om forældrene.</HentFejlLinje>;
  }
  if (koblinger === 'igen' || (slot === undefined && reloadKey > 0)) return <div style={{ marginTop: 14, fontSize: 13, color: T.inkMuted }}>Henter forældre…</div>;
  const kendteFams = new Set((slot?.paastande ?? []).map((p) => p.familyId));
  // Kun ægte tværudgave-rivaler: anden familie end personens egen, ikke allerede på slottet, OG en
  // anden KILDE (samme_som dækker også within-udgave-dubletter → ellers evidens-teater). Kræver at
  // personens egen fødselsfamilie er kendt (ellers kan tværudgave ikke verificeres → intet tilbydes).
  const importable = (egen && egen.sourceId != null) ? rivaler.filter((r) =>
    r.fam.familyId !== egen.familyId && !kendteFams.has(r.fam.familyId) && r.fam.sourceId != null && r.fam.sourceId !== egen.sourceId) : [];
  if ((!slot || slot.paastande.length === 0) && importable.length === 0) return null; // intet at vise
  const omstridt = slot?.status === 'omstridt' || (slot?.paastande.length ?? 0) > 1;
  return (
    <div style={{ marginTop: 14, border: `1px solid ${omstridt ? 'rgba(136,26,51,.35)' : 'rgba(34,31,26,.14)'}`, borderRadius: 11, padding: '12px 14px', background: omstridt ? '#faf1dc' : T.surfaceGround }}>
      <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.12em', textTransform: 'uppercase', color: omstridt ? T.bordeaux : T.goldInk, marginBottom: 8 }}>
        Forældrefamilie{omstridt ? ' · konkurrerende påstande' : ''}
      </div>
      {(slot?.paastande ?? []).map((pp) => (
        <div key={pp.assertionId} style={{ display: 'flex', alignItems: 'center', gap: 8, padding: '7px 0', borderTop: `1px dashed ${T.line}` }}>
          <span style={{ fontFamily: T.mono, fontSize: 10, color: T.inkMuted, background: T.surfaceSunken, borderRadius: 5, padding: '3px 7px', whiteSpace: 'nowrap' }}>{pp.udgave ?? 'redaktionel'}</span>
          <div style={{ flex: 1, fontSize: 13.5, color: T.inkSecondary }}>
            {pp.foraeldre.map((f) => f.navn).join(' & ') || '(ukendt familie)'}
            {pp.sideTrykt ? <span style={{ color: T.inkMuted }}> · s. {pp.sideTrykt}</span> : null}
            {pp.valgt ? <span style={{ color: T.bordeaux, fontWeight: 600 }}> · ✓ valgt</span> : null}
          </div>
          {pp.valgt ? null : (
            <div onClick={() => vaelg(pp.assertionId)} style={{ fontSize: 13, fontWeight: 600, color: '#fff', background: T.bordeaux, borderRadius: 7, padding: '6px 12px', cursor: 'pointer', whiteSpace: 'nowrap' }}>Vælg denne</div>
          )}
        </div>
      ))}
      {/* §6 trin (a): importér en samme_som-linket persons (anden udgaves) forældre som rival-påstand */}
      {importable.map((r) => (
        <div key={r.fraId} style={{ display: 'flex', alignItems: 'center', gap: 8, padding: '7px 0', borderTop: `1px dashed ${T.line}` }}>
          <span style={{ fontFamily: T.mono, fontSize: 10, color: T.goldInk, background: T.surfaceSunken, borderRadius: 5, padding: '3px 7px', whiteSpace: 'nowrap' }}>{r.fam.udgave ?? 'anden udgave'}</span>
          <div style={{ flex: 1, fontSize: 13.5, color: T.inkMuted }}>{r.fam.foraeldre.map((f) => f.navn).join(' & ') || '(ukendt familie)'}</div>
          <div onClick={() => importer(r.fam)} style={{ fontSize: 13, fontWeight: 600, color: T.bordeaux, border: '1px solid rgba(136,26,51,.3)', borderRadius: 7, padding: '6px 12px', cursor: 'pointer', whiteSpace: 'nowrap' }}>Importér som påstand</div>
        </div>
      ))}
      {omstridt && (
        <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginTop: 9 }}>
          <span style={{ fontSize: 12.5, color: T.inkMuted }}>Tillid ved valg:</span>
          <select value={konfidens} onChange={(e) => setKonfidens(e.target.value)} style={{ fontFamily: T.sans, fontSize: 13, padding: '5px 8px', borderRadius: 7, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink }}>
            {['sikker', 'sandsynlig', 'formodet', 'omstridt'].map((k) => <option key={k} value={k}>{k}</option>)}
          </select>
        </div>
      )}
    </div>
  );
}
