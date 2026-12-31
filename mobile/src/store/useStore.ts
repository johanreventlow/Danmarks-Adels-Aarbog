// Global app-store (Zustand). Holder data-laget (model + aux) og app-tilstand der IKKE er
// navigation (Expo Router styrer ruter): fokus, visning, aktiv linje, "mig", slægtskab,
// søge-/bladre-tilstand. buildModel kaldes eksplicit her efter load (advisor 2026-06-23).
import { hjemMaal, traeSlot } from '@/data/hjem';
import { findSlaegt, SLAEGTER, slaegtslag, slaegtsmodel, STANDARD_SLAEGT, type Slaegt } from '@/data/slaegter';
import AsyncStorage from '@react-native-async-storage/async-storage';
import type { AuthChangeEvent, Session } from '@supabase/supabase-js';
import { create } from 'zustand';
import { hentVaabenLag, loadFromSupabase, type Klient } from '../data/load';
import { medVaabenLag } from '../data/vaabenGenhent';
// Statisk (tidl. dynamisk `await import`): supabase-klienten indlæses alligevel allerede statisk via
// data/load, så den dynamiske import sparede intet — og jest (uden vm-modules) kan ikke køre den,
// hvilket gjorde logout-/login-forløbene utestbare (C8-generationsværnet).
import { fetchProfile, signIn, signOut, type Rolle } from '../lib/auth';
import { supabase, sessionsloesKlient } from '../lib/supabase';
import { laesKopi, sletKopi } from '../data/lokalKopi/lager';
import type { LokalKopi } from '../data/lokalKopi/format';
import { hentetUdenBio } from '../data/lokalKopi/foraeldet';
import { haandterFriskResultat, lavRedaktoerKopi, nySeq } from '../data/lokalKopi/skriver';
import { buildSnapPath, type ForaeldreValg } from '../data/selectors';
import { anvendHandling, type Handling, type NavTilstand } from '../data/navigation';
import { taelVisningskanter } from '../data/foraeldreSider';
import { parseSporLinje, type SporLinje } from '../data/sporLinje';
import { buildModel, EMPTY_GEO, noterSenestSet, parseSenestSet, rydPreviewSammeSomCache, SlaegtKanIkkeBruges, slaegtensStamfader, vaelgStartFokus, type GenCoord, type ParentsUnknown } from '@daa/core';
import type { FeedPinInput, HaendelserBy, LivsdatoBy, StorieBy } from '@daa/feed';
import type { Aux, Geo, Model } from '../data/types';

const ME_KEY = 'daa_me_id';
const ME_ROLLE_KEY = 'daa_me_rolle';
let meGeneration = 0;
// Valg truffet, mens den lokale kopi vises (setMe gemmer ikke i kopifasen). Uafhængig af load(), så det overlever
// »Prøv igen«/genhentFrisk; ryddes ved overgangen og ved identitetsskift (saetAuth).
let migValgIKopi: { id: string | null; rolle: 'mig' | 'forfar' } | null = null;
// En geo-flade har bedt om geo i kopifasen (loadGeo() med source 'cache'): først da hentes det friske geo straks
// ved overgangen — ellers forbliver geo lazy (review 27 P3).
let geoOenskeIKopi = false;
// Måling (lokal kopi, Task 12): appprocessens nulpunkt, sat da butikken indlæses ved start.
export const appStartMs = Date.now();
// En geo-bestilling gælder den indlæsningsgeneration, hvor loadGeo blev kaldt.
const geoBestilteGen = new Set<number>();
const intetGemtMe = { meId: null, meRolle: 'mig' as const };

async function laesGemtMe(): Promise<Pick<State, 'meId' | 'meRolle'> | null> {
  try {
    const [[, meId], [, rolle]] = await AsyncStorage.multiGet([ME_KEY, ME_ROLLE_KEY]);
    return meId ? { meId, meRolle: rolle === 'forfar' ? 'forfar' : 'mig' } : intetGemtMe;
  } catch {
    return null;
  }
}
// Stamtræets fokus (spec 2026-11-29-stamtrae-fokus): seneste fokus og »Senest set«, kun lokalt på enheden.
const FOKUS_KEY = 'daa_trae_fokus';
const SENEST_KEY = 'daa_senest_set';
// Mands- eller kvindelinje i Slægt, kun lokalt på enheden og uafhængigt af login.
const SPOR_LINJE_KEY = 'daa_spor_linje';
type FokusLager = { fokus: string | null; senest: string[]; sporLinje: SporLinje };
async function laesFokusLager(): Promise<FokusLager> {
  try {
    const [fokus, senest, sporLinje] = await Promise.all([
      AsyncStorage.getItem(FOKUS_KEY),
      AsyncStorage.getItem(SENEST_KEY),
      // Egen catch: en fejl på linjens nøgle må ikke koste fokus og »Senest set«.
      AsyncStorage.getItem(SPOR_LINJE_KEY).then(parseSporLinje).catch((): SporLinje => 'mand'),
    ]);
    return { fokus, senest: parseSenestSet(senest), sporLinje };
  } catch {
    return { fokus: null, senest: [], sporLinje: 'mand' };
  }
}

// Lazy geo-kæde (review 27 P3): loadFromSupabase() vedhæfter en loadGeo-closure (kapslet
// facts/estates/places/persons/unions/canonicalIdById) i stedet for at bygge Geo eagerly.
// Stashet i en modul-ref (ikke i store-state) — den er ikke render-relevant og skal blot
// overleve mellem load() og et senere loadGeo()-kald. null uden friske data.
// Pause før load() prøver igen (testene sætter den ikke; se useStore.load).
export const LOAD_RETRY_MS = 1500;
// Tidsindstillinger, som tests kan sætte ned: pause før genforsøg, og hvor længe fejlvejen højst venter på kopilæsningen.
export const loadTiming = { retryMs: LOAD_RETRY_MS, kopiVentMs: 2000, langsomtMs: 10_000 };
// Øvre grænse for bio-hentningen i baggrunden (prod 25/11: ~10 s over hotspot).
export const BIOS_FRIST_MS = 45_000;

let stashedLoadGeo: (() => Promise<Geo>) | null = null;

// Ren kopi: stempler biografier ind i en NY persons-liste/byId; resten af modellen (indexes osv.) røres ikke.
// Personer uden en frisk bio beholder deres bio, medmindre det er bekræftet, at den er fjernet.
export function withBios(model: Model, bioBy: Record<string, string>, ryddes?: ReadonlySet<string>): Model {
  const persons = model.persons.map((p) => {
    const bio = ryddes?.has(p.id) ? '' : bioBy[p.id] || p.bio;
    return bio === p.bio ? p : { ...p, bio };
  });
  const byId: Model['byId'] = {};
  for (const p of persons) byId[p.id] = p;
  return { ...model, persons, byId };
}
// Som withBios, men personer uden post i bioBy får bio '' (komplet hentning: en trukket bio må ikke blive stående).
export function withAlleBios(model: Model, bioBy: Record<string, string>): Model {
  const persons = model.persons.map((p) => ({ ...p, bio: bioBy[p.id] ?? '' }));
  const byId: Model['byId'] = {};
  for (const p of persons) byId[p.id] = p;
  return { ...model, persons, byId };
}
// Generations-tæller (dual-review-fund, Codex 2026-07-14): hver load() bumper den. loadGeo()
// fanger sin generation og dropper sit resultat hvis en reload har skiftet den imens — ellers
// kan en gammel (stadig-pending) geo-hentning lande sidst og overskrive den NYE models geo.
let geoGeneration = 0;
// Samme værn for redaktions-modellen: hver ny indlæsning, logout og brugerskift bumper tælleren,
// og et loadRedaktionModel-svar (succes ELLER fejl) lander kun, hvis tælleren er uændret siden
// kaldet startede. Ellers kan et igangværende kald lægge den forrige brugers model tilbage efter
// logout, og to tvungne reloads der slutter i omvendt rækkefølge kan efterlade den ældste model.
let redaktionGeneration = 0;
// Nulstil redaktions-slicen og kassér alle igangværende indlæsninger. Status → 'idle' (ikke
// 'loading'), så redaktion/_layout's effekt kan starte en ny indlæsning for den aktuelle bruger.
const nulstilRedaktion = () => {
  redaktionGeneration++;
  rydPreviewSammeSomCache(); // fold-prognosen holder ellers fast i den forrige brugers rå personsæt (#763)
  return { redaktionModel: null, redaktionAux: null, redaktionUfuldstaendig: false, redaktionStatus: 'idle' as const };
};

// Sessionsgeneration (review 37 W5, spejl af web's sessGenRef, 3eb6fb3e/7ad2032f): login, logout, hydrateAuth og
// auth-events fra Supabase (udløb, mislykket token-fornyelse, brugerskift) tæller op. Et login- eller rolleopslag, der
// lander efter et skift, er forældet og kasseres — ellers kan et sent svar lægge en tidligere brugers rolle tilbage.
let sessionGeneration = 0;
// Eget login i gang: dets SIGNED_IN-event må ikke ligne et brugerskift. Bruger-id fra auth-events, der kom imens
// (undefined = intet event), så doSignIn kan afvise sit svar, hvis en ANDEN bruger nåede at logge ind (web fb32dc11).
let loginIgang = false;
let loginEventBruger: string | null | undefined;
// Udlogget tilstand: session, rolle og redaktions-slicen ryddes i ét skridt.
const udlogget = () => ({
  session: null, rolle: 'medlem' as const, reventlowPersonId: null, rolleFejl: null, ...nulstilRedaktion(),
});

// Læsermodellens indlæsningsgeneration (review 37 M5, spejl af web's loadGenRef): hver load() og hver nulstilling ved
// identitetsskift tæller op, og et svar (live, genforsøg eller fejl) lander kun, hvis tælleren er uændret. Ellers kan
// en indlæsning startet under redaktørens session lande efter logout og lægge levende personer tilbage.
let loadGeneration = 0;
// Generationen for den igangværende friske hentning (null = ingen). Vagten mod dobbeltkald er
// `friskGen === loadGeneration`: et identitetsskift tæller loadGeneration op, så den gamle vagt ikke blokerer.
let friskGen: number | null = null;
// »Prøv igen« under en indlæsning, der trækker ud (#820, R38-14): et ekstra forsøg i SAMME load(), så generationen (og
// dermed værnet mod en gammel identitets svar) er urørt, og et sent svar på det første forsøg stadig kan bruges.
let nytForsoeg: (() => void) | null = null;
let langsomTimer: ReturnType<typeof setTimeout> | undefined;
function startLangsomTimer() {
  clearTimeout(langsomTimer);
  const gen = loadGeneration;
  langsomTimer = setTimeout(() => {
    if (gen === loadGeneration && useStore.getState().status === 'loading') useStore.setState({ langsomt: true });
  }, loadTiming.langsomtMs);
}
// Kører hent(); hvert kald af nytForsoeg starter hent() igen ved siden af. Første svar vinder; fejler kun, når alle er fejlet.
function hentMedForsoeg<T>(hent: () => Promise<T>): Promise<T> {
  const gen = loadGeneration;
  return new Promise<T>((resolve, reject) => {
    let iGang = 0;
    const start = () => {
      iGang++;
      hent().then(resolve, (e) => {
        if (--iGang === 0) reject(e);
        else if (gen === loadGeneration && useStore.getState().status === 'loading') useStore.setState({ langsomt: true }); // knappen igen med det samme
      });
    };
    nytForsoeg = start;
    start();
  });
}
// Gemt login-session? Læser supabase-js' egen lagernøgle direkte (ingen netværk, ingen tokenfornyelse — getSession()
// kan vente op til ~30 s på fornyelse). Enhver fejl eller tom værdi = ingen session.
async function harGemtSession(): Promise<boolean> {
  try {
    const key = (supabase?.auth as unknown as { storageKey?: string } | undefined)?.storageKey;
    if (!key) {
      if (typeof __DEV__ !== 'undefined' && __DEV__) console.warn('[useStore] den delte klient har ingen storageKey — antager ingen gemt session');
      return false;
    }
    const v = await AsyncStorage.getItem(key);
    return typeof v === 'string' && v.length > 0;
  } catch {
    return false;
  }
}
// Våbenlagets genhentning (genhentVaaben): tidspunkt for seneste forsøg og om et kald er undervejs.
const VAABEN_GENHENT_MS = 30_000;
let vaabenHentetVed = 0;
let vaabenHentning = false;
// Identiteten (bruger-id:rolle), læsermodellen hentes under. RLS afgør, hvilke personer (levende) modellen rummer.
const identitetAf = (session: Session | null, rolle: Rolle): string | null =>
  session?.user?.id ? `${session.user.id}:${rolle}` : null;
// Tom læsermodel: status 'idle', så load() starter igen, selv om en forældet indlæsning stadig er undervejs.
const tomLaesermodel = () => ({
  status: 'idle' as const, source: null, error: null, model: null, aux: null, geo: EMPTY_GEO, slaegter: SLAEGTER, slaegterFejl: false,
  geoLoading: false, geoLoaded: false, geoFejl: false, biosStatus: 'idle' as const, genCoordsByPerson: {}, parentsUnknownByPerson: {},
  livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [], canonicalIdById: {},
  friskFejl: false, kopiSkrevet: null, ditVenter: false, ufuldstaendig: false, langsomt: false,
});

// Fælles skrivevej for auth-tilstanden (spejl af web's brugerId-effekt i Folgesvend.tsx). Skifter den effektive
// identitet i forhold til den, læsermodellen er hentet under, ryddes modellen i SAMME set (den kan rumme redaktørens
// levende personer), og en ny indlæsning startes bagefter. TOKEN_REFRESHED o.l. for samme bruger og rolle rører intet.
// grundlag: opstartens første rolleopslag — den første indlæsning kører allerede med Supabases gemte session, så en
// ukendt identitet overtages uden ny indlæsning. identitet: overstyr (brugerskift, mens den nye rolle slås op).
function saetAuth(patch: Partial<State>, opt: { grundlag?: boolean; identitet?: string | null } = {}) {
  const s = useStore.getState();
  const ny = opt.identitet !== undefined
    ? opt.identitet
    : identitetAf(patch.session !== undefined ? patch.session : s.session, patch.rolle ?? s.rolle);
  const foer = s.modelIdentitet;
  // Bliver modellen stående, mens rollen bliver kendt, skifter kun, hvilke slægter brugeren kan se.
  const lag = s.model && patch.rolle !== undefined && patch.rolle !== s.rolle ? slaegtslag(s.model, s.aux, patch.rolle) : {};
  if (foer === ny || (foer === undefined && opt.grundlag)) {
    useStore.setState({ ...patch, ...lag, modelIdentitet: ny });
    if (!s.slaegtTraeKlar) useStore.getState().aabnSlaegtTrae(s.slaegtTraeSlug); // kan slægten ses nu, får den sit eget træ
    return;
  }
  loadGeneration++; // en igangværende indlæsning under den gamle identitet kasseres
  geoGeneration++; // ditto for igangværende geo- og bio-hentninger
  stashedLoadGeo = null; // den gamle closure rummer den gamle models personer
  migValgIKopi = null; // et valg i kopifasen tilhører den gamle identitet
  geoOenskeIKopi = false;
  useStore.setState({ ...patch, ...tomLaesermodel(), modelIdentitet: ny });
  void useStore.getState().load();
}

export type LoadStatus = 'idle' | 'loading' | 'ready' | 'error';
// Biografierne hentes i baggrunden efter load() (data/load.ts's loadBios). 'fejl' = ingen bidder lykkedes;
// 'delvis' = nogle bidder ramte gæsteloftet, resten er stemplet ind.
export type BiosStatus = 'idle' | 'loading' | 'komplet' | 'delvis' | 'fejl';
export type DataSource = 'live' | 'cache' | null;
// Ægte data (frisk eller lokal kopi).
export const harRigtigeData = (s: Pick<State, 'source'>) => s.source === 'live' || s.source === 'cache';
export type Visning = 'familie' | 'generationer' | 'slaegtled';
export type BrowseSort = 'alpha' | 'born';
export type TraeNoegle = 'dit' | 'slaegt';
export type MeRolle = 'mig' | 'forfar';

export type TraeTilstand = {
  focusId: string | null;
  visning: Visning;
  activeLinje: string | null;

  // Variant B (bidirektionelle kolonner: fast anker + aner/efterkommere-drill) + C (slægtsspor-snap)
  anchorId: string | null;
  up: string[];
  down: string[];
  snapPath: string[];
  snapDepth: number;
  senestSet: string[];
  // Valgt forælder pr. barn i Generationer (#715); huskes pr. træ.
  foraeldreValg: ForaeldreValg;
  // Mandslinje eller kvindelinje i Slægt; Slægtens stamtræ står altid i mandslinjen.
  sporLinje: SporLinje;
};

// Slægtens stamtræ viser kun Aarbogen (visning 'slaegtled', #714); Dit stamtræ starter i Familie.
const tomtTrae = (visning: Visning = 'familie'): TraeTilstand => ({
  focusId: null, visning, activeLinje: null, anchorId: null,
  up: [], down: [], snapPath: [], snapDepth: 0, senestSet: [], foraeldreValg: {},
  sporLinje: 'mand',
});

function traeMedStart(model: Model, focusId: string, rootId: string, sporLinje: SporLinje): TraeTilstand {
  const snap = buildSnapPath(model, focusId, rootId, sporLinje);
  return { ...tomtTrae(), focusId, anchorId: focusId, snapPath: snap.path, snapDepth: snap.depth, sporLinje };
}

// __DEV__-diagnose (#715): antal børn med visningskant. Kan ikke tælles i databasen (family_member_en_foedselsfamilie
// tillader én barn-række pr. person); ekstra kanter opstår først i klientens collapseSameAs.
function logVisningskanter(model: Model) {
  if (typeof __DEV__ === 'undefined' || !__DEV__ || (process.env.JEST_WORKER_ID !== undefined && !(globalThis as { __LOG_VISNINGSKANTER__?: boolean }).__LOG_VISNINGSKANTER__)) return;
  try {
    console.log(`[useStore] ${taelVisningskanter(model)} børn med visningskant i modellen`);
  } catch { /* kun diagnose: må aldrig vælte indlæsningen */ }
}

// Slægtens stamtræ starter hos slægtens egen stamfader; med én synlig slægt som før.
const stamfaderI = (model: Model, slaegter: readonly Slaegt[], slug: string) => slaegtensStamfader(slaegtsmodel(model, slaegter, slug));
const slaegtTrae = (model: Model, slaegter: readonly Slaegt[], slug: string, rootId: string): TraeTilstand => ({
  ...traeMedStart(model, stamfaderI(model, slaegter, slug) ?? rootId, rootId, 'mand'), visning: 'slaegtled',
});

// Er træet slægtens eget? Kendes slægten ikke, eller har modellen ingen af dens personer (telefonens kopi), viser det Reventlows.
const harSlaegtTrae = (model: Model, slaegter: readonly Slaegt[], slug: string) =>
  !!findSlaegt(slug, slaegter) && slaegtsmodel(model, slaegter, slug).persons.length > 0;

function startTraeer(s: State, model: Model, slaegter: readonly Slaegt[], rootId: string, lager: FokusLager, meId: string | null) {
  const stamfader = stamfaderI(model, slaegter, STANDARD_SLAEGT) ?? rootId;
  const kanon = (id: string | null) => (id ? model.canonicalIdById?.[id] ?? id : null);
  // Ukendte id'er (fx en levende efter log-ud) springes over. Fokus, anker og spor starter samme sted.
  const start = vaelgStartFokus(
    [kanon(lager.fokus), kanon(meId), stamfader, rootId],
    (id) => !!model.byId[id],
  ) ?? rootId;
  const { activeLinje } = s.aktivtTrae === 'dit' ? s : s.traeer.dit;
  // Det gemte linjevalg bruges højst én gang pr. appstart; et valg, læseren nåede at træffe først, vinder.
  const sporLinje = s.sporLinjeAfgjort ? traeSlot(s, 'dit').sporLinje : lager.sporLinje;
  const dit = { ...traeMedStart(model, start, rootId, sporLinje), activeLinje, senestSet: lager.senest };
  const slaegt = slaegtTrae(model, slaegter, s.slaegtTraeSlug, rootId);
  return { ...dit, aktivtTrae: 'dit' as const, traeer: { dit, slaegt }, slaegtTraeKlar: harSlaegtTrae(model, slaegter, s.slaegtTraeSlug), sporLinjeAfgjort: true };
}

// Overgangen kopi → frisk (Task 7b): hvert træ beholdes, hvis dets fokus, anker og spor (efter kanonisering gennem den friske
// model) findes i den; ellers falder det tilbage til startTraeer. ditVenter gør kun Dit stamtræ ugyldigt (gemt fokus/»mig«
// findes nu), så en læser på Slægtens stamtræ bliver, hvor hun er (aktivtTrae uændret). Rører aldrig loadEpoch.
function overgangsTraeer(foer: State, model: Model, slaegter: readonly Slaegt[], rootId: string, lager: FokusLager, meId: string | null, canon: Record<string, string>): Partial<State> {
  const kan = (id: string) => canon[id] ?? id;
  const gyldig = (t: TraeTilstand) =>
    [t.focusId, t.anchorId, ...t.snapPath, ...t.up, ...t.down].every((id) => !id || !!model.byId[kan(id)]);
  // traeSlot giver hele staten for det aktive træ: udtræk kun træfelterne.
  const slot = (t: TraeNoegle): TraeTilstand => {
    const { focusId, visning, activeLinje, anchorId, up, down, snapPath, snapDepth, senestSet, foraeldreValg, sporLinje } = traeSlot(foer, t);
    return { focusId, visning, activeLinje, anchorId, up, down, snapPath, snapDepth, senestSet, foraeldreValg, sporLinje };
  };
  // Et fokus, der er slået sammen i den friske model, følges til den kanoniske person (stien genopbygges).
  const kanoniser = (t: TraeTilstand): TraeTilstand => {
    const andet = [t.focusId, t.anchorId, ...t.snapPath, ...t.up, ...t.down].some((id) => !!id && kan(id) !== id);
    if (!andet || !t.focusId) return t;
    // Kun fokus, anker og spor erstattes; visning, »senest set«, linje og forældrevalg er læserens egne.
    const { focusId, anchorId, up, down, snapPath, snapDepth } = traeMedStart(model, kan(t.focusId), rootId, t.sporLinje);
    return { ...t, focusId, anchorId, up, down, snapPath, snapDepth };
  };
  const dit = slot('dit');
  const slaegt = slot('slaegt');
  const ditOk = !foer.ditVenter && gyldig(dit);
  const slaegtOk = foer.slaegtTraeKlar && gyldig(slaegt);
  if (ditOk && slaegtOk && ![dit, slaegt].some((t) => kanoniser(t) !== t)) return {};
  const ny = ditOk && slaegtOk ? null : startTraeer(foer, model, slaegter, rootId, lager, meId);
  const nyDit = ditOk ? kanoniser(dit) : (ny as NonNullable<typeof ny>).traeer.dit;
  const nySlaegt = slaegtOk ? kanoniser(slaegt) : (ny as NonNullable<typeof ny>).traeer.slaegt;
  const aktivt = foer.aktivtTrae === 'dit' ? nyDit : nySlaegt;
  return { ...aktivt, traeer: { dit: nyDit, slaegt: nySlaegt }, slaegtTraeKlar: ny?.slaegtTraeKlar ?? foer.slaegtTraeKlar };
}

// Tilstanden for en model bygget af den lokale kopi (Task 6b): som live-grenen i load(), men source 'cache'. Skriver aldrig
// kopien tilbage. ditVenter: første startkandidat (gemt fokus, ellers »mig«) findes ikke i kopien → Dit stamtræ venter på frisk.
function kopiPatch(foer: State, kopi: LokalKopi, lager: FokusLager, gemtMe: Pick<State, 'meId' | 'meRolle'>, friskFejl: boolean): Partial<State> {
  const d = kopi.data;
  const model: Model = {
    ...buildModel(d.db), ...d.udgaveLag,
    canonicalIdById: d.canonicalIdById, parentsUnknownByPerson: d.parentsUnknownByPerson ?? {},
  };
  for (const [canon, prov] of Object.entries(d.mergedFrom)) {
    if (model.byId[canon]) model.byId[canon].mergedFrom = prov;
  }
  const { model: medBio, slaegter, slaegterFejl } = slaegtslag(withBios(model, d.bioBy ?? {}), d.aux, foer.rolle);
  const { meId, meRolle } = gemtMe;
  const kanon = (id: string | null) => (id ? d.canonicalIdById[id] ?? id : null);
  const kanoniskMe = kanon(meId);
  const foerste = kanon(lager.fokus) ?? kanoniskMe;
  return {
    status: 'ready',
    source: 'cache',
    error: null,
    friskFejl,
    ufuldstaendig: false,
    kopiSkrevet: kopi.skrevet,
    ditVenter: foerste !== null && !medBio.byId[foerste],
    model: medBio,
    slaegter,
    slaegterFejl,
    aux: d.aux,
    geo: d.geo ?? EMPTY_GEO,
    geoLoading: false,
    geoLoaded: d.geo !== null,
    geoFejl: false,
    biosStatus: 'komplet',
    loadEpoch: foer.loadEpoch + 1,
    genCoordsByPerson: d.genCoordsByPerson ?? {},
    parentsUnknownByPerson: d.parentsUnknownByPerson ?? {},
    livsdatoBy: d.livsdatoBy ?? {},
    haendelserBy: d.haendelserBy ?? {},
    storieBy: d.storieBy ?? {},
    feedPins: d.feedPins ?? [],
    rootId: d.rootId,
    ...startTraeer(foer, medBio, slaegter, d.rootId, lager, kanoniskMe),
    ...sammeValg(foer, d.canonicalIdById),
    canonicalIdById: d.canonicalIdById,
    meId: kanoniskMe,
    meRolle,
    ditStartId: gyldigtIdIModel(foer.ditStartId, medBio),
    ditTilId: gyldigtDitTil(foer, medBio),
  };
}

export type State = TraeTilstand & {
  status: LoadStatus;
  source: DataSource;
  error: string | null;
  model: Model | null; // som brugeren må se den (data/slaegter.ts)
  slaegter: readonly Slaegt[]; // de slægter, brugeren kan se; kun standardslægten, til listen er hentet
  slaegterFejl: boolean; // listen kunne ikke hentes: kun standardslægten vises
  slaegtTraeKlar: boolean; // træet er bygget af slægtens egne personer; ellers bygges det igen, når de er hentet eller kan ses
  slaegtTraeSlug: string; // den slægt, hvis stamtræ »Slægtens stamtræ« viser
  aux: Aux | null;
  geo: Geo; // kortpunkter (godskort/livskort/overblik/nærhed); EMPTY_GEO indtil load ELLER loadGeo()
  // Lazy geo-kæde (review 27 P3, mobil-pendant til web's Folgesvend.tsx): place+fact hentes ikke
  // ved cold-start (se data/load.ts's loadGeo). geoLoading er kort-fladernes loading-affordance;
  // geoLoaded er once-guarden (spejler web's geoRequestedRef — en ref, ikke indhold, så et reelt
  // tomt resultat ikke udløser genforsøg ved hver mount).
  geoLoading: boolean;
  geoLoaded: boolean;
  geoFejl: boolean;
  biosStatus: BiosStatus;
  // Lokal kopi (Task 6b): den friske hentning fejlede, mens kopien vises; kopiens skrivetidspunkt; Dit stamtræ venter på
  // frisk hentning, fordi gemt fokus/»mig« ikke findes i kopien; fornyetEpoch tælles op af den stille overgang (Task 7a).
  friskFejl: boolean;
  // #444 §3: det viste friske svar mangler oplysninger, der ikke kunne hentes. Altid false for en kopi.
  ufuldstaendig: boolean;
  langsomt: boolean; // indlæsningen har varet længere end loadTiming.langsomtMs
  kopiSkrevet: number | null;
  ditVenter: boolean;
  fornyetEpoch: number;
  // Tælles op ved hver ny model, men ikke ved fejl eller når biografierne stemples ind: forsiden starter sin strøm
  // forfra på en ny indlæsning (fx »Prøv igen« efter en fejl), og genoptager blot, når biografierne kommer.
  loadEpoch: number;
  // Generations-koordinater pr. kanonisk person-id (Task C1's hul-reparation); {} indtil load.
  genCoordsByPerson: Record<string, GenCoord[]>;
  // Marker-gatet "forældre ukendt" pr. kanonisk person-id (grad + proveniens); {} indtil load.
  parentsUnknownByPerson: Record<string, ParentsUnknown>;
  // Strukturerede fødsels-/dødsdatoer pr. kanonisk person-id, til dag-præcise feed-kort
  // (fase1-design.md §6.1); {} indtil load.
  livsdatoBy: LivsdatoBy;
  // Narrativ-hændelser til arkiv-/hændelseskort; {} indtil load.
  haendelserBy: HaendelserBy;
  // Publicerede minihistorier + redaktionel feed-kurering; tomme værdier degraderer til fase 2.
  storieBy: StorieBy;
  feedPins: FeedPinInput[];

  rootId: string | null;
  aktivtTrae: TraeNoegle;
  // Øjebliksbilleder. Det aktive træs aktuelle felter ligger direkte på State.
  traeer: Record<TraeNoegle, TraeTilstand>;

  meId: string | null;
  meRolle: MeRolle;
  // Start og mål for sammenligningen hører kun til Dit stamtræ og gemmes ikke på enheden.
  ditStartId: string | null; // null følger meId
  ditTilId: string | null;
  ditTilLink: string | null; // råt linkmål, også når det mangler i modellen
  ditSammenlignAaben: boolean;
  ditSammenlignPause: { trinId: string; scrollY: number; fase: 'lukker' | 'profil' } | null;
  ditCentrerTaeller: number;
  ditVistUdefra: boolean;
  relA: string | null;
  relB: string | null;

  // Linjevalget er afgjort i denne appstart (læst fra enheden eller valgt af læseren); derefter gælder storens værdi.
  sporLinjeAfgjort: boolean;

  // samme_som-collapse: ethvert medlems-id → kanonisk id (alias-resolution i ruter/fokus/mig).
  canonicalIdById: Record<string, string>;

  // Identiteten (bruger-id:rolle eller null), læsermodellen er hentet under; undefined = endnu ukendt (opstart).
  // Vedligeholdes af auth-skrivevejen (saetAuth) — redigér ikke direkte.
  modelIdentitet: string | null | undefined;

  // Auth-slice
  session: import('@supabase/supabase-js').Session | null;
  rolle: import('./../lib/auth').Rolle;
  reventlowPersonId: string | null;
  // Review 37 W6: sat når rolleopslaget fejlede ved app-start (sessionen beholdes, rollen er ukendt).
  rolleFejl: string | null;
  dryRun: boolean;
  showAnnotations: boolean;

  // Søg/bladr (§9.1)
  query: string;
  browseSort: BrowseSort;
  activeLetter: string | null;

  // actions
  load: () => Promise<void>;
  // »Prøv igen«, mens den lokale kopi vises: starter kun en ny frisk hentning (kopien, træerne og loadEpoch røres ikke).
  // No-op, når en frisk hentning for den aktuelle generation allerede kører, eller kopien ikke vises.
  genhentFrisk: () => Promise<void>;
  proevIgen: () => void; // »Prøv igen«, mens status er 'loading' (langsomt)
  loadGeo: () => Promise<void>;
  genhentGeo: () => Promise<void>;
  // Henter kun slægtens og linjernes våben igen (data/vaabenGenhent.ts), så ændringer i redaktionen ses uden genstart.
  // Højst én gang pr. VAABEN_GENHENT_MS, medmindre tving er sat (træk-for-at-opdatere).
  genhentVaaben: (opt?: { tving?: boolean }) => Promise<void>;
  canonicalId: (id: string) => string; // resolv et (evt. alias-)id til dets kanoniske
  hydrateMe: () => Promise<void>;
  setMe: (id: string | null, rolle?: MeRolle) => Promise<void>;
  setDitStart: (id: string | null) => void;
  setDitTil: (id: string | null) => void;
  setDitSammenlignAaben: (aaben: boolean) => void;
  aabnDitSammenlignFraLink: (til: string) => void;
  pauseDitSammenlign: (trinId: string, scrollY: number) => void;
  markerDitSammenlignProfil: () => void;
  genoptagDitSammenlign: () => void;
  rydDitSammenlignPause: () => void;
  visTilITraeet: (id: string) => void;
  markerDitVistUdefra: () => void;
  aktiverTrae: (noegle: TraeNoegle) => void;
  aabnSlaegtTrae: (slug: string) => void;
  forladTrae: (trae: TraeNoegle) => void;
  gaaHjem: (trae: TraeNoegle) => void;
  gaaTil: (id: string, trae?: TraeNoegle) => void;
  setFocus: (id: string, trae?: TraeNoegle, opts?: { noter?: boolean; nulstilValg?: boolean }) => void;
  setVisning: (v: Visning, trae?: TraeNoegle) => void;
  selectAncestor: (depth: number, id: string) => void;
  selectDescendant: (depth: number, id: string) => void;
  moveSnapGen: (delta: number) => void;
  moveSnapSib: (delta: number, opts?: { aktivt?: boolean }) => void;
  vaelgForaelder: (barn: string, foraelder: string) => void;
  setSporLinje: (l: SporLinje) => void;
  udfoerHandling: (h: Handling) => boolean;
  noterSet: (id: string, trae?: TraeNoegle) => void;
  snapOpenId: () => string | null;
  pickLinje: (linje: string, headId: string | null) => void;
  clearLinje: () => void;
  setQuery: (q: string) => void;
  setBrowseSort: (s: BrowseSort) => void;
  setActiveLetter: (l: string | null) => void;
  setRelA: (id: string) => void;
  setRelB: (id: string) => void;

  // Redaktion-model-slice (adskilt fra publikums-model — ingen GDPR-læk)
  redaktionModel: import('../data/types').Model | null;
  redaktionAux: import('../data/types').Aux | null;
  redaktionUfuldstaendig: boolean; // nogle af redaktionens lister kunne ikke hentes og er tomme (som `ufuldstaendig`)
  redaktionStatus: 'idle' | 'loading' | 'ready' | 'error';
  // Svaret siger, hvad der skete: 'fejl' kræver en besked, når en model bliver stående (se genindlaesRedaktion);
  // 'afbrudt' = logout, brugerskift eller en nyere hentning overtog.
  loadRedaktionModel: (force?: boolean) => Promise<'ok' | 'fejl' | 'afbrudt'>;

  // Auth actions
  doSignIn: (email: string, password: string) => Promise<void>;
  doSignOut: () => Promise<void>;
  hydrateAuth: () => Promise<void>;
  haandterAuthEvent: (event: AuthChangeEvent, session: Session | null) => void;
  setDryRun: (v: boolean) => void;
  setShowAnnotations: (v: boolean) => void;
};

function noterUdgaaendeFokus(state: State, trae: TraeNoegle) {
  const { focusId, visning } = traeSlot(state, trae);
  if (visning !== 'familie' && focusId && state.model?.byId[state.canonicalId(focusId)]) {
    state.noterSet(focusId, trae);
  }
}

/** Årsagen, når databasen ikke kan svare denne udgave af appen. HentFejl viser den i stedet for rådet om at tjekke nettet. */
export const SKAL_OPDATERES = 'Appen skal opdateres.';
const erForGammel = (e: unknown) => e instanceof SlaegtKanIkkeBruges && e.sikkert;

// PostgREST-fejl er rene objekter ({code, message}); String(e) ville give »[object Object]«.
function fejlTekst(e: unknown): string {
  if (erForGammel(e)) return SKAL_OPDATERES;
  return e instanceof Error ? e.message
    : typeof e === 'object' && e !== null && typeof (e as { message?: unknown }).message === 'string'
      ? `${(e as { code?: string }).code ?? ''} ${(e as { message: string }).message}`.trim()
      : JSON.stringify(e) ?? String(e);
}

export const useStore = create<State>((set, get) => ({
  status: 'idle',
  source: null,
  error: null,
  model: null,
  slaegter: SLAEGTER,
  slaegterFejl: false,
  slaegtTraeSlug: STANDARD_SLAEGT,
  slaegtTraeKlar: true,
  aux: null,
  geo: EMPTY_GEO,
  geoLoading: false,
  geoLoaded: false,
  geoFejl: false,
  biosStatus: 'idle',
  friskFejl: false,
  langsomt: false,
  ufuldstaendig: false,
  kopiSkrevet: null,
  ditVenter: false,
  fornyetEpoch: 0,
  loadEpoch: 0,
  genCoordsByPerson: {},
  parentsUnknownByPerson: {},
  livsdatoBy: {},
  haendelserBy: {},
  storieBy: {},
  feedPins: [],
  rootId: null,
  ...tomtTrae(),
  aktivtTrae: 'dit',
  traeer: { dit: tomtTrae(), slaegt: tomtTrae('slaegtled') },
  meId: null,
  meRolle: 'mig',
  ditStartId: null,
  ditTilId: null,
  ditTilLink: null,
  ditSammenlignAaben: false,
  ditSammenlignPause: null,
  ditCentrerTaeller: 0,
  ditVistUdefra: false,
  relA: null,
  relB: null,
  sporLinjeAfgjort: false,
  canonicalIdById: {},
  modelIdentitet: undefined,
  session: null,
  rolle: 'medlem',
  reventlowPersonId: null,
  rolleFejl: null,
  dryRun: true,
  showAnnotations: false,
  query: '',
  browseSort: 'alpha',
  activeLetter: null,
  redaktionModel: null,
  redaktionAux: null,
  redaktionUfuldstaendig: false,
  redaktionStatus: 'idle',

  load: async () => {
    // Dobbeltkald under samme identitet (»Prøv igen«, opstart) deles; et identitetsskift tæller loadGeneration op,
    // så den gamle friske hentnings vagt ikke blokerer den nye. Status 'idle' (tom læsermodel) åbner altid for ny load.
    if (friskGen !== null && friskGen === loadGeneration && get().status !== 'idle') return;
    const gen = ++loadGeneration; // bind svaret til DENNE indlæsning (se loadGeneration)
    // Skriveren kan stadig vente på bios fra en nylig indlæsning.
    for (const bestiltGen of geoBestilteGen) {
      if (bestiltGen < gen - 2) geoBestilteGen.delete(bestiltGen);
    }
    const meLaesning = meGeneration; // et »mig«-valg efter dette punkt (også i kopifasen) vinder over det gemte
    friskGen = gen;
    nytForsoeg = null; // en ældre indlæsnings forsøg må ikke startes herfra
    const skriverSeq = nySeq(); // løbenummer ved indlæsningens start (ældre resultater kan kun kassere)
    let kopiP: Promise<LokalKopi | null>;
    try {
      kopiP = Promise.resolve(laesKopi(Date.now())).catch(() => null);
    } catch {
      kopiP = Promise.resolve(null); // en synkron fejl må aldrig springe friskGen-oprydningen over
    }
    const identitet = get().modelIdentitet;
    // Vises kopien allerede (»Prøv igen« efter en fejl), bliver den stående; kun en frisk hentning startes.
    if (get().source === 'cache' && get().status === 'ready') set({ error: null, geoFejl: false });
    else { set({ status: 'loading', error: null, geoFejl: false, langsomt: false }); startLangsomTimer(); }
    const lagerP = laesFokusLager(); // læses parallelt med hentningen; generationen tjekkes igen efter await
    // Frisk hentning: afventer → landet (kopien ignoreres) | fejlet (kopien vises med friskFejl).
    let friskStatus = 'afventer' as 'afventer' | 'landet' | 'fejlet';
    const friskStatusNu = () => friskStatus; // opslag via funktion: TS indsnævrer ellers friskStatus hen over awaits
    // Viser kopien, hvis den hører til denne generation og intet bedre allerede vises. Delt af »kopien er klar først«
    // og fejlvejen; den, der når sidst, ser source === 'cache' og nøjes med at sætte friskFejl.
    const visKopi = async (kopi: LokalKopi | null) => {
      if (!kopi || friskStatus === 'landet') return;
      const [lager, gemtMe] = await Promise.all([lagerP, laesGemtMe()]);
      if (gen !== loadGeneration || friskStatusNu() === 'landet') return;
      const foer = get();
      if (foer.source === 'live') return;
      if (foer.source === 'cache') {
        if (friskStatusNu() === 'fejlet' && !foer.friskFejl) set({ friskFejl: true });
        return;
      }
      try {
        const patch = kopiPatch(foer, kopi, lager, gemtMe ?? intetGemtMe, friskStatusNu() === 'fejlet');
        stashedLoadGeo = null;
        geoGeneration++;
        set(patch);
        logVisningskanter(get().model as Model);
      } catch (e) {
        // En kopi, der ikke kan bygges til en model, er defekt: slet den, og lad fejlvejen vise beskeden.
        if (typeof __DEV__ !== 'undefined' && __DEV__) console.warn('lokal kopi: visning fejlede', e instanceof Error ? e.name : 'UkendtFejl');
        void sletKopi().catch(() => undefined);
      }
    };
    void kopiP.then(visKopi).catch((e) => {
      if (typeof __DEV__ !== 'undefined' && __DEV__) console.warn('[useStore] kopien kunne ikke vises:', e instanceof Error ? e.name : 'UkendtFejl');
    });
    try {
      // Klientvalg uden at vente på nettet: kendt identitet → delt klient; null → sessionsløs; ukendt (app-start) →
      // delt klient kun hvis der ligger en gemt session.
      let klient: Klient | undefined;
      if (supabase) {
        const delt = identitet === undefined ? await harGemtSession() : identitet !== null;
        if (!delt) { klient = sessionsloesKlient() ?? undefined; } else klient = supabase;
      }
      if (gen !== loadGeneration) return;
      // Ét genforsøg efter en kort pause, før appen viser en fejlbesked: en kold free-tier-base eller et
      // enkelt 57014 skal ikke efterlade læseren uden Aarbogen.
      // includePrivat: RLS sender kun private personer til redaktionen, som ser alt i læseren (decisions 2026-11-13), som web.
      const hent = () => loadFromSupabase({ klient, includePrivat: true }).catch(async (e) => {
        if (gen !== loadGeneration) throw e; // forældet — intet genforsøg
        console.warn('[useStore] indlæsning fejlede — prøver igen:', e);
        await new Promise((r) => setTimeout(r, loadTiming.retryMs));
        if (gen !== loadGeneration) throw e;
        return loadFromSupabase({ klient, includePrivat: true });
      });
      const res = await hentMedForsoeg(hent);
      // Resultatet er data fra databasen, også når generationen er forældet: skriveren afgør kopiens skæbne
      // (kun sessionsløse resultater kan skrive; skriveren læser aldrig butikkens tilstand). Fejl sluges dér.
      const redaktoerBios = res.sessionsloes ? null : res.loadBios();
      // Del det afgjorte svar med skriveren, også ved afvisning: loaderens memo nulstilles ved fejl.
      // En ny bio-hentning her ville kunne overlappe det sessionsløse forsøg.
      const skriverSvar = redaktoerBios ? { ...res, loadBios: () => redaktoerBios } : res;
      void haandterFriskResultat(skriverSvar, Date.now, { seq: skriverSeq, medGeo: () => geoBestilteGen.has(gen) }).catch(() => undefined);
      if (redaktoerBios) {
        const startKopi = () => lavRedaktoerKopi(Date.now);
        void redaktoerBios.then(startKopi, startKopi).catch(() => undefined);
      }
      if (gen !== loadGeneration) return; // logout/brugerskift imens: svaret tilhører den gamle identitet → kassér
      friskStatus = 'landet'; // fra nu ignoreres kopien
      const [lager, gemtMe] = await Promise.all([lagerP, laesGemtMe()]);
      if (gen !== loadGeneration) return;
      // En sessionsløs model må ikke lande, hvis en rigtig identitet (hydrateAuths genvej) kom imens: redaktøren skal
      // have sin egen model. Kassér og start forfra (load() læser den nu kendte identitet).
      const identitetNu = get().modelIdentitet; // aflæst synkront med set() nedenfor
      if (res.sessionsloes && typeof identitetNu === 'string') {
        loadGeneration++;
        geoGeneration++;
        stashedLoadGeo = null;
        friskGen = null;
        // Kopien er gæstedata og kan blive stående, mens den nye indlæsning (på den delte klient) henter.
        if (get().source !== 'cache') set(tomLaesermodel());
        void get().load();
        return;
      }
      // 6e-lagene (linjer pr. kanonisk linje, bogens kilder, udgaver) stemples på modellen som i web's loadModel —
      // og (batch 6) samme_som-afbildningen og bogens »forældre ukendt«, som familieblokkens rækker (byggFokusRaekker)
      // læser fra modellen ligesom på web.
      const raaModel: Model = {
        ...buildModel(res.db), ...res.udgaveLag,
        canonicalIdById: res.canonicalIdById, parentsUnknownByPerson: res.parentsUnknownByPerson ?? {},
      };
      // Påfør proveniens på de foldede kanoniske personer (til badge i person-visningen).
      for (const [canon, prov] of Object.entries(res.mergedFrom)) {
        if (raaModel.byId[canon]) raaModel.byId[canon].mergedFrom = prov;
      }
      const foer = get();
      const { model, slaegter, slaegterFejl } = slaegtslag(raaModel, res.aux, foer.rolle);
      const fraKopi = foer.source === 'cache';
      // Et live-valg under læsningen gælder med det samme.
      const migValgtUnderLaesning = meLaesning !== meGeneration;
      // Et »mig« valgt i kopifasen er ikke gemt (setMe gater på 'live'): valget (sporet uafhængigt af load(), så det
      // overlever »Prøv igen«) vinder og gemmes ved overgangen.
      const kopiValg = fraKopi ? migValgIKopi : null;
      const { meId, meRolle } = kopiValg
        ? { meId: kopiValg.id, meRolle: kopiValg.rolle }
        : harRigtigeData(foer) && (migValgtUnderLaesning || !gemtMe) ? foer : gemtMe ?? intetGemtMe;
      const geoBestilt = fraKopi && geoOenskeIKopi;
      migValgIKopi = null;
      geoOenskeIKopi = false;
      const kanoniskMe = meId ? (res.canonicalIdById[meId] ?? meId) : null;
      // Lazy geo-kæde: res.geo er EMPTY_GEO her (loadFromSupabase henter ikke place+fact ved
      // cold-start) — closuren stashes til et senere loadGeo()-kald ved første kort-brug.
      stashedLoadGeo = res.loadGeo;
      // Kopiens geo hører til kopien: bump'es HER (før bioGen fanges nedenfor), så de friske biografier ikke tabes.
      geoGeneration++;
      vaabenHentetVed = Date.now(); // våbenlaget er netop hentet med modellen
      // Felter, der altid kommer fra det friske svar. Delt af overgangen og den almindelige live-gren, så et nyt
      // res.*-felt ikke kan glemmes ved overgangen (og efterlade kopiens data hængende).
      const friskeFelter = {
        status: 'ready' as const,
        source: 'live' as const,
        ...(res.sessionsloes && identitetNu === undefined ? { modelIdentitet: null } : {}),
        error: null,
        friskFejl: false,
        ufuldstaendig: res.ufuldstaendig ?? false,
        kopiSkrevet: null,
        ditVenter: false,
        slaegter,
        slaegterFejl,
        aux: res.aux,
        geo: res.geo,
        geoLoading: false,
        geoLoaded: false,
        geoFejl: false,
        genCoordsByPerson: res.genCoordsByPerson ?? {},
        parentsUnknownByPerson: res.parentsUnknownByPerson ?? {},
        livsdatoBy: res.livsdatoBy ?? {},
        haendelserBy: res.haendelserBy ?? {},
        storieBy: res.storieBy ?? {},
        feedPins: res.feedPins ?? [],
        rootId: res.rootId,
        ...sammeValg(foer, res.canonicalIdById),
        canonicalIdById: res.canonicalIdById,
        meId: kanoniskMe,
        meRolle,
        ditStartId: gyldigtIdIModel(foer.ditStartId, model),
        ditTilId: gyldigtDitTil(foer, model),
      };
      // Stille overgang (Task 7a/7b): vises den lokale kopi, erstattes modellen uden loadEpoch-skift (forside og træer ville
      // nulstilles); fornyetEpoch tæller i stedet. Kopiens biografier stemples på de personer, der findes i den friske model.
      const kopiBios: Record<string, string> = {};
      if (fraKopi) for (const p of foer.model?.persons ?? []) if (p.bio) kopiBios[p.id] = p.bio;
      if (fraKopi) {
        set({
          ...friskeFelter,
          model: withBios(model, kopiBios),
          biosStatus: 'komplet',
          fornyetEpoch: foer.fornyetEpoch + 1,
          // »Mig« valgt i kopifasen går forud for gemt fokus som Dits start.
          ...overgangsTraeer(foer, model, slaegter, res.rootId, kopiValg ? { ...lager, fokus: null } : lager, kanoniskMe, res.canonicalIdById),
        });
        if (kopiValg) {
          const gem = meId
            ? AsyncStorage.multiSet([[ME_KEY, meId], [ME_ROLLE_KEY, meRolle]])
            : AsyncStorage.multiRemove([ME_KEY, ME_ROLLE_KEY]);
          Promise.resolve(gem).catch(() => undefined);
        }
        // Har en geo-flade bedt om geo i kopifasen, hentes det friske nu (closuren er memoiseret). Ellers forbliver geo
        // lazy; åbne flader genudløser via fornyetEpoch.
        if (geoBestilt) void get().loadGeo();
      } else set({
        ...friskeFelter,
        model,
        biosStatus: 'loading',
        loadEpoch: get().loadEpoch + 1,
        ...startTraeer(foer, model, slaegter, res.rootId, lager, kanoniskMe),
      });
      logVisningskanter(model);
      // Biografierne i baggrunden: appen (træ, søgning, personsider) er brugbar med det samme; feedet venter
      // på biosStatus. Stemples ind i en KOPI af modellen (spejl af web's withFeedBios), bundet til denne
      // models generation, så en reload imens ikke får gamle biografier.
      const bioGen = geoGeneration;
      // Tidsgrænse: supabase-js har ingen timeout, og et hængende kald ville holde biosStatus på 'loading' for
      // evigt (forsiden venter på den). Efter fristen markeres fejl; lander biografierne senere, stemples de alligevel.
      // Efter en overgang fra kopien står kopiens biografier allerede stemplet ('komplet'): fristen og fejlvejen sætter ikke 'fejl'.
      setTimeout(() => {
        if (bioGen === geoGeneration && get().biosStatus === 'loading') {
          console.warn('[useStore] bio-hentningen overskred fristen — feedet vises uden biografier');
          set({ biosStatus: 'fejl' });
        }
      }, BIOS_FRIST_MS);
      void (redaktoerBios ?? res.loadBios()).then(
        (bios) => {
          if (bioGen !== geoGeneration) return;
          const cur = get().model;
          if (!cur) return;
          const { bioBy, komplet } = bios;
          if (fraKopi && komplet) {
            // Komplet: alle uden frisk bio ryddes (en bio trukket tilbage siden kopien forsvinder).
            set({ model: withAlleBios(cur, bioBy), biosStatus: 'komplet', fornyetEpoch: get().fornyetEpoch + 1 });
          } else if (fraKopi) {
            const ryddes = hentetUdenBio(bios, res.canonicalIdById);
            const ryddet = cur.persons.some((p) => p.bio && ryddes.has(p.id));
            set({
              model: withBios(cur, bioBy, ryddes),
              biosStatus: 'delvis',
              ...(ryddet ? { fornyetEpoch: get().fornyetEpoch + 1 } : {}),
            });
          } else {
            set({ model: withBios(cur, bioBy), biosStatus: komplet ? 'komplet' : 'delvis' });
          }
        },
        (e) => {
          if (bioGen !== geoGeneration) return;
          console.warn('[useStore] bio-hentning fejlede — feedet vises uden biografier:', e);
          if (!fraKopi) set({ biosStatus: 'fejl' });
        },
      );
    } catch (e) {
      if (gen !== loadGeneration) return; // en forældet fejl må ikke lægge en fejlbesked oven på en nyere indlæsning
      // Databasen kan ikke svare denne udgave af appen. Så kan den lokale kopi ikke længere kontrolleres, og en person, der siden er blevet skjult,
      // ville stå i den, til den udløber. Den slettes og fjernes fra skærmen ('landet' lukker også for en kopi, der stadig er ved at blive læst).
      // Sletningen står i kø efter læsningen og ventes ikke: hænger læsningen, skal beskeden stadig komme.
      const forGammel = erForGammel(e);
      friskStatus = forGammel ? 'landet' : 'fejlet';
      if (forGammel) void sletKopi();
      // Frisk → kopi → fejlbesked: vent på kopilæsningen, så en hurtig offline-fejl ikke vinder over en langsom kopi.
      let ventTimer: ReturnType<typeof setTimeout> | undefined;
      const kopi = forGammel ? null : await Promise.race([
        kopiP,
        new Promise<null>((r) => { ventTimer = setTimeout(() => r(null), loadTiming.kopiVentMs); }),
      ]);
      clearTimeout(ventTimer);
      if (gen !== loadGeneration) return;
      if (!forGammel && (kopi || get().source === 'cache')) {
        await visKopi(kopi);
        if (gen !== loadGeneration) return;
        if (get().source === 'cache') {
          if (!get().friskFejl) set({ friskFejl: true });
          set({ error: fejlTekst(e) });
          return;
        }
      }
      // Hverken friske data eller en lokal kopi: ingen model, kun en besked med »Prøv igen« (#820, R38-15). Appen viste før
      // fem eksempelpersoner, som kunne forveksles med Aarbogen. Læserens egne valg (»mig«, fokus, link) røres ikke.
      stashedLoadGeo = null;
      migValgIKopi = null; // et valg fra en kopi, der ikke længere vises, hører ikke til en senere kopi
      geoOenskeIKopi = false;
      geoGeneration++;
      set({ ...tomLaesermodel(), status: 'error', error: fejlTekst(e) });
    } finally {
      if (friskGen === gen) friskGen = null;
      if (gen === loadGeneration) { clearTimeout(langsomTimer); nytForsoeg = null; }
    }
  },

  proevIgen: () => {
    if (get().status !== 'loading') return;
    set({ langsomt: false });
    startLangsomTimer();
    nytForsoeg?.();
  },

  genhentFrisk: async () => {
    if (friskGen !== null && friskGen === loadGeneration) return;
    const s = get();
    if (s.source !== 'cache' || s.status !== 'ready') return;
    // load() lader en vist kopi stå (status forbliver ready, visKopi nøjes med friskFejl) og bumper ikke loadEpoch.
    await get().load();
  },

  genhentVaaben: async (opt) => {
    const s = get();
    if (s.status !== 'ready' || s.source !== 'live' || !s.aux) return;
    const nu = Date.now();
    if (vaabenHentning || (!opt?.tving && nu - vaabenHentetVed < VAABEN_GENHENT_MS)) return;
    const gen = loadGeneration; // et svar under en anden indlæsning/identitet kasseres (som load)
    vaabenHentetVed = nu;
    vaabenHentning = true;
    try {
      const lag = await hentVaabenLag();
      const aux = get().aux;
      if (!lag || gen !== loadGeneration || !aux) return;
      set({ aux: medVaabenLag(aux, lag) });
    } finally {
      vaabenHentning = false;
    }
  },

  // Lazy geo-kæde (review 27 P3): kaldt af kort-/livsrejse-flader ved mount. Once-guard på
  // geoLoaded (ikke på geo.points.length — et reelt tomt resultat må ikke udløse genforsøg).
  // En fejl afslutter forsøget; genhentGeo åbner guarden for et nyt forsøg.
  loadGeo: async () => {
    if (get().source === 'cache') geoOenskeIKopi = true;
    geoBestilteGen.add(loadGeneration);
    if (get().geoLoaded || get().geoLoading) return;
    const fn = stashedLoadGeo;
    const gen = geoGeneration; // bind til DENNE models generation (se geoGeneration-kommentar)
    if (!fn) {
      // Intet at hente ENDNU (kaldt før load() nåede at stashe closuren — Stack/_layout
      // monterer skærme uafhængigt af status, så en kort-flade kan mounte mens status stadig
      // er 'loading'). IKKE en permanent "færdig"-tilstand (dual-review-fund): sætter vi
      // geoLoaded her, ville den siden blive nulstillet af load(), men skærmens
      // status-gatede useEffect (se kort.tsx m.fl.) er den eneste der genforsøger — et
      // no-op-return lader netop det ske uden at latch'e en forkert "tomt kort for evigt".
      return;
    }
    set({ geoLoading: true });
    try {
      const geo = await fn();
      if (gen !== geoGeneration) return; // en reload skiftede model imens — drop stale geo (ingen overskrivning)
      set({ geo, geoLoading: false, geoLoaded: true, geoFejl: false });
    } catch (e) {
      if (gen !== geoGeneration) return; // stale generation — rør ikke den nye models geo-state
      console.warn('[useStore] geo-hentning fejlede — intet kort:', e);
      set({ geoLoading: false, geoLoaded: true, geoFejl: true });
    }
  },
  genhentGeo: async () => {
    if (get().geoLoading || !stashedLoadGeo) return;
    set({ geoLoaded: false, geoFejl: false });
    await get().loadGeo();
  },

  canonicalId: (id) => get().canonicalIdById[id] ?? id,

  hydrateMe: async () => {
    const generation = meGeneration;
    const gemtMe = await laesGemtMe();
    if (generation !== meGeneration || !gemtMe) return;
    if (gemtMe.meId) {
      set({
        ...gemtMe,
        ditStartId: gemtMe.meId === get().meId ? get().ditStartId : null,
      });
    }
  },

  setMe: async (id, rolle = 'mig') => {
    meGeneration++;
    const { source } = get();
    if (id) set({ meId: id, meRolle: rolle, ditStartId: null });
    else set({
      meId: null, meRolle: 'mig', ditStartId: null, ditTilId: null, ditTilLink: null,
      ditSammenlignAaben: false, ditSammenlignPause: null, ditVistUdefra: false,
    });
    if (id) get().setFocus(get().canonicalId(id), 'dit', { nulstilValg: true });
    if (source === 'cache') migValgIKopi = { id: id ?? null, rolle }; // gemmes ved overgangen
    if (source !== 'live') return;
    try {
      if (id) await AsyncStorage.multiSet([[ME_KEY, id], [ME_ROLLE_KEY, rolle]]);
      else await AsyncStorage.multiRemove([ME_KEY, ME_ROLLE_KEY]);
    } catch {
      // ignore
    }
  },

  setDitStart: (id) => {
    const start = id ? get().canonicalId(id) : null;
    if (start && !get().model?.byId[start]) return;
    set({ ditStartId: start });
  },

  setDitTil: (id) => {
    const { model, canonicalIdById } = get();
    set({ ditTilId: gyldigtIdIModel(id, model, canonicalIdById), ditTilLink: null });
  },

  setDitSammenlignAaben: (aaben) => set({ ditSammenlignAaben: aaben }),

  aabnDitSammenlignFraLink: (til) => {
    const { model, canonicalIdById } = get();
    set({
      ditTilLink: til,
      ditTilId: gyldigtIdIModel(til, model, canonicalIdById),
      ditStartId: null,
      ditSammenlignPause: null,
      ditSammenlignAaben: true,
    });
  },

  pauseDitSammenlign: (trinId, scrollY) => set({
    ditSammenlignAaben: false,
    ditSammenlignPause: { trinId, scrollY, fase: 'lukker' },
  }),

  markerDitSammenlignProfil: () => {
    const pause = get().ditSammenlignPause;
    if (pause?.fase === 'lukker') set({ ditSammenlignPause: { ...pause, fase: 'profil' } });
  },

  genoptagDitSammenlign: () => {
    if (get().ditSammenlignPause?.fase === 'profil') set({ ditSammenlignAaben: true });
  },

  rydDitSammenlignPause: () => set({ ditSammenlignPause: null }),

  visTilITraeet: (id) => {
    const state = get();
    const { model, canonicalIdById } = state;
    const til = gyldigtIdIModel(id, model, canonicalIdById);
    if (!til) return;

    const { focusId, visning } = traeSlot(state, 'dit');
    const udgaaende = gyldigtIdIModel(focusId, model, canonicalIdById);
    set({ ditSammenlignAaben: false, ditSammenlignPause: null });
    state.markerDitVistUdefra();
    if (visning === 'familie' && udgaaende && udgaaende !== til) state.noterSet(udgaaende, 'dit');
    state.setVisning('familie', 'dit');
    // Fra Generationer og Slægtled har visningsskiftet allerede noteret det udgående fokus.
    state.setFocus(til, 'dit', { noter: visning === 'familie' || udgaaende !== til, nulstilValg: true });
    set((s) => ({ ditCentrerTaeller: s.ditCentrerTaeller + 1 }));
  },

  markerDitVistUdefra: () => set({ ditVistUdefra: true }),

  forladTrae: (trae) => {
    const state = get();
    noterUdgaaendeFokus(state, trae);
    if (trae === 'dit') {
      state.rydDitSammenlignPause();
      if (state.ditSammenlignAaben) set({ ditSammenlignAaben: false });
      if (state.ditVistUdefra) set({ ditVistUdefra: false });
    }
  },

  // »Aarbogen« deler én plads mellem slægterne: åbnes en anden slægts, starter den hos dens egen stamfader.
  aabnSlaegtTrae: (slug) => {
    const { model, slaegter, slaegtTraeSlug, slaegtTraeKlar, rootId, aktivtTrae, traeer } = get();
    if (slug === slaegtTraeSlug && slaegtTraeKlar) return;
    if (!model || !rootId || !harSlaegtTrae(model, slaegter, slug)) { set({ slaegtTraeSlug: slug, slaegtTraeKlar: false }); return; }
    const slaegt = slaegtTrae(model, slaegter, slug, rootId);
    set({ slaegtTraeSlug: slug, slaegtTraeKlar: true, traeer: { ...traeer, slaegt }, ...(aktivtTrae === 'slaegt' ? slaegt : {}) });
  },

  aktiverTrae: (noegle) => {
    const { aktivtTrae, traeer, focusId, visning, activeLinje, anchorId, up, down, snapPath, snapDepth, senestSet, foraeldreValg, sporLinje } = get();
    if (noegle === aktivtTrae) return;
    set({
      ...traeer[noegle],
      aktivtTrae: noegle,
      traeer: { ...traeer, [aktivtTrae]: { focusId, visning, activeLinje, anchorId, up, down, snapPath, snapDepth, senestSet, foraeldreValg, sporLinje } },
    });
  },

  gaaHjem: (trae) => {
    const id = hjemMaal(get(), trae);
    if (id) get().gaaTil(id, trae);
  },

  gaaTil: (id, trae = get().aktivtTrae) => {
    const state = get();
    noterUdgaaendeFokus(state, trae);
    state.setFocus(id, trae, { noter: traeSlot(state, trae).visning === 'familie', nulstilValg: true });
  },

  // Ekstern navigation (sidebar/detalje) → ankeret flytter til den nye person + drill nulstilles.
  setFocus: (id, trae = get().aktivtTrae, opts) => {
    const state = get();
    const { model, rootId, aktivtTrae, traeer, source } = state;
    // Eksplicitte indgange tømmer træets valg; stien bygges altid med træets (evt. tømte) valg.
    const foraeldreValg = opts?.nulstilValg ? {} : traeSlot(state, trae).foraeldreValg;
    const snap = model ? buildSnapPath(model, id, rootId, traeSlot(state, trae).sporLinje, foraeldreValg) : { path: [id], depth: 0 };
    const fokus = { focusId: id, anchorId: id, up: [], down: [], snapPath: snap.path, snapDepth: snap.depth, foraeldreValg };
    if (trae === aktivtTrae) set(fokus);
    else set({ traeer: { ...traeer, [trae]: { ...traeer[trae], ...fokus } } });
    if (opts?.noter !== false) get().noterSet(id, trae);
    // Abonnementet ser kun ændringer. Et eksplicit valg af det aktuelle fallbackfokus
    // skal også erstatte et ældre gemt fokus, som midlertidigt var usynligt.
    if (trae === 'dit' && source === 'live' && id === selectDitFokus(state)) {
      AsyncStorage.setItem(FOKUS_KEY, id).catch(() => undefined);
    }
  },

  setVisning: (visning, trae = get().aktivtTrae) => {
    const state = get();
    const slot = traeSlot(state, trae);
    if (slot.visning === visning) return;
    noterUdgaaendeFokus(state, trae);
    const { model, rootId } = state;
    const { focusId } = slot;
    const skift: Partial<TraeTilstand> = { visning };
    if (visning === 'generationer' && model && focusId) {
      // En allerede gyldig sti (fx efter søskendeskift) beholdes; ellers bygges den med valgene.
      if (slot.snapPath[slot.snapDepth] !== focusId) {
        const snap = buildSnapPath(model, focusId, rootId, slot.sporLinje, slot.foraeldreValg);
        Object.assign(skift, { snapPath: snap.path, snapDepth: snap.depth });
      }
    } else if (visning === 'slaegtled') {
      Object.assign(skift, { anchorId: focusId ?? rootId, up: [], down: [] });
    }
    const { aktivtTrae, traeer } = get();
    if (trae === aktivtTrae) set(skift);
    else set({ traeer: { ...traeer, [trae]: { ...traeer[trae], ...skift } } });
  },

  // Slægtled: fokus følger valget, mens ankeret bevares.
  selectAncestor: (depth, id) => set({ up: get().up.slice(0, depth - 1).concat(id), focusId: id }),
  selectDescendant: (depth, id) => set({ down: get().down.slice(0, depth - 1).concat(id), focusId: id }),

  // »Senest set« følger træet. Kun Dit stamtræs historik fra live-data gemmes på enheden.
  // Med `trae` noteres i den plads uanset hvilket træ der er aktivt (personsiden bruger 'dit').
  noterSet: (id, trae) => {
    const { model, canonicalIdById, senestSet, source, aktivtTrae, traeer } = get();
    const maal = trae ?? aktivtTrae;
    const cid = canonicalIdById[id] ?? id;
    if (!model?.byId[cid]) return;
    if (maal === aktivtTrae) {
      const ny = noterSenestSet(senestSet, cid);
      set({ senestSet: ny });
      if (source === 'live' && maal === 'dit') AsyncStorage.setItem(SENEST_KEY, JSON.stringify(ny)).catch(() => undefined);
    } else {
      const ny = noterSenestSet(traeer[maal].senestSet, cid);
      set({ traeer: { ...traeer, [maal]: { ...traeer[maal], senestSet: ny } } });
      if (source === 'live' && maal === 'dit') AsyncStorage.setItem(SENEST_KEY, JSON.stringify(ny)).catch(() => undefined);
    }
  },

  // Variant C: skift generation (op=aner / ned=efterkommere) inden for snapPath.
  moveSnapGen: (delta) => {
    const { snapPath, snapDepth } = get();
    const nd = Math.max(0, Math.min(snapDepth + delta, snapPath.length - 1));
    if (nd !== snapDepth) set({ snapDepth: nd, focusId: snapPath[nd] });
  },

  // Variant C: skift mellem søskende på nuværende dybde, genopbyg efterkommer-halen. Atomisk: |delta| overgange
  // på en lokal kopi, ét set; ud over kanten stopper ved kanten.
  moveSnapSib: (delta) => {
    const { model, snapPath, snapDepth, foraeldreValg, sporLinje } = get();
    if (!model || !delta) return;
    const handling: Handling = { type: delta < 0 ? 'left' : 'right' };
    let t: NavTilstand = { snapPath, snapDepth, foraeldreValg, sporLinje };
    for (let k = 0; k < Math.abs(delta); k++) {
      const ny = anvendHandling(model, t, handling);
      if (!ny) break;
      t = ny;
    }
    if (t.snapPath === snapPath) return;
    set({ snapPath: t.snapPath, focusId: t.snapPath[t.snapDepth] });
  },

  // Forældreskift i Generationer: kun for storens aktuelle fokus og kun til en naboside.
  vaelgForaelder: (barn, foraelder) => {
    const { focusId, snapPath, snapDepth } = get();
    if (barn !== focusId || barn !== snapPath[snapDepth]) return;
    get().udfoerHandling({ type: 'skift', barn, foraelder });
  },

  // Skift af linje i Dit stamtræ: fokus beholdes, swipes tømmes, og sporet bygges om. Den valgte linje igen gør intet,
  // så egne swipes ikke går tabt.
  setSporLinje: (l) => {
    const state = get();
    const dit = traeSlot(state, 'dit');
    if (dit.sporLinje === l) return;
    const { model, rootId, aktivtTrae, traeer } = state;
    const skift: Partial<TraeTilstand> = { sporLinje: l, foraeldreValg: {} };
    if (model && dit.focusId) {
      const snap = buildSnapPath(model, dit.focusId, rootId, l);
      Object.assign(skift, { snapPath: snap.path, snapDepth: snap.depth });
    }
    if (aktivtTrae === 'dit') set({ ...skift, sporLinjeAfgjort: true });
    else set({ traeer: { ...traeer, dit: { ...traeer.dit, ...skift } }, sporLinjeAfgjort: true });
    AsyncStorage.setItem(SPOR_LINJE_KEY, l).catch(() => undefined);
  },

  // Samme overgang som UI'et; false hvis den er umulig eller et no-op.
  udfoerHandling: (h) => {
    const { model, snapPath, snapDepth, foraeldreValg, sporLinje } = get();
    if (!model) return false;
    const ny = anvendHandling(model, { snapPath, snapDepth, foraeldreValg, sporLinje }, h);
    if (!ny) return false;
    set({ ...ny, focusId: ny.snapPath[ny.snapDepth] });
    return true;
  },

  snapOpenId: () => {
    const { snapPath, snapDepth } = get();
    return snapPath[snapDepth] ?? null;
  },

  // §9.2 linje-hop: spring fokus til linjens stamfader + filtrér gren (+ start B/C).
  pickLinje: (linje, headId) => {
    if (!headId) return;
    get().gaaTil(headId);
    set({ activeLinje: linje });
  },
  // »Hele slægten« → slægtens startperson (den første linjes stamfader).
  clearLinje: () => {
    const { model, rootId, slaegter, slaegtTraeSlug, aktivtTrae } = get();
    const stamfader = (model && stamfaderI(model, slaegter, aktivtTrae === 'slaegt' ? slaegtTraeSlug : STANDARD_SLAEGT)) ?? rootId;
    if (stamfader) get().gaaTil(stamfader);
    set({ activeLinje: null });
  },

  setQuery: (q) => set({ query: q }),
  // Fødeår-sort skjuler alfabet-baren; ryd activeLetter så et skjult bogstav-filter ikke
  // genanvendes lydløst når man skifter tilbage til alfabetisk.
  setBrowseSort: (s) => set(s === 'born' ? { browseSort: s, activeLetter: null } : { browseSort: s }),
  setActiveLetter: (l) => set({ activeLetter: l }),
  setRelA: (id) => set({ relA: id }),
  setRelB: (id) => set({ relB: id }),

  loadRedaktionModel: async (force?: boolean) => {
    if (!force && (get().redaktionStatus === 'loading' || get().redaktionStatus === 'ready')) return 'afbrudt';
    const gen = ++redaktionGeneration; // bind svaret til DENNE indlæsning (se redaktionGeneration)
    // Har vi allerede en model, bliver den stående, mens der hentes igen: 'loading' fjerner skærmene og dermed tekst,
    // redaktøren ikke har gemt (R39-13).
    if (!get().redaktionModel) set({ redaktionStatus: 'loading' });
    try {
      // Redaktion collapser IKKE: en redaktør skal se de separate DB-poster for at forvalte
      // samme_som-links (spec §8 — redaktions-modellen holdes eksplicit separat).
      const res = await loadFromSupabase({ includePrivat: true, collapse: false });
      // Review 37 M11: fold-prognosen skal se det rå grundlag (ægteskaber + alle forældrekanter), som
      // buildModel ikke bevarer.
      const model = { ...buildModel(res.db), ...res.udgaveLag, grundlagDb: res.db };
      if (gen !== redaktionGeneration) return 'afbrudt'; // logout/brugerskift/nyere reload imens → kassér
      set({ redaktionModel: model, redaktionAux: res.aux, redaktionUfuldstaendig: res.ufuldstaendig ?? false, redaktionStatus: 'ready' });
      return 'ok';
    } catch {
      if (gen !== redaktionGeneration) return 'afbrudt'; // en forældet fejl må ikke overskrive nyere tilstand
      // Redaktion skal VIDE hvis det fejler — ingen fallback. Uden model viser skærmene fejlen; ellers siger kalderen det.
      if (!get().redaktionModel) set({ redaktionStatus: 'error' });
      return 'fejl';
    }
  },

  doSignIn: async (email, password) => {
    // Loginforsøget bindes til en generation FØR await: logout eller et brugerskift undervejs gør svaret forældet.
    // Fejl (forkert kode, rollen kunne ikke hentes) kastes altid videre til login-arket.
    const gen = ++sessionGeneration;
    loginIgang = true;
    loginEventBruger = undefined;
    let taget = false;
    try {
      const res = await signIn(email, password);
      if (gen !== sessionGeneration) return;
      // Loggede en anden bruger ind undervejs, tilhører Supabase-sessionen den anden bruger: svaret kasseres, og den
      // faktiske session genskabes nedenfor.
      if (loginEventBruger !== undefined && loginEventBruger !== res.userId) {
        saetAuth(udlogget());
        return;
      }
      taget = true;
      // Brugerskift: en anden brugers redaktions-model (og igangværende indlæsning) må ikke overleve.
      // Nulstilles i SAMME set som rollen, så _layout's effekt ser 'idle' og indlæser for den nye bruger.
      // Læsermodellen hentes igen, hvis identiteten skifter (medlem → redaktør ser levende; saetAuth).
      const skift = res.userId !== get().session?.user?.id;
      saetAuth({ session: res.session, rolle: res.rolle, reventlowPersonId: res.reventlowPersonId, rolleFejl: null,
                 ...(skift ? nulstilRedaktion() : {}) });
    } finally {
      loginIgang = false;
      const eventBruger = loginEventBruger;
      loginEventBruger = undefined;
      // Kom et auth-event undervejs, og blev svaret ikke brugt, viser storen ikke længere Supabases faktiske
      // session (fx brugerskift andetsteds) — hent den igen (web fed56ad4).
      if (!taget && eventBruger !== undefined) void get().hydrateAuth();
    }
  },
  doSignOut: async () => {
    // Nulstillingen sker EFTER signOut: fejler signOut, er brugeren stadig logget ind, og den
    // igangværende indlæsning skal så stadig kunne lande (ellers hænger status på 'loading').
    // Et svar der lander mens signOut afventes, sætter blot modellen, som nulstilles lige efter.
    await signOut();
    sessionGeneration++; // et rolleopslag, der stadig er undervejs, må ikke logge brugeren ind igen
    // Læsermodellen ryddes og hentes igen som gæst (review 37 M5); kom SIGNED_OUT-eventet først, er den allerede ryddet.
    saetAuth(udlogget());
  },
  hydrateAuth: async () => {
    if (!supabase) return;
    const gen = ++sessionGeneration;
    const { data } = await supabase.auth.getSession();
    if (gen !== sessionGeneration) return; // et login/logout/auth-skift kom imens — dets tilstand gælder
    if (!data.session) {
      // Supabase har ingen session (udløbet eller logget ud andetsteds): storen må ikke blive ved at vise en.
      // Ved opstart bliver »ingen session« blot læsermodellens kendte identitet (grundlag).
      saetAuth(get().session ? udlogget() : {}, { grundlag: true });
      return;
    }
    const skift = data.session.user.id !== get().session?.user?.id; // brugerskift → nulstil (som doSignIn)
    try {
      const prof = await fetchProfile(data.session.user.id);
      if (gen !== sessionGeneration) return;
      saetAuth({ session: data.session, rolle: prof.rolle, reventlowPersonId: prof.reventlowPersonId,
                 rolleFejl: null, ...(skift ? nulstilRedaktion() : {}) }, { grundlag: true });
    } catch (e) {
      if (gen !== sessionGeneration) return;
      // Review 37 W6: sessionen beholdes, men en fejlet opslag må ikke stille gøre redaktøren til medlem.
      // Rollen røres ikke ved samme bruger; ved brugerskift nulstilles den, og fejlen vises på konto-siden.
      saetAuth({ session: data.session, rolleFejl: e instanceof Error ? e.message : 'Rollen kunne ikke hentes — prøv igen',
                 ...(skift ? { rolle: 'medlem' as const, reventlowPersonId: null, ...nulstilRedaktion() } : {}) },
               { grundlag: true });
    }
  },
  // Auth-skift uden for appens eget login/logout (review 37 W4+W5, spejl af web ec6eefe6): udløbet session,
  // mislykket token-fornyelse og logout giver SIGNED_OUT; et andet bruger-id betyder brugerskift. Kaldes fra
  // Supabases onAuthStateChange (se lytPaaAuth) og må derfor ikke selv afvente Supabase-kald — en genhentning
  // planlægges med setTimeout, som supabase-js anbefaler.
  haandterAuthEvent: (event, session) => {
    if (event === 'INITIAL_SESSION') return; // hydrateAuth tager opstarten
    if (event === 'SIGNED_OUT') {
      sessionGeneration++;
      saetAuth(udlogget()); // læsermodellen ryddes og hentes igen som gæst (review 37 M5)
      return;
    }
    const userId = session?.user?.id ?? null;
    if (loginIgang) { loginEventBruger = userId; return; } // doSignIn afgør selv sit svar
    if (userId !== (get().session?.user?.id ?? null)) {
      // Anden bruger: den gamle rolle, redaktions-model og læsermodel må ikke stå, mens den nye brugers rolle slås op.
      // Den nye indlæsning kører allerede med den nye brugers JWT, men rollen er ukendt (»?«): rolleopslaget nedenfor
      // giver derfor en ny indlæsning, og et senere SIGNED_OUT ligner ikke »uændret«.
      sessionGeneration++;
      if (get().modelIdentitet === undefined) {
        // Opstart: supabase-js sender SIGNED_IN/TOKEN_REFRESHED for den gemte session, før hydrateAuth har sat den i
        // storen. Den første indlæsning kører allerede med netop den session, så læsermodellen bliver stående, og
        // rolleopslaget nedenfor overtager identiteten uden en ekstra indlæsning.
        set(udlogget());
      } else {
        saetAuth(udlogget(), { identitet: userId ? `${userId}:?` : null });
      }
      setTimeout(() => { void get().hydrateAuth(); }, 0);
    } else if (event === 'USER_UPDATED') {
      setTimeout(() => { void get().hydrateAuth(); }, 0);
    }
    // TOKEN_REFRESHED o.l. for samme bruger: rolle og session bevares (storen bruger kun bruger-id og e-mail).
  },
  setDryRun: (v) => set({ dryRun: v }),
  setShowAnnotations: (v) => set({ showAnnotations: v }),
}));

// Abonnér på Supabases auth-skift ÉN gang (rod-layoutet). Returnerer afmeldingen.
export function lytPaaAuth(): () => void {
  if (!supabase) return () => undefined;
  const { data } = supabase.auth.onAuthStateChange((event, session) => {
    useStore.getState().haandterAuthEvent(event, session);
  });
  return () => data.subscription.unsubscribe();
}

export const selectDitFokus = (s: State): string | null =>
  s.aktivtTrae === 'dit' ? s.focusId : s.traeer.dit.focusId;

// Gem valg i Dit stamtræ, også fra Min side mens slægtens træ er aktivt.
// Et pladsskift ændrer ikke det valgte fokus, og en ny indlæsning gemmes ikke (#532).
useStore.subscribe((st, prev) => {
  // Aldrig under kopifasen eller ved overgangen fra den: et fallbackfokus (stamfader, fordi det gemte forsvandt) gemmes ikke.
  if (st.loadEpoch !== prev.loadEpoch || st.source !== 'live' || prev.source === 'cache') return;
  const fokus = selectDitFokus(st);
  if (fokus && fokus !== selectDitFokus(prev)) {
    AsyncStorage.setItem(FOKUS_KEY, fokus).catch(() => undefined);
  }
});

// Read-time meId-kanonisering (review 27 M-K3): hydrateMe() og load() kører PARALLELT i
// _layout.tsx og sætter/kanoniserer meId i vilkårlig indbyrdes rækkefølge — en skrive-tids
// kanonisering i den ene kan derfor blive overskrevet af den anden med et rå alias-id.
// Kanonisering ved LÆSNING gør resultatet rækkefølge-uafhængigt uanset hvornår racen afgøres.
// Returnerer en primitiv, så `useStore(selectMeId)` ikke behøver shallow-compare.
export const selectMeId = (s: State): string | null =>
  s.meId ? (s.canonicalIdById[s.meId] ?? s.meId) : null;

function gyldigtIdIModel(id: string | null, model: Model | null, canonicalIdById = model?.canonicalIdById): string | null {
  const kanonisk = id ? canonicalIdById?.[id] ?? id : null;
  return kanonisk && model?.byId[kanonisk] ? kanonisk : null;
}

// »Er vi i familie?«: kun læseren vælger de to personer (R38-07). Et valg, modellen ikke kender (endnu), bliver stående, så et
// link overlever, at den lokale kopi mangler personen; skærmen viser feltet tomt imens.
function sammeValg(s: State, kanon: Record<string, string>): Pick<State, 'relA' | 'relB'> {
  return { relA: s.relA && (kanon[s.relA] ?? s.relA), relB: s.relB && (kanon[s.relB] ?? s.relB) };
}

function gyldigtDitTil(s: State, model: Model): string | null {
  return gyldigtIdIModel(s.ditTilLink, model) ?? gyldigtIdIModel(s.ditTilId, model);
}
