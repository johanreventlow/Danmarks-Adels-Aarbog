// Godsredigering i redaktionen (#555, #554 trin 2). Bygger på #471-funktionerne i prod: ret navn og art
// (red_saet_estate), læg et gods sammen i et andet (red_sammenlaeg_estate) og sæt en gård under et majorat med
// periode og kilde (red_hoerer_under). Komponenten skriver aldrig selv: alle kald går gennem `run` (Redaktion's
// submitChange-flow med dry-run/LIVE, skrivedialog og fejloversættelse).
import { useEffect, useMemo, useRef, useState } from 'react';
import { EJERFORHOLD_ROLLER, ejerforholdKanGemmes, UDEN_NAVN } from '@daa/core';
import { T } from '../theme';
import { Link } from '../Link';
import { useFletning } from '../data/fletning';
import { andetUgemt, forladSikkert, kasserUgemt, useMeldGemt, useUgemt } from '../data/ugemt';
import { EjerforholdForm } from '../redaktion/svar/EjerforholdForm';
import { PanelGraense } from './PanelGraense';
import { AendretImens } from './AendretImens';
import { bekraeftUgemt } from './BekraeftDialog';
import { redaktionPersonPath } from '../data/nav';
import type { Change } from '../data/redaktionWrite';
import { MAJORAT_SLAGS, fetchGodsEjerforhold, type EntityRecord, type GodsEjerforhold, type SourceRow } from '../data/redaktionRead';

// vocab 'estate_slags' (schema.sql). Tom = art ukendt.
export const GODS_ARTER: { kode: string; label: string }[] = [
  { kode: '', label: 'Art ukendt' },
  { kode: 'gård', label: 'Gård' },
  { kode: 'byejendom', label: 'Byejendom' },
  { kode: 'grevskab', label: 'Grevskab (majorat)' },
  { kode: 'baroni', label: 'Baroni (majorat)' },
  { kode: 'stamhus', label: 'Stamhus (majorat)' },
  { kode: 'ikke_gods', label: 'Ikke et gods' },
];
export const erMajorat = (slags: string | null | undefined) => (MAJORAT_SLAGS as readonly string[]).includes(slags ?? '');
// Den underordnede side af »hører under«: databasen tager kun gård eller byejendom (art NULL afvises).
const erGaardEllerByejendom = (slags: string | null | undefined) => slags === 'gård' || slags === 'byejendom';

export const FELTGRUPPE = { border: 0, padding: 0, margin: 0, minWidth: 0 } as const; // låser formularens felter, mens den gemmes
type Rettet = { navn: string; slags: string };
type RunResultat = { dryRun: boolean } | undefined;
// onKonflikt: en versionskonflikt vises af formularen selv. Falsk = formularen er væk, og siden viser fejlen.
type Koer = (change: Change, titel: string, options?: { onKonflikt?: (tekst: string) => boolean }) => Promise<RunResultat>;
// Listens navn for et gods uden navn i databasen. Det kan ikke forventes, så dér sendes ingen forventning.
// navn er databasens eget: null, når godset intet navn har. Pladsholderen er kun til visning.
type Gods = { id: string; navn: string | null; slags: string | null };
const visNavn = (gods: Gods) => gods.navn || UDEN_NAVN;
export type GodsPerson = { id: string; navn: string; aar: string; levende?: boolean; privat?: boolean };
// Skelnen mellem navnlige personer: id og et mærke for nulevende/private, så redaktøren ikke vælger forkert.
export const personMaerke = (p: GodsPerson): string => [p.levende ? 'nulevende' : '', p.privat ? 'privat' : ''].filter(Boolean).join(', ');

export function GodsRedigering({ gods, side, godser, sources, personer, forvalgtPersonId, revision = 0, run, onAendret, onSammenlagt, onOpenPerson, onEjerTilfoejet, foraeldet = false }: {
  gods: Gods;
  side: 'estate' | 'majorat';
  godser: EntityRecord[] | undefined;      // alle ikke-sammenlagte godser (inkl. majorater); undefined = henter
  sources: SourceRow[];
  personer: GodsPerson[];                   // til personsøgningen i »Tilføj ejer«
  forvalgtPersonId?: string;                // personen, redaktøren kom fra (personsidens »Tilføj gods«)
  revision?: number;                        // skifter efter en ændring: ejerlisten genhentes
  run: Koer;
  // Efter en LIVE-ændring: genindlæs lister og koblinger. rettet = det netop gemte navn og art, så de kan vises straks.
  onAendret: (rettet?: Rettet) => void;
  foraeldet?: boolean;                      // navn og art kunne ikke hentes igen og må ikke sendes, før de er hentet
  onSammenlagt: (tilId: string) => void;    // efter en LIVE-sammenlægning: gå til det beholdte gods
  onOpenPerson?: (personId: string) => void; // klik på en ejer i listen
  onEjerTilfoejet?: () => void;             // kun efter en LIVE »Tilføj ejer« (ikke ved andre ændringer)
}) {
  // Mens godset lægges sammen, kan der ikke skrives i de andre formularer: teksten ville forsvinde med godset.
  const [sammenlaegger, setSammenlaegger] = useState<string | null>(null);
  const laast = sammenlaegger === gods.id;
  return (
    <>
      <fieldset disabled={laast} style={FELTGRUPPE}>
      <NavnOgArt key={`na:${gods.id}`} gods={gods} foraeldet={foraeldet} run={run} onAendret={onAendret} />
      <HoererUnderForm key={`hu:${gods.id}`} gods={gods} side={side} godser={godser} sources={sources} run={run} onAendret={onAendret} />
      <EjerListe key={`el:${gods.id}`} gods={gods} personer={personer} revision={revision} onOpenPerson={onOpenPerson} run={run} onAendret={onAendret} />
      <TilfoejEjerForm key={`te:${gods.id}`} gods={gods} sources={sources} personer={personer} forvalgtPersonId={forvalgtPersonId} run={run} onAendret={onAendret} onEjerTilfoejet={onEjerTilfoejet} />
      </fieldset>
      <Sammenlaeg key={`sl:${gods.id}`} gods={gods} godser={godser} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt}
        gemmer={laast} onGemmer={(i) => setSammenlaegger((nu) => (i ? gods.id : nu === gods.id ? null : nu))} />
    </>
  );
}

const sektion = (titel: string, ref?: React.Ref<HTMLDivElement>) => (
  <div ref={ref} tabIndex={ref ? -1 : undefined} style={{ marginTop: 24, fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk, marginBottom: 10 }}>{titel}</div>
);
export const boks: React.CSSProperties = { background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '14px 15px' };
export const felt: React.CSSProperties = { width: '100%', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '7px 9px' };
export const lbl: React.CSSProperties = { display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, marginBottom: 4 };
export const knap = (aktiv: boolean): React.CSSProperties => ({ border: 0, fontSize: 13, fontWeight: 600, borderRadius: 7, padding: '8px 13px',
  cursor: aktiv ? 'pointer' : 'default', color: T.onBordeaux, background: T.bordeaux, opacity: aktiv ? 1 : 0.45 });
export const hjaelp: React.CSSProperties = { fontSize: 12.5, color: T.inkMuted, lineHeight: 1.5, marginTop: 6 };

const ensTekst = (a: string, b: string) => a.trim() === b.trim();

function NavnOgArt({ gods, foraeldet, run, onAendret }: { gods: Gods; foraeldet: boolean;
  run: Koer; onAendret: (rettet?: Rettet) => void }) {
  const [gemmer, setGemmer] = useState(false);
  const [konflikt, setKonflikt] = useState('');
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);
  const data = useMemo<Rettet>(() => ({ navn: gods.navn ?? '', slags: gods.slags ?? '' }), [gods.navn, gods.slags]);
  const fletning = useFletning(data, ensTekst, gemmer);
  const { v: { navn, slags }, start } = fletning;
  const aendret = fletning.aendret('navn') || fletning.aendret('slags');
  const noegle = `gods:${gods.id}:navn`;
  const meldGemt = useMeldGemt();
  useUgemt({ noegle, navn: 'Gods: navn og art', tekst: navn, aendret, nulstil: fletning.nulstil });
  const kanGemme = aendret && navn.trim() !== '' && !gemmer && !foraeldet && !fletning.konflikt('navn') && !fletning.konflikt('slags');
  const gem = async () => {
    if (!kanGemme) return;
    setGemmer(true);
    setKonflikt('');
    // Det, formularen sidst flettede med: listens data, eller det netop gemte.
    // Er navnet NULL i databasen, afviser den enhver forventning (den kan ikke sammenligne med NULL), så dér er der ingen vagt.
    const forventet = gods.navn === null && start.navn === '' ? undefined : { navn: start.navn, slags: start.slags || null };
    try {
      const res = await run({ art: 'saetEstate', subjektType: 'estate', subjektId: gods.id, payload: { navn, slags, ...(forventet && { forventet }) } },
        'Ret gods', { onKonflikt: (tekst) => { if (monteret.current) setKonflikt(tekst); return monteret.current; } });
      if (!res || res.dryRun) return;
      fletning.gemt({ navn: navn.trim(), slags }); // databasen gemmer uden mellemrum i enderne
      onAendret({ navn: navn.trim(), slags });
      meldGemt(noegle);
    } finally { setGemmer(false); }
  };
  return (
    <>
      {sektion('Navn og art')}
      <fieldset disabled={gemmer} style={{ ...FELTGRUPPE, ...boks }}>
        <label htmlFor={`gods-navn-${gods.id}`} style={lbl}>Navn</label>
        <input id={`gods-navn-${gods.id}`} value={navn} onChange={(e) => fletning.saet({ navn: e.target.value })} style={felt} />
        {start.navn.trim() === '' && <div style={hjaelp}>Godset har intet navn. Databasen kræver et navn, før noget kan gemmes her, også når kun arten rettes.</div>}
        {fletning.konflikt('navn') && <AendretImens nu={`»${start.navn || UDEN_NAVN}«`} onBehold={() => fletning.behold('navn')} onBrugNy={() => fletning.brugNy('navn')} />}
        <label htmlFor={`gods-art-${gods.id}`} style={{ ...lbl, marginTop: 10 }}>Art</label>
        <select id={`gods-art-${gods.id}`} value={slags} onChange={(e) => fletning.saet({ slags: e.target.value })} style={felt}>
          {GODS_ARTER.map((a) => <option key={a.kode} value={a.kode}>{a.label}</option>)}
        </select>
        {fletning.konflikt('slags') && <AendretImens nu={`»${GODS_ARTER.find((a) => a.kode === start.slags)?.label ?? start.slags}«`}
          onBehold={() => fletning.behold('slags')} onBrugNy={() => fletning.brugNy('slags')} />}
        <div style={hjaelp}>
          Et nyt navn rettes alle steder, godset nævnes. Bogens oprindelige navneform bevares som citat på ejerforholdene.
          Grevskab, baroni og stamhus er majorater og står under »Majorater«.
        </div>
        <div style={{ marginTop: 10 }}>
          <button type="button" disabled={!kanGemme} onClick={gem} style={knap(kanGemme)}>Gem navn og art</button>
        </div>
        {konflikt && (
          <div role="alert" style={{ fontSize: 13, color: T.danger, marginTop: 8 }}>
            {konflikt}{' '}
            <button type="button" onClick={() => { setKonflikt(''); onAendret(); }}>Hent igen</button>
          </div>
        )}
      </fieldset>
    </>
  );
}

// Skiftede godsets art, mens der stod ugemt tekst i en formular, der kun passer til den gamle art.
const artAendret = <div style={{ ...hjaelp, marginTop: 0, marginBottom: 8, color: T.danger }}>Godsets art er ændret, så dette kan ikke længere gemmes. Teksten bliver stående, til du rydder felterne eller forlader siden.</div>;

// En tilføj-formular (hører under, ny ejer): udkast, registrering som ugemt, lås under gem, og rydning efter et bekræftet LIVE-gem.
export function useFormular<V extends Record<string, string>>(noegle: string, navn: string, tom: V, tekster: (v: V) => string[]) {
  const [start, setStart] = useState(tom);
  const [v, setV] = useState(tom);
  const [gemmer, setGemmer] = useState(false);
  const meldGemt = useMeldGemt();
  // Et tomt felt er ikke noget at miste, heller ikke når en forvalgt person eller kilde er ryddet.
  const aendret = Object.keys(v).some((k) => v[k] !== '' && v[k] !== start[k]);
  useUgemt({ noegle, navn, tekst: tekster(v).filter((x) => x.trim()).join(' · '), aendret, nulstil: () => setV(start) });
  const gem = async (skriv: () => Promise<RunResultat>, bagefter: V, onAendret: () => void) => {
    setGemmer(true);
    try {
      const res = await skriv();
      if (!res || res.dryRun) return;
      setStart(bagefter); setV(bagefter);
      onAendret();
      meldGemt(noegle);
    } finally { setGemmer(false); }
  };
  return { v, saet: (del: Partial<V>) => setV((x) => ({ ...x, ...del })), aendret, gemmer, gem };
}

function HoererUnderForm({ gods, side, godser, sources, run, onAendret }: {
  gods: Gods; side: 'estate' | 'majorat';
  godser: EntityRecord[] | undefined; sources: SourceRow[];
  run: (c: Change, t: string) => Promise<RunResultat>; onAendret: () => void;
}) {
  const formular = useFormular(`gods:${gods.id}:hoerer-under`, 'Gods: hører under', { modpart: '', periode: '', sourceId: '', citat: '' },
    (v) => [v.periode, v.citat]);
  const { v: { modpart, periode, sourceId, citat }, saet, aendret, gemmer } = formular;
  // På et majorat vælges en gård eller byejendom; på et gods vælges et majorat.
  const valg = useMemo(() => (godser ?? []).filter((g) => g.id !== gods.id
    && (side === 'majorat' ? erGaardEllerByejendom(g.slags) : erMajorat(g.slags))), [godser, gods.id, side]);
  // Et gods, der hverken er gård eller byejendom, kan ikke sættes under et majorat herfra (majorater og »ikke et gods«).
  // (Ukendt art på majoratsiden: listen dér rummer kun majorater.)
  const tilladt = side === 'majorat' ? gods.slags == null || erMajorat(gods.slags) : erGaardEllerByejendom(gods.slags);
  const kanGemme = tilladt && modpart !== '' && sourceId !== '' && citat.trim() !== '' && !gemmer;
  const gem = () => {
    if (!kanGemme) return;
    const payload = side === 'majorat'
      ? { gaardId: modpart, majoratId: gods.id, periodeRaw: periode, sourceId: Number(sourceId), citat }
      : { gaardId: gods.id, majoratId: modpart, periodeRaw: periode, sourceId: Number(sourceId), citat };
    // Kilden bliver valgt: den næste kobling står ofte i samme bog.
    void formular.gem(() => run({ art: 'hoererUnder', subjektType: 'estate', subjektId: payload.gaardId, payload }, 'Hører under'),
      { modpart: '', periode: '', sourceId, citat: '' }, onAendret);
  };
  if (!tilladt && !aendret) return null;
  const id = (s: string) => `hu-${s}-${gods.id}`;
  return (
    <>
      {sektion(side === 'majorat' ? 'Tilføj gård eller byejendom under majoratet' : 'Sæt under et majorat')}
      <fieldset disabled={gemmer} style={{ ...FELTGRUPPE, ...boks }}>
        {!tilladt && artAendret}
        {godser === undefined ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Henter godser…</div> : (
          <>
            <label htmlFor={id('modpart')} style={lbl}>{side === 'majorat' ? 'Gård eller byejendom' : 'Majorat'}</label>
            <select id={id('modpart')} value={modpart} onChange={(e) => saet({ modpart: e.target.value })} style={felt}>
              <option value="">Vælg …</option>
              {valg.map((g) => <option key={g.id} value={g.id}>{g.label}</option>)}
            </select>
            <label htmlFor={id('periode')} style={{ ...lbl, marginTop: 10 }}>Periode (som bogen skriver den)</label>
            <input id={id('periode')} aria-label="Periode (som bogen skriver den) for hører under" value={periode} onChange={(e) => saet({ periode: e.target.value })} placeholder="fx 1729-1924" style={felt} />
            <label htmlFor={id('kilde')} style={{ ...lbl, marginTop: 10 }}>Kilde</label>
            <select id={id('kilde')} aria-label="Kilde for hører under" value={sourceId} onChange={(e) => saet({ sourceId: e.target.value })} style={felt}>
              <option value="">Vælg kilde …</option>
              {sources.map((s) => <option key={s.id} value={String(s.id)}>{s.udgave || s.titel || `Kilde ${s.id}`}</option>)}
            </select>
            <label htmlFor={id('citat')} style={{ ...lbl, marginTop: 10 }}>Bogens ordlyd</label>
            <input id={id('citat')} aria-label="Bogens ordlyd for hører under" value={citat} onChange={(e) => saet({ citat: e.target.value })} placeholder="det bogen skriver om tilhøret" style={felt} />
            <div style={hjaelp}>Kilde og bogens ordlyd er påkrævet, så koblingen kan efterprøves.</div>
            <div style={{ marginTop: 10 }}>
              <button type="button" disabled={!kanGemme} onClick={gem} style={knap(kanGemme)}>{side === 'majorat' ? 'Tilføj gård eller byejendom' : 'Sæt under majorat'}</button>
            </div>
          </>
        )}
      </fieldset>
    </>
  );
}

// Ejerne af godset i dag (kun redaktionen): person, rolle, periode og den udgave, påstanden er hentet fra (#749).
// En fejlet hentning vises som fejl, aldrig som en tom liste.
function EjerListe({ gods, personer, revision, onOpenPerson, run, onAendret }: {
  gods: { id: string; slags: string | null }; personer: GodsPerson[]; revision: number; onOpenPerson?: (personId: string) => void;
  run: Koer; onAendret: () => void;
}) {
  // Den række, der rettes. Formularen står under listen, så det skrevne ikke forsvinder, hvis listen ikke kan hentes igen.
  const [aaben, setAaben] = useState<{ relationId: string; personId: string; navn: string } | null>(null);
  const liste = useRef<HTMLDivElement>(null);
  const formular = useRef<HTMLDivElement>(null);
  const overskrift = useRef<HTMLDivElement>(null);
  const senest = useRef<string | null>(null); // den række, der skal have fokus tilbage
  const gemtMed = useRef<{ rows: GodsEjerforhold[] | null } | null>(null); // efter »Gem«: listen, som den så ud ved trykket
  const [rows, setRows] = useState<GodsEjerforhold[] | null>(null);
  const [fejl, setFejl] = useState(false);
  useEffect(() => {
    let aktuel = true;
    setFejl(false);
    fetchGodsEjerforhold(gods.id).then((r) => { if (aktuel) setRows(r); }).catch(() => { if (aktuel) { setRows(null); setFejl(true); } });
    return () => { aktuel = false; };
  }, [gods.id, revision]);
  const rolleLabel = (kode: string) => EJERFORHOLD_ROLLER.find((r) => r.kode === kode)?.label ?? kode;
  const personNavn = (id: string) => personer.find((x) => x.id === id)?.navn ?? `#${id}`;
  // Står samme navn flere gange på godset, føjes det til, der skiller forholdene ad: levetid (to personer), rolle og periode,
  // udgave og til sidst et nummer. Der tælles på det viste navn, så far og søn med samme navn også skelnes.
  const visteNavne = (() => {
    let navne = (rows ?? []).map((r) => ({ r, navn: personNavn(r.personId) }));
    const skil = (tilfoej: (x: (typeof navne)[number], ens: typeof navne) => string) => {
      navne = navne.map((x) => {
        const ens = navne.filter((y) => y.navn === x.navn);
        return ens.length > 1 ? { r: x.r, navn: tilfoej(x, ens) } : x;
      });
    };
    skil(({ r, navn }, ens) => {
      const aar = personer.find((p) => p.id === r.personId)?.aar;
      return aar && ens.some((y) => y.r.personId !== r.personId) ? `${navn} (${aar})` : navn;
    });
    skil(({ r, navn }) => [navn, rolleLabel(r.rolle), r.periode].filter(Boolean).join(', '));
    skil(({ r, navn }) => (r.udgave ? `${navn} (${r.udgave})` : navn));
    skil(({ r, navn }, ens) => `${navn}, nr. ${ens.findIndex((y) => y.r === r) + 1}`);
    return new Map(navne.map((x) => [x.r.relationId, x.navn]));
  })();
  const forholdNavn = (r: GodsEjerforhold) => visteNavne.get(r.relationId) ?? personNavn(r.personId);
  // Fokus ind i formularen, når den åbner; tilbage til rækkens »Ret« (eller overskriften, hvis den er væk), når den lukker.
  const aabenId = aaben?.relationId;
  useEffect(() => {
    if (!aabenId) return;
    formular.current?.scrollIntoView?.({ block: 'nearest' }); // jsdom har ingen scrollIntoView
    (formular.current?.querySelector<HTMLElement>('select, input') ?? formular.current)?.focus();
  }, [aabenId]);
  useEffect(() => {
    if (aabenId) { senest.current = aabenId; gemtMed.current = null; return; }
    if (!senest.current) return;
    // Kun et tabt fokus flyttes.
    if (!document.activeElement || document.activeElement === document.body) {
      (liste.current?.querySelector<HTMLElement>(`[data-ret="${senest.current}"]`) ?? overskrift.current)?.focus();
    }
    // Efter »Gem« ventes på den første nye liste (rækken kan være væk i den); derefter rører en hentning ikke fokus.
    if (!gemtMed.current || gemtMed.current.rows !== rows) senest.current = null;
  }, [aabenId, rows]);
  const formNoegle = (relationId: string) => `gods:${gods.id}:ejerforhold:${relationId}`;
  const aabn = (r: GodsEjerforhold) => {
    const skift = () => setAaben({ relationId: r.relationId, personId: r.personId, navn: forholdNavn(r) });
    if (aaben) forladSikkert(skift, formNoegle(aaben.relationId)); else skift();
  };
  return (
    <>
      {sektion('Ejere', overskrift)}
      <div ref={liste} style={boks} data-ejerliste>
        {fejl ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Kunne ikke hente ejerne{' '}
          <button type="button" onClick={() => onAendret()}>Prøv igen</button></div>
          : rows === null ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Henter ejere…</div>
          : rows.length === 0 ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Ingen ejere registreret.</div>
          : rows.map((r) => {
            const p = personer.find((x) => x.id === r.personId);
            return (
              <div key={r.relationId} style={{ marginBottom: 8 }}>
                <Link href={redaktionPersonPath(r.personId)} onNavigate={onOpenPerson ? () => onOpenPerson(r.personId) : undefined} title="Åbn person"
                  style={{ fontFamily: T.serif, fontSize: 16, fontWeight: 600, color: T.bordeaux }}>
                  {p ? `${p.navn}${p.aar ? ` (${p.aar})` : ''} #${r.personId}` : `#${r.personId}`}
                </Link>
                <div style={{ fontSize: 12.5, color: T.inkMuted }}>
                  {rolleLabel(r.rolle)}{r.periode ? ` · ${r.periode}` : ''} · Udgave: {r.udgave ?? '—'}
                  {r.kanRettes && aaben?.relationId !== r.relationId && (
                    <button type="button" aria-label={`Ret ${forholdNavn(r)}`} data-ret={r.relationId} onClick={() => aabn(r)}
                      style={{ border: 0, background: 'transparent', padding: '0 3px', marginLeft: 8, fontSize: 13, color: T.bordeaux, cursor: 'pointer' }}>Ret</button>
                  )}
                </div>
                {r.spaerretFordi && <div style={{ fontSize: 12, color: T.inkMuted }}>{r.spaerretFordi}</div>}
              </div>
            );
          })}
        {/* Formularen gemmer selv (#860, R39-11): en fejl i den tilbyder kun »Luk«. */}
        <PanelGraense navn="Formularen" noegle={aaben?.relationId} skriver onLuk={() => setAaben(null)} tegn={() => aaben && (() => {
          const id = aaben.relationId;
          const r = rows?.find((x) => x.relationId === id);
          const navn = r ? forholdNavn(r) : aaben.navn;
          const forhold = r ? { rolle: r.rolle, periode: r.periode ?? '' } : null;
          return (
            <div key={id} ref={formular} tabIndex={-1} role="group" aria-label={`Ret ejerforholdet for ${navn}`} style={{ marginTop: 12, paddingTop: 10, borderTop: `1px solid ${T.line}`, fontSize: 13.5 }}>
              <div style={{ fontWeight: 600 }}>Ret: {navn}</div>
              <EjerforholdForm noegle={formNoegle(id)} navn={`Ejerforholdet for ${navn}`} vist={rows} genhentFejl={fejl} henter={rows === null && !fejl}
                maal={r?.kanRettes ? { relationId: Number(id), ...forhold!, aftryk: JSON.stringify([r.rolle, r.periode, r.kanRettes]) } : null}
                nuStaar={forhold} genhent={() => onAendret()}
                genlaes={async () => {
                  const nu = (await fetchGodsEjerforhold(gods.id)).find((x) => x.relationId === id);
                  return r && nu && nu.rolle === r.rolle && nu.periode === r.periode && nu.kanRettes === r.kanRettes ? 'uaendret' : 'aendret';
                }}
                gem={async (f, onKonflikt) => {
                  const res = await run({ art: 'retEjerforhold', subjektType: 'person', subjektId: aaben.personId, relationId: id,
                    payload: { rolle: f.rolle, periodeRaw: f.periode } }, 'Ret ejerforhold', { onKonflikt });
                  if (!res || res.dryRun) return false;
                  onAendret(); // her, ikke i onGemt: den springes over, når gemmet besvarer et ventende »forlad siden?«
                  return true;
                }}
                onGemt={() => { gemtMed.current = { rows }; setAaben(null); }} onAnnuller={() => forladSikkert(() => setAaben(null), formNoegle(id))}
                over={() => (
                  <>
                    <p style={{ margin: '6px 0 0', fontSize: 12.5, color: T.inkMuted }}>Her kan kun læsefejl rettes.</p>
                    {rows && !r && <p role="alert" style={{ color: T.danger }}>Det valgte ejerforhold står her ikke længere.</p>}
                    {r && !r.kanRettes && <p role="alert" style={{ color: T.danger }}>{r.spaerretFordi}</p>}
                  </>
                )} />
            </div>
          );
        })()} />
      </div>
    </>
  );
}

// Tilføj et ejerforhold (person → gods) med rolle, periode, kilde og bogens ordlyd (red_tilfoej_ejerforhold).
function TilfoejEjerForm({ gods, sources, personer, forvalgtPersonId, run, onAendret, onEjerTilfoejet }: {
  gods: Gods; sources: SourceRow[]; personer: GodsPerson[]; forvalgtPersonId?: string;
  run: (c: Change, t: string) => Promise<RunResultat>; onAendret: () => void; onEjerTilfoejet?: () => void;
}) {
  const [soeg, setSoeg] = useState(''); // søgeteksten er ikke en ændring; den valgte person er
  const personMed = (pid: string) => (pid ? personer.find((p) => p.id === pid) : undefined);
  const tom = { personId: '', rolle: 'ejer', periode: '', sourceId: '', side: '', citat: '' };
  // Kom redaktøren fra en persons side, åbner formularen med personen valgt: det er udgangspunktet, ikke en ændring.
  const formular = useFormular(`gods:${gods.id}:ejer`, 'Gods: ny ejer', { ...tom, personId: forvalgtPersonId ?? '' },
    (v) => [personMed(v.personId)?.navn ?? '', v.periode, v.side, v.citat]);
  const { v: { personId, rolle, periode, sourceId, side, citat }, saet, aendret, gemmer } = formular;
  const ref = useRef<HTMLFieldSetElement>(null);
  // Formularen rulles i syne for den, der kom fra personens side (jsdom har ingen scrollIntoView).
  useEffect(() => { if (forvalgtPersonId) ref.current?.scrollIntoView?.({ block: 'center' }); }, [forvalgtPersonId]);
  const tilladt = gods.slags !== 'ikke_gods';
  if (!tilladt && !aendret) return null;
  const q = soeg.trim().toLocaleLowerCase('da');
  const kandidater = q.length < 2 ? [] : personer.filter((p) => p.navn.toLocaleLowerCase('da').includes(q)).slice(0, 12);
  const valgt = personMed(personId);
  const kanGemme = tilladt && valgt !== undefined && ejerforholdKanGemmes({ personId: valgt.id, rolle, sourceId, citat }) && !gemmer;
  const gem = () => {
    if (!valgt || !kanGemme) return;
    void formular.gem(() => run({ art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId: gods.id,
      payload: { personId: valgt.id, rolle, periodeRaw: periode, sourceId: Number(sourceId), sideTrykt: side, citat } }, 'Tilføj ejer'),
      { ...tom, sourceId }, () => { setSoeg(''); onEjerTilfoejet?.(); onAendret(); });
  };
  const id = (s: string) => `te-${s}-${gods.id}`;
  return (
    <>
      {sektion('Tilføj ejer')}
      <fieldset ref={ref} disabled={gemmer} style={{ ...FELTGRUPPE, ...boks }}>
        {!tilladt && artAendret}
        <label htmlFor={id('person')} style={lbl}>Find person</label>
        <input id={id('person')} value={valgt?.navn ?? soeg} onChange={(e) => { setSoeg(e.target.value); saet({ personId: '' }); }} placeholder="Skriv mindst to bogstaver" style={felt} />
        {!valgt && kandidater.length > 0 && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 8 }}>
            {kandidater.map((p) => (
              <button key={p.id} type="button" onClick={() => { saet({ personId: p.id }); setSoeg(p.navn); }}
                style={{ border: `1px solid ${T.lineStrong}`, background: '#fff', borderRadius: 7, padding: '5px 9px', fontSize: 13, cursor: 'pointer' }}>
                {p.navn} <span style={{ color: T.inkMuted, fontSize: 11.5 }}>· {p.aar || '—'} · #{p.id}{personMaerke(p) ? ` · ${personMaerke(p)}` : ''}</span>
              </button>
            ))}
          </div>
        )}
        {valgt && <div style={hjaelp}>Valgt: <b>{valgt.navn}</b>{valgt.aar ? ` (${valgt.aar})` : ''} #{valgt.id}{personMaerke(valgt) ? ` · ${personMaerke(valgt)}` : ''}</div>}
        <label htmlFor={id('rolle')} style={{ ...lbl, marginTop: 10 }}>Rolle</label>
        <select id={id('rolle')} value={rolle} onChange={(e) => saet({ rolle: e.target.value })} style={felt}>
          {EJERFORHOLD_ROLLER.map((r) => <option key={r.kode} value={r.kode}>{r.label}</option>)}
        </select>
        <label htmlFor={id('periode')} style={{ ...lbl, marginTop: 10 }}>Periode (som bogen skriver den)</label>
        <input id={id('periode')} aria-label="Periode (som bogen skriver den) for ejerforholdet" value={periode} onChange={(e) => saet({ periode: e.target.value })} placeholder="fx 1729-1924" style={felt} />
        <label htmlFor={id('kilde')} style={{ ...lbl, marginTop: 10 }}>Kilde</label>
        <select id={id('kilde')} aria-label="Kilde for ejerforholdet" value={sourceId} onChange={(e) => saet({ sourceId: e.target.value })} style={felt}>
          <option value="">Vælg kilde …</option>
          {sources.map((s) => <option key={s.id} value={String(s.id)}>{s.udgave || s.titel || `Kilde ${s.id}`}</option>)}
        </select>
        <label htmlFor={id('side')} style={{ ...lbl, marginTop: 10 }}>Trykt side</label>
        <input id={id('side')} value={side} onChange={(e) => saet({ side: e.target.value })} placeholder="fx 55 eller 55-56 (valgfri)" style={felt} />
        <label htmlFor={id('citat')} style={{ ...lbl, marginTop: 10 }}>Bogens ordlyd</label>
        <input id={id('citat')} aria-label="Bogens ordlyd for ejerforholdet" value={citat} onChange={(e) => saet({ citat: e.target.value })} placeholder="det bogen skriver om ejerforholdet" style={felt} />
        <div style={hjaelp}>Person, kilde og bogens ordlyd er påkrævet, så ejerforholdet kan efterprøves.</div>
        <div style={{ marginTop: 10 }}>
          <button type="button" disabled={!kanGemme} onClick={gem} style={knap(kanGemme)}>Tilføj ejer</button>
        </div>
      </fieldset>
    </>
  );
}

function Sammenlaeg({ gods, godser, run, onAendret, onSammenlagt, gemmer, onGemmer }: {
  gods: Gods; godser: EntityRecord[] | undefined;
  run: (c: Change, t: string) => Promise<RunResultat>; onSammenlagt: (tilId: string) => void;
  onAendret: () => void; gemmer: boolean; onGemmer: (igang: boolean) => void;
}) {
  const [soeg, setSoeg] = useState('');
  const [tilId, setTilId] = useState<string | null>(null);
  const noegle = `sammenlaeg-gods:${gods.id}`;
  // Anden ugemt tekst på siden forsvinder med godset. Den nævnes i advarslen, så der kun spørges én gang.
  const [gaarTabt, setGaarTabt] = useState<{ noegler: string[]; linjer: string[] }>({ noegler: [], linjer: [] });
  const meldGemt = useMeldGemt();
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);
  useUgemt({ noegle, navn: 'Læg godser sammen', aendret: tilId !== null, nulstil: () => setTilId(null) });
  if (gods.slags === 'ikke_gods') return null;
  const q = soeg.trim().toLocaleLowerCase('da');
  const kandidater = q.length < 2 ? [] : (godser ?? [])
    .filter((g) => g.id !== gods.id && g.slags !== 'ikke_gods' && g.label.toLocaleLowerCase('da').includes(q)).slice(0, 12);
  const til = tilId ? (godser ?? []).find((g) => g.id === tilId) : undefined;
  const laegSammen = async () => {
    if (!til || gemmer) return;
    const nu = andetUgemt(noegle);
    // Er der skrevet noget, siden advarslen blev vist, vises det først; næste klik sender.
    if (nu.linjer.join('\n') !== gaarTabt.linjer.join('\n')) { setGaarTabt(nu); return; }
    onGemmer(true);
    try {
      const res = await run({ art: 'sammenlaegEstate', subjektType: 'estate', subjektId: gods.id, payload: { tilId: til.id } }, 'Læg godser sammen');
      if (!res || res.dryRun) return;
      const herEndnu = monteret.current;
      if (herEndnu) kasserUgemt(nu.noegler);
      onAendret();
      if (herEndnu && !meldGemt(noegle)) onSammenlagt(til.id);
    } finally { onGemmer(false); }
  };
  return (
    <>
      {sektion('Læg sammen med et andet gods')}
      <fieldset disabled={gemmer} style={{ ...FELTGRUPPE, ...boks }}>
        <div style={{ ...hjaelp, marginTop: 0, marginBottom: 8 }}>Brug det, når to poster er samme gods (fx to stavemåder).</div>
        <label htmlFor={`sl-soeg-${gods.id}`} style={lbl}>Find det gods, »{visNavn(gods)}« skal lægges ind i</label>
        <input id={`sl-soeg-${gods.id}`} value={soeg} onChange={(e) => { setSoeg(e.target.value); setTilId(null); }} placeholder="Skriv mindst to bogstaver" style={felt} />
        {!til && kandidater.length > 0 && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 8 }}>
            {kandidater.map((g) => (
              <button key={g.id} type="button" onClick={() => { setTilId(g.id); setGaarTabt(andetUgemt(noegle)); }}
                style={{ border: `1px solid ${T.lineStrong}`, background: '#fff', borderRadius: 7, padding: '5px 9px', fontSize: 13, cursor: 'pointer' }}>
                {g.label} <span style={{ color: T.inkMuted, fontSize: 11.5 }}>· {g.sub}</span>
              </button>
            ))}
          </div>
        )}
        {til && (
          <div role="alert" style={{ marginTop: 10, border: '1px solid rgba(136,26,51,.35)', background: T.bordeauxTint, borderRadius: 9, padding: '11px 13px', fontSize: 13.5, lineHeight: 1.5 }}>
            <b>»{visNavn(gods)}«</b> lægges ind i <b>»{til.label}«</b>. Ejere, billeder og »hører under«-koblinger flyttes til
            »{til.label}«, og »{visNavn(gods)}« forsvinder fra listen. Har »{visNavn(gods)}« andre koblinger (fx en tekst), afviser
            databasen sammenlægningen og siger hvorfor. Ændringen kan fortrydes i historikken på »{til.label}«.
            {bekraeftUgemt(gaarTabt.linjer)}
            <div style={{ display: 'flex', gap: 8, marginTop: 10 }}>
              <button type="button" onClick={laegSammen} style={knap(true)}>Læg sammen</button>
              <button type="button" onClick={() => setTilId(null)} style={{ border: 0, background: 'transparent', fontSize: 13, fontWeight: 600, color: T.inkMuted, cursor: 'pointer' }}>Fortryd valget</button>
            </div>
          </div>
        )}
      </fieldset>
    </>
  );
}
