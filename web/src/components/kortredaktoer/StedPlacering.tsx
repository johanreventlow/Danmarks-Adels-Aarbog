// Redaktion → Steder (#602): arbejdsliste over steder og godser uden (eller med lånt/omtrentligt) punkt og et kort,
// hvor redaktøren placerer dem. Siden ejer listen og alle skrivninger (submitChange: dry-run/rolle som resten af
// Redaktion); den valgte række bliver stående efter gem, og et gods går over i det nye godssted.
import { useCallback, useEffect, useMemo, useRef, useState, type MutableRefObject } from 'react';
import { T } from '../../theme';
import { hentKortredaktoerListe, hentStedRegister, hentStedTyper, type KortListe, type RegisterSted } from '../../data/kortredaktoer';
import { aendringTekst, tekniskKald } from '../../data/aendringTekst';
import { oversaetFejl, strukturFejl, submitChange, type Change, type StrukturFejl } from '../../data/redaktionWrite';
import { fetchHistorik, type HistPost } from '../../data/historik';
import { HistorikPanel, type FortrydUdfald } from '../HistorikPanel';
import { type DryRunTekst, TekniskFold } from './Dialog';
import { FlytDialog } from './FlytDialog';
import { Kvittering, type KvitteringData } from './Kvittering';
import { Navneformer } from './Navneformer';
import { NytStedDialog } from './NytStedDialog';
import { RetNavnDialog } from './RetNavnDialog';
import { SammenlaegDialog } from './SammenlaegDialog';
import { StedBrug } from './StedBrug';
import { StedDetalje, type GemInput } from './StedDetalje';
import { byggRaekker, filtrerOgSorter, fjernKode, type Filter } from './kortRaekke';
import { erRelativOrdlyd, mistaenkeligeNavn } from './stedNavneTjek';
import { vaelgFortrydPost } from './stedRedaktion';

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
  luk: () => void;
};

const fejlTekst = (e: unknown) => fjernKode(String((e as Error)?.message ?? e));

export function StedPlacering({ role, dryRun, fortryd, spaerre: deltSpaerre, renderDialog, onBegynd }: {
  role: string;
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
  const [valgt, setValgt] = useState<string | null>(null);
  const [travl, setTravl] = useState(false);
  const [fejl, setFejl] = useState('');
  const [besked, setBesked] = useState('');
  const [revision, setRevision] = useState(0);
  const [kvittering, setKvittering] = useState<(KvitteringData & { nummer: number }) | null>(null);
  const kvitteringsNummer = useRef(0);
  const [dryRunVisning, setDryRunVisning] = useState<DryRunTekst | null>(null);
  const [aabenDialog, setAabenDialog] = useState<StedDialog | null>(null);
  const [valgteFakta, setValgteFakta] = useState<Set<string>>(() => new Set());
  const [markeretFaktum, setMarkeretFaktum] = useState<string | null>(null);
  const internSpaerre = useRef<Promise<void> | null>(null);
  const spaerre = deltSpaerre ?? internSpaerre;
  const laeseRev = useRef(0);

  const genindlaes = useCallback(async () => {
    const laesning = ++laeseRev.current;
    await Promise.all([
      hentKortredaktoerListe().then((liste) => {
        if (laesning !== laeseRev.current) return;
        setListe(liste);
        setIndlaesFejl('');
      }, (e) => {
        if (laesning === laeseRev.current) setIndlaesFejl(fejlTekst(e));
      }),
      hentStedRegister().then((steder) => {
        if (laesning !== laeseRev.current) return;
        setRegister(new Map(steder.map((sted) => [sted.id, sted])));
        setRegisterFejl('');
      }, (e) => {
        if (laesning !== laeseRev.current) return;
        setRegister(new Map());
        setRegisterFejl(fejlTekst(e));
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
        await genindlaes();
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
    await genindlaes();
    rydFaktavalg();
    setRevision((n) => n + 1);
    setAabenDialog((dialog) => dialog?.art === 'flyt' ? null : dialog);
  }

  async function korSted(change: Change, k?: KvitteringsInput): Promise<StedSkriveUdfald> {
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
        res = await submitChange(change, { dryRun, role });
      } catch (e) {
        if (placering) await genindlaesEfterAendring();
        return { ok: false, fejl: strukturFejl(e) };
      }

      if (res.dryRun) {
        const visning: DryRunTekst = { saetning: `Øvetilstand: ville ${aendringTekst(change).villeGoere}. Intet er gemt.`, teknisk: tekniskKald(res.call) };
        setDryRunVisning(visning);
        if (placering || change.art === 'retNavneformDetalje') setBesked(visning.saetning);
        return { ok: 'dryRun' };
      }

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
      if (nyKvittering) setKvittering({ ...nyKvittering, nummer: ++kvitteringsNummer.current });
      return { ok: true, result: res.result };
    });
    return operation ?? { ok: false, fejl: strukturFejl(new Error('En anden handling er i gang.')) };
  }

  function korMedKvittering(change: Change, k: KvitteringsInput): Promise<StedSkriveUdfald> {
    return korSted(change, k);
  }

  async function kor(change: Change) {
    if (spaerre.current) return;
    const svar = await korSted(change);
    if (svar.ok === false) {
      const { kode, besked } = svar.fejl;
      setFejl(fjernKode(oversaetFejl(kode ? `${kode}: ${besked}` : besked)));
    }
    if (svar.ok === true) {
      // Et gods får sit eget godssted: id'et kommer fra red_placer_gods.
      if (change.art === 'placerGods' && svar.result != null) setValgt(`sted:${String(svar.result)}`);
      setBesked('Gemt.');
    }
  }

  const gem = (input: GemInput) => {
    if (!valgtRaekke) return;
    void kor(valgtRaekke.kind === 'gods'
      ? { art: 'placerGods', subjektType: 'estate', subjektId: valgtRaekke.id, estateId: valgtRaekke.id, lat: input.lat, lon: input.lon, sikkerhed: input.sikkerhed }
      : { art: 'placerSted', subjektType: 'place', subjektId: valgtRaekke.id, placeId: valgtRaekke.id, lat: input.lat, lon: input.lon, sikkerhed: input.sikkerhed });
  };
  const fjern = () => {
    if (!valgtRaekke || valgtRaekke.kind !== 'sted') return;
    void kor({ art: 'placerSted', subjektType: 'place', subjektId: valgtRaekke.id, placeId: valgtRaekke.id, lat: null, lon: null, sikkerhed: null, fjernQid: false });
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
  const vaelgRaekke = (noegle: string) => {
    setKvittering(null);
    vaelg(noegle);
  };
  const vaelgSted = (id: string) => {
    setFilter('alle');
    setSoeg('');
    setKunMistaenkelige(false);
    vaelg(`sted:${id}`);
  };
  const aabnDialog = (dialog: StedDialog) => {
    setDryRunVisning(null);
    setAabenDialog(dialog);
  };

  const lukDialog = () => setAabenDialog(null);
  const sted = valgtRaekke?.kind === 'sted' ? valgtRaekke : null;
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
        {indlaesFejl ? <div role="alert" style={{ fontSize: 13, color: T.danger }}>{indlaesFejl}</div> : null}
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
        {kvittering ? <Kvittering key={kvittering.nummer} {...kvittering} travl={travl} onFortryd={fortrydSted} onVisMaal={vaelgSted} /> : null}
        {valgtRaekke ? (
          <>
            <div style={{ display: 'flex', flexDirection: 'column', flex: '1 0 auto', minHeight: 0 }}>
              <StedDetalje key={`${valgtRaekke.noegle}:${valgtRaekke.lat}:${valgtRaekke.lon}:${valgtRaekke.sikkerhed}:${valgtRaekke.qid}`}
                raekke={valgtRaekke} naboer={naboer} travl={travl} fejl={fejl} besked={besked} teknisk={dryRunVisning && besked === dryRunVisning.saetning ? dryRunVisning.teknisk : ''}
                onGem={gem} onFjern={fjern} onFjernQid={fjernWikidataId}
                brug={sted ? (
                  <>
                    <Navneformer placeId={sted.id} revision={revision} laast={sted.laast} travl={travl} korSted={korSted} />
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
      {aabenDialog?.art === 'opret' ? (
        <NytStedDialog register={register} typer={typer} korSted={korSted} dryRunTekst={dryRunVisning}
          onLuk={lukDialog} onFaerdig={(id, resultat) => {
            vaelgSted(id);
            setBesked(resultat);
            lukDialog();
          }} />
      ) : null}
      {aabenDialog?.art === 'retNavn' && registerSted ? (
        <RetNavnDialog key={registerSted.id} sted={registerSted} register={register} typer={typer}
          korSted={korSted} dryRunTekst={dryRunVisning} onLuk={lukDialog}
          onFaerdig={(id) => { vaelgSted(id); setBesked('Gemt.'); lukDialog(); }}
          onSammenlaegMed={(maalId) => aabnDialog({ art: 'sammenlaeg', maalId })} />
      ) : null}
      {aabenDialog?.art === 'sammenlaeg' && sted && !renderDialog ? (
        <SammenlaegDialog key={sted.id} fraId={sted.id} startMaalId={aabenDialog.maalId} register={register}
          laastIds={laastIds} revision={revision} travl={travl} dryRunTekst={dryRunVisning}
          korMedKvittering={korMedKvittering} vaelgSted={vaelgSted} onLuk={lukDialog} />
      ) : null}
      {aabenDialog?.art === 'flyt' && !renderDialog ? (
        <FlytDialog fraSted={aabenDialog.fraSted} factIds={aabenDialog.factIds} register={register}
          laastIds={laastIds} travl={travl} dryRunTekst={dryRunVisning} korMedKvittering={korMedKvittering}
          vaelgSted={vaelgSted} onLuk={lukDialog} onMarkeret={setMarkeretFaktum} />
      ) : null}
      {(aabenDialog?.art === 'sammenlaeg' || aabenDialog?.art === 'flyt') && renderDialog?.({
        aabenDialog, valgtStedId: sted?.id ?? null, register, typer, laastIds, revision, travl,
        dryRunTekst: dryRunVisning, korSted, korMedKvittering, vaelgSted, luk: lukDialog,
      })}
    </div>
  );
}
