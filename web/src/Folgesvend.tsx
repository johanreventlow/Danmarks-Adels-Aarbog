// Publikums-følgesvend (web) — port af design/project/Reventlow-web-v2.dc.html,
// layout siden opdateret efter Reventlow-web-v3.dc.html (søg/gennemse som modalt overlay
// i stedet for en permanent sidebar, så stamtræ + detalje-panel deler hele skærmen).
// Header-nav · center-visning · detalje-panel. To visninger bygget: Stamtræ
// (variant A, fokus-centreret) og Slægtskab ("Er vi i familie?", med multi-linje + konfidens
// + korroboration fra den porterede finder). Godser/Våben/Om/Kort/Bogmærker følger.
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { navigate, useLocation } from './router';
import { useGlemRetVedLogud } from './components/ret/useRetTil';
import { Link } from './Link';
import { loadModel } from './data/model';
import { gemMigId, laesMigId } from './data/migLager';
import { gemBesoegte, laesBesoegte } from './data/egneSlaegter';
import { gemSenestSet, gemTraeFokus, laesSenestSet, laesTraeFokus } from './data/traeFokusLager';
import { noterSenestSet, slaegtensStamfader, vaelgStartFokus } from '@daa/core';
import { useModalFokus } from './components/useModalFokus';
import { initials } from './data/format';
import type { MediaItem } from './data/media';
import { andreNavne, EMPTY_GEO, estateKanonisk, kunModellensPersoner, medSynligeSlaegter, modelForSlaegt, slaegtensPersoner } from '@daa/core';
import { besiddelsensSlaegter, personSlaegter, slaegtensGeo, standardSlaegtId, synligeVaaben, traeSlug } from './data/slaegter';
import { SlaegterProvider, useSlaegtsliste } from './data/useSlaegter';
import { byggAboutSections, fetchVaabenGalleri, fetchAbout, type AboutRaekker, fetchBesiddelseSlaegter, fetchEstates, fetchEstateInfo, fetchEstateOwners, type AboutSection, type ArmsItem, type EstateInfo, type EstateItem, type HoererUnder, type SideDetalje, type VaabenGrundlag, TOMT_VAABENGRUNDLAG } from './data/public';
import { useVaabenData } from './data/useSlaegtsVaaben';
import { antalEjere, byggEjerraekke, type EjerRelation } from './data/ejerraekke';
import type { EjereTilstand } from './components/EstatesView';
import { personMemberIds } from './data/personMembers';
import { beholdViste, lavPersonDetaljeCache, naarSenere } from './data/personDetaljeCache';
import { LANGSOMT_MS, hentMensRollenSlaasOp, useKreds } from './data/useKreds';
import { udsnittetsModel } from './data/udsnitModel';
import { useMig } from './data/useMig';
import { useUdsnit } from './data/useUdsnit';
import { hentSammeSomNaboer } from './data/sammeSomKanter';
import { supabase } from './supabase';
import type { AppModel, FamilieModel, Model } from './data/types';
import { buildBrowse, showSearchResults } from './data/browse';
import { useBookmarks, type BookmarkSort } from './data/bookmarks';
import { signIn, signOut, currentSession, onAuthChange, loginFejlTekst, LOGIN_UDFALD, type RedSession } from './data/auth';
import { Sidehoved, type HovedpunktAktiv } from './components/Sidehoved';
import { Slaegtsbjaelke } from './components/Slaegtsbjaelke';
import { soegFiltre } from './data/soeg';
import { useSmalSkaerm } from './useSmalSkaerm';
import { type TreeSearchBundle } from './components/TreeSearch';
import { kanoniskeLinjerPrPerson, synligeLinjer } from './data/lineage';
import { labelOfMode, parseFolgesvendPath, pathForMode, detailOpenFor, erUkendt, type Mode, personPath, estatePath, stamtraePath, soegPath, slaegtskabPath, STANDARD_SLAEGT, SLAEGTER, findSlaegt, type Slaegt } from './data/nav';
import { HELE, type Resten, type Ventende } from './data/traeResten';
import { sidetitel, VAERK } from './data/sidetitel';
import { Tilstand, tilstandPrimaer, tilstandSekundaer } from './components/Tilstand';
import { KortFejl } from './components/KortFejl';
import { LangsomBesked, UfuldstaendigBesked } from './components/UfuldstaendigBesked';
import { useRulleplads } from './useRulleplads';
import { SIDER } from './sider';
import { hentSide, lavSide, naarLedig } from './components/Side';
import { T } from './theme';

const PersonSide = lavSide(SIDER.person, (m) => m.PersonSide);
const HomeView = lavSide(SIDER.home, (m) => m.HomeView);
const SlaegterView = lavSide(SIDER.slaegter, (m) => m.SlaegterView);
const TreeView = lavSide(SIDER.tree, (m) => m.TreeView);
const StamtraeStart = lavSide(SIDER.tree, (m) => m.StamtraeStart);
const StartFra = lavSide(SIDER.tree, (m) => m.StartFra, { del: 'Start fra' });
const DetailPanel = lavSide(SIDER.tree, (m) => m.DetailPanel, { stille: true, del: 'Personens oplysninger' });
const RelateView = lavSide(SIDER.relate, (m) => m.RelateView);
const EstatesView = lavSide(SIDER.estates, (m) => m.EstatesView);
const SlaegtensArmsView = lavSide(SIDER.arms, (m) => m.SlaegtensArmsView);
const AboutView = lavSide(SIDER.about, (m) => m.AboutView);
const BookmarksView = lavSide(SIDER.bookmarks, (m) => m.BookmarksView);
const MinSide = lavSide(SIDER.minSide, (m) => m.MinSide);
const OverviewMapView = lavSide(SIDER.kort, (m) => m.OverviewMapView);
const FaelleskortView = lavSide(SIDER.faelleskort, (m) => m.FaelleskortView);
const PresensView = lavSide(SIDER.praesens, (m) => m.default);
const SoegView = lavSide(SIDER.soeg, (m) => m.SoegView);

const INGEN_PERSONER: Model['persons'] = [];
const INGEN_ESTATES: EstateItem[] = [];
const EMPTY_CANONICAL_IDS: Record<string, string> = {};
// Mode og URL-grammatik bor i ./data/nav (ren + unit-testet).

const brugerNoegle = (s: RedSession | null) => (s ? `${s.userId}:${s.role}` : null);

/** Den første af værdier med samme `noegle`, så en effekt ikke kører igen, fordi objektet er nyt. */
function useSammeIndhold<T>(v: T, noegle: string): T {
  const [gemt, setGemt] = useState({ v, noegle });
  if (gemt.noegle === noegle) return gemt.v;
  setGemt({ v, noegle });
  return v;
}
const kunStandard = (m: AppModel | FamilieModel) => new Set([standardSlaegtId(m)].filter((x): x is string => x != null));

export default function Folgesvend() {
  const loc = useLocation();
  // Den hentede model med alt, databasen giver brugeren; siderne viser `model` nedenfor, hvor ikke-synlige slægters linjer er væk.
  const [raaModel, setModel] = useState<AppModel | null>(null);
  const [err, setErr] = useState<string | null>(null);
  // mode/focusId/estateId initialiseres SYNKRONT fra URL'en ved mount (parseFolgesvendPath er
  // ren streng-parsing, kræver ikke modellen) — undgår et synligt "flash" af startFokus's default
  // før et gyldigt URL-id kan overtage. Validering (findes id'et? kanonisk id?) OG al senere
  // synkronisering (egen navigation såvel som browserens back/forward) sker i den path-drevne
  // effekt nedenfor, der reagerer på usePath() — se dens kommentar.
  const initialPath = parseFolgesvendPath(window.location.pathname, window.location.search, SLAEGTER, true);
  const [mode, setMode] = useState<Mode>(() => initialPath.mode);
  const [focusId, setFocusId] = useState<string | null>(() => initialPath.personId ?? initialPath.fokusId);
  // Stamtræets eget fokus (spec 2026-11-29-stamtrae-fokus): personsiden rører det ikke; gemmes lokalt. Ref'en lader
  // path-syncen læse den seneste værdi uden at køre igen, når den ændres.
  const traeFokusRef = useRef<string | null>(laesTraeFokus());
  const saetTraeFokus = (id: string) => { traeFokusRef.current = id; gemTraeFokus(id); };
  const [senestSet, setSenestSet] = useState<string[]>(() => laesSenestSet());
  const [nulstilToken, setNulstilToken] = useState(0); // øges ved hvert aktivt valg: Kolonner bygges om personen
  const noterSet = (id: string) => setSenestSet((cur) => {
    if (cur[0] === id) return cur;
    const ny = noterSenestSet(cur, id);
    gemSenestSet(ny);
    return ny;
  });
  const [query, setQuery] = useState('');
  const [browseSort, setBrowseSort] = useState<'navn' | 'aar'>('navn'); // sidebar-sortering (§9.1)
  const [activeLetter, setActiveLetter] = useState<string | null>(null); // alfabet-filter (null = Alle)
  const [activeLinje, setActiveLinje] = useState<string | null>(null); // gren-filter (§9.2, null = hele slægten)
  // Søgning-i-træet (§4): bmOnly = bogmærke-filter, browsing = "gennemse hele slægten" uden query,
  // searchFocusToken = bump-signal så header-⌕/forsiden kan fokusere tree-søgefeltet.
  const [bmOnly, setBmOnly] = useState(false);
  const [browsing, setBrowsing] = useState(false);
  const [searchFocusToken, setSearchFocusToken] = useState(0);
  const [panelPlads, setPanelPlads] = useState<HTMLElement | null>(null); // træets plads i personpanelet
  // Forrige fokus-person (kun til "◄ Tilbage til X"-labelen) — ÉN værdi, ikke en fuld stak:
  // selve tilbage-navigationen er nu browserens rigtige back-knap (window.history.back()),
  // som allerede har sin egen fulde historik. prevFocusId sættes kun af navigateTree (en
  // "rigtig" navigation), ikke af driftFocus (Kolonner-drill).
  const [prevFocusId, setPrevFocusId] = useState<string | null>(null);
  // "Mig" i slægten (PoC: localStorage; flyttes til profiles.reventlow_person_id ved login).
  const smal = useSmalSkaerm();
  const [meId, setMeId] = useState<string | null>(laesMigId);
  // Konto-bogmærker (spec 2026-07-06): login-eksklusiv session. "Mig" (ovenfor) forbliver
  // lokal/udskudt migration — denne session bruges KUN til bogmærker her.
  const [session, setSession] = useState<RedSession | null>(null);
  // sessionKlar: er den gemte session tjekket? Præsenslisten må ikke vise »log ind« til en
  // redaktør, mens sessionen stadig genskabes.
  // Falsk igen, mens en ny brugers rolle slås op; kun det nyeste opslag gør den sand.
  const [sessionKlar, setSessionKlar] = useState(false);
  // Eget login eller logout er i gang: klienten kan allerede sende det nye login, før siden kender rollen, så intet nyt
  // hentes til personsiden imens. Det viste bliver stående bag dialogen.
  const [skifterBruger, setSkifterBruger] = useState(false);
  const erRedaktoer = session?.role === 'redaktion';
  useGlemRetVedLogud(erRedaktoer);
  const [menuAaben, setMenuAabenState] = useState(false); // Slægter-menuen (sidehovedet)
  const [personensSlaegt, setPersonensSlaegt] = useState(false); // personsiden er vist, og kredsen nævner en slægt
  // Slægterne (useSlaegter.ts): hentes samtidig med sidens egne data, men siden venter ikke på dem. Personsiden spørger først, når den er
  // vist, og kun hvis personen eller familien har en linje; en adresse, der ikke findes, kun når menuen åbnes.
  const foerstePath = useMemo(() => parseFolgesvendPath(loc.path, loc.search, SLAEGTER, true).mode, [loc]);
  const slaegtsliste = useSlaegtsliste(menuAaben || (foerstePath === 'person' ? personensSlaegt : foerstePath === 'slaegtVenter' || !erUkendt(foerstePath)), erRedaktoer);
  const { slaegter } = slaegtsliste;
  // Er rollen ikke kendt endnu, kan en slægt, der ikke er udgivet, stadig vise sig at være redaktørens at se.
  const slaegterKendt = slaegtsliste.klar && sessionKlar;
  const parsed = useMemo(() => parseFolgesvendPath(loc.path, loc.search, slaegter, !slaegterKendt), [loc, slaegter, slaegterKendt]);
  const slug = parsed.slaegt ?? STANDARD_SLAEGT;
  // Ukendt adresse (#462): ingen hentning af modellen eller andre data. Afgøres af adressen, ikke af `mode`.
  const ukendt = erUkendt(parsed.mode);
  const [loginOpen, setLoginOpen] = useState(false);
  const [login, setLogin] = useState<{ email: string; pw: string; err: string; busy: boolean }>(
    { email: '', pw: '', err: '', busy: false },
  );
  useEffect(() => {
    // review 22 N3: currentSession() kan i princippet afvises (netværksfejl) — sluges ikke
    // tavst, men sætter session til null (allerede default) og logger til konsol.
    void genskabSession();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  // Fælles sessionsgeneration for opstart, »Prøv igen« og auth-events: kun det nyeste opslag må sætte
  // session/fejl. SIGNED_OUT, login og logout tæller op og gør dermed tidligere opslag forældede.
  const sessGenRef = useRef(0);
  const loginIgangRef = useRef(false);
  // Bruger-id fra auth-events, der kom, mens eget login var i gang (undefined = ingen).
  const loginEventBrugerRef = useRef<string | null | undefined>(undefined);
  // Den bruger, de hentede data hører til (`bruger:rolle`, null = gæst); undefined = ingen kendt endnu.
  const dataBrugerRef = useRef<string | null | undefined>(undefined);
  // Det nyeste sessionsopslag, mens det er i gang. bruger: hvem det gælder, når loginet er læst (undefined = endnu ikke). haendelse: brugeren fra et
  // auth-event, der kom før.
  const opslagRef = useRef<{ gen: number; bruger?: string | null; haendelse?: string | null } | null>(null);
  // efterSkift: noget kan være hentet med et andet login end det, der nu læses. Det glemmes, når loginet er læst, så det, der bliver stående, er
  // hentet med det.
  const genskabSession = (efterSkift = false): Promise<void> => {
    const gen = ++sessGenRef.current;
    const opslag: NonNullable<typeof opslagRef.current> = { gen };
    opslagRef.current = opslag;
    return currentSession((login) => {
      if (gen !== sessGenRef.current) return;
      opslag.bruger = login?.userId ?? null;
      // Loginet skiftede, mens det blev læst eller fornyet: læs det igen.
      if (opslag.haendelse !== undefined && opslag.haendelse !== opslag.bruger) { glemAlt(undefined); void genskabSession(true); return; }
      if (efterSkift) glemAlt(undefined);
      if (login && sessionRef.current === null) hentMensRollenSlaasOp(login); // er brugeren vist, er siden hentet
    }).then(
      (s) => {
        if (gen !== sessGenRef.current) return;
        opslagRef.current = null;
        const bruger = brugerNoegle(s);
        if (dataBrugerRef.current === undefined) dataBrugerRef.current = bruger;
        else if (dataBrugerRef.current !== bruger) glemAlt(bruger);
        setSession(s);
        setSessionKlar(true);
      },
      (e) => {
        if (gen !== sessGenRef.current) return;
        opslagRef.current = null;
        // Loginet kunne ikke læses, men en anden fane har imens fornyet det eller logget ind: læs det igen.
        if (opslag.bruger === undefined && opslag.haendelse !== undefined) { glemAlt(undefined); void genskabSession(true); return; }
        sessionFejlet(e);
      },
    );
  };
  // Loginet findes, men rollen kunne ikke slås op ('rolle'), eller loginet kunne ikke fornys ('login'). Vis aldrig »anonym« oven på en
  // aktiv, evt. privilegeret session: stands hentninger, ryd modellen og vis en eksplicit fejl (review 37).
  const [sessionFejl, setSessionFejl] = useState<false | 'rolle' | 'login'>(false);
  const sessionRef = useRef<RedSession | null>(null);
  sessionRef.current = session;
  function sessionFejlet(e: unknown) {
    console.warn('[session] kunne ikke genskabes', e);
    glemAlt(undefined);
    setSessionFejl(e instanceof Error && e.message === LOGIN_UDFALD ? 'login' : 'rolle');
    setSessionKlar(true);
  }
  const proevSessionIgen = () => {
    setSessionFejl(false);
    setSessionKlar(false);
    glemAlt(undefined);
    void genskabSession(true);
  };
  // Efter eget logout. Har generationen flyttet sig imens, har auth-eventet gjort det samme, eller en anden bruger er logget ind.
  const blevGaest = () => { glemAlt(null); setSessionFejl(false); setSession(null); setSessionKlar(true); };
  const logUdEfterFejl = async () => {
    const gen = ++sessGenRef.current;
    try { await signOut(); } catch { /* siden vises som gæst alligevel */ }
    if (gen === sessGenRef.current) blevGaest();
  };
  // Sessionsskift uden for denne komponents egen login/logout (logout i en anden fane, udløb,
  // brugerskift): SIGNED_OUT rydder straks; andre skift genskaber sessionen, hvis brugeren er en anden
  // eller profilen er opdateret. INITIAL_SESSION ignoreres (den ovenstående effekt tager den).
  useEffect(() => onAuthChange((event, userId) => {
    if (event === 'INITIAL_SESSION') return;
    // Gør tidligere sessions- og modelsvar forældede, ryd session, model, kreds og detaljer og hent igen som gæst — også når
    // session allerede er null (kold start midt i et rolleopslag). venter: en ny brugers rolle slås op, så der hentes ingen kreds imens.
    const nulstil = (venter = false) => {
      sessGenRef.current++;
      setSessionFejl(false); setSession(null); setSessionKlar(!venter);
      // Den nye brugers data bogføres først, når rollen er kendt (genskabSession); det, der hentes, før loginet er læst, glemmes dér.
      glemAlt(venter ? undefined : null);
    };
    if (event === 'SIGNED_OUT') { nulstil(); return; }
    // Eget login (doLogin) håndterer selv sin session; dets SIGNED_IN må ikke give et dobbelt opslag. Brugeren
    // noteres dog, så doLogin kan afvise sit svar, hvis en ANDEN bruger loggede ind undervejs (anden fane).
    if (loginIgangRef.current) { loginEventBrugerRef.current = userId; return; }
    // Et opslag er i gang, og intet er vist endnu: gælder hændelsen den bruger, det er ved at slå op (fx TOKEN_REFRESHED, når et udløbet login
    // fornys ved start), er der intet nyt. Er loginet ikke læst endnu, afgør opslaget selv, om det skal begynde forfra.
    const opslag = opslagRef.current;
    if (opslag?.gen === sessGenRef.current && sessionRef.current === null && event !== 'USER_UPDATED') {
      if (opslag.bruger === undefined) { opslag.haendelse = userId; return; }
      if (opslag.bruger === userId) return;
    }
    if (userId !== (sessionRef.current?.userId ?? null)) {
      // Anden bruger: den gamle redaktørstatus og model må ikke stå, mens den nye brugers rolle slås op.
      nulstil(true);
      setTimeout(() => { void genskabSession(true); }, 0);
    } else if (event === 'USER_UPDATED') {
      setTimeout(() => { void genskabSession(); }, 0);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }), []);
  const doLogin = async () => {
    if (login.busy) return; // review 22 N3: forhindr overlappende signIn-kald ved dobbelt-klik
    if (!login.email.trim() || !login.pw) { setLogin((l) => ({ ...l, err: 'Udfyld e-mail og adgangskode' })); return; }
    setLogin((l) => ({ ...l, busy: true, err: '' }));
    // Loginforsøget bindes til en generation FØR await: logout/brugerskift undervejs gør svaret forældet.
    const gen = ++sessGenRef.current;
    loginIgangRef.current = true;
    loginEventBrugerRef.current = undefined;
    setSkifterBruger(true);
    const kendteRollen = sessionKlar;
    // Blev svaret ikke taget i brug (forældet, afvist eller anden bruger), mens et auth-event kom undervejs,
    // genskabes den faktiske Supabase-session i finally — ellers går fx et brugerskift i en anden fane tabt.
    let taget = false;
    try {
      const s = await signIn(login.email, login.pw);
      if (gen !== sessGenRef.current) { setLogin((l) => ({ ...l, busy: false })); return; }
      // Review 37 W5: loggede en anden bruger ind undervejs (auth-event for et andet id), er dette svar
      // forældet; den aktive Supabase-session tilhører den anden bruger og genskabes i finally.
      const eventBruger = loginEventBrugerRef.current;
      if (eventBruger !== undefined && eventBruger !== s.userId) {
        setLogin((l) => ({ ...l, busy: false }));
        setLoginOpen(false);
        setSession(null);
        return;
      }
      taget = true;
      glemAlt(brugerNoegle(s));
      setSession(s);
      setSessionKlar(true);
      setLoginOpen(false);
      setLogin({ email: '', pw: '', err: '', busy: false });
    } catch (e) {
      setLogin((l) => ({ ...l, busy: false, err: gen === sessGenRef.current ? loginFejlTekst(e) : '' }));
    } finally {
      loginIgangRef.current = false;
      // Det samme gælder, når login'et afbrød opstartens eget opslag. Imens kan data være hentet med et andet login.
      if (!taget && (loginEventBrugerRef.current !== undefined || (!kendteRollen && gen === sessGenRef.current))) {
        setSessionKlar(false);
        glemAlt(undefined);
        void genskabSession(true);
      }
      loginEventBrugerRef.current = undefined;
      setSkifterBruger(false);
    }
  };
  const doLogout = async () => {
    const gen = ++sessGenRef.current;
    setSkifterBruger(true);
    try {
      await signOut();
      if (gen === sessGenRef.current) blevGaest();
    } finally { setSkifterBruger(false); }
  };
  const [estates, setEstates] = useState<EstateItem[] | null>(null);
  // Rækker markeret »ikke et gods«: skjult fra alle lister, men direkte link til /besiddelse/<id> viser dem (#471).
  const [ikkeGods, setIkkeGods] = useState<EstateItem[]>([]);
  // Sammenlagte godser (id → overlevende) og »hører under« (#471); tomme, til de er hentet eller hvis der ingen er.
  const [sammenlagt, setSammenlagt] = useState<ReadonlyMap<string, string>>(() => new Map());
  const [hoererUnder, setHoererUnder] = useState<HoererUnder[]>([]);
  const vaabenData = useVaabenData(mode === 'home' || mode === 'about' || mode === 'arms');
  const vaabenGrundlag = vaabenData?.grundlag;
  const [vaabenGalleri, setVaabenGalleri] = useState<{ grundlag: VaabenGrundlag; billeder: MediaItem[] } | null>(null);
  const [aboutRaekker, setAboutRaekker] = useState<AboutRaekker | null>(null);
  const [aboutFejl, setAboutFejl] = useState(false);
  const [estateId, setEstateId] = useState<string | null>(() => initialPath.estateId);
  // Ejer-relationerne for den åbne besiddelse; fejl er en tilstand, ikke en tom liste (fase 7b).
  const [estateOwners, setEstateOwners] = useState<{ status: 'henter' } | { status: 'fejl' } | { status: 'ok'; rel: EjerRelation[] }>({ status: 'henter' });
  const [ejereForsoeg, setEjereForsoeg] = useState(0);
  const [estatesFejl, setEstatesFejl] = useState(false);
  const [estateSlaegter, setEstateSlaegter] = useState<ReadonlyMap<string, readonly string[]> | null>(null); // kun til et udsnit
  const [estateInfo, setEstateInfo] = useState<EstateInfo | null>(null);
  const [estateSlaegterFejl, setEstateSlaegterFejl] = useState<string | null>(null); // den slægt, hvis side de ikke kunne hentes til; en anden prøver igen
  const [udsnitsIder, setUdsnitsIder] = useState(EMPTY_CANONICAL_IDS);
  // Detaljen bærer id'et, den er hentet for: ved et personskift ville den forrige persons detalje ellers nå den nye
  // persons side i én render (effekten nulstiller først efter renderen) — fx hof-titler i statuslinjen.
  const [detailFor, setDetailFor] = useState<{ personId: string; data: SideDetalje } | null>(null);
  const visteRef = useRef(detailFor);
  visteRef.current = detailFor;
  const [detailError, setDetailError] = useState<string | null>(null);
  const [detailForsoeg, setDetailForsoeg] = useState(0); // »Prøv igen« i personpanelets fejl
  const sidsteForsoeg = useRef(detailForsoeg);
  // Personens detaljer gemmes kort (#607 pkt 3c/3d): tilbage til en person viser dem straks, og en forhåndshentning
  // mens modellen hentes, genbruges. Én cache pr. visning; den glemmer alt, når modellen hentes forfra (log ind/ud).
  const [detaljeCache] = useState(() => lavPersonDetaljeCache());

  // Personsiden viser personens kreds, undtagen for redaktøren, ved tilbagefald, og når modellen allerede er hentet (#622; se useKreds).
  const kredsen = useKreds({
    id: parsed.mode === 'person' ? parsed.personId : null,
    klar: sessionKlar && !sessionFejl && !skifterBruger, redaktoer: erRedaktoer, bruger: session?.userId ?? null, harModel: raaModel !== null,
  });
  const { tilstand } = kredsen;
  // Før slægtslisten er hentet, vises kun standardslægten, også på personsiden: en anden slægt kan være skjult for læseren.
  const synlige = useMemo(() => (slaegtsliste.klar ? new Set(slaegter.map((s) => s.id!)) : null), [slaegtsliste.klar, slaegter]);
  const slaegtNavne = useMemo(() => Object.fromEntries(slaegter.flatMap((s) => (s.id ? [[s.id, s.navn]] : []))), [slaegter]);
  const kunSynlige = useCallback(<M extends FamilieModel>(m: M): M =>
    medSynligeSlaegter(m, synlige ?? kunStandard(m), slaegtNavne), [synlige, slaegtNavne]);
  // Slægtens side, kort og stamtræ viser kun slægtens udsnit (#622 punkt 1b), også for redaktøren; alle andre sider bruger hele registret. Det gør de også, når det
  // allerede er hentet, når der kun er én slægt, og når slægtslisten fejlede, så der intet id er at spørge med.
  const sideSlaegt = findSlaegt(parsed.slaegt, slaegter);
  const paaTraeet = parsed.mode === 'tree';
  const udsnitsside = !ukendt && !sessionFejl && !slaegtsliste.fejl && (parsed.mode === 'about' || parsed.mode === 'kort' || (paaTraeet && !!parsed.slaegt));
  const slaegtskendt = slaegterKendt && !skifterBruger;
  const udsnitAf = useUdsnit({
    slaegtId: udsnitsside && slaegter.length > 1 ? sideSlaegt?.id ?? null : null, venter: udsnitsside && !slaegtskendt, harModel: raaModel !== null,
    synlige: slaegter.map((s) => s.id).join(),
  });
  // Stamtræet begynder med udsnittet og går over til hele registret, så snart det er hentet; de andre sider bliver ved det, de viser.
  const overtaget = paaTraeet && raaModel !== null;
  const udsnitTilstand = overtaget ? 'fuld' : udsnitAf.tilstand;
  const udsnit = useMemo(() => (overtaget ? null : udsnitAf.udsnit && kunSynlige(udsnitAf.udsnit)), [overtaget, udsnitAf.udsnit, kunSynlige]);
  // Den model, siden slår op i. Et udsnit kan mangle andre slægters personer; derfor må kun det, der er skrevet til udsnit, læse herfra.
  const model = useMemo(() => raaModel && kunSynlige(raaModel), [raaModel, kunSynlige]);
  const grundlag: Model | null = udsnit ? udsnittetsModel(udsnit) : model;
  const standardId = grundlag && standardSlaegtId(grundlag);
  const arms = useMemo<ArmsItem[] | null>(() => {
    if (!vaabenData || (!slaegtsliste.klar && !slaegtsliste.fejl && vaabenData.grundlag.koblinger.length > 0)) return null; // er de koblet, ventes på slægtslisten
    return synligeVaaben(vaabenData, slaegter, standardId, mode === 'about' && slaegter.length > 1 ? slug : null);
  }, [vaabenData, slaegter, slaegtsliste.klar, slaegtsliste.fejl, standardId, mode, slug]);
  const kreds = useMemo(() => kredsen.kreds && kunSynlige(kredsen.kreds), [kredsen.kreds, kunSynlige]);
  const ramme = useMemo(() => kredsen.ramme && kunSynlige(kredsen.ramme), [kredsen.ramme, kunSynlige]);
  // Slægtens egne sider: kun dens personer, linjer, besiddelser og steder. Med én synlig slægt opdeles intet.
  // slaegtPersoner: hvem slægtens stamtræ kan vise, også nær familie fra andre slægter. Listerne er slaegtModel.persons, kun slægtens egne og ægtefæller.
  // Af et udsnit kun den slægt, det er hentet for.
  const slaegtPersoner = useMemo(() => (grundlag && slaegter.length > 1
    ? slaegter.filter((s) => !udsnit || s === sideSlaegt).map((slaegt) => ({ slaegt, personer: slaegtensPersoner(grundlag, slaegt.id!) })) : null), [grundlag, udsnit, sideSlaegt, slaegter]);
  const slaegtModel = grundlag && slaegtPersoner && sideSlaegt?.id ? modelForSlaegt(grundlag, sideSlaegt.id) : grundlag;
  const personerHer = slaegtPersoner?.find((s) => s.slaegt.slug === parsed.slaegt)?.personer ?? null;
  const feedModel = useMemo(() => (slaegtModel && slaegtModel !== grundlag ? kunModellensPersoner(slaegtModel) : slaegtModel), [slaegtModel, grundlag]);
  // »Prøv igen« under en lang ventetid. Et eget login eller logout, der hænger, kan ikke afbrydes, og så længe spærrer det: siden genindlæses.
  const proevRollenIgen = skifterBruger ? () => window.location.reload() : proevSessionIgen;
  const proevKredsIgen = tilstand !== 'venter' ? kredsen.proevIgen : proevRollenIgen;
  const proevUdsnitIgen = udsnitTilstand !== 'venter' ? udsnitAf.proevIgen : skifterBruger || !sessionKlar ? proevRollenIgen : slaegtsliste.proevIgen;
  // Det, siden viser: kredsen på en personside, ellers den fulde model. Kredsens person er adressens, uanset hvilken post der er linket til.
  const sideModel = tilstand !== 'fuld' ? kreds : udsnit ?? model;
  const sideFokus = kreds ? kreds.fokusId : focusId;
  // Viser siden den fulde model (eller venter på den)? Kun da vises modellens egne fejl og beskeder.
  // `adressenVenter`: stamtræets adresse peger på en, udsnittet ikke kender helt; så er det hele registret, der skal vises.
  const [adressenVenter, setAdressenVenter] = useState(false);
  // Den, læseren har valgt i træet, må være alle, når hele registret er hentet; af et udsnit kun slægtens egne og deres ægtefæller. Kun de er hentet
  // med hele deres familie.
  const kendteHelt = useMemo(() => (udsnit ? new Set(slaegtModel!.persons.map((p) => p.id)) : null), [udsnit, slaegtModel]);
  const [ventende, setVentende] = useState<Ventende | null>(null);
  // Står der allerede et træ, bliver det stående, mens adressens person hentes, også hvis det fejler.
  const traeStaar = !!focusId && !!kendteHelt?.has(focusId);
  const modelSynlig = !ukendt && !sessionFejl && tilstand === 'fuld' && (udsnitTilstand === 'fuld' || (paaTraeet && adressenVenter && !traeStaar));
  const venterPaaResten = paaTraeet && !!udsnit && (!!ventende || adressenVenter);

  // review 27 R2: udtrukket til en genkaldelig funktion, så fejlskærmens "Prøv igen"-knap
  // kan forsøge indlæsningen igen uden hard-reload (Supabase free-tier pauser efter 7 dages
  // inaktivitet — første kald efter en pause kan derfor fejle og lykkes ved forsøg nr. 2).
  // Generationstæller (review 37 W5): et sent svar fra en tidligere hentning (fx den anonyme,
  // eller redaktørens) må ikke overskrive den nyeste models data ved login/logout-skift.
  const loadGenRef = useRef(0);
  // Er der sat en hentning i gang (eller lykkedes den)? Falsk, når ingen side endnu har haft brug for modellen, eller den er glemt.
  const bestiltRef = useRef(false);
  const [modelGlemt, setModelGlemt] = useState(0); // tælles op, når modellen er glemt, så en side, der viser den, henter igen
  // Slægtskabslinjens plads holdes fra første tegning, til modellen lander. Fejlede hentningen i baggrunden, holdes ingen plads, før der hentes igen.
  const [baggrundFejlede, setBaggrundFejlede] = useState(false);
  // »Prøv igen« på linjen om manglende oplysninger er i gang (#444 §3).
  const [henterIgen, setHenterIgen] = useState(false);
  // Er der sat geo i gang for den viste model? (se geo-effekten nedenfor)
  // Den model (dens loadGeo), stederne sidst blev bedt om for; en ny model har ingen og henter dem derfor altid selv.
  const geoHentetForRef = useRef<AppModel['loadGeo'] | null>(null);
  // Ét forsøg på at hente modellen. »Prøv igen« under langsomt net (R38-14) starter et mere ved siden af det første: første
  // svar vinder, og først når alle er fejlet, vises fejlen.
  const forsoegRef = useRef({ gen: 0, iGang: 0, landet: false });
  const [langsomt, setLangsomt] = useState(false);
  const langsomUr = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(langsomUr.current), []);
  const startForsoeg = useCallback(() => {
    const f = forsoegRef.current;
    const aktuelt = () => f.gen === loadGenRef.current && !f.landet;
    f.iGang++;
    setLangsomt(false);
    clearTimeout(langsomUr.current);
    langsomUr.current = setTimeout(() => { if (aktuelt()) setLangsomt(true); }, LANGSOMT_MS);
    loadModel().then((m) => {
      if (!aktuelt()) return;
      f.landet = true;
      clearTimeout(langsomUr.current);
      setModel(m);
    }).catch((e) => {
      console.warn('[Folgesvend] model-hentning fejlede:', describeErr(e));
      f.iGang--;
      if (!aktuelt()) return;
      if (f.iGang > 0) { setLangsomt(true); return; }
      clearTimeout(langsomUr.current);
      setErr('fejl');
    });
  }, []);
  const proevModelIgen = () => { if (forsoegRef.current.gen === loadGenRef.current && !forsoegRef.current.landet) startForsoeg(); };
  const loadData = useCallback(() => {
    const gen = ++loadGenRef.current;
    setErr(null);
    setBaggrundFejlede(false);
    setHenterIgen(false); // et igangværende »Prøv igen« er nu forældet
    bestiltRef.current = true;
    // Den rå fejl (og udviklerens RLS-hint) går til konsollen; læseren får en forklaring i ord.
    forsoegRef.current = { gen, iGang: 0, landet: false };
    startForsoeg();
  }, [startForsoeg]);
  // Alt, der er hentet for den tidligere læser, glemmes, før noget nyt hentes: model, kreds, gemte kredse, detaljer og svar på vej. Kaldes
  // direkte ved hvert sessionsskift; en effekt ville komme en render for sent. Kun setters og refs, så auth-lytterens første udgave dur.
  const glemKreds = kredsen.glem, glemUdsnit = udsnitAf.glem;
  const glemAlt = useCallback((bruger: string | null | undefined) => {
    dataBrugerRef.current = bruger;
    loadGenRef.current++;
    bestiltRef.current = false;
    clearTimeout(langsomUr.current);
    setLangsomt(false);
    setHenterIgen(false);
    setErr(null);
    setBaggrundFejlede(false);
    setModel(null);
    setVentende(null);
    setModelGlemt((n) => n + 1);
    glemKreds();
    glemUdsnit();
    detaljeCache.ryd();
    setDetailFor(null);
    setEstateInfo(null);
    setEstateSlaegter(null);
    setEstateSlaegterFejl(null);
    setUdsnitsIder(EMPTY_CANONICAL_IDS);
  }, [glemKreds, glemUdsnit, detaljeCache]);
  // Henter modellen igen, mens den viste side bliver stående (#444 §3). Kun en komplet model tages i brug; er den
  // stadig ufuldstændig, eller fejler hentningen, beholdes den viste. Generationstælleren kasserer svaret ved log ind/ud.
  const hentIgen = () => {
    const gen = ++loadGenRef.current;
    setHenterIgen(true);
    loadModel().then((m) => {
      if (gen !== loadGenRef.current || m.ufuldstaendig) return;
      // Den hentede geo-kæde følger med, til den nye er hentet, så et åbent kort ikke tømmes. Er modellen ryddet
      // imens, må den ikke genopstå.
      setModel((cur) => (cur ? { ...m, geo: cur.geo } : cur));
    })
      .catch((e) => console.warn('[Folgesvend] ny model-hentning fejlede:', describeErr(e)))
      .finally(() => { if (gen === loadGenRef.current) setHenterIgen(false); });
  };
  // Resolv et (evt. alias-)id til dets kanoniske (samme_som-collapse). canonicalIdById bor på
  // modellen; alle indgående id'er (fokus, rel, mig) resolves gennem det. Memoized på
  // canonicalIdById (ikke model) — /simplify-fund: en ustabil canon-reference hver render fik
  // useBookmarks' re-normaliserings-useEffect til at genkøre unødigt ved hvert tastetryk.
  const canon = useCallback((id: string) => sideModel?.canonicalIdById?.[id] ?? id, [sideModel?.canonicalIdById]);
  // »Mig« er sjældent i kredsen, og et gemt id kan være en kopi: altid den fulde models id.
  const mig = useMig(meId, grundlag, !!udsnit, session?.userId ?? null);
  const meCanon = meId ? mig?.id ?? grundlag?.canonicalIdById?.[meId] ?? meId : null;
  // Startkæden: stamtræets seneste fokus → mig → slægtens stamfader; kanoniske id'er, kun personer i modellen.
  const traeStart = (m: Model): string | null => {
    const tf = traeFokusRef.current;
    // På en slægts stamtræ begyndes der hos en af dens egne; ellers åbnede en ny slægt på den person, læseren sidst så i en anden.
    // Menuens stamtræ (uden slægt) gætter ikke på en stamfader; er der intet at begynde med, spørger siden.
    return vaelgStartFokus([tf ? canon(tf) : null, meCanon, parsed.slaegt ? slaegtensStamfader(slaegtModel ?? m) : null], (id) => !!m.byId[id] && (!personerHer || personerHer.has(id)));
  };
  // Path-syncen kører kun ved ny adresse/model; den seneste startkæde (mig kan skifte) læses via ref.
  const traeStartRef = useRef(traeStart);
  traeStartRef.current = traeStart;
  // Bogmærker (web v3 Slice 1) — localStorage, kanonisk via canon(). bmSort default 'linje'
  // (designets første segment, spec §4). slaegtOpen = slægt-vælger-modal på header-chippen.
  // Et bogmærke kan ligge på en af personens andre poster. Id'erne fra de besøgte slægters udsnit samles, så bogmærkerne ikke hentes igen ved hver side,
  // heller ikke når hele registret lander i baggrunden, mens et udsnit vises.
  const nyeIder = udsnit?.canonicalIdById;
  if (nyeIder && Object.keys(nyeIder).some((id) => udsnitsIder[id] !== nyeIder[id])) setUdsnitsIder({ ...udsnitsIder, ...nyeIder });
  const bookmarks = useBookmarks(ukendt ? null : session?.userId ?? null, udsnit ? udsnitsIder : model?.canonicalIdById ?? udsnitsIder);
  const saveOrPrompt = useCallback(
    (id: string) => { if (bookmarks.canSave) bookmarks.toggle(id); else setLoginOpen(true); },
    [bookmarks],
  );
  const [bmSort, setBmSort] = useState<BookmarkSort>('linje');
  // aabnerRef = elementet, der åbnede slægtsvælgeren (bjælkens »Skift slægt«), så Esc kan sende fokus tilbage dertil.
  const menuKnap = useRef<HTMLButtonElement>(null);
  const aabnerRef = useRef<HTMLElement | null>(null);
  // Åbneren sendes med fra klikket: Safari fokuserer ikke knapper ved museklik, så
  // document.activeElement ville være body, og Esc ville sende fokus derhen.
  const setMenuAaben = useCallback((aaben: boolean, returFokus = false, aabner?: HTMLElement | null) => {
    if (aaben) aabnerRef.current = aabner ?? menuKnap.current;
    setMenuAabenState(aaben);
    // Den gemte åbner kan være forsvundet (fx efter skift til bred skærm): så menuknappen eller selve siden.
    if (!aaben && returFokus) (aabnerRef.current?.isConnected ? aabnerRef.current : menuKnap.current ?? centerRef.current)?.focus();
  }, []);
  // De senest besøgte slægter (forsiden og »Skift slægt«). Kun gyldige slugs gemmes.
  const [besoegte, setBesoegte] = useState(laesBesoegte);
  // Stabil array-reference til BookmarksView — /simplify-fund: [...bookmarks.ids] i JSX'et
  // nedenfor gav en NY array hvert render, hvilket ville nulstille en useMemo i BookmarksView.
  const bookmarkIds = useMemo(() => [...bookmarks.ids], [bookmarks.ids]);

  // Besiddelserne hentes, når læseren kommer til en side, der viser dem (#622): forsiden, slægtssiden, besiddelser og
  // søgning. En fejl giver en tom liste til feedet, men besiddelsessiderne siger fejlen og kan prøve igen. Et ukendt id i
  // adressen siges på siden (fase 7b), ikke ved et tavst skift til listen.
  const viserEstates = (mode === 'kort' && slaegter.length > 1) || mode === 'faelleskort' || mode === 'home' || mode === 'about' || mode === 'estates' || mode === 'soeg';
  // Kaldet er i gang: `estates` er stadig null, hvis læseren skifter væk og tilbage imens.
  const estatesHentesRef = useRef(false);
  useEffect(() => {
    if (!viserEstates || estates || estatesFejl || estatesHentesRef.current) return;
    estatesHentesRef.current = true;
    fetchEstates().then((d) => { setSammenlagt(d.sammenlagt); setHoererUnder(d.hoererUnder); setIkkeGods(d.ikkeGods); setEstates(d.estates); })
      .catch(() => { estatesHentesRef.current = false; setEstates([]); setEstatesFejl(true); });
  }, [viserEstates, estates, estatesFejl]);
  const slaegterneFejlede = udsnit !== null && !paaTraeet && !estateSlaegter && estateSlaegterFejl === slug; // stamtræet viser ingen besiddelser
  const manglerEstateSlaegter = udsnit !== null && !paaTraeet && !estateSlaegter && !slaegterneFejlede;
  useEffect(() => {
    if (!manglerEstateSlaegter) return;
    let aktiv = true; // et svar til den forrige læser bruges ikke: ved et skift af login er udsnittet væk et øjeblik
    fetchBesiddelseSlaegter().then(
      (s) => { if (aktiv) setEstateSlaegter(s); },
      (e) => { if (!aktiv) return; console.warn('[besiddelser] slægterne kunne ikke hentes:', e); setEstateSlaegterFejl(slug); },
    );
    return () => { aktiv = false; };
  }, [manglerEstateSlaegter, slug]);
  // Et link til et sammenlagt gods (/besiddelse/405) ender på det gods, det blev lagt ind i — som alias-personer (replace).
  useEffect(() => {
    if (mode !== 'estates' || !estateId) return;
    const kanonisk = estateKanonisk(estateId, sammenlagt);
    if (kanonisk === estateId) return; // også ved en kreds: ingen pingpong (estateKanonisk)
    setEstateId(kanonisk);
    navigate(estatePath(kanonisk), { replace: true, state: window.history.state });
  }, [mode, estateId, sammenlagt]);
  useEffect(() => {
    if (mode !== 'arms' || !vaabenGrundlag || vaabenGrundlag === TOMT_VAABENGRUNDLAG || vaabenGalleri?.grundlag === vaabenGrundlag) return;
    let aktiv = true;
    const tilknyttede = new Set(Object.values(vaabenGrundlag.medierPrVaaben).flat().map((m) => m.id));
    void fetchVaabenGalleri().then((billeder) => {
      if (aktiv) setVaabenGalleri({ grundlag: vaabenGrundlag, billeder: billeder.filter((m) => !tilknyttede.has(m.id)) });
    });
    return () => { aktiv = false; };
  }, [mode, vaabenGrundlag, vaabenGalleri]);
  useEffect(() => { if (mode === 'about' && !aboutRaekker && !aboutFejl) fetchAbout().then(setAboutRaekker).catch(() => setAboutFejl(true)); }, [mode, aboutRaekker, aboutFejl]);
  // Slægtens egne tekster; id'et kommer fra listen, før den fra modellen. Kendes det ikke endnu, er indledningen stadig på vej.
  const aboutId = sideSlaegt?.id ?? standardId ?? null;
  // Hverken listen eller modellen siger, hvilken slægt siden er: en fejl med »Prøv igen«, aldrig alle slægters tekster.
  const aboutUkendt = aboutId === null && slaegtsliste.fejl && grundlag !== null;
  const about = useMemo<AboutSection[] | null>(() => (aboutRaekker && aboutId !== null ? byggAboutSections(aboutRaekker.rows, aboutRaekker.lineageRows, aboutId) : null), [aboutRaekker, aboutId]);
  // Gods-detalje-fetches (review 15 M3): cancelled-guard så en sen resolver for gods A ikke
  // permanent overskriver gods B's data, når man skifter gods hurtigt.
  // Review 36 P1: hentes først, når modellen er landet (ejerrækken bygges alligevel først med modellen), og afhænger
  // kun af canonicalIdById — geo-svaret laver et nyt model-objekt ({ ...m, geo }), men delfelterne er de samme.
  const modelKlar = model !== null;
  const sideKlar = sideModel !== null;
  const canonicalIdById = model?.canonicalIdById;
  useEffect(() => {
    if (!estateId || !modelKlar) return;
    let cancelled = false;
    setEstateOwners({ status: 'henter' });
    // model læses kun for canonicalIdById (deraf afhængigheden nedenfor).
    fetchEstateOwners(estateId, model).then((rel) => { if (!cancelled) setEstateOwners({ status: 'ok', rel }); }).catch(() => { if (!cancelled) setEstateOwners({ status: 'fejl' }); });
    return () => { cancelled = true; };
  }, [estateId, modelKlar, canonicalIdById, ejereForsoeg]);
  // Antal ejere pr. besiddelse talt mod modellen (samme person i flere udgaver er én ejer; skjulte tælles ikke).
  // Et udsnit har måske ikke alle ejere: så siges intet antal, og slægten er databasens svar. Uden det svar vises ingen besiddelser.
  const estatesVist = useMemo(() => {
    if (!estates || !grundlag) return udsnitsside ? null : estates;
    const taelt = (e: EstateItem) => (e.ejerIds ? { ...e, ownerCount: antalEjere(e.ejerIds, grundlag) } : e);
    if (!udsnit) return estates.map(taelt);
    if (!estateSlaegter) return slaegterneFejlede ? INGEN_ESTATES : null;
    const ukendte = estates.filter((e) => !estateSlaegter.has(e.id));
    if (ukendte.length) console.warn('[besiddelser] slægten er ikke i svaret for', ukendte.length);
    const kendt = (id: string) => !!grundlag.byId[grundlag.canonicalIdById?.[id] ?? id];
    return estates.flatMap((e) => {
      const slaegtIder = estateSlaegter.get(e.id);
      return slaegtIder ? [{ ...taelt(e), slaegtIder, ...((e.ejerIds ?? []).every(kendt) ? {} : { ownerCount: 0 }) }] : [];
    });
  }, [estates, grundlag, udsnit, udsnitsside, estateSlaegter, slaegterneFejlede]);
  // Slægtens egne besiddelser (gennem ejerne).
  const estatesHer = useMemo(() => (estatesVist && grundlag && slaegtPersoner && sideSlaegt
    ? estatesVist.filter((e) => besiddelsensSlaegter(e, grundlag, slaegter).some((s) => s.slug === sideSlaegt.slug)) : estatesVist), [estatesVist, grundlag, slaegtPersoner, slaegter, sideSlaegt]);
  const denneBesiddelse = estateId ? estatesVist?.find((e) => e.id === estateId) ?? ikkeGods.find((e) => e.id === estateId) ?? null : null;
  const besiddelsensSlaegt = denneBesiddelse && model && slaegtPersoner ? besiddelsensSlaegter(denneBesiddelse, model, slaegter)[0] : null;
  const besiddelsesSlug = besiddelsensSlaegt?.slug ?? slug;
  const besiddelseUdenSlaegt = !!(denneBesiddelse && model && slaegtPersoner) && !besiddelsensSlaegt; // står kun i søgningen
  const geoHer = useMemo(() => {
    const geo = grundlag?.geo;
    if (!geo || geo === EMPTY_GEO || !personerHer || !slaegtModel) return geo;
    return estatesHer || estatesFejl ? slaegtensGeo(geo, new Set(slaegtModel.persons.map((p) => p.id)), new Set((estatesHer ?? []).map((e) => e.id))) : EMPTY_GEO; // besiddelserne er på vej
  }, [grundlag?.geo, personerHer, slaegtModel, estatesHer, estatesFejl]);
  const kortModel = useMemo(() => (slaegtModel && geoHer && geoHer !== slaegtModel.geo ? { ...slaegtModel, geo: geoHer } : slaegtModel), [slaegtModel, geoHer]);
  const ejere: EjereTilstand = useMemo(() => (estateOwners.status !== 'ok' ? estateOwners
    : model ? { status: 'ok', raekke: byggEjerraekke(estateOwners.rel, model) } : { status: 'henter' }), [estateOwners, model]);
  // Hentes igen for en ny læser (modelGlemt): hendes rettigheder kan være andre, og den tidligeres billedadresser kan ikke fornys.
  useEffect(() => {
    if (!estateId) return;
    let cancelled = false;
    setEstateInfo(null);
    fetchEstateInfo(estateId).then((info) => { if (!cancelled) setEstateInfo(info); }).catch(() => { if (!cancelled) setEstateInfo({ narrativ: '', sted: '', media: [] }); });
    return () => { cancelled = true; };
  }, [estateId, modelGlemt]);
  // Detalje (bio/embeder/godser) for fokus-personen — til højre-panelet.
  // Review 36 P1: hentes ÉN gang pr. (fokus, forsøg, rolle), efter modellen er landet — før den mangler
  // medlems-id'erne og bog-nummeret (manglerBogNummer ville fejlagtigt være sand). Effekten afhænger af de delfelter,
  // den læser, ikke af hele modellen: geo-svaret laver et nyt model-objekt ({ ...m, geo }) med de samme delfelter, mens
  // en ny model efter log ind/ud har nye delfelter (RLS kan ændre medlemmerne) og derfor henter igen.
  const fokusPerson = sideFokus ? sideModel?.byId[sideFokus] : undefined;
  const fokusKilder = sideFokus ? sideModel?.sourcesBy?.[sideFokus] : undefined;
  const modelUdgaver = sideModel?.udgaver;
  const modelUdgaveForPersonRaekke = sideModel?.udgaveForPersonRaekke;
  // Foldet person: hent detalje for ALLE medlems-id'er (narrativ/relationer unioneres — spec §8).
  // Begge følger indholdet og ikke objektet: går stamtræet fra udsnittet til hele registret, er det stadig den samme person, og intet hentes igen.
  const medlemmerNu = sideFokus && fokusPerson ? personMemberIds(sideFokus, fokusPerson) : null;
  const fokusMedlemmer = useSammeIndhold(medlemmerNu, medlemmerNu?.join() ?? '');
  // Ingen bog-nummer (typisk en ægtefælle) → hent proveniens fra citationerne i stedet.
  const manglerBogNummer = !(fokusKilder?.length);
  const kontekstNu = useMemo(() => ({ udgaver: modelUdgaver ?? [], udgaveForPersonRaekke: modelUdgaveForPersonRaekke ?? {} }), [modelUdgaver, modelUdgaveForPersonRaekke]);
  const udgaveKontekst = useSammeIndhold(kontekstNu, JSON.stringify([kontekstNu.udgaver, fokusMedlemmer?.map((id) => kontekstNu.udgaveForPersonRaekke[id] ?? null)]));
  // En gemt detalje vises allerede i første render efter personskiftet, ikke først efter effekten (ellers ét »Henter …«).
  const detail = detailFor && detailFor.personId === sideFokus ? detailFor.data
    : sideFokus && fokusMedlemmer && sessionKlar ? detaljeCache.slaaOp(sideFokus, fokusMedlemmer, manglerBogNummer, erRedaktoer, udgaveKontekst) : null;
  // Modellen ryddet eller hentet forfra (log ind/ud: RLS kan ændre medlemmer og tekster) → glem de gemte detaljer. Ikke
  // ved den første model: forhåndshentningen fra før modellen skal bruges.
  const forrigePersoner = useRef(model?.persons);
  useEffect(() => {
    if (forrigePersoner.current && model?.persons !== forrigePersoner.current) detaljeCache.ryd();
    forrigePersoner.current = model?.persons;
  }, [model?.persons, detaljeCache]);
  // Ny bruger (også en genskabt session): en detalje hentet, mens siden endnu ikke kendte brugeren, kan være hentet med et
  // andet login, end nøglen (redaktør/gæst) siger. Derfor glemmes alt, og cachen bruges først, når sessionen er slået op.
  const cacheBruger = session?.userId ?? null;
  const forrigeBruger = useRef(cacheBruger);
  useEffect(() => {
    if (cacheBruger !== forrigeBruger.current) detaljeCache.ryd();
    forrigeBruger.current = cacheBruger;
  }, [cacheBruger, detaljeCache]);
  // #607 pkt 3c: mens modellen hentes, begyndes der på personens detalje med et gæt på medlemmerne (personens egne
  // samme_som-naboer). Modellens hentning nedenfor genbruger den, når medlemmerne passer. Kredsen kender medlemmerne selv.
  useEffect(() => {
    if (!modelSynlig || !focusId || modelKlar || !sessionKlar) return;
    let aktiv = true;
    hentSammeSomNaboer(supabase, focusId).then(
      (naboer) => { if (aktiv) detaljeCache.forhaandsHent(focusId, [focusId, ...naboer], erRedaktoer); },
      () => {}, // kun et forsprang; modellens hentning prøver selv
    );
    return () => { aktiv = false; };
  }, [modelSynlig, focusId, modelKlar, sessionKlar, erRedaktoer, detaljeCache]);
  // Klik videre inden for kredsen: den viste kreds kender allerede den næstes poster, så detaljen hentes samtidig med hendes kreds. Har den flere
  // poster, passer nøglen ikke, og effekten nedenfor henter igen. Rammen findes kun, når rollen er kendt, og intet login er i gang; redaktøren har ingen.
  useEffect(() => {
    if (!ramme) return;
    const id = ramme.fokusId;
    detaljeCache.forhaandsHent(id, personMemberIds(id, ramme.byId[id]), false, !ramme.sourcesBy?.[id]?.length);
  }, [ramme, detaljeCache]);
  useEffect(() => {
    if (!sideFokus) { setDetailFor(null); setDetailError(null); return; }
    if (skifterBruger) return; // det viste bliver stående, og intet nyt hentes
    setDetailError(null);
    if (!sideKlar || !fokusMedlemmer || !sessionKlar) { setDetailFor(null); return; }
    if (ukendt) return; // fokus bliver stående fra den forrige side
    const gemt = detaljeCache.slaaOp(sideFokus, fokusMedlemmer, manglerBogNummer, erRedaktoer, udgaveKontekst);
    // Redaktøren kan have rettet personen i en anden fane: en gemt detalje over 10 s vises, mens en frisk hentes.
    const forny = !!gemt && detaljeCache.skalFornyes(sideFokus, fokusMedlemmer, erRedaktoer);
    let current = true;
    // Teksten vises straks; billeder, embeder, besiddelser og kilder sættes ind, når de lander (R38-23, #622 trin 4). En fornyelse beholder de
    // viste imens. Kunne de nye ikke hentes, bliver de viste også stående. Et svar fra en ældre hentning end den viste bruges ikke.
    let viste: SideDetalje | null = null;
    // Retter kun det, der stadig vises for personen: er det glemt imens (log ud), kommer det ikke igen.
    const ret = (lav: (nu: SideDetalje) => SideDetalje) => setDetailFor((nu) => (nu?.personId === sideFokus ? { personId: sideFokus, data: lav(nu.data) } : nu));
    const vis = (data: SideDetalje) => {
      viste = data;
      setDetailFor((nu) => ({ personId: sideFokus, data: beholdViste(data, nu?.personId === sideFokus ? nu.data : null) }));
      naarSenere(data, (del) => { if (current && viste === data) ret((nu) => beholdViste({ ...nu, ...del }, nu)); });
    };
    // »Prøv igen« ved en enkelt del (fx kilderne): teksten bliver stående, mens der hentes, og hvis det fejler igen.
    const igen = sidsteForsoeg.current !== detailForsoeg && visteRef.current?.personId === sideFokus;
    sidsteForsoeg.current = detailForsoeg;
    const fejl = (ja: boolean) => ret((nu) => ({ ...nu, navneFejl: ja && !nu.offices, kilderFejl: ja && !nu.sources }));
    if (gemt) vis(gemt); else if (igen) fejl(false); else setDetailFor(null);
    if (gemt && !forny) return () => { current = false; };
    // Redaktøren får også kladder for medlemmer, gæster ikke kan se (decisions 2026-11-13); et rolleskift henter igen.
    detaljeCache.hent(sideFokus, fokusMedlemmer, manglerBogNummer, udgaveKontekst, erRedaktoer, { forny }).then(
      (next) => { if (current) vis(next); },
      (e) => {
        if (!current) return;
        console.warn('[Folgesvend] persondetalje fejlede:', e);
        // Fejler fornyelsen, står den gemte detalje; kun uden en vist detalje er det en fejl for læseren.
        if (igen) fejl(true); else if (!forny) setDetailError(String((e as Error)?.message ?? e));
      },
    );
    return () => { current = false; };
  }, [ukendt, sideFokus, sideKlar, fokusMedlemmer, manglerBogNummer, udgaveKontekst, detailForsoeg, erRedaktoer, sessionKlar, skifterBruger, detaljeCache]);

  // Sidens fil hentes, så snart adressen kendes, ikke først når modellen er landet og siden tegnes. Fejl siges af siden.
  useEffect(() => {
    if (!erUkendt(mode)) void hentSide(SIDER[mode as keyof typeof SIDER]).catch(() => {});
  }, [mode]);
  // De øvrige sider hentes i baggrunden, når den viste side har sine data; på personsiden også biografien, så de ikke
  // deler linjen med den. Præsenslisten ikke for gæster.
  const sidenVist = tilstand === 'findesIkke' || (sideKlar && (mode !== 'person' || !!detail || !!detailError || !fokusPerson));
  const loggetInd = !!session;
  useEffect(() => {
    // Det hentede og ikke det viste: en slægt, der endnu ikke er bekræftet, er grunden til at spørge.
    const lag = (kredsen.kreds ?? udsnitAf.udsnit ?? raaModel)?.lineage;
    if (sidenVist && lag && Object.keys({ ...lag.byPerson, ...lag.udenLinje }).length > 0) setPersonensSlaegt(true);
  }, [sidenVist, kredsen.kreds, udsnitAf.udsnit, raaModel]);
  useEffect(() => {
    if (!sidenVist || !sessionKlar) return;
    return naarLedig(() => {
      for (const [navn, hent] of Object.entries(SIDER)) {
        if (navn !== 'praesens' || loggetInd) void hentSide(hent).catch(() => {});
      }
    });
  }, [sidenVist, sessionKlar, loggetInd]);

  const persons = slaegtModel?.persons ?? INGEN_PERSONER; // på en slægts sider kun dens egne
  const linjeList = useMemo(() => synligeLinjer(slaegtModel?.lineage?.list ?? []), [slaegtModel]);
  // Listens nøgler er kanoniske (én pr. linje på tværs af udgaver); filtret slår op i samme nøglerum.
  const linjeByPerson = useMemo(() => kanoniskeLinjerPrPerson(grundlag?.lineage), [grundlag]);
  const valgtLinje = linjeList.some((l) => l.linje === activeLinje) ? activeLinje : null; // en linje valgt i en anden slægt gælder ikke her
  // Browse-listen (§9.1) + gren-filter (§9.2) — al logik i buildBrowse (ren + testet).
  // bmOnly (§4/§9.e) filtrerer kilde-personerne til bogmærkede før browse-logikken. bmDep gør at
  // et bogmærke-toggle KUN re-kører browse når filteret faktisk er tændt (ellers stabil null).
  const bmDep = bmOnly ? bookmarks.viste : null; // bliver stående, mens listen hentes igen til et nyt id-kort
  const browse = useMemo(() => {
    const bmSet = bmDep;
    const src = bmSet ? persons.filter((p) => bmSet.has(p.id)) : persons;
    return buildBrowse(src, query, browseSort, activeLetter, { linjeByPerson, activeLinje: valgtLinje, andreNavne: (p) => (grundlag ? andreNavne(grundlag, p.id, p.name) : []) });
  }, [grundlag, persons, linjeByPerson, query, browseSort, activeLetter, valgtLinje, bmDep]);

  // /soeg (fase 6b): adressen er eneste kilde til søgeord og filtre; ændringer skrives i adressen (replace).
  const soegFiltreNu = useMemo(() => soegFiltre(loc.search), [loc.search]);
  const bogmaerkeSaet = useMemo(() => (bookmarks.canSave && bookmarkIds.length ? new Set(bookmarkIds) : null), [bookmarks.canSave, bookmarkIds]);

  // Er vi i familie? Adressen er eneste kilde til de to valgte personer (kanoniske id'er; et ukendt id bevares,
  // så siden kan sige, at personen i linket ikke findes).
  const relA = parsed.mode === 'relate' && parsed.relA ? canon(parsed.relA) : null;
  const relB = parsed.mode === 'relate' && parsed.relB ? canon(parsed.relB) : null;
  const findSlaegtskab = (a: string | null, b: string | null) => {
    setMenuAabenState(false);
    setMode('relate');
    navigate(slaegtskabPath(a ? canon(a) : null, b ? canon(b) : null));
  };

  // Navigér til en person i STAMTRÆET — kanoniserer id'et, tvinger mode til 'tree' (matcher
  // hvordan et sidebar-/detalje-panel-klik altid har betydet "vis denne person i træet",
  // uanset hvilken fane man kom fra) og pusher en NY browser-historik-post. URL'en ER nu
  // selve tilbage-stakken — DetailPanel's "◄ Tilbage" er blot window.history.back().
  // Rydder søge-resultaterne (§4): de tre flag der driver showSearchResults. Linje-/bogstav-
  // filtre er browse-præferencer og bevares (og er alligevel uden effekt når resultaterne skjules).
  const clearSearch = () => { setQuery(''); setBmOnly(false); setBrowsing(false); };
  // To handlinger: »vis i træet« (træets egne klik → …/stamtrae?fokus=<id>, panelet åbner og
  // slægtsbjælken bliver stående) og »vis person« (feed, søgning, bogmærker, familien på personsiden
  // → /person/<id>). href og klik bruger samme funktion, så cmd-klik åbner samme adresse som et klik.
  const her = parsed.slaegt && personerHer ? { slug: parsed.slaegt, personer: personerHer } : null;
  // Menuens stamtræ bliver på tværs af slægterne, også når man går fra person til person.
  const traePath = (id: string) => stamtraePath(parsed.mode === 'tree' && !parsed.slaegt ? null : traeSlug(grundlag, id, slaegter, her), id);
  // Det, der venter, glemmes ved enhver ny adresse, også browserens Tilbage; gør læseren noget andet i træet, glemmer træet det selv.
  useEffect(() => { setVentende((v) => (v?.slags === 'aarbog' ? v : null)); }, [parsed]); // kolonnerne venter stadig; de glemmes, når de lukkes
  // En, udsnittet ikke kender helt, tegnes ikke: træet om hende ville mangle folk. Står der allerede et træ, er fokus stadig dets.
  const traeFokus = kendteHelt && focusId && !kendteHelt.has(focusId) ? null : focusId;
  const resten: Resten = kendteHelt ? {
    helt: false, kender: (id) => kendteHelt.has(id), venter: ventende, henter: !!ventende || adressenVenter, fejlede: baggrundFejlede,
    vent: (v) => { setVentende(v); if (v && baggrundFejlede) loadData(); }, proevIgen: loadData,
  } : { ...HELE, venter: ventende, vent: setVentende };
  const visPersonPath = (id: string) => (mode === 'tree' ? traePath(id) : personPath(id));
  const visPerson = (id: string) => {
    const cid = canon(id);
    setFocusId(cid);
    setMode('person');
    clearSearch();
    navigate(personPath(cid));
  };
  const navigateTree = (id: string) => {
    const cid = canon(id);
    if (kendteHelt && mode === 'tree' && !kendteHelt.has(cid)) { clearSearch(); resten.vent({ slags: 'midte', id }); return; }
    setVentende(null);
    if (mode === 'tree' && cid === focusId) {
      // Allerede i træet med personen i fokus (»Skift« eller »Centrér« på fokus): ingen ny historikpost og ingen
      // nulstilling af »Tilbage til …«. Træet bygges stadig om personen, og valget noteres (#532). Replace, så
      // adressen får fokus med, hvis den mangler (kold start på /stamtrae uden ?fokus=), og forbliver delbar.
      noterSet(cid);
      setNulstilToken((t) => t + 1);
      clearSearch();
      navigate(traePath(cid), { replace: true, state: { prevFocusId } });
      return;
    }
    const prev = focusId && focusId !== cid ? focusId : null;
    setPrevFocusId(prev);
    setFocusId(cid);
    noterSet(cid); // et aktivt valg (kort, søgning, »Skift«); søskendepile og drift noteres ikke
    setNulstilToken((t) => t + 1);
    setMode('tree');
    clearSearch(); // en "rigtig" navigation lader personen blive centrum i træet; resultat-grid'et viger (§4.1)
    navigate(traePath(cid), { state: { prevFocusId: prev } });
  };
  // Kolonner-variantens ane/efterkommer-drill (TreeView's onFocus): opdaterer URL'en så den
  // forbliver delbar, men UDEN en ny back-entry pr. generations-trin — samme "ingen historik
  // ved drill"-regel som før, nu udtrykt som en URL-replace i stedet for et no-op på et
  // separat back-stack.
  const driftFocus = (id: string) => {
    const cid = canon(id);
    setFocusId(cid);
    navigate(traePath(cid), { replace: true, state: { prevFocusId } });
  };
  // En ny side starter øverst, og Tilbage lander, hvor læseren var.
  const centerRef = useRef<HTMLElement>(null);
  // Kortet deler sti med besiddelserne, og et nyt søgeord er en ny side.
  useRulleplads(centerRef, `${loc.path}|${parsed.mode}|${parsed.mode === 'soeg' ? new URLSearchParams(loc.search).get('q') ?? '' : ''}`, loc.search);

  // Menuen lukker ved enhver navigation; besøgte slægter huskes til »Senest besøgt«.
  useEffect(() => { setMenuAabenState(false); }, [loc]);
  useEffect(() => {
    if (!sideSlaegt) return;
    const ny = noterSenestSet(laesBesoegte(), sideSlaegt.slug);
    setBesoegte(ny);
    gemBesoegte(ny);
  }, [parsed.slaegt, sideSlaegt]);

  // Slægtsbjælkens klik går præcis til linkets href (ingen ?fokus=), så klik og cmd-klik lander
  // samme sted, og Stamtræ ikke åbner panelet på en person, læseren ikke har valgt.
  const goToSide = (m: Mode) => {
    setMenuAabenState(false);
    setMode(m);
    if (m === 'estates') setEstateId(null);
    navigate(pathForMode(m, slug));
  };

  // Fane-skift (sidehoved og detalje-panelets "Sæt i fokus"/"Er vi i familie?").
  const goToMode = (m: Mode, tilSlaegt: string = slug) => {
    setMenuAabenState(false);
    setMode(m);
    if (m === 'estates') setEstateId(null);
    // Det gemte fokus kan være en person, man ikke kan se lige nu (#532); så /stamtrae uden fokus, og startkæden vælger.
    const tf = traeFokusRef.current;
    const synligt = tf && grundlag?.byId[canon(tf)] && (!slaegtPersoner || slaegtPersoner.find((s) => s.slaegt.slug === tilSlaegt)?.personer.has(canon(tf))) ? tf : null;
    navigate(m === 'tree' && synligt ? stamtraePath(tilSlaegt, synligt) : pathForMode(m, tilSlaegt));
  };
  const backName = prevFocusId && grundlag ? (grundlag.byId[prevFocusId]?.name ?? null) : null;

  const kredsFokus = kreds?.fokusId ?? null;
  const synkModel = paaTraeet ? grundlag : model; // på de andre sider med et udsnit er der intet at synkronisere
  // Synkroniserer mode/focusId/estateId/prevFocusId med den AKTUELLE URL (usePath() reagerer
  // BÅDE på egne navigate()-kald OG på browserens back/forward — /simplify-fund: erstatter en
  // hånd-rullet window.addEventListener('popstate', …) med den delte hook router.ts allerede
  // eksponerer til formålet). Kører også første gang modellen bliver klar (null → model), hvor
  // den validerer/kanoniserer et evt. URL-id og retter URL'en hvis nødvendigt (alias/ugyldigt id)
  // — samme arbejde mount-effekten lavede før, nu ét sted for både mount og efterfølgende navigation.
  // Gamle stier (/stamtrae, /estates, /estate/<id> …) erstattes med de nye. Parseren har allerede
  // givet den rigtige mode, så første render er rigtig; history.state (»Tilbage til X«, fokusId)
  // og hash bevares.
  useEffect(() => {
    if (!parsed.omdiriger) return;
    const [ny, nyQ = ''] = parsed.omdiriger.split('?');
    const q = new URLSearchParams(nyQ);
    new URLSearchParams(loc.search).forEach((v, k) => { if (!q.has(k)) q.set(k, v); });
    const qs = q.toString();
    navigate(`${ny}${qs ? `?${qs}` : ''}${window.location.hash}`, { replace: true, state: window.history.state });
  }, [parsed, loc.search]);

  useEffect(() => {
    const p = parsed;
    setAdressenVenter(false);
    const huskPrev = () => setPrevFocusId((window.history.state as { prevFocusId?: string | null } | null)?.prevFocusId ?? null);
    // Også før modellen: fra en ukendt adresse hentes den først nu, og siden skal følge adressen straks.
    setMode(p.mode);
    setEstateId(p.estateId);
    if (kredsFokus) {
      // Personsiden på kredsen: samme regler som nedenfor. Lander den fulde model bagefter, ændrer det intet her.
      huskPrev();
      setFocusId(kredsFokus);
      noterSet(kredsFokus);
      if (kredsFokus !== p.personId) navigate(personPath(kredsFokus) + window.location.search, { replace: true, state: window.history.state }); // ?udgave= følger med
      return;
    }
    if (tilstand === 'findesIkke') { setFocusId(null); return; }
    if (p.mode === 'person' && !(model && tilstand === 'fuld')) { setFocusId(p.personId); return; }
    if (!synkModel) return;
    huskPrev();
    // Stamtræet af et udsnit: en person, det ikke kender helt, venter på hele registret, og adressen røres ikke imens.
    const kender = (id: string | null) => !kendteHelt || (id !== null && kendteHelt.has(id));
    if (p.mode === 'person') {
      // Personsiden: kanonisk id (alias → replace). Findes personen ikke i modellen — forkert id eller en
      // person, læseren ikke må se — er fokus tomt, og siden siger det neutralt. Hentes modellen igen
      // (login), kører effekten igen, og personen kommer frem af sig selv.
      const cid = canon(p.personId!);
      if (synkModel.byId[cid]) {
        setFocusId(cid);
        noterSet(cid);
        if (cid !== p.personId) navigate(personPath(cid) + window.location.search, { replace: true, state: window.history.state });
      } else setFocusId(null);
      return;
    }
    if (p.mode === 'relate') {
      // Alias-id'er i et delt link → kanoniske (replace). Ukendte id'er bliver stående; siden siger det.
      const a = p.relA ? canon(p.relA) : null, b = p.relB ? canon(p.relB) : null;
      if (a !== p.relA || b !== p.relB) navigate(slaegtskabPath(a, b), { replace: true, state: window.history.state });
      return;
    }
    if (p.mode !== 'tree') return;
    const urlId = p.fokusId;
    if (!urlId) {
      // /stamtrae bærer ikke selv et fokus-id. Split-skærm (§5): når man LUKKER detaljen navigeres hertil, og træet skal
      // blive stående på samme centrum. Startkæden (traeStart) begynder derfor med stamtræets eget seneste fokus — ikke
      // personsidens person — og falder til mig og slægtens stamfader (spec 2026-11-29-stamtrae-fokus).
      // Startkædens valg gemmes ikke (#532): er det gemte fokus fx en levende person, der er skjult efter log-ud, falder
      // kæden til mig/stamfaderen, og personen skal stadig huskes til næste login. Kun aktive valg (adresse med fokus) gemmes.
      const start = traeStartRef.current(synkModel);
      if (kender(start)) setFocusId(start); else setAdressenVenter(true);
      return;
    }
    const cid = canon(urlId);
    if (!kender(cid)) { setAdressenVenter(true); return; }
    if (synkModel.byId[cid]) {
      setFocusId(cid);
      saetTraeFokus(cid);
      if (cid !== urlId) navigate(stamtraePath(p.slaegt, cid), { replace: true, state: window.history.state }); // alias → kanonisk
    } else {
      setFocusId(traeStartRef.current(synkModel)); // nødløsning: gemmes ikke (#532, se ovenfor)
      navigate(stamtraePath(p.slaegt), { replace: true }); // ugyldigt/slettet id — forkast til træet uden fokus frem for at foregive et gæt
    }
    // personerHer: slægtslisten kan lande efter modellen, og så er startpersonen en anden.
  }, [parsed, synkModel, kendteHelt, canon, kredsFokus, tilstand, personerHer]);

  useEffect(() => {
    if (kendteHelt || !model || ventende?.slags !== 'midte') return;
    setVentende(null);
    navigateTree(ventende.id);
    // Kun når hele registret er landet; navigateTree læses, som den er dér.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [kendteHelt, model, ventende]);

  // Split-skærm (§5): detalje-panelet er åbent, når stamtræets URL bærer en person. closeDetail navigerer til /stamtrae (replace) — træets centrum
  // bevares (se path-sync ovenfor), kun detaljen viger. Escape lukker også.
  const detailOpen = detailOpenFor(mode, parsed.fokusId);
  const closeDetail = () => navigate(stamtraePath(parsed.slaegt), { replace: true });
  // Én tryk-regel (spec 2026-11-29-stamtrae-fokus): klik på personen i fokus åbner personsiden; ellers navigér i træet.
  // (Før lukkede det detaljepanelet; det gør Luk og Esc stadig.)
  const treePick = (id: string) => { if (canon(id) === focusId) visPerson(id); else navigateTree(id); };
  // Escape lukker KUN tree-detaljen (relate har ingen luk-til-tree — dual-review M6), og kun når
  // Escape ikke allerede "ejes" af et tekstfelt (dual-review M5-sekundær) eller et overliggende
  // overlay som billede-lightboxen, der har sin egen Escape (dual-review M5-primær).
  useEffect(() => {
    if (!detailOpen || mode !== 'tree') return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return;
      const t = e.target as HTMLElement | null;
      if (t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA')) return;
      if (document.querySelector('[data-overlay]')) return;
      closeDetail();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [detailOpen, mode]);

  // Lazy geo-kæde (review 27 P3): place+fact hentes IKKE ved cold-start (se loadModel) —
  // kun de tre kort-bærende flader udløser hentningen, og kun ÉN gang pr. model (geoHentetForRef er en
  // ref, ikke state, så gentagne mode-skift ikke refetcher selvom resultatet reelt blev tomt).
  // 'estates'/'kort' er selvforklarende kort-visninger; 'person' har livsrejsen (fase 5b). Panelet har ikke
  // længere et minikort (5b) og henter derfor ikke geo.
  const geoHentRef = useRef(0); // nyeste geo-hentning; kun den afslutter ventetilstanden
  const [geoLoading, setGeoLoading] = useState(false);
  // Personsiden og besiddelseslisten beder selv om stederne, når kortet er på vej ind på skærmen eller valgt (R38-22).
  // Ønsket gælder den model, det er sagt til: den fulde, eller netop den viste persons kreds.
  const geoNoegle = kredsFokus ?? 'fuld';
  const [geoOensketFor, setGeoOensketFor] = useState<string | null>(null);
  const geoOensket = geoOensketFor === geoNoegle;
  const bedOmGeo = useCallback(() => setGeoOensketFor(geoNoegle), [geoNoegle]);
  // Hentningen fejlede: siden siger det og tilbyder »Prøv igen« i stedet for at påstå, at stederne mangler.
  const [geoFejl, setGeoFejl] = useState(false);
  const geoFejletRef = useRef(false);
  const [geoForsoeg, setGeoForsoeg] = useState(0);
  const proevGeoIgen = useCallback(() => { geoHentetForRef.current = null; setGeoForsoeg((n) => n + 1); }, []);
  // En gemt kreds, hvis steder er landet, henter dem ikke igen. Fejl og ventetid vises kun hos den kreds, de hører til.
  const [geoLandet] = useState(() => new WeakSet<AppModel['loadGeo']>());
  const [geoFor, setGeoFor] = useState<AppModel['loadGeo'] | null>(null);
  const geoHoererTil = !kreds || geoFor === kreds.loadGeo;
  const saetKredsGeo = kredsen.saetGeo, saetUdsnitGeo = udsnitAf.saetGeo;
  useEffect(() => {
    const needsGeo = mode === 'kort' || mode === 'faelleskort' || (mode === 'estates' && !!estateId) || (geoOensket && (mode === 'estates' || mode === 'person'));
    if (!needsGeo || !sideModel || geoHentetForRef.current === sideModel.loadGeo || geoLandet.has(sideModel.loadGeo)) return;
    const { loadGeo } = sideModel;
    geoHentetForRef.current = loadGeo;
    setGeoFor(() => loadGeo);
    setGeoFejl(false);
    const hent = ++geoHentRef.current;
    // Har modellen punkter med fra før »Prøv igen«, bliver kortet stående, mens de nye hentes. Fejlede sidste hentning, er
    // punkterne ufuldstændige, og så er svaret »henter« og ikke »ingen steder«.
    setGeoLoading(geoFejletRef.current || !sideModel.geo?.points.length);
    // Svaret hører til den model, det blev hentet for (ikke til en nyere efter log ind/ud eller »Prøv igen«). Et
    // mislykket »Prøv igen« skifter ikke model, og så når svaret stadig frem.
    loadGeo()
      .then(({ geo, fejl }) => {
        if (!fejl) geoLandet.add(loadGeo);
        setModel((m) => (m && m.loadGeo === loadGeo ? { ...m, geo } : m));
        saetKredsGeo(loadGeo, geo);
        saetUdsnitGeo(loadGeo, geo);
        if (hent === geoHentRef.current) { setGeoFejl(fejl); geoFejletRef.current = fejl; }
      })
      .catch((e) => {
        console.warn('[Folgesvend] geo-hentning fejlede — intet kort:', e);
        if (hent === geoHentRef.current) { setGeoFejl(true); geoFejletRef.current = true; }
      })
      .finally(() => { if (hent === geoHentRef.current) setGeoLoading(false); });
  }, [mode, sideModel, estateId, geoOensket, geoForsoeg, geoLandet, saetKredsGeo, saetUdsnitGeo]);

  // Modellen hentes igen, når brugeren logger ind eller ud: RLS afgør, hvilke personer (levende)
  // den rummer, og ellers ville fx præsensmurens »Log ind« føre en redaktør til en liste uden
  // levende, indtil siden blev genindlæst. Første tjek af den gemte session udløser ikke en ny
  // hentning (den første hentning sker allerede med den gemte session).
  // Skiftet glemmes direkte dér, hvor det sker (glemAlt); denne effekt er kun sikkerhedsnettet.
  const brugerId = brugerNoegle(session);
  useEffect(() => {
    if (!sessionKlar || dataBrugerRef.current === undefined || dataBrugerRef.current === brugerId) return;
    glemAlt(brugerId);
  }, [brugerId, sessionKlar, glemAlt]);

  // En fejl i baggrunden (»mig« på en personside), eller en fejl læseren er gået fra, vises ikke; næste side, der kræver modellen, henter igen.
  useEffect(() => {
    if (!err || modelSynlig) return;
    setErr(null);
    setBaggrundFejlede(true);
    bestiltRef.current = false;
  }, [err, modelSynlig]);
  // Den fulde model hentes, når en side viser den, og i baggrunden til »Det er mig«, når kredsens side er vist. Redaktørens personsider bruger den
  // også; derfor hentes den, når slægtens side er færdig, og ikke først ved hendes klik, men heller ikke samtidig med sidens egne tunge kald. Efter de to effekter ovenfor,
  // så en glemt model kun hentes én gang.
  // På stamtræet hentes den for alle, når træet og panelets biografi er vist, eller læseren beder om noget, der kræver den. Fejlede det, prøves først
  // igen, når læseren beder om det.
  const traeIBaggrund = paaTraeet && !!udsnit && !baggrundFejlede && (venterPaaResten || (!!focusId && (!!detail || !!detailError)));
  const modelIBaggrund = (!!kreds && sidenVist && !!meId) || (!paaTraeet && erRedaktoer && !!udsnit && !manglerEstateSlaegter) || traeIBaggrund;
  useEffect(() => { if ((modelSynlig || modelIBaggrund) && !bestiltRef.current) loadData(); }, [modelSynlig, modelIBaggrund, modelGlemt, loadData]);

  // "Det er mig"-markering (localStorage), valgt på Min side. Gemmer kanonisk id (null = fjern markeringen).
  const saetMig = (id: string | null) => {
    const next = id ? canon(id) : null;
    setMeId(next);
    gemMigId(next);
  };

  // Bogmærke-række → personsiden.
  const pickBookmark = (id: string) => visPerson(id);

  // Resultat-valg i stamtræets søgning (§4): centrér træet (navigateTree rydder selv); ellers personsiden.
  // Slægtskab har sine egne personvælgere (fase 6a).
  const pickPerson = (id: string) => {
    const cid = canon(id);
    if (mode === 'tree') {
      navigateTree(cid);
    } else {
      visPerson(cid);
    }
  };

  // Personen på siden: også i rammen, mens hendes egen kreds er på vej.
  const visModel = sideModel ?? ramme;
  const visFokus = ramme ? ramme.fokusId : sideFokus;
  const visPersonen = visFokus ? visModel?.byId[visFokus] : undefined;
  // Et bogmærke kan være gemt på en af personens kopier; så er det dét id, knappen fjerner.
  const gemtePoster = (visFokus && visPersonen ? personMemberIds(visFokus, visPersonen) : []).filter(bookmarks.has);

  // Fanens titel (fase 9: delte links og bogmærker). Ved fejl beholdes den gamle model (fx efter logout), så titlen må
  // ikke bygges af den, mens fejlskærmen vises. Står før det tidlige return: hooks i samme rækkefølge.
  const titelSlaegt = sideSlaegt?.navn ?? null;
  const titelPerson = mode === 'person' ? visPersonen?.name ?? null : null;
  const titelA = relA ? model?.byId[relA]?.name ?? null : null;
  const titelB = relB ? model?.byId[relB]?.name ?? null : null;
  const titelBesiddelse = denneBesiddelse?.navn ?? null;
  const udsnitFejl = udsnitTilstand === 'fejl';
  useEffect(() => {
    document.title = (err && modelSynlig) || udsnitFejl ? VAERK : sidetitel({ mode, slaegtNavn: titelSlaegt, personNavn: titelPerson, aNavn: titelA, bNavn: titelB,
      q: soegFiltreNu.q, besiddelseNavn: titelBesiddelse });
    // Ryd op, når læsersiden forlades (fx til /redaktion, der ikke sætter sin egen titel), så fanen ikke beholder
    // læsersidens personnavn (#356). Ved et skift inden for siden sætter næste effekt straks den nye titel.
    return () => { document.title = VAERK; };
  }, [err, modelSynlig, udsnitFejl, mode, titelSlaegt, titelPerson, titelA, titelB, soegFiltreNu.q, titelBesiddelse]);

  if (sessionFejl) {
    // »Prøv igen« genindlæser ved 'login': klienten husker et mislykket forsøg i et minut og ville svare det samme uden at spørge.
    return (
      <main style={{ minHeight: '100vh', background: T.surfaceGround, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: 24 }}>
        <Tilstand fejl etiket="Kunne ikke hente" helSide titel={sessionFejl === 'login' ? 'Dit login kunne ikke fornys' : 'Din rolle kunne ikke hentes'}
          handlinger={<>
            <button type="button" onClick={sessionFejl === 'login' ? () => window.location.reload() : proevSessionIgen} style={tilstandPrimaer}>Prøv igen</button>
            <button type="button" onClick={() => { void logUdEfterFejl(); }} style={tilstandSekundaer}>Log ud</button>
          </>}>
          {sessionFejl === 'login'
            ? 'Du er stadig logget ind, men dit login skal fornys, og det lykkedes ikke. Tjek din forbindelse, og prøv igen, eller log ud.'
            : 'Du er stadig logget ind, men vi kunne ikke slå din rolle op. Prøv igen om lidt, eller log ud.'}
        </Tilstand>
      </main>
    );
  }
  if (udsnitAf.genindlaes && udsnitFejl) {
    return (
      <main style={{ minHeight: '100vh', background: T.surfaceGround, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: 24 }}>
        <Tilstand fejl etiket="Kunne ikke hente" helSide titel="Siden kunne ikke hentes"
          handlinger={<button type="button" onClick={() => window.location.reload()} style={tilstandPrimaer}>Genindlæs siden</button>}>
          Forbindelsen svigtede, eller Aarbogen er blevet fornyet, mens siden var åben.
        </Tilstand>
      </main>
    );
  }
  if ((err && modelSynlig) || udsnitFejl) {
    return (
      <main style={{ minHeight: '100vh', background: T.surfaceGround, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: 24 }}>
        {/* Vi kender ikke årsagen her: dvale efter en uges stilstand er den hyppigste, men en
            rigtig fejl ser ens ud for læseren. Teksten gætter derfor ikke; fejlen står i konsollen. */}
        <Tilstand fejl etiket="Kunne ikke hente" helSide titel="Aarbogen svarer ikke lige nu"
          handlinger={<button type="button" onClick={udsnitFejl ? udsnitAf.proevIgen : loadData} style={tilstandPrimaer}>Prøv igen</button>}>
          Har der ikke været besøg et stykke tid, tager det et øjeblik at åbne arkivet, så prøv igen om et halvt minut. Hjælper det ikke, er fejlen hos os.
        </Tilstand>
      </main>
    );
  }
  // Præsenslisten findes kun for slægter med et præsensskema; standardslægten har altid haft siden.
  const harPraesens = (s: Slaegt) => s.slug === STANDARD_SLAEGT || (s.id != null && !!sideModel?.presensSlaegter?.includes(s.id));
  const visPersonSlaegter = visFokus && visModel ? personSlaegter(visModel, visFokus, slaegter) : [];
  const praesensSlug = visPersonSlaegter.length === 0 ? STANDARD_SLAEGT : visPersonSlaegter.find((s) => harPraesens(s.slaegt))?.slaegt.slug ?? null;
  // En besiddelse (/besiddelse/<id>) hører til en slægt, selv om adressen ligger over slægterne.
  const hovedpunkt: HovedpunktAktiv = parsed.slaegt || mode === 'slaegter' || mode === 'estates' ? 'slaegter'
    : mode === 'tree' ? 'stamtrae' : mode === 'faelleskort' ? 'kort'
    : mode === 'minSide' || mode === 'bookmarks' ? 'minSide' : null;

  // »Skift slægt« bliver på den samme side; har den nye slægt ingen præsensliste, er det dens forside.
  const sammeSide = (s: string): Mode => (mode !== 'praesens' || slaegter.some((x) => x.slug === s && harPraesens(x)) ? mode : 'about');

  // Søgning-i-træet (§4): bundtet der driver TreeSearch. showResults afgør resultat-grid vs. træ;
  // valg af et resultat rydder søgningen og centrerer træet på personen (brief §4.1).
  const treeSearch: TreeSearchBundle = {
    query, setQuery,
    browse,
    sort: browseSort, setSort: setBrowseSort,
    activeLetter, setActiveLetter,
    linjeList, flereSlaegter: slaegter.length > 1 && !sideSlaegt, activeLinje: valgtLinje, setActiveLinje,
    bmOnly, setBmOnly, hasBookmarks: bookmarks.viste.size > 0,
    browsing, setBrowsing,
    showResults: showSearchResults({ query, bmOnly, browsing }), clearSearch,
    focusToken: searchFocusToken, resetFocus: () => setSearchFocusToken(0),
    onPick: pickPerson, // tree → navigateTree (centrerer+rydder)
    personHref: visPersonPath,
  };

  return (
    <SlaegterProvider value={slaegtsliste}>
    {/* data-flade afgrænser læserfladens CSS (base.css) fra redaktionen, som bruger samme stilark. Højden står dér
        (100vh som reserve, så 100dvh): på iPhone er 100vh højere end det synlige vindue. */}
    <div data-flade="laeser" style={{ display: 'flex', flexDirection: 'column', background: T.surfaceGround, fontFamily: T.sans, color: T.ink, overflow: 'hidden' }}>
      <button type="button" className="spring-til-indhold" onClick={() => centerRef.current?.focus()}>Spring til indhold</button>
      <Sidehoved
        aktiv={hovedpunkt} menuAaben={menuAaben} setMenuAaben={setMenuAaben} menuKnap={menuKnap}
        slaegter={slaegter} senestSlaegt={besoegte.find((s) => s !== parsed.slaegt) ?? null} aktivSlaegt={parsed.slaegt}
        onVaelgSlaegt={(s) => goToMode(sammeSide(s), s)} slaegtHref={(s) => pathForMode(sammeSide(s), s)}
        onGaaTil={(p) => { if (p === 'stamtrae') { setMenuAabenState(false); setMode('tree'); navigate(stamtraePath(null)); } else goToMode(p === 'kort' ? 'faelleskort' : 'slaegter'); }} onMinSide={() => goToMode('minSide')} onForside={() => goToMode('home')}
        loggetInd={!!session} onLogin={() => setLoginOpen(true)} onLogout={() => { void doLogout(); }}
        visRedaktion={session?.role === 'redaktion'} sti={loc.path + loc.search}
        ekstra={mig && meCanon ? (
          <Link href={personPath(meCanon)} onNavigate={() => visPerson(meCanon)} title="Din plads i slægten" aria-label="Din plads i slægten" style={{ width: smal ? 44 : 38, height: smal ? 44 : 38, borderRadius: '50%', background: T.bordeauxTint, border: `1.5px solid ${T.bordeaux}`, display: 'flex', alignItems: 'center', justifyContent: 'center', fontFamily: T.serif, fontSize: 16, fontWeight: 600, color: T.bordeaux, flex: 'none', textDecoration: 'none' }}>{initials(mig.navn)}</Link>
        ) : null}
      />

      {langsomt && !model && (modelSynlig || venterPaaResten) && <LangsomBesked onProevIgen={proevModelIgen} />}
      {udsnitAf.langsomt && <LangsomBesked onProevIgen={proevUdsnitIgen} />}
      {udsnit && (udsnit.ufuldstaendig || slaegterneFejlede) && <UfuldstaendigBesked henter={udsnitAf.henterIgen}
        onProevIgen={() => { setEstateSlaegterFejl(null); if (udsnit.ufuldstaendig) udsnitAf.hentIgen(); }} />}
      {kredsen.langsomt && <LangsomBesked onProevIgen={proevKredsIgen} />}
      {model?.ufuldstaendig && modelSynlig && <UfuldstaendigBesked henter={henterIgen} onProevIgen={hentIgen} />}

      {sideSlaegt && !erUkendt(mode) && (
        <Slaegtsbjaelke slaegt={sideSlaegt} aktivMode={mode} visPraesens={erRedaktoer && harPraesens(sideSlaegt)}
          onGaaTil={goToSide} onSkiftSlaegt={(knap) => setMenuAaben(true, false, knap)} />
      )}

      <div style={{ flex: 1, display: 'flex', minHeight: 0 }}>

        {/* Center */}
        <main ref={centerRef} tabIndex={-1} data-scroll style={{ flex: 1, minWidth: 0, overflowY: 'auto', outline: 'none' }}>
          {mode === 'home' ? <HomeView model={model} estates={estatesVist} onPickPerson={visPerson} onBrowseAll={() => goToMode('soeg')} onOpenEstate={(id) => { setEstateId(id); navigate(estatePath(id)); }}
              arms={arms} meId={meCanon} focusId={focusId} bookmarkedIds={bookmarkIds}
              bookmarksReady={bookmarks.ready} bookmarkHydrationVersion={bookmarks.hydrationVersion}
              bookmarkOwnerId={session?.userId ?? null}
              hasBookmark={bookmarks.has} onSaveBookmark={saveOrPrompt} onOpenArms={(s) => goToMode('arms', s)}
              onOpenSlaegt={(aId, bId) => findSlaegtskab(aId, bId)} />
            : mode === 'person' ? (
              visFokus && visModel && visPersonen ? (
                <PersonSide key={visFokus} model={visModel} ramme={!!ramme} slaegtModel={model} slaegtskabVenter={!!meId && !model && !baggrundFejlede} focusId={visFokus} detail={ramme ? null : detail} detailError={ramme ? null : detailError}
                  onRetry={() => setDetailForsoeg((n) => n + 1)} onVisPerson={visPerson}
                  onFindSlaegtskab={() => findSlaegtskab(visFokus, null)}
                  onSlaegt={(s) => goToMode('about', s)}
                  loggetInd={bookmarks.canSave} onLogin={() => setLoginOpen(true)}
                  erBogmaerket={gemtePoster.length > 0} onToggleBogmaerke={() => (gemtePoster.length ? gemtePoster : [visFokus]).forEach(saveOrPrompt)}
                  geoLoading={geoLoading && geoHoererTil} geoFejl={geoFejl && geoHoererTil} onBehovGeo={bedOmGeo} onProevGeoIgen={proevGeoIgen} meId={meCanon}
                  onVisPraesens={erRedaktoer && praesensSlug ? () => navigate(pathForMode('praesens', praesensSlug), { state: { fokusId: visFokus } }) : undefined}
                  redaktionHref={erRedaktoer ? `/redaktion/person/${visFokus}` : undefined} />
              ) : !(tilstand === 'findesIkke' || (tilstand === 'fuld' && model)) ? <div style={{ padding: '40px clamp(16px, 4vw, 40px)', color: T.inkMuted }}>Henter …</div> : (
                <div style={{ padding: '40px clamp(16px, 4vw, 40px)' }}>
                  <Tilstand helSide etiket="Kan ikke vises" titel="Personen kan ikke vises"
                    handlinger={<Link href={soegPath()} onNavigate={() => goToMode('soeg')} style={{ fontFamily: T.sans, fontSize: 14, fontWeight: 600, color: T.bordeaux }}>Søg efter personen</Link>}>
                    Linket kan være forkert, eller personen vises kun for indloggede.
                  </Tilstand>
                </div>
              )
            )
            : mode === 'slaegter' ? <SlaegterView model={model} />
            : mode === 'tree' && model && !parsed.slaegt && !focusId ? <StamtraeStart model={model} onVaelg={navigateTree} />
            : mode === 'tree' && udsnitTilstand !== 'findesIkke' ? <TreeView meId={meCanon} panelPlads={panelPlads} model={grundlag} resten={resten} focusId={traeFokus} personHref={visPersonPath} onPick={treePick} onFocus={driftFocus} onNoter={noterSet} onOpen={visPerson} onMidte={navigateTree} nulstilToken={nulstilToken}
              startFra={slaegtModel ? <StartFra model={slaegtModel} focusId={traeFokus} meId={meCanon} senestSet={senestSet} onVaelg={navigateTree} onSoeg={() => setSearchFocusToken((t) => t + 1)} onGennemse={() => treeSearch.setBrowsing(true)} /> : null} hasBookmark={bookmarks.has} onToggleBookmark={saveOrPrompt} search={treeSearch} />
            : mode === 'relate' ? <RelateView model={model} relA={relA} relB={relB} meId={meCanon} onVaelg={findSlaegtskab} />
            : mode === 'estates' ? <EstatesView estates={estateId ? estatesVist : estatesHer} hoererUnder={hoererUnder} estatesFejl={estatesFejl} onRetryEstates={() => { setEstatesFejl(false); setEstates(null); }}
              estateId={estateId} estate={denneBesiddelse} info={estateInfo} ejere={ejere} onRetryEjere={() => setEjereForsoeg((n) => n + 1)}
              slaegt={besiddelseUdenSlaegt ? null : besiddelsensSlaegt ?? sideSlaegt ?? SLAEGTER[0]} geo={estateId ? model?.geo : geoHer} geoLoading={geoLoading} geoFejl={geoFejl} onBehovGeo={bedOmGeo} onProevGeoIgen={proevGeoIgen} onOpen={(id) => { setEstateId(id); navigate(estatePath(id)); }} onPickOwner={visPerson}
              besiddelserHref={pathForMode('estates', besiddelsesSlug)} onBesiddelser={() => { setEstateId(null); navigate(pathForMode('estates', besiddelsesSlug)); }}
              slaegtensKortHref={besiddelseUdenSlaegt ? undefined : pathForMode('kort', besiddelsesSlug)} onSlaegtensKort={() => goToMode('kort', besiddelsesSlug)} />
            : mode === 'arms' ? <SlaegtensArmsView slaegt={sideSlaegt ?? SLAEGTER[0]} galleri={vaabenGalleri && vaabenGalleri.grundlag === vaabenGrundlag ? vaabenGalleri.billeder : null} />
            : mode === 'about' && udsnitTilstand !== 'findesIkke' ? <AboutView key={slug} slaegt={sideSlaegt ?? SLAEGTER[0]} model={slaegtModel} feedModel={feedModel} about={about} aboutFejl={aboutFejl || aboutUkendt} onProevAboutIgen={() => { setAboutFejl(false); if (aboutUkendt) slaegtsliste.proevIgen(); }} estateCount={estatesFejl || slaegterneFejlede ? null : estatesHer?.length ?? null} onPick={visPerson}
                feed={{ estates: estatesHer, arms, meId: meCanon, focusId, bookmarkedIds: bookmarkIds,
                  bookmarksReady: bookmarks.ready, bookmarkHydrationVersion: bookmarks.hydrationVersion,
                  bookmarkOwnerId: session?.userId ?? null, hasBookmark: bookmarks.has, onSaveBookmark: saveOrPrompt,
                  onOpenPerson: visPerson, onOpenEstate: (id) => { setEstateId(id); navigate(estatePath(id)); },
                  onOpenArms: (s) => goToMode('arms', s ?? slug),
                  onOpenSlaegt: (aId, bId) => findSlaegtskab(aId, bId),
                  onBrowseAll: () => goToMode('soeg') }} />
            : mode === 'bookmarks' ? (model ? <BookmarksView model={model} ids={bookmarkIds} sort={bmSort} setSort={setBmSort} onPick={pickBookmark} onRemove={saveOrPrompt} loggedIn={bookmarks.canSave} onRequireLogin={() => setLoginOpen(true)} fejl={bookmarks.fejl} onRetry={bookmarks.genindlaes} /> : <div style={{ padding: '40px clamp(16px, 4vw, 40px)', color: T.inkMuted }}>Henter…</div>)
            : mode === 'minSide' ? <MinSide model={model} meId={meCanon} onSaetMig={saetMig} />
            : mode === 'kort' && udsnitTilstand !== 'findesIkke' ? <OverviewMapView key={slug} slaegtNavn={sideSlaegt?.navn} model={kortModel} geoLoading={geoLoading} geoFejl={geoFejl} onProevGeoIgen={proevGeoIgen} onPickPerson={visPerson} onPickEstate={(id) => navigate(estatePath(id))} onFaelleskort={() => goToMode('faelleskort')} />
            : mode === 'faelleskort' ? <FaelleskortView model={model} slaegter={slaegter} estates={estatesVist} estatesFejl={estatesFejl} meId={meCanon} geoLoading={geoLoading} geoFejl={geoFejl} onProevGeoIgen={proevGeoIgen} onPickPerson={visPerson} onPickEstate={(id) => navigate(estatePath(id))} />
            : mode === 'praesens' && sideSlaegt && model && !harPraesens(sideSlaegt) ? (
              <div style={{ padding: '40px clamp(16px, 4vw, 40px)' }}>
                <Tilstand helSide etiket="Findes ikke" titel="Slægten har ingen præsensliste"
                  handlinger={<Link href={pathForMode('about', slug)} onNavigate={() => goToMode('about')} style={{ fontFamily: T.sans, fontSize: 14, fontWeight: 600, color: T.bordeaux }}>Til slægtens forside</Link>}>
                  Der er ikke lagt en præsensliste ind for slægten {sideSlaegt.navn}.
                </Tilstand>
              </div>
            )
            : mode === 'praesens' ? <PresensView slaegtNavn={sideSlaegt?.navn} personer={(model?.presensSlaegter?.length ?? 0) > 1 ? personerHer : null} model={model} onPickPerson={visPerson} session={sessionKlar ? session : 'henter'} onLogin={() => setLoginOpen(true)} onGoTree={() => goToMode('tree')} />
            : mode === 'soeg' ? (
              <SoegView model={model} estates={estatesVist} filtre={soegFiltreNu} linjer={linjeList} bogmaerker={bogmaerkeSaet}
                visLevende={erRedaktoer} onFiltre={(sti) => navigate(sti, { replace: true, state: window.history.state })} />
            )
            : mode === 'slaegtVenter' ? (
              <div style={{ padding: '40px clamp(16px, 4vw, 40px)', color: T.inkMuted }}>
                {slaegtsliste.fejl ? <KortFejl tekst="Slægterne kunne ikke hentes." onProevIgen={slaegtsliste.proevIgen} /> : 'Henter …'}
              </div>
            )
            : erUkendt(mode) || udsnitTilstand === 'findesIkke' ? (
              <div style={{ padding: '40px clamp(16px, 4vw, 40px)' }}>
                <Tilstand helSide etiket="Findes ikke" titel={mode === 'ukendtSide' ? 'Siden findes ikke' : 'Slægten findes ikke her'}
                  handlinger={<Link href="/" onNavigate={() => goToMode('home')} style={{ fontFamily: T.sans, fontSize: 14, fontWeight: 600, color: T.bordeaux }}>Til forsiden</Link>}>
                  {mode === 'ukendtSide' ? 'Linket peger på en side, der ikke findes her.' : 'Linket peger på en slægt eller side, der ikke findes her.'}
                </Tilstand>
              </div>
            )
            : <Placeholder label={labelOfMode(mode)} onHome={() => goToMode('home')} />}
        </main>

        {/* Højre: person-detalje (kun i person-centriske visninger) */}
        {/* På smal skærm har stamtræets fokuskort selv »Åbn personsiden«; panelet ville klemme træet (fase 5c). */}
        {detailOpen && !(smal && mode === 'tree') && grundlag && focusId && (detailError ? (
          <aside role="alert" style={{ width: 380, padding: 28, background: T.surfaceRaised, borderLeft: `1px solid ${T.line}`, fontFamily: T.sans }}>
            <div style={{ fontFamily: T.serif, fontSize: 20, fontWeight: 600, color: T.bordeaux }}>Kunne ikke hente personens biografi</div>
            <div style={{ marginTop: 8, fontSize: 14, lineHeight: 1.5, color: T.inkSecondary }}>Forbindelsen til arkivet svigtede et øjeblik. Prøv igen om lidt.</div>
            <button type="button" onClick={() => setDetailForsoeg((n) => n + 1)} style={{ ...tilstandSekundaer, marginTop: 14 }}>Prøv igen</button>
          </aside>
        ) : (
          <DetailPanel
            model={grundlag} focusId={focusId} detail={detail}
            plads={mode === 'tree' ? setPanelPlads : undefined} backName={backName} onBack={() => window.history.back()} onClose={mode === 'tree' ? closeDetail : undefined}
            onRelate={() => findSlaegtskab(focusId, null)} onRetry={() => setDetailForsoeg((n) => n + 1)}
          />
        ))}
      </div>

      {loginOpen && <LoginDialog login={login} setLogin={setLogin} onClose={() => setLoginOpen(false)} onSubmit={() => { void doLogin(); }} />}
    </div>
    </SlaegterProvider>
  );
}

// Login-dialogen (review 37 W8): fokus starter i e-mailfeltet, Tab bliver i dialogen, Esc lukker, og fokus vender
// tilbage til knappen, der åbnede den. Egen komponent, så fokus-hook'en kun kører, mens dialogen er åben.
type LoginTilstand = { email: string; pw: string; err: string; busy: boolean };
function LoginDialog({ login, setLogin, onClose, onSubmit }: {
  login: LoginTilstand;
  setLogin: (f: (l: LoginTilstand) => LoginTilstand) => void;
  onClose: () => void;
  onSubmit: () => void;
}) {
  const formRef = useRef<HTMLFormElement>(null);
  const emailRef = useRef<HTMLInputElement>(null);
  useModalFokus(formRef, { onEscape: onClose, startFokus: emailRef });
  return (
    <div onClick={onClose} data-overlay style={{ position: 'fixed', inset: 0, background: 'rgba(20,17,13,.4)', display: 'flex', alignItems: 'center', justifyContent: 'center', zIndex: 200 }}>
      {/* Rigtig <form> med <label htmlFor>: skærmlæsere navngiver felterne, og Enter logger ind. */}
      <form ref={formRef} onClick={(e) => e.stopPropagation()} onSubmit={(e) => { e.preventDefault(); onSubmit(); }} role="dialog" aria-modal="true" aria-labelledby="fs-login-titel" style={{ width: 380, maxWidth: '100%', background: T.surfaceRaised, borderRadius: 16, border: '1px solid rgba(34,31,26,.14)', boxShadow: '0 24px 60px rgba(0,0,0,.3)', padding: '22px 24px 20px' }}>
        <div id="fs-login-titel" style={{ fontFamily: T.serif, fontSize: 22, fontWeight: 600 }}>Log ind</div>
        <div style={{ fontSize: 13, color: T.inkMuted, marginTop: 3, marginBottom: 15 }}>Log ind for at gemme bogmærker på tværs af dine enheder.</div>
        <label htmlFor="fs-login-email" style={{ display: 'block', fontSize: 12.5, fontWeight: 600, color: T.inkMuted, marginBottom: 4 }}>E-mail</label>
        <input ref={emailRef} id="fs-login-email" type="email" autoComplete="username" value={login.email} onChange={(e) => setLogin((l) => ({ ...l, email: e.target.value }))} placeholder="din@email.dk" style={{ width: '100%', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '8px 10px', outline: 'none' }} />
        <label htmlFor="fs-login-pw" style={{ display: 'block', fontSize: 12.5, fontWeight: 600, color: T.inkMuted, marginTop: 11, marginBottom: 4 }}>Adgangskode</label>
        <input id="fs-login-pw" type="password" autoComplete="current-password" value={login.pw} onChange={(e) => setLogin((l) => ({ ...l, pw: e.target.value }))} style={{ width: '100%', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '8px 10px', outline: 'none' }} />
        {login.err && <div role="alert" style={{ fontSize: 12.5, color: T.bordeaux, marginTop: 9 }}>{login.err}</div>}
        <div style={{ display: 'flex', gap: 9, marginTop: 16, justifyContent: 'flex-end' }}>
          <button type="button" onClick={onClose} style={{ fontFamily: T.sans, fontSize: 13, fontWeight: 600, color: T.inkMuted, background: 'transparent', border: 0, padding: '8px 13px', cursor: 'pointer' }}>Annullér</button>
          <button type="submit" disabled={login.busy} style={{ fontFamily: T.sans, fontSize: 13, fontWeight: 600, color: T.onBordeaux, background: T.bordeaux, border: 0, borderRadius: 7, padding: '8px 13px', cursor: 'pointer' }}>{login.busy ? 'Logger ind…' : 'Log ind'}</button>
        </div>
      </form>
    </div>
  );
}

// Vises kun, hvis nogen følger et gammelt link til en side, der ikke er bygget; menuen viser
// aldrig sider, der ikke findes.
function Placeholder({ label, onHome }: { label: string; onHome: () => void }) {
  return (
    <div style={{ padding: '40px clamp(16px, 4vw, 40px)' }}>
      <Tilstand helSide etiket="Ikke bygget endnu" titel={label ? `${label} findes ikke endnu` : 'Siden findes ikke endnu'}
        handlinger={<Link href="/" onNavigate={onHome} style={{ fontFamily: T.sans, fontSize: 14, fontWeight: 600, color: T.bordeaux }}>Til forsiden</Link>}>
        Den side, linket peger på, findes ikke her endnu.
      </Tilstand>
    </div>
  );
}

// Start-fokus midt i træet: en person med BÅDE børn og forælder, flest børn (som mobil).
// Fallback: flest børn generelt; ellers første person.
function describeErr(e: unknown): string {
  return e instanceof Error ? e.message : String(e);
}
