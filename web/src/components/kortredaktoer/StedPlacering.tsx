// Redaktion → Steder (#602): arbejdsliste over steder og godser uden (eller med lånt/omtrentligt) punkt og et kort,
// hvor redaktøren placerer dem. Siden ejer listen og alle skrivninger (submitChange: dry-run/rolle som resten af
// Redaktion); den valgte række bliver stående efter gem, og et gods går over i det nye godssted.
import { UDEN_NAVN, type HistorikSaet } from '@daa/core';
import { useCallback, useEffect, useMemo, useRef, useState, type MutableRefObject } from 'react';
import { T } from '../../theme';
import { hentAlleNavneformer, hentKortredaktoerListe, hentStedBrug, hentStedRegister, hentStedTyper, vistVedUdenPunkt, type KortListe, type RegisterSted } from '../../data/kortredaktoer';
import { aendringTekst, tekniskKald } from '../../data/aendringTekst';
import { GemtUdenSvarFejl, UafklaretFejl } from '../../data/handling';
import { laesOpretStedSvar, oversaetFejl, planCall, strukturFejl, submitChange, type Change, type StrukturFejl } from '../../data/redaktionWrite';
import { forladSikkert, ugemteFormularer, ugemteLinjer, useMeldGemt } from '../../data/ugemt';
import { bekraeftUgemt, spoergKunForRedaktionen, useBekraeft } from '../BekraeftDialog';
import { HistorikPanel } from '../HistorikPanel';
import type { Kvittering, KvitteringPost } from '../SkriveKvittering';
import type { useFortryd, FortrydUdfald } from '../useFortryd';
import { type DryRunTekst, TekniskFold } from './Dialog';
import { FlytDialog } from './FlytDialog';
import { navneformNoegle, Navneformer } from './Navneformer';
import { NYT_STED_NOEGLE, NytStedDialog } from './NytStedDialog';
import { RetNavnDialog, retNavnNoegle } from './RetNavnDialog';
import { SammenlaegDialog } from './SammenlaegDialog';
import { StedBrug } from './StedBrug';
import { placeringNoegle, StedDetalje, type Forventet, type GemInput } from './StedDetalje';
import { byggRaekker, filtrerOgSorter, fjernKode, type Filter } from './kortRaekke';
import { erRelativOrdlyd, mistaenkeligeNavn } from './stedNavneTjek';
import { sletHenvisningerTekst, stedErUbrugt } from './stedRedaktion';

const FILTRE: { key: Filter; label: string }[] = [
  { key: 'mangler', label: 'Mangler på kortet' },
  { key: 'laant', label: 'Lånt punkt' },
  { key: 'omtrentlige', label: 'Omtrentlige' },
  { key: 'alle', label: 'Alle' },
];
const MAX_NABOER = 300;
const LAAST = 'Låst: ny import kan stadig fortrydes';
const RELATIVT = 'Afklares med ›Flyt valgte til…‹';

type StedSkriveUdfald = { ok: true; result: unknown } | { ok: false; fejl: StrukturFejl } | { ok: 'dryRun' };
type KvitteringsInput = {
  maalId: string;
  maalNavn: string;
  /** Kvitteringen får en vej til målet (»Vis ›X‹«). */
  visMaal: boolean;
  efterLaes: (result: unknown) => Promise<string[]>;
};
/** Ejeren viser kvitteringen. `sted` er det sted, ændringen hører til (»Se historik«). */
export type StedSvar = (change: Change, res: Awaited<ReturnType<typeof submitChange>>,
  opts: { sted: KvitteringPost | undefined; linjer: string[]; vis?: Kvittering['vis'] }) => void;
/** »Se historik« eller »Vis ›X‹« fra kvitteringen: vælg stedet, og vis eventuelt dets historik. */
export type StedOnske = { id: string; historik: boolean };
const stedPost = (id: unknown) => (id == null || id === '' ? undefined : { entity: 'steder' as const, id: String(id) });
type StedDialog =
  | { art: 'opret' }
  | { art: 'retNavn' }
  | { art: 'sammenlaeg'; maalId: string | null }
  | { art: 'flyt'; fraSted: RegisterSted; factIds: string[] };
export type StedDialogProps = {
  aabenDialog: StedDialog;
  valgtStedId: string | null;
  register: Map<string, RegisterSted>;
  typer: { code: string; label: string }[];
  laastIds: Set<string>;
  revision: number;
  travl: boolean;
  dryRunTekst: DryRunTekst | null;
  korSted: (change: Change) => Promise<StedSkriveUdfald>;
  korMedKvittering: (change: Change, input: KvitteringsInput) => Promise<StedSkriveUdfald>;
  vaelgSted: (id: string) => void;
  ugemtPaaStedet: (id: string) => Ugemt;
  luk: () => void;
};

type Ugemt = { noegler: string[]; linjer: string[] };
// Tekst, der forsvandt uden at være gemt. Hver linje husker, om stedet forsvandt, eller kun en dialog.
// 'uvist': den forsvandt efter et gem uden svar, så den kan være gemt.
type TabtGrund = 'stedetVaek' | 'dialog' | 'uvist';
type Tabt = { linje: string; grund: TabtGrund };
const TABT_OVERSKRIFT: Record<TabtGrund, string> = {
  stedetVaek: 'Stedet kunne ikke længere vises, så dette er ikke gemt:',
  dialog: 'Dialogen blev lukket, så dette er ikke gemt:',
  uvist: 'Vi ved ikke, om dette er gemt. Se efter på stederne, før du skriver det igen:',
};
const medTabt = (linjer: string[], grund: TabtGrund = 'dialog') => (nu: Tabt[]): Tabt[] =>
  [...nu.filter((t) => !linjer.includes(t.linje)), ...linjer.map((linje) => ({ linje, grund }))];
const SAMMENLAEG_LUKKET = '»Læg sammen« er lukket efter fortrydelsen. Åbn den igen for at se et nyt forslag.';

// Det ugemte i højre rude, der hører til ét sted eller gods: punktet og en navneform.
function ugemtPaa(raekke: string): Ugemt {
  const praefikser = [placeringNoegle(raekke), ...(raekke.startsWith('sted:') ? [`kort:navneform:${raekke.slice(5)}`] : [])];
  return { noegler: praefikser.flatMap((p) => ugemteFormularer(p).map((f) => f.noegle)), linjer: praefikser.flatMap(ugemteLinjer) };
}
const ugemtPaaStedet = (id: string) => ugemtPaa(`sted:${id}`);

// Den formular, en ændring kommer fra, når StedPlacering selv kan melde den gemt. Punktet, Flyt og Læg sammen melder selv til.
const formularNoegle = (change: Change): string | null => {
  if (change.art === 'opretSted') return NYT_STED_NOEGLE;
  if (change.art === 'retSted') return retNavnNoegle(change.placeId);
  if (change.art === 'retNavneformDetalje') return navneformNoegle(change.subjektId, change.payload.navneformId);
  return null;
};

const OPRETTELSE_FORTRUDT = 'Posten findes ikke længere: oprettelsen er fortrudt.';

const fejlTekst = (e: unknown) => fjernKode(String((e as Error)?.message ?? e));

export function StedPlacering({ role, dryRun, fortryd, aendringsRevision = 0, spaerre: deltSpaerre, laast = false, renderDialog, send = submitChange, onBegynd, onSvar, onske, onOnskeBrugt, startSoeg = '' }: {
  role: string;
  /** Arbejdsbordets skrivevej: den afviser efter logout eller brugerskift. */
  send?: typeof submitChange;
  onSvar?: StedSvar;
  onske?: StedOnske | null;
  onOnskeBrugt?: () => void;
  /** Søgning fra adressen. Den gælder alle steder, også dem med et punkt. */
  startSoeg?: string;
  /** En fortrydelse udefra er undervejs: intet kan skrives imens. */
  laast?: boolean;
  /** En ny skrivning begynder: ejeren rydder sin gamle kvittering (#552). */
  onBegynd?: () => void;
  dryRun: boolean;
  fortryd: ReturnType<typeof useFortryd>['fortryd'];
  /** Tæller op efter en fortrydelse, også en der er udført uden for ruden, og en, hvis udfald er ukendt. */
  aendringsRevision?: number;
  spaerre?: MutableRefObject<Promise<void> | null>;
  renderDialog?: (props: StedDialogProps) => React.ReactNode;
}) {
  const [liste, setListe] = useState<KortListe | null>(null);
  const [indlaesFejl, setIndlaesFejl] = useState('');
  const [register, setRegister] = useState<Map<string, RegisterSted>>(() => new Map());
  const [navneformer, setNavneformer] = useState<Map<string, string[]> | 'fejl'>(() => new Map());
  const [registerFejl, setRegisterFejl] = useState('');
  const [typer, setTyper] = useState<StedDialogProps['typer']>([]);
  const [typeFejl, setTypeFejl] = useState('');
  const [filter, setFilter] = useState<Filter>(startSoeg ? 'alle' : 'mangler');
  const [soeg, setSoeg] = useState(startSoeg);
  useEffect(() => { if (startSoeg) { setFilter('alle'); setSoeg(startSoeg); } }, [startSoeg]);
  const [kunMistaenkelige, setKunMistaenkelige] = useState(false);
  const [valgt, setValgtState] = useState<string | null>(null);
  const valgtNu = useRef<string | null>(null); // det valgte lige nu, til svar, der først kommer senere
  const setValgt = (noegle: string | null) => { valgtNu.current = noegle; setValgtState(noegle); };
  const [skriver, setTravl] = useState(false);
  // Listen kunne ikke hentes igen efter en ændring: intet kan skrives på de gamle data, før den er hentet.
  const [foraeldet, setForaeldet] = useState(false);
  // Indtil en fortrydelse udefra er hentet ind (og faktavalget prøvet efter), kan intet skrives på det viste.
  const [hentetRevision, setHentetRevision] = useState(aendringsRevision);
  const forbigaaet = foraeldet || laast || hentetRevision !== aendringsRevision;
  const travl = skriver || forbigaaet;
  const [valgBesked, setValgBesked] = useState('');
  const [tabt, setTabt] = useState<Tabt[]>([]);
  const advar = role === 'redaktion';
  const meldGemt = useMeldGemt();
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);
  const [fejl, setFejl] = useState('');
  const [besked, setBesked] = useState('');
  const [revision, setRevision] = useState(0);
  const [dryRunVisning, setDryRunVisning] = useState<DryRunTekst | null>(null);
  const [aabenDialog, setAabenDialog] = useState<StedDialog | null>(null);
  const [valgteFakta, setValgteFakta] = useState<Set<string>>(() => new Set());
  const [markeretFaktum, setMarkeretFaktum] = useState<string | null>(null);
  const internSpaerre = useRef<Promise<void> | null>(null);
  const spaerre = deltSpaerre ?? internSpaerre;
  const laeseRev = useRef(0);

  const senesteListe = useRef<KortListe | null>(null); // til fortrydelsen, der må se den netop hentede liste
  const senesteRegister = useRef<Map<string, RegisterSted>>(new Map());
  // En skrivnings udfald er ukendt, og listen er ikke hentet siden. Husker det til »Hent igen«.
  const uvistUdfald = useRef(false);
  // efterAendring: der er netop skrevet, så fejler listen, er det viste forældet.
  // uvist: skrivningens udfald er ukendt, så tekst, der forsvinder med stedet, må ikke kaldes »ikke gemt«.
  const genindlaes = useCallback(async (efterAendring = false, uvist = false) => {
    const laesning = ++laeseRev.current;
    if (uvist) uvistUdfald.current = true;
    // Læses før hentningen: kommer registret før listen, kender dialogerne ikke længere stedets navn.
    const dialogLinjer = ['kort:sammenlaeg:', 'kort:ret-navn'].flatMap(ugemteLinjer);
    // Kun til søgningen, så ingen venter på den.
    void hentAlleNavneformer().then((n) => { if (laesning === laeseRev.current) setNavneformer(n); }, () => { if (laesning === laeseRev.current) setNavneformer('fejl'); });
    await Promise.all([
      hentKortredaktoerListe().then((liste) => {
        if (laesning !== laeseRev.current) return;
        // Er det valgte sted væk, forsvinder dets formularer. Det skrevne vises i stedet, og stedets egen dialog lukkes:
        // den tegnes ikke uden stedet, men ville ellers åbne sig selv på det næste, der vælges.
        const { current: valgt } = valgtNu;
        if (valgt !== null && !byggRaekker(liste).some((r) => r.noegle === valgt)) {
          const linjer = [...ugemtPaa(valgt).linjer, ...dialogLinjer];
          if (linjer.length) setTabt(medTabt(linjer, uvistUdfald.current ? 'uvist' : 'stedetVaek'));
          setAabenDialog((dialog) => (dialog?.art === 'sammenlaeg' || dialog?.art === 'retNavn' ? null : dialog));
        }
        uvistUdfald.current = false;
        senesteListe.current = liste;
        setListe(liste);
        setIndlaesFejl('');
        setForaeldet(false);
      }, (e) => {
        if (laesning !== laeseRev.current) return;
        setIndlaesFejl(fejlTekst(e));
        if (efterAendring) setForaeldet(true);
      }),
      hentStedRegister().then((steder) => {
        if (laesning !== laeseRev.current) return;
        senesteRegister.current = new Map(steder.map((sted) => [sted.id, sted]));
        setRegister(senesteRegister.current);
        setRegisterFejl('');
      }, (e) => {
        if (laesning !== laeseRev.current) return;
        senesteRegister.current = new Map();
        setRegister(senesteRegister.current);
        setRegisterFejl(fejlTekst(e));
        const linjer = ugemteLinjer('kort:ret-navn');
        if (linjer.length) setTabt(medTabt(linjer, uvist ? 'uvist' : 'dialog'));
        setAabenDialog((dialog) => dialog?.art === 'retNavn' ? null : dialog);
      }),
    ]);
  }, []);
  useEffect(() => {
    let monteret = true;
    const afventes = spaerre.current;
    if (afventes) {
      setTravl(true);
      void afventes.then(async () => {
        if (!monteret) return;
        await genindlaes(true);
        if (!monteret) return;
        setTravl(false);
        setRevision((n) => n + 1);
      });
    }
    void genindlaes();
    return () => {
      monteret = false;
      laeseRev.current++;
    };
  }, [genindlaes, spaerre]);
  useEffect(() => {
    let aktuel = true;
    hentStedTyper().then(
      (typer) => { if (aktuel) setTyper(typer); },
      (e) => { if (aktuel) setTypeFejl(fejlTekst(e)); },
    );
    return () => { aktuel = false; };
  }, []);

  const raekker = useMemo(() => (liste ? byggRaekker(liste) : []), [liste]);
  const laastIds = useMemo(() => new Set(raekker.filter((r) => r.kind === 'sted' && r.laast).map((r) => r.id)), [raekker]);
  // Årsager til at et navn ser snavset ud (importen: »i Kbhvn.«, »Adelgade s.st.« …), pr. række.
  const mistanke = useMemo(
    () => new Map(raekker.map((r) => [r.noegle, r.navn === UDEN_NAVN ? [] : mistaenkeligeNavn(r.navn)])),
    [raekker],
  );
  const synlige = useMemo(() => {
    const liste = filtrerOgSorter(raekker, filter, soeg, navneformer === 'fejl' ? undefined : navneformer);
    return kunMistaenkelige ? liste.filter((r) => (mistanke.get(r.noegle) ?? []).length > 0) : liste;
  }, [raekker, filter, soeg, navneformer, kunMistaenkelige, mistanke]);
  const valgtRaekke = raekker.find((r) => r.noegle === valgt) ?? null;

  const naboer = useMemo(() => {
    if (!liste || !valgtRaekke?.center) return [];
    const [clon, clat] = valgtRaekke.center;
    return liste.steder
      .filter((s) => s.lat != null && s.lon != null && !(valgtRaekke.kind === 'sted' && s.id === valgtRaekke.id))
      .map((s) => ({ lat: s.lat as number, lon: s.lon as number, d: (s.lat as number - clat) ** 2 + (s.lon as number - clon) ** 2 }))
      .sort((a, b) => a.d - b.d).slice(0, MAX_NABOER).map(({ lat, lon }) => ({ lat, lon }));
  }, [liste, valgtRaekke]);

  // Alt, der kan være forældet, hentes: listen, registret og (med revisionen) navneformer, »Brugt af« og historik.
  const hentIgen = () => {
    const hent = async () => {
      const noegle = valgtNu.current;
      const uvist = uvistUdfald.current;
      await genindlaes();
      await proevValgEfter(noegle, uvist);
      setRevision((n) => n + 1);
    };
    if (!tagSpaerren(hent)) void hent();
  };

  // Efter en genhentning, ruden ikke selv har skrevet til: valget beskæres til de fakta, der stadig står på stedet.
  // Flytningen får intet kildested med, så et forældet id ville flytte et faktum fra det sted, det nu ligger på.
  // »noegle« er det sted, der var valgt, da genhentningen begyndte: valget og dialogen hører til det.
  async function proevValgEfter(noegle: string | null, uvist = false) {
    const flyt = aabenDialog?.art === 'flyt' ? aabenDialog : null;
    const ids = [...new Set([...valgteFakta, ...(flyt?.factIds ?? [])])];
    if (!noegle?.startsWith('sted:') || valgtNu.current !== noegle || ids.length === 0) return;
    // Er stedet selv væk, er det dét, der forklares, og ikke valget.
    if (!flyt && senesteListe.current && !byggRaekker(senesteListe.current).some((r) => r.noegle === noegle)) {
      rydFaktavalg();
      return;
    }
    let tilbage: Set<string> | null = null;
    try {
      tilbage = new Set((await hentStedBrug(noegle.slice(5))).fakta.map((f) => f.fact_id));
    } catch { /* intet id kan bekræftes: valget ryddes */ }
    if (valgtNu.current !== noegle) return; // et andet sted er valgt imens, og valget dermed ryddet
    const staar = (id: string) => tilbage?.has(id) ?? false;
    const mistet = ids.filter((id) => !staar(id)).length;
    // Flyt har forudfyldt navneformen med kildens navn: er stedet ændret, ville et tryk sende det fortrudte med.
    const kilde = flyt ? senesteRegister.current.get(flyt.fraSted.id) : undefined;
    const kildeAendret = flyt !== null && (!kilde || kilde.navn !== flyt.fraSted.navn || kilde.type !== flyt.fraSted.type);
    const lukFlyt = flyt !== null && (kildeAendret || !flyt.factIds.every(staar));
    setValgteFakta((nu) => new Set([...nu].filter(staar)));
    setMarkeretFaktum((id) => (id !== null && staar(id) ? id : null));
    // Bliver dialogen stående, får den en ny liste, så den læser begivenhedernes præcisering igen.
    setAabenDialog((dialog) => (dialog?.art !== 'flyt' ? dialog : lukFlyt ? null : { ...dialog, factIds: [...dialog.factIds] }));
    if (lukFlyt) {
      const linjer = ugemteLinjer(`kort:flyt:${noegle.slice(5)}`);
      if (linjer.length) setTabt(medTabt(linjer, uvist ? 'uvist' : 'dialog'));
    }
    if (!mistet) {
      if (lukFlyt) {
        setValgBesked(kilde ? 'Stedet er ændret, så »Flyt valgte til…« er lukket.'
          : 'Stedets oplysninger kunne ikke bekræftes, så »Flyt valgte til…« er lukket.');
      }
      return;
    }
    const hvad = tilbage === null
      ? 'Stedets »Brugt af« kunne ikke hentes, så valget er ryddet.'
      : mistet === 1
        ? '1 valgt begivenhed står ikke længere på stedet og er taget ud af valget.'
        : `${mistet} valgte begivenheder står ikke længere på stedet og er taget ud af valget.`;
    setValgBesked(lukFlyt ? `${hvad} »Flyt valgte til…« er lukket.` : hvad);
  }

  // »Ret navn« beholder det, den åbnede med. Er stedet ændret under den, ville et gem sende det fortrudte med igen.
  function lukForaeldetRetNavn(foer: Map<string, RegisterSted>, noegle: string | null) {
    if (aabenDialog?.art !== 'retNavn' || !noegle?.startsWith('sted:') || valgtNu.current !== noegle) return;
    const id = noegle.slice(5);
    const [a, b] = [foer.get(id), senesteRegister.current.get(id)];
    if (a && b && a.navn === b.navn && a.type === b.type && a.parent_id === b.parent_id) return;
    const linjer = ugemteLinjer(retNavnNoegle(id));
    if (linjer.length) setTabt(medTabt(linjer));
    setAabenDialog((dialog) => (dialog?.art === 'retNavn' ? null : dialog));
  }

  // Arbejdsbordet holder spærren ved faneskift. Ref'en spærrer også, før state når at gengive.
  function tagSpaerren<T>(handling: () => Promise<T>): Promise<T> | null {
    if (spaerre.current) return null;
    const operation = Promise.resolve().then(handling).finally(frigivSpaerren);
    // En ny rude afventer kun afslutningen. Kalderen får stadig handlingens svar eller fejl.
    spaerre.current = operation.then(() => undefined, () => undefined);
    setTravl(true);
    return operation;
  }

  function frigivSpaerren() {
    spaerre.current = null;
    setTravl(false);
  }

  // proevEfter: det sted, der var valgt før ændringen. Dets afkrydsede begivenheder bliver stående, hvis de stadig hører til det.
  // Uden det ryddes valget: ændringen har selv flyttet begivenhederne eller fjernet stedet.
  async function genindlaesEfterAendring(uvist = false, proevEfter: string | null = null) {
    await genindlaes(true, uvist);
    if (proevEfter !== null) await proevValgEfter(proevEfter, uvist);
    else {
      rydFaktavalg();
      setAabenDialog((dialog) => dialog?.art === 'flyt' ? null : dialog);
    }
    setRevision((n) => n + 1);
  }

  // Efter et ukendt udfald: vis, hvad der faktisk står i databasen, men luk ikke dialogen og ryd ikke valget uden grund.
  async function genindlaesEfterUvist() {
    const noegle = valgtNu.current;
    await genindlaes(true, true);
    await proevValgEfter(noegle, true);
    setRevision((n) => n + 1);
  }

  // naarGemt kaldes, så snart databasen har bekræftet (aldrig i øvetilstand), før listen hentes igen.
  async function skrivSted(change: Change, k?: KvitteringsInput, naarGemt?: () => void): Promise<StedSkriveUdfald> {
    // »travl« dækker også det, spærren ikke ved: en fortrydelse udefra og data, der endnu ikke er hentet igen.
    const operation = travl ? null : tagSpaerren<StedSkriveUdfald>(async () => {
      onBegynd?.();
      setFejl('');
      setBesked('');
      setValgBesked('');
      setDryRunVisning(null);
      const placering = change.art === 'placerSted' || change.art === 'placerGods';
      const valgtFoer = valgtNu.current;
      const fjernerValget = change.art === 'flytFaktaSted' || change.art === 'sletSted'
        || (change.art === 'sammenlaegSted' && valgtFoer === `sted:${change.payload.fraId}`);
      const proevEfter = fjernerValget ? null : valgtFoer;
      // Fanges, før noget sendes: et andet sted kan være valgt, når svaret kommer. Et gods' og et nyt steds id kendes først dér.
      const kendtId = k?.maalId
        ?? (change.art === 'placerSted' || change.art === 'retSted' ? change.placeId
          : change.art === 'retNavneformDetalje' ? change.subjektId : null);
      const navn = k?.maalNavn
        ?? (change.art === 'opretSted' || change.art === 'retSted' ? change.payload.navn : null)
        ?? valgtRaekke?.navn ?? 'Uden navn';
      let res: Awaited<ReturnType<typeof submitChange>>;
      try {
        res = await send(change, { dryRun, role });
      } catch (e) {
        if (!(e instanceof GemtUdenSvarFejl)) {
          // En afvist eller uafklaret sletning betyder, at listen ikke længere passer: stedet er i brug eller måske væk.
          if (placering || change.art === 'sletSted') await genindlaesEfterAendring(e instanceof UafklaretFejl, proevEfter);
          else if (e instanceof UafklaretFejl) {
            setFejl(fejlTekst(e)); // står også, hvis dialogen lukkes, fordi ændringen viser sig at være sket
            await genindlaesEfterUvist();
          }
          return { ok: false, fejl: strukturFejl(e) };
        }
        // Gemt; kun svaret mangler. Resten er som efter ethvert andet gem.
        res = { dryRun: false, direkte: true, call: planCall(change, role), noegle: e.noegle, result: undefined, svarTabt: true };
      }

      if (res.dryRun) {
        const visning: DryRunTekst = { saetning: `Øvetilstand: ville ${aendringTekst(change).villeGoere}. Intet er gemt.`, teknisk: tekniskKald(res.call) };
        setDryRunVisning(visning);
        if (placering || change.art === 'retNavneformDetalje' || change.art === 'sletSted') setBesked(visning.saetning);
        return { ok: 'dryRun' };
      }

      naarGemt?.();
      const formular = formularNoegle(change);
      if (formular) meldGemt(formular);
      let linjer = [`Ændring i ›${navn}‹`];
      if (k) {
        try {
          linjer = [...linjer, ...await k.efterLaes(res.result)];
        } catch {
          linjer.push('Skrivningen er gennemført, men resultatet kunne ikke vises.');
        }
      }
      await genindlaesEfterAendring(false, proevEfter);
      // Uden svar findes godsets nye sted på den liste, der netop er hentet.
      const godsSted = change.art !== 'placerGods' ? null : res.result
        ?? senesteListe.current?.steder.find((s) => s.godssted_for.includes(change.subjektId))?.id ?? null;
      let id: unknown = kendtId ?? godsSted;
      let intetGemt = false;
      if (change.art === 'opretSted') {
        try {
          const svar = laesOpretStedSvar(res.result);
          id = svar.id;
          intetGemt = !svar.ny; // stedet fandtes: »Sted oprettet« ville være forkert
        } catch { /* ukendt svar: kvitteringen får intet sted */ }
      }
      if (!intetGemt) {
        onSvar?.(change, res, {
          sted: stedPost(id), linjer,
          ...(k?.visMaal ? { vis: { tekst: `Vis ›${k.maalNavn}‹`, post: { entity: 'steder' as const, id: k.maalId } } } : {}),
        });
      }
      return { ok: true, result: godsSted ?? res.result };
    });
    return operation ?? { ok: false, fejl: strukturFejl(new Error('En anden handling er i gang.')) };
  }

  const korSted = (change: Change) => skrivSted(change);
  const korMedKvittering = (change: Change, k: KvitteringsInput) => skrivSted(change, k);

  async function kor(change: Change, naarGemt?: () => void) {
    if (spaerre.current || !valgtRaekke) return;
    const { noegle, navn } = valgtRaekke;
    const svar = await skrivSted(change, undefined, naarGemt);
    // Er et andet sted valgt imens, siger beskeden, hvilket sted den gælder, og valget røres ikke.
    const sammeSted = valgtNu.current === noegle;
    const om = sammeSted ? '' : `${navn}: `;
    if (svar.ok === false) {
      const { kode, besked } = svar.fejl;
      setFejl(om + fjernKode(oversaetFejl(kode ? `${kode}: ${besked}` : besked)));
    }
    if (svar.ok === true) {
      // Et gods får sit eget godssted: id'et kommer fra red_placer_gods.
      if (sammeSted && change.art === 'placerGods' && svar.result != null) setValgt(`sted:${String(svar.result)}`);
    }
  }

  const gem = (input: GemInput & { forventet: Forventet }, naarSkrevet: () => void) => {
    if (!valgtRaekke) return;
    void kor(valgtRaekke.kind === 'gods'
      ? { art: 'placerGods', subjektType: 'estate', subjektId: valgtRaekke.id, estateId: valgtRaekke.id, lat: input.lat, lon: input.lon, sikkerhed: input.sikkerhed }
      : { art: 'placerSted', subjektType: 'place', subjektId: valgtRaekke.id, placeId: valgtRaekke.id, lat: input.lat, lon: input.lon, sikkerhed: input.sikkerhed, forventet: input.forventet },
    naarSkrevet);
  };
  const fjern = async (forventet: Forventet, naarSkrevet: () => void) => {
    if (!valgtRaekke || valgtRaekke.kind !== 'sted') return;
    await kor({ art: 'placerSted', subjektType: 'place', subjektId: valgtRaekke.id, placeId: valgtRaekke.id, lat: null, lon: null, sikkerhed: null, fjernQid: false, forventet }, naarSkrevet);
  };

  // Punktet sendes uændret med, taget fra forventningen, så det aldrig er ældre end den.
  function fjernWikidataId(forventet: Forventet, naarSkrevet: () => void) {
    if (valgtRaekke?.kind !== 'sted' || !valgtRaekke.qid) return;
    const { id } = valgtRaekke;
    const { lat, lon, sikkerhed } = forventet;
    const eget = lat !== null && lon !== null;
    void kor({
      art: 'placerSted', subjektType: 'place', subjektId: id, placeId: id, fjernQid: true,
      lat: eget ? lat : null, lon: eget ? lon : null,
      sikkerhed: eget && (sikkerhed === 'sikker' || sikkerhed === 'omtrentlig') ? sikkerhed : null,
      forventet,
    }, naarSkrevet);
  }

  async function fortrydSted(s: HistorikSaet, valgtPost: { type: string; id: number } | null, force?: boolean): Promise<FortrydUdfald> {
    const operation = tagSpaerren(async () => {
      panelFortryder.current = true;
      const noegle = valgtNu.current;
      setValgBesked('');
      try {
        const udfald = await fortryd(s, valgtPost, force);
        if ((udfald === 'ok' && !dryRun) || udfald === 'uafklaret') {
          const foer = senesteListe.current;
          await genindlaesEfterAendring(false, noegle);
          forklarForsvundet(foer);
        }
        return udfald;
      } finally {
        panelFortryder.current = false;
      }
    });
    return operation ?? 'fejl';
  }
  // Fjernede fortrydelsen det valgte, var det en oprettelse. Et godssted, der forsvinder fra et gods, som stadig står
  // der, er ingen forsvunden post: så vælges godset.
  function forklarForsvundet(foer: KortListe | null) {
    const valgtFoer = valgtNu.current;
    const efter = senesteListe.current;
    if (valgtFoer === null || !efter || efter === foer) return; // intet valgt, eller listen kunne ikke hentes
    const raekkerEfter = new Set(byggRaekker(efter).map((r) => r.noegle));
    if (raekkerEfter.has(valgtFoer)) return;
    // Stod det der heller ikke før (»Slet sted«), har fortrydelsen ikke fjernet det.
    if (foer && !byggRaekker(foer).some((r) => r.noegle === valgtFoer)) return;
    // Stedets egne dialoger ville ellers dukke op igen ved næste valg. »Nyt sted« hører ikke til noget sted.
    setAabenDialog((dialog) => (dialog?.art === 'opret' ? dialog : null));
    const gods = foer?.steder.find((s) => `sted:${s.id}` === valgtFoer)?.godssted_for
      .find((id) => raekkerEfter.has(`gods:${id}`));
    if (gods !== undefined) { setValgt(`gods:${gods}`); return; }
    setValgt(null);
    setBesked(OPRETTELSE_FORTRUDT);
  }

  // En fortrydelse udført andetsteds: hent igen, når arbejdsbordet har sluppet låsen. Ruden kan intet have i gang imens. Er det
  // stedets eget panel, der fortryder, holder ruden selv spærren, og fortrydSted henter.
  const setAendring = useRef(aendringsRevision);
  const panelFortryder = useRef(false);
  useEffect(() => {
    if (laast || setAendring.current === aendringsRevision) return;
    setAendring.current = aendringsRevision;
    if (panelFortryder.current) { setHentetRevision(aendringsRevision); return; }
    // »Læg sammen« lukkes altid: retning og detalje er dannet af de gamle data og regnes aldrig om, mens den er åben.
    const lukSammenlaeg = aabenDialog?.art === 'sammenlaeg';
    if (lukSammenlaeg) {
      const linjer = ugemteLinjer('kort:sammenlaeg:');
      if (linjer.length) setTabt(medTabt(linjer));
      setAabenDialog(null);
    }
    const hent = async () => {
      const noegle = valgtNu.current;
      const foer = senesteListe.current;
      const foerRegister = senesteRegister.current;
      try {
        await genindlaes(true);
        await proevValgEfter(noegle); // før spærren slippes
        setRevision((n) => n + 1);
        lukForaeldetRetNavn(foerRegister, noegle);
        forklarForsvundet(foer);
        if (lukSammenlaeg) setValgBesked((nu) => (nu && nu !== SAMMENLAEG_LUKKET ? `${SAMMENLAEG_LUKKET} ${nu}` : SAMMENLAEG_LUKKET));
      } catch (e) {
        // Intet er prøvet efter: hverken valget eller en åben Flyt må bruges, og ruden må ikke blive låst.
        console.warn('[steder] genhentningen efter en fortrydelse fejlede:', e);
        rydFaktavalg();
        setAabenDialog((dialog) => (dialog?.art === 'flyt' ? null : dialog));
        setIndlaesFejl(fejlTekst(e));
        setForaeldet(true);
      } finally {
        setHentetRevision(aendringsRevision);
      }
    };
    if (!tagSpaerren(hent)) void hent();
    // Kun en ny fortrydelse udløser hentningen.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [aendringsRevision, laast]);

  function rydFaktavalg() {
    setValgteFakta(new Set());
    setMarkeretFaktum(null);
  }

  function vaelgFakta(ids: Set<string>) {
    setValgteFakta(ids);
    setMarkeretFaktum((id) => id !== null && ids.has(id) ? id : null);
  }

  const vaelg = (noegle: string) => {
    // Samme sted igen, fx efter »Ret navn«: beskeden om et mistet valg gælder stadig.
    if (noegle !== valgt) { rydFaktavalg(); setValgBesked(''); }
    setValgt(noegle);
    setFejl('');
    setBesked('');
    setDryRunVisning(null);
  };
  // Et andet sted lukker formularerne i højre rude, så der spørges først. Det viste sted selv kan altid vælges.
  const skiftTil = (noegle: string, skift: () => void) => {
    if (!monteret.current) return; // et sent svar, efter at siden er forladt
    if (noegle === valgtNu.current) skift(); else forladSikkert(skift, 'kort');
  };
  const vaelgRaekke = (noegle: string) => skiftTil(noegle, () => vaelg(noegle));
  const vaelgSted = (id: string, saa?: () => void) => skiftTil(`sted:${id}`, () => {
    setFilter('alle');
    setSoeg('');
    setKunMistaenkelige(false);
    vaelg(`sted:${id}`);
    saa?.();
  });
  const historikRef = useRef<HTMLDetailsElement>(null);
  const [tilHistorik, setTilHistorik] = useState<string | null>(null); // rækken, hvis historik skal åbnes, når den er tegnet
  useEffect(() => {
    if (!onske || !liste) return;
    onOnskeBrugt?.();
    const noegle = `sted:${onske.id}`;
    const skifter = noegle !== valgtNu.current;
    vaelgSted(onske.id, () => {
      // En åben dialog hører til det sted, den blev åbnet på. Har den ugemt tekst, er der netop spurgt.
      if (skifter) setAabenDialog(null);
      if (!byggRaekker(liste).some((r) => r.noegle === noegle)) setBesked('Stedet står ikke i arbejdslisten.');
      else if (onske.historik) setTilHistorik(noegle);
    });
    // Kun et nyt ønske (eller den første liste) udløser valget.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [onske, liste !== null]);
  // Uden afhængigheder med vilje: panelet findes først, når det valgte sted er tegnet.
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => {
    const panel = historikRef.current;
    if (!panel || tilHistorik === null || tilHistorik !== valgt) return;
    panel.open = true;
    panel.scrollIntoView?.({ block: 'start' });
    panel.querySelector('summary')?.focus();
    setTilHistorik(null);
  });
  const aabnDialog = (dialog: StedDialog) => {
    setDryRunVisning(null);
    setAabenDialog(dialog);
  };

  const lukDialog = () => setAabenDialog(null);
  const sted = valgtRaekke?.kind === 'sted' ? valgtRaekke : null;
  // »Slet sted« (#746): kun for et sted, kortlisten ikke kender brug af; serveren afviser, hvis andet bruger det.
  const kanSlettes = sted !== null && liste !== null && stedErUbrugt(sted.id, liste);
  // Spørgsmålet gælder det viste. En fortrydelse udefra, en genhentning og skift af øvetilstand lukker det, så der spørges igen.
  const { spoerg, dialog: bekraeftDialog } = useBekraeft(`${valgt ?? ''}|${forbigaaet}|${dryRun}`);
  const spoergSlet = () => {
    if (!sted) return;
    const { id, navn } = sted;
    const ugemt = ugemtPaaStedet(id);
    // Et relativt sted kan ikke lægges sammen (RELATIVT), så dialogen henviser kun dertil for andre steder.
    const relativ = sted.sub === 'relativ_henvisning' || erRelativOrdlyd(navn);
    spoergKunForRedaktionen(role, spoerg, (_titel, tekst) => setFejl(tekst))({
      titel: `Slet ${navn}?`,
      tekst: (
        <>
          {relativ
            ? 'Stedet slettes. Navnet gemmes ikke som skrivemåde.'
            : 'Stedet og dets navneformer slettes. Navnet gemmes ikke som skrivemåde; skal det bevares, så brug ›Læg sammen…‹ i stedet.'}
          {bekraeftUgemt(ugemt.linjer)}
        </>
      ),
      knap: 'Slet sted',
      farlig: true,
      fortrydelse: 'Kan fortrydes fra kvitteringen bagefter.',
      udfoer: async () => {
        const svar = await skrivSted({ art: 'sletSted', subjektType: 'place', subjektId: id, placeId: id }, {
          maalId: id, maalNavn: navn, visMaal: false,
          efterLaes: async (r) => {
            const n = Number((r as { navneformer?: unknown } | null)?.navneformer ?? 0);
            return [n > 0 ? `Stedet er slettet med ${n} navneform${n === 1 ? '' : 'er'}.` : 'Stedet er slettet.'];
          },
        }, () => ugemt.noegler.forEach(meldGemt));
        if (svar.ok === false) {
          const { kode, besked } = svar.fejl;
          setFejl(sletHenvisningerTekst(svar.fejl) ?? fjernKode(oversaetFejl(kode ? `${kode}: ${besked}` : besked)));
        }
      },
    });
  };
  const registerSted = sted ? register.get(sted.id) : undefined;
  const retGrund = sted?.laast ? LAAST : sted?.sub === 'relativ_henvisning' ? RELATIVT : undefined;
  const sammenlaegGrund = retGrund ?? (sted && erRelativOrdlyd(sted.navn) ? RELATIVT : undefined);

  const chip = (aktiv: boolean): React.CSSProperties => ({
    fontSize: 12.5, fontWeight: 600, borderRadius: 14, padding: '4px 10px', cursor: 'pointer',
    border: `1px solid ${aktiv ? T.bordeaux : T.lineStrong}`, background: aktiv ? T.bordeaux : '#fff', color: aktiv ? T.onBordeaux : T.ink,
  });

  return (
    <div style={{ display: 'flex', height: '100%', minHeight: 0 }}>
      <div data-scroll style={{ flex: 'none', width: 340, borderRight: `1px solid ${T.line}`, overflowY: 'auto', padding: 14, background: T.surfaceGround }}>
        <button type="button" disabled={travl} style={{ ...chip(false), marginBottom: 8 }} onClick={() => aabnDialog({ art: 'opret' })}>+ Nyt sted</button>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
          {FILTRE.map((f) => (
            <button key={f.key} type="button" aria-pressed={filter === f.key} style={chip(filter === f.key)} onClick={() => setFilter(f.key)}>{f.label}</button>
          ))}
        </div>
        <label style={{ display: 'block', fontSize: 13, color: T.ink, marginTop: 8 }}>
          <input type="checkbox" checked={kunMistaenkelige} onChange={(e) => setKunMistaenkelige(e.target.checked)} /> Kun mistænkelige navne
        </label>
        <input aria-label="Søg på navn" placeholder="Søg på navn" value={soeg} onChange={(e) => setSoeg(e.target.value)}
          style={{ width: '100%', margin: '10px 0', fontSize: 14, border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '7px 9px', background: '#fff' }} />
        {navneformer === 'fejl' && soeg.trim() ? <div role="status" style={{ fontSize: 13, color: T.inkMuted }}>Stedernes andre navne kunne ikke hentes, så der søges kun på stednavnet.</div> : null}
        {indlaesFejl ? (
          <div role="alert" style={{ fontSize: 13, color: T.danger }}>
            {foraeldet ? <>Listen kunne ikke hentes igen. Det, du ser, kan være forældet, så intet kan ændres her, før den er hentet. {indlaesFejl}{' '}
              <button type="button" onClick={hentIgen}>Hent igen</button></> : indlaesFejl}
          </div>
        ) : null}
        {registerFejl ? (
          <div role="alert" style={{ fontSize: 13, color: T.danger }}>
            Stedregistret kunne ikke hentes. {registerFejl}{' '}
            <button type="button" disabled={travl} onClick={() => void genindlaes()}>Prøv igen</button>
          </div>
        ) : null}
        {typeFejl ? <div role="alert" style={{ fontSize: 13, color: T.danger }}>{typeFejl}</div> : null}
        {!liste && !indlaesFejl ? <div style={{ fontSize: 13, color: T.inkMuted }}>Henter listen…</div> : null}
        {liste && synlige.length === 0 ? <div style={{ fontSize: 13, color: T.inkMuted }}>Ingen poster passer.</div> : null}
        {synlige.map((r) => (
          <div key={r.noegle} role="button" tabIndex={0} onClick={() => vaelgRaekke(r.noegle)}
            onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); vaelgRaekke(r.noegle); } }}
            style={{ padding: '8px 10px', borderRadius: 8, cursor: 'pointer', marginBottom: 3, background: r.noegle === valgt ? T.surfaceRaised : 'transparent' }}>
            <div style={{ fontSize: 14, fontWeight: 600, color: T.ink }}>{r.navn}</div>
            <div style={{ fontSize: 12, color: T.inkMuted }}>
              {r.kind === 'gods' ? 'gods' : 'sted'} · {r.sub} · brug {r.brug}
              {r.status === 'laant' ? ` · vises ved ${r.laantFra}` : ''}
              {r.laast ? ' · låst' : ''}
            </div>
            {(mistanke.get(r.noegle) ?? []).length > 0 ? (
              <div style={{ fontSize: 11.5, color: T.inkMuted }}>mistænkeligt: {(mistanke.get(r.noegle) ?? []).join(', ')}</div>
            ) : null}
          </div>
        ))}
      </div>
      <div data-scroll style={{ display: 'flex', flexDirection: 'column', flex: 1, height: '100%', minWidth: 0, overflowY: 'auto' }}>
        {valgBesked ? <div aria-live="polite" style={{ margin: '12px 22px 0', fontSize: 13, color: T.danger }}>{valgBesked}</div> : null}
        {tabt.length ? (
          <div aria-live="polite" style={{ margin: '12px 22px 0', fontSize: 13, color: T.danger }}>
            {(['stedetVaek', 'dialog', 'uvist'] as const).map((grund) => {
              const linjer = tabt.filter((t) => t.grund === grund);
              return linjer.length ? (
                <div key={grund}>
                  {TABT_OVERSKRIFT[grund]}
                  <ul style={{ margin: '4px 0', paddingLeft: 20 }}>{linjer.map((t) => <li key={t.linje}>{t.linje}</li>)}</ul>
                </div>
              ) : null;
            })}
            <button type="button" onClick={() => setTabt([])}>Fjern beskeden</button>
          </div>
        ) : null}
        {valgtRaekke ? (
          <>
            <div style={{ display: 'flex', flexDirection: 'column', flex: '1 0 auto', minHeight: 0 }}>
              <StedDetalje key={valgtRaekke.noegle} role={role} onFejl={setFejl}
                vistVed={liste && valgtRaekke.kind === 'sted' ? vistVedUdenPunkt(valgtRaekke.id, liste) : null}
                godsstedFor={liste && valgtRaekke.kind === 'sted' ? liste.steder.find((s) => s.id === valgtRaekke.id)?.godssted_for.length ?? 0 : 0}
                raekke={valgtRaekke} naboer={naboer} travl={travl} fejl={fejl} besked={besked} teknisk={dryRunVisning && besked === dryRunVisning.saetning ? dryRunVisning.teknisk : ''}
                onGem={gem} onFjern={fjern} onFjernQid={fjernWikidataId}
                brug={sted ? (
                  <>
                    <Navneformer placeId={sted.id} revision={revision} laast={sted.laast} travl={travl} advar={advar} korSted={korSted} />
                    <StedBrug stedId={sted.id} revision={revision} markeret={markeretFaktum} travl={travl}
                      valgte={valgteFakta} onValgte={vaelgFakta} />
                    {valgteFakta.size > 0 ? (
                      <button type="button" style={{ ...chip(false), marginTop: 6 }} disabled={travl || sted.laast || !registerSted}
                        title={sted.laast ? LAAST : undefined}
                        onClick={() => {
                          if (registerSted) aabnDialog({ art: 'flyt', fraSted: registerSted, factIds: [...valgteFakta] });
                        }}>
                        Flyt valgte til…
                      </button>
                    ) : null}
                  </>
                ) : null}
                handlinger={sted ? (
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 8 }}>
                    <button type="button" style={chip(false)} title={retGrund} disabled={travl || !!retGrund || !registerSted} onClick={() => aabnDialog({ art: 'retNavn' })}>Ret navn…</button>
                    <button type="button" style={chip(false)} title={sammenlaegGrund} disabled={travl || !!sammenlaegGrund} onClick={() => aabnDialog({ art: 'sammenlaeg', maalId: null })}>Læg sammen…</button>
                    {kanSlettes ? (
                      <button type="button" style={chip(false)} title={sted.laast ? LAAST : undefined} disabled={travl || sted.laast} onClick={spoergSlet}>Slet sted…</button>
                    ) : null}
                  </div>
                ) : null}
              />
            </div>
            {role === 'redaktion' ? (
              <details ref={historikRef} style={{ flexShrink: 0, padding: '0 22px 12px' }}>
                <summary style={{ cursor: 'pointer', fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk, margin: '8px 0 10px' }}>Historik</summary>
                <HistorikPanel key={valgtRaekke.noegle} type={valgtRaekke.kind === 'gods' ? 'estate' : 'place'} id={valgtRaekke.id}
                  revision={revision} travl={travl} fortryd={fortrydSted} />
              </details>
            ) : null}
          </>
        ) : (
          <div style={{ padding: 24, fontSize: 14, color: T.inkMuted }}>
            {fejl ? <div role="alert" style={{ fontSize: 13, color: T.danger, marginBottom: 12 }}>{fejl}</div> : null}
            {besked ? <><pre style={{ fontSize: 12, whiteSpace: 'pre-wrap', marginBottom: 12 }}>{besked}</pre>{dryRunVisning && besked === dryRunVisning.saetning ? <TekniskFold tekst={dryRunVisning.teknisk} /> : null}</> : null}
            Vælg et sted eller et gods i listen for at placere det på kortet.
          </div>
        )}
      </div>
      {bekraeftDialog}
      {aabenDialog?.art === 'opret' ? (
        <NytStedDialog register={register} typer={typer} korSted={korSted} dryRunTekst={dryRunVisning} advar={advar} spaerret={travl}
          onLuk={lukDialog} onFaerdig={(id, resultat) => {
            lukDialog();
            if (id === null) { setBesked(resultat); return; }
            setBesked(`Nyt sted: ${resultat}`); // står der, hvis redaktøren bliver på det viste sted for at gemme dét
            // Et almindeligt »Gemt.« siger kvitteringen; kun det, den ikke siger, gentages ved stedet.
            vaelgSted(id, resultat === 'Gemt.' ? undefined : () => setBesked(resultat));
          }} />
      ) : null}
      {aabenDialog?.art === 'retNavn' && registerSted ? (
        <RetNavnDialog key={registerSted.id} sted={registerSted} register={register} typer={typer}
          korSted={korSted} dryRunTekst={dryRunVisning} advar={advar} spaerret={travl} onLuk={lukDialog}
          onFaerdig={(id) => { lukDialog(); vaelgSted(id); }}
          onSammenlaegMed={(maalId) => aabnDialog({ art: 'sammenlaeg', maalId })} />
      ) : null}
      {aabenDialog?.art === 'sammenlaeg' && sted && !renderDialog ? (
        <SammenlaegDialog key={sted.id} fraId={sted.id} startMaalId={aabenDialog.maalId} register={register}
          laastIds={laastIds} revision={revision} travl={travl} arbejder={skriver} onHentIgen={foraeldet ? hentIgen : undefined} dryRunTekst={dryRunVisning} advar={advar} ugemtPaaStedet={ugemtPaaStedet}
          korMedKvittering={korMedKvittering} vaelgSted={vaelgSted} onLuk={lukDialog} />
      ) : null}
      {aabenDialog?.art === 'flyt' && !renderDialog ? (
        <FlytDialog fraSted={aabenDialog.fraSted} factIds={aabenDialog.factIds} register={register}
          laastIds={laastIds} travl={travl} arbejder={skriver} onHentIgen={foraeldet ? hentIgen : undefined} dryRunTekst={dryRunVisning} advar={advar} ugemtPaaStedet={ugemtPaaStedet} korMedKvittering={korMedKvittering}
          vaelgSted={vaelgSted} onLuk={lukDialog} onMarkeret={setMarkeretFaktum} />
      ) : null}
      {(aabenDialog?.art === 'sammenlaeg' || aabenDialog?.art === 'flyt') && renderDialog?.({
        aabenDialog, valgtStedId: sted?.id ?? null, register, typer, laastIds, revision, travl,
        dryRunTekst: dryRunVisning, korSted, korMedKvittering, vaelgSted, ugemtPaaStedet, luk: lukDialog,
      })}
    </div>
  );
}
