import { useEffect, useRef, useState, type ReactNode } from 'react';
import { fetchKildetekstPreview, fetchKildetekstUddrag, fetchNavnILog, fetchPosterUdenProfil, fetchPurgePreview, kildetekstFejl, purgeFejl, rensFejl, type BogFund, type BogUddrag, type BogSvar, type BogValg, type DaekOpts, type KildetekstPreview, type NavnILog, type NavnILogFund, type PostUdenProfil, type PurgePreview, type PurgeResult, type RensGrund, type RensOpts } from '../data/personPurge';
import { BogtekstAfsnit, ubesvarede, udenProfilNoegle, uventetSvar } from './BogtekstKontrol';
import { T } from '../theme';

const purgeLabels: Record<string, string> = {
  fortrydelse_mistes: 'Muligheden for at fortryde tidligere ændringer mistes',
  kontrolkoersel_failer: 'En tidligere kontrolkørsel vil ikke længere bestå',
  'forældede_bindinger': 'Kildebindinger bliver forældede',
  anden_paastand: 'En anden persons påstand bruger data, der skal slettes',
  anden_promotion: 'En anden persons kildebinding bruger profilen',
  aaben_koersel: 'En kørsel er stadig åben', aaben_batch: 'En batch er stadig åben',
  afventer_kontrol: 'En kildepersona afventer kontrol',
  // Review 37 R37P11-3 (ceremoni 2): reglen består; teksten viser vejen ud.
  samme_som_knudepunkt: 'Profilen er knudepunkt for andre profiler. Fjern først koblingerne under »Samme person« på profilens redigeringsside, og hent så en ny forhåndsvisning.',
  link_i_tekst: 'En bevaret tekst linker til profilen eller dens data',
  laast_familiefoto: 'Låst familiefoto: tjek billedet, før det frigives igen',
  bevaret_evidens: 'Bevaret kilde/påstand på et låst familiefoto: kan nævne profilen',
  vielse_bliver: 'Forældrenes vielse bliver stående. Se efter i familien, at teksten ikke nævner profilen',
  // Review 37 P3/P10 (ceremoni 2): kontrollistens tekstfund.
  fritekst: 'Teksten nævner profilens navn',
  // Ceremoni 2b: profilens eget id under en person-nøgle (fx en identitetskandidat) — vises åbent. R37C2-2: rækken
  // bliver stående (kun id og score, ingen persondata; decisions 2026-11-26), så teksten oplyser, den beder ikke om en rettelse.
  id_henvisning: 'En intern kildedata-række nævner profilens id (fx en identitetskandidat). Den rummer ingen persondata og bliver stående',
  kun_id: 'Teksten rummer profilens eller en families id som tal — ofte et årstal, sidetal eller en anden talværdi i kildedata',
  bevaret_summary: 'Et bevaret ændringssæts beskrivelse kan nævne profilen',
  bogtekst_import_aaben: 'Fortryd eller udgiv importen først',
};

// Review 37 P6: tabeller med danske navne i stedet for rå stedkoder (»S37b«); koderne står under »Detaljer«.
const TABEL_NAVN: Record<string, string> = {
  person: 'Profilen', fact: 'Oplysninger (fakta)', assertion: 'Påstande', citation: 'Kildehenvisninger',
  conclusion: 'Konklusioner', relation: 'Relationer', narrative: 'Biografier og tekster', note: 'Noter',
  media: 'Billeder og filer', media_variant: 'Billedstørrelser', family: 'Familier', family_member: 'Familiemedlemskaber',
  story: 'Historier', haendelse: 'Hændelser', suggestion: 'Forslag', feed_pin: 'Forside-fastgørelser',
  bookmark: 'Bogmærker', change_event: 'Historik (ændringer)', change_set: 'Historik (ændringssæt)',
  entity_description: 'Beskrivelser', person_external_id: 'Bogens numre',
};
const HANDLING_NAVN: Record<string, string> = {
  slet: 'slettes', skjul: 'skjules for læserne', nulstil: 'nulstilles', bevar_andres: 'bevares (andres data)',
};
const standardKildeNavn = (id: number | string) => `Kilde ${id}`;
const tabelNavn = (tabel: string) => TABEL_NAVN[tabel]
  ?? (tabel.startsWith('private.') ? `Interne spor (${tabel.slice('private.'.length)})` : tabel);

type Props = {
  personId: string; navn: string; dryRun: boolean;
  loadPreview?: (id: string) => Promise<PurgePreview>;
  loadNavnILog?: (id: string) => Promise<NavnILog>;
  execute: (opts: { personId: string; previewSha256: string; dryRun: boolean }) => Promise<PurgeResult>;
  // #783 trin 2: fjern hele den gamle tekst på de valgte steder i ændringsloggen. Uden den vises kun fundene.
  rens?: (opts: RensOpts) => Promise<{ dryRun: boolean }>;
  // Review 37 P5: filoprydningen alene. Køres, når profilen allerede er væk (svaret på sletningen gik tabt).
  oprydning?: () => Promise<PurgeResult>;
  // #883: dæk bogens tekst på det valgte sted. Uden den kan stederne kun ses og lades stå.
  daek?: (opts: DaekOpts) => Promise<{ dryRun: boolean }>;
  loadKildetekstPreview?: (id: string, valg: BogValg) => Promise<KildetekstPreview>;
  loadUddrag?: (fund: BogFund[]) => Promise<BogUddrag[]>;
  loadUdenProfil?: (id: string, sum: string, fra: number) => Promise<PostUdenProfil[]>;
  kildeNavn?: (sourceId: number | string) => string;
  onDeleted: () => void; onClose: () => void;
  // Review 37 P11: når »Slet person…« vælger den fulde sletning, står overskrift og begrundelse øverst.
  overskrift?: string; intro?: ReactNode;
};
type KontrolPost = { k: PurgePreview['til_kontrol'][number]; i: number };
// Links til hvert kontrolsted + selve stederne. Også interne steder uden en redaktionseditor har et konkret linkmål og
// fuld PK. Ankrene bruger indekset i hele listen, så de er entydige på tværs af grupperne.
function kontrolListe(poster: KontrolPost[]) {
  return <>
    <ul>{poster.map(({ k, i }) => <li key={i}>
      <a href={`#purge-kontrol-${i}`}>{k.sted} · {k.tabel} · {JSON.stringify(k.pk)}</a>
    </li>)}</ul>
    {poster.map(({ k, i }) => {
      const entity = k.tabel.replace(/^public\./, '');
      const href = ['person', 'family', 'narrative', 'media', 'source', 'estate'].includes(entity) && k.pk.id != null
        ? `/redaktion/${entity}/${encodeURIComponent(String(k.pk.id))}` : null;
      return <div key={i} id={`purge-kontrol-${i}`} tabIndex={-1} style={{ borderTop: `1px solid ${T.line}`, padding: 8 }}>
        <b>{k.sted} · {k.tabel}</b><p>{JSON.stringify(k.pk)} · {purgeLabels[k.grund] ?? k.grund}</p>
        {href && <a href={href} target="_blank" rel="noreferrer">Åbn stedet i Redaktion</a>}
      </div>;
    })}
  </>;
}

const RENS_GRUND: Record<RensGrund, string> = {
  publiceringshistorik: 'Kan ikke fjernes: teksten er gemt i publiceringens historik',
  bogens_tekst: 'Står i bogens tekst eller en kildes ord og bliver stående',
  slet_oplysningen: 'Kan ikke fjernes endnu: ret oplysningen, og slet så den gamle',
  ret_teksten: 'Kan ikke fjernes endnu: navnet eller et lignende navn står i den nuværende tekst. Ret teksten først',
  staar_i_databasen: 'Står i databasen eller i en nøgle og kan ikke fjernes herfra',
};
const steder = (n: number) => `${n} ${n === 1 ? 'sted' : 'steder'}`;
type Rens = { valgte: ReadonlySet<string>; vaelg: (sted: string, til: boolean) => void; laast: boolean; udfoer: () => void };

// #783: hvor navnet bliver stående i ændringsloggen efter sletningen, og valget af steder, hvor teksten skal fjernes.
type NavnILogTilstand = { tilstand: 'soeger' } | { tilstand: 'fejl' } | { tilstand: 'svar'; svar: NavnILog };
function NavnILogAfsnit({ t, igen, rens }: { t: NavnILogTilstand; igen: () => void; rens: Rens | null }) {
  const [bekraeft, setBekraeft] = useState(false);
  const antalValgte = rens?.valgte.size ?? 0;
  useEffect(() => { setBekraeft(false); }, [antalValgte, t]);
  if (t.tilstand === 'soeger') return <p role="status">Søger efter navnet i ændringsloggen…</p>;
  if (t.tilstand === 'fejl') return <>
    <p>Ændringsloggen kunne ikke gennemsøges, så navnet kan stadig stå i gamle tekster om andre. Du kan slette alligevel, men så kan navnet ikke søges frem bagefter.</p>
    <button type="button" onClick={igen}>Søg igen</button>
  </>;
  const { soegt, navne, antal, fund, delt_navn: deltNavn, navn_renset: navnRenset } = t.svar;
  const rensetNavn = navnRenset && <p>Et af personens egne navne er tidligere fjernet fra loggen, så der er ikke søgt på det. Det kan stadig stå i gamle tekster om andre.</p>;
  const kanRenses = (f: NavnILogFund): f is NavnILogFund & { sted: string } => rens !== null && f.sted !== undefined && f.grund === null;
  const valgteFund = fund.filter((f) => f.sted !== undefined && rens?.valgte.has(f.sted));
  const overskrifter = valgteFund.filter((f) => f.tabel === 'change_set').length;
  const tekster = valgteFund.length - overskrifter;
  const andresSletning = valgteFund.some((f) => f.sletning_af_person && f.tabel !== 'change_set');
  if (!soegt) return navnRenset ? <><p>Der er ikke søgt i ændringsloggen.</p>{rensetNavn}</> : <p>Der er ikke søgt i ændringsloggen, fordi profilen ikke har både et fornavn og et slægtsnavn. Navnet kan stadig stå i gamle tekster om andre.</p>;
  return <>
    {antal === 0 ? <p>Navnet blev ikke fundet i ændringsloggens tekster om andre.</p>
      : <p><b>Navnet står stadig {antal} {antal === 1 ? 'sted' : 'steder'} i ændringsloggen, også efter sletningen.</b></p>}
    {rensetNavn}
    {fund.length < antal && <p>Her vises de første {fund.length} af {antal}.</p>}
    {fund.length > 0 && <ul>{fund.map((f) => <li key={f.sted ?? `${f.tabel}-${JSON.stringify(f.pk)}-${f.felt}`} style={{ marginBottom: 8 }}>
      {kanRenses(f)
        ? <label><input type="checkbox" checked={rens!.valgte.has(f.sted)} disabled={rens!.laast}
            onChange={(e) => rens!.vaelg(f.sted, e.target.checked)} /> <q>{f.uddrag}</q></label>
        : <q>{f.uddrag}</q>}
      <div style={{ fontSize: 12.5, color: T.inkSecondary }}>
        {f.subjekt_type === 'person' && f.subjekt_id != null && <>Om{' '}
          <a href={`/redaktion/person/${encodeURIComponent(String(f.subjekt_id))}`} target="_blank" rel="noreferrer">{f.subjekt_navn ?? `person ${f.subjekt_id}`}</a>{' · '}</>}
        {`${tabelNavn(f.tabel)}, felt ${f.felt} · ${f.antal} ${f.antal === 1 ? 'ændring' : 'ændringer'} · senest ${new Date(f.seneste).toLocaleDateString('da-DK')} · ${f.pk.id != null ? `id ${f.pk.id}` : JSON.stringify(f.pk)} · ændringssæt ${f.change_set_id}`}
        {f.match === 'kort' && ' · kun en del af navnet eller et tidligere navn, kan være en anden person'}
        {f.match === 'fuldt' && deltNavn && ' · en anden person har samme navn eller et længere navn med det i, så det kan være den'}
        {f.grund && ` · ${RENS_GRUND[f.grund] ?? RENS_GRUND.staar_i_databasen}`}
      </div>
    </li>)}</ul>}
    {rens && fund.some(kanRenses) && <>
      <p>Vælg de steder, der handler om personen. Den nuværende tekst om andre ændres ikke.</p>
      {!bekraeft && <button type="button" disabled={rens.laast || antalValgte === 0} onClick={() => setBekraeft(true)}>
        {antalValgte === 0 ? 'Fjern teksten på de valgte steder' : `Fjern teksten ${steder(antalValgte)}`}</button>}
      {bekraeft && <div role="group" aria-label="Bekræft fjernelsen" style={{ border: `1px solid ${T.line}`, padding: 12 }}>
        {tekster > 0 && <p><b>Teksten fjernes for altid fra loggen {steder(tekster)}.</b> De ændringer, den hører til, kan ikke fortrydes bagefter. Ældre udgaver af samme tekst fjernes også, hvis et af de navne, der er søgt efter, står i dem. Kun ét uddrag vises her.</p>}
        {overskrifter > 0 && <p><b>Navnet fjernes for altid fra {overskrifter} {overskrifter === 1 ? 'overskrift' : 'overskrifter'}.</b> Resten af overskriften bliver stående. Det hindrer ikke i sig selv, at ændringen fortrydes.</p>}
        {andresSletning && <p>Et af stederne hører til sletningen af en anden person. Den person kan så ikke genskabes.</p>}
        <button type="button" disabled={rens.laast} onClick={() => setBekraeft(false)}>Annullér</button>{' '}
        <button type="button" disabled={rens.laast} onClick={rens.udfoer}>Ja, fjern teksten</button>
      </div>}
      <p style={{ fontSize: 12.5 }}>Kun ændringsloggen renses. Navnet kan også stå i biografiernes udgivelseshistorik, i originalen til rettede læsefejl, i kopier fra en fortrudt import og i sikkerhedskopier i op til 90 dage.</p>
    </>}
    <p style={{ fontSize: 12.5 }}>Der er søgt efter: {navne.join(', ')}. Søgningen finder ikke fornavne uden slægtsnavn, kun nogle af fornavnene, en titel midt i navnet, forbogstaver, stavevarianter eller omskrivninger som »hans enke«, så den er ikke en garanti. En tidligere eller slettet person kan have haft samme navn, uden at det er nævnt ved fundet.</p>
  </>;
}

export function SletHeltDialog({ personId, navn, dryRun, loadPreview = fetchPurgePreview, loadNavnILog = fetchNavnILog, execute, rens, oprydning, onDeleted, onClose,
  overskrift = 'Slet helt', intro, daek, loadKildetekstPreview = fetchKildetekstPreview, loadUddrag = fetchKildetekstUddrag, loadUdenProfil = fetchPosterUdenProfil, kildeNavn = standardKildeNavn }: Props) {
  const [preview, setPreview] = useState<PurgePreview | null>(null);
  const [typedId, setTypedId] = useState('');
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<ReturnType<typeof purgeFejl> | null>(null);
  const [result, setResult] = useState<PurgeResult | null>(null);
  const [revision, setRevision] = useState(0);
  const writing = useRef(false);
  const [alleredeSlettet, setAlleredeSlettet] = useState(false);
  // Review 37 P5: findes profilen ikke længere (typisk: sletningen lykkedes, men svaret gik tabt), er der intet at
  // slette — men filerne i udbakken skal stadig ryddes op, og listen skal opdateres. I dry-run vises kun beskeden.
  const oprydRef = useRef(oprydning); oprydRef.current = oprydning;
  const deletedRef = useRef(onDeleted); deletedRef.current = onDeleted;
  const haandterFejl = async (e: unknown, erAktiv: () => boolean) => {
    const f = purgeFejl(e);
    if (f.kind !== 'findes_ikke' || dryRun) { if (erAktiv()) setError(f); return; }
    setAlleredeSlettet(true);
    let res: PurgeResult = { kind: 'completed' };
    try { if (oprydRef.current) res = await oprydRef.current(); }
    catch (oe) { res = { kind: 'completed', storageAdvarsel: `Filoprydningen fejlede: ${purgeFejl(oe).tekst}. Prøv igen i »Filer der venter på sletning«.` }; }
    if (!erAktiv()) return;
    setResult(res);
    deletedRef.current();
  };
  // #883: efter en dækning bliver forhåndsvisningen stående, mens den nye hentes, så redaktøren ikke mister sin plads.
  const behold = useRef(false);
  const genhent = () => { behold.current = true; setRevision((n) => n + 1); };
  // »Lad den stå« gemmes kun her. Svaret hører til linjens indhold, så en ændret linje skal besvares igen.
  const [ladStaa, setLadStaa] = useState<ReadonlySet<string>>(new Set());
  const [bogBesked, setBogBesked] = useState<{ fejl: boolean; tekst: string } | null>(null);
  const [daekket, setDaekket] = useState(0);
  useEffect(() => { setLadStaa(new Set()); setBogBesked(null); setDaekket(0); }, [personId]);
  useEffect(() => {
    let active = true;
    const beholdt = behold.current; behold.current = false;
    setLoading(true); if (!beholdt) setPreview(null); setTypedId(''); setError(null); setResult(null); setAlleredeSlettet(false);
    loadPreview(personId).then((p) => {
      if (!active) return;
      // Et forkert RPC-svar må ikke autorisere sletning af den valgte profil.
      if (String(p.person_id) !== personId || !/^[a-f0-9]{64}$/.test(p.sha256)) throw new Error('Ugyldig forhåndsvisning');
      setPreview(p);
    }).catch((e: unknown) => haandterFejl(e, () => active))
      .finally(() => { if (active) setLoading(false); });
    return () => { active = false; };
    // haandterFejl læser oprydning/onDeleted via refs; dryRun følger med i afhængighederne.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [personId, loadPreview, revision, dryRun]);
  // Søgningen venter på forhåndsvisningen, så de to tunge kald ikke kører samtidig. Den påvirker aldrig canDelete.
  const [soegning, setSoegning] = useState(0);
  const [navnILog, setNavnILog] = useState<NavnILogTilstand>({ tilstand: 'soeger' });
  useEffect(() => {
    if (!preview) return;
    let active = true;
    setNavnILog({ tilstand: 'soeger' });
    // Databasen stopper selv efter 8 s; fristen her dækker et svar, der aldrig når frem. Et sent svar vises stadig.
    const frist = setTimeout(() => { if (active) setNavnILog({ tilstand: 'fejl' }); }, 15_000);
    loadNavnILog(personId).then((svar) => { if (active) setNavnILog({ tilstand: 'svar', svar }); })
      .catch(() => { if (active) setNavnILog({ tilstand: 'fejl' }); }).finally(() => clearTimeout(frist));
    return () => { active = false; clearTimeout(frist); };
  }, [preview, personId, loadNavnILog, soegning]);
  // Valgene hører til netop den viste liste: en ny forhåndsvisning eller søgning begynder forfra uden flueben.
  const [valgte, setValgte] = useState<ReadonlySet<string>>(new Set());
  useEffect(() => { setValgte(new Set()); }, [navnILog]);
  const [rensBesked, setRensBesked] = useState<{ fejl: boolean; tekst: string } | null>(null);
  useEffect(() => { setRensBesked(null); }, [personId]);
  const udfoerRens = async () => {
    if (!rens || valgte.size === 0 || writing.current) return;
    writing.current = true; setBusy(true); setRensBesked(null);
    const antal = valgte.size;
    try {
      const res = await rens({ personId, steder: [...valgte], dryRun });
      if (res.dryRun) { setRensBesked({ fejl: false, tekst: 'Øvetilstand: ingen tekst er fjernet.' }); return; }
      setRensBesked({ fejl: false, tekst: `Teksten er fjernet ${steder(antal)} i ændringsloggen. Personen er ikke slettet endnu.` });
      setRevision((n) => n + 1);
    } catch (e) {
      // Også ved et tabt svar: den gamle forhåndsvisning og de gamle valg gælder ikke længere.
      setRensBesked({ fejl: true, tekst: rensFejl(e) });
      setRevision((n) => n + 1);
    } finally { writing.current = false; setBusy(false); }
  };
  const bogFejl = (e: unknown, skriver: boolean) => {
    setBogBesked({ fejl: true, tekst: kildetekstFejl(e, skriver) });
    genhent();
  };
  const udfoerDaek = async (valg: BogValg, staar: BogSvar[], previewSha256: string): Promise<boolean> => {
    if (!daek || writing.current) return false;
    writing.current = true; setBusy(true); setBogBesked(null);
    try {
      const res = await daek({ personId, ...valg, fund: [...valg.fund, ...staar], previewSha256, dryRun });
      if (res.dryRun) { setBogBesked({ fejl: false, tekst: 'Øvetilstand: ingen tekst er dækket.' }); return false; }
      setBogBesked({ fejl: false, tekst: 'Teksten er dækket. Profilen er ikke slettet endnu.' });
      setDaekket((n) => n + 1);
      genhent();
      return true;
    } catch (e) { bogFejl(e, true); return false; }
    finally { writing.current = false; setBusy(false); }
  };
  const done = result?.kind === 'completed';
  const manglerSvar = preview?.bogtekst ? ubesvarede(preview.bogtekst.kontrol, ladStaa) : 0;
  const manglerUdenProfil = !!preview?.bogtekst && !!preview.poster_uden_profil && !ladStaa.has(udenProfilNoegle(preview.poster_uden_profil));
  const uventet = !!preview?.bogtekst && uventetSvar(preview.bogtekst.kontrol);
  const canDelete = !!preview && !loading && !busy && !done && !error && valgte.size === 0 && manglerSvar === 0 && !manglerUdenProfil && !uventet
    && typedId === personId && preview.blokeringer.length === 0;
  const perform = async () => {
    if (!canDelete || !preview || writing.current) return;
    writing.current = true; setBusy(true); setResult(null);
    try {
      const res = await execute({ personId, previewSha256: preview.sha256, dryRun });
      setResult(res);
      if (res.kind === 'completed') onDeleted();
    } catch (e) {
      if (/\bBOGTEKST_PREVIEW_AENDRET\b/.test(String((e as { message?: string })?.message))) bogFejl(e, false);
      else await haandterFejl(e, () => true);
    }
    finally { writing.current = false; setBusy(false); }
  };
  return <div style={{ position: 'fixed', inset: 0, zIndex: 100, background: 'rgba(0,0,0,.4)', display: 'grid', placeItems: 'center' }}>
    <section role="dialog" aria-modal="true" aria-labelledby="purge-title"
      style={{ background: T.surfaceRaised, color: T.ink, borderRadius: 12, padding: 24, width: 'min(760px, 90vw)', maxHeight: '90vh', overflowY: 'auto' }}>
      <h2 id="purge-title" style={{ overflowWrap: 'anywhere' }}>{overskrift} · {preview?.navn ?? navn} · id {personId}</h2>
      {intro}
      <p>Du sletter den rå profil med dette id, ikke den sammenfoldede person eller de andre profiler i samme_som-komponenten. Sletningen kan ikke fortrydes.</p>
      {loading && <p role="status">Henter forhåndsvisning…</p>}
      {preview && <>
        <h3>Det sker med data</h3>
        <ul>{Object.entries(Object.values(preview.steder).flat().reduce<Record<string, number>>((counts, row) => {
          const label = `${tabelNavn(row.tabel)}: ${HANDLING_NAVN[row.handling] ?? row.handling}`;
          counts[label] = (counts[label] ?? 0) + 1; return counts;
        }, {})).sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0)).map(([label, count]) => <li key={label}>{label} ({count})</li>)}</ul>
        <details><summary>Detaljer pr. sted (stedkoder fra sletteplanen)</summary>
          <ul>{Object.entries(preview.steder).map(([sted, rows]) => <li key={sted}>{sted}: {rows.length}
            <ul>{Object.entries(rows.reduce<Record<string, number>>((counts, row) => {
              const label = `${row.tabel} · ${row.handling}`; counts[label] = (counts[label] ?? 0) + 1; return counts;
            }, {})).map(([label, count]) => <li key={label}>{label}: {count}</li>)}</ul>
          </li>)}</ul>
        </details>
        {preview.storage !== undefined && <>
          <h3>Filer der slettes</h3>
          <p>{preview.storage.length ? `${preview.storage.length} fil${preview.storage.length === 1 ? '' : 'er'} i lageret slettes efter databasen.` : 'Ingen filer i lageret.'}</p>
          {preview.storage.length > 0 && <details><summary>Vis filerne</summary>
            <ul>{preview.storage.map((f) => <li key={`${f.bucket}/${f.sti}`}><code>{f.bucket}/{f.sti}</code></li>)}</ul></details>}
        </>}
        {preview.historik !== undefined && <>
          <h3>Historik</h3>
          <p>{preview.historik.events} ændringer i {preview.historik.saet} ændringssæt slettes. Profilen kan derfor ikke genskabes fra historikken.</p>
        </>}
        {preview.samme_som_komponent !== undefined && <>
          <h3>Samme person i andre udgaver</h3>
          {(() => { const andre = preview.samme_som_komponent.filter((id) => String(id) !== personId); return andre.length
            ? <p>Profilen er koblet som samme person som: {andre.join(', ')}. De andre profiler bevares; kun denne slettes.</p>
            : <p>Ingen andre profiler er koblet som samme person.</p>; })()}
        </>}
        {preview['forældes'] !== undefined && (preview['forældes'].narrativer.length + preview['forældes'].bindinger.length) > 0 && <>
          <h3>Bliver forældet</h3>
          <p>{preview['forældes'].narrativer.length} biografier og {preview['forældes'].bindinger.length} kildebindinger bevares, men bygger på data, der slettes, og bliver derfor forældede: {[...preview['forældes'].narrativer, ...preview['forældes'].bindinger].join(', ')}.</p>
        </>}
        <h3>Familier</h3>
        <p>Slettes: {preview.familier_slettes.join(', ') || 'ingen'}. Bevares: {preview.familier_bevares.join(', ') || 'ingen'}.</p>
        {preview.familieindhold_slettes !== undefined && <>
          <p>Bevarede familier, hvis indhold slettes, fordi profilen ikke er offentlig: {preview.familieindhold_slettes.length ? '' : 'ingen.'}</p>
          {preview.familieindhold_slettes.length > 0 && <ul>{preview.familieindhold_slettes.map((f) => <li key={String(f.family_id)}>
            Familie {f.family_id}: {f.fakta.length} fakta, {f.noter.length} noter, {f.narrativer.length} narrativer
            {f.haendelser !== undefined && <>, {f.haendelser.length} hændelser, {(f.stories ?? []).length} historier,{' '}
              {(f.relationer ?? []).length} relationer, {(f.forslag ?? []).length} forslag, {f.historik ?? 0} historik-ændringer</>}</li>)}</ul>}
          <p>Vielser der bliver stående: {(preview.vielser_staar ?? []).join(', ') || 'ingen'}.</p>
          {preview.til_kontrol.some((k) => k.grund === 'vielse_bliver') && <p>Forældrenes vielse slettes ikke sammen med et barn. Vielsens noter og de kildehenvisninger, der nævner barnet, slettes. Når det skjulte barn er væk, kan gæster se mere om vielsen end før. Søgningen finder ikke stavefejl, kælenavne eller »deres søn«, så læs vielsen igennem først:{' '}
            {preview.familier_bevares.map((id, i) => <span key={String(id)}>{i > 0 && ', '}<a href={`/redaktion/family/${encodeURIComponent(String(id))}`} target="_blank" rel="noreferrer">Familie {id}</a></span>)}.</p>}
        </>}
        {(preview.medier_skjules?.length ?? 0) > 0 && <p>Billeder der bevares med deres koblinger til andre end profilen (også til en bevaret familie), men skjules for læserne (en redaktør kan frigive dem igen): {preview.medier_skjules!.join(', ')}.</p>}
        <h3>Blokeringer</h3>
        {preview.blokeringer.length ? <ul>{preview.blokeringer.map((b, i) => <li key={i}>{purgeLabels[b.art] ?? b.art}<details><summary>Detaljer</summary><code>{JSON.stringify(b)}</code></details></li>)}</ul> : <p>Ingen blokeringer.</p>}
        <h3>Advarsler</h3>
        {preview.levende_bruger && <p>Profilen er knyttet til en levende bruger. Koblingen til profilen fjernes.</p>}
        {preview.advarsler.length ? <ul>{preview.advarsler.map((a, i) => <li key={i}>{purgeLabels[a.art] ?? a.art}<details><summary>Detaljer</summary><code>{JSON.stringify(a)}</code></details></li>)}</ul> : <p>Ingen øvrige advarsler.</p>}
        <h3>Til kontrol</h3>
        {/* Review 37 P10 (ceremoni 2): fund, der kun er et id-tal, står for sig (sammenklappet), så navnefund ikke drukner. */}
        {kontrolListe(preview.til_kontrol.map((k, i) => ({ k, i })).filter(({ k }) => k.grund !== 'kun_id'))}
        {(() => {
          const tal = preview.til_kontrol.map((k, i) => ({ k, i })).filter(({ k }) => k.grund === 'kun_id');
          return tal.length > 0 && <details>
            <summary>Kun et id-tal ({tal.length}) — ofte et årstal, sidetal eller en anden talværdi i kildedata</summary>
            {kontrolListe(tal)}
          </details>;
        })()}
        <h3>Navnet i ændringsloggen</h3>
        <NavnILogAfsnit t={navnILog} igen={() => setSoegning((n) => n + 1)}
          rens={rens ? { valgte, laast: busy || done, udfoer: udfoerRens,
            vaelg: (sted, til) => setValgte((v) => { const n = new Set(v); if (til) n.add(sted); else n.delete(sted); return n; }) } : null} />
        {preview.bogtekst && <BogtekstAfsnit key={personId} personId={personId} bog={preview.bogtekst} udenProfil={preview.poster_uden_profil} kildeNavn={kildeNavn}
          hentPreview={loadKildetekstPreview} hentUddrag={loadUddrag} hentUdenProfil={loadUdenProfil} udfoer={daek ? udfoerDaek : null} onFejl={(e) => bogFejl(e, false)}
          laast={busy || loading || done || !!error} fokus={daekket} ladStaa={ladStaa}
          svar={(noegle, staar) => setLadStaa((v) => { const n = new Set(v); if (staar) n.add(noegle); else n.delete(noegle); return n; })} />}
        {bogBesked && <p role={bogBesked.fejl ? 'alert' : 'status'}>{bogBesked.tekst}</p>}
        {valgte.size > 0 && <p>Du har valgt {steder(valgte.size)}. Fjern teksten, eller fjern fluebenene, før du sletter.</p>}
        {preview.levende_bruger && <p>Personen er selv bruger. Brugernavnet bliver stående ved de ændringer, personen har lavet, og er ikke med i søgningen.</p>}
        {preview.bogtekst && <>
          <p><b>Det, der står tilbage i bogens tekst, kan ikke findes igen, når profilen er slettet.</b></p>
          {uventet && <p role="alert">Databasen svarer ikke, som siden forventer. Profilen kan ikke slettes, før det er rettet.</p>}
          {manglerSvar > 0 && <p>{manglerSvar === 1 ? '1 linje' : `${manglerSvar} linjer`} på kontrollisten mangler et svar, før du kan slette.</p>}
          {manglerUdenProfil && <p>Tag stilling til posterne uden profil, før du kan slette.</p>}
        </>}
        <label>Skriv personens id for at bekræfte
          <input aria-label="Personens id" value={typedId} onChange={(e) => setTypedId(e.target.value)} disabled={busy || done} autoComplete="off" />
        </label>
      </>}
      {rensBesked && <p role={rensBesked.fejl ? 'alert' : 'status'}>{rensBesked.tekst}</p>}
      {error && <div role="alert"><p>{error.tekst}</p></div>}
      {error && !done && <button type="button" disabled={busy || loading} onClick={() => setRevision((n) => n + 1)}>Hent ny forhåndsvisning</button>}
      {result?.kind === 'dry-run' && <p role="status">Øvetilstand: ingen data eller filer er slettet.</p>}
      {done && <p role="status">{alleredeSlettet
        ? 'Profilen var allerede slettet (svaret på sletningen nåede ikke frem). Filerne i udbakken er ryddet op.'
        : 'Profilen er slettet.'}</p>}
      {result?.storageAdvarsel && <p role="alert">{result.storageAdvarsel}</p>}
      <div style={{ display: 'flex', gap: 12, marginTop: 20 }}>
        <button type="button" disabled={busy} onClick={onClose}>Luk</button>
        <button type="button" disabled={!canDelete} onClick={perform}>Slet helt (kan ikke fortrydes)</button>
      </div>
      {dryRun && <p>Øvetilstand er slået til.</p>}
    </section>
  </div>;
}
