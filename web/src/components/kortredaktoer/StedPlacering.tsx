// Redaktion → Steder (#602): arbejdsliste over steder og godser uden (eller med lånt/omtrentligt) punkt og et kort,
// hvor redaktøren placerer dem. Siden ejer listen og alle skrivninger (submitChange: dry-run/rolle som resten af
// Redaktion); den valgte række bliver stående efter gem, og et gods går over i det nye godssted.
import { useCallback, useEffect, useMemo, useRef, useState, type MutableRefObject } from 'react';
import { T } from '../../theme';
import { hentKortredaktoerListe, hentStedRegister, hentStedTyper, vistVedUdenPunkt, type KortListe, type RegisterSted } from '../../data/kortredaktoer';
import { aendringTekst, tekniskKald } from '../../data/aendringTekst';
import { oversaetFejl, strukturFejl, submitChange, type Change, type StrukturFejl } from '../../data/redaktionWrite';
import { fetchHistorik, type HistPost } from '../../data/historik';
import { forladSikkert, ugemteFormularer, ugemteLinjer, useMeldGemt } from '../../data/ugemt';
import { bekraeftUgemt, spoergKunForRedaktionen, useBekraeft } from '../BekraeftDialog';
import { HistorikPanel, type FortrydUdfald } from '../HistorikPanel';
import { type DryRunTekst, TekniskFold } from './Dialog';
import { FlytDialog } from './FlytDialog';
import { Kvittering, type KvitteringData } from './Kvittering';
import { navneformNoegle, Navneformer } from './Navneformer';
import { NYT_STED_NOEGLE, NytStedDialog } from './NytStedDialog';
import { RetNavnDialog, retNavnNoegle } from './RetNavnDialog';
import { SammenlaegDialog } from './SammenlaegDialog';
import { StedBrug } from './StedBrug';
import { placeringNoegle, StedDetalje, type GemInput } from './StedDetalje';
import { byggRaekker, filtrerOgSorter, fjernKode, type Filter } from './kortRaekke';
import { erRelativOrdlyd, mistaenkeligeNavn } from './stedNavneTjek';
import { sletHenvisningerTekst, stedErUbrugt, vaelgFortrydPost } from './stedRedaktion';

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
type KvitteringsInput = Pick<KvitteringData, 'maalId' | 'maalNavn' | 'visMaal'> & {
  efterLaes: (result: unknown) => Promise<string[]>;
  /** Kvitteringen står, til næste skrivning, også når et andet sted vælges (et slettet sted har ingen anden fortrydvej). */
  bevar?: boolean;
};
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

const fejlTekst = (e: unknown) => fjernKode(String((e as Error)?.message ?? e));

export function StedPlacering({ role, dryRun, fortryd, spaerre: deltSpaerre, renderDialog, send = submitChange, onBegynd }: {
  role: string;
  /** Arbejdsbordets skrivevej: den afviser efter logout eller brugerskift (historikken læses før skrivningen). */
  send?: typeof submitChange;
  /** En ny skrivning begynder: ejeren rydder sin gamle kvittering (#552). */
  onBegynd?: () => void;
  dryRun: boolean;
  fortryd: (post: HistPost, force: boolean) => Promise<FortrydUdfald>;
  spaerre?: MutableRefObject<Promise<void> | null>;
  renderDialog?: (props: StedDialogProps) => React.ReactNode;
}) {
  const [liste, setListe] = useState<KortListe | null>(null);
  const [indlaesFejl, setIndlaesFejl] = useState('');
  const [register, setRegister] = useState<Map<string, RegisterSted>>(() => new Map());
  const [registerFejl, setRegisterFejl] = useState('');
  const [typer, setTyper] = useState<StedDialogProps['typer']>([]);
  const [typeFejl, setTypeFejl] = useState('');
  const [filter, setFilter] = useState<Filter>('mangler');
  const [soeg, setSoeg] = useState('');
  const [kunMistaenkelige, setKunMistaenkelige] = useState(false);
  const [valgt, setValgtState] = useState<string | null>(null);
  const valgtNu = useRef<string | null>(null); // det valgte lige nu, til svar, der først kommer senere
  const setValgt = (noegle: string) => { valgtNu.current = noegle; setValgtState(noegle); };
  const [skriver, setTravl] = useState(false);
  // Listen kunne ikke hentes igen efter en ændring: intet kan skrives på de gamle data, før den er hentet.
  const [foraeldet, setForaeldet] = useState(false);
  const travl = skriver || foraeldet;
  const [tabt, setTabt] = useState<string[]>([]);
  const advar = role === 'redaktion';
  const meldGemt = useMeldGemt();
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);
  const [fejl, setFejl] = useState('');
  const [besked, setBesked] = useState('');
  const [revision, setRevision] = useState(0);
  const [kvittering, setKvittering] = useState<(KvitteringData & { nummer: number; bevar?: boolean }) | null>(null);
  const kvitteringsNummer = useRef(0);
  const [dryRunVisning, setDryRunVisning] = useState<DryRunTekst | null>(null);
  const [aabenDialog, setAabenDialog] = useState<StedDialog | null>(null);
  const [valgteFakta, setValgteFakta] = useState<Set<string>>(() => new Set());
  const [markeretFaktum, setMarkeretFaktum] = useState<string | null>(null);
  const internSpaerre = useRef<Promise<void> | null>(null);
  const spaerre = deltSpaerre ?? internSpaerre;
  const laeseRev = useRef(0);

  // efterAendring: der er netop skrevet, så fejler listen, er det viste forældet.
  const genindlaes = useCallback(async (efterAendring = false) => {
    const laesning = ++laeseRev.current;
    await Promise.all([
      hentKortredaktoerListe().then((liste) => {
        if (laesning !== laeseRev.current) return;
        // Er det valgte sted væk, forsvinder dets formularer. Det skrevne vises i stedet.
        const { current: valgt } = valgtNu;
        if (valgt !== null && !byggRaekker(liste).some((r) => r.noegle === valgt)) {
          const { linjer } = ugemtPaa(valgt);
          if (linjer.length) setTabt(linjer);
        }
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
        setRegister(new Map(steder.map((sted) => [sted.id, sted])));
        setRegisterFejl('');
      }, (e) => {
        if (laesning !== laeseRev.current) return;
        setRegister(new Map());
        setRegisterFejl(fejlTekst(e));
        const linjer = ugemteLinjer('kort:ret-navn');
        if (linjer.length) setTabt(linjer);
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
    () => new Map(raekker.map((r) => [r.noegle, r.navn === '(uden navn)' ? [] : mistaenkeligeNavn(r.navn)])),
    [raekker],
  );
  const synlige = useMemo(() => {
    const liste = filtrerOgSorter(raekker, filter, soeg);
    return kunMistaenkelige ? liste.filter((r) => (mistanke.get(r.noegle) ?? []).length > 0) : liste;
  }, [raekker, filter, soeg, kunMistaenkelige, mistanke]);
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
  const hentIgen = () => { void genindlaes(); setRevision((n) => n + 1); };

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

  async function genindlaesEfterAendring() {
    await genindlaes(true);
    rydFaktavalg();
    setRevision((n) => n + 1);
    setAabenDialog((dialog) => dialog?.art === 'flyt' ? null : dialog);
  }

  // naarGemt kaldes, så snart databasen har bekræftet (aldrig i øvetilstand), før listen hentes igen.
  async function skrivSted(change: Change, k?: KvitteringsInput, naarGemt?: () => void): Promise<StedSkriveUdfald> {
    const operation = tagSpaerren<StedSkriveUdfald>(async () => {
      onBegynd?.();
      setKvittering(null);
      setFejl('');
      setBesked('');
      setDryRunVisning(null);
      const placering = change.art === 'placerSted' || change.art === 'placerGods';
      const laesHistorik = (id: string) => fetchHistorik(id, 'place').catch(() => null);
      const foer = k && !dryRun ? await laesHistorik(k.maalId) : null;
      let res: Awaited<ReturnType<typeof submitChange>>;
      try {
        res = await send(change, { dryRun, role });
      } catch (e) {
        if (placering) await genindlaesEfterAendring();
        return { ok: false, fejl: strukturFejl(e) };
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
      let nyKvittering: KvitteringData | null = null;
      if (k) {
        const historik = laesHistorik(k.maalId);
        let linjer: string[];
        try {
          linjer = await k.efterLaes(res.result);
        } catch {
          linjer = ['Skrivningen er gennemført, men resultatet kunne ikke vises.'];
        }
        const efter = await historik;
        const fortrydPost = foer && efter ? vaelgFortrydPost(foer, efter) : null;
        nyKvittering = { maalId: k.maalId, maalNavn: k.maalNavn, visMaal: k.visMaal, linjer, fortrydPost };
      }
      await genindlaesEfterAendring();
      if (nyKvittering) setKvittering({ ...nyKvittering, nummer: ++kvitteringsNummer.current, bevar: k?.bevar });
      return { ok: true, result: res.result };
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
      setBesked(`${om}Gemt.`);
    }
  }

  const gem = (input: GemInput, naarSkrevet: () => void) => {
    if (!valgtRaekke) return;
    void kor(valgtRaekke.kind === 'gods'
      ? { art: 'placerGods', subjektType: 'estate', subjektId: valgtRaekke.id, estateId: valgtRaekke.id, lat: input.lat, lon: input.lon, sikkerhed: input.sikkerhed }
      : { art: 'placerSted', subjektType: 'place', subjektId: valgtRaekke.id, placeId: valgtRaekke.id, lat: input.lat, lon: input.lon, sikkerhed: input.sikkerhed },
    naarSkrevet);
  };
  const fjern = async (naarSkrevet: () => void) => {
    if (!valgtRaekke || valgtRaekke.kind !== 'sted') return;
    await kor({ art: 'placerSted', subjektType: 'place', subjektId: valgtRaekke.id, placeId: valgtRaekke.id, lat: null, lon: null, sikkerhed: null, fjernQid: false }, naarSkrevet);
  };

  function fjernWikidataId() {
    if (valgtRaekke?.kind !== 'sted' || !valgtRaekke.qid) return;
    const { id, status, lat, lon, sikkerhed } = valgtRaekke;
    const eget = status === 'eget' && lat !== null && lon !== null;
    void kor({
      art: 'placerSted', subjektType: 'place', subjektId: id, placeId: id, fjernQid: true,
      lat: eget ? lat : null, lon: eget ? lon : null, sikkerhed: eget ? sikkerhed : null,
    });
  }

  async function fortrydSted(post: HistPost, force: boolean): Promise<FortrydUdfald> {
    const operation = tagSpaerren(async () => {
      const udfald = await fortryd(post, force);
      if (udfald === 'ok' && !dryRun) {
        await genindlaesEfterAendring();
        setKvittering((k) => k?.fortrydPost?.id === post.id ? { ...k, fortrydPost: null, fortrudt: true } : k);
      }
      return udfald;
    });
    return operation ?? 'fejl';
  }

  const godsIder = useMemo(
    // Et godssteds historik viser de godser, der har stedet som godssted (godssted_for) — ikke sognets uplacerede godser.
    () => (liste && valgtRaekke?.kind === 'sted' ? liste.steder.find((s) => s.id === valgtRaekke.id)?.godssted_for ?? [] : []),
    [liste, valgtRaekke],
  );

  function rydFaktavalg() {
    setValgteFakta(new Set());
    setMarkeretFaktum(null);
  }

  function vaelgFakta(ids: Set<string>) {
    setValgteFakta(ids);
    setMarkeretFaktum((id) => id !== null && ids.has(id) ? id : null);
  }

  const vaelg = (noegle: string) => {
    if (noegle !== valgt) rydFaktavalg();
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
  const vaelgRaekke = (noegle: string) => skiftTil(noegle, () => {
    setKvittering((k) => k?.bevar ? k : null);
    vaelg(noegle);
  });
  const vaelgSted = (id: string, saa?: () => void) => skiftTil(`sted:${id}`, () => {
    setFilter('alle');
    setSoeg('');
    setKunMistaenkelige(false);
    vaelg(`sted:${id}`);
    saa?.();
  });
  const aabnDialog = (dialog: StedDialog) => {
    setDryRunVisning(null);
    setAabenDialog(dialog);
  };

  const lukDialog = () => setAabenDialog(null);
  const sted = valgtRaekke?.kind === 'sted' ? valgtRaekke : null;
  // »Slet sted« (#746): kun for et sted, kortlisten ikke kender brug af; serveren afviser, hvis andet bruger det.
  const kanSlettes = sted !== null && liste !== null && stedErUbrugt(sted.id, liste);
  const { spoerg, dialog: bekraeftDialog } = useBekraeft(valgt ?? '');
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
          maalId: id, maalNavn: navn, visMaal: false, bevar: true,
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
        {indlaesFejl ? (
          <div role="alert" style={{ fontSize: 13, color: T.danger }}>
            {foraeldet ? <>Listen kunne ikke hentes igen. Det, du ser, kan være forældet, så intet kan ændres her, før den er hentet. {indlaesFejl}{' '}
              <button type="button" onClick={hentIgen}>Hent igen</button></> : indlaesFejl}
          </div>
        ) : null}
        {registerFejl ? (
          <div role="alert" style={{ fontSize: 13, color: T.danger }}>
            Stedregistret kunne ikke hentes. {registerFejl}{' '}
            <button type="button" onClick={() => void genindlaes()}>Prøv igen</button>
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
        {kvittering ? <Kvittering key={kvittering.nummer} {...kvittering} travl={travl} onFortryd={fortrydSted} onVisMaal={(id) => vaelgSted(id)} /> : null}
        {tabt.length ? (
          <div aria-live="polite" style={{ margin: '12px 22px 0', fontSize: 13, color: T.danger }}>
            Stedet kunne ikke længere vises, så dette er ikke gemt:
            <ul style={{ margin: '4px 0', paddingLeft: 20 }}>{tabt.map((linje, i) => <li key={i}>{linje}</li>)}</ul>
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
            <details style={{ flexShrink: 0, padding: '0 22px 12px' }}>
              <summary style={{ cursor: 'pointer', fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk, margin: '8px 0 10px' }}>Historik</summary>
              <HistorikPanel key={`${valgtRaekke.noegle}:${revision}`} personId={valgtRaekke.id}
                subjektType={valgtRaekke.kind === 'gods' ? 'estate' : 'place'} godsIds={godsIder.length > 0 ? godsIder : undefined}
                dryRun={dryRun} travl={travl} onFortryd={fortrydSted} />
            </details>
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
        <NytStedDialog register={register} typer={typer} korSted={korSted} dryRunTekst={dryRunVisning} advar={advar}
          onLuk={lukDialog} onFaerdig={(id, resultat) => {
            lukDialog();
            setBesked(`Nyt sted: ${resultat}`); // står der, hvis redaktøren bliver på det viste sted for at gemme dét
            vaelgSted(id, () => setBesked(resultat));
          }} />
      ) : null}
      {aabenDialog?.art === 'retNavn' && registerSted ? (
        <RetNavnDialog key={registerSted.id} sted={registerSted} register={register} typer={typer}
          korSted={korSted} dryRunTekst={dryRunVisning} advar={advar} onLuk={lukDialog}
          onFaerdig={(id) => { lukDialog(); vaelgSted(id, () => setBesked('Gemt.')); }}
          onSammenlaegMed={(maalId) => aabnDialog({ art: 'sammenlaeg', maalId })} />
      ) : null}
      {aabenDialog?.art === 'sammenlaeg' && sted && !renderDialog ? (
        <SammenlaegDialog key={sted.id} fraId={sted.id} startMaalId={aabenDialog.maalId} register={register}
          laastIds={laastIds} revision={revision} travl={travl} dryRunTekst={dryRunVisning} advar={advar} ugemtPaaStedet={ugemtPaaStedet}
          korMedKvittering={korMedKvittering} vaelgSted={vaelgSted} onLuk={lukDialog} />
      ) : null}
      {aabenDialog?.art === 'flyt' && !renderDialog ? (
        <FlytDialog fraSted={aabenDialog.fraSted} factIds={aabenDialog.factIds} register={register}
          laastIds={laastIds} travl={travl} dryRunTekst={dryRunVisning} advar={advar} ugemtPaaStedet={ugemtPaaStedet} korMedKvittering={korMedKvittering}
          vaelgSted={vaelgSted} onLuk={lukDialog} onMarkeret={setMarkeretFaktum} />
      ) : null}
      {(aabenDialog?.art === 'sammenlaeg' || aabenDialog?.art === 'flyt') && renderDialog?.({
        aabenDialog, valgtStedId: sted?.id ?? null, register, typer, laastIds, revision, travl,
        dryRunTekst: dryRunVisning, korSted, korMedKvittering, vaelgSted, ugemtPaaStedet, luk: lukDialog,
      })}
    </div>
  );
}
